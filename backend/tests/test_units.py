from decimal import Decimal as D

from app.units import IngredientUnits, ProductOption, median_purchase, convert, plan_purchase

ONION = IngredientUnits("g", D(150), None)
OIL = IngredientUnits("ml", None, D("0.92"))
EGGS = IngredientUnits("buc", D(55), None)
CANNED_TOMATOES = IngredientUnits("g", None, D("1.0"))


def product(pid, price, pack_qty=None, pack_unit=None, by_weight=False, ppu=None, per_unit=None):
    return ProductOption(
        product_id=pid, name=f"p{pid}", size_raw=None, category="c", price_ron=D(price),
        pack_qty=None if pack_qty is None else D(pack_qty), pack_unit=pack_unit,
        sold_by_weight=by_weight, price_per_unit=None if ppu is None else D(ppu), per_unit=per_unit,
    )


def test_convert_pieces_to_grams_and_back():
    assert convert(D(2), "buc", ONION) == D(300)
    assert convert(D(300), "g", EGGS) == D(300) / D(55)
    assert convert(D(100), "g", OIL) == D(100) / D("0.92")
    assert convert(D(1), "buc", OIL) is None  # uleiul nu are grams_per_piece


def test_sold_by_weight_costs_only_what_is_needed():
    loose = product(1, "1.59", by_weight=True, ppu="1.59", per_unit="kg")
    pl = plan_purchase(D(450), ONION, loose)
    assert pl.packs is None and pl.cost_ron == D("0.72")


def test_pack_count_rounds_up_but_not_on_exact_multiples():
    pasta = product(1, "2.49", 500, "g", ppu="4.98", per_unit="kg")
    pasta_units = IngredientUnits("g", None, None)
    assert plan_purchase(D(1000), pasta_units, pasta).packs == 2
    assert plan_purchase(D(1001), pasta_units, pasta).packs == 3


def test_small_need_prefers_small_pack_over_cheapest_per_litre():
    bottle = product(1, "8.49", 1000, "ml", ppu="8.49", per_unit="l")
    jerrycan = product(2, "39.99", 5000, "ml", ppu="7.998", per_unit="l")
    best = median_purchase(D(200), OIL, [jerrycan, bottle])
    assert best.product.product_id == 1 and best.packs == 1


def test_canned_goods_sold_in_ml_cover_grams_via_density():
    can = product(1, "3.99", 425, "ml", ppu="9.388", per_unit="l")
    pl = plan_purchase(D(800), CANNED_TOMATOES, can)
    assert pl.packs == 2 and pl.cost_ron == D("7.98")


def test_eggs_by_the_box():
    box10 = product(1, "10.99", 10, "buc", ppu="1.099", per_unit="buc")
    box30 = product(2, "23.99", 30, "buc", ppu="0.7997", per_unit="buc")
    best = median_purchase(D(8), EGGS, [box10, box30])
    assert best.product.product_id == 1 and best.cost_ron == D("10.99")
    # din 2 produse rămâne doar cel de deasupra medianei (cutia de 10), chiar dacă 30 ar fi mai ieftin
    best = median_purchase(D(25), EGGS, [box10, box30])
    assert best.product.product_id == 1 and best.packs == 3


def test_picks_the_middle_brand_not_the_cheapest():
    cheap = product(1, "2.49", 500, "g", ppu="4.98", per_unit="kg")
    middle = product(2, "3.79", 500, "g", ppu="7.58", per_unit="kg")
    premium = product(3, "5.39", 500, "g", ppu="10.78", per_unit="kg")
    pasta_units = IngredientUnits("g", None, None)
    best = median_purchase(D(250), pasta_units, [premium, cheap, middle])
    assert best.product.product_id == 2 and best.cost_ron == D("3.79")


def test_middle_tier_still_avoids_buying_a_huge_pack():
    cheap_jerrycan = product(1, "34.99", 5000, "ml", ppu="6.998", per_unit="l")
    middle_jerrycan = product(2, "44.99", 5000, "ml", ppu="8.998", per_unit="l")
    middle_bottle = product(3, "9.29", 1000, "ml", ppu="9.29", per_unit="l")
    premium_bottle = product(4, "9.99", 1000, "ml", ppu="9.99", per_unit="l")
    best = median_purchase(D(200), OIL, [cheap_jerrycan, middle_jerrycan, middle_bottle, premium_bottle])
    assert best.product.product_id == 3


def test_no_usable_option_returns_none():
    unparsed = product(1, "1.99")
    assert median_purchase(D(1), ONION, [unparsed]) is None
