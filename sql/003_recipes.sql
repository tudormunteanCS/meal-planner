-- Rețete și ingrediente cu datele de produs de care are nevoie planificatorul.
--
-- Modelul:
--   planner.ingredient          ingredientul generic ('ceapa'), independent de magazin
--   planner.product_ingredient  ce produse din catalog îl acoperă (din 001)
--   planner.recipe              rețeta
--   planner.recipe_ingredient   lista de ingrediente a rețetei, în ordine
--
-- Obiectele „complete” sunt view-uri, ca prețurile să fie mereu cele curente:
--   planner.ingredient_detail   ingredient + nutriție + cel mai ieftin produs potrivit, cu preț
--   planner.recipe_detail       rețetă + ingrediente (JSON, fiecare cu ingredient_detail) + cost estimat
--
-- Pe o bază existentă (volumul nu e gol) rulează manual:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -1 -f sql/003_recipes.sql

-- -------------------------------------------------------------- ingredient

ALTER TABLE planner.ingredient
  ADD COLUMN grams_per_ml numeric(6,3) CHECK (grams_per_ml > 0),  -- densitate: 0.92 pentru ulei, ca ml <-> g să fie convertibile
  ADD COLUMN aliases      text[] NOT NULL DEFAULT '{}',           -- {'rosii','tomate'}: denumiri normalizate, pentru potrivirea cu produsele
  ADD COLUMN is_pantry    boolean NOT NULL DEFAULT false,         -- sare, piper, ulei: presupuse în cămară, nu intră automat pe lista de cumpărături
  ADD CONSTRAINT ingredient_grams_per_piece_positive CHECK (grams_per_piece > 0);

-- ------------------------------------------------------------------ rețete

