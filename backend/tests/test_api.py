"""Endpoint-urile cu filtre.

Validarea (422) se testează fără bază: un pool fals pică testul dacă cineva ajunge să ruleze SQL.
Testele de integrare rulează pe baza din DATABASE_URL și se sar dacă ea nu răspunde.
"""

from __future__ import annotations

import psycopg
import pytest
from fastapi.testclient import TestClient

from app.db import database_url
from app.filters import MAX_RECIPES_PER_PLAN, MAX_SERVINGS_PER_RECIPE, MAX_WEEKLY_BUDGET_RON, RecipeFilters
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
        {"limit": 2, "recipes": "sarmale"},  # ambigue împreună
        {"budget": 300, "recipes": "sarmale"},
    ],
)
def test_invalid_shopping_list_params(no_db_client, params):
    r = no_db_client.get("/shopping-list", params={"store": "lidl_ro", **params})
    assert r.status_code == 422


@pytest.mark.parametrize(
    "limit",
    ["0", "-1", str(MAX_RECIPES_PER_PLAN + 1), "", "3.0", "03", "abc", "ALL", "3 OR 1=1", "1; DROP TABLE planner.recipe"],
)
@pytest.mark.parametrize("path", ["/recipes", "/shopping-list"])
def test_invalid_limit_is_rejected_before_sql(no_db_client, path, limit):
    r = no_db_client.get(path, params={"store": "lidl_ro", "limit": limit})
    assert r.status_code == 422
    assert detail_locs(r) == [["query", "limit"]]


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


@pytest.mark.parametrize(
    "servings", ["0", str(MAX_SERVINGS_PER_RECIPE + 1), "", "2.5", "04", "doi", "4); DROP TABLE planner.recipe; --"]
)
@pytest.mark.parametrize("path", ["/recipes", "/shopping-list"])
def test_invalid_servings_is_rejected_before_sql(no_db_client, path, servings):
    r = no_db_client.get(path, params={"store": "lidl_ro", "servings": servings})
    assert r.status_code == 422
    assert detail_locs(r) == [["query", "servings"]]


@pytest.mark.parametrize(
    "budget", ["0", str(MAX_WEEKLY_BUDGET_RON + 1), "", "299.99", "1.500", "300 lei", "0300", "300 OR 1=1"]
)
@pytest.mark.parametrize("path", ["/recipes", "/shopping-list"])
def test_invalid_budget_is_rejected_before_sql(no_db_client, path, budget):
    r = no_db_client.get(path, params={"store": "lidl_ro", "budget": budget})
    assert r.status_code == 422
    assert detail_locs(r) == [["query", "budget"]]


@pytest.mark.parametrize(
    "params, loc",
    [
        ({}, ["query", "store"]),
        ({"store": "lidl_ro", "limit": "0"}, ["query", "limit"]),
        ({"store": "lidl_ro", "servings": "2.5"}, ["query", "servings"]),
        ({"store": "lidl_ro", "budget": "300"}, ["query", "budget"]),  # /budget îl calculează, nu-l primește
    ],
)
def test_budget_endpoint_validates_like_the_others(no_db_client, params, loc):
    r = no_db_client.get("/budget", params=params)
    assert r.status_code == 422
    assert detail_locs(r) == [loc]


def _by_slug(recipes: list[dict]) -> dict[str, dict]:
    return {r["slug"]: r for r in recipes}


