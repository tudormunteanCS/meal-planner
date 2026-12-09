import pytest
from pydantic import ValidationError

from app.filters import (
    MAX_RECIPES_PER_PLAN,
    MAX_RECIPES_PER_REQUEST,
    MAX_SERVINGS_PER_RECIPE,
    MAX_WEEKLY_BUDGET_RON,
    PlanFilters,
    RecipeFilters,
    ShoppingListFilters,
)


def error_types(exc: ValidationError) -> set[str]:
    return {e["type"] for e in exc.errors()}


# ------------------------------------------------------------------ magazin

@pytest.mark.parametrize("store", ["lidl_ro", "kaufland_ro", "mega_image_ro", "ab"])
def test_store_accepts_chain_codes(store):
    assert RecipeFilters(store=store).store == store


def test_store_is_trimmed():
    assert RecipeFilters(store="  lidl_ro ").store == "lidl_ro"


@pytest.mark.parametrize(
    "store",
    [
        "",                                  # gol
        "l",                                 # prea scurt
        "x" * 33,                            # prea lung
        "Lidl_RO",                           # majuscule
        "lidl-ro",                           # cratimă
        "1lidl",                             # începe cu cifră
        "lidl ro",                           # spațiu în interior
        "lidl_ro' OR '1'='1",                # SQL injection clasic
        "lidl_ro'; DROP TABLE catalog.store_chain; --",
        "lidl_ro\x00",                       # octet nul
        "lidl_rö",                           # non-ASCII
    ],
)
def test_store_rejects_invalid_codes(store):
    with pytest.raises(ValidationError) as exc:
        RecipeFilters(store=store)
    assert exc.value.errors()[0]["loc"] == ("store",)


def test_store_is_required():
    with pytest.raises(ValidationError) as exc:
        RecipeFilters()
    assert error_types(exc.value) == {"missing"}


@pytest.mark.parametrize("store", [123, None, ["lidl_ro"], {"code": "lidl_ro"}])
def test_store_rejects_non_strings(store):
    with pytest.raises(ValidationError):
        RecipeFilters(store=store)


def test_unknown_fields_are_rejected():
    with pytest.raises(ValidationError) as exc:
        RecipeFilters(store="lidl_ro", order_by="price")
    assert error_types(exc.value) == {"extra_forbidden"}


def test_filters_are_immutable():
    filters = RecipeFilters(store="lidl_ro")
    with pytest.raises(ValidationError):
        filters.store = "kaufland_ro"


# ------------------------------------------------------ câte rețete în plan

def test_limit_is_optional():
    assert RecipeFilters(store="lidl_ro").limit is None


@pytest.mark.parametrize(
    "limit, expected",
    [("1", 1), ("7", 7), (str(MAX_RECIPES_PER_PLAN), MAX_RECIPES_PER_PLAN), (" 3 ", 3), (5, 5)],
)
def test_limit_accepts_whole_numbers(limit, expected):
    assert RecipeFilters(store="lidl_ro", limit=limit).limit == expected


@pytest.mark.parametrize(
    "limit, error",
    [
        ("0", "greater_than_equal"),
        (0, "greater_than_equal"),
        ("-1", "value_error"),                # minus: nu sunt doar cifre
        (str(MAX_RECIPES_PER_PLAN + 1), "less_than_equal"),
        ("99999", "value_error"),             # prea lung, oprit înainte de int()
        ("9" * 5000, "value_error"),          # peste limita de cifre a lui int(): tot 422, nu 500
        ("", "value_error"),
        ("3.0", "value_error"),               # Pydantic lax le-ar accepta pe toate acestea
        ("+3", "value_error"),
        ("03", "value_error"),
        ("1_0", "value_error"),
        ("٣", "value_error"),                 # cifră arabă: str.isdigit() ar spune da
        ("3 OR 1=1", "value_error"),
        ("3; DROP TABLE planner.recipe; --", "value_error"),
        ("ALL", "value_error"),               # LIMIT ALL în SQL
        (True, "int_type"),                   # strict: bool nu e număr
        (3.0, "int_type"),
        (3.5, "int_type"),
        (["3"], "int_type"),
    ],
)
def test_limit_rejects_invalid_values(limit, error):
    with pytest.raises(ValidationError) as exc:
        RecipeFilters(store="lidl_ro", limit=limit)
    errors = exc.value.errors()
    assert [e["loc"] for e in errors] == [("limit",)]
    assert errors[0]["type"] == error


