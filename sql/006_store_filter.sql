-- Filtrarea pe magazin: produsul ales pentru un ingredient și costul rețetei depind de lanțul ales.
--
-- Până aici, ingredient_detail alegea produsul median dintre TOATE produsele confirmate, din orice lanț.
-- Acum ambele view-uri au un rând pentru fiecare lanț din catalog.store_chain, cu coloana `chain`
-- (catalog.store_chain.code, ex. 'lidl_ro') la final:
--   planner.ingredient_detail   un rând per (ingredient, lanț); produsul doar din acel lanț
--   planner.recipe_detail       un rând per (rețetă, lanț); costul din produsele acelui lanț
--
-- Cine le citește TREBUIE să filtreze pe `chain`, altfel primește fiecare rețetă de câte ori sunt
-- lanțuri (backend-ul o face mereu: WHERE chain = %(store)s, vezi backend/app/queries.py).
-- Un lanț fără produse are rânduri cu produs/cost NULL (cost_complete = false), nu dispare.
--
-- Pe o bază existentă rulează manual:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -1 -f sql/006_store_filter.sql

-- ------------------------------------------------------------- ingrediente

-- Ca în 003, cu CROSS JOIN pe lanțuri și filtrul pf.chain = sc.code în alegerea produsului.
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
       best.category        AS store_category,
       best.size_raw,
       best.pack_qty,
       best.pack_unit,
       best.sold_by_weight,
       best.is_organic,
       best.price_ron,
       best.price_per_unit,
       best.per_unit,
       best.price_since,
       round(best.price_per_default_unit, 6) AS price_per_default_unit,
       coalesce(best.matched_products, 0) AS matched_products,
       sc.code              AS chain
FROM planner.ingredient i
CROSS JOIN catalog.store_chain sc
LEFT JOIN planner.ingredient_nutrition n ON n.ingredient_id = i.id
LEFT JOIN LATERAL (
  SELECT ranked.*
  FROM (
  SELECT c.*,
         count(*) OVER ()                       AS matched_products,
         count(c.price_per_default_unit) OVER () AS priced_products,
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
      AND pf.chain = sc.code
  ) c
  ) ranked
  WHERE ranked.price_rank = ranked.priced_products / 2 + 1
) best ON true;

-- ---------------------------------------------------------------- rețete

-- Ca în 005, cu CROSS JOIN pe lanțuri: ingredientele unei rețete vin din ingredient_detail-ul aceluiași lanț.
CREATE OR REPLACE VIEW planner.recipe_detail AS
WITH line AS (
  SELECT ri.*,
         d.is_pantry,
         d.chain,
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
       coalesce(agg.cost_complete, false)                                 AS cost_complete,
       r.kcal_per_serving,
       r.protein_g_per_serving,
       r.fat_g_per_serving,
       r.carbs_g_per_serving,
       r.fiber_g_per_serving,
       r.nutrition_complete,
       r.nutrition_source,
       r.nutrition_updated_at,
       img.path       AS image_path,
       img.sha256     AS image_sha256,
       img.width      AS image_width,
       img.height     AS image_height,
       sc.code        AS chain
FROM planner.recipe r
CROSS JOIN catalog.store_chain sc
JOIN planner.image img ON img.id = r.image_id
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
    AND c.chain = sc.code
) agg ON true;