CREATE TABLE planner.recipe (
  id            serial PRIMARY KEY,
  slug          text UNIQUE NOT NULL,              -- 'paste-cu-ton'
  name_ro       text NOT NULL,                     -- 'Paste cu ton și roșii'
  description   text,
  servings      smallint NOT NULL CHECK (servings > 0),  -- cantitățile din recipe_ingredient sunt pentru atâtea porții
  prep_minutes  smallint CHECK (prep_minutes >= 0),
  cook_minutes  smallint CHECK (cook_minutes >= 0),
  steps         text[] NOT NULL DEFAULT '{}',      -- pașii de preparare, în ordine
  tags          text[] NOT NULL DEFAULT '{}',      -- 'vegetarian', 'rapid', 'fara-gluten'
  source        text,                              -- URL sau 'manual'
  is_active     boolean NOT NULL DEFAULT true,     -- false = nu mai e propusă în planuri
  created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX recipe_tags ON planner.recipe USING gin (tags);

CREATE TABLE planner.recipe_ingredient (
  recipe_id      int NOT NULL REFERENCES planner.recipe(id) ON DELETE CASCADE,
  position       smallint NOT NULL CHECK (position > 0),   -- ordinea din listă; același ingredient poate apărea de două ori (aluat + sos)
  ingredient_id  int NOT NULL REFERENCES planner.ingredient(id),
  quantity       numeric(10,2) NOT NULL CHECK (quantity > 0),
  unit           catalog.base_unit NOT NULL,               -- se convertește în default_unit-ul ingredientului prin grams_per_piece / grams_per_ml
  display_text   text,                                     -- '2 linguri', 'un vârf de cuțit': ce vede utilizatorul, dacă e setat
  preparation    text,                                     -- 'tocată mărunt'
  is_optional    boolean NOT NULL DEFAULT false,
  PRIMARY KEY (recipe_id, position)
);
CREATE INDEX recipe_ingredient_ingredient ON planner.recipe_ingredient (ingredient_id);

-- ------------------------------------------------------------------- views

-- Ingredientul cu tot ce trebuie despre produs: nutriție, produsul median (după prețul pe unitatea
-- ingredientului) dintre potrivirile confirmate (activ, alimentar, cu preț curent) și prețul lui.
-- Mediana, nu minimul: nimeni nu cumpără mereu cele mai ieftine paste / cel mai ieftin orez.
-- La număr par de produse se ia cel de deasupra mijlocului (din 2 produse, cel mai scump),
-- ca prețul să fie un produs real din raft, nu o medie.
-- Câmpurile de produs sunt NULL până când ingredientul are cel puțin o potrivire confirmată.
-- Pe o bază existentă se poate reaplica doar acest view (coloanele nu s-au schimbat).
CREATE OR REPLACE VIEW planner.ingredient_detail AS
SELECT i.id,
       i.slug,
       i.name_ro,
       i.default_unit,
       i.grams_per_piece,
       i.grams_per_ml,
       i.aliases,
       i.is_pantry,
       n.kcal_100g,
       n.protein_100g,
       n.fat_100g,
       n.carbs_100g,
       n.fiber_100g,
       best.product_id,
       best.product_name,
       best.brand,
       best.category        AS store_category,       -- raionul, pentru gruparea listei de cumpărături
       best.size_raw,
       best.pack_qty,
       best.pack_unit,
       best.sold_by_weight,
       best.is_organic,
       best.price_ron,                                -- prețul unui pachet (sau al unui kg la 'per kg')
       best.price_per_unit,
       best.per_unit,
       best.price_since,
       round(best.price_per_default_unit, 6) AS price_per_default_unit,  -- RON pe g / ml / buc, aceeași unitate ca default_unit
       coalesce(best.matched_products, 0) AS matched_products
FROM planner.ingredient i
LEFT JOIN planner.ingredient_nutrition n ON n.ingredient_id = i.id
LEFT JOIN LATERAL (
  SELECT ranked.*
  FROM (
  SELECT c.*,
         count(*) OVER ()                       AS matched_products,
         count(c.price_per_default_unit) OVER () AS priced_products,  -- doar cele cu preț convertibil
         row_number() OVER (ORDER BY c.price_per_default_unit NULLS LAST, c.price_ron) AS price_rank
  FROM (
    SELECT pf.id AS product_id,
           pf.name_raw AS product_name,
           p.brand,
           pf.category,
           pf.size_raw,
           pf.pack_qty,
           pf.pack_unit,
           p.sold_by_weight,
           pf.is_organic,
           pf.price_ron,
           pf.price_per_unit,
           pf.per_unit,
           pf.price_since,
           CASE
             WHEN i.default_unit = 'g'   AND pf.per_unit = 'kg'  THEN pf.price_per_unit / 1000
             WHEN i.default_unit = 'ml'  AND pf.per_unit = 'l'   THEN pf.price_per_unit / 1000
             WHEN i.default_unit = 'buc' AND pf.per_unit = 'buc' THEN pf.price_per_unit
             WHEN i.default_unit = 'g'   AND pf.per_unit = 'buc' THEN pf.price_per_unit / i.grams_per_piece
             WHEN i.default_unit = 'buc' AND pf.per_unit = 'kg'  THEN pf.price_per_unit * i.grams_per_piece / 1000
             WHEN i.default_unit = 'g'   AND pf.per_unit = 'l'   THEN pf.price_per_unit / 1000 / i.grams_per_ml
             WHEN i.default_unit = 'ml'  AND pf.per_unit = 'kg'  THEN pf.price_per_unit / 1000 * i.grams_per_ml
           END AS price_per_default_unit
    FROM planner.product_ingredient pi
    JOIN catalog.product_food pf ON pf.id = pi.product_id
    JOIN catalog.product p       ON p.id = pi.product_id
    WHERE pi.ingredient_id = i.id
      AND pi.confirmed
  ) c
  ) ranked
  -- mediana: 1 produs -> 1, 2 -> 2, 3 -> 2, 4 -> 3, 5 -> 3; fără preț convertibil -> primul (preț NULL)
  WHERE ranked.price_rank = ranked.priced_products / 2 + 1
) best ON true;

-- Rețeta cu lista de ingrediente. Fiecare element din `ingredients` are câmpurile rândului
-- (cantitate, unitate, text afișat) și obiectul complet `ingredient` din ingredient_detail.
-- Costul e estimat proporțional cu cantitatea folosită (nu cu pachetele întregi cumpărate);
-- cost_complete = false dacă un ingredient obligatoriu nu are încă preț sau conversie de unitate.
CREATE VIEW planner.recipe_detail AS
WITH line AS (
  SELECT ri.*,
         d.is_pantry,
         CASE
           WHEN ri.unit = d.default_unit              THEN ri.quantity
           WHEN ri.unit = 'buc' AND d.default_unit = 'g'   THEN ri.quantity * d.grams_per_piece
           WHEN ri.unit = 'g'   AND d.default_unit = 'buc' THEN ri.quantity / d.grams_per_piece
           WHEN ri.unit = 'ml'  AND d.default_unit = 'g'   THEN ri.quantity * d.grams_per_ml
           WHEN ri.unit = 'g'   AND d.default_unit = 'ml'  THEN ri.quantity / d.grams_per_ml
           WHEN ri.unit = 'buc' AND d.default_unit = 'ml'  THEN ri.quantity * d.grams_per_piece / d.grams_per_ml
           WHEN ri.unit = 'ml'  AND d.default_unit = 'buc' THEN ri.quantity * d.grams_per_ml / d.grams_per_piece
         END AS quantity_default_unit,
         to_jsonb(d) AS ingredient
  FROM planner.recipe_ingredient ri
  JOIN planner.ingredient_detail d ON d.id = ri.ingredient_id
),
costed AS (
  SELECT line.*,
         round(quantity_default_unit * (ingredient->>'price_per_default_unit')::numeric, 2) AS estimated_cost_ron
  FROM line
)
SELECT r.id,
       r.slug,
       r.name_ro,
       r.description,
       r.servings,
       r.prep_minutes,
       r.cook_minutes,
       r.steps,
       r.tags,
       r.source,
       r.is_active,
       coalesce(agg.ingredients, '[]'::jsonb)                             AS ingredients,
       agg.estimated_cost_ron,
       round(agg.estimated_cost_ron / r.servings, 2)                       AS estimated_cost_per_serving_ron,
       coalesce(agg.cost_complete, false)                                 AS cost_complete
FROM planner.recipe r
LEFT JOIN LATERAL (
  SELECT jsonb_agg(
           jsonb_build_object(
             'position',              c.position,
             'quantity',              c.quantity,
             'unit',                  c.unit,
             'quantity_default_unit', round(c.quantity_default_unit, 2),
             'display_text',          c.display_text,
             'preparation',           c.preparation,
             'is_optional',           c.is_optional,
             'estimated_cost_ron',    c.estimated_cost_ron,
             'ingredient',            c.ingredient
           ) ORDER BY c.position)                                          AS ingredients,
         sum(c.estimated_cost_ron) FILTER (WHERE NOT c.is_optional)        AS estimated_cost_ron,
         bool_and(c.estimated_cost_ron IS NOT NULL) FILTER (WHERE NOT c.is_optional) AS cost_complete
  FROM costed c
  WHERE c.recipe_id = r.id
) agg ON true;
