-- Date de test: 7 rețete de cină (4 porții) cu ingrediente mapate pe produse Lidl din catalog.
--
-- Necesită sql/003_recipes.sql. Rulare (se poate rula de mai multe ori, rezultatul e același):
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f sql/dev/mock_recipes.sql
--
-- Ce face:
--   1. creează sau actualizează ingredientele (după slug) și nutriția lor (valori aproximative, de test);
--   2. mapează fiecare ingredient pe produsele Lidl după name_normalized (nu după id, ca să supraviețuiască
--      unei reîncărcări a catalogului), cu match_method = 'manual' și confirmed = true;
--   3. șterge rețetele marcate cu eticheta 'mock' și le inserează din nou.
-- La final verifică că fiecare ingredient are cel puțin un produs cu preț și afișează costul rețetelor.
--
-- Pentru ștergere: DELETE FROM planner.recipe WHERE 'mock' = ANY(tags);
-- (ingredientele și mapările rămân, sunt utile și pentru rețetele reale)

\set ON_ERROR_STOP 1
BEGIN;

-- ------------------------------------------------------------ ingrediente

CREATE TEMP TABLE mock_ingredient (
  slug text PRIMARY KEY, name_ro text, default_unit catalog.base_unit,
  grams_per_piece numeric, grams_per_ml numeric, aliases text[], is_pantry boolean,
  kcal numeric, protein numeric, fat numeric, carbs numeric, fiber numeric
);

-- grams_per_piece: o bucată tipică (ceapă medie, cățel de usturoi, ou M, legătură de pătrunjel).
-- grams_per_ml: setat și la conservele vândute în ml (roșii, fasole), ca prețul pe litru să se poată
-- converti în preț pe gram. Nutriția e la 100 g, produs crud / din conservă.
INSERT INTO mock_ingredient VALUES
  ('spaghete',              'Spaghete',                         'g',   NULL, NULL, '{spaghete}',                  false, 371, 13.0,   1.5, 75.0,  3.2),
  ('orez',                  'Orez',                             'g',   NULL, NULL, '{orez}',                      false, 360,  6.6,   0.6, 79.0,  1.0),
  ('ton-conserva',          'Ton la conservă',                  'g',   NULL, NULL, '{ton}',                       false, 116, 26.0,   1.0,  0.0,  0.0),
  ('rosii-tocate-conserva', 'Roșii tocate (conservă)',          'g',   NULL, 1.0,  '{rosii tocate,rosii descojite}', false, 32,  1.6,   0.3,  7.3,  1.9),
  ('fasole-rosie-conserva', 'Fasole roșie (conservă)',          'g',   NULL, 1.0,  '{fasole rosie}',              false,  84,  5.2,   0.5, 15.0,  6.0),
  ('ceapa',                 'Ceapă',                            'g',   150,  NULL, '{ceapa galbena,ceapa alba}',  false,  40,  1.1,   0.1,  9.3,  1.7),
  ('usturoi',               'Usturoi',                          'g',   5,    NULL, '{usturoi}',                   false, 149,  6.4,   0.5, 33.0,  2.1),
  ('cartofi',               'Cartofi',                          'g',   150,  NULL, '{cartofi albi,cartofi rosii}', false, 77,  2.0,   0.1, 17.0,  2.2),
  ('morcovi',               'Morcovi',                          'g',   80,   NULL, '{morcovi}',                   false,  41,  0.9,   0.2,  9.6,  2.8),
  ('ardei-gras',            'Ardei gras',                       'g',   150,  NULL, '{ardei gras}',                false,  26,  1.0,   0.3,  6.0,  2.1),
  ('rosii',                 'Roșii',                            'g',   120,  NULL, '{rosii,rosii roma}',          false,  18,  0.9,   0.2,  3.9,  1.2),
  ('ciuperci',              'Ciuperci champignon',              'g',   20,   NULL, '{ciuperci champignon}',       false,  22,  3.1,   0.3,  3.3,  1.0),
  ('lamaie',                'Lămâie',                           'g',   120,  NULL, '{lamai}',                     false,  29,  1.1,   0.3,  9.3,  2.8),
  ('patrunjel',             'Pătrunjel verde (legătură)',       'buc', 50,   NULL, '{patrunjel legatura}',        false,  36,  3.0,   0.8,  6.3,  3.3),
  ('mazare-congelata',      'Mazăre congelată',                 'g',   NULL, NULL, '{mazare fina}',               false,  77,  5.2,   0.4, 13.6,  4.5),
  ('pulpe-pui',             'Pulpe superioare de pui',          'g',   250,  NULL, '{pulpe pui superioare}',      false, 211, 17.0,  15.0,  0.0,  0.0),
  ('piept-pui',             'Piept de pui dezosat',             'g',   NULL, NULL, '{piept de pui dezosat}',      false, 120, 22.5,   2.6,  0.0,  0.0),
  ('carne-tocata-vita-porc','Carne tocată vită și porc',        'g',   NULL, NULL, '{carne tocata vita porc}',    false, 220, 18.0,  16.0,  0.0,  0.0),
  ('file-peste-alb',        'File de pește alb',                'g',   NULL, NULL, '{file pangasius,file cod,file tilapia}', false, 90, 15.0, 3.5, 0.0, 0.0),
  ('oua',                   'Ouă',                              'buc', 55,   NULL, '{oua}',                       false, 143, 12.6,   9.5,  0.7,  0.0),
  ('telemea',               'Telemea de vacă',                  'g',   NULL, NULL, '{telemea vaca}',              false, 260, 15.0,  21.0,  1.5,  0.0),
  ('grana-padano',          'Grana Padano ras',                 'g',   NULL, NULL, '{grana padano}',              false, 398, 33.0,  28.0,  0.0,  0.0),
  ('unt',                   'Unt',                              'g',   NULL, NULL, '{unt}',                       false, 717,  0.9,  81.0,  0.1,  0.0),
  ('ulei',                  'Ulei de floarea-soarelui',         'ml',  NULL, 0.92, '{ulei floarea soarelui}',     true,  884,  0.0, 100.0,  0.0,  0.0),
  ('sare',                  'Sare',                             'g',   NULL, NULL, '{sare}',                      true,    0,  0.0,   0.0,  0.0,  0.0),
  ('piper',                 'Piper negru măcinat',              'g',   NULL, NULL, '{piper negru}',               true,  251, 10.0,   3.3, 64.0, 25.0),
  ('boia-dulce',            'Boia dulce',                       'g',   NULL, NULL, '{boia dulce}',                true,  282, 14.0,  13.0, 54.0, 35.0),
  ('cimbru',                'Cimbru uscat',                     'g',   NULL, NULL, '{cimbru}',                    true,  276,  9.0,   7.4, 64.0, 37.0),
  ('busuioc',               'Busuioc uscat',                    'g',   NULL, NULL, '{busuioc}',                   true,  233, 23.0,   4.0, 48.0, 38.0);

