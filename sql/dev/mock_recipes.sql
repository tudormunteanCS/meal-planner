-- Date de test: 30 de rețete de cină (1–4 porții, fixate per rețetă) cu ingrediente mapate pe produse Lidl din catalog
-- și câte o poză (planner.image, fișierele în backend/static/recipes/).
--
-- Necesită sql/003_recipes.sql, sql/004_recipe_nutrition.sql și sql/005_recipe_images.sql. Rulare (se poate rula de mai multe ori, rezultatul e același):
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f sql/dev/mock_recipes.sql
--
-- Ce face:
--   1. creează sau actualizează ingredientele (după slug) și nutriția lor (valori aproximative, de test);
--   2. mapează fiecare ingredient pe produsele Lidl după name_normalized (nu după id, ca să supraviețuiască
--      unei reîncărcări a catalogului), cu match_method = 'manual' și confirmed = true;
--   3. creează sau actualizează pozele (după path) și metadatele lor: hash, dimensiuni, autor, licență;
--   4. șterge rețetele marcate cu eticheta 'mock' și le inserează din nou, fiecare cu poza ei.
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
  ('busuioc',               'Busuioc uscat',                    'g',   NULL, NULL, '{busuioc}',                   true,  233, 23.0,   4.0, 48.0, 38.0),
  -- ingredientele rețetelor 8–30
  ('carne-tocata-porc',     'Carne tocată de porc',             'g',   NULL, NULL, '{carne tocata porc}',         false, 210, 18.0,  15.0,  0.0,  0.0),
  ('carne-tocata-vita',     'Carne tocată de vită',             'g',   NULL, NULL, '{carne tocata vita}',         false, 176, 20.0,  10.0,  0.0,  0.0),
  ('pulpe-pui-dezosate',    'Pulpe de pui dezosate',            'g',   NULL, NULL, '{pulpe pui dezosate}',        false, 177, 18.0,  11.5,  0.0,  0.0),
  ('carnati-porc',          'Cârnați subțiri de porc',          'g',   NULL, NULL, '{carnati porc}',              false, 300, 14.0,  27.0,  1.0,  0.0),
  ('ceafa-porc',            'Ceafă de porc feliată',            'g',   NULL, NULL, '{ceafa porc}',                false, 250, 17.0,  20.0,  0.0,  0.0),
  ('file-somon',            'File de somon',                    'g',   125,  NULL, '{file somon}',                false, 208, 20.0,  13.0,  0.0,  0.0),
  ('creveti',               'Creveți decorticați',              'g',   NULL, NULL, '{creveti}',                   false,  85, 18.0,   1.0,  0.0,  0.0),
  ('malai',                 'Mălai',                            'g',   NULL, NULL, '{malai}',                     false, 362,  8.1,   3.6, 76.0,  7.3),
  ('faina',                 'Făină albă',                       'g',   NULL, NULL, '{faina alba}',                true,  364, 10.0,   1.0, 76.0,  2.7),
  ('linte',                 'Linte verde',                      'g',   NULL, NULL, '{linte verde}',               false, 352, 24.6,   1.1, 63.0, 10.7),
  ('naut-conserva',         'Năut (conservă)',                  'g',   NULL, 1.0,  '{naut}',                      false, 139,  7.0,   2.6, 22.0,  6.0),
  ('fasole-alba',           'Fasole albă uscată',               'g',   NULL, NULL, '{fasole alba}',               false, 333, 23.0,   0.9, 60.0, 15.0),
  ('lapte-cocos',           'Lapte de cocos light',             'ml',  NULL, 1.0,  '{lapte de cocos}',            false,  70,  0.5,   7.0,  1.6,  0.0),
  ('rosii-pasate',          'Roșii pasate',                     'g',   NULL, 1.0,  '{rosii pasate}',              false,  30,  1.4,   0.2,  5.5,  1.2),
  ('pasta-tomate',          'Pastă de tomate',                  'g',   NULL, NULL, '{pasta de tomate,bulion}',    false,  82,  4.3,   0.5, 19.0,  4.1),
  ('smantana',              'Smântână 20%',                     'g',   NULL, NULL, '{smantana}',                  false, 204,  2.5,  20.0,  3.5,  0.0),
  ('lapte',                 'Lapte 3,5%',                       'ml',  NULL, 1.03, '{lapte}',                     false,  64,  3.3,   3.5,  4.8,  0.0),
  ('mozzarella',            'Mozzarella',                       'g',   NULL, NULL, '{mozzarella}',                false, 240, 18.0,  18.0,  1.0,  0.0),
  ('pesto',                 'Pesto',                            'g',   NULL, NULL, '{pesto}',                     false, 450,  5.0,  45.0,  6.0,  2.0),
  ('paste-scurte',          'Paste scurte (penne, fusilli)',    'g',   NULL, NULL, '{penne,fusilli}',             false, 359, 12.5,   1.5, 72.0,  3.0),
  ('broccoli',              'Broccoli',                         'g',   NULL, NULL, '{broccoli}',                  false,  34,  2.8,   0.4,  7.0,  2.6),
  ('spanac',                'Spanac proaspăt',                  'g',   NULL, NULL, '{spanac,baby spanac}',        false,  23,  2.9,   0.4,  3.6,  2.2),
  ('ghimbir',               'Ghimbir',                          'g',   NULL, NULL, '{ghimbir}',                   false,  80,  1.8,   0.8, 18.0,  2.0),
  ('curry',                 'Curry pudră',                      'g',   NULL, NULL, '{curry}',                     true,  325, 13.0,  14.0, 58.0, 33.0),
  ('leustean',              'Leuștean (legătură)',              'buc', 30,   NULL, '{leustean legatura}',         false,  40,  3.0,   0.5,  7.0,  3.0),
  ('marar',                 'Mărar (legătură)',                 'buc', 30,   NULL, '{marar legatura}',            false,  43,  3.5,   1.1,  7.0,  2.1),
  ('legume-supa',           'Legume pentru supă',               'g',   NULL, NULL, '{legume pentru supa}',        false,  35,  1.0,   0.2,  8.0,  2.5),
  ('bors',                  'Borș',                             'ml',  NULL, 1.0,  '{bors}',                      false,  10,  0.3,   0.0,  2.0,  0.0),
  ('fasole-verde',          'Fasole verde (congelată)',         'g',   NULL, NULL, '{fasole verde}',              false,  31,  1.8,   0.2,  7.0,  2.7),
  ('vinete',                'Vinete',                           'g',   300,  NULL, '{vinete}',                    false,  25,  1.0,   0.2,  6.0,  3.0),
  ('dovlecei',              'Dovlecei',                         'g',   250,  NULL, '{dovlecei,zucchini}',         false,  17,  1.2,   0.3,  3.1,  1.0),
  ('castraveti',            'Castraveți',                       'g',   300,  NULL, '{castraveti}',                false,  15,  0.7,   0.1,  3.6,  0.5),
  ('rosii-cherry',          'Roșii cherry',                     'g',   NULL, NULL, '{rosii cherry}',              false,  18,  0.9,   0.2,  3.9,  1.2),
  ('salata-romana',         'Salată romana',                    'g',   300,  NULL, '{salata romana}',             false,  17,  1.2,   0.3,  3.3,  2.1),
  ('varza-rosie',           'Varză roșie',                      'g',   1200, NULL, '{varza rosie}',               false,  31,  1.4,   0.2,  7.4,  2.1),
  ('varza-murata',          'Varză murată',                     'g',   1500, NULL, '{varza murata}',              false,  19,  0.9,   0.1,  4.3,  2.9),
  ('dovleac',               'Dovleac',                          'g',   2000, NULL, '{dovleac}',                   false,  26,  1.0,   0.1,  6.5,  0.5),
  ('ulei-masline',          'Ulei de măsline extravirgin',      'ml',  NULL, 0.91, '{ulei de masline}',           true,  884,  0.0, 100.0,  0.0,  0.0),
  ('otet',                  'Oțet',                             'ml',  NULL, 1.0,  '{otet}',                      true,   20,  0.0,   0.0,  0.9,  0.0),
  ('foi-dafin',             'Foi de dafin',                     'g',   NULL, NULL, '{foi de dafin}',              true,  313,  7.6,   8.4, 75.0, 26.0),
  ('ardei-iute',            'Ardei iute',                       'g',   15,   NULL, '{ardei iute}',                false,  40,  1.9,   0.4,  9.0,  1.5);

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
  ('busuioc',               'kania busuioc'),
  ('carne-tocata-porc',     'carne tocata porc 15% grasime'),
  ('carne-tocata-vita',     'carne tocata de vita 10% grasime'),
  ('carne-tocata-vita',     'carne tocata vita 20%grasime'),
  ('pulpe-pui-dezosate',    'pulpe de pui dezosate'),
  ('pulpe-pui-dezosate',    'pulpe pui superioare dezosate'),
  ('pulpe-pui-dezosate',    'pulpe sup dez de pui hr porumb'),
  ('carnati-porc',          'carnati de porc subtiri'),
  ('carnati-porc',          'carnati subtiri de porc cu usturoi'),
  ('ceafa-porc',            'ceafa de porc fara os feliata'),
  ('file-somon',            'file de somon cu piele 4x125g'),
  ('file-somon',            'ocean sea file de somon cu piele 3x125'),
  ('creveti',               'ocean sea creveti blansati decort 31 40'),
  ('creveti',               'creveti 80 120 20% glazura'),
  ('malai',                 'belbake malai'),
  ('malai',                 'belbake malai superior'),
  ('faina',                 'belbake faina 650'),
  ('faina',                 'belbake pm faina alba de grau 000'),
  ('linte',                 'campo largo linte verde'),
  ('naut-conserva',         'freshona naut atg 240g'),
  ('fasole-alba',           'campo largo fasole alba bob mic'),
  ('fasole-alba',           'campo largo fasole bob mediu'),
  ('lapte-cocos',           'freshona lapte de cocos light'),
  ('rosii-pasate',          'baresa rosii pasate 8.5 brix'),
  ('rosii-pasate',          'baresa rosii pasate 9 brix 700g'),
  ('rosii-pasate',          'mutti rosii pasate'),
  ('pasta-tomate',          'baresa pasta tomate 28 brix'),
  ('pasta-tomate',          'baresa pasta de tomate 24 brix'),
  ('smantana',              'pilos smantana 20%'),
  ('lapte',                 'pilos lapte uht 3.5%'),
  ('lapte',                 'pilos lapte de consum 3.5% esl'),
  ('lapte',                 'pilos lapte proaspat 3.5%'),
  ('mozzarella',            'milbona mini mozzarella sort'),
  ('mozzarella',            'milbona mozzarella classic'),
  ('pesto',                 'baresa pesto sort'),
  ('pesto',                 'barilla barilla pesto genovese'),
  ('paste-scurte',          'tiradell penne rigatte'),
  ('paste-scurte',          'combino penne rigatte grau dur'),
  ('paste-scurte',          'barilla barilla penne rigate'),
  ('paste-scurte',          'combino fusilli grau dur'),
  ('paste-scurte',          'barilla barilla paste fusilli'),
  ('broccoli',              'broccoli'),
  ('broccoli',              'freshona broccoli'),
  ('spanac',                'baby spanac'),
  ('spanac',                'spanac'),
  ('ghimbir',               'ghimbir'),
  ('curry',                 'kania curry'),
  ('leustean',              'leustean legatura'),
  ('marar',                 'marar legatura'),
  ('legume-supa',           'legume pt supa'),
  ('legume-supa',           'freshona amestec de legume pt ciorba supa'),
  ('bors',                  'bors pet'),
  ('fasole-verde',          'freshona fasole verde taiata'),
  ('vinete',                'vinete'),
  ('dovlecei',              'dovlecei'),
  ('dovlecei',              'zucchini'),
  ('castraveti',            'castraveti fabio'),
  ('rosii-cherry',          'rosii cherry'),
  ('rosii-cherry',          'rosii cherry mix'),
  ('salata-romana',         'salata romana'),
  ('varza-rosie',           'varza rosie'),
  ('varza-murata',          'varza murata'),
  ('dovleac',               'dovleac placintar rotund'),
  ('dovleac',               'dovleac pentru copt'),
  ('ulei-masline',          'primadonna ulei de masline extravirgin'),
  ('otet',                  'amestec otet alcool si vin'),
  ('otet',                  'otet de mere'),
  ('foi-dafin',             'kania foi de dafin'),
  ('ardei-iute',            'ardei iute');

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

