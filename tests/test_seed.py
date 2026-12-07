"""Seed-ul de categorii trebuie să folosească aceeași normalizare ca ingestia."""

import re
from pathlib import Path

from lidl_ingest.normalize import normalize_category

SEED = Path(__file__).resolve().parents[1] / "sql" / "002_seed.sql"
ROW = re.compile(r"\('([^']+)',\s*'([^']+)',\s*(true|false|NULL)\)")


def test_seed_names_match_normalize_category():
    rows = ROW.findall(SEED.read_text(encoding="utf-8"))
    assert len(rows) == 34
    for name, normalized, _ in rows:
        assert normalize_category(name) == normalized, name