INSERT INTO planner.ingredient (slug, name_ro, default_unit, grams_per_piece, grams_per_ml, aliases, is_pantry)
SELECT slug, name_ro, default_unit, grams_per_piece, grams_per_ml, aliases, is_pantry
FROM mock_ingredient
ON CONFLICT (slug) DO UPDATE
SET name_ro = EXCLUDED.name_ro, default_unit = EXCLUDED.default_unit,
    grams_per_piece = EXCLUDED.grams_per_piece, grams_per_ml = EXCLUDED.grams_per_ml,
    aliases = EXCLUDED.aliases, is_pantry = EXCLUDED.is_pantry;

INSERT INTO planner.ingredient_nutrition (ingredient_id, kcal_100g, protein_100g, fat_100g, carbs_100g, fiber_100g, source)
SELECT i.id, m.kcal, m.protein, m.fat, m.carbs, m.fiber, 'mock (valori aproximative)'
FROM mock_ingredient m JOIN planner.ingredient i USING (slug)
ON CONFLICT (ingredient_id) DO UPDATE
SET kcal_100g = EXCLUDED.kcal_100g, protein_100g = EXCLUDED.protein_100g, fat_100g = EXCLUDED.fat_100g,
    carbs_100g = EXCLUDED.carbs_100g, fiber_100g = EXCLUDED.fiber_100g, source = EXCLUDED.source;

-- --------------------------------------------- mapare ingredient -> produse Lidl