-- Pozele: fișierele sunt în backend/static/recipes/, sursele în CREDITS.md de acolo. sha256/width/height/bytes
-- se regenerează după înlocuirea unei poze cu: cd backend && uv run python -m app.images --update
INSERT INTO planner.image (path, sha256, width, height, bytes, author, license, license_url, source_url) VALUES
  ('recipes/ceafa-de-porc-cu-cartofi.jpg', '8fb75722f76c89d573a1a30ae83c7044a2b802d2c1d80d26677bc954d7bc1efd', 960, 636, 131499,
   'Silar', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0',
   'https://commons.wikimedia.org/wiki/File:02021_0921_(3)_Grilled_pork_neck_fillet_steak_witt_red_cabbage.jpg'),
  ('recipes/chili-con-carne.jpg', '23720174d8392676c47df4ec9c4b2b020fa9fa6ba83606b67bc805ed628723a4', 960, 960, 123925,
   'TheMealDB', 'termenii TheMealDB', NULL,
   'https://www.themealdb.com/meal/52826'),
  ('recipes/ciorba-de-legume.jpg', 'cdd94da7eea527b38a589990abff1279d842d200431ecf67e434ce56d7738e8d', 960, 720, 271390,
   'Scott Teresi', 'CC BY-SA 2.0', 'https://creativecommons.org/licenses/by-sa/2.0',
   'https://commons.wikimedia.org/wiki/File:Simple_vegetable_soup_2009.jpg'),
  ('recipes/ciorba-de-perisoare.jpg', 'e31b01d01391074179f1511ee58e723d27a96d18bd45bb1de3baa4883221ad1d', 960, 809, 243461,
   'Stoschmidt', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0',
   'https://commons.wikimedia.org/wiki/File:Ciorba_de_perisoare_(saure_Fleischkn%C3%B6delsuppe).jpg'),
  ('recipes/curry-de-naut-cu-spanac.jpg', '765fe7ffe08038fc471bb1b29e75954682dc7f4f29b6d2fc5c9600ab0f40145f', 960, 720, 164268,
   'Kari Sullivan from Austin, TX', 'CC BY 2.0', 'https://creativecommons.org/licenses/by/2.0',
   'https://commons.wikimedia.org/wiki/File:Spinach-Chickpea_Curry_(3117324894).jpg'),
  ('recipes/ghiveci-de-legume.jpg', '21fe48da48958827c65f92da5cf4927021b349d93ffab38ad171962f0e6ca055', 960, 720, 162159,
   'Arnaud 25', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0',
   'https://commons.wikimedia.org/wiki/File:Ratatouille_001.jpg'),
  ('recipes/iahnie-de-fasole.jpg', '3591e0ca40d2d6ccaf57a2d56498cc7833decca744d8dd2997c4bfdad2f1917b', 960, 720, 165352,
   'E4024', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0',
   'https://commons.wikimedia.org/wiki/File:Etli_kuru_fasulye.jpg'),
  ('recipes/mamaliga-cu-branza-si-smantana.jpg', '20cfb1a300d3c4a52e675549886025d8c0ebafa50a70df0e62b748c7b8bdd4d5', 960, 720, 197691,
   'Igor.skokan', 'Public domain', NULL,
   'https://commons.wikimedia.org/wiki/File:MamaligaBranza.JPG'),
  ('recipes/mancare-de-mazare-cu-pui.jpg', 'b39c9d9d1a18e6639826b3ed5cb4a8ab42e47b6cfcd687276b5533077a65500e', 960, 960, 335938,
   'Daderot', 'CC0', 'http://creativecommons.org/publicdomain/zero/1.0/deed.en',
   'https://commons.wikimedia.org/wiki/File:Beef_stew_with_potatoes,_carrots,_celery,_and_peas_-_Massachusetts.jpg'),
  ('recipes/musaca-de-cartofi.jpg', '4d4e5aa04f2e1644a5db4a234afdbfd04ec4987d581ee45df562891d76a47388', 960, 640, 170067,
   'Joey Doll', 'CC BY 2.0', 'https://creativecommons.org/licenses/by/2.0',
   'https://commons.wikimedia.org/wiki/File:Eggplant_Potato_Moussaka_(43128259612).jpg'),
  ('recipes/omleta-cu-legume-si-telemea.jpg', 'c28a4e599176f679d882d8f07486e02a4d9f24c087dd0316e91c0a45511c2216', 960, 960, 315864,
   'TheMealDB', 'termenii TheMealDB', NULL,
   'https://www.themealdb.com/meal/53159'),
  ('recipes/orez-cu-pui-si-legume.jpg', 'bafad74541369f889f1771bf35156ab9ee4de28d34150eca591e190b6eff873c', 960, 960, 338099,
   'TheMealDB', 'termenii TheMealDB', NULL,
   'https://www.themealdb.com/meal/53367'),
  ('recipes/ostropel-de-pui.jpg', '4222dc813ea397d07e556548a6c9d23c56855f0b9e703e940c01b7f746e47345', 960, 714, 105163,
   'Solasly', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0',
   'https://commons.wikimedia.org/wiki/File:Rice,_diced_plantain,_stewed_chicken_and_vegetables.jpg'),
  ('recipes/paste-cu-ciuperci-si-smantana.jpg', 'e288144ff415e0e66b5ebb685a501b32729d31a8f9b2e699eb1ce9b569672cc8', 800, 600, 77756,
   'Nikchick', 'CC BY-SA 2.0', 'https://creativecommons.org/licenses/by-sa/2.0',
   'https://commons.wikimedia.org/wiki/File:Pasta_of_the_Day.jpg'),
  ('recipes/paste-cu-pesto-si-rosii-cherry.jpg', '47724d7357a32b3138f1eeb372daf92315e50330938819aed1d71b433c8a8aac', 960, 720, 162534,
   'tomatoes and friends', 'CC BY 2.0', 'https://creativecommons.org/licenses/by/2.0',
   'https://commons.wikimedia.org/wiki/File:Vegan_Avocado_Pesto_Pasta_(7891158180).jpg'),
  ('recipes/paste-cu-ton-si-rosii.jpg', '021caec2d53f27d0d5aedf500e7099ad2987c3f3310eacd26b76fb0f72497f01', 960, 960, 150522,
   'TheMealDB', 'termenii TheMealDB', NULL,
   'https://www.themealdb.com/meal/52771'),
  ('recipes/peste-la-cuptor-cu-cartofi.jpg', '90993f929ad4f24912df63a0a37927f5e3d880d8ac608b8f496d98fd8e9a6a86', 960, 720, 287913,
   'Benreis', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0',
   'https://commons.wikimedia.org/wiki/File:Brachsenfilet_Katoffelsalat_Sonne_Bischberg.jpg'),
  ('recipes/piept-de-pui-cu-piure.jpg', '458b13fafa2b257f12e4da7ecda68e090a949f092d5f2937e2b6a5c8b3547bb0', 960, 720, 162314,
   'MOs810', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0',
   'https://commons.wikimedia.org/wiki/File:Chicken_roast_with_mashed_potatoes_and_rum_(tuzemak)_in_Velichovky.jpg'),
  ('recipes/pui-la-cuptor-cu-cartofi.jpg', '615c2b0a4bb304709cdc461511518a7543f42855d46c059d6b7c2d74d3289a1f', 960, 612, 245656,
   'savoriurbane.com', 'toate drepturile rezervate', NULL,
   'https://savoriurbane.com/wp-content/uploads/2018/11/Pulpe-cu-cartofi-la-cuptor-cea-mai-simpl%C4%83-re%C8%9Bet%C4%83-savori-urbane.jpg'),
  ('recipes/risotto-cu-ciuperci.jpg', '5ec3e7dc3bab159586304b315bcc725353d8ceb86d4623f7154ad981066ca613', 960, 641, 126986,
   'Katrin Gilger', 'CC BY-SA 2.0', 'https://creativecommons.org/licenses/by-sa/2.0',
   'https://commons.wikimedia.org/wiki/File:Mushroom_Risotto_(4790048714).jpg'),
  ('recipes/salata-cu-pui-la-gratar.jpg', '67160be3c13ad89acf1b9b8851c99db105ae2be26ff06696ebef8babb62b0f42', 960, 540, 103374,
   'BOSTON66', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0',
   'https://commons.wikimedia.org/wiki/File:Grilled_Chicken_Vegetable_Salad.jpg'),
  ('recipes/sarmale.jpg', '56f7b4804c2a9a248b96988befc488873bfa0c20101cedbfdd93da0e366c011f', 960, 720, 158190,
   'Themightyquill', 'CC BY-SA 2.5', 'https://creativecommons.org/licenses/by-sa/2.5',
   'https://commons.wikimedia.org/wiki/File:Sarmalute_mamaliguta.JPG'),
  ('recipes/shakshuka.jpg', 'ef6d5c6c944895b548f5fddd0eb8caeb246029848cd9993b9468fb10e4648a21', 960, 720, 160106,
   'Calliopejen1', 'CC BY-SA 3.0', 'https://creativecommons.org/licenses/by-sa/3.0',
   'https://commons.wikimedia.org/wiki/File:Shakshuka_by_Calliopejen1.jpg'),
  ('recipes/somon-la-cuptor-cu-broccoli.jpg', '7320396044ae8698403fcdfeab75cad7985397dced1e8c0d1160053b2a0d2704', 960, 720, 217838,
   'Famartin', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0',
   'https://commons.wikimedia.org/wiki/File:2021-02-23_20_32_58_Herb-grilled_salmon,_asparagus_and_broccoli_at_the_Olive_Garden_in_Fair_Lakes,_Fairfax_County,_Virginia.jpg'),
  ('recipes/spaghete-bolognese.jpg', '01c0404c99e50366f3758a4ab9c960907abcceef3c1e91f137f7aba917c1b5f1', 960, 720, 206323,
   'Triplec85', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0',
   'https://commons.wikimedia.org/wiki/File:Spaghetti_Bolognese_von_Unico_Tauberbischofsheim.jpg'),
  ('recipes/spaghete-cu-creveti.jpg', '6801564a2db2fa2276803373be3712b125c3b5c60f1d272ae63becc5d62bf2ca', 960, 540, 300770,
   'Crowdmarketinghub', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0',
   'https://commons.wikimedia.org/wiki/File:Creamy_Mozzarella_Shrimp_Pasta.jpg'),
  ('recipes/supa-crema-de-dovleac.jpg', '79461733576897f7335744faf9f52ada9b966e717840615a0c8f7903c91dfbd2', 960, 720, 121700,
   'photonome', 'CC BY 2.0', 'https://creativecommons.org/licenses/by/2.0',
   'https://commons.wikimedia.org/wiki/File:Pumpkin_soup_with_ginger_and_roasted_pumpkin_seeds.jpg'),
  ('recipes/supa-crema-de-linte.jpg', '2cb6e96bc6f01a655f0c782c8f572d752c1ab02b550ee0f844abd0daa2d46da3', 960, 723, 118040,
   'Andy Li', 'CC0', 'http://creativecommons.org/publicdomain/zero/1.0/deed.en',
   'https://commons.wikimedia.org/wiki/File:Homemade_Lentil_Soup_-_Lavash_2025-02-10.jpg'),
  ('recipes/tocana-de-ciuperci-cu-mamaliga.jpg', 'a044397e9636c7542b9c0389c8c6cf4546d45d8d8581adb4c5bf24355d713a9c', 800, 640, 96707,
   'Andrea Nguyen', 'CC BY 2.0', 'https://creativecommons.org/licenses/by/2.0',
   'https://commons.wikimedia.org/wiki/File:Claypot_beef_stew_with_potatoes_and_mushrooms.jpg'),
  ('recipes/varza-calita-cu-carnati.jpg', 'c8b4cbcdc2738545c54b5b3cefaaa83fc85190af2a5b32d7df0251e44c25082d', 960, 632, 209895,
   'Ioanairinciuc', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0',
   'https://commons.wikimedia.org/wiki/File:Varz%C4%83_c%C4%83lit%C4%83_cu_c%C3%A2rn%C4%83ciori_%C8%99i_m%C4%83m%C4%83ligu%C8%9B%C4%83.jpg')
