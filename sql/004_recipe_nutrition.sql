-- Valori nutriționale estimate pe rețetă (per porție).
--
-- Estimarea se face din ingrediente: cantitatea fiecărui rând obligatoriu e convertită în grame
-- (prin grams_per_piece / grams_per_ml) și înmulțită cu valorile la 100 g din planner.ingredient_nutrition.
-- Rezultatul se stochează pe rețetă, ca să poată fi și corectat manual (nutrition_source = 'manual')
-- fără să fie suprascris de o recalculare.
--
-- Pe o bază existentă rulează manual:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -1 -f sql/004_recipe_nutrition.sql
-- După ce se modifică ingredientele unei rețete sau nutriția lor:
--   SELECT planner.estimate_recipe_nutrition();        -- toate rețetele (cele cu sursa 'manual' rămân)
--   SELECT planner.estimate_recipe_nutrition(42);      -- doar rețeta 42

-- ------------------------------------------------------------------ coloane

ALTER TABLE planner.recipe
  ADD COLUMN kcal_per_serving      numeric(7,1) CHECK (kcal_per_serving >= 0),
  ADD COLUMN protein_g_per_serving numeric(6,1) CHECK (protein_g_per_serving >= 0),
  ADD COLUMN fat_g_per_serving     numeric(6,1) CHECK (fat_g_per_serving >= 0),
  ADD COLUMN carbs_g_per_serving   numeric(6,1) CHECK (carbs_g_per_serving >= 0),
  ADD COLUMN fiber_g_per_serving   numeric(6,1) CHECK (fiber_g_per_serving >= 0),
  ADD COLUMN nutrition_complete    boolean NOT NULL DEFAULT false,  -- false: un ingredient obligatoriu nu are nutriție sau conversie în grame
  ADD COLUMN nutrition_source      text CHECK (nutrition_source IN ('estimat', 'manual')),
  ADD COLUMN nutrition_updated_at  timestamptz;

-- ---------------------------------------------------------------- estimare

-- Gramele unui rând de rețetă, sau NULL dacă unitatea nu se poate converti.
CREATE FUNCTION planner.recipe_line_grams(
  quantity numeric, unit catalog.base_unit, grams_per_piece numeric, grams_per_ml numeric
) RETURNS numeric
LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE unit
           WHEN 'g'   THEN quantity
           WHEN 'buc' THEN quantity * grams_per_piece
           WHEN 'ml'  THEN quantity * grams_per_ml
         END
$$;

-- Recalculează nutriția estimată (toate rețetele sau doar una). Rețetele cu nutrition_source = 'manual'
-- nu se ating. Întoarce numărul de rețete actualizate.
CREATE FUNCTION planner.estimate_recipe_nutrition(p_recipe_id int DEFAULT NULL) RETURNS int
LANGUAGE sql AS $$
  WITH line AS (
    SELECT ri.recipe_id,
           planner.recipe_line_grams(ri.quantity, ri.unit, i.grams_per_piece, i.grams_per_ml) / 100 AS hg,
           n.kcal_100g, n.protein_100g, n.fat_100g, n.carbs_100g, n.fiber_100g
    FROM planner.recipe_ingredient ri
    JOIN planner.ingredient i                 ON i.id = ri.ingredient_id
    LEFT JOIN planner.ingredient_nutrition n  ON n.ingredient_id = ri.ingredient_id
    WHERE NOT ri.is_optional
      AND (p_recipe_id IS NULL OR ri.recipe_id = p_recipe_id)
  ),
  total AS (
    SELECT recipe_id,
           sum(hg * kcal_100g)    AS kcal,
           sum(hg * protein_100g) AS protein,
           sum(hg * fat_100g)     AS fat,
           sum(hg * carbs_100g)   AS carbs,
           sum(hg * fiber_100g)   AS fiber,
           bool_and(hg IS NOT NULL AND kcal_100g IS NOT NULL AND protein_100g IS NOT NULL
                    AND fat_100g IS NOT NULL AND carbs_100g IS NOT NULL) AS complete
    FROM line
    GROUP BY recipe_id
  ),
  updated AS (
    UPDATE planner.recipe r
    SET kcal_per_serving      = round(t.kcal    / r.servings, 0),
        protein_g_per_serving = round(t.protein / r.servings, 1),
        fat_g_per_serving     = round(t.fat     / r.servings, 1),
        carbs_g_per_serving   = round(t.carbs   / r.servings, 1),
        fiber_g_per_serving   = round(t.fiber   / r.servings, 1),
        nutrition_complete    = t.complete,
        nutrition_source      = 'estimat',
        nutrition_updated_at  = now()
    FROM total t
    WHERE r.id = t.recipe_id
      AND r.nutrition_source IS DISTINCT FROM 'manual'
    RETURNING 1
  )
  SELECT count(*)::int FROM updated
$$;

-- Rețetele existente.
SELECT planner.estimate_recipe_nutrition();

-- -------------------------------------------------------------------- view

-- Aceeași definiție ca în 003, cu nutriția adăugată la final (CREATE OR REPLACE permite doar coloane noi la coadă).
CREATE OR REPLACE VIEW planner.recipe_detail AS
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
       coalesce(agg.cost_complete, false)                                 AS cost_complete,
       r.kcal_per_serving,
       r.protein_g_per_serving,
       r.fat_g_per_serving,
       r.carbs_g_per_serving,
       r.fiber_g_per_serving,
       r.nutrition_complete,
       r.nutrition_source,
       r.nutrition_updated_at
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