-- name_normalized exact din catalog.product (toate gramajele cu același nume sunt mapate).
CREATE TEMP TABLE mock_product_map (ingredient_slug text, name_normalized text);
INSERT INTO mock_product_map VALUES
  ('spaghete',              'tiradell spaghete'),
  ('spaghete',              'combino spaghete bio sort'),
  ('spaghete',              'barilla barilla spaghete no 5'),
  ('orez',                  'golden sun orez bob rotund'),
  ('orez',                  'golden sun orez bob mediu'),
  ('orez',                  'golden sun orez bob lung prefiert'),
  ('ton-conserva',          'nixe ton msc maruntit in suc propriu'),
  ('ton-conserva',          'nixe msc ton bucati suc propriu atg 102g'),
  ('ton-conserva',          'nixe file de ton in suc propriu atg 150g'),
  ('rosii-tocate-conserva', 'baresa rosii tocate 6 brix 400g'),
  ('rosii-tocate-conserva', 'baresa rosii descojite 5 brix atg 400g'),
  ('rosii-tocate-conserva', 'camara noastra rosii tocate taranesti'),
  ('fasole-rosie-conserva', 'freshona fasole rosie atg 255g'),
  ('fasole-rosie-conserva', 'freshona bio fasole rosie boabe 252g'),
  ('ceapa',                 'ceapa galbena'),
  ('ceapa',                 'ceapa galbena plasa'),
  ('ceapa',                 'ceapa alba'),
  ('usturoi',               'usturoi'),
  ('usturoi',               'bio usturoi'),
  ('cartofi',               'cartofi albi'),
  ('cartofi',               'cartofi albi sac'),
  ('cartofi',               'cartofi rosii sac'),
  ('morcovi',               'morcovi'),
  ('morcovi',               'morcovi punga'),
  ('ardei-gras',            'ardei gras verde'),
  ('ardei-gras',            'ardei gras rosu'),
  ('ardei-gras',            'ardei gras mix'),
  ('rosii',                 'rosii'),
  ('rosii',                 'rosii roma'),
  ('ciuperci',              'ciuperci champignon albe'),
  ('ciuperci',              'ciuperci champignon brune'),
  ('ciuperci',              'ciuperci grill champ albe'),
  ('ciuperci',              'ciuperci grill champ brune'),
  ('lamaie',                'lamai'),
  ('lamaie',                'lamai plasa'),
  ('patrunjel',             'patrunjel legatura'),
  ('mazare-congelata',      'freshona mazare fina congelata'),
  ('mazare-congelata',      'freshona mazare fina'),
  ('pulpe-pui',             'pulpe pui superioare'),
  ('pulpe-pui',             'pulpe superioare pui hr cu porumb'),
  ('piept-pui',             'piept de pui dezosat fara piele'),
  ('piept-pui',             'piept pui dezosat si fara piele'),
  ('piept-pui',             'piept pui dezosat fara piele feliat'),
  ('carne-tocata-vita-porc','carne tocata vita porc 15% grasime'),
  ('carne-tocata-vita-porc','carne tocata porc vita 25%grasime'),
  ('file-peste-alb',        'file pangasius 20% glazura'),
  ('file-peste-alb',        'ocean sea file cod alaska m neta 475g msc'),
  ('file-peste-alb',        'file de tilapia atg 800g'),
  ('oua',                   '10 oua m sol'),
  ('oua',                   '30 oua m sol'),
  ('oua',                   '10 oua l sol'),
  ('telemea',               'pilos telemea vaca'),
  ('telemea',               'pilos telemea de vaca 40%'),
  ('telemea',               'camara noastra telemea rasa vaca oaie'),
  ('grana-padano',          'milbona grana padano dop rasa'),
  ('grana-padano',          'milbona grana padano 16m'),
  ('unt',                   'pilos unt german 82% grasime'),
  ('unt',                   'camara noastra unt nesarat 83% grasime'),
  ('ulei',                  'ulei floarea soarelui'),
  ('ulei',                  'ardealul ulei de floarea soarelui'),
  ('ulei',                  'bunica ulei floarea soarelui'),
  ('ulei',                  'unisol ulei de floarea soarelui'),
  ('sare',                  'kania sare de mare iodata'),
  ('sare',                  'salrom sare iodata gema marunta'),
  ('piper',                 'kania piper negru macinat'),
  ('boia-dulce',            'kania boia dulce'),
  ('cimbru',                'kania cimbru'),
  ('busuioc',               'kania busuioc');