ON CONFLICT (path) DO UPDATE
SET sha256 = EXCLUDED.sha256, width = EXCLUDED.width, height = EXCLUDED.height, bytes = EXCLUDED.bytes,
    author = EXCLUDED.author, license = EXCLUDED.license, license_url = EXCLUDED.license_url,
    source_url = EXCLUDED.source_url;

DELETE FROM planner.recipe WHERE 'mock' = ANY (tags);

-- Ordinea de aici e ordinea id-urilor (aplicația propune primele 7 pentru săptămână).
CREATE TEMP TABLE mock_recipe (
  ord serial, slug text PRIMARY KEY, name_ro text, description text, servings smallint,
  prep_minutes smallint, cook_minutes smallint, steps text[], tags text[], source text
);
INSERT INTO mock_recipe (slug, name_ro, description, servings, prep_minutes, cook_minutes, steps, tags, source) VALUES
  ('paste-cu-ton-si-rosii', 'Paste cu ton și roșii',
   'Spaghete într-un sos rapid de roșii cu ton și usturoi.', 2, 10, 20,
   ARRAY['Pune apa la fiert pentru paste, cu sare.',
         'Călește ceapa tocată în ulei 5 minute, apoi adaugă usturoiul.',
         'Adaugă roșiile tocate și busuiocul și lasă sosul să fiarbă 10 minute.',
         'Fierbe spaghetele conform instrucțiunilor de pe pachet.',
         'Adaugă tonul scurs în sos, potrivește de sare și piper și amestecă cu pastele.'],
   ARRAY['mock', 'rapid', 'paste', 'peste'], 'mock'),

  ('pui-la-cuptor-cu-cartofi', 'Pulpe de pui la cuptor cu cartofi',
   'Pulpe de pui cu boia și cimbru, coapte în aceeași tavă cu cartofii.', 3, 15, 50,
   ARRAY['Preîncălzește cuptorul la 200 °C.',
         'Taie cartofii în sferturi și pune-i în tavă cu jumătate din ulei, sare și cimbru.',
         'Freacă pulpele cu restul de ulei, usturoi pisat, boia, sare și piper.',
         'Așază pulpele peste cartofi și coace 45–50 de minute, până se rumenesc.'],
   ARRAY['mock', 'cuptor', 'pui'], 'mock'),

  ('omleta-cu-legume-si-telemea', 'Omletă cu legume și telemea',
   'Omletă la tigaie cu ardei, roșii, ceapă și telemea.', 1, 10, 15,
   ARRAY['Taie ceapa, ardeiul și roșiile cuburi mici.',
         'Călește ceapa și ardeiul în ulei 5 minute, apoi adaugă roșiile.',
         'Bate ouăle cu puțină sare și piper și toarnă-le peste legume.',
         'Presară telemeaua sfărâmată, acoperă tigaia și gătește la foc mic 8–10 minute.',
         'Presară pătrunjel tocat înainte de servire.'],
   ARRAY['mock', 'rapid', 'vegetarian', 'oua'], 'mock'),

  ('orez-cu-pui-si-legume', 'Orez cu pui și legume',
   'Piept de pui călit cu morcovi și mazăre, gătit împreună cu orezul.', 2, 15, 30,
   ARRAY['Taie pieptul de pui cuburi și rumenește-l în ulei 5 minute.',
         'Adaugă ceapa tocată și morcovii tăiați rondele și călește încă 5 minute.',
         'Adaugă orezul spălat, 350 ml apă, sare și piper; fierbe acoperit 15 minute.',
         'Adaugă mazărea și mai fierbe 5 minute, până orezul absoarbe apa.',
         'Presară pătrunjel tocat.'],
   ARRAY['mock', 'pui', 'o-singura-oala'], 'mock'),

  ('chili-con-carne', 'Chili con carne',
   'Carne tocată cu fasole roșie, ardei și roșii, gătită lent.', 3, 15, 40,
   ARRAY['Călește ceapa și ardeiul tocate în ulei 5 minute.',
         'Adaugă carnea tocată și rumenește-o, sfărâmând-o cu lingura.',
         'Adaugă usturoiul, boiaua, roșiile tocate, sare și piper.',
         'Adaugă fasolea scursă și fierbe la foc mic 25–30 de minute.'],
   ARRAY['mock', 'carne', 'o-singura-oala'], 'mock'),

  ('peste-la-cuptor-cu-cartofi', 'File de pește la cuptor cu cartofi și lămâie',
   'Pește alb copt peste cartofi felii, cu lămâie și usturoi.', 1, 15, 40,
   ARRAY['Preîncălzește cuptorul la 200 °C.',
         'Taie cartofii felii subțiri, amestecă-i cu jumătate din ulei și sare și coace-i 20 de minute.',
         'Așază fileurile de pește peste cartofi; stropește-le cu ulei, zeamă de lămâie, usturoi, sare și piper.',
         'Coace încă 15–20 de minute și servește cu pătrunjel și felii de lămâie.'],
   ARRAY['mock', 'cuptor', 'peste'], 'mock'),

  ('risotto-cu-ciuperci', 'Risotto cu ciuperci',
   'Orez cremos cu ciuperci champignon, unt și Grana Padano.', 2, 10, 30,
   ARRAY['Călește ceapa tocată în ulei și jumătate din unt, 5 minute.',
         'Adaugă ciupercile feliate și usturoiul și gătește până lasă apa și se evaporă.',
         'Adaugă orezul și amestecă 2 minute.',
         'Adaugă treptat 500 ml de apă fierbinte, câte un polonic, amestecând, timp de 18–20 de minute.',
         'Ia de pe foc, adaugă restul de unt și Grana Padano, sare și piper. Lasă 2 minute acoperit.'],
   ARRAY['mock', 'vegetarian', 'orez'], 'mock'),

  ('ciorba-de-perisoare', 'Ciorbă de perișoare',
   'Perișoare de porc cu orez, fierte în zeamă de legume acrită cu borș și leuștean.', 4, 25, 45,
   ARRAY['Fierbe 2 l de apă cu sare, ceapa tocată și legumele tăiate cubulețe, 15 minute.',
         'Amestecă carnea tocată cu orezul, oul, sare și piper și formează perișoare cât o nucă.',
         'Pune perișoarele în ciorbă, câte una, și fierbe la foc mic 20 de minute.',
         'Adaugă roșiile pasate și borșul și mai fierbe 5 minute.',
         'Ia de pe foc și presară leușteanul tocat.'],
   ARRAY['mock', 'ciorba', 'carne', 'romanesc'], 'mock'),

  ('tocana-de-ciuperci-cu-mamaliga', 'Tocăniță de ciuperci cu mămăligă',
   'Ciuperci călite cu ceapă și usturoi, înăbușite în sos de roșii, cu mămăligă moale.', 2, 15, 30,
   ARRAY['Călește ceapa tocată în ulei 5 minute.',
         'Adaugă ciupercile tăiate sferturi și gătește până lasă apa și se evaporă.',
         'Adaugă usturoiul, roșiile pasate, cimbrul, sare și piper și înăbușă 15 minute.',
         'Pentru mămăligă fierbe 600 ml apă cu sare, adaugă mălaiul în ploaie și amestecă 10–12 minute.',
         'Servește tocănița peste mămăligă, cu mărar tocat.'],
   ARRAY['mock', 'vegetarian', 'romanesc'], 'mock'),

  ('paste-cu-ciuperci-si-smantana', 'Paste cu ciuperci și smântână',
   'Penne cu ciuperci rumenite, usturoi și un sos de smântână cu Grana Padano.', 2, 10, 20,
   ARRAY['Fierbe pastele în apă cu sare, conform instrucțiunilor de pe pachet.',
         'Rumenește ciupercile feliate în unt, apoi adaugă ceapa și usturoiul și călește 3 minute.',
         'Adaugă smântâna și câteva linguri din apa pastelor și lasă sosul să scadă 3 minute.',
         'Amestecă pastele în sos, adaugă Grana Padano, sare și piper.'],
   ARRAY['mock', 'vegetarian', 'paste', 'rapid'], 'mock'),

  ('supa-crema-de-linte', 'Supă cremă de linte',
   'Linte verde fiartă cu morcovi, ceapă și roșii, pasată și acrită cu lămâie.', 3, 10, 35,
   ARRAY['Călește ceapa și morcovii tocați în ulei 5 minute, apoi adaugă usturoiul și curry-ul.',
         'Adaugă lintea spălată, roșiile pasate și 1,2 l de apă.',
         'Fierbe acoperit 30 de minute, până lintea e moale.',
         'Pasează supa, potrivește de sare și piper și adaugă zeama de lămâie.'],
   ARRAY['mock', 'vegan', 'supa'], 'mock'),

  ('ostropel-de-pui', 'Ostropel de pui',
   'Pulpe de pui dezosate în sos gros de roșii cu mult usturoi, cu cartofi natur.', 3, 15, 45,
   ARRAY['Taie carnea bucăți, sărează și rumenește-o în ulei pe toate părțile.',
         'Presară făina peste carne, amestecă 1 minut, apoi adaugă roșiile pasate și 300 ml apă.',
         'Adaugă cimbrul și fierbe la foc mic 30 de minute.',
         'Fierbe cartofii curățați în apă cu sare 20 de minute.',
         'Adaugă usturoiul pisat în sos la final și servește cu cartofii și pătrunjel.'],
   ARRAY['mock', 'pui', 'romanesc'], 'mock'),

  ('sarmale', 'Sarmale în foi de varză murată',
   'Sarmale cu carne de porc și orez, fierte încet în sos de roșii, cu mămăligă și smântână.', 4, 45, 150,
   ARRAY['Desfă foile de varză și taie restul varzei fâșii; pune fâșiile pe fundul oalei.',
         'Călește ceapa tocată în ulei, amestec-o cu carnea, orezul, cimbrul, sare și piper.',
         'Pune câte o lingură de umplutură pe fiecare foaie și rulează strâns.',
         'Așază sarmalele în oală, adaugă dafinul, roșiile pasate cu pasta de tomate și apă cât să le acopere.',
         'Fierbe la foc mic 2 ore și jumătate, cu capacul pus.',
         'Servește cu mămăligă și smântână.'],
   ARRAY['mock', 'carne', 'romanesc'], 'mock'),

  ('mancare-de-mazare-cu-pui', 'Mâncare de mazăre cu pui',
   'Mazăre fiartă înăbușit cu pui, ceapă, morcov și roșii, cu mărar.', 3, 15, 40,
   ARRAY['Rumenește puiul tăiat bucăți în ulei, apoi scoate-l pe o farfurie.',
         'Călește ceapa și morcovul în aceeași oală 5 minute.',
         'Adaugă mazărea, puiul, roșiile pasate și 300 ml apă, sare și piper.',
         'Fierbe la foc mic 25 de minute și presară mărar tocat.'],
   ARRAY['mock', 'pui', 'romanesc', 'o-singura-oala'], 'mock'),

  ('ciorba-de-legume', 'Ciorbă de legume',
   'Ciorbă ușoară de legume cu fasole verde și mazăre, acrită cu borș.', 4, 15, 35,
   ARRAY['Călește ceapa, ardeiul și legumele pentru supă în ulei 5 minute.',
         'Adaugă 2 l de apă cu sare și cartofii tăiați cuburi și fierbe 15 minute.',
         'Adaugă fasolea verde, mazărea și roșiile pasate și mai fierbe 10 minute.',
         'Adaugă borșul, dă un clocot și presară leușteanul.'],
   ARRAY['mock', 'vegan', 'ciorba', 'romanesc'], 'mock'),

  ('iahnie-de-fasole', 'Iahnie de fasole',
   'Fasole albă fiartă și înăbușită cu ceapă călită, boia și pastă de tomate.', 4, 15, 90,
   ARRAY['Pune fasolea la înmuiat de seara, în apă rece.',
         'Fierbe fasolea în apă proaspătă 60–70 de minute, până se înmoaie; păstrează o cană de zeamă.',
         'Călește ceapa și morcovul în ulei 10 minute, adaugă boiaua și pasta de tomate.',
         'Adaugă fasolea scursă, zeama păstrată, dafinul, cimbrul, sare și piper.',
         'Coace la cuptor sau fierbe la foc mic încă 20 de minute, până se leagă.'],
   ARRAY['mock', 'vegan', 'romanesc'], 'mock'),

  ('musaca-de-cartofi', 'Musaca de cartofi',
   'Straturi de cartofi și carne tocată, coapte sub un strat de ou cu smântână.', 4, 30, 60,
   ARRAY['Preîncălzește cuptorul la 190 °C. Taie cartofii felii subțiri.',
         'Călește ceapa în ulei, adaugă carnea tocată, roșiile pasate, cimbrul, sare și piper; gătește 10 minute.',
         'Așază în tavă straturi de cartofi și carne, începând și terminând cu cartofi.',
         'Toarnă laptele și coace acoperit 40 de minute.',
         'Bate ouăle cu smântâna, toarnă-le deasupra și coace descoperit încă 15–20 de minute.'],
   ARRAY['mock', 'carne', 'cuptor', 'romanesc'], 'mock'),

  ('spaghete-bolognese', 'Spaghete bolognese',
   'Ragù de vită cu roșii, morcov și ceapă, gătit lent, cu spaghete și Grana Padano.', 3, 15, 45,
   ARRAY['Călește ceapa, morcovul și usturoiul tocate mărunt în ulei 8 minute.',
         'Adaugă carnea tocată și rumenește-o, sfărâmând-o cu lingura.',
         'Adaugă roșiile pasate, sare și piper și fierbe la foc mic 30 de minute.',
         'Fierbe spaghetele, scurge-le și amestecă-le cu sosul.',
         'Servește cu Grana Padano ras și busuioc.'],
   ARRAY['mock', 'paste', 'carne'], 'mock'),

  ('somon-la-cuptor-cu-broccoli', 'Somon la cuptor cu broccoli și cartofi',
   'File de somon copt cu lămâie și usturoi, alături de broccoli și cartofi.', 2, 10, 30,
   ARRAY['Preîncălzește cuptorul la 200 °C.',
         'Taie cartofii cuburi, amestecă-i cu jumătate din ulei și sare și coace-i 15 minute.',
         'Adaugă în tavă buchețelele de broccoli și fileurile de somon.',
         'Stropește cu restul de ulei, zeamă de lămâie și usturoi pisat, sare și piper.',
         'Coace încă 12–15 minute, până somonul se desface ușor.'],
   ARRAY['mock', 'peste', 'cuptor'], 'mock'),

  ('curry-de-naut-cu-spanac', 'Curry de năut cu spanac',
   'Năut gătit în lapte de cocos cu roșii, ghimbir și curry, cu spanac și orez.', 3, 10, 25,
   ARRAY['Pune orezul la fiert în dublul cantității de apă, cu sare.',
         'Călește ceapa în ulei 5 minute, apoi usturoiul, ghimbirul ras și curry-ul, 1 minut.',
         'Adaugă roșiile, năutul scurs și laptele de cocos și fierbe 15 minute.',
         'Adaugă spanacul și amestecă până se înmoaie. Servește cu orez.'],
   ARRAY['mock', 'vegan', 'rapid'], 'mock'),

  ('piept-de-pui-cu-piure', 'Piept de pui la tigaie cu piure',
   'Piept de pui rumenit cu cimbru și usturoi, cu piure de cartofi cu unt.', 2, 10, 25,
   ARRAY['Fierbe cartofii curățați în apă cu sare 20 de minute.',
         'Bate pieptul de pui să aibă grosime egală, condimentează cu sare, piper și cimbru.',
         'Rumenește-l în ulei 5–6 minute pe fiecare parte; adaugă usturoiul în ultimul minut.',
         'Pasează cartofii cu untul și laptele cald și servește alături de pui.'],
   ARRAY['mock', 'pui', 'rapid'], 'mock'),

  ('ghiveci-de-legume', 'Ghiveci de legume',
   'Vinete, dovlecei, ardei și fasole verde înăbușite cu ceapă și roșii.', 3, 20, 45,
   ARRAY['Taie toate legumele cuburi de mărime apropiată.',
         'Călește ceapa și morcovul în ulei 5 minute, apoi adaugă ardeii și vinetele.',
         'După 10 minute adaugă dovleceii, fasolea verde și usturoiul.',
         'Adaugă roșiile pasate, sare și piper și înăbușă la foc mic 25 de minute.',
         'Presară pătrunjel tocat.'],
   ARRAY['mock', 'vegan', 'romanesc'], 'mock'),

  ('salata-cu-pui-la-gratar', 'Salată cu pui la grătar',
   'Salată romana cu roșii cherry și castravete, piept de pui la grătar și Grana Padano.', 2, 15, 15,
   ARRAY['Condimentează pieptul de pui cu sare și piper și frige-l pe grill sau în tigaie 6 minute pe parte.',
         'Rupe salata, taie roșiile în jumătăți și castravetele felii.',
         'Amestecă uleiul de măsline cu zeama de lămâie, sare și piper.',
         'Taie puiul fâșii, pune-l peste salată, toarnă dressingul și presară Grana Padano.'],
   ARRAY['mock', 'pui', 'rapid', 'salata'], 'mock'),

  ('shakshuka', 'Shakshuka',
   'Ouă coapte în sos de roșii cu ardei, ceapă și boia, cu telemea sfărâmată.', 2, 10, 25,
   ARRAY['Călește ceapa și ardeiul în ulei de măsline 8 minute, apoi usturoiul și boiaua.',
         'Adaugă roșiile, sare și piper și fierbe sosul 10 minute.',
         'Fă 4 adâncituri în sos și sparge câte un ou în fiecare.',
         'Acoperă și gătește la foc mic 6–8 minute, până se leagă albușurile.',
         'Presară telemeaua și pătrunjelul.'],
   ARRAY['mock', 'vegetarian', 'oua', 'rapid'], 'mock'),

  ('varza-calita-cu-carnati', 'Varză călită cu cârnați',
   'Varză murată călită cu ceapă și roșii, cu cârnați rumeniți și mămăligă.', 3, 15, 60,
   ARRAY['Clătește varza dacă e prea acră și scurge-o bine.',
         'Călește ceapa în ulei, adaugă varza și călește 15 minute, amestecând.',
         'Adaugă pasta de tomate, dafinul, cimbrul, piperul și 200 ml apă și înăbușă 30 de minute.',
         'Rumenește cârnații separat, apoi pune-i peste varză și mai gătește 10 minute.',
         'Servește cu mămăligă.'],
   ARRAY['mock', 'carne', 'romanesc'], 'mock'),

  ('mamaliga-cu-branza-si-smantana', 'Mămăligă cu brânză, smântână și ou',
   'Mămăligă moale cu unt, telemea sfărâmată, smântână și ou ochi.', 2, 5, 20,
   ARRAY['Fierbe 800 ml apă cu sare, adaugă mălaiul în ploaie și amestecă 12–15 minute.',
         'Adaugă untul în mămăligă și amestecă.',
         'Prăjește ouăle ochiuri.',
         'Servește mămăliga cu telemea sfărâmată, smântână și ou.'],
   ARRAY['mock', 'vegetarian', 'romanesc', 'rapid'], 'mock'),

  ('supa-crema-de-dovleac', 'Supă cremă de dovleac',
   'Dovleac copt fiert cu cartof, morcov și ghimbir, pasat cu smântână.', 3, 15, 35,
   ARRAY['Călește ceapa în unt 5 minute, apoi usturoiul și ghimbirul ras.',
         'Adaugă dovleacul, cartoful și morcovul tăiate cuburi și 1 l de apă cu sare.',
         'Fierbe 25 de minute, până legumele sunt moi.',
         'Pasează supa, adaugă smântâna și potrivește de sare și piper.'],
   ARRAY['mock', 'vegetarian', 'supa'], 'mock'),

  ('ceafa-de-porc-cu-cartofi', 'Ceafă de porc cu cartofi și salată de varză roșie',
   'Ceafă de porc la tigaie cu boia și usturoi, cartofi prăjiți la cuptor și salată de varză roșie.', 2, 20, 35,
   ARRAY['Preîncălzește cuptorul la 220 °C. Taie cartofii felii groase, amestecă-i cu jumătate din ulei și sare și coace-i 30 de minute.',
         'Taie varza fideluță, frec-o cu sare, apoi adaugă oțetul și puțin ulei.',
         'Condimentează ceafa cu sare, piper, boia și usturoi.',
         'Frige ceafa în tigaie fierbinte, cu restul de ulei, 4–5 minute pe fiecare parte.',
         'Servește cu cartofii și salata.'],
   ARRAY['mock', 'carne'], 'mock'),

  ('spaghete-cu-creveti', 'Spaghete cu creveți și usturoi',
   'Spaghete cu creveți căliți în ulei de măsline cu usturoi, roșii cherry și lămâie.', 2, 10, 15,
   ARRAY['Fierbe spaghetele în apă cu sare.',
         'Călește usturoiul feliat și ardeiul iute în ulei de măsline 1 minut.',
         'Adaugă creveții și roșiile cherry tăiate în jumătăți și gătește 3–4 minute.',
         'Adaugă spaghetele cu puțină apă de la fiert, zeama de lămâie, sare, piper și pătrunjel.'],
   ARRAY['mock', 'paste', 'peste', 'rapid'], 'mock'),

  ('paste-cu-pesto-si-rosii-cherry', 'Paste cu pesto și roșii cherry',
   'Spaghete cu pesto, roșii cherry și mozzarella.', 2, 5, 12,
   ARRAY['Fierbe spaghetele în apă cu sare.',
         'Taie roșiile cherry în jumătăți și mozzarella cuburi.',
         'Amestecă pastele scurse cu pesto și 2–3 linguri din apa de la fiert.',
         'Adaugă roșiile și mozzarella și servește imediat.'],
   ARRAY['mock', 'vegetarian', 'paste', 'rapid'], 'mock');

