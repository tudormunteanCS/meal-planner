"""Endpoint-urile cu filtre.

Validarea (422) se testează fără bază: un pool fals pică testul dacă cineva ajunge să ruleze SQL.
Testele de integrare rulează pe baza din DATABASE_URL și se sar dacă ea nu răspunde.
"""

from __future__ import annotations

import psycopg
import pytest
from fastapi.testclient import TestClient

from app.db import database_url
from app.filters import RecipeFilters
from app.main import app
from app.queries import recipes_query


class ExplodingPool:
    def connection(self):
        raise AssertionError("Request-ul invalid a ajuns la baza de date")


@pytest.fixture
def no_db_client():
    previous = getattr(app.state, "pool", None)
    app.state.pool = ExplodingPool()
    try:
        yield TestClient(app)  # fără `with`: lifespan-ul (pool-ul real) nu pornește
    finally:
        app.state.pool = previous


def _db_available() -> bool:
    try:
        with psycopg.connect(database_url(), connect_timeout=2) as conn:
            conn.execute("SELECT 1 FROM planner.recipe_detail WHERE chain IS NOT NULL LIMIT 1")
        return True
    except Exception:
        return False


needs_db = pytest.mark.skipif(not _db_available(), reason="baza din DATABASE_URL nu răspunde (sau lipsește sql/006)")


@pytest.fixture(scope="module")
def client():
    with TestClient(app) as c:
        yield c


def detail_locs(response) -> list[list]:
    return [e["loc"] for e in response.json()["detail"]]


# ------------------------------------------------------------- validare (422)

@pytest.mark.parametrize("path", ["/recipes", "/shopping-list"])
def test_store_is_required(no_db_client, path):
    r = no_db_client.get(path)
    assert r.status_code == 422
    assert detail_locs(r) == [["query", "store"]]


@pytest.mark.parametrize(
    "store",
    ["", "LIDL_RO", "lidl-ro", "lidl_ro' OR '1'='1", "lidl_ro'; DROP TABLE catalog.store_chain; --", "x" * 100],
)
@pytest.mark.parametrize("path", ["/recipes", "/shopping-list"])
def test_invalid_store_is_rejected_before_sql(no_db_client, path, store):
    r = no_db_client.get(path, params={"store": store})
    assert r.status_code == 422
    assert detail_locs(r) == [["query", "store"]]


@pytest.mark.parametrize("path", ["/recipes", "/shopping-list"])
def test_unknown_query_params_are_rejected(no_db_client, path):
    r = no_db_client.get(path, params={"store": "lidl_ro", "order_by": "price; DROP TABLE x"})
    assert r.status_code == 422
    assert r.json()["detail"][0]["type"] == "extra_forbidden"


@pytest.mark.parametrize(
    "params",
    [
        {"recipes": "sarmale,,shakshuka"},
        {"recipes": "Sarmale"},
        {"recipes": "sarmale' OR 1=1 --"},
        {"recipes": ",".join(f"r-{i}" for i in range(51))},
        {"include_pantry": "poate"},
    ],
)
def test_invalid_shopping_list_params(no_db_client, params):
    r = no_db_client.get("/shopping-list", params={"store": "lidl_ro", **params})
    assert r.status_code == 422


# ----------------------------------------------------------- integrare (DB)

@needs_db
def test_recipes_for_lidl(client):
    r = client.get("/recipes", params={"store": "lidl_ro"})
    assert r.status_code == 200
    recipes = r.json()
    assert recipes, "nicio rețetă activă"
    assert len({x["slug"] for x in recipes}) == len(recipes), "rețete duplicate (lipsește filtrul pe lanț?)"
    priced = [i["product"] for x in recipes for i in x["ingredients"] if i["product"]]
    assert priced, "niciun ingredient cu produs Lidl"


@needs_db
@pytest.mark.parametrize("path", ["/recipes", "/shopping-list"])
def test_unknown_store_is_404(client, path):
    r = client.get(path, params={"store": "kaufland_ro"})
    assert r.status_code == 404
    assert r.json()["detail"] == "Magazin necunoscut: kaufland_ro"


@needs_db
def test_shopping_list_for_selected_recipes(client):
    slugs = [x["slug"] for x in client.get("/recipes", params={"store": "lidl_ro"}).json()[:2]]
    csv = client.get("/shopping-list", params={"store": "lidl_ro", "recipes": ",".join(slugs)})
    repeated = client.get("/shopping-list", params=[("store", "lidl_ro"), *[("recipes", s) for s in slugs]])
    assert csv.status_code == repeated.status_code == 200
    assert csv.json() == repeated.json()
    assert csv.json()["recipes"] == sorted(slugs)
    assert csv.json()["total_cost_ron"] > 0


@needs_db
def test_shopping_list_unknown_recipe_is_404(client):
    r = client.get("/shopping-list", params={"store": "lidl_ro", "recipes": "nu-exista-reteta"})
    assert r.status_code == 404
    assert "nu-exista-reteta" in r.json()["detail"]


@needs_db
@pytest.mark.parametrize(
    "payload",
    [
        "lidl_ro' OR '1'='1",
        "x' UNION SELECT NULL--",
        "lidl_ro'; DROP TABLE catalog.store_chain; --",
    ],
)
def test_sql_injection_is_inert_even_without_validation(payload):
    """Și dacă o valoare rea ar trece de Pydantic, parametrul legat o compară ca text: 0 rânduri.

    Rulează într-o tranzacție anulată, ca baza să rămână neatinsă chiar dacă protecția ar lipsi.
    """
    query, params = recipes_query(RecipeFilters.model_construct(store=payload))
    with psycopg.connect(database_url()) as conn:
        try:
            rows = conn.execute(query, params).fetchall()
            assert rows == []
            assert conn.execute("SELECT count(*) FROM catalog.store_chain").fetchone()[0] >= 1
        finally:
            conn.rollback()
