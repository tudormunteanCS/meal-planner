"""Cazurile reale din preturiZilniceLidl.pdf."""

from decimal import Decimal
from pathlib import Path

import pytest

from lidl_ingest.extract import RawRow
from lidl_ingest.normalize import (
    clean_name,
    normalize_category,
    normalize_row,
    normalize_rows,
    parse_price,
    parse_size,
    summarize,
)

PDF = Path(__file__).resolve().parents[1] / "data" / "lidl" / "preturiZilniceLidl.pdf"
D = Decimal


def row(name, size, category="Legume si Fructe", price="9,99", row_no=1):
    return RawRow(page_no=1, row_no=row_no, name=name, size=size, category=category, price=price)


# ---------------------------------------------------------------- gramaj simplu

@pytest.mark.parametrize(
    "raw, qty, unit, canonical",
    [
        ("500g", D(500), "g", "500g"),
        ("1kg", D(1000), "g", "1000g"),
        ("1,5kg", D(1500), "g", "1500g"),
        ("2,3kg", D(2300), "g", "2300g"),
        ("500-g", D(500), "g", "500g"),
        ("500 g", D(500), "g", "500g"),
        ("1-KG", D(1000), "g", "1000g"),
        ("330-ml", D(330), "ml", "330ml"),
        ("500 ml", D(500), "ml", "500ml"),
        ("0,75L", D(750), "ml", "750ml"),
        ("0,75-L", D(750), "ml", "750ml"),
        ("0,7-l", D(700), "ml", "700ml"),
        ("1,5 L", D(1500), "ml", "1500ml"),
        ("0.5L", D(500), "ml", "500ml"),
        ("1.48L", D(1480), "ml", "1480ml"),
        ("1buc", D(1), "buc", "1buc"),
        ("1buc.", D(1), "buc", "1buc"),
        ("8 buc", D(8), "buc", "8buc"),
        ("60-buc", D(60), "buc", "60buc"),
        ("18-g", D(18), "g", "18g"),
    ],
)
def test_simple_sizes(raw, qty, unit, canonical):
    size = parse_size(raw)
    assert size.status == "ok"
    assert size.pack_qty == qty
    assert size.pack_unit == unit
    assert size.canonical == canonical
    assert not size.sold_by_weight


@pytest.mark.parametrize("raw", ["1 leg.", "1leg."])
def test_bunch_has_label_not_unit(raw):
    size = parse_size(raw)
    assert (size.status, size.pack_qty, size.pack_unit, size.pack_label) == ("ok", 1, None, "leg")


def test_sheets_have_label():
    size = parse_size("100Foi")
    assert (size.status, size.pack_qty, size.pack_unit, size.pack_label) == ("ok", 100, None, "foi")


def test_per_kg_is_sold_by_weight():
    size = parse_size("per kg")
    assert size.status == "by_weight"
    assert size.sold_by_weight
    assert size.pack_qty is None


# -------------------------------------------------------------------- multipack

@pytest.mark.parametrize(
    "raw, count, total, unit, canonical",
    [
        ("6x100g", 6, D(600), "g", "6x100g"),
        ("6x330ml", 6, D(1980), "ml", "6x330ml"),
        ("5x0,2l", 5, D(1000), "ml", "5x200ml"),
        ("14x0.2l", 14, D("2800"), "ml", "14x200ml"),
        ("5x25,6-g", 5, D(128), "g", "5x25.6g"),
        ("6x120-ml", 6, D(720), "ml", "6x120ml"),
        ("60x17,25g", 60, D(1035), "g", "60x17.25g"),
    ],
)
def test_multipack(raw, count, total, unit, canonical):
    size = parse_size(raw)
    assert size.status == "multipack"
    assert size.multipack_count == count
    assert size.pack_qty == total
    assert size.pack_unit == unit
    assert size.canonical == canonical


def test_multipack_sheets():
    size = parse_size("8x200Foi")
    assert (size.status, size.multipack_count, size.pack_qty, size.pack_label) == ("multipack", 8, 1600, "foi")


