"""API-ul pentru aplicația mobilă.

    GET /recipes?store=lidl_ro&limit=7&servings=4        rețetele planului, la 4 porții fiecare: ingrediente,
                                                         poză, cost și nutriție estimate
    GET /shopping-list?store=lidl_ro&limit=7&servings=4  ce trebuie cumpărat din magazin pentru aceleași rețete
                                                         (sau &recipes=a,b)
    GET /budget?store=lidl_ro&limit=7&servings=4         bugetul minim și cel estimat pentru cerințele astea

Cu &budget=300, /recipes și /shopping-list aleg doar rețete care încap împreună în 300 de lei (app/plan.py);
dacă nicio combinație nu încape: 422 cu detail.code = "budget_too_low" și bugetul minim.

Filtrele vin în query string, validate de modelele din filters.py (422 la valori greșite, 404 la un
magazin care nu e în catalog.store_chain); SQL-ul se compune în queries.py, cu valorile ca parametri legați.

Rulare (din backend/):  uv run uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
"""

from __future__ import annotations

from collections import defaultdict
from contextlib import asynccontextmanager
from decimal import ROUND_CEILING, Decimal
from typing import Annotated

from fastapi import FastAPI, HTTPException, Query, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from psycopg import Connection

from .db import create_pool
from .filters import PlanFilters, RecipeFilters, ShoppingListFilters
from .images import STATIC_DIR
from .queries import (
    active_slugs_query,
    needs_query,
    options_query,
    plan_candidates_query,
    recipes_query,
    store_query,
)
from .plan import BudgetTooLow, Candidate, choose_plan, estimated_budget, minimum_budget
from .schemas import (
    BudgetInfo,
    NeededItem,
    Nutrition,
    ProductRef,
    Recipe,
    RecipeIngredient,
    ShoppingGroup,
    ShoppingItem,
    ShoppingList,
)
from .units import IngredientUnits, ProductOption, median_purchase

HIDDEN_TAGS = {"mock"}  # etichete interne, nu se trimit aplicației


@asynccontextmanager
async def lifespan(app: FastAPI):
    app.state.pool = create_pool()
    try:
        yield
    finally:
        app.state.pool.close()


app = FastAPI(title="Meal Planner API", version="0.1.0", lifespan=lifespan)
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["GET"], allow_headers=["*"])
app.mount("/static", StaticFiles(directory=STATIC_DIR), name="static")


def _product_name(raw: str) -> str:
    """Numele din PDF-ul Lidl are uneori prefixul '- ' (produse din oferta săptămânii)."""
    return raw.removeprefix("- ").strip()


def _num(value) -> float | None:
    return None if value is None else float(value)


def _image_url(request: Request, path: str, sha256: str) -> str:
    """URL-ul pozei din planner.image (path relativ la static/).

    ?v=<începutul hash-ului>: aplicația (expo-image) ține pozele în cache după URL, așa că o poză
    înlocuită ar rămâne veche până la reinstalare fără un URL nou. Hash-ul se schimbă doar odată cu
    conținutul (nu la o simplă copiere a fișierului, ca data modificării).
    """
    return f"{request.url_for('static', path=path)}?v={sha256[:12]}"


@app.get("/health")
def health(request: Request) -> dict[str, str]:
    with request.app.state.pool.connection() as conn:
        conn.execute("SELECT 1")
    return {"status": "ok"}


def _require_store(conn: Connection, filters: PlanFilters) -> None:
    """404 dacă lanțul cerut nu e în catalog.store_chain (formatul l-a validat deja Pydantic)."""
    if conn.execute(*store_query(filters)).fetchone() is None:
        raise HTTPException(404, f"Magazin necunoscut: {filters.store}")


# ------------------------------------------------------------------ planul

def _candidates(conn: Connection, filters: PlanFilters) -> list[Candidate]:
    return [Candidate(r["slug"], r["cost"]) for r in conn.execute(*plan_candidates_query(filters))]


