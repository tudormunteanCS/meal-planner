"""Filtrele primite de la aplicație în query string, validate cu Pydantic înainte să atingă SQL-ul.

FastAPI le citește ca modele de query (`Annotated[RecipeFilters, Query()]`): orice valoare invalidă,
lipsă sau parametru necunoscut (extra="forbid") întoarce 422 cu câmpul vinovat, fără să ruleze vreun query.

Validarea e prima barieră, nu singura: valorile ajung în SQL tot ca parametri legați (vezi queries.py),
deci și o valoare care ar trece de aici n-ar putea schimba textul query-ului.
"""

from __future__ import annotations

from typing import Annotated, Any

from pydantic import BaseModel, BeforeValidator, ConfigDict, Field, StringConstraints, field_validator

# Codul lanțului din catalog.store_chain.code: 'lidl_ro'. Litere mici, cifre și '_', începe cu literă.
StoreCode = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=2, max_length=32, pattern=r"^[a-z][a-z0-9_]*$"),
]

# planner.recipe.slug: 'ciorba-de-perisoare'. Cuvinte din litere mici și cifre, despărțite de câte un '-'.
RecipeSlug = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=1, max_length=80, pattern=r"^[a-z0-9]+(?:-[a-z0-9]+)*$"),
]

MAX_RECIPES_PER_REQUEST = 50


def _split_csv(value: Any) -> Any:
    """Acceptă și ?recipes=a,b, și ?recipes=a&recipes=b (FastAPI dă lista valorilor repetate).

    Bucățile goale (?recipes=a,,b sau ?recipes=) rămân '' și pică la validarea slug-ului: un client
    care trimite așa ceva are o eroare și trebuie să afle, nu să primească tăcut altă listă.
    """
    if value is None:
        return None
    items = [value] if isinstance(value, str) else value
    if not isinstance(items, list):
        return value  # tipul greșit îl raportează Pydantic
    parts: list[Any] = []
    for item in items:
        parts.extend(item.split(",") if isinstance(item, str) else [item])
    return parts


class _QueryFilters(BaseModel):
    model_config = ConfigDict(extra="forbid", frozen=True)


class RecipeFilters(_QueryFilters):
    """Filtrele comune: magazinul ales la primul pas al configurării."""

    store: StoreCode = Field(description="Codul lanțului din catalog.store_chain, ex. lidl_ro")


class ShoppingListFilters(RecipeFilters):
    recipes: Annotated[
        Annotated[list[RecipeSlug], Field(min_length=1, max_length=MAX_RECIPES_PER_REQUEST)] | None,
        BeforeValidator(_split_csv),
    ] = Field(
        default=None,
        description="Slug-uri separate prin virgulă (sau parametrul repetat); implicit toate rețetele active",
    )
    include_pantry: bool = Field(
        default=False, description="Cumpără și ingredientele de cămară (sare, ulei...)"
    )

    @field_validator("recipes")
    @classmethod
    def _unique_sorted(cls, value: list[str] | None) -> list[str] | None:
        return None if value is None else sorted(set(value))
