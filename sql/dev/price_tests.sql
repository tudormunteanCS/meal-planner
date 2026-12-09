-- Teste pentru alegerea prețului: cel mai ieftin vs. varianta de mijloc (mediana).
-- Rulare:  docker exec -i lidl-db psql -U app -d mealplanner < sql/dev/price_tests.sql
-- sau bucată cu bucată în DBeaver. Schimbă lista de slug-uri din `params` după nevoie.

-- Opțiunile confirmate ale fiecărui ingredient, cu prețul pe unitatea ingredientului (aceeași
-- conversie ca planner.ingredient_detail). Folosită de toate query-urile de mai jos.
CREATE OR REPLACE TEMP VIEW opt AS
SELECT i.id AS ingredient_id, i.slug, i.default_unit,
       pf.id AS product_id, pf.name_raw, pf.size_raw, pf.price_ron, pf.price_per_unit, pf.per_unit,
       CASE
         WHEN i.default_unit = 'g'   AND pf.per_unit = 'kg'  THEN pf.price_per_unit / 1000
         WHEN i.default_unit = 'ml'  AND pf.per_unit = 'l'   THEN pf.price_per_unit / 1000
         WHEN i.default_unit = 'buc' AND pf.per_unit = 'buc' THEN pf.price_per_unit
         WHEN i.default_unit = 'g'   AND pf.per_unit = 'buc' THEN pf.price_per_unit / i.grams_per_piece
         WHEN i.default_unit = 'buc' AND pf.per_unit = 'kg'  THEN pf.price_per_unit * i.grams_per_piece / 1000
         WHEN i.default_unit = 'g'   AND pf.per_unit = 'l'   THEN pf.price_per_unit / 1000 / i.grams_per_ml
         WHEN i.default_unit = 'ml'  AND pf.per_unit = 'kg'  THEN pf.price_per_unit / 1000 * i.grams_per_ml
       END AS ppdu   -- RON pe g / ml / buc
FROM planner.ingredient i
JOIN planner.product_ingredient pi ON pi.ingredient_id = i.id AND pi.confirmed
JOIN catalog.product_food pf       ON pf.id = pi.product_id;


-- 1. Paste / orez / ton: toate opțiunile confirmate, în ordinea prețului pe kg,
--    cu poziția lor (rang, percentilă) și ce ar alege fiecare regulă.
WITH ranked AS (
  SELECT o.*,
         row_number()   OVER w AS rang,
         count(*)       OVER (PARTITION BY slug) AS n,
         percent_rank() OVER w AS percentila
  FROM opt o
  WHERE slug IN ('spaghete', 'orez', 'ton-conserva')
  WINDOW w AS (PARTITION BY slug ORDER BY ppdu NULLS LAST, price_ron)
)
SELECT slug, rang || '/' || n AS rang, name_raw, size_raw, price_ron,
       price_per_unit || ' / ' || per_unit AS pret_unitar,
       round(percentila::numeric, 2) AS percentila,
       concat_ws(', ',
         CASE WHEN rang = 1 THEN 'ieftin (acum)' END,
         CASE WHEN rang = (n + 1) / 2 THEN 'mijloc (mediana)' END,
         CASE WHEN rang = n THEN 'scump' END) AS ales_de
FROM ranked
ORDER BY slug, rang;


-- 2. Ce mai există în catalog pentru paste / orez și NU e legat de niciun ingredient.
--    Mai multe opțiuni confirmate = mediana mai relevantă (acum sunt doar 3 de fiecare).
SELECT pf.id, pf.category, pf.name_raw, pf.size_raw, pf.price_ron,
       pf.price_per_unit || ' / ' || pf.per_unit AS pret_unitar,
       (SELECT string_agg(i.slug || CASE WHEN pi.confirmed THEN '' ELSE ' (neconfirmat)' END, ', ')
          FROM planner.product_ingredient pi JOIN planner.ingredient i ON i.id = pi.ingredient_id
         WHERE pi.product_id = pf.id) AS legat_de
FROM catalog.product_food pf
WHERE pf.category IN ('Paste fainoase', 'Produse de baza', 'Cereale')
  AND pf.name_normalized ~* '(spaghet|penne|fusilli|farfalle|tagliatel|macaroan|linguine|paste|orez|basmati|risotto)'
ORDER BY pf.name_normalized ~* '(orez|basmati|risotto)', pf.price_per_unit;


-- 3. Toate ingredientele: cât costă pe kg / l / buc cu fiecare regulă.
--    percentile_disc(0.5) = mediana; la număr par de opțiuni ia varianta de jos.
SELECT slug, count(*) AS optiuni,
       round(min(ppdu) * CASE WHEN default_unit = 'buc' THEN 1 ELSE 1000 END, 2) AS ieftin,
       round(percentile_disc(0.5) WITHIN GROUP (ORDER BY ppdu)
             * CASE WHEN default_unit = 'buc' THEN 1 ELSE 1000 END, 2)          AS mijloc,
       round(max(ppdu) * CASE WHEN default_unit = 'buc' THEN 1 ELSE 1000 END, 2) AS scump,
       CASE default_unit WHEN 'g' THEN 'RON/kg' WHEN 'ml' THEN 'RON/l' ELSE 'RON/buc' END AS unitate
FROM opt
WHERE ppdu IS NOT NULL
GROUP BY slug, default_unit
ORDER BY count(*) DESC, slug;


-- 4. Impactul pe rețete: costul estimat cu prețul cel mai ieftin vs. cu mediana.
WITH pret AS (
  SELECT ingredient_id,
         min(ppdu) AS ieftin,
         percentile_disc(0.5) WITHIN GROUP (ORDER BY ppdu) AS mijloc
  FROM opt WHERE ppdu IS NOT NULL
  GROUP BY ingredient_id
)
SELECT r.slug, r.servings,
       round(sum(q.qty * p.ieftin), 2) AS cost_ieftin,
       round(sum(q.qty * p.mijloc), 2) AS cost_mijloc,
       round(100 * (sum(q.qty * p.mijloc) / nullif(sum(q.qty * p.ieftin), 0) - 1)) || '%' AS diferenta
FROM planner.recipe_detail r
CROSS JOIN LATERAL jsonb_array_elements(r.ingredients) e
CROSS JOIN LATERAL (SELECT (e->'ingredient'->>'id')::int AS ingredient_id,
                           (e->>'quantity_default_unit')::numeric AS qty) q
JOIN pret p USING (ingredient_id)
WHERE r.chain = 'lidl_ro' AND r.is_active AND NOT (e->>'is_optional')::boolean
GROUP BY r.slug, r.servings
ORDER BY r.slug;
