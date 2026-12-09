import pytest
from pydantic import ValidationError

from app.filters import MAX_RECIPES_PER_REQUEST, RecipeFilters, ShoppingListFilters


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
        RecipeFilters(store="lidl_ro", budget=100)
    assert error_types(exc.value) == {"extra_forbidden"}


def test_filters_are_immutable():
    filters = RecipeFilters(store="lidl_ro")
    with pytest.raises(ValidationError):
        filters.store = "kaufland_ro"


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
