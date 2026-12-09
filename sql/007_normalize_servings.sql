-- Normalizează toate rețetele la o porție (servings = 1): numărul de porții se calculează dinamic în aplicație.
--
-- Cantitățile din recipe_ingredient erau pentru recipe.servings porții, deci se împart la vechiul număr
-- de porții înainte ca servings să devină 1 (altfel o rețetă pentru 4 ar rămâne cu cantități de 4 porții).
-- Nutriția pe porție (kcal_per_serving etc.) nu se schimbă: era deja pe o porție.
--
-- Vechile porții (seed-ul dev/mock_recipes.sql) se păstrează în planner.recipe_servings_backup.
-- Scriptul se oprește dacă tabelul există deja, ca să nu împartă cantitățile de două ori.
--
-- Atenție: display_text ('2 linguri') era scris pentru vechea cantitate, deci se șterge la rețetele scalate;
-- aplicația afișează atunci cantitatea și unitatea. quantity e numeric(10,2): 1 buc / 3 devine 0.33.
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -1 -f sql/007_normalize_servings.sql

CREATE TABLE planner.recipe_servings_backup (
  recipe_id    int PRIMARY KEY REFERENCES planner.recipe(id) ON DELETE CASCADE,
  servings     smallint NOT NULL
);

INSERT INTO planner.recipe_servings_backup (recipe_id, servings)
SELECT r.id, v.servings
FROM (VALUES
    ('paste-cu-ton-si-rosii', 2),
    ('pui-la-cuptor-cu-cartofi', 3),
    ('omleta-cu-legume-si-telemea', 1),
    ('orez-cu-pui-si-legume', 2),
    ('chili-con-carne', 3),
    ('peste-la-cuptor-cu-cartofi', 1),
    ('risotto-cu-ciuperci', 2),
    ('ciorba-de-perisoare', 4),
    ('tocana-de-ciuperci-cu-mamaliga', 2),
    ('paste-cu-ciuperci-si-smantana', 2),
    ('supa-crema-de-linte', 3),
    ('ostropel-de-pui', 3),
    ('sarmale', 4),
    ('mancare-de-mazare-cu-pui', 3),
    ('ciorba-de-legume', 4),
    ('iahnie-de-fasole', 4),
    ('musaca-de-cartofi', 4),
    ('spaghete-bolognese', 3),
    ('somon-la-cuptor-cu-broccoli', 2),
    ('curry-de-naut-cu-spanac', 3),
    ('piept-de-pui-cu-piure', 2),
    ('ghiveci-de-legume', 3),
    ('salata-cu-pui-la-gratar', 2),
    ('shakshuka', 2),
    ('varza-calita-cu-carnati', 3),
    ('mamaliga-cu-branza-si-smantana', 2),
    ('supa-crema-de-dovleac', 3),
    ('ceafa-de-porc-cu-cartofi', 2),
    ('spaghete-cu-creveti', 2),
    ('paste-cu-pesto-si-rosii-cherry', 2)
) AS v(slug, servings)
JOIN planner.recipe r ON r.slug = v.slug;

-- Toate rețetele din bază trebuie să aibă vechiul număr de porții cunoscut.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM planner.recipe r
             WHERE NOT EXISTS (SELECT 1 FROM planner.recipe_servings_backup b WHERE b.recipe_id = r.id)) THEN
    RAISE EXCEPTION 'Există rețete fără număr de porții cunoscut';
  END IF;
END $$;

UPDATE planner.recipe_ingredient ri
SET quantity     = greatest(round(ri.quantity / b.servings, 2), 0.01),
    display_text = NULL
FROM planner.recipe_servings_backup b
WHERE b.recipe_id = ri.recipe_id
  AND b.servings <> 1;

UPDATE planner.recipe SET servings = 1 WHERE servings <> 1;
