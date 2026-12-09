"""API-ul pentru aplicația mobilă.

    GET /recipes        rețetele active, cu ingrediente, poză, cost și nutriție estimate
    GET /shopping-list  ce trebuie cumpărat de la Lidl pentru rețete (toate active, sau ?recipes=a,b)

Rulare (din backend/):  uv run uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
"""

from __future__ import annotations

from collections import defaultdict
from contextlib import asynccontextmanager
from decimal import Decimal
from typing import Annotated

from fastapi import FastAPI, HTTPException, Query, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles

from .db import create_pool
from .images import STATIC_DIR
from .schemas import (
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


# ------------------------------------------------------------------ rețete

RECIPES_SQL = """
SELECT id, slug, name_ro, description, servings, prep_minutes, cook_minutes, steps, tags,
       ingredients, estimated_cost_ron, estimated_cost_per_serving_ron, cost_complete,
       kcal_per_serving, protein_g_per_serving, fat_g_per_serving, carbs_g_per_serving,
       fiber_g_per_serving, nutrition_complete, nutrition_source, image_path, image_sha256
FROM planner.recipe_detail
WHERE is_active
ORDER BY id
"""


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
def list_recipes(request: Request) -> list[Recipe]:
    with request.app.state.pool.connection() as conn:
        rows = conn.execute(RECIPES_SQL).fetchall()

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

# Cantitățile obligatorii din rețete, însumate pe ingredient, în default_unit-ul lui.
# quantity_default_unit e NULL când unitatea rețetei nu se poate converti (lipsește grams_per_piece etc.).
NEEDS_SQL = """
SELECT (e->'ingredient'->>'id')::int                  AS ingredient_id,
       e->'ingredient'->>'slug'                       AS slug,
       e->'ingredient'->>'name_ro'                    AS name,
       e->'ingredient'->>'default_unit'               AS default_unit,
       (e->'ingredient'->>'grams_per_piece')::numeric AS grams_per_piece,
       (e->'ingredient'->>'grams_per_ml')::numeric    AS grams_per_ml,
       (e->'ingredient'->>'is_pantry')::boolean       AS is_pantry,
       sum((e->>'quantity_default_unit')::numeric)    AS needed,
       bool_or(e->>'quantity_default_unit' IS NULL)   AS unconvertible,
       array_agg(DISTINCT r.slug ORDER BY r.slug)     AS used_in
FROM planner.recipe_detail r
CROSS JOIN LATERAL jsonb_array_elements(r.ingredients) e
WHERE r.is_active
  AND r.slug = ANY (%(slugs)s)
  AND NOT (e->>'is_optional')::boolean
GROUP BY 1, 2, 3, 4, 5, 6, 7
ORDER BY name
"""

# Toate produsele confirmate pentru ingredientele de mai sus (nu doar cel mai ieftin pe kg:
# pentru 200 ml de ulei, sticla de 1 l e mai ieftină decât bidonul de 5 l).
OPTIONS_SQL = """
SELECT pi.ingredient_id, pf.id AS product_id, pf.name_raw AS name, pf.size_raw, pf.category,
       pf.price_ron, pf.pack_qty, pf.pack_unit::text AS pack_unit, p.sold_by_weight,
       pf.price_per_unit, pf.per_unit
FROM planner.product_ingredient pi
JOIN catalog.product_food pf ON pf.id = pi.product_id
JOIN catalog.product p       ON p.id = pi.product_id
WHERE pi.confirmed AND pi.ingredient_id = ANY (%(ids)s)
"""


def _round_qty(value: Decimal | None, unit: str) -> float | None:
    if value is None:
        return None
    return float(round(value, 1 if unit == "buc" else 0))


@app.get("/shopping-list", response_model=ShoppingList)
def shopping_list(
    request: Request,
    recipes: Annotated[
        str | None,
        Query(description="Slug-uri separate prin virgulă; implicit toate rețetele active"),
    ] = None,
    include_pantry: Annotated[
        bool, Query(description="Cumpără și ingredientele de cămară (sare, ulei...)")
    ] = False,
) -> ShoppingList:
    pool = request.app.state.pool
    with pool.connection() as conn:
        if recipes:
            slugs = sorted({s.strip() for s in recipes.split(",") if s.strip()})
            found = {
                r["slug"]
                for r in conn.execute(
                    "SELECT slug FROM planner.recipe WHERE is_active AND slug = ANY (%s)", (slugs,)
                )
            }
            if missing := [s for s in slugs if s not in found]:
                raise HTTPException(404, f"Rețete inexistente sau inactive: {', '.join(missing)}")
        else:
            slugs = [
                r["slug"]
                for r in conn.execute("SELECT slug FROM planner.recipe WHERE is_active ORDER BY id")
            ]

        needs = conn.execute(NEEDS_SQL, {"slugs": slugs}).fetchall()
        options_rows = conn.execute(
            OPTIONS_SQL, {"ids": [n["ingredient_id"] for n in needs]}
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
