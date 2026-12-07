-- Lanțul Lidl și cele 34 de categorii din lista de prețuri, cu clasificarea is_food.
-- name_normalized trebuie să fie identic cu lidl_ingest.normalize.normalize_category(name)
-- (verificat de tests/test_seed.py).
-- is_food: true = intră în planificator; false = nealimentar; NULL = mixt, de clasificat pe produs.

INSERT INTO catalog.store_chain (code, name) VALUES ('lidl_ro', 'Lidl România')
ON CONFLICT (code) DO NOTHING;

INSERT INTO catalog.category (chain_id, name, name_normalized, is_food)
SELECT sc.id, v.name, v.name_normalized, v.is_food
FROM catalog.store_chain sc
CROSS JOIN (VALUES
  ('Bauturi',                        'bauturi',                        true),
  ('Branzeturi',                     'branzeturi',                     true),
  ('Cafea',                          'cafea',                          true),
  ('Carne si peste',                 'carne si peste',                 true),
  ('Ceai',                           'ceai',                           true),
  ('Cereale',                        'cereale',                        true),
  ('Congelate',                      'congelate',                      true),
  ('Conserve',                       'conserve',                       true),
  ('Dulciuri si snackuri',           'dulciuri si snackuri',           true),
  ('Inghetata',                      'inghetata',                      true),
  ('Ingrediente pentru copt',        'ingrediente pentru copt',        true),
  ('Ketchup, mustar, sosuri',        'ketchup, mustar, sosuri',        true),
  ('Lactate',                        'lactate',                        true),
  ('Legume si Fructe',               'legume si fructe',               true),
  ('Mezeluri',                       'mezeluri',                       true),
  ('Miere, dulceturi si alte creme', 'miere, dulceturi si alte creme', true),
  ('Mirodenii si condimente',        'mirodenii si condimente',        true),
  ('Oua',                            'oua',                            true),
  ('Paine si patiserie',             'paine si patiserie',             true),
  ('Paste fainoase',                 'paste fainoase',                 true),
  ('Proaspete',                      'proaspete',                      true),
  ('Produse de baza',                'produse de baza',                true),
  ('Supe si baze pentru supe',       'supe si baze pentru supe',       true),
  ('Ulei, unt, margarina',           'ulei, unt, margarina',           true),
  ('Baby',                           'baby',                           NULL),   -- lapte praf și piureuri, dar și bureți și șervețele
  ('Cosmetice',                      'cosmetice',                      false),
  ('Detergenti',                     'detergenti',                     false),
  ('Hartie igienica si servetele',   'hartie igienica si servetele',   false),
  ('Hrana pentru animale',           'hrana pentru animale',           false),
  ('OTC',                            'otc',                            false),
  ('Produse pentru curatenie',       'produse pentru curatenie',       false),
  ('Suplimente alimentare',          'suplimente alimentare',          false),
  ('Tigari si tigarete',             'tigari si tigarete',             false),
  ('Uz casnic',                      'uz casnic',                      false)
) AS v(name, name_normalized, is_food)
WHERE sc.code = 'lidl_ro'
ON CONFLICT (chain_id, name_normalized) DO NOTHING;