# ------------------------------------------------------------------------- ATG

def test_drained_weight_goes_to_extra():
    size = parse_size("170g, ATG 85g")
    assert (size.status, size.pack_qty, size.pack_unit) == ("ok", 170, "g")
    assert size.extra == {"atg_g": "85"}


# ------------------------------------------------------------ ambiguu / neparsabil

@pytest.mark.parametrize(
    "raw, variants",
    [
        ("254g,274g", ["254g", "274g"]),
        ("20x1,5g,20x2g", ["20x1.5g", "20x2g"]),
        ("147g.,128g.", ["147g", "128g"]),
        ("800-ml 1,5-l", ["800ml", "1500ml"]),
        ("470ml/480ml", ["470ml", "480ml"]),
        ("276g/40buc.", ["276g", "40buc"]),
        ("75ml,2x75ml", ["75ml", "2x75ml"]),
    ],
)
def test_ambiguous_keeps_variants_and_no_quantity(raw, variants):
    size = parse_size(raw)
    assert size.status == "ambiguous"
    assert size.pack_qty is None
    assert size.extra["size_variants"] == variants


@pytest.mark.parametrize("raw", ["1Set", "1Pereche", "50m", "44-46g", "56/64/80buc", "1buc+2rez.", "14er/16er/20er"])
def test_unparsed(raw):
    size = parse_size(raw)
    assert size.status == "unparsed"
    assert size.pack_qty is None


# ------------------------------------------------------------------------- preț

@pytest.mark.parametrize(
    "raw, expected",
    [("12,99", D("12.99")), ("7,9", D("7.90")), ("3", D("3.00")), ("115,00", D("115.00")), ("0,35", D("0.35"))],
)
def test_price(raw, expected):
    assert parse_price(raw) == expected


@pytest.mark.parametrize("raw", ["", "abc", "12,999", "-1,00"])
def test_bad_price(raw):
    assert parse_price(raw) is None


def test_bad_price_is_a_row_error():
    r = normalize_row(row("Banane", "per kg", price="x"))
    assert r.errors == ["price_unparsable"]
    assert r.price_per_unit is None


# --------------------------------------------------------------- preț pe unitate

@pytest.mark.parametrize(
    "size, price, ppu, per_unit",
    [
        ("per kg", "4,99", D("4.9900"), "kg"),
        ("500g", "9,99", D("19.9800"), "kg"),
        ("0,75L", "39,99", D("53.3200"), "l"),
        ("6x330ml", "32,45", D("16.3889"), "l"),
        ("4buc", "10,49", D("2.6225"), "buc"),
    ],
)
def test_price_per_unit(size, price, ppu, per_unit):
    r = normalize_row(row("Produs", size, price=price))
    assert (r.price_per_unit, r.per_unit) == (ppu, per_unit)


@pytest.mark.parametrize("size", ["254g,274g", "1Set", "1 leg.", "100Foi"])
def test_no_price_per_unit_when_size_is_unsure_or_not_g_ml_buc(size):
    r = normalize_row(row("Produs", size))
    assert (r.price_per_unit, r.per_unit) == (None, None)


# --------------------------------------------------------------------- denumire

@pytest.mark.parametrize(
    "raw, expected",
    [
        ("- Seni Active Classic Large", "Seni Active Classic Large"),
        ("Portocale Plasa 3kg - 4616", "Portocale Plasa 3kg"),
        ("Heineken Bere Blonda(6803121)", "Heineken Bere Blonda"),
        ("Tuborg bere 5% v. 5+1 (6801285)", "Tuborg bere 5% v. 5+1"),
        ("Bellarom Cafea solubila 3 in 1 (10%) 6872", "Bellarom Cafea solubila 3 in 1 (10%) 6872"),
    ],
)
def test_clean_name(raw, expected):
    assert clean_name(raw) == expected