def test_limit_none_means_all():
    assert RecipeFilters(store="lidl_ro", limit=None).limit is None


# ------------------------------------------------------ porții din fiecare rețetă

def test_servings_is_optional():
    assert RecipeFilters(store="lidl_ro").servings is None


@pytest.mark.parametrize(
    "servings, expected",
    [("1", 1), ("6", 6), (str(MAX_SERVINGS_PER_RECIPE), MAX_SERVINGS_PER_RECIPE), (" 4 ", 4), (12, 12)],
)
def test_servings_accept_whole_numbers(servings, expected):
    assert RecipeFilters(store="lidl_ro", servings=servings).servings == expected


@pytest.mark.parametrize(
    "servings, error",
    [
        ("0", "greater_than_equal"),
        (str(MAX_SERVINGS_PER_RECIPE + 1), "less_than_equal"),
        ("1000", "value_error"),              # mai multe cifre decât maximul: oprit înainte de int()
        ("9" * 5000, "value_error"),
        ("", "value_error"),
        ("2.5", "value_error"),               # porții fracționare: nu
        ("2.0", "value_error"),
        ("04", "value_error"),
        ("+4", "value_error"),
        ("-4", "value_error"),
        ("4 porții", "value_error"),
        ("4)::numeric; DROP TABLE planner.recipe; --", "value_error"),
        (True, "int_type"),
        (2.0, "int_type"),
    ],
)
def test_servings_reject_invalid_values(servings, error):
    with pytest.raises(ValidationError) as exc:
        RecipeFilters(store="lidl_ro", servings=servings)
    errors = exc.value.errors()
    assert [e["loc"] for e in errors] == [("servings",)]
    assert errors[0]["type"] == error


def test_servings_work_with_limit_and_with_recipes():
    assert ShoppingListFilters(store="lidl_ro", limit=3, servings=4).servings == 4
    assert ShoppingListFilters(store="lidl_ro", recipes="sarmale", servings="4").servings == 4


# ----------------------------------------------------------------- buget

def test_budget_is_optional():
    assert RecipeFilters(store="lidl_ro").budget is None


@pytest.mark.parametrize("budget, expected", [("50", 50), ("1500", 1500), (str(MAX_WEEKLY_BUDGET_RON), MAX_WEEKLY_BUDGET_RON), (300, 300)])
def test_budget_accepts_whole_lei(budget, expected):
    assert RecipeFilters(store="lidl_ro", budget=budget).budget == expected


@pytest.mark.parametrize(
    "budget, error",
    [
        ("0", "greater_than_equal"),
        (str(MAX_WEEKLY_BUDGET_RON + 1), "less_than_equal"),
        ("300000", "value_error"),
        ("299.99", "value_error"),           # lei întregi, ca sliderul
        ("300,5", "value_error"),
        ("1.500", "value_error"),
        ("300 lei", "value_error"),
        ("0300", "value_error"),
        ("-300", "value_error"),
        ("300 OR 1=1", "value_error"),
        (True, "int_type"),
        (299.5, "int_type"),
    ],
)
def test_budget_rejects_invalid_values(budget, error):
    with pytest.raises(ValidationError) as exc:
        RecipeFilters(store="lidl_ro", budget=budget)
    errors = exc.value.errors()
    assert [e["loc"] for e in errors] == [("budget",)]
    assert errors[0]["type"] == error


