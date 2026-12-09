"""Conversii între unitățile de bază (g, ml, buc) și alegerea pachetelor de cumpărat.

Aceeași matrice de conversie ca view-urile din sql/003_recipes.sql: buc <-> g prin
grams_per_piece, ml <-> g prin grams_per_ml.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from decimal import Decimal

Unit = str  # 'g' | 'ml' | 'buc'


@dataclass(frozen=True)
class IngredientUnits:
    default_unit: Unit
    grams_per_piece: Decimal | None
    grams_per_ml: Decimal | None


def to_grams(qty: Decimal, unit: Unit, ing: IngredientUnits) -> Decimal | None:
    if unit == "g":
        return qty
    if unit == "buc" and ing.grams_per_piece:
        return qty * ing.grams_per_piece
    if unit == "ml" and ing.grams_per_ml:
        return qty * ing.grams_per_ml
    return None


def convert(qty: Decimal, unit: Unit, ing: IngredientUnits) -> Decimal | None:
    """Cantitatea `qty` din `unit` exprimată în default_unit-ul ingredientului, sau None."""
    target = ing.default_unit
    if unit == target:
        return qty
    grams = to_grams(qty, unit, ing)
    if grams is None:
        return None
    if target == "g":
        return grams
    if target == "buc" and ing.grams_per_piece:
        return grams / ing.grams_per_piece
    if target == "ml" and ing.grams_per_ml:
        return grams / ing.grams_per_ml
    return None


# per_unit din catalog (prețul pe kg / l / buc) -> (unitatea de bază, câte unități de bază are)
_PER_UNIT = {"kg": ("g", Decimal(1000)), "l": ("ml", Decimal(1000)), "buc": ("buc", Decimal(1))}


@dataclass(frozen=True)
class ProductOption:
    product_id: int
    name: str
    size_raw: str | None
    category: str
    price_ron: Decimal
    pack_qty: Decimal | None
    pack_unit: Unit | None
    sold_by_weight: bool
    price_per_unit: Decimal | None
    per_unit: str | None


@dataclass(frozen=True)
class Purchase:
    product: ProductOption
    packs: int | None          # None la produsele vândute la kilogram
    buy_quantity: Decimal      # cât se cumpără, în default_unit-ul ingredientului
    cost_ron: Decimal


def price_per_default_unit(p: ProductOption, ing: IngredientUnits) -> Decimal | None:
    if p.price_per_unit is None or p.per_unit not in _PER_UNIT:
        return None
    base_unit, amount = _PER_UNIT[p.per_unit]
    one_base_in_default = convert(Decimal(1), base_unit, ing)
    if not one_base_in_default:
        return None
    return p.price_per_unit / amount / one_base_in_default


def plan_purchase(needed: Decimal, ing: IngredientUnits, p: ProductOption) -> Purchase | None:
    """Cum acoperă produsul `p` cantitatea `needed` (în default_unit) și cât costă."""
    if p.sold_by_weight:
        ppu = price_per_default_unit(p, ing)
        if ppu is None:
            return None
        return Purchase(p, None, needed, (needed * ppu).quantize(Decimal("0.01")))

    if p.pack_qty is None or p.pack_unit is None:
        return None
    pack_amount = convert(p.pack_qty, p.pack_unit, ing)
    if not pack_amount:
        return None
    # toleranță mică, ca 2 x 500 g să acopere exact 1000 g fără un pachet în plus din cauza rotunjirii
    packs = max(1, math.ceil((needed / pack_amount) - Decimal("0.0001")))
    return Purchase(p, packs, pack_amount * packs, p.price_ron * packs)


def _unit_price(pl: Purchase) -> Decimal:
    """Prețul pe unitatea ingredientului (RON / g, ml sau buc) al produsului din plan."""
    return pl.cost_ron / pl.buy_quantity


def median_purchase(
    needed: Decimal, ing: IngredientUnits, options: list[ProductOption]
) -> Purchase | None:
    """Produs de gamă medie, cumpărat fără risipă.

    1. Gama: se elimină produsele mai ieftine pe kg / l / buc decât mediana (nimeni nu cumpără mereu
       cele mai ieftine paste). La număr par de produse, mediana e cel de deasupra mijlocului, la fel
       ca în planner.ingredient_detail: din 2 produse rămâne cel mai scump.
    2. Pachetul: dintre produsele rămase, varianta cea mai ieftină pentru cantitatea necesară; la
       egalitate, cea cu mai puțin rest. Așa, pentru 200 ml de ulei se ia sticla de 1 l, nu bidonul de 5 l.
    """
    plans = [pl for p in options if (pl := plan_purchase(needed, ing, p)) is not None]
    if not plans:
        return None
    unit_prices = sorted(_unit_price(pl) for pl in plans)
    median = unit_prices[len(unit_prices) // 2]
    in_range = [pl for pl in plans if _unit_price(pl) >= median]
    return min(in_range, key=lambda pl: (pl.cost_ron, pl.buy_quantity))
