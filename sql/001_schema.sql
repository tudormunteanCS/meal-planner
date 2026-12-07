CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS unaccent;

CREATE SCHEMA IF NOT EXISTS catalog;   -- ce vând magazinele și la ce preț
CREATE SCHEMA IF NOT EXISTS ingest;    -- PDF-uri, rulări, date brute
CREATE SCHEMA IF NOT EXISTS planner;   -- ingrediente, rețete, planuri de mese

-- ca interogările să nu mai prefixeze fiecare tabelă (se aplică sesiunilor noi ale userului curent)
ALTER ROLE CURRENT_USER SET search_path = catalog, planner, ingest, public;

CREATE TYPE catalog.base_unit   AS ENUM ('g', 'ml', 'buc');
CREATE TYPE catalog.size_status AS ENUM ('ok', 'multipack', 'by_weight', 'ambiguous', 'unparsed');

-- ------------------------------------------------------------------ ingest

CREATE TABLE ingest.source_file (
  id           bigserial PRIMARY KEY,
  sha256       text UNIQUE NOT NULL,
  storage_path text NOT NULL,
  fetched_at   timestamptz NOT NULL,
  week_of      date NOT NULL             -- data de la care e valabil fișierul (--valid-from; nu apare în PDF)
);

CREATE TABLE ingest.ingest_run (
  id             bigserial PRIMARY KEY,
  source_file_id bigint NOT NULL REFERENCES ingest.source_file(id),
  started_at     timestamptz NOT NULL DEFAULT now(),
  finished_at    timestamptz,
  status         text NOT NULL CHECK (status IN ('parsed', 'validated', 'published', 'failed')),
  stats          jsonb NOT NULL DEFAULT '{}'  -- rânduri, noi, schimbate, dispărute, respinse, porți
);
-- un fișier se publică cel mult o dată; rulările eșuate sau dry-run se pot repeta
CREATE UNIQUE INDEX one_published_run_per_file ON ingest.ingest_run (source_file_id) WHERE status = 'published';

CREATE TABLE ingest.staging_row (
  run_id      bigint NOT NULL REFERENCES ingest.ingest_run(id) ON DELETE CASCADE,
  row_no      int NOT NULL,
  page_no     int NOT NULL,
  name_raw    text, size_raw text, category_raw text, price_raw text,
  parsed      jsonb,                     -- rezultatul normalizării (lidl_ingest/normalize.py)
  errors      text[] NOT NULL DEFAULT '{}',  -- rândurile cu erori nu ajung în catalog
  PRIMARY KEY (run_id, row_no)
);

-- ----------------------------------------------------------------- catalog

CREATE TABLE catalog.store_chain (
  id    smallserial PRIMARY KEY,
  code  text UNIQUE NOT NULL,              -- 'lidl_ro'
  name  text NOT NULL
);

CREATE TABLE catalog.category (
  id               serial PRIMARY KEY,
  chain_id         smallint NOT NULL REFERENCES catalog.store_chain(id),
  name             text NOT NULL,          -- 'Legume si Fructe' (ca în PDF)
  name_normalized  text NOT NULL,          -- 'legume si fructe'
  is_food          boolean,                -- NULL = de clasificat; planificatorul ignoră false și NULL
  UNIQUE (chain_id, name_normalized)
);

CREATE TABLE catalog.product (
  id               bigserial PRIMARY KEY,
  chain_id         smallint NOT NULL REFERENCES catalog.store_chain(id),
  category_id      int REFERENCES catalog.category(id),
  product_key      text NOT NULL,          -- sha1(nume_normalizat | gramaj_normalizat | categorie)
  variant_no       smallint NOT NULL DEFAULT 1,  -- 2 pentru a doua apariție cu același nume + gramaj
  name_raw         text NOT NULL,          -- 'Bio lamai plasa 500g'
  name_normalized  text NOT NULL,          -- 'bio lamai plasa' (fără prefix '- ', cod final, diacritice, gramaj)
  size_raw         text,                   -- 'per kg', '500g', '6x100g'
  size_status      catalog.size_status NOT NULL,
  sold_by_weight   boolean NOT NULL,       -- true pentru 'per kg'
  pack_qty         numeric(10,3),          -- 500 (NULL la 'per kg' și la gramaj neparsabil)
  pack_unit        catalog.base_unit,      -- 'g'
  pack_label       text,                   -- 'foi', 'leg' când unitatea nu e g/ml/buc
  multipack_count  smallint,               -- 6 pentru '6x100g' (pack_qty = 600)
  is_organic       boolean NOT NULL DEFAULT false,
  brand            text,                   -- 'Dole' când poate fi detectat
  extra            jsonb NOT NULL DEFAULT '{}',  -- variante de gramaj, greutate scursă (ATG), alte câmpuri
  first_seen_at    date NOT NULL,
  last_seen_at     date NOT NULL,
  missed_runs      smallint NOT NULL DEFAULT 0,  -- publicări consecutive în care produsul a lipsit
  is_active        boolean NOT NULL DEFAULT true, -- false după 2 publicări lipsă
  UNIQUE (chain_id, product_key, variant_no)
);
CREATE INDEX product_name_trgm ON catalog.product USING gin (name_normalized gin_trgm_ops);
CREATE INDEX product_category ON catalog.product (category_id);