-- Numele care nu mai există în catalog (de ex. după o ingestie nouă) sunt raportate, nu ignorate în tăcere.
DO $$
DECLARE missing text;
BEGIN
  SELECT string_agg(format('%s -> %s', m.ingredient_slug, m.name_normalized), E'\n  ')
  INTO missing
  FROM mock_product_map m
  WHERE NOT EXISTS (
    SELECT 1 FROM catalog.product p JOIN catalog.store_chain sc ON sc.id = p.chain_id
    WHERE sc.code = 'lidl_ro' AND p.name_normalized = m.name_normalized
  );
  IF missing IS NOT NULL THEN
    RAISE WARNING E'Produse negăsite în catalog (ignorate):\n  %', missing;
  END IF;
END $$;

INSERT INTO planner.product_ingredient (product_id, ingredient_id, match_method, confidence, confirmed)
SELECT p.id, i.id, 'manual', 1.00, true
FROM mock_product_map m
JOIN planner.ingredient i     ON i.slug = m.ingredient_slug
JOIN catalog.product p        ON p.name_normalized = m.name_normalized
JOIN catalog.store_chain sc   ON sc.id = p.chain_id AND sc.code = 'lidl_ro'
ON CONFLICT (product_id, ingredient_id) DO UPDATE
SET match_method = 'manual', confidence = 1.00, confirmed = true;

-- ----------------------------------------------------------------- rețete

DELETE FROM planner.recipe WHERE 'mock' = ANY (tags);

INSERT INTO planner.recipe (slug, name_ro, description, servings, prep_minutes, cook_minutes, steps, tags, source) VALUES
  ('paste-cu-ton-si-rosii', 'Paste cu ton și roșii',
   'Spaghete într-un sos rapid de roșii cu ton și usturoi.', 4, 10, 20,
   ARRAY['Pune apa la fiert pentru paste, cu sare.',
         'Călește ceapa tocată în ulei 5 minute, apoi adaugă usturoiul.',
         'Adaugă roșiile tocate și busuiocul și lasă sosul să fiarbă 10 minute.',
         'Fierbe spaghetele conform instrucțiunilor de pe pachet.',
         'Adaugă tonul scurs în sos, potrivește de sare și piper și amestecă cu pastele.'],
   ARRAY['mock', 'rapid', 'paste', 'peste'], 'mock'),

  ('pui-la-cuptor-cu-cartofi', 'Pulpe de pui la cuptor cu cartofi',
   'Pulpe de pui cu boia și cimbru, coapte în aceeași tavă cu cartofii.', 4, 15, 50,
   ARRAY['Preîncălzește cuptorul la 200 °C.',
         'Taie cartofii în sferturi și pune-i în tavă cu jumătate din ulei, sare și cimbru.',
         'Freacă pulpele cu restul de ulei, usturoi pisat, boia, sare și piper.',
         'Așază pulpele peste cartofi și coace 45–50 de minute, până se rumenesc.'],
   ARRAY['mock', 'cuptor', 'pui'], 'mock'),

  ('omleta-cu-legume-si-telemea', 'Omletă cu legume și telemea',
   'Omletă la tigaie cu ardei, roșii, ceapă și telemea.', 4, 10, 15,
   ARRAY['Taie ceapa, ardeiul și roșiile cuburi mici.',
         'Călește ceapa și ardeiul în ulei 5 minute, apoi adaugă roșiile.',
         'Bate ouăle cu puțină sare și piper și toarnă-le peste legume.',
         'Presară telemeaua sfărâmată, acoperă tigaia și gătește la foc mic 8–10 minute.',
         'Presară pătrunjel tocat înainte de servire.'],
   ARRAY['mock', 'rapid', 'vegetarian', 'oua'], 'mock'),

  ('orez-cu-pui-si-legume', 'Orez cu pui și legume',
   'Piept de pui călit cu morcovi și mazăre, gătit împreună cu orezul.', 4, 15, 30,
   ARRAY['Taie pieptul de pui cuburi și rumenește-l în ulei 5 minute.',
         'Adaugă ceapa tocată și morcovii tăiați rondele și călește încă 5 minute.',
         'Adaugă orezul spălat, 700 ml apă, sare și piper; fierbe acoperit 15 minute.',
         'Adaugă mazărea și mai fierbe 5 minute, până orezul absoarbe apa.',
         'Presară pătrunjel tocat.'],
   ARRAY['mock', 'pui', 'o-singura-oala'], 'mock'),

  ('chili-con-carne', 'Chili con carne',
   'Carne tocată cu fasole roșie, ardei și roșii, gătită lent.', 4, 15, 40,
   ARRAY['Călește ceapa și ardeiul tocate în ulei 5 minute.',
         'Adaugă carnea tocată și rumenește-o, sfărâmând-o cu lingura.',
         'Adaugă usturoiul, boiaua, roșiile tocate, sare și piper.',
         'Adaugă fasolea scursă și fierbe la foc mic 25–30 de minute.'],
   ARRAY['mock', 'carne', 'o-singura-oala'], 'mock'),

  ('peste-la-cuptor-cu-cartofi', 'File de pește la cuptor cu cartofi și lămâie',
   'Pește alb copt peste cartofi felii, cu lămâie și usturoi.', 4, 15, 40,
   ARRAY['Preîncălzește cuptorul la 200 °C.',
         'Taie cartofii felii subțiri, amestecă-i cu jumătate din ulei și sare și coace-i 20 de minute.',
         'Așază fileurile de pește peste cartofi; stropește-le cu ulei, zeamă de lămâie, usturoi, sare și piper.',
         'Coace încă 15–20 de minute și servește cu pătrunjel și felii de lămâie.'],
   ARRAY['mock', 'cuptor', 'peste'], 'mock'),

  ('risotto-cu-ciuperci', 'Risotto cu ciuperci',
   'Orez cremos cu ciuperci champignon, unt și Grana Padano.', 4, 10, 30,
   ARRAY['Călește ceapa tocată în ulei și jumătate din unt, 5 minute.',
         'Adaugă ciupercile feliate și usturoiul și gătește până lasă apa și se evaporă.',
         'Adaugă orezul și amestecă 2 minute.',
         'Adaugă treptat 1 l de apă fierbinte, câte un polonic, amestecând, timp de 18–20 de minute.',
         'Ia de pe foc, adaugă restul de unt și Grana Padano, sare și piper. Lasă 2 minute acoperit.'],
   ARRAY['mock', 'vegetarian', 'orez'], 'mock');

