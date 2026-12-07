"""lidl-ingest: comenzile pipeline-ului.

  lidl-ingest extract   data/lidl/x.pdf --out rows.csv           PDF -> CSV brut (fără bază)
  lidl-ingest normalize data/lidl/x.pdf --report [--out n.csv]   statistici + rânduri problematice (fără bază)
  lidl-ingest run       data/lidl/x.pdf --valid-from 2026-12-07 --dry-run   până la validare (doar ingest)
  lidl-ingest run       data/lidl/x.pdf --valid-from 2026-12-07             pipeline complet (ingest + catalog)
  lidl-ingest publish   RUN_ID                                    publică o rulare validată (ex. după dry-run)

Conexiunea vine din DATABASE_URL (mediu sau .env).
"""

from __future__ import annotations

import argparse
import csv
import json
import sys
from dataclasses import asdict
from datetime import date
from pathlib import Path

from .extract import extract
from .normalize import NormalizedRow, normalize_rows, summarize
from .validate import Gate, gates_json, passed, validate


# ------------------------------------------------------------------- afișare

def _print_gates(gates: list[Gate]) -> None:
    for g in gates:
        print(f"  [{'ok' if g.ok else 'EȘUAT'}] {g.name}: {g.detail}")


def _print_summary(summary: dict) -> None:
    s = summary["size_status"]
    print(f"  rânduri:            {summary['rows']}")
    print(f"  categorii:          {summary['categories']}")
    print(f"  gramaj ok:          {s.get('ok', 0)}")
    print(f"  vândut la kg:       {s.get('by_weight', 0)}")
    print(f"  multipack:          {s.get('multipack', 0)}")
    print(f"  ambiguu:            {s.get('ambiguous', 0)}")
    print(f"  neparsabil:         {s.get('unparsed', 0)}")
    print(f"  gramaj inutilizabil: {summary['size_unusable_pct']}%")
    print(f"  rânduri cu erori:   {summary['rows_with_errors']}")
    print(f"  bio:                {summary['organic']}")
    print(f"  chei cu variante:   {summary['keys_with_variants']}")
    print(f"  prețuri:            {summary['price_min']} – {summary['price_max']} RON")


def _print_publish(stats: dict) -> None:
    labels = {
        "rows_published": "rânduri publicate",
        "rows_rejected": "rânduri respinse (cu erori)",
        "categories_new": "categorii noi",
        "products_new": "produse noi",
        "products_seen_again": "produse existente",
        "prices_new": "prețuri noi",
        "prices_changed": "prețuri schimbate",
        "prices_unchanged": "prețuri neschimbate",
        "products_missing": "produse lipsă în fișier",
        "products_deactivated": "produse dezactivate (2 lipsuri)",
    }
    for key, label in labels.items():
        print(f"  {label + ':':34} {stats.get(key, 0)}")


# ------------------------------------------------------------------- comenzi

def cmd_extract(args) -> int:
    result = extract(args.pdf)
    out = Path(args.out)
    with out.open("w", newline="", encoding="utf-8") as fh:
        writer = csv.writer(fh)
        writer.writerow(["page_no", "row_no", "name", "size", "category", "price"])
        for r in result.rows:
            writer.writerow([r.page_no, r.row_no, r.name, r.size, r.category, r.price])
    print(f"{len(result.rows)} rânduri din {result.pages} pagini ({result.headers} antete, "
          f"{result.empty_rows} rânduri goale sărite) -> {out}")
    for problem in result.problems:
        print(f"  atenție: {problem}")
    return 0 if result.headers == result.pages and not result.problems else 1


