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

Pozele rețetelor sunt în `static/recipes/<slug>.jpg`; sursele și licențele în `static/recipes/CREDITS.md`.