-- Cantitățile sunt pentru cele 4 porții; display_text e ce vede utilizatorul în aplicație.
CREATE TEMP TABLE mock_recipe_line (
  recipe_slug text, position smallint, ingredient_slug text, quantity numeric,
  unit catalog.base_unit, display_text text, preparation text, is_optional boolean
);
INSERT INTO mock_recipe_line VALUES
  ('paste-cu-ton-si-rosii', 1, 'spaghete',              500, 'g',   '500 g',          NULL,                false),
  ('paste-cu-ton-si-rosii', 2, 'ton-conserva',          320, 'g',   '2 conserve',     'scurs',             false),
  ('paste-cu-ton-si-rosii', 3, 'rosii-tocate-conserva', 400, 'g',   '1 conservă',     NULL,                false),
  ('paste-cu-ton-si-rosii', 4, 'ceapa',                 1,   'buc', '1 ceapă',        'tocată mărunt',     false),
  ('paste-cu-ton-si-rosii', 5, 'usturoi',               3,   'buc', '3 căței',        'pisat',             false),
  ('paste-cu-ton-si-rosii', 6, 'ulei',                  30,  'ml',  '2 linguri',      NULL,                false),
  ('paste-cu-ton-si-rosii', 7, 'busuioc',               2,   'g',   '1 linguriță',    NULL,                true),
  ('paste-cu-ton-si-rosii', 8, 'sare',                  10,  'g',   'după gust',      NULL,                false),
  ('paste-cu-ton-si-rosii', 9, 'piper',                 1,   'g',   'după gust',      NULL,                false),

  ('pui-la-cuptor-cu-cartofi', 1, 'pulpe-pui',  1000, 'g',   '4 pulpe (1 kg)',  NULL,                false),
  ('pui-la-cuptor-cu-cartofi', 2, 'cartofi',    1000, 'g',   '1 kg',            'tăiați în sferturi', false),
  ('pui-la-cuptor-cu-cartofi', 3, 'ulei',       45,   'ml',  '3 linguri',       NULL,                false),
  ('pui-la-cuptor-cu-cartofi', 4, 'usturoi',    4,    'buc', '4 căței',         'pisat',             false),
  ('pui-la-cuptor-cu-cartofi', 5, 'boia-dulce', 5,    'g',   '1 linguriță',     NULL,                false),
  ('pui-la-cuptor-cu-cartofi', 6, 'cimbru',     2,    'g',   '1 linguriță',     NULL,                false),
  ('pui-la-cuptor-cu-cartofi', 7, 'sare',       10,   'g',   'după gust',       NULL,                false),
  ('pui-la-cuptor-cu-cartofi', 8, 'piper',      1,    'g',   'după gust',       NULL,                false),

  ('omleta-cu-legume-si-telemea', 1, 'oua',       8,   'buc', '8 ouă',          NULL,                false),
  ('omleta-cu-legume-si-telemea', 2, 'ardei-gras', 2,  'buc', '2 ardei',        'tăiați cuburi',     false),
  ('omleta-cu-legume-si-telemea', 3, 'rosii',     2,   'buc', '2 roșii',        'tăiate cuburi',     false),
  ('omleta-cu-legume-si-telemea', 4, 'ceapa',     1,   'buc', '1 ceapă',        'tocată',            false),
  ('omleta-cu-legume-si-telemea', 5, 'telemea',   150, 'g',   '150 g',          'sfărâmată',         false),
  ('omleta-cu-legume-si-telemea', 6, 'ulei',      20,  'ml',  '1 lingură',      NULL,                false),
  ('omleta-cu-legume-si-telemea', 7, 'patrunjel', 0.5, 'buc', 'o mână',         'tocat',             true),
  ('omleta-cu-legume-si-telemea', 8, 'sare',      4,   'g',   'după gust',      NULL,                false),
  ('omleta-cu-legume-si-telemea', 9, 'piper',     1,   'g',   'după gust',      NULL,                false),

  ('orez-cu-pui-si-legume', 1, 'piept-pui',        600, 'g',   '600 g',         'tăiat cuburi',      false),
  ('orez-cu-pui-si-legume', 2, 'orez',             300, 'g',   '300 g',         'spălat',            false),
  ('orez-cu-pui-si-legume', 3, 'morcovi',          2,   'buc', '2 morcovi',     'tăiați rondele',    false),
  ('orez-cu-pui-si-legume', 4, 'mazare-congelata', 300, 'g',   '300 g',         NULL,                false),
  ('orez-cu-pui-si-legume', 5, 'ceapa',            1,   'buc', '1 ceapă',       'tocată',            false),
  ('orez-cu-pui-si-legume', 6, 'ulei',             30,  'ml',  '2 linguri',     NULL,                false),
  ('orez-cu-pui-si-legume', 7, 'patrunjel',        0.5, 'buc', 'o mână',        'tocat',             true),
  ('orez-cu-pui-si-legume', 8, 'sare',             8,   'g',   'după gust',     NULL,                false),
  ('orez-cu-pui-si-legume', 9, 'piper',            1,   'g',   'după gust',     NULL,                false),

  ('chili-con-carne', 1, 'carne-tocata-vita-porc', 500, 'g',   '500 g',         NULL,                false),
  ('chili-con-carne', 2, 'fasole-rosie-conserva',  800, 'g',   '2 conserve',    'scursă',            false),
  ('chili-con-carne', 3, 'rosii-tocate-conserva',  400, 'g',   '1 conservă',    NULL,                false),
  ('chili-con-carne', 4, 'ceapa',                  1,   'buc', '1 ceapă',       'tocată',            false),
  ('chili-con-carne', 5, 'ardei-gras',             1,   'buc', '1 ardei',       'tocat',             false),
  ('chili-con-carne', 6, 'usturoi',                3,   'buc', '3 căței',       'pisat',             false),
  ('chili-con-carne', 7, 'boia-dulce',             10,  'g',   '2 lingurițe',   NULL,                false),
  ('chili-con-carne', 8, 'ulei',                   20,  'ml',  '1 lingură',     NULL,                false),
  ('chili-con-carne', 9, 'sare',                   8,   'g',   'după gust',     NULL,                false),
  ('chili-con-carne', 10,'piper',                  1,   'g',   'după gust',     NULL,                false),

  ('peste-la-cuptor-cu-cartofi', 1, 'file-peste-alb', 600, 'g',   '600 g',       'decongelat',       false),
  ('peste-la-cuptor-cu-cartofi', 2, 'cartofi',        800, 'g',   '800 g',       'tăiați felii',     false),
  ('peste-la-cuptor-cu-cartofi', 3, 'lamaie',         1,   'buc', '1 lămâie',    NULL,               false),
  ('peste-la-cuptor-cu-cartofi', 4, 'usturoi',        2,   'buc', '2 căței',     'pisat',            false),
  ('peste-la-cuptor-cu-cartofi', 5, 'ulei',           40,  'ml',  '3 linguri',   NULL,               false),
  ('peste-la-cuptor-cu-cartofi', 6, 'patrunjel',      0.5, 'buc', 'o mână',      'tocat',            true),
  ('peste-la-cuptor-cu-cartofi', 7, 'sare',           8,   'g',   'după gust',   NULL,               false),
  ('peste-la-cuptor-cu-cartofi', 8, 'piper',          1,   'g',   'după gust',   NULL,               false),

  ('risotto-cu-ciuperci', 1, 'orez',         320, 'g',   '320 g',          NULL,               false),
  ('risotto-cu-ciuperci', 2, 'ciuperci',     500, 'g',   '500 g',          'feliate',          false),
  ('risotto-cu-ciuperci', 3, 'ceapa',        1,   'buc', '1 ceapă',        'tocată mărunt',    false),
  ('risotto-cu-ciuperci', 4, 'usturoi',      2,   'buc', '2 căței',        'pisat',            false),
  ('risotto-cu-ciuperci', 5, 'unt',          40,  'g',   '40 g',           NULL,               false),
  ('risotto-cu-ciuperci', 6, 'grana-padano', 60,  'g',   '60 g',           'ras',              false),
  ('risotto-cu-ciuperci', 7, 'ulei',         15,  'ml',  '1 lingură',      NULL,               false),
  ('risotto-cu-ciuperci', 8, 'patrunjel',    0.5, 'buc', 'o mână',         'tocat',            true),
  ('risotto-cu-ciuperci', 9, 'sare',         6,   'g',   'după gust',      NULL,               false),
  ('risotto-cu-ciuperci', 10,'piper',        1,   'g',   'după gust',      NULL,               false);