@needs_db
@pytest.mark.parametrize("servings", [1, 4, MAX_SERVINGS_PER_RECIPE])
def test_recipes_are_scaled_to_the_requested_servings(client, servings):
    base = _by_slug(client.get("/recipes", params={"store": "lidl_ro", "limit": 5}).json())
    scaled = client.get("/recipes", params={"store": "lidl_ro", "limit": 5, "servings": servings}).json()
    assert [r["slug"] for r in scaled] == list(base), "porțiile nu schimbă ce rețete intră în plan"
    for r in scaled:
        b = base[r["slug"]]
        k = servings / b["servings"]
        assert r["servings"] == servings
        assert r["cost_per_serving_ron"] == b["cost_per_serving_ron"]
        assert r["nutrition"] == b["nutrition"]
        if b["estimated_cost_ron"] is not None:
            assert r["estimated_cost_ron"] == pytest.approx(b["estimated_cost_ron"] * k, abs=0.01)
        for ing, base_ing in zip(r["ingredients"], b["ingredients"], strict=True):
            assert ing["slug"] == base_ing["slug"]
            assert ing["quantity"] == pytest.approx(base_ing["quantity"] * k, abs=0.01)
            if k != 1:
                assert ing["display_text"] is None, "display_text e scris pentru cantitatea din bază"
            else:
                assert ing["display_text"] == base_ing["display_text"]


@needs_db
def test_shopping_list_needs_are_scaled_to_the_requested_servings(client):
    params = {"store": "lidl_ro", "limit": 3, "include_pantry": "true"}
    base = client.get("/shopping-list", params=params).json()
    scaled = client.get("/shopping-list", params={**params, "servings": 4}).json()
    needed = lambda d: {i["ingredient_slug"]: i["needed_quantity"] for g in d["groups"] for i in g["items"]}  # noqa: E731
    base_needed, scaled_needed = needed(base), needed(scaled)
    assert base_needed.keys() == scaled_needed.keys()
    for slug, qty in base_needed.items():
        # needed_quantity e rotunjit (1 zecimală la buc, întreg altfel): toleranță pe măsură
        assert scaled_needed[slug] == pytest.approx(qty * 4, abs=2.5), slug
    assert scaled["total_cost_ron"] >= base["total_cost_ron"]


@needs_db
@pytest.mark.parametrize("limit", [1, 3, MAX_RECIPES_PER_PLAN])
def test_recipes_limit_returns_the_first_recipes_of_the_plan(client, limit):
    everything = client.get("/recipes", params={"store": "lidl_ro"}).json()
    r = client.get("/recipes", params={"store": "lidl_ro", "limit": limit})
    assert r.status_code == 200
    assert [x["slug"] for x in r.json()] == [x["slug"] for x in everything[:limit]]


@needs_db
@pytest.mark.parametrize("limit", [1, 4, MAX_RECIPES_PER_PLAN])
def test_shopping_list_uses_the_recipes_shown_in_the_plan(client, limit):
    params = {"store": "lidl_ro", "limit": limit}
    plan = client.get("/recipes", params=params).json()
    r = client.get("/shopping-list", params=params)
    assert r.status_code == 200
    assert sorted(r.json()["recipes"]) == sorted(x["slug"] for x in plan)
    explicit = client.get("/shopping-list", params={"store": "lidl_ro", "recipes": ",".join(x["slug"] for x in plan)})
    assert r.json()["total_cost_ron"] == explicit.json()["total_cost_ron"]


@needs_db
def test_shopping_list_without_limit_uses_all_active_recipes(client):
    plan = client.get("/recipes", params={"store": "lidl_ro"}).json()
    r = client.get("/shopping-list", params={"store": "lidl_ro"})
    assert sorted(r.json()["recipes"]) == sorted(x["slug"] for x in plan)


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
    query, params = recipes_query(RecipeFilters.model_construct(store=payload, limit=None, servings=None))
    with psycopg.connect(database_url()) as conn:
        try:
            rows = conn.execute(query, params).fetchall()
            assert rows == []
            assert conn.execute("SELECT count(*) FROM catalog.store_chain").fetchone()[0] >= 1
        finally:
            conn.rollback()


@needs_db
@pytest.mark.parametrize("payload", ["1; DROP TABLE planner.recipe; --", "ALL", "1 UNION SELECT 1"])
def test_limit_injection_is_inert_even_without_validation(payload):
    """O limită nenumerică ajunge în Postgres ca valoare legată, nu ca text SQL: eroare de tip, nu execuție."""
    query, params = recipes_query(RecipeFilters.model_construct(store="lidl_ro", limit=payload, servings=None))
    with psycopg.connect(database_url()) as conn:
        try:
            with pytest.raises(psycopg.errors.DataError):  # invalid input syntax for type bigint
                conn.execute(query, params)
        finally:
            conn.rollback()
        assert conn.execute("SELECT count(*) FROM planner.recipe").fetchone()[0] >= 1


