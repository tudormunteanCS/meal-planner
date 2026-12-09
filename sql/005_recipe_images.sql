-- Imaginea fiecărei rețete, obligatorie (recipe.image_id NOT NULL).
--
-- Decizia: în bază stă referința și metadatele imaginii, nu octeții ei.
--   * Fișierul stă în storage (acum backend/static/, servit de FastAPI la /static/; mai târziu un bucket
--     S3/R2 în spatele unui CDN). `path` e cheia relativă din storage, deci mutarea pe CDN schimbă doar
--     prefixul URL-ului din backend, nu datele.
--   * Nu bytea: 30 de poze × ~200 KB ar umfla fiecare backup, WAL-ul și replicile cu megaocteți care nu
--     se schimbă niciodată; API-ul ar trebui să citească blob-ul și să-l streameze prin Python, fără
--     cache HTTP/CDN, iar aplicația (expo-image) cachează oricum după URL.
--   * Ce câștigam cu bytea se păstrează și așa: sha256 verifică integritatea fișierului (și e versiunea
--     din URL, ?v=<sha>, ca o poză înlocuită să nu rămână veche în cache-ul aplicației); width/height dau
--     raportul de aspect fără să descarci poza; author/license/source_url țin atribuirea, obligatorie
--     pentru pozele CC BY / CC BY-SA, în bază, nu doar într-un CREDITS.md.
--   * Tabel separat, nu coloane pe rețetă: atribuirea ține de poză, nu de rețetă; seed-ul poate șterge
--     și reinsera rețete fără să piardă metadatele, iar tabelul poate servi și altor entități (ingrediente).
--
-- Pe o bază existentă rulează manual:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -1 -f sql/005_recipe_images.sql
-- Verificarea fișierelor față de bază (și actualizarea hash-ului după ce înlocuiești o poză):
--   cd backend && uv run python -m app.images [--update]

CREATE TABLE planner.image (
  id          serial PRIMARY KEY,
  path        text UNIQUE NOT NULL CHECK (path ~ '^[a-z0-9][a-z0-9/_-]*\.(jpg|jpeg|png|webp)$'),  -- 'recipes/sarmale.jpg', relativ la storage
  sha256      text NOT NULL CHECK (sha256 ~ '^[0-9a-f]{64}$'),
  width       smallint NOT NULL CHECK (width > 0),
  height      smallint NOT NULL CHECK (height > 0),
  bytes       int NOT NULL CHECK (bytes > 0),
  author      text,                       -- cine trebuie creditat
  license     text NOT NULL,              -- 'CC BY-SA 4.0', 'CC0', 'toate drepturile rezervate'...
  license_url text,
  source_url  text,                       -- de unde a fost luată
  created_at  timestamptz NOT NULL DEFAULT now()
);

-- Pozele rețetelor deja existente (aceleași fișiere ca în backend/static/recipes/).
INSERT INTO planner.image (path, sha256, width, height, bytes, author, license, license_url, source_url) VALUES
  ('recipes/paste-cu-ton-si-rosii.jpg', '021caec2d53f27d0d5aedf500e7099ad2987c3f3310eacd26b76fb0f72497f01', 960, 960, 150522,
   'TheMealDB', 'termenii TheMealDB', NULL,
   'https://www.themealdb.com/meal/52771'),
  ('recipes/omleta-cu-legume-si-telemea.jpg', 'c28a4e599176f679d882d8f07486e02a4d9f24c087dd0316e91c0a45511c2216', 960, 960, 315864,
   'TheMealDB', 'termenii TheMealDB', NULL,
   'https://www.themealdb.com/meal/53159'),
  ('recipes/orez-cu-pui-si-legume.jpg', 'bafad74541369f889f1771bf35156ab9ee4de28d34150eca591e190b6eff873c', 960, 960, 338099,
   'TheMealDB', 'termenii TheMealDB', NULL,
   'https://www.themealdb.com/meal/53367'),
  ('recipes/chili-con-carne.jpg', '23720174d8392676c47df4ec9c4b2b020fa9fa6ba83606b67bc805ed628723a4', 960, 960, 123925,
   'TheMealDB', 'termenii TheMealDB', NULL,
   'https://www.themealdb.com/meal/52826'),
  ('recipes/pui-la-cuptor-cu-cartofi.jpg', '615c2b0a4bb304709cdc461511518a7543f42855d46c059d6b7c2d74d3289a1f', 960, 612, 245656,
   'savoriurbane.com', 'toate drepturile rezervate', NULL,
   'https://savoriurbane.com/wp-content/uploads/2018/11/Pulpe-cu-cartofi-la-cuptor-cea-mai-simpl%C4%83-re%C8%9Bet%C4%83-savori-urbane.jpg'),
  ('recipes/peste-la-cuptor-cu-cartofi.jpg', '90993f929ad4f24912df63a0a37927f5e3d880d8ac608b8f496d98fd8e9a6a86', 960, 720, 287913,
   'Benreis', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0',
   'https://commons.wikimedia.org/wiki/File:Brachsenfilet_Katoffelsalat_Sonne_Bischberg.jpg'),
  ('recipes/risotto-cu-ciuperci.jpg', '5ec3e7dc3bab159586304b315bcc725353d8ceb86d4623f7154ad981066ca613', 960, 641, 126986,
   'Katrin Gilger', 'CC BY-SA 2.0', 'https://creativecommons.org/licenses/by-sa/2.0',
   'https://commons.wikimedia.org/wiki/File:Mushroom_Risotto_(4790048714).jpg');

ALTER TABLE planner.recipe ADD COLUMN image_id int REFERENCES planner.image(id);

UPDATE planner.recipe r
SET image_id = i.id
FROM planner.image i
WHERE i.path = 'recipes/' || r.slug || '.jpg';

-- Pică dacă o rețetă existentă n-are poză: adaug-o în INSERT-ul de mai sus.
ALTER TABLE planner.recipe ALTER COLUMN image_id SET NOT NULL;
CREATE INDEX recipe_image ON planner.recipe (image_id);

-- -------------------------------------------------------------------- view

-- Ca în 004, cu imaginea adăugată la final (JOIN, nu LEFT JOIN: image_id e NOT NULL).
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
       r.nutrition_updated_at,
       img.path       AS image_path,
       img.sha256     AS image_sha256,
       img.width      AS image_width,
       img.height     AS image_height
FROM planner.recipe r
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
) agg ON true;