INSERT INTO planner.recipe_ingredient (recipe_id, position, ingredient_id, quantity, unit, display_text, preparation, is_optional)
SELECT r.id, l.position, i.id, l.quantity, l.unit, l.display_text, l.preparation, l.is_optional
FROM mock_recipe_line l
JOIN planner.recipe r     ON r.slug = l.recipe_slug
JOIN planner.ingredient i ON i.slug = l.ingredient_slug;

-- -------------------------------------------------------------- verificări

DO $$
DECLARE bad text;
BEGIN
  -- fiecare rând din listă trebuie să fi fost inserat (slug-uri scrise corect)
  IF (SELECT count(*) FROM mock_recipe_line)
     <> (SELECT count(*) FROM planner.recipe_ingredient ri JOIN planner.recipe r ON r.id = ri.recipe_id
         WHERE 'mock' = ANY (r.tags)) THEN
    RAISE EXCEPTION 'Unele rânduri de rețetă nu au fost inserate: verifică slug-urile din mock_recipe_line';
  END IF;

  -- fiecare ingredient folosit trebuie să aibă un produs cu preț convertibil în unitatea lui
  SELECT string_agg(d.slug, ', ') INTO bad
  FROM planner.ingredient_detail d
  WHERE d.slug IN (SELECT slug FROM mock_ingredient) AND d.price_per_default_unit IS NULL;
  IF bad IS NOT NULL THEN
    RAISE EXCEPTION 'Ingrediente fără preț în catalog: %', bad;
  END IF;
END $$;

DROP TABLE mock_ingredient, mock_product_map, mock_recipe_line;

COMMIT;

\echo
\echo 'Rețete mock (cost estimat pentru cantitățile folosite, prețuri Lidl curente):'
SELECT name_ro                         AS reteta,
       servings                        AS portii,
       jsonb_array_length(ingredients) AS ingrediente,
       estimated_cost_ron              AS cost_ron,
       estimated_cost_per_serving_ron  AS ron_portie,
       cost_complete
FROM planner.recipe_detail
WHERE 'mock' = ANY (tags)
ORDER BY id;