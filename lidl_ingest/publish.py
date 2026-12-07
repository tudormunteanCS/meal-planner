"""staging -> catalog. Toate instrucțiunile rulează în tranzacția apelantului;
dacă una eșuează, catalog rămâne neatins.

Pașii:
  1. categoriile noi (is_food = NULL până le clasifici)
  2. upsert în catalog.product pe (chain_id, product_key, variant_no)
  3. prețuri: cele schimbate se închid (valid_to = data rulării) și se inserează cele noi
  4. produsele care lipsesc: missed_runs + 1; la a doua lipsă consecutivă devin inactive
     și prețul curent se închide
"""

from __future__ import annotations

from datetime import date

import psycopg

CHAIN_CODE = "lidl_ro"

_RUN_ROWS = """
CREATE TEMP TABLE run_rows ON COMMIT DROP AS
SELECT s.row_no,
       s.name_raw,
       s.size_raw,
       s.category_raw,
       p->>'name_normalized'                  AS name_normalized,
       p->>'category_normalized'              AS category_normalized,
       p->>'product_key'                      AS product_key,
       (p->>'variant_no')::smallint           AS variant_no,
       (p->>'size_status')::catalog.size_status AS size_status,
       (p->>'sold_by_weight')::boolean        AS sold_by_weight,
       (p->>'pack_qty')::numeric(10,3)        AS pack_qty,
       (p->>'pack_unit')::catalog.base_unit   AS pack_unit,
       p->>'pack_label'                       AS pack_label,
       (p->>'multipack_count')::smallint      AS multipack_count,
       (p->>'is_organic')::boolean            AS is_organic,
       coalesce(p->'extra', '{}'::jsonb)      AS extra,
       (p->>'price_ron')::numeric(10,2)       AS price_ron,
       (p->>'price_per_unit')::numeric(10,4)  AS price_per_unit,
       p->>'per_unit'                         AS per_unit
FROM ingest.staging_row s
CROSS JOIN LATERAL (SELECT s.parsed AS p) x
WHERE s.run_id = %(run)s AND s.errors = '{}'
"""

_CATEGORIES = """
WITH ins AS (
  INSERT INTO catalog.category (chain_id, name, name_normalized)
  SELECT DISTINCT ON (category_normalized) %(chain)s, category_raw, category_normalized
  FROM run_rows
  ORDER BY category_normalized, row_no
  ON CONFLICT (chain_id, name_normalized) DO NOTHING
  RETURNING 1
)
SELECT count(*) FROM ins
"""

_PRODUCTS = """
WITH up AS (
  INSERT INTO catalog.product AS p (
    chain_id, category_id, product_key, variant_no, name_raw, name_normalized, size_raw, size_status,
    sold_by_weight, pack_qty, pack_unit, pack_label, multipack_count, is_organic, extra,
    first_seen_at, last_seen_at)
  SELECT %(chain)s, c.id, r.product_key, r.variant_no, r.name_raw, r.name_normalized, r.size_raw, r.size_status,
         r.sold_by_weight, r.pack_qty, r.pack_unit, r.pack_label, r.multipack_count, r.is_organic, r.extra,
         %(day)s, %(day)s
  FROM run_rows r
  JOIN catalog.category c ON c.chain_id = %(chain)s AND c.name_normalized = r.category_normalized
  ON CONFLICT (chain_id, product_key, variant_no) DO UPDATE SET
    category_id     = EXCLUDED.category_id,
    name_raw        = EXCLUDED.name_raw,
    name_normalized = EXCLUDED.name_normalized,
    size_raw        = EXCLUDED.size_raw,
    size_status     = EXCLUDED.size_status,
    sold_by_weight  = EXCLUDED.sold_by_weight,
    pack_qty        = EXCLUDED.pack_qty,
    pack_unit       = EXCLUDED.pack_unit,
    pack_label      = EXCLUDED.pack_label,
    multipack_count = EXCLUDED.multipack_count,
    is_organic      = EXCLUDED.is_organic,
    extra           = EXCLUDED.extra,
    first_seen_at   = LEAST(p.first_seen_at, EXCLUDED.first_seen_at),
    last_seen_at    = GREATEST(p.last_seen_at, EXCLUDED.last_seen_at),
    missed_runs     = 0,
    is_active       = true
  RETURNING (xmax = 0) AS inserted
)
SELECT count(*) FILTER (WHERE inserted), count(*) FILTER (WHERE NOT inserted) FROM up
"""

_RUN_PRICES = """
CREATE TEMP TABLE run_prices ON COMMIT DROP AS
SELECT p.id           AS product_id,
       r.price_ron,
       r.price_per_unit,
       r.per_unit,
       cur.id         AS cur_id,
       cur.price_ron  AS cur_price,
       cur.valid_from AS cur_from
FROM run_rows r
JOIN catalog.product p
  ON p.chain_id = %(chain)s AND p.product_key = r.product_key AND p.variant_no = r.variant_no
LEFT JOIN catalog.price_observation cur ON cur.product_id = p.id AND cur.valid_to IS NULL
"""