-- Fiecare rețetă primește poza 'recipes/<slug>.jpg'; image_id e NOT NULL, iar verificarea de la final
-- prinde rețetele rămase pe dinafară din lipsă de poză.
INSERT INTO planner.recipe (slug, name_ro, description, servings, prep_minutes, cook_minutes, steps, tags, source, image_id)
SELECT m.slug, m.name_ro, m.description, m.servings, m.prep_minutes, m.cook_minutes, m.steps, m.tags, m.source, i.id
FROM mock_recipe m
JOIN planner.image i ON i.path = 'recipes/' || m.slug || '.jpg'
ORDER BY m.ord;

-- Cantitățile sunt pentru numărul de porții al rețetei (recipe.servings); display_text e ce vede
-- utilizatorul în aplicație. Scalate din varianta inițială de 4 porții și rotunjite la ce se folosește
-- în practică (o conservă întreagă, un cățel de usturoi).
CREATE TEMP TABLE mock_recipe_line (
  recipe_slug text, position smallint, ingredient_slug text, quantity numeric,
  unit catalog.base_unit, display_text text, preparation text, is_optional boolean
);
INSERT INTO mock_recipe_line VALUES
  -- 2 porții
  ('paste-cu-ton-si-rosii', 1, 'spaghete',              250, 'g',   '250 g',          NULL,                false),
  ('paste-cu-ton-si-rosii', 2, 'ton-conserva',          160, 'g',   '1 conservă',     'scurs',             false),
  ('paste-cu-ton-si-rosii', 3, 'rosii-tocate-conserva', 200, 'g',   '1/2 conservă',   NULL,                false),
  ('paste-cu-ton-si-rosii', 4, 'ceapa',                 0.5, 'buc', '1/2 ceapă',      'tocată mărunt',     false),
  ('paste-cu-ton-si-rosii', 5, 'usturoi',               2,   'buc', '2 căței',        'pisat',             false),
  ('paste-cu-ton-si-rosii', 6, 'ulei',                  15,  'ml',  '1 lingură',      NULL,                false),
  ('paste-cu-ton-si-rosii', 7, 'busuioc',               1,   'g',   '1/2 linguriță',  NULL,                true),
  ('paste-cu-ton-si-rosii', 8, 'sare',                  5,   'g',   'după gust',      NULL,                false),
  ('paste-cu-ton-si-rosii', 9, 'piper',                 0.5, 'g',   'după gust',      NULL,                false),

  -- 3 porții
  ('pui-la-cuptor-cu-cartofi', 1, 'pulpe-pui',  750, 'g',   '3 pulpe (750 g)', NULL,                false),
  ('pui-la-cuptor-cu-cartofi', 2, 'cartofi',    750, 'g',   '750 g',           'tăiați în sferturi', false),
  ('pui-la-cuptor-cu-cartofi', 3, 'ulei',       30,  'ml',  '2 linguri',       NULL,                false),
  ('pui-la-cuptor-cu-cartofi', 4, 'usturoi',    3,   'buc', '3 căței',         'pisat',             false),
  ('pui-la-cuptor-cu-cartofi', 5, 'boia-dulce', 4,   'g',   '1 linguriță rasă', NULL,               false),
  ('pui-la-cuptor-cu-cartofi', 6, 'cimbru',     2,   'g',   '1 linguriță',     NULL,                false),
  ('pui-la-cuptor-cu-cartofi', 7, 'sare',       8,   'g',   'după gust',       NULL,                false),
  ('pui-la-cuptor-cu-cartofi', 8, 'piper',      1,   'g',   'după gust',       NULL,                false),

  -- 1 porție
  ('omleta-cu-legume-si-telemea', 1, 'oua',        2,    'buc', '2 ouă',          NULL,                false),
  ('omleta-cu-legume-si-telemea', 2, 'ardei-gras', 0.5,  'buc', '1/2 ardei',      'tăiat cuburi',      false),
  ('omleta-cu-legume-si-telemea', 3, 'rosii',      0.5,  'buc', '1/2 roșie',      'tăiată cuburi',     false),
  ('omleta-cu-legume-si-telemea', 4, 'ceapa',      0.25, 'buc', '1/4 ceapă',      'tocată',            false),
  ('omleta-cu-legume-si-telemea', 5, 'telemea',    40,   'g',   '40 g',           'sfărâmată',         false),
  ('omleta-cu-legume-si-telemea', 6, 'ulei',       10,   'ml',  '2 lingurițe',    NULL,                false),
  ('omleta-cu-legume-si-telemea', 7, 'patrunjel',  0.15, 'buc', 'câteva fire',    'tocat',             true),
  ('omleta-cu-legume-si-telemea', 8, 'sare',       1,    'g',   'după gust',      NULL,                false),
  ('omleta-cu-legume-si-telemea', 9, 'piper',      0.5,  'g',   'după gust',      NULL,                false),

  -- 2 porții
  ('orez-cu-pui-si-legume', 1, 'piept-pui',        300,  'g',   '300 g',         'tăiat cuburi',      false),
  ('orez-cu-pui-si-legume', 2, 'orez',             150,  'g',   '150 g',         'spălat',            false),
  ('orez-cu-pui-si-legume', 3, 'morcovi',          1,    'buc', '1 morcov',      'tăiat rondele',     false),
  ('orez-cu-pui-si-legume', 4, 'mazare-congelata', 150,  'g',   '150 g',         NULL,                false),
  ('orez-cu-pui-si-legume', 5, 'ceapa',            0.5,  'buc', '1/2 ceapă',     'tocată',            false),
  ('orez-cu-pui-si-legume', 6, 'ulei',             15,   'ml',  '1 lingură',     NULL,                false),
  ('orez-cu-pui-si-legume', 7, 'patrunjel',        0.25, 'buc', 'o mână mică',   'tocat',             true),
  ('orez-cu-pui-si-legume', 8, 'sare',             4,    'g',   'după gust',     NULL,                false),
  ('orez-cu-pui-si-legume', 9, 'piper',            0.5,  'g',   'după gust',     NULL,                false),

  -- 3 porții
  ('chili-con-carne', 1, 'carne-tocata-vita-porc', 400, 'g',   '400 g',            NULL,                false),
  ('chili-con-carne', 2, 'fasole-rosie-conserva',  600, 'g',   '1 conservă și 1/2', 'scursă',           false),
  ('chili-con-carne', 3, 'rosii-tocate-conserva',  400, 'g',   '1 conservă',       NULL,                false),
  ('chili-con-carne', 4, 'ceapa',                  1,   'buc', '1 ceapă',          'tocată',            false),
  ('chili-con-carne', 5, 'ardei-gras',             1,   'buc', '1 ardei',          'tocat',             false),
  ('chili-con-carne', 6, 'usturoi',                2,   'buc', '2 căței',          'pisat',             false),
  ('chili-con-carne', 7, 'boia-dulce',             8,   'g',   '1 și 1/2 lingurițe', NULL,              false),
  ('chili-con-carne', 8, 'ulei',                   15,  'ml',  '1 lingură',        NULL,                false),
  ('chili-con-carne', 9, 'sare',                   6,   'g',   'după gust',        NULL,                false),
  ('chili-con-carne', 10,'piper',                  1,   'g',   'după gust',        NULL,                false),

  -- 1 porție
  ('peste-la-cuptor-cu-cartofi', 1, 'file-peste-alb', 150,  'g',   '150 g',       'decongelat',       false),
  ('peste-la-cuptor-cu-cartofi', 2, 'cartofi',        200,  'g',   '200 g',       'tăiați felii',     false),
  ('peste-la-cuptor-cu-cartofi', 3, 'lamaie',         0.5,  'buc', '1/2 lămâie',  NULL,               false),
  ('peste-la-cuptor-cu-cartofi', 4, 'usturoi',        1,    'buc', '1 cățel',     'pisat',            false),
  ('peste-la-cuptor-cu-cartofi', 5, 'ulei',           10,   'ml',  '2 lingurițe', NULL,               false),
  ('peste-la-cuptor-cu-cartofi', 6, 'patrunjel',      0.15, 'buc', 'câteva fire', 'tocat',            true),
  ('peste-la-cuptor-cu-cartofi', 7, 'sare',           2,    'g',   'după gust',   NULL,               false),
  ('peste-la-cuptor-cu-cartofi', 8, 'piper',          0.5,  'g',   'după gust',   NULL,               false),

  -- 2 porții
  ('risotto-cu-ciuperci', 1, 'orez',         160,  'g',   '160 g',          NULL,               false),
  ('risotto-cu-ciuperci', 2, 'ciuperci',     250,  'g',   '250 g',          'feliate',          false),
  ('risotto-cu-ciuperci', 3, 'ceapa',        0.5,  'buc', '1/2 ceapă',      'tocată mărunt',    false),
  ('risotto-cu-ciuperci', 4, 'usturoi',      1,    'buc', '1 cățel',        'pisat',            false),
  ('risotto-cu-ciuperci', 5, 'unt',          20,   'g',   '20 g',           NULL,               false),
  ('risotto-cu-ciuperci', 6, 'grana-padano', 30,   'g',   '30 g',           'ras',              false),
  ('risotto-cu-ciuperci', 7, 'ulei',         10,   'ml',  '2 lingurițe',    NULL,               false),
  ('risotto-cu-ciuperci', 8, 'patrunjel',    0.25, 'buc', 'o mână mică',    'tocat',            true),
  ('risotto-cu-ciuperci', 9, 'sare',         3,    'g',   'după gust',      NULL,               false),
  ('risotto-cu-ciuperci', 10,'piper',        0.5,  'g',   'după gust',      NULL,               false),

  -- 4 porții
  ('ciorba-de-perisoare', 1, 'carne-tocata-porc', 400,  'g',   '400 g',           NULL,               false),
  ('ciorba-de-perisoare', 2, 'orez',              50,   'g',   '3 linguri',       'spălat',           false),
  ('ciorba-de-perisoare', 3, 'oua',               1,    'buc', '1 ou',            NULL,               false),
  ('ciorba-de-perisoare', 4, 'ceapa',             1,    'buc', '1 ceapă',         'tocată',           false),
  ('ciorba-de-perisoare', 5, 'legume-supa',       400,  'g',   '400 g',           'tăiate cubulețe',  false),
  ('ciorba-de-perisoare', 6, 'rosii-pasate',      200,  'g',   '200 g',           NULL,               false),
  ('ciorba-de-perisoare', 7, 'bors',              500,  'ml',  '500 ml',          NULL,               false),
  ('ciorba-de-perisoare', 8, 'leustean',          0.5,  'buc', '1/2 legătură',    'tocat',            false),
  ('ciorba-de-perisoare', 9, 'sare',              10,   'g',   'după gust',       NULL,               false),
  ('ciorba-de-perisoare', 10,'piper',             1,    'g',   'după gust',       NULL,               false),

  -- 2 porții
  ('tocana-de-ciuperci-cu-mamaliga', 1, 'ciuperci',     500,  'g',   '500 g',         'tăiate sferturi', false),
  ('tocana-de-ciuperci-cu-mamaliga', 2, 'ceapa',        1,    'buc', '1 ceapă',       'tocată',          false),
  ('tocana-de-ciuperci-cu-mamaliga', 3, 'usturoi',      2,    'buc', '2 căței',       'pisat',           false),
  ('tocana-de-ciuperci-cu-mamaliga', 4, 'rosii-pasate', 200,  'g',   '200 g',         NULL,              false),
  ('tocana-de-ciuperci-cu-mamaliga', 5, 'ulei',         20,   'ml',  '1 lingură și 1/2', NULL,           false),
  ('tocana-de-ciuperci-cu-mamaliga', 6, 'cimbru',       1,    'g',   '1/2 linguriță', NULL,              false),
  ('tocana-de-ciuperci-cu-mamaliga', 7, 'malai',        150,  'g',   '150 g',         NULL,              false),
  ('tocana-de-ciuperci-cu-mamaliga', 8, 'marar',        0.25, 'buc', 'câteva fire',   'tocat',           true),
  ('tocana-de-ciuperci-cu-mamaliga', 9, 'sare',         5,    'g',   'după gust',     NULL,              false),
  ('tocana-de-ciuperci-cu-mamaliga', 10,'piper',        0.5,  'g',   'după gust',     NULL,              false),

  -- 2 porții
  ('paste-cu-ciuperci-si-smantana', 1, 'paste-scurte', 200,  'g',   '200 g',        NULL,              false),
  ('paste-cu-ciuperci-si-smantana', 2, 'ciuperci',     300,  'g',   '300 g',        'feliate',         false),
  ('paste-cu-ciuperci-si-smantana', 3, 'smantana',     150,  'g',   '150 g',        NULL,              false),
  ('paste-cu-ciuperci-si-smantana', 4, 'ceapa',        0.5,  'buc', '1/2 ceapă',    'tocată',          false),
  ('paste-cu-ciuperci-si-smantana', 5, 'usturoi',      2,    'buc', '2 căței',      'pisat',           false),
  ('paste-cu-ciuperci-si-smantana', 6, 'unt',          15,   'g',   '15 g',         NULL,              false),
  ('paste-cu-ciuperci-si-smantana', 7, 'grana-padano', 20,   'g',   '20 g',         'ras',             false),
  ('paste-cu-ciuperci-si-smantana', 8, 'patrunjel',    0.15, 'buc', 'câteva fire',  'tocat',           true),
  ('paste-cu-ciuperci-si-smantana', 9, 'sare',         4,    'g',   'după gust',    NULL,              false),
  ('paste-cu-ciuperci-si-smantana', 10,'piper',        0.5,  'g',   'după gust',    NULL,              false),

  -- 3 porții
  ('supa-crema-de-linte', 1, 'linte',        200, 'g',   '200 g',          'spălată',          false),
  ('supa-crema-de-linte', 2, 'ceapa',        1,   'buc', '1 ceapă',        'tocată',           false),
  ('supa-crema-de-linte', 3, 'morcovi',      2,   'buc', '2 morcovi',      'tăiați rondele',   false),
  ('supa-crema-de-linte', 4, 'usturoi',      2,   'buc', '2 căței',        'pisat',            false),
  ('supa-crema-de-linte', 5, 'rosii-pasate', 200, 'g',   '200 g',          NULL,               false),
  ('supa-crema-de-linte', 6, 'ulei',         20,  'ml',  '1 lingură și 1/2', NULL,             false),
  ('supa-crema-de-linte', 7, 'curry',        3,   'g',   '1 linguriță',    NULL,               false),
  ('supa-crema-de-linte', 8, 'lamaie',       0.5, 'buc', '1/2 lămâie',     'stoarsă',          false),
  ('supa-crema-de-linte', 9, 'sare',         6,   'g',   'după gust',      NULL,               false),
  ('supa-crema-de-linte', 10,'piper',        0.5, 'g',   'după gust',      NULL,               false),

  -- 3 porții
  ('ostropel-de-pui', 1, 'pulpe-pui-dezosate', 600,  'g',   '600 g',         'tăiate bucăți',  false),
  ('ostropel-de-pui', 2, 'usturoi',            6,    'buc', '6 căței',       'pisat',          false),
  ('ostropel-de-pui', 3, 'rosii-pasate',       400,  'g',   '400 g',         NULL,             false),
  ('ostropel-de-pui', 4, 'faina',              15,   'g',   '1 lingură',     NULL,             false),
  ('ostropel-de-pui', 5, 'ulei',               20,   'ml',  '1 lingură și 1/2', NULL,          false),
  ('ostropel-de-pui', 6, 'cimbru',             1,    'g',   '1/2 linguriță', NULL,             false),
  ('ostropel-de-pui', 7, 'cartofi',            600,  'g',   '600 g',         'curățați',       false),
  ('ostropel-de-pui', 8, 'patrunjel',          0.25, 'buc', 'o mână mică',   'tocat',          true),
  ('ostropel-de-pui', 9, 'sare',               6,    'g',   'după gust',     NULL,             false),
  ('ostropel-de-pui', 10,'piper',              1,    'g',   'după gust',     NULL,             false),

  -- 4 porții
  ('sarmale', 1, 'varza-murata',      1000, 'g',   '1 varză murată mică', NULL,            false),
  ('sarmale', 2, 'carne-tocata-porc', 500,  'g',   '500 g',            NULL,               false),
  ('sarmale', 3, 'orez',              70,   'g',   '70 g',             'spălat',           false),
  ('sarmale', 4, 'ceapa',             1,    'buc', '1 ceapă',          'tocată',           false),
  ('sarmale', 5, 'rosii-pasate',      300,  'g',   '300 g',            NULL,               false),
  ('sarmale', 6, 'pasta-tomate',      30,   'g',   '1 lingură',        NULL,               false),
  ('sarmale', 7, 'ulei',              20,   'ml',  '1 lingură și 1/2', NULL,               false),
  ('sarmale', 8, 'cimbru',            1,    'g',   '1/2 linguriță',    NULL,               false),
  ('sarmale', 9, 'foi-dafin',         0.5,  'g',   '2 foi',            NULL,               false),
  ('sarmale', 10,'malai',             200,  'g',   '200 g',            'pentru mămăligă',  false),
  ('sarmale', 11,'smantana',          100,  'g',   '100 g',            NULL,               false),
  ('sarmale', 12,'sare',              8,    'g',   'după gust',        NULL,               false),
  ('sarmale', 13,'piper',             1,    'g',   'după gust',        NULL,               false),

  -- 3 porții
  ('mancare-de-mazare-cu-pui', 1, 'pulpe-pui-dezosate', 450, 'g',   '450 g',        'tăiate bucăți',  false),
  ('mancare-de-mazare-cu-pui', 2, 'mazare-congelata',   600, 'g',   '600 g',        NULL,             false),
  ('mancare-de-mazare-cu-pui', 3, 'ceapa',              1,   'buc', '1 ceapă',      'tocată',         false),
  ('mancare-de-mazare-cu-pui', 4, 'morcovi',            1,   'buc', '1 morcov',     'ras',            false),
  ('mancare-de-mazare-cu-pui', 5, 'rosii-pasate',       200, 'g',   '200 g',        NULL,             false),
  ('mancare-de-mazare-cu-pui', 6, 'ulei',               20,  'ml',  '1 lingură și 1/2', NULL,         false),
  ('mancare-de-mazare-cu-pui', 7, 'marar',              0.5, 'buc', '1/2 legătură', 'tocat',          false),
  ('mancare-de-mazare-cu-pui', 8, 'sare',               6,   'g',   'după gust',    NULL,             false),
  ('mancare-de-mazare-cu-pui', 9, 'piper',              0.5, 'g',   'după gust',    NULL,             false),

  -- 4 porții
  ('ciorba-de-legume', 1, 'legume-supa',      500, 'g',   '500 g',         'tăiate cubulețe', false),
  ('ciorba-de-legume', 2, 'cartofi',          300, 'g',   '2 cartofi',     'tăiați cuburi',   false),
  ('ciorba-de-legume', 3, 'fasole-verde',     200, 'g',   '200 g',         NULL,              false),
  ('ciorba-de-legume', 4, 'mazare-congelata', 150, 'g',   '150 g',         NULL,              false),
  ('ciorba-de-legume', 5, 'ardei-gras',       1,   'buc', '1 ardei',       'tocat',           false),
  ('ciorba-de-legume', 6, 'ceapa',            1,   'buc', '1 ceapă',       'tocată',          false),
  ('ciorba-de-legume', 7, 'rosii-pasate',     200, 'g',   '200 g',         NULL,              false),
  ('ciorba-de-legume', 8, 'bors',             500, 'ml',  '500 ml',        NULL,              false),
  ('ciorba-de-legume', 9, 'ulei',             15,  'ml',  '1 lingură',     NULL,              false),
  ('ciorba-de-legume', 10,'leustean',         0.5, 'buc', '1/2 legătură',  'tocat',           false),
  ('ciorba-de-legume', 11,'sare',             10,  'g',   'după gust',     NULL,              false),

  -- 4 porții
  ('iahnie-de-fasole', 1, 'fasole-alba',  400, 'g',   '400 g',          'înmuiată peste noapte', false),
  ('iahnie-de-fasole', 2, 'ceapa',        2,   'buc', '2 cepe',         'tocate',          false),
  ('iahnie-de-fasole', 3, 'morcovi',      1,   'buc', '1 morcov',       'ras',             false),
  ('iahnie-de-fasole', 4, 'pasta-tomate', 50,  'g',   '2 linguri',      NULL,              false),
  ('iahnie-de-fasole', 5, 'boia-dulce',   4,   'g',   '1 linguriță rasă', NULL,            false),
  ('iahnie-de-fasole', 6, 'foi-dafin',    0.5, 'g',   '2 foi',          NULL,              false),
  ('iahnie-de-fasole', 7, 'cimbru',       1,   'g',   '1/2 linguriță',  NULL,              false),
  ('iahnie-de-fasole', 8, 'ulei',         40,  'ml',  '3 linguri',      NULL,              false),
  ('iahnie-de-fasole', 9, 'sare',         8,   'g',   'după gust',      NULL,              false),
  ('iahnie-de-fasole', 10,'piper',        1,   'g',   'după gust',      NULL,              false),

  -- 4 porții
  ('musaca-de-cartofi', 1, 'cartofi',                1000, 'g',   '1 kg',          'tăiați felii',  false),
  ('musaca-de-cartofi', 2, 'carne-tocata-vita-porc', 500,  'g',   '500 g',         NULL,            false),
  ('musaca-de-cartofi', 3, 'ceapa',                  1,    'buc', '1 ceapă',       'tocată',        false),
  ('musaca-de-cartofi', 4, 'rosii-pasate',           200,  'g',   '200 g',         NULL,            false),
  ('musaca-de-cartofi', 5, 'oua',                    2,    'buc', '2 ouă',         NULL,            false),
  ('musaca-de-cartofi', 6, 'smantana',               200,  'g',   '200 g',         NULL,            false),
  ('musaca-de-cartofi', 7, 'lapte',                  100,  'ml',  '100 ml',        NULL,            false),
  ('musaca-de-cartofi', 8, 'ulei',                   20,   'ml',  '1 lingură și 1/2', NULL,         false),
  ('musaca-de-cartofi', 9, 'cimbru',                 1,    'g',   '1/2 linguriță', NULL,            false),
  ('musaca-de-cartofi', 10,'sare',                   8,    'g',   'după gust',     NULL,            false),
  ('musaca-de-cartofi', 11,'piper',                  1,    'g',   'după gust',     NULL,            false),

  -- 3 porții
  ('spaghete-bolognese', 1, 'spaghete',          300, 'g',   '300 g',       NULL,              false),
  ('spaghete-bolognese', 2, 'carne-tocata-vita', 400, 'g',   '400 g',       NULL,              false),
  ('spaghete-bolognese', 3, 'rosii-pasate',      500, 'g',   '500 g',       NULL,              false),
  ('spaghete-bolognese', 4, 'ceapa',             1,   'buc', '1 ceapă',     'tocată mărunt',   false),
  ('spaghete-bolognese', 5, 'morcovi',           1,   'buc', '1 morcov',    'tocat mărunt',    false),
  ('spaghete-bolognese', 6, 'usturoi',           2,   'buc', '2 căței',     'pisat',           false),
  ('spaghete-bolognese', 7, 'ulei',              15,  'ml',  '1 lingură',   NULL,              false),
  ('spaghete-bolognese', 8, 'grana-padano',      30,  'g',   '30 g',        'ras',             false),
  ('spaghete-bolognese', 9, 'busuioc',           1,   'g',   '1/2 linguriță', NULL,            true),
  ('spaghete-bolognese', 10,'sare',              6,   'g',   'după gust',   NULL,              false),
  ('spaghete-bolognese', 11,'piper',             1,   'g',   'după gust',   NULL,              false),

  -- 2 porții
  ('somon-la-cuptor-cu-broccoli', 1, 'file-somon',   250, 'g',   '2 fileuri (250 g)', NULL,        false),
  ('somon-la-cuptor-cu-broccoli', 2, 'broccoli',     400, 'g',   '400 g',        'buchețele',      false),
  ('somon-la-cuptor-cu-broccoli', 3, 'cartofi',      400, 'g',   '400 g',        'tăiați cuburi',  false),
  ('somon-la-cuptor-cu-broccoli', 4, 'lamaie',       0.5, 'buc', '1/2 lămâie',   NULL,             false),
  ('somon-la-cuptor-cu-broccoli', 5, 'usturoi',      1,   'buc', '1 cățel',      'pisat',          false),
  ('somon-la-cuptor-cu-broccoli', 6, 'ulei-masline', 20,  'ml',  '1 lingură și 1/2', NULL,         false),
  ('somon-la-cuptor-cu-broccoli', 7, 'sare',         3,   'g',   'după gust',    NULL,             false),
  ('somon-la-cuptor-cu-broccoli', 8, 'piper',        0.5, 'g',   'după gust',    NULL,             false),

  -- 3 porții
  ('curry-de-naut-cu-spanac', 1, 'naut-conserva',         480, 'g',   '2 conserve',    'scurs',      false),
  ('curry-de-naut-cu-spanac', 2, 'lapte-cocos',           400, 'ml',  '1 conservă',    NULL,         false),
  ('curry-de-naut-cu-spanac', 3, 'rosii-tocate-conserva', 400, 'g',   '1 conservă',    NULL,         false),
  ('curry-de-naut-cu-spanac', 4, 'spanac',                200, 'g',   '200 g',         NULL,         false),
  ('curry-de-naut-cu-spanac', 5, 'ceapa',                 1,   'buc', '1 ceapă',       'tocată',     false),
  ('curry-de-naut-cu-spanac', 6, 'usturoi',               3,   'buc', '3 căței',       'pisat',      false),
  ('curry-de-naut-cu-spanac', 7, 'ghimbir',               15,  'g',   '3 cm',          'ras',        false),
  ('curry-de-naut-cu-spanac', 8, 'curry',                 8,   'g',   '1 lingură',     NULL,         false),
  ('curry-de-naut-cu-spanac', 9, 'ulei',                  20,  'ml',  '1 lingură și 1/2', NULL,      false),
  ('curry-de-naut-cu-spanac', 10,'orez',                  225, 'g',   '225 g',         NULL,         false),
  ('curry-de-naut-cu-spanac', 11,'sare',                  6,   'g',   'după gust',     NULL,         false),

  -- 2 porții
  ('piept-de-pui-cu-piure', 1, 'piept-pui', 400, 'g',   '2 bucăți (400 g)', NULL,       false),
  ('piept-de-pui-cu-piure', 2, 'cartofi',   600, 'g',   '600 g',         'curățați',    false),
  ('piept-de-pui-cu-piure', 3, 'lapte',     100, 'ml',  '100 ml',        'cald',        false),
  ('piept-de-pui-cu-piure', 4, 'unt',       20,  'g',   '20 g',          NULL,          false),
  ('piept-de-pui-cu-piure', 5, 'usturoi',   1,   'buc', '1 cățel',       'strivit',     false),
  ('piept-de-pui-cu-piure', 6, 'ulei',      15,  'ml',  '1 lingură',     NULL,          false),
  ('piept-de-pui-cu-piure', 7, 'cimbru',    1,   'g',   '1/2 linguriță', NULL,          false),
  ('piept-de-pui-cu-piure', 8, 'sare',      5,   'g',   'după gust',     NULL,          false),
  ('piept-de-pui-cu-piure', 9, 'piper',     0.5, 'g',   'după gust',     NULL,          false),

  -- 3 porții
  ('ghiveci-de-legume', 1, 'vinete',       1,    'buc', '1 vânătă',      'tăiată cuburi',  false),
  ('ghiveci-de-legume', 2, 'dovlecei',     1,    'buc', '1 dovlecel',    'tăiat cuburi',   false),
  ('ghiveci-de-legume', 3, 'ardei-gras',   2,    'buc', '2 ardei',       'tăiați cuburi',  false),
  ('ghiveci-de-legume', 4, 'ceapa',        1,    'buc', '1 ceapă',       'tocată',         false),
  ('ghiveci-de-legume', 5, 'morcovi',      1,    'buc', '1 morcov',      'tăiat rondele',  false),
  ('ghiveci-de-legume', 6, 'fasole-verde', 200,  'g',   '200 g',         NULL,             false),
  ('ghiveci-de-legume', 7, 'rosii-pasate', 300,  'g',   '300 g',         NULL,             false),
  ('ghiveci-de-legume', 8, 'usturoi',      2,    'buc', '2 căței',       'pisat',          false),
  ('ghiveci-de-legume', 9, 'ulei',         40,   'ml',  '3 linguri',     NULL,             false),
  ('ghiveci-de-legume', 10,'patrunjel',    0.25, 'buc', 'o mână mică',   'tocat',          true),
  ('ghiveci-de-legume', 11,'sare',         6,    'g',   'după gust',     NULL,             false),
  ('ghiveci-de-legume', 12,'piper',        0.5,  'g',   'după gust',     NULL,             false),

  -- 2 porții
  ('salata-cu-pui-la-gratar', 1, 'piept-pui',     300, 'g',   '300 g',        NULL,              false),
  ('salata-cu-pui-la-gratar', 2, 'salata-romana', 1,   'buc', '1 salată',     'ruptă',           false),
  ('salata-cu-pui-la-gratar', 3, 'rosii-cherry',  200, 'g',   '200 g',        'tăiate în jumătăți', false),
  ('salata-cu-pui-la-gratar', 4, 'castraveti',    1,   'buc', '1 castravete', 'feliat',          false),
  ('salata-cu-pui-la-gratar', 5, 'grana-padano',  20,  'g',   '20 g',         'ras',             false),
  ('salata-cu-pui-la-gratar', 6, 'ulei-masline',  30,  'ml',  '2 linguri',    NULL,              false),
  ('salata-cu-pui-la-gratar', 7, 'lamaie',        0.5, 'buc', '1/2 lămâie',   'stoarsă',         false),
  ('salata-cu-pui-la-gratar', 8, 'sare',          3,   'g',   'după gust',    NULL,              false),
  ('salata-cu-pui-la-gratar', 9, 'piper',         0.5, 'g',   'după gust',    NULL,              false),

  -- 2 porții
  ('shakshuka', 1, 'oua',                   4,    'buc', '4 ouă',         NULL,            false),
  ('shakshuka', 2, 'rosii-tocate-conserva', 400,  'g',   '1 conservă',    NULL,            false),
  ('shakshuka', 3, 'ardei-gras',            1,    'buc', '1 ardei',       'tăiat fâșii',   false),
  ('shakshuka', 4, 'ceapa',                 1,    'buc', '1 ceapă',       'tocată',        false),
  ('shakshuka', 5, 'usturoi',               2,    'buc', '2 căței',       'pisat',         false),
  ('shakshuka', 6, 'boia-dulce',            4,    'g',   '1 linguriță',   NULL,            false),
  ('shakshuka', 7, 'telemea',               60,   'g',   '60 g',          'sfărâmată',     false),
  ('shakshuka', 8, 'ulei-masline',          20,   'ml',  '1 lingură și 1/2', NULL,         false),
  ('shakshuka', 9, 'patrunjel',             0.15, 'buc', 'câteva fire',   'tocat',         true),
  ('shakshuka', 10,'sare',                  3,    'g',   'după gust',     NULL,            false),
  ('shakshuka', 11,'piper',                 0.5,  'g',   'după gust',     NULL,            false),

  -- 3 porții
  ('varza-calita-cu-carnati', 1, 'varza-murata', 800, 'g',   '800 g',          'scursă',          false),
  ('varza-calita-cu-carnati', 2, 'carnati-porc', 500, 'g',   '500 g',          NULL,              false),
  ('varza-calita-cu-carnati', 3, 'ceapa',        1,   'buc', '1 ceapă',        'tocată',          false),
  ('varza-calita-cu-carnati', 4, 'pasta-tomate', 40,  'g',   '1 lingură și 1/2', NULL,            false),
  ('varza-calita-cu-carnati', 5, 'ulei',         20,  'ml',  '1 lingură și 1/2', NULL,            false),
  ('varza-calita-cu-carnati', 6, 'cimbru',       1,   'g',   '1/2 linguriță',  NULL,              false),
  ('varza-calita-cu-carnati', 7, 'foi-dafin',    0.5, 'g',   '2 foi',          NULL,              false),
  ('varza-calita-cu-carnati', 8, 'malai',        150, 'g',   '150 g',          'pentru mămăligă', false),
  ('varza-calita-cu-carnati', 9, 'piper',        1,   'g',   'după gust',      NULL,              false),

  -- 2 porții
  ('mamaliga-cu-branza-si-smantana', 1, 'malai',    200, 'g',   '200 g',       NULL,          false),
  ('mamaliga-cu-branza-si-smantana', 2, 'telemea',  150, 'g',   '150 g',       'sfărâmată',   false),
  ('mamaliga-cu-branza-si-smantana', 3, 'smantana', 150, 'g',   '150 g',       NULL,          false),
  ('mamaliga-cu-branza-si-smantana', 4, 'oua',      2,   'buc', '2 ouă',       NULL,          false),
  ('mamaliga-cu-branza-si-smantana', 5, 'unt',      20,  'g',   '20 g',        NULL,          false),
  ('mamaliga-cu-branza-si-smantana', 6, 'sare',     3,   'g',   'după gust',   NULL,          false),

  -- 3 porții
  ('supa-crema-de-dovleac', 1, 'dovleac',  800, 'g',   '800 g',        'curățat, cuburi', false),
  ('supa-crema-de-dovleac', 2, 'cartofi',  200, 'g',   '1 cartof mare', 'cuburi',         false),
  ('supa-crema-de-dovleac', 3, 'morcovi',  1,   'buc', '1 morcov',     'rondele',         false),
  ('supa-crema-de-dovleac', 4, 'ceapa',    1,   'buc', '1 ceapă',      'tocată',          false),
  ('supa-crema-de-dovleac', 5, 'usturoi',  1,   'buc', '1 cățel',      NULL,              false),
  ('supa-crema-de-dovleac', 6, 'ghimbir',  10,  'g',   '2 cm',         'ras',             false),
  ('supa-crema-de-dovleac', 7, 'unt',      20,  'g',   '20 g',         NULL,              false),
  ('supa-crema-de-dovleac', 8, 'smantana', 100, 'g',   '100 g',        NULL,              false),
  ('supa-crema-de-dovleac', 9, 'sare',     6,   'g',   'după gust',    NULL,              false),
  ('supa-crema-de-dovleac', 10,'piper',    0.5, 'g',   'după gust',    NULL,              false),

  -- 2 porții
  ('ceafa-de-porc-cu-cartofi', 1, 'ceafa-porc',  400, 'g',   '2 felii (400 g)', NULL,          false),
  ('ceafa-de-porc-cu-cartofi', 2, 'cartofi',     600, 'g',   '600 g',           'felii groase', false),
  ('ceafa-de-porc-cu-cartofi', 3, 'varza-rosie', 300, 'g',   '1/4 varză',       'tăiată fideluță', false),
  ('ceafa-de-porc-cu-cartofi', 4, 'otet',        15,  'ml',  '1 lingură',       NULL,          false),
  ('ceafa-de-porc-cu-cartofi', 5, 'ulei',        40,  'ml',  '3 linguri',       NULL,          false),
  ('ceafa-de-porc-cu-cartofi', 6, 'usturoi',     2,   'buc', '2 căței',         'pisat',       false),
  ('ceafa-de-porc-cu-cartofi', 7, 'boia-dulce',  2,   'g',   '1/2 linguriță',   NULL,          false),
  ('ceafa-de-porc-cu-cartofi', 8, 'sare',        6,   'g',   'după gust',       NULL,          false),
  ('ceafa-de-porc-cu-cartofi', 9, 'piper',       1,   'g',   'după gust',       NULL,          false),

  -- 2 porții
  ('spaghete-cu-creveti', 1, 'spaghete',     200,  'g',   '200 g',        NULL,               false),
  ('spaghete-cu-creveti', 2, 'creveti',      300,  'g',   '300 g',        'decongelați',      false),
  ('spaghete-cu-creveti', 3, 'rosii-cherry', 200,  'g',   '200 g',        'tăiate în jumătăți', false),
  ('spaghete-cu-creveti', 4, 'usturoi',      4,    'buc', '4 căței',      'feliat',           false),
  ('spaghete-cu-creveti', 5, 'ulei-masline', 30,   'ml',  '2 linguri',    NULL,               false),
  ('spaghete-cu-creveti', 6, 'lamaie',       0.5,  'buc', '1/2 lămâie',   'stoarsă',          false),
  ('spaghete-cu-creveti', 7, 'patrunjel',    0.25, 'buc', 'o mână mică',  'tocat',            false),
  ('spaghete-cu-creveti', 8, 'ardei-iute',   1,    'buc', '1 ardei iute', 'feliat',           true),
  ('spaghete-cu-creveti', 9, 'sare',         4,    'g',   'după gust',    NULL,               false),
  ('spaghete-cu-creveti', 10,'piper',        0.5,  'g',   'după gust',    NULL,               false),

  -- 2 porții
  ('paste-cu-pesto-si-rosii-cherry', 1, 'spaghete',     200, 'g',   '200 g',       NULL,               false),
  ('paste-cu-pesto-si-rosii-cherry', 2, 'pesto',        100, 'g',   '1/2 borcan',  NULL,               false),
  ('paste-cu-pesto-si-rosii-cherry', 3, 'rosii-cherry', 250, 'g',   '250 g',       'tăiate în jumătăți', false),
  ('paste-cu-pesto-si-rosii-cherry', 4, 'mozzarella',   125, 'g',   '1 bilă',      'cuburi',           false),
  ('paste-cu-pesto-si-rosii-cherry', 5, 'sare',         3,   'g',   'după gust',   NULL,               false);