@pytest.mark.parametrize(
    "name, size, expected",
    [
        ("Bio lamai plasa 500g", "500g", "bio lamai plasa"),
        ("Grapefruit 1.5 kg", "1,5kg", "grapefruit"),
        ("Clementine 2,3 kg ladita", "2,3kg", "clementine ladita"),
        ("Mere Ambrosia 4 buc", "4buc", "mere ambrosia"),
        ("Salata romana mini 3 buc.", "3buc", "salata romana mini"),
        ("Limes buc", "1buc", "limes"),
        ("Portocale alveola kg", "per kg", "portocale alveola"),
        ("Portocale Plasa 3kg - 4616", "3kg", "portocale plasa"),
        ("Belbake Drojdie uscata 5x7g", "5x7g", "belbake drojdie uscata"),
        ("Crownfield Baton susan 3 x27g sort.", "3x27g", "crownfield baton susan sort"),
        ("Cămara noastră Ciorba de burta", "400-g", "camara noastra ciorba de burta"),
        ("Marar/ patrunjel XXL", "1buc.", "marar patrunjel xxl"),
        ("- Vin roze sec BIB alc. 10,50% vol.", "3L", "vin roze sec bib alc 10.50% vol"),
        ("Lupilu PM_Scutece Premium marimea 1", "26buc", "lupilu pm scutece premium marimea 1"),
        # gramajul din denumire diferă de coloana Gramaj, deci rămâne
        ("Purio Saci menajeri 60L", "25buc", "purio saci menajeri 60l"),
        ("Tastino Croissante 6buc.", "6x60g", "tastino croissante 6buc"),
    ],
)
def test_name_normalized(name, size, expected):
    assert normalize_row(row(name, size)).name_normalized == expected


def test_category_normalized():
    assert normalize_category("Ulei, unt, margarina") == "ulei, unt, margarina"
    assert normalize_category("  Legume  si Fructe ") == "legume si fructe"


# ------------------------------------------------------------------- bio / cheie

@pytest.mark.parametrize(
    "name, organic",
    [
        ("Bio banane", True),
        ("HIPP Piure BIO mar, para si banana", True),
        ("HIPP Organic Legume cu carne curcan", True),
        ("Floralys Hartie igienica umeda, biodeg.", False),
        ("- Vrabioara manzat (Sirloin Steak)", False),
    ],
)
def test_organic(name, organic):
    assert normalize_row(row(name, "1buc")).is_organic is organic


def test_same_name_and_size_get_variant_numbers():
    rows = normalize_rows([
        row("Solevita Suc de portocale BIO 100%", "1l", "Bauturi", "16,99", 1),
        row("Solevita Suc de portocale bio 100%", "1l", "Bauturi", "12,99", 2),
        row("Solevita Suc de portocale bio 100%", "2l", "Bauturi", "19,99", 3),
    ])
    assert rows[0].product_key == rows[1].product_key != rows[2].product_key
    assert [r.variant_no for r in rows] == [1, 2, 1]


def test_key_depends_on_category():
    a = normalize_row(row("Produs", "100g", "Lactate"))
    b = normalize_row(row("Produs", "100g", "Branzeturi"))
    assert a.product_key != b.product_key


def test_parsed_is_json_friendly():
    import json

    parsed = normalize_row(row("Bio lamai plasa 500g", "500g")).parsed()
    assert json.loads(json.dumps(parsed))["price_ron"] == "9.99"
    assert parsed["pack_qty"] == "500"


# ------------------------------------------------------------- fișierul întreg

@pytest.mark.skipif(not PDF.exists(), reason="PDF-ul local lipsește (data/ e în .gitignore)")
def test_whole_pdf():
    from lidl_ingest.extract import extract

    result = extract(PDF)
    assert (result.pages, result.headers, result.problems) == (35, 35, [])
    assert len(result.rows) == 2576
    summary = summarize(normalize_rows(result.rows))
    assert summary["rows_with_errors"] == 0
    assert summary["size_unusable_pct"] < 6
    assert summary["size_status"] == {"ok": 2277, "by_weight": 136, "multipack": 107, "ambiguous": 44, "unparsed": 12}
    assert summary["keys_with_variants"] == 7
    assert summary["categories"] == 34