def _plan_slugs(conn: Connection, filters: RecipeFilters) -> list[str]:
    """Rețetele planului, aceleași pentru /recipes și /shopping-list (vezi app/plan.py).

    Bugetul prea mic → 422 cu bugetul minim: cererea e corectă ca format, dar cu cerințele astea
    (rețete × porții) nu se poate face niciun plan. `code` îi spune aplicației ce ecran să arate.
    """
    budget = None if filters.budget is None else Decimal(filters.budget)
    try:
        return choose_plan(_candidates(conn, filters), filters.limit, budget)
    except BudgetTooLow as e:
        portions = f" × {filters.servings} porții" if filters.servings else ""
        raise HTTPException(
            422,
            {
                "code": "budget_too_low",
                "message": (
                    f"Bugetul de {filters.budget} lei nu ajunge pentru {e.recipes} rețete{portions}. "
                    f"Bugetul minim: {_ceil_lei(e.min_budget)} lei."
                ),
                "budget_ron": filters.budget,
                "min_budget_ron": float(e.min_budget),
                "recipes": e.recipes,
                "servings": filters.servings,
            },
        ) from None


def _ceil_lei(value: Decimal) -> int:
    """Bugetul se alege în lei întregi: minimul se rotunjește în sus, ca să ajungă."""
    return int(value.to_integral_value(rounding=ROUND_CEILING))


@app.get("/budget", response_model=BudgetInfo)
def budget_info(request: Request, filters: Annotated[PlanFilters, Query()]) -> BudgetInfo:
    """Bugetul minim (cele mai ieftine rețete) și estimat (planul obișnuit) pentru cerințele date."""
    with request.app.state.pool.connection() as conn:
        _require_store(conn, filters)
        candidates = _candidates(conn, filters)
    recipes, minimum = minimum_budget(candidates, filters.limit)
    estimate = estimated_budget(candidates, filters.limit)
    return BudgetInfo(
        recipes=recipes,
        servings=filters.servings,
        min_budget_ron=_num(minimum),
        min_budget_lei=None if minimum is None else _ceil_lei(minimum),
        estimated_budget_ron=_num(estimate),
    )


# ------------------------------------------------------------------ rețete


def _recipe_ingredient(line: dict) -> RecipeIngredient:
    ing = line["ingredient"]
    product = None
    if ing.get("product_id") is not None:
        product = ProductRef(
            id=ing["product_id"],
            name=_product_name(ing["product_name"]),
            brand=ing.get("brand"),
            size=ing.get("size_raw"),
            price_ron=ing["price_ron"],
            store_category=ing.get("store_category"),
        )
    return RecipeIngredient(
        position=line["position"],
        slug=ing["slug"],
        name=ing["name_ro"],
        quantity=line["quantity"],
        unit=line["unit"],
        display_text=line.get("display_text"),
        preparation=line.get("preparation"),
        is_optional=line["is_optional"],
        is_pantry=ing["is_pantry"],
        estimated_cost_ron=line.get("estimated_cost_ron"),
        product=product,
    )


def _nutrition(r: dict) -> Nutrition | None:
    keys = ("kcal_per_serving", "protein_g_per_serving", "fat_g_per_serving", "carbs_g_per_serving")
    if any(r[k] is None for k in keys):
        return None
    return Nutrition(
        kcal=float(r["kcal_per_serving"]),
        protein_g=float(r["protein_g_per_serving"]),
        fat_g=float(r["fat_g_per_serving"]),
        carbs_g=float(r["carbs_g_per_serving"]),
        fiber_g=_num(r["fiber_g_per_serving"]),
        complete=r["nutrition_complete"],
        source=r["nutrition_source"] or "estimat",
    )