INSERT INTO planner.recipe_ingredient (recipe_id, position, ingredient_id, quantity, unit, display_text, preparation, is_optional)
SELECT r.id, l.position, i.id, l.quantity, l.unit, l.display_text, l.preparation, l.is_optional
FROM mock_recipe_line l
JOIN planner.recipe r     ON r.slug = l.recipe_slug
JOIN planner.ingredient i ON i.slug = l.ingredient_slug;

-- -------------------------------------------------------------- verificări

DO $$
DECLARE bad text;
BEGIN
  -- fiecare rețetă trebuie să fi fost inserată (are poză în planner.image)
  SELECT string_agg(m.slug, ', ') INTO bad
  FROM mock_recipe m
  WHERE NOT EXISTS (SELECT 1 FROM planner.recipe r WHERE r.slug = m.slug);
  IF bad IS NOT NULL THEN
    RAISE EXCEPTION 'Rețete fără poză în planner.image (recipes/<slug>.jpg): %', bad;
  END IF;

  -- fiecare rând din listă trebuie să fi fost inserat (slug-uri scrise corect)
  IF (SELECT count(*) FROM mock_recipe_line)
     <> (SELECT count(*) FROM planner.recipe_ingredient ri JOIN planner.recipe r ON r.id = ri.recipe_id
         WHERE 'mock' = ANY (r.tags)) THEN
    RAISE EXCEPTION 'Unele rânduri de rețetă nu au fost inserate: verifică slug-urile din mock_recipe_line';
  END IF;

  -- fiecare ingredient folosit trebuie să aibă un produs cu preț convertibil în unitatea lui
  SELECT string_agg(d.slug, ', ') INTO bad
  FROM planner.ingredient_detail d
  WHERE d.chain = 'lidl_ro'  -- view-ul are un rând per lanț (sql/006_store_filter.sql)
    AND d.slug IN (SELECT slug FROM mock_ingredient) AND d.price_per_default_unit IS NULL;
  IF bad IS NOT NULL THEN
    RAISE EXCEPTION 'Ingrediente fără preț în catalog: %', bad;
  END IF;
END $$;

DROP TABLE mock_ingredient, mock_product_map, mock_recipe, mock_recipe_line;

-- nutriția estimată per porție (sql/004_recipe_nutrition.sql), din ingredientele de mai sus
SELECT planner.estimate_recipe_nutrition() AS retete_cu_nutritie;

COMMIT;

\echo
\echo 'Rețete mock (cost estimat pentru cantitățile folosite, prețuri Lidl curente):'
SELECT name_ro                         AS reteta,
       servings                        AS portii,
       jsonb_array_length(ingredients) AS ingrediente,
       estimated_cost_ron              AS cost_ron,
       estimated_cost_per_serving_ron  AS ron_portie,
       cost_complete,
       kcal_per_serving                AS kcal_portie
FROM planner.recipe_detail
WHERE chain = 'lidl_ro' AND 'mock' = ANY (tags)
ORDER BY id;