-- Intervalul de valabilitate e [valid_from, valid_to): valid_to este ziua în care a început prețul următor.
CREATE TABLE catalog.price_observation (
  id              bigserial PRIMARY KEY,
  product_id      bigint NOT NULL REFERENCES catalog.product(id),
  price_ron       numeric(10,2) NOT NULL CHECK (price_ron > 0),
  price_per_unit  numeric(10,4),           -- RON / kg, RON / l sau RON / buc; NULL dacă gramajul nu e sigur
  per_unit        text CHECK (per_unit IN ('kg', 'l', 'buc')),
  valid_from      date NOT NULL,
  valid_to        date,                    -- NULL = prețul curent
  source_file_id  bigint NOT NULL REFERENCES ingest.source_file(id),
  CHECK ((price_per_unit IS NULL) = (per_unit IS NULL)),
  CHECK (valid_to IS NULL OR valid_to > valid_from),
  UNIQUE (product_id, valid_from)
);
CREATE UNIQUE INDEX one_current_price ON catalog.price_observation (product_id) WHERE valid_to IS NULL;
CREATE INDEX price_observation_source ON catalog.price_observation (source_file_id);

-- ----------------------------------------------------------------- planner

CREATE TABLE planner.ingredient (
  id              serial PRIMARY KEY,
  slug            text UNIQUE NOT NULL,   -- 'banana'
  name_ro         text NOT NULL,          -- 'Banană'
  default_unit    catalog.base_unit NOT NULL,
  grams_per_piece numeric(8,2)            -- 120 g pentru o banană, ca rețetele în „buc” să fie convertibile
);

CREATE TABLE planner.ingredient_nutrition (
  ingredient_id  int PRIMARY KEY REFERENCES planner.ingredient(id),
  kcal_100g      numeric(7,2),
  protein_100g   numeric(6,2),
  fat_100g       numeric(6,2),
  carbs_100g     numeric(6,2),
  fiber_100g     numeric(6,2),
  source         text                     -- ex. 'USDA FoodData Central', 'Open Food Facts'
);

CREATE TABLE planner.product_ingredient (
  product_id     bigint REFERENCES catalog.product(id),
  ingredient_id  int REFERENCES planner.ingredient(id),
  match_method   text NOT NULL CHECK (match_method IN ('manual', 'rule', 'fuzzy', 'embedding')),
  confidence     numeric(3,2) NOT NULL CHECK (confidence BETWEEN 0 AND 1),
  confirmed      boolean NOT NULL DEFAULT false,
  PRIMARY KEY (product_id, ingredient_id)
);

-- ------------------------------------------------------------------- views

-- Produsele alimentare active, cu prețul curent (pentru verificare în DBeaver și pentru planificator).
CREATE VIEW catalog.product_food AS
SELECT p.id,
       sc.code        AS chain,
       c.name         AS category,
       p.name_raw,
       p.name_normalized,
       p.size_raw,
       p.size_status,
       p.pack_qty,
       p.pack_unit,
       p.is_organic,
       po.price_ron,
       po.price_per_unit,
       po.per_unit,
       po.valid_from  AS price_since,
       p.last_seen_at
FROM catalog.product p
JOIN catalog.store_chain sc ON sc.id = p.chain_id
JOIN catalog.category c     ON c.id = p.category_id
JOIN catalog.price_observation po ON po.product_id = p.id AND po.valid_to IS NULL
WHERE p.is_active AND c.is_food;