# prețul de azi s-a schimbat chiar în ziua în care a fost publicat (republicare cu aceeași dată)
_PRICES_SAME_DAY = """
UPDATE catalog.price_observation po
SET price_ron = rp.price_ron, price_per_unit = rp.price_per_unit, per_unit = rp.per_unit,
    source_file_id = %(source_file)s
FROM run_prices rp
WHERE po.id = rp.cur_id AND rp.cur_from = %(day)s AND rp.cur_price <> rp.price_ron
"""

_PRICES_CLOSE = """
UPDATE catalog.price_observation po
SET valid_to = %(day)s
FROM run_prices rp
WHERE po.id = rp.cur_id AND rp.cur_from < %(day)s AND rp.cur_price <> rp.price_ron
"""

_PRICES_INSERT = """
INSERT INTO catalog.price_observation (product_id, price_ron, price_per_unit, per_unit, valid_from, source_file_id)
SELECT product_id, price_ron, price_per_unit, per_unit, %(day)s, %(source_file)s
FROM run_prices
WHERE cur_id IS NULL OR (cur_from < %(day)s AND cur_price <> price_ron)
"""

# același preț, dar prețul pe unitate s-a recalculat (ex. normalizarea gramajului s-a îmbunătățit)
_PRICES_REFRESH_UNIT = """
UPDATE catalog.price_observation po
SET price_per_unit = rp.price_per_unit, per_unit = rp.per_unit
FROM run_prices rp
WHERE po.id = rp.cur_id AND rp.cur_price = rp.price_ron
  AND (po.price_per_unit, po.per_unit) IS DISTINCT FROM (rp.price_per_unit, rp.per_unit)
"""

_MISSING = """
WITH missing AS (
  UPDATE catalog.product p
  SET missed_runs = p.missed_runs + 1,
      is_active   = p.missed_runs + 1 < 2
  WHERE p.chain_id = %(chain)s AND p.is_active
    AND NOT EXISTS (SELECT 1 FROM run_rows r WHERE r.product_key = p.product_key AND r.variant_no = p.variant_no)
  RETURNING p.id, p.is_active
), closed AS (
  UPDATE catalog.price_observation po
  SET valid_to = %(day)s
  FROM missing m
  WHERE po.product_id = m.id AND NOT m.is_active AND po.valid_to IS NULL AND po.valid_from < %(day)s
  RETURNING 1
)
SELECT (SELECT count(*) FROM missing),
       (SELECT count(*) FROM missing WHERE NOT is_active),
       (SELECT count(*) FROM closed)
"""


class PublishError(RuntimeError):
    pass


def publish(conn: psycopg.Connection, run_id: int, source_file_id: int, day: date) -> dict:
    chain = conn.execute("SELECT id FROM catalog.store_chain WHERE code = %s", (CHAIN_CODE,)).fetchone()
    if chain is None:
        raise PublishError(f"lanțul '{CHAIN_CODE}' lipsește din catalog.store_chain (rulează sql/002_seed.sql)")
    params = {"run": run_id, "chain": chain[0], "day": day, "source_file": source_file_id}

    with conn.cursor() as cur:
        cur.execute(_RUN_ROWS, params)
        rows_published = cur.rowcount
        rows_rejected = cur.execute(
            "SELECT count(*) FROM ingest.staging_row WHERE run_id = %(run)s AND errors <> '{}'", params
        ).fetchone()[0]

        categories_new = cur.execute(_CATEGORIES, params).fetchone()[0]
        products_new, products_seen_again = cur.execute(_PRODUCTS, params).fetchone()

        cur.execute(_RUN_PRICES, params)
        future = cur.execute("SELECT count(*) FROM run_prices WHERE cur_from > %(day)s", params).fetchone()[0]
        if future:
            raise PublishError(f"{future} produse au deja un preț valabil după {day}; folosește o dată mai nouă")
        counts = cur.execute(
            """
            SELECT count(*) FILTER (WHERE cur_id IS NULL),
                   count(*) FILTER (WHERE cur_id IS NOT NULL AND cur_price <> price_ron),
                   count(*) FILTER (WHERE cur_id IS NOT NULL AND cur_price = price_ron)
            FROM run_prices
            """
        ).fetchone()
        cur.execute(_PRICES_SAME_DAY, params)
        cur.execute(_PRICES_CLOSE, params)
        cur.execute(_PRICES_INSERT, params)
        cur.execute(_PRICES_REFRESH_UNIT, params)

        products_missing, products_deactivated, prices_closed_missing = cur.execute(_MISSING, params).fetchone()

    return {
        "rows_published": rows_published,
        "rows_rejected": rows_rejected,
        "categories_new": categories_new,
        "products_new": products_new,
        "products_seen_again": products_seen_again,
        "prices_new": counts[0],
        "prices_changed": counts[1],
        "prices_unchanged": counts[2],
        "products_missing": products_missing,
        "products_deactivated": products_deactivated,
        "prices_closed_missing": prices_closed_missing,
    }
