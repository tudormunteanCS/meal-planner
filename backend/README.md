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
| `GET /recipes?store=lidl_ro` | rețetele active: ingrediente (cu produsul median al magazinului), pași, poză, cost estimat |
| `GET /shopping-list?store=lidl_ro` | ce se cumpără din magazin pentru toate rețetele active, grupat pe raion; `&recipes=a,b` (sau `&recipes=a&recipes=b`) pentru o selecție, `&include_pantry=true` ca să cumpere și sare/ulei/condimente |
| `GET /health` | verifică conexiunea la baza de date |

### Filtre

`store` (obligatoriu) e codul lanțului din `catalog.store_chain` (acum doar `lidl_ro`). Produsele și costurile
vin doar din magazinul acela: view-urile `planner.ingredient_detail` / `planner.recipe_detail` au un rând per
lanț (`sql/006_store_filter.sql`), deci orice query pe ele filtrează pe `chain`.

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