@needs_db
@pytest.mark.parametrize("payload", ["4); DELETE FROM planner.recipe; --", "4 OR 1=1"])
def test_servings_injection_is_inert_even_without_validation(payload):
    query, params = recipes_query(RecipeFilters.model_construct(store="lidl_ro", limit=None, servings=payload))
    with psycopg.connect(database_url()) as conn:
        try:
            with pytest.raises(psycopg.errors.DataError):  # invalid input syntax for type numeric/integer
                conn.execute(query, params)
        finally:
            conn.rollback()
        assert conn.execute("SELECT count(*) FROM planner.recipe").fetchone()[0] >= 1



# ---------------------------------------------------------------- buget (DB)

def _total(recipes: list[dict]) -> float:
    return round(sum(r["estimated_cost_ron"] for r in recipes), 2)


@needs_db
@pytest.mark.parametrize("limit, servings", [(3, 2), (7, 4), (MAX_RECIPES_PER_PLAN, 1)])
def test_budget_endpoint_minimum_and_estimate(client, limit, servings):
    params = {"store": "lidl_ro", "limit": limit, "servings": servings}
    info = client.get("/budget", params=params).json()
    usual = client.get("/recipes", params=params).json()
    assert info["recipes"] == len(usual) == limit
    assert info["servings"] == servings
    assert info["estimated_budget_ron"] == pytest.approx(_total(usual), abs=0.01)
    assert info["min_budget_ron"] <= info["estimated_budget_ron"]
    assert info["min_budget_lei"] >= info["min_budget_ron"] > info["min_budget_lei"] - 1


@needs_db
@pytest.mark.parametrize("limit, servings", [(3, 2), (7, 4), (MAX_RECIPES_PER_PLAN, 2)])
def test_plan_fits_any_budget_from_the_minimum_up(client, limit, servings):
    params = {"store": "lidl_ro", "limit": limit, "servings": servings}
    info = client.get("/budget", params=params).json()
    for budget in sorted({info["min_budget_lei"], round((info["min_budget_lei"] + info["estimated_budget_ron"]) / 2)}):
        r = client.get("/recipes", params={**params, "budget": budget})
        assert r.status_code == 200, r.json()
        recipes = r.json()
        assert len(recipes) == limit, "cu bugetul minim, planul are tot atâtea rețete"
        assert _total(recipes) <= budget
        assert all(x["servings"] == servings for x in recipes)
        shopping = client.get("/shopping-list", params={**params, "budget": budget}).json()
        assert sorted(shopping["recipes"]) == sorted(x["slug"] for x in recipes)


@needs_db
@pytest.mark.parametrize("path", ["/recipes", "/shopping-list"])
def test_budget_below_the_minimum_reports_the_minimum(client, path):
    params = {"store": "lidl_ro", "limit": 7, "servings": 4}
    info = client.get("/budget", params=params).json()
    budget = info["min_budget_lei"] - 1
    r = client.get(path, params={**params, "budget": budget})
    assert r.status_code == 422
    detail = r.json()["detail"]
    assert detail["code"] == "budget_too_low"
    assert detail["min_budget_ron"] == info["min_budget_ron"]
    assert (detail["budget_ron"], detail["recipes"], detail["servings"]) == (budget, 7, 4)
    assert f"Bugetul minim: {info['min_budget_lei']} lei" in detail["message"]


@needs_db
def test_generous_budget_keeps_the_usual_plan(client):
    params = {"store": "lidl_ro", "limit": 5, "servings": 2}
    usual = [x["slug"] for x in client.get("/recipes", params=params).json()]
    rich = [x["slug"] for x in client.get("/recipes", params={**params, "budget": MAX_WEEKLY_BUDGET_RON}).json()]
    assert rich == usual
