"""Filtrele primite de la aplicație în query string, validate cu Pydantic înainte să atingă SQL-ul.

FastAPI le citește ca modele de query (`Annotated[RecipeFilters, Query()]`): orice valoare invalidă,
lipsă sau parametru necunoscut (extra="forbid") întoarce 422 cu câmpul vinovat, fără să ruleze vreun query.

Validarea e prima barieră, nu singura: valorile ajung în SQL tot ca parametri legați (vezi queries.py),
deci și o valoare care ar trece de aici n-ar putea schimba textul query-ului.
"""

from __future__ import annotations

import re
from typing import Annotated, Any

from pydantic import (
    BaseModel,
    BeforeValidator,
    ConfigDict,
    Field,
    StringConstraints,
    ValidationInfo,
    field_validator,
)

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

# Câte rețete poate avea planul unei săptămâni: 7 zile × 2 mese gătite pe zi, la o masă dintr-o rețetă.
# Același maxim ca pasul „Săptămâna” din aplicație (mobile/lib/filters.ts, MAX_RECIPES_PER_PLAN).
MAX_RECIPES_PER_PLAN = 14

# Bugetul săptămânal, în lei întregi (ca sliderul din aplicație). Sliderul merge până la 1.500 lei, dar
# bugetul minim al unui plan mare (10 persoane × 10 mese × 14 rețete) poate trece de asta; aplicația îl
# poate seta direct („Folosește bugetul minim”), deci maximul API-ului e mai larg.
# Același maxim ca MAX_WEEKLY_BUDGET_RON din mobile/lib/filters.ts.
MAX_WEEKLY_BUDGET_RON = 20_000

# Câte porții are fiecare rețetă afișată: persoane (1–10) × mese dintr-o rețetă (1–10), alese la pasul
# „Porții” din aplicație (mobile/lib/filters.ts, MAX_SERVINGS_PER_RECIPE).
MAX_SERVINGS_PER_RECIPE = 100

_DIGITS = re.compile(r"0|[1-9][0-9]*")


def _strict_whole_number(maximum: int):
    """Un număr din query string doar dacă e scris ca număr întreg: '3', nu '3.0', '+3', '03' sau '1_0'.

    Pydantic, în modul lax, le-ar accepta pe toate; aici, ca la `store`, un format neobișnuit e o eroare a
    clientului. Restul tipurilor (int, bool, float) le judecă Pydantic în modul strict (doar int trece).
    """
    max_digits = len(str(maximum))

    def parse(value: Any) -> Any:
        if not isinstance(value, str):
            return value
        digits = value.strip()
        if not _DIGITS.fullmatch(digits):
            raise ValueError("trebuie să fie un număr întreg scris doar cu cifre, fără zerouri în față")
        if len(digits) > max_digits:  # oricum peste maxim; int() pe șiruri uriașe e lent
            raise ValueError(f"trebuie să fie cel mult {maximum}")
        return int(digits)

    return BeforeValidator(parse)


def _bounded_int(maximum: int) -> Any:
    """Întreg 1–`maximum`, strict: doar cifre în query string, nimic altceva din JSON/Python."""
    return Annotated[int, Field(strict=True, ge=1, le=maximum), _strict_whole_number(maximum)]


# Câte rețete în plan: 1–MAX_RECIPES_PER_PLAN.
RecipeCount = _bounded_int(MAX_RECIPES_PER_PLAN)
# Câte porții din fiecare rețetă: 1–MAX_SERVINGS_PER_RECIPE.
ServingsCount = _bounded_int(MAX_SERVINGS_PER_RECIPE)
# Lei pe săptămână: 1–MAX_WEEKLY_BUDGET_RON.
WeeklyBudget = _bounded_int(MAX_WEEKLY_BUDGET_RON)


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


class PlanFilters(_QueryFilters):
    """Cerințele planului, din configurare: magazinul (pasul 1), câte porții din fiecare rețetă
    (pasul 2: persoane × mese dintr-o rețetă) și câte rețete în plan (pasul 3). GET /budget le primește
    doar pe acestea: bugetul minim se calculează pentru ele."""

    store: StoreCode = Field(description="Codul lanțului din catalog.store_chain, ex. lidl_ro")
    limit: RecipeCount | None = Field(
        default=None,
        description=(
            f"Câte rețete are planul (1–{MAX_RECIPES_PER_PLAN}): primele, în ordinea lor din plan; "
            "implicit toate rețetele active"
        ),
    )
    servings: ServingsCount | None = Field(
        default=None,
        description=(
            f"Câte porții din fiecare rețetă (1–{MAX_SERVINGS_PER_RECIPE}): cantitățile, costul și lista de "
            "cumpărături se scalează la atâtea porții; implicit porțiile rețetei"
        ),
    )


class RecipeFilters(PlanFilters):
    """Cerințele planului plus bugetul (pasul 4)."""

    budget: WeeklyBudget | None = Field(
        default=None,
        description=(
            f"Lei pe săptămână (1–{MAX_WEEKLY_BUDGET_RON}): rețetele planului, la `servings` porții, costă "
            "împreună cel mult atât; implicit fără limită de buget"
        ),
    )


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
    def _unique_sorted(cls, value: list[str] | None, info: ValidationInfo) -> list[str] | None:
        if value is None:
            return None
        # `limit` și `budget` aleg rețetele planului, `recipes` le numește explicit: împreună ar fi
        # ambiguu (care câștigă?), deci e o eroare a clientului, nu o alegere tăcută. Ambele sunt
        # declarate înainte (în RecipeFilters), deci sunt deja în info.data dacă au trecut validarea.
        for chooser in ("limit", "budget"):
            if info.data.get(chooser) is not None:
                raise ValueError(
                    f"nu se folosește împreună cu {chooser}: trimite fie rețetele, fie criteriile planului"
                )
        return sorted(set(value))
