"""Formele răspunsurilor API (le folosește și aplicația mobilă, vezi mobile/lib/types.ts)."""

from __future__ import annotations

from pydantic import BaseModel


class ProductRef(BaseModel):
    id: int
    name: str
    brand: str | None
    size: str | None
    price_ron: float
    store_category: str | None


class RecipeIngredient(BaseModel):
    position: int
    slug: str
    name: str
    quantity: float
    unit: str
    display_text: str | None
    preparation: str | None
    is_optional: bool
    is_pantry: bool
    estimated_cost_ron: float | None
    product: ProductRef | None  # cel mai ieftin produs Lidl potrivit, None dacă nu există


class Nutrition(BaseModel):
    """Valori estimate per porție, din ingrediente (sql/004_recipe_nutrition.sql)."""

    kcal: float
    protein_g: float
    fat_g: float
    carbs_g: float
    fiber_g: float | None
    complete: bool       # False: un ingredient obligatoriu nu are nutriție sau conversie în grame
    source: str          # 'estimat' sau 'manual'


class Recipe(BaseModel):
    id: int
    slug: str
    name: str
    description: str | None
    servings: int
    prep_minutes: int | None
    cook_minutes: int | None
    total_minutes: int | None
    tags: list[str]
    steps: list[str]
    image_url: str  # fiecare rețetă are poză (planner.image, NOT NULL)
    estimated_cost_ron: float | None
    cost_per_serving_ron: float | None
    cost_complete: bool
    nutrition: Nutrition | None  # None până la prima estimare
    ingredients: list[RecipeIngredient]


class ShoppingItem(BaseModel):
    ingredient_slug: str
    name: str
    needed_quantity: float   # cât cer rețetele, în `unit`
    unit: str
    used_in: list[str]       # slug-urile rețetelor
    product_id: int
    product_name: str
    size: str | None
    packs: int | None        # None la produsele vândute la kilogram
    buy_quantity: float      # cât se cumpără efectiv, în `unit`
    cost_ron: float


class ShoppingGroup(BaseModel):
    category: str            # raionul din magazin
    items: list[ShoppingItem]


class NeededItem(BaseModel):
    ingredient_slug: str
    name: str
    needed_quantity: float | None
    unit: str
    used_in: list[str]


class ShoppingList(BaseModel):
    recipes: list[str]
    total_cost_ron: float
    groups: list[ShoppingGroup]
    pantry: list[NeededItem]       # de verificat acasă (sare, ulei...), necumpărate implicit
    unavailable: list[NeededItem]  # fără produs potrivit sau fără conversie de unitate


class BudgetInfo(BaseModel):
    recipes: int                         # câte rețete ar avea planul (limit, sau mai puține dacă nu sunt)
    servings: int | None                 # porțiile din fiecare rețetă (None: porțiile din bază)
    min_budget_ron: float | None         # cele mai ieftine `recipes` rețete; None: nicio rețetă cu cost
    min_budget_lei: int | None           # același minim, rotunjit în sus la lei întregi (cât se poate alege)
    estimated_budget_ron: float | None   # planul fără limită de buget (primele rețete, în ordinea planului)