@app.get("/recipes", response_model=list[Recipe])
def list_recipes(request: Request, filters: Annotated[RecipeFilters, Query()]) -> list[Recipe]:
    with request.app.state.pool.connection() as conn:
        _require_store(conn, filters)
        slugs = _plan_slugs(conn, filters)
        rows = conn.execute(*recipes_query(filters, slugs)).fetchall()

    recipes = []
    for r in rows:
        prep, cook = r["prep_minutes"], r["cook_minutes"]
        recipes.append(
            Recipe(
                id=r["id"],
                slug=r["slug"],
                name=r["name_ro"],
                description=r["description"],
                servings=r["servings"],
                prep_minutes=prep,
                cook_minutes=cook,
                total_minutes=None if prep is None and cook is None else (prep or 0) + (cook or 0),
                tags=[t for t in r["tags"] if t not in HIDDEN_TAGS],
                steps=r["steps"],
                image_url=_image_url(request, r["image_path"], r["image_sha256"]),
                estimated_cost_ron=_num(r["estimated_cost_ron"]),
                cost_per_serving_ron=_num(r["estimated_cost_per_serving_ron"]),
                cost_complete=r["cost_complete"],
                nutrition=_nutrition(r),
                ingredients=[_recipe_ingredient(line) for line in r["ingredients"]],
            )
        )
    return recipes


# ------------------------------------------------------- lista de cumpărături

def _round_qty(value: Decimal | None, unit: str) -> float | None:
    if value is None:
        return None
    return float(round(value, 1 if unit == "buc" else 0))


@app.get("/shopping-list", response_model=ShoppingList)
def shopping_list(
    request: Request, filters: Annotated[ShoppingListFilters, Query()]
) -> ShoppingList:
    include_pantry = filters.include_pantry
    with request.app.state.pool.connection() as conn:
        _require_store(conn, filters)
        if filters.recipes is None:
            # Aceleași rețete ca GET /recipes cu aceleași filtre (store, limit, budget): rețetele din plan.
            slugs = _plan_slugs(conn, filters)
        else:
            found = [r["slug"] for r in conn.execute(*active_slugs_query(filters.recipes))]
            if missing := sorted(set(filters.recipes) - set(found)):
                raise HTTPException(404, f"Rețete inexistente sau inactive: {', '.join(missing)}")
            slugs = filters.recipes

        needs = conn.execute(*needs_query(filters, slugs)).fetchall()
        options_rows = conn.execute(
            *options_query(filters, [n["ingredient_id"] for n in needs])
        ).fetchall()

    options: dict[int, list[ProductOption]] = defaultdict(list)
    for o in options_rows:
        options[o["ingredient_id"]].append(
            ProductOption(
                product_id=o["product_id"],
                name=o["name"],
                size_raw=o["size_raw"],
                category=o["category"],
                price_ron=o["price_ron"],
                pack_qty=o["pack_qty"],
                pack_unit=o["pack_unit"],
                sold_by_weight=o["sold_by_weight"],
                price_per_unit=o["price_per_unit"],
                per_unit=o["per_unit"],
            )
        )

    groups: dict[str, list[ShoppingItem]] = defaultdict(list)
    pantry: list[NeededItem] = []
    unavailable: list[NeededItem] = []
    total = Decimal(0)

    for n in needs:
        unit = n["default_unit"]
        needed_item = NeededItem(
            ingredient_slug=n["slug"],
            name=n["name"],
            needed_quantity=_round_qty(n["needed"], unit),
            unit=unit,
            used_in=n["used_in"],
        )
        if n["is_pantry"] and not include_pantry:
            pantry.append(needed_item)
            continue
        if n["unconvertible"] or n["needed"] is None:
            unavailable.append(needed_item)
            continue

        ing = IngredientUnits(unit, n["grams_per_piece"], n["grams_per_ml"])
        purchase = median_purchase(n["needed"], ing, options[n["ingredient_id"]])
        if purchase is None:
            unavailable.append(needed_item)
            continue

        total += purchase.cost_ron
        groups[purchase.product.category].append(
            ShoppingItem(
                ingredient_slug=n["slug"],
                name=n["name"],
                needed_quantity=_round_qty(n["needed"], unit),
                unit=unit,
                used_in=n["used_in"],
                product_id=purchase.product.product_id,
                product_name=_product_name(purchase.product.name),
                size=purchase.product.size_raw,
                packs=purchase.packs,
                buy_quantity=_round_qty(purchase.buy_quantity, unit),
                cost_ron=float(purchase.cost_ron),
            )
        )

    return ShoppingList(
        recipes=slugs,
        total_cost_ron=float(total),
        groups=[ShoppingGroup(category=c, items=items) for c, items in sorted(groups.items())],
        pantry=pantry,
        unavailable=unavailable,
    )