def test_plan_filters_have_no_budget():
    """GET /budget calculează bugetul: nu-l primește (extra="forbid")."""
    with pytest.raises(ValidationError) as exc:
        PlanFilters(store="lidl_ro", budget=300)
    assert error_types(exc.value) == {"extra_forbidden"}


def test_recipes_and_budget_are_mutually_exclusive():
    with pytest.raises(ValidationError) as exc:
        ShoppingListFilters(store="lidl_ro", budget=300, recipes="sarmale")
    assert [e["loc"] for e in exc.value.errors()] == [("recipes",)]


# ------------------------------------------------------- lista de cumpărături

def test_shopping_defaults():
    f = ShoppingListFilters(store="lidl_ro")
    assert f.recipes is None and f.include_pantry is False


@pytest.mark.parametrize(
    "recipes",
    ["sarmale,ciorba-de-perisoare", ["sarmale", "ciorba-de-perisoare"], ["sarmale,ciorba-de-perisoare"]],
)
def test_recipes_accept_csv_and_repeated_params(recipes):
    f = ShoppingListFilters(store="lidl_ro", recipes=recipes)
    assert f.recipes == ["ciorba-de-perisoare", "sarmale"]  # sortate


def test_recipes_are_trimmed_and_deduplicated():
    f = ShoppingListFilters(store="lidl_ro", recipes=" sarmale , sarmale,shakshuka")
    assert f.recipes == ["sarmale", "shakshuka"]


@pytest.mark.parametrize(
    "recipes",
    [
        "",                       # ?recipes=
        "sarmale,,shakshuka",     # bucată goală
        "sarmale,",               # virgulă la final
        "Sarmale",                # majuscule
        "sarmale--noi",           # cratimă dublă
        "-sarmale",
        "sarmale_noi",
        "a" * 81,
        "sarmale' OR '1'='1",
        "sarmale'); DELETE FROM planner.recipe; --",
    ],
)
def test_recipes_reject_invalid_slugs(recipes):
    with pytest.raises(ValidationError) as exc:
        ShoppingListFilters(store="lidl_ro", recipes=recipes)
    assert all(e["loc"][0] == "recipes" for e in exc.value.errors())


def test_recipes_limit():
    ok = [f"r-{i}" for i in range(MAX_RECIPES_PER_REQUEST)]
    assert len(ShoppingListFilters(store="lidl_ro", recipes=ok).recipes) == MAX_RECIPES_PER_REQUEST
    with pytest.raises(ValidationError) as exc:
        ShoppingListFilters(store="lidl_ro", recipes=[*ok, "unul-in-plus"])
    assert error_types(exc.value) == {"too_long"}


def test_recipes_reject_wrong_type():
    with pytest.raises(ValidationError):
        ShoppingListFilters(store="lidl_ro", recipes=42)


@pytest.mark.parametrize("value, expected", [("true", True), ("1", True), ("false", False), ("0", False)])
def test_include_pantry_parses_booleans(value, expected):
    assert ShoppingListFilters(store="lidl_ro", include_pantry=value).include_pantry is expected


@pytest.mark.parametrize("value", ["maybe", "2", ""])
def test_include_pantry_rejects_non_booleans(value):
    with pytest.raises(ValidationError):
        ShoppingListFilters(store="lidl_ro", include_pantry=value)


def test_shopping_list_accepts_limit():
    assert ShoppingListFilters(store="lidl_ro", limit="5").limit == 5


def test_recipes_and_limit_are_mutually_exclusive():
    with pytest.raises(ValidationError) as exc:
        ShoppingListFilters(store="lidl_ro", limit=2, recipes="sarmale,shakshuka")
    assert [e["loc"] for e in exc.value.errors()] == [("recipes",)]


def test_invalid_limit_does_not_hide_recipes_errors():
    with pytest.raises(ValidationError) as exc:
        ShoppingListFilters(store="lidl_ro", limit="x", recipes="Sarmale")
    assert {e["loc"][0] for e in exc.value.errors()} == {"limit", "recipes"}
