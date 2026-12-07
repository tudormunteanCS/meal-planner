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
    image_url: str | None
    estimated_cost_ron: float | None
    cost_per_serving_ron: float | None
    cost_complete: bool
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
