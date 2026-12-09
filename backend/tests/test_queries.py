"""Compunerea SQL-ului dinamic: valorile din request nu apar niciodată în textul query-ului."""

import pytest

from app.filters import RecipeFilters
from app.queries import (
    Where,
    active_slugs_query,
    needs_query,
    options_query,
    recipes_query,
    store_query,
)

LIDL = RecipeFilters(store="lidl_ro")
# model_construct sare peste validare: simulează o valoare rea care ar fi trecut cumva de Pydantic.
EVIL = RecipeFilters.model_construct(store="lidl_ro' OR '1'='1")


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
    assert params == {"store": "lidl_ro"}


def test_recipes_query_adds_slug_filter_only_when_given():
    assert "slug" not in text(recipes_query(LIDL)[0]).split("WHERE")[1]
    query, params = recipes_query(LIDL, ["sarmale"])
    assert "slug = ANY (%(slugs)s)" in text(query)
    assert params == {"store": "lidl_ro", "slugs": ["sarmale"]}


@pytest.mark.parametrize(
    "build",
    [
        lambda f: store_query(f),
        lambda f: recipes_query(f, ["x"]),
        lambda f: needs_query(f, ["x"]),
        lambda f: options_query(f, [1]),
    ],
)
def test_malicious_values_stay_out_of_sql_text(build):
    query, params = build(EVIL)
    assert "OR '1'='1" not in text(query)
    assert params["store"] == EVIL.store


def test_needs_and_options_always_filter_store():
    assert "r.chain = %(store)s" in text(needs_query(LIDL, ["sarmale"])[0])
    assert "pf.chain = %(store)s" in text(options_query(LIDL, [1, 2])[0])


def test_active_slugs_query():
    query, params = active_slugs_query()
    assert params == {}
    query, params = active_slugs_query(["sarmale"])
    assert params == {"slugs": ["sarmale"]}
