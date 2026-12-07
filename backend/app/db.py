"""Pool de conexiuni Postgres. DATABASE_URL vine din mediu sau din .env-ul din rădăcina repo-ului."""

from __future__ import annotations

import os
from pathlib import Path

from dotenv import load_dotenv
from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

REPO_ROOT = Path(__file__).resolve().parents[2]
load_dotenv(REPO_ROOT / ".env")  # nu suprascrie variabilele deja setate în mediu


def database_url() -> str:
    url = os.environ.get("DATABASE_URL")
    if not url:
        raise RuntimeError(
            "Lipsește DATABASE_URL, de ex. postgresql://app:parola@localhost:5433/mealplanner "
            f"(setează-l în mediu sau în {REPO_ROOT / '.env'})"
        )
    return url


def create_pool() -> ConnectionPool:
    return ConnectionPool(
        database_url(),
        min_size=1,
        max_size=5,
        kwargs={"row_factory": dict_row, "autocommit": True},
        open=True,
    )
