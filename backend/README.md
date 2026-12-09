# Meal Planner API

FastAPI peste baza Postgres din `docker-compose.yml`. Citește `DATABASE_URL` din mediu sau din `../.env`.

```bash
cd backend
uv sync
uv run uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload   # 0.0.0.0: ca telefonul să ajungă la API
uv run pytest
```

| Endpoint | Ce întoarce |
|---|---|
| `GET /recipes?store=lidl_ro&limit=7&servings=4` | rețetele planului, la `servings` porții fiecare: ingrediente (cu produsul median al magazinului), pași, poză, cost estimat |
| `GET /shopping-list?store=lidl_ro&limit=7&servings=4` | ce se cumpără din magazin pentru aceleași rețete ca `/recipes`, grupat pe raion; `&recipes=a,b` (sau `&recipes=a&recipes=b`) pentru o selecție în loc de `limit`, `&include_pantry=true` ca să cumpere și sare/ulei/condimente |
| `GET /budget?store=lidl_ro&limit=7&servings=4` | bugetul minim (cele mai ieftine `limit` rețete la `servings` porții, și rotunjit în sus la lei) și bugetul estimat (planul obișnuit) |
| `GET /health` | verifică conexiunea la baza de date |

### Filtre

`store` (obligatoriu) e codul lanțului din `catalog.store_chain` (acum doar `lidl_ro`). Produsele și costurile
vin doar din magazinul acela: view-urile `planner.ingredient_detail` / `planner.recipe_detail` au un rând per
lanț (`sql/006_store_filter.sql`), deci orice query pe ele filtrează pe `chain`.

`limit` (opțional, 1–14) e câte rețete are planul, ales la pasul „Săptămâna” din aplicație: primele `limit`
rețete active, ordonate după `id` (`LIMIT %(limit)s`, parametru legat; lipsă = toate). `/recipes` și
`/shopping-list` aleg prin aceeași funcție (`_plan_where` + `_PLAN_ORDER` în `app/queries.py`), deci lista de
cumpărături are exact rețetele din Plan. Doar cifre (`3`, nu `3.0`, `+3` sau `03`); `limit` împreună cu
`recipes` → `422` (ar fi ambiguu).

`servings` (opțional, 1–100) e câte porții are fiecare rețetă: persoane × mese dintr-o rețetă, alese la pasul
„Porții”. Cantitățile, costul ingredientelor și al rețetei, și cantitățile din lista de cumpărături se înmulțesc
cu `servings / recipe.servings` (`_SCALE` în `app/queries.py`, parametru legat; lipsă = factorul 1). Costul și
nutriția pe porție rămân la fel; `display_text` („2 linguri”) devine `null` la alt număr de porții, fiindcă e
scris pentru cantitatea din bază. Aceeași validare strictă ca la `limit` (doar cifre).

`budget` (opțional, lei întregi, 1–20.000) e bugetul săptămânal: rețetele planului, la `servings` porții, costă
împreună cel mult atât (costul estimat al rețetelor; lista de cumpărături poate costa mai mult, cumpără pachete
întregi). Alegerea e în `app/plan.py` (funcții pure, testate și contra forței brute): rețetele se iau în ordinea
planului și se sare doar peste cele care n-ar mai lăsa loc pentru restul, deci planul are `limit` rețete ori de
câte ori cele mai ieftine `limit` încap. Altfel răspunsul e `422` cu
`detail = {"code": "budget_too_low", "message", "budget_ron", "min_budget_ron", "recipes", "servings"}`.
`budget` împreună cu `recipes` → `422`; `/budget` nu primește `budget`.

- **Validare** (`app/filters.py`, Pydantic): format greșit, parametru lipsă sau necunoscut → `422` cu câmpul
  vinovat, înainte de orice query. Magazin valid dar inexistent → `404`; rețete inexistente → `404`.
- **SQL dinamic** (`app/queries.py`): condițiile se adaugă după filtrele prezente, dar textul SQL vine doar din
  constante din cod (`LiteralString`), iar valorile din request merg exclusiv ca parametri legați (`%(store)s`),
  trimise de psycopg separat de query. Un filtru nou = un câmp în `filters.py` + un `where.add(...)` în `queries.py`.

Documentație interactivă: http://localhost:8000/docs

Lista de cumpărături alege, pentru fiecare ingredient, produsul care acoperă cantitatea necesară cel mai ieftin
(pachete întregi; produsele „per kg” la gramaj exact), vezi `app/units.py`.

Fiecare rețetă are o poză obligatorie: în bază (`planner.image`, legată prin `recipe.image_id NOT NULL`) stau
calea, hash-ul sha256, dimensiunile și atribuirea (autor, licență, sursă); fișierul e în `static/recipes/<slug>.jpg`.
De ce nu octeții în Postgres: vezi antetul din `sql/005_recipe_images.sql`. După ce înlocuiești o poză:

```bash
uv run python -m app.images            # verifică fișierele față de bază
uv run python -m app.images --update   # rescrie hash-ul și dimensiunile după fișiere
```
