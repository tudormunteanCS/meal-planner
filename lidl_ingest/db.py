"""Conexiunea la Postgres și operațiile pe schema ingest (fișier, rulare, staging)."""

from __future__ import annotations

import hashlib
import os
from dataclasses import dataclass
from datetime import date
from pathlib import Path

import psycopg
from psycopg.types.json import Jsonb

from .normalize import NormalizedRow
from .validate import PreviousPublish


def load_env(path: str | Path = ".env") -> None:
    """Citește KEY=VALUE din .env fără să suprascrie variabilele deja setate."""
    env = Path(path)
    if not env.exists():
        return
    for line in env.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        os.environ.setdefault(key.strip(), value.strip().strip("'\""))


def connect() -> psycopg.Connection:
    load_env()
    url = os.environ.get("DATABASE_URL")
    if not url:
        raise SystemExit(
            "Lipsește DATABASE_URL, de ex. postgresql://app:parola@localhost:5433/mealplanner "
            "(în mediu sau în .env)"
        )
    return psycopg.connect(url)


def sha256_file(path: str | Path) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


@dataclass(frozen=True)
class SourceFile:
    id: int
    published_run_id: int | None


def find_source_file(conn: psycopg.Connection, sha: str) -> SourceFile | None:
    row = conn.execute(
        """
        SELECT sf.id, r.id
        FROM ingest.source_file sf
        LEFT JOIN ingest.ingest_run r ON r.source_file_id = sf.id AND r.status = 'published'
        WHERE sf.sha256 = %s
        """,
        (sha,),
    ).fetchone()
    return SourceFile(row[0], row[1]) if row else None


def register_file(conn: psycopg.Connection, path: str | Path, sha: str, valid_from: date) -> int:
    """Înregistrează fișierul; dacă există deja (dintr-un dry-run sau o rulare eșuată), îi actualizează data."""
    return conn.execute(
        """
        INSERT INTO ingest.source_file (sha256, storage_path, fetched_at, week_of)
        VALUES (%s, %s, now(), %s)
        ON CONFLICT (sha256) DO UPDATE SET storage_path = EXCLUDED.storage_path, week_of = EXCLUDED.week_of
        RETURNING id
        """,
        (sha, str(Path(path).resolve()), valid_from),
    ).fetchone()[0]


def start_run(conn: psycopg.Connection, source_file_id: int) -> int:
    return conn.execute(
        "INSERT INTO ingest.ingest_run (source_file_id, status) VALUES (%s, 'parsed') RETURNING id",
        (source_file_id,),
    ).fetchone()[0]


def write_staging(conn: psycopg.Connection, run_id: int, rows: list[NormalizedRow]) -> None:
    with conn.cursor() as cur:
        with cur.copy(
            "COPY ingest.staging_row (run_id, row_no, page_no, name_raw, size_raw, category_raw, price_raw, parsed, errors)"
            " FROM STDIN"
        ) as copy:
            copy.set_types(["int8", "int4", "int4", "text", "text", "text", "text", "jsonb", "text[]"])
            for r in rows:
                copy.write_row((
                    run_id, r.row_no, r.page_no, r.name_raw, r.size_raw, r.category_raw, r.price_raw,
                    r.parsed(), r.errors,  # dict: dumperul jsonb îl serializează o singură dată
                ))


def set_run(conn: psycopg.Connection, run_id: int, status: str, stats: dict, finished: bool = False) -> None:
    conn.execute(
        """
        UPDATE ingest.ingest_run
        SET status = %s, stats = %s, finished_at = CASE WHEN %s THEN now() ELSE finished_at END
        WHERE id = %s
        """,
        (status, Jsonb(stats), finished, run_id),
    )


def previous_publish(conn: psycopg.Connection) -> PreviousPublish | None:
    row = conn.execute(
        """
        SELECT r.id, sf.week_of, (r.stats->>'rows_valid')::int
        FROM ingest.ingest_run r
        JOIN ingest.source_file sf ON sf.id = r.source_file_id
        WHERE r.status = 'published'
        ORDER BY sf.week_of DESC, r.id DESC
        LIMIT 1
        """
    ).fetchone()
    return PreviousPublish(*row) if row else None


@dataclass(frozen=True)
class RunInfo:
    id: int
    status: str
    source_file_id: int
    valid_from: date
    stats: dict


def get_run(conn: psycopg.Connection, run_id: int) -> RunInfo | None:
    row = conn.execute(
        """
        SELECT r.id, r.status, r.source_file_id, sf.week_of, r.stats
        FROM ingest.ingest_run r JOIN ingest.source_file sf ON sf.id = r.source_file_id
        WHERE r.id = %s
        """,
        (run_id,),
    ).fetchone()
    return RunInfo(*row) if row else None