def _write_normalized_csv(rows: list[NormalizedRow], path: Path) -> None:
    fields = [k for k in asdict(rows[0]).keys()] if rows else []
    with path.open("w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=fields)
        writer.writeheader()
        for r in rows:
            data = asdict(r)
            data["extra"] = json.dumps(data["extra"], ensure_ascii=False)
            data["errors"] = ";".join(data["errors"])
            writer.writerow(data)


def cmd_normalize(args) -> int:
    result = extract(args.pdf)
    rows = normalize_rows(result.rows)
    print(f"{args.pdf}: {result.pages} pagini, {result.headers} antete")
    _print_summary(summarize(rows))
    if args.report:
        problems = [r for r in rows if r.errors or r.size_status in ("ambiguous", "unparsed")]
        print(f"\nRânduri problematice ({len(problems)}):")
        for r in problems:
            why = ",".join(r.errors) or r.size_status
            print(f"  p{r.page_no:>2} #{r.row_no:<5} {why:<10} {r.size_raw!r:<34} {r.name_raw}")
        variants = [r for r in rows if r.variant_no > 1]
        print(f"\nVariante (același nume + gramaj + categorie): {len(variants)}")
        for r in variants:
            print(f"  #{r.row_no:<5} v{r.variant_no} {r.name_raw} | {r.size_raw} | {r.price_raw}")
    if args.out:
        _write_normalized_csv(rows, Path(args.out))
        print(f"\n-> {args.out}")
    return 0


def cmd_run(args) -> int:
    from . import db

    pdf = Path(args.pdf)
    valid_from = args.valid_from or date.today()
    sha = db.sha256_file(pdf)

    with db.connect() as conn:
        existing = db.find_source_file(conn, sha)
        if existing and existing.published_run_id:
            print(f"Nimic nou: fișierul a fost publicat deja în rularea #{existing.published_run_id} (sha256 {sha[:12]}…).")
            return 0

        # 1. înregistrare fișier + rulare
        source_file_id = db.register_file(conn, pdf, sha, valid_from)
        run_id = db.start_run(conn, source_file_id)
        conn.commit()
        print(f"Rularea #{run_id}: {pdf} (valabil din {valid_from}, sha256 {sha[:12]}…)")

        # 2–4. extragere, staging, normalizare
        try:
            extracted = extract(pdf)
        except Exception as exc:  # PDF corupt sau alt format
            db.set_run(conn, run_id, "failed", {"error": f"extract: {exc}"}, finished=True)
            conn.commit()
            print(f"EȘUAT la extragere: {exc}", file=sys.stderr)
            return 1
        rows = normalize_rows(extracted.rows)
        db.write_staging(conn, run_id, rows)
        summary = summarize(rows)
        stats = {
            "extract": extracted.stats(),
            "normalize": summary,
            "rows_valid": sum(1 for r in rows if not r.errors),
        }
        db.set_run(conn, run_id, "parsed", stats)
        conn.commit()
        print(f"\nExtragere și normalizare ({len(rows)} rânduri în ingest.staging_row):")
        _print_summary(summary)

        # 5. validare
        gates = validate(extracted, rows, valid_from, db.previous_publish(conn))
        stats["gates"] = gates_json(gates)
        print("\nValidare:")
        _print_gates(gates)
        if not passed(gates):
            db.set_run(conn, run_id, "failed", stats, finished=True)
            conn.commit()
            print(f"\nRularea #{run_id} a eșuat la validare; catalog nu a fost modificat.", file=sys.stderr)
            return 1
        db.set_run(conn, run_id, "validated", stats, finished=args.dry_run)
        conn.commit()

        if args.dry_run:
            print(f"\nDry-run: rularea #{run_id} e validată, catalog nu a fost modificat. "
                  f"Publică cu: lidl-ingest publish {run_id}")
            return 0

        # 6. publicare
        return _publish(conn, run_id, source_file_id, valid_from, stats)


def _publish(conn, run_id: int, source_file_id: int, valid_from: date, stats: dict) -> int:
    import psycopg

    from . import db
    from .publish import PublishError, publish

    try:
        result = publish(conn, run_id, source_file_id, valid_from)
    except (PublishError, psycopg.Error) as exc:
        conn.rollback()
        stats["error"] = f"publish: {exc}"
        db.set_run(conn, run_id, "failed", stats, finished=True)
        conn.commit()
        print(f"EȘUAT la publicare: {exc}", file=sys.stderr)
        return 1
    stats["publish"] = result
    db.set_run(conn, run_id, "published", stats, finished=True)
    conn.commit()
    print(f"\nPublicat (rularea #{run_id}, prețuri valabile din {valid_from}):")
    _print_publish(result)
    return 0


def cmd_publish(args) -> int:
    from . import db

    with db.connect() as conn:
        run = db.get_run(conn, args.run_id)
        if run is None:
            print(f"Rularea #{args.run_id} nu există.", file=sys.stderr)
            return 1
        if run.status != "validated":
            print(f"Rularea #{run.id} are statusul '{run.status}'; se pot publica doar rulările 'validated'.",
                  file=sys.stderr)
            return 1
        published = conn.execute(
            "SELECT id FROM ingest.ingest_run WHERE source_file_id = %s AND status = 'published'",
            (run.source_file_id,),
        ).fetchone()
        if published:
            print(f"Fișierul rulării #{run.id} a fost publicat deja în rularea #{published[0]}.", file=sys.stderr)
            return 1
        previous = db.previous_publish(conn)
        if previous and run.valid_from < previous.valid_from:
            print(f"Rularea #{run.id} e valabilă din {run.valid_from}, înainte de ultima publicare "
                  f"({previous.valid_from}).", file=sys.stderr)
            return 1
        return _publish(conn, run.id, run.source_file_id, run.valid_from, dict(run.stats))


# ---------------------------------------------------------------------- main

def _date(text: str) -> date:
    try:
        return date.fromisoformat(text)
    except ValueError:
        raise argparse.ArgumentTypeError(f"dată invalidă: {text!r} (format AAAA-LL-ZZ)")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="lidl-ingest", description="Ingestia listei de prețuri Lidl în Postgres.")
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("extract", help="PDF -> CSV cu rândurile brute (nu scrie în bază)")
    p.add_argument("pdf")
    p.add_argument("--out", default="rows.csv")
    p.set_defaults(func=cmd_extract)

    p = sub.add_parser("normalize", help="extrage + normalizează și afișează statistici (nu scrie în bază)")
    p.add_argument("pdf")
    p.add_argument("--report", action="store_true", help="listează rândurile problematice și variantele")
    p.add_argument("--out", help="scrie rândurile normalizate într-un CSV")
    p.set_defaults(func=cmd_normalize)

    p = sub.add_parser("run", help="pipeline-ul complet: ingest și, fără --dry-run, catalog")
    p.add_argument("pdf")
    p.add_argument("--valid-from", type=_date, help="data de la care sunt valabile prețurile (implicit azi)")
    p.add_argument("--dry-run", action="store_true", help="oprește după validare; catalog nu se modifică")
    p.set_defaults(func=cmd_run)

    p = sub.add_parser("publish", help="publică o rulare validată (de ex. după --dry-run)")
    p.add_argument("run_id", type=int)
    p.set_defaults(func=cmd_publish)
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
