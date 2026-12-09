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
| `GET /recipes` | rețetele active: ingrediente (cu produsul Lidl cel mai ieftin), pași, poză, cost estimat |
| `GET /shopping-list` | ce se cumpără pentru toate rețetele active, grupat pe raion; `?recipes=a,b` pentru o selecție, `?include_pantry=true` ca să cumpere și sare/ulei/condimente |
| `GET /health` | verifică conexiunea la baza de date |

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
