"""Compunerea SQL-ului dinamic: valorile din request nu apar niciodată în textul query-ului."""

import pytest

from app.filters import RecipeFilters
from app.queries import (
    Where,
    active_slugs_query,
    needs_query,
    options_query,
    plan_candidates_query,
    recipes_query,
    store_query,
)

LIDL = RecipeFilters(store="lidl_ro")
# model_construct sare peste validare: simulează o valoare rea care ar fi trecut cumva de Pydantic.
EVIL = RecipeFilters.model_construct(
    store="lidl_ro' OR '1'='1", limit="1; DROP TABLE planner.recipe; --", servings="1); DELETE FROM planner.recipe; --"
)
LIDL_7 = RecipeFilters(store="lidl_ro", limit=7)


def text(query) -> str:
    return query.as_string()


def test_where_joins_conditions_with_and():
    w = Where().add("is_active").add("chain = %(store)s", store="lidl_ro")
    assert text(w.sql()) == "(is_active) AND (chain = %(store)s)"
    assert w.params == {"store": "lidl_ro"}


def test_empty_where_is_true():
    w = Where()
    assert not w
    assert text(w.sql()) == "TRUE"


def test_where_rejects_param_missing_from_condition():
    with pytest.raises(ValueError, match="nu apare"):
        Where().add("chain = 'lidl_ro'", store="lidl_ro")


def test_where_rejects_conflicting_param_values():
    w = Where().add("chain = %(store)s", store="lidl_ro")
    w.add("code = %(store)s", store="lidl_ro")  # aceeași valoare: ok
    with pytest.raises(ValueError, match="altă valoare"):
        w.add("code = %(store)s", store="kaufland_ro")


def test_recipes_query_filters_store_with_bound_param():
    query, params = recipes_query(LIDL)
    sql = text(query)
    assert "chain = %(store)s" in sql
    assert "is_active" in sql
    assert "lidl_ro" not in sql
    assert params == {"store": "lidl_ro", "limit": None, "servings": None}  # NULL = toate / porțiile rețetei


def test_recipes_query_adds_slug_filter_only_when_given():
    assert "slug" not in text(recipes_query(LIDL)[0]).split("WHERE")[1]
    query, params = recipes_query(LIDL, ["sarmale"])
    assert "slug = ANY (%(slugs)s)" in text(query)
    assert params == {"store": "lidl_ro", "slugs": ["sarmale"], "limit": None, "servings": None}


def test_recipes_query_limits_with_bound_param():
    query, params = recipes_query(LIDL_7)
    sql = " ".join(text(query).split())
    assert sql.endswith("ORDER BY id LIMIT %(limit)s")
    assert "7" not in sql
    assert params == {"store": "lidl_ro", "limit": 7, "servings": None}


def test_plan_candidates_use_the_same_order_filters_and_cost_as_recipes_query():
    """Planul se alege din candidați (app/plan.py): aceleași rețete, aceeași ordine, același cost scalat."""
    filters = RecipeFilters(store="lidl_ro", limit=7, servings=4)
    recipes_sql, _ = recipes_query(filters)
    candidates_sql, params = plan_candidates_query(filters)
    sql = text(candidates_sql)
    assert "round(r.estimated_cost_ron * s.k, 2)" in sql and "round(r.estimated_cost_ron * s.k, 2)" in text(recipes_sql)
    assert "coalesce(%(servings)s::numeric / r.servings, 1)" in sql
    assert "(is_active) AND (chain = %(store)s)" in sql
    assert "ORDER BY r.id" in sql
    assert "LIMIT" not in sql, "limit și bugetul le aplică app/plan.py, nu SQL-ul"
    assert params == {"store": "lidl_ro", "servings": 4}


@pytest.mark.parametrize("build", [lambda f: recipes_query(f), lambda f: needs_query(f, ["sarmale"])])
def test_servings_scale_with_bound_param(build):
    query, params = build(RecipeFilters(store="lidl_ro", servings=73))
    sql = text(query)
    assert "coalesce(%(servings)s::numeric / r.servings, 1)" in sql
    assert "73" not in sql
    assert params["servings"] == 73


def test_servings_drop_display_text_when_scaled():
    assert "CASE WHEN s.k = 1 THEN e->'display_text' ELSE 'null'::jsonb END" in text(recipes_query(LIDL)[0])


def test_query_rejects_param_missing_from_template():
    from app.queries import Where, _query

    with pytest.raises(ValueError, match="nu apare"):
        _query("SELECT 1 WHERE {where}", Where(), limit=3)
    with pytest.raises(ValueError, match="deja"):
        _query("SELECT 1 WHERE {where} LIMIT %(store)s", Where().add("c = %(store)s", store="x"), store="y")


@pytest.mark.parametrize(
    "build",
    [
        lambda f: store_query(f),
        lambda f: recipes_query(f, ["x"]),
        lambda f: plan_candidates_query(f),
        lambda f: needs_query(f, ["x"]),
        lambda f: options_query(f, [1]),
    ],
)
def test_malicious_values_stay_out_of_sql_text(build):
    query, params = build(EVIL)
    assert "OR '1'='1" not in text(query)
    assert "DROP TABLE" not in text(query)
    assert params["store"] == EVIL.store
    assert "DELETE FROM" not in text(query)
    if "limit" in params:
        assert params["limit"] == EVIL.limit
    if "servings" in params:
        assert params["servings"] == EVIL.servings


def test_needs_and_options_always_filter_store():
    assert "r.chain = %(store)s" in text(needs_query(LIDL, ["sarmale"])[0])
    assert "pf.chain = %(store)s" in text(options_query(LIDL, [1, 2])[0])


def test_active_slugs_query():
    query, params = active_slugs_query(["sarmale"])
    assert params == {"slugs": ["sarmale"]}
