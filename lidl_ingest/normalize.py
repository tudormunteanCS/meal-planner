"""Rând brut -> rând normalizat: denumire, gramaj, preț, preț pe unitate, cheie produs.

Funcțiile de aici nu ating baza de date; se testează pe cazurile reale din PDF
(tests/test_normalize.py).
"""

from __future__ import annotations

import hashlib
import re
import unicodedata
from dataclasses import asdict, dataclass, field
from decimal import ROUND_HALF_UP, Decimal
from typing import Iterable

from .extract import RawRow

# --------------------------------------------------------------------------- text


def strip_accents(text: str) -> str:
    """'Cămara noastră' -> 'Camara noastra' (ș/ş și ț/ţ, cu virgulă sau sedilă, devin s/t)."""
    decomposed = unicodedata.normalize("NFKD", text)
    return "".join(ch for ch in decomposed if not unicodedata.combining(ch))


def normalize_category(name: str) -> str:
    """'Legume si Fructe' -> 'legume si fructe'. Aceeași funcție e oglindită în sql/002_seed.sql."""
    return " ".join(strip_accents(name).lower().split())


_PREFIX = re.compile(r"^-\s+")                  # '- Seni Active Classic Large'
_TRAILING_CODES = (
    re.compile(r"\s+-\s*\d{3,}$"),              # 'Portocale Plasa 3kg - 4616'
    re.compile(r"\s*\(\d{4,}\)$"),              # 'Heineken Bere Blonda(6803121)'
)


def clean_name(raw: str) -> str:
    """Denumirea de afișat: fără prefixul '- ' și fără codul intern de la final; diacriticele rămân."""
    name = _PREFIX.sub("", raw.strip())
    changed = True
    while changed:  # un rând poate avea ambele forme de cod
        changed = False
        for pattern in _TRAILING_CODES:
            new = pattern.sub("", name)
            if new != name:
                name, changed = new, True
    return name.strip()


# ------------------------------------------------------------------------- gramaj

# unitate -> (unitate de bază, factor) ; pentru 'leg' și 'foi' nu există unitate de bază
_UNITS: dict[str, tuple[str | None, Decimal | None]] = {
    "g": ("g", Decimal(1)),
    "gr": ("g", Decimal(1)),
    "kg": ("g", Decimal(1000)),
    "ml": ("ml", Decimal(1)),
    "cl": ("ml", Decimal(10)),
    "l": ("ml", Decimal(1000)),
    "buc": ("buc", Decimal(1)),
    "leg": (None, None),
    "foi": (None, None),
}
_NUM = r"\d+(?:[.,]\d+)?"
_UNIT = r"(?:kg|gr|g|ml|cl|l|buc|leg|foi)"
# '500g', '0,75-L', '1 leg.', '6x100g', '5x25,6-g', '8x200Foi'
_ITEM = rf"(?:(?P<count>\d+)\s*x\s*)?(?P<qty>{_NUM})\s*-?\s*(?P<unit>{_UNIT})\.?"
_ITEM_RE = re.compile(_ITEM)
_ITEM_FULL = re.compile(rf"^{_ITEM}$")
_ATG = re.compile(rf"^(?P<main>.+?),?\s*atg\s*(?P<atg>{_NUM})\s*-?\s*g\.?$")   # '170g, ATG 85g'
_SEPARATORS = re.compile(r"^[\s,/]*$")


@dataclass(frozen=True)
class SizeItem:
    count: int | None      # 6 pentru '6x100g'
    qty: Decimal           # cantitatea pe bucată, în unitatea de bază: 100 (g)
    unit: str | None       # 'g' | 'ml' | 'buc' | None
    label: str | None      # 'leg' | 'foi' când nu există unitate de bază

    @property
    def total(self) -> Decimal:
        return self.qty * (self.count or 1)

    def canonical(self) -> str:
        unit = self.unit or self.label
        qty = _fmt(self.qty)
        return f"{self.count}x{qty}{unit}" if self.count else f"{qty}{unit}"


@dataclass
class Size:
    status: str                         # ok | multipack | by_weight | ambiguous | unparsed
    canonical: str                      # forma folosită în cheie: '500g', '6x100g', 'per kg', ...
    sold_by_weight: bool = False
    pack_qty: Decimal | None = None     # totalul în unitatea de bază (600 pentru 6x100g)
    pack_unit: str | None = None
    pack_label: str | None = None
    multipack_count: int | None = None
    extra: dict = field(default_factory=dict)


def _num(text: str) -> Decimal:
    return Decimal(text.replace(",", "."))


def _fmt(value: Decimal) -> str:
    """Decimal('1500.000') -> '1500', Decimal('25.60') -> '25.6'."""
    text = format(value.normalize(), "f")
    return text


def _item(match: re.Match) -> SizeItem:
    base, factor = _UNITS[match["unit"]]
    count = int(match["count"]) if match["count"] else None
    if base is None:
        return SizeItem(count, _num(match["qty"]), None, match["unit"])
    return SizeItem(count, _num(match["qty"]) * factor, base, None)


def _clean_size(raw: str) -> str:
    return " ".join(raw.lower().split())


def _find_items(text: str) -> list[SizeItem] | None:
    """Toate gramajele dintr-un șir cu mai multe valori, sau None dacă rămâne text nerecunoscut."""
    items, pos = [], 0
    for match in _ITEM_RE.finditer(text):
        if not _SEPARATORS.match(text[pos:match.start()]):
            return None
        items.append(_item(match))
        pos = match.end()
    if not items or not _SEPARATORS.match(text[pos:]):
        return None
    return items


def _from_item(item: SizeItem) -> Size:
    return Size(
        status="multipack" if item.count else "ok",
        canonical=item.canonical(),
        pack_qty=item.total,
        pack_unit=item.unit,
        pack_label=item.label,
        multipack_count=item.count,
    )


def parse_size(raw: str) -> Size:
    text = _clean_size(raw)
    if text == "per kg":
        return Size(status="by_weight", canonical="per kg", sold_by_weight=True)
    if not text:
        return Size(status="unparsed", canonical="")

    extra: dict = {}
    atg = _ATG.match(text)
    if atg:  # greutatea scursă la conserve: păstrăm gramajul net, ATG merge în extra
        text = atg["main"].strip(" ,")
        extra["atg_g"] = _fmt(_num(atg["atg"]))

    full = _ITEM_FULL.match(text)
    if full:
        size = _from_item(_item(full))
        size.extra.update(extra)
        return size

    items = _find_items(text)
    if items:
        unique = list(dict.fromkeys(items))
        if len(unique) == 1:
            size = _from_item(unique[0])
            size.extra.update(extra)
            return size
        # 'sort.' cu gramaje diferite ('254g,274g', '20x1.5g,20x4g'): nu alegem unul la întâmplare
        extra["size_variants"] = [i.canonical() for i in unique]
        return Size(status="ambiguous", canonical=",".join(extra["size_variants"]), extra=extra)

    # '1Set', '1Pereche', '50m', '44-46g', '56/64/80buc', '1buc+2rez.'
    return Size(status="unparsed", canonical=text, extra=extra)


# --------------------------------------------------------------------------- preț

_PRICE = re.compile(r"^\d{1,5}(?:[.,]\d{1,2})?$")
_CENT = Decimal("0.01")
_PER_UNIT_Q = Decimal("0.0001")


def parse_price(raw: str) -> Decimal | None:
    """'12,99' -> Decimal('12.99'); '7,9' -> Decimal('7.90'); '3' -> Decimal('3.00')."""
    text = raw.strip()
    if not _PRICE.match(text):
        return None
    return _num(text).quantize(_CENT)


def price_per_unit(price: Decimal, size: Size) -> tuple[Decimal | None, str | None]:
    """RON/kg, RON/l sau RON/buc, doar când gramajul e sigur."""
    if size.sold_by_weight:
        return price.quantize(_PER_UNIT_Q, ROUND_HALF_UP), "kg"
    if size.status not in ("ok", "multipack") or not size.pack_qty or size.pack_unit is None:
        return None, None
    if size.pack_unit == "g":
        return (price * 1000 / size.pack_qty).quantize(_PER_UNIT_Q, ROUND_HALF_UP), "kg"
    if size.pack_unit == "ml":
        return (price * 1000 / size.pack_qty).quantize(_PER_UNIT_Q, ROUND_HALF_UP), "l"
    return (price / size.pack_qty).quantize(_PER_UNIT_Q, ROUND_HALF_UP), "buc"


# ---------------------------------------------------------------- denumire pentru cheie

_NAME_SIZE = re.compile(rf"(?<![\w.,]){_ITEM}(?!\w)")
_TRAILING_UNIT = re.compile(r"\s+(?:per\s+)?(?:kg|buc)\.?$")
_DECIMAL_SEP = re.compile(r"(?<=\d)[.,](?=\d)")
_NON_WORD = re.compile(r"[^\w%.]+")
_LONE_DOT = re.compile(r"(?<!\d)\.|\.(?!\d)")       # păstrează doar punctul zecimal
_ORGANIC = re.compile(r"\b(?:bio|organic)\b")


def normalize_name(name: str, size: Size) -> str:
    """'Bio lamai plasa 500g' + 500g -> 'bio lamai plasa'.

    Se scoate din denumire doar gramajul care coincide cu coloana Gramaj (inclusiv
    bucățile unui multipack), ca '60L' din 'Purio Saci menajeri 60L' (gramaj 25buc) să rămână.
    """
    text = strip_accents(name).lower()
    sizes = {size.canonical}
    for variant in size.extra.get("size_variants", []):
        sizes.add(variant)
    if size.multipack_count and size.pack_qty:
        per_piece = size.pack_qty / size.multipack_count
        sizes.add(f"{_fmt(per_piece)}{size.pack_unit or size.pack_label}")

    def drop_if_same(match: re.Match) -> str:
        return " " if _item(match).canonical() in sizes else match.group(0)

    text = _NAME_SIZE.sub(drop_if_same, text)
    text = _TRAILING_UNIT.sub("", text.strip())     # 'Limes buc', 'Mere Golden kg'
    text = _DECIMAL_SEP.sub(".", text)              # '10,50%' -> '10.50%'
    text = _NON_WORD.sub(" ", text).replace("_", " ")
    text = _LONE_DOT.sub(" ", text)
    return " ".join(text.split())


def product_key(name_normalized: str, size_canonical: str, category_normalized: str) -> str:
    payload = f"{name_normalized}|{size_canonical}|{category_normalized}"
    return hashlib.sha1(payload.encode("utf-8")).hexdigest()


# -------------------------------------------------------------------------- rând


@dataclass
class NormalizedRow:
    page_no: int
    row_no: int
    name_raw: str
    size_raw: str
    category_raw: str
    price_raw: str
    name_clean: str
    name_normalized: str
    category_normalized: str
    size_status: str
    size_canonical: str
    sold_by_weight: bool
    pack_qty: Decimal | None
    pack_unit: str | None
    pack_label: str | None
    multipack_count: int | None
    price_ron: Decimal | None
    price_per_unit: Decimal | None
    per_unit: str | None
    is_organic: bool
    product_key: str
    variant_no: int = 1
    extra: dict = field(default_factory=dict)
    errors: list[str] = field(default_factory=list)

    def parsed(self) -> dict:
        """Ce se salvează în ingest.staging_row.parsed (Decimal ca text, ca să nu pierdem precizie)."""
        data = asdict(self)
        for key in ("page_no", "row_no", "name_raw", "size_raw", "category_raw", "price_raw", "errors"):
            data.pop(key)
        for key, value in data.items():
            if isinstance(value, Decimal):
                data[key] = format(value, "f")
        return data


def normalize_row(raw: RawRow) -> NormalizedRow:
    errors: list[str] = []
    name = clean_name(raw.name)
    if not name:
        errors.append("name_empty")
    category = normalize_category(raw.category)
    if not category:
        errors.append("category_empty")

    size = parse_size(raw.size)
    price = parse_price(raw.price)
    if price is None:
        errors.append("price_unparsable")
        ppu, per_unit = None, None
    else:
        ppu, per_unit = price_per_unit(price, size)

    name_norm = normalize_name(name, size)
    return NormalizedRow(
        page_no=raw.page_no,
        row_no=raw.row_no,
        name_raw=raw.name,
        size_raw=raw.size,
        category_raw=raw.category,
        price_raw=raw.price,
        name_clean=name,
        name_normalized=name_norm,
        category_normalized=category,
        size_status=size.status,
        size_canonical=size.canonical,
        sold_by_weight=size.sold_by_weight,
        pack_qty=size.pack_qty,
        pack_unit=size.pack_unit,
        pack_label=size.pack_label,
        multipack_count=size.multipack_count,
        price_ron=price,
        price_per_unit=ppu,
        per_unit=per_unit,
        is_organic=bool(_ORGANIC.search(name_norm)),
        product_key=product_key(name_norm, size.canonical, category),
        extra=size.extra,
        errors=errors,
    )


def normalize_rows(rows: Iterable[RawRow]) -> list[NormalizedRow]:
    """Normalizează și numerotează variantele: a doua apariție a aceleiași chei primește variant_no 2."""
    result: list[NormalizedRow] = []
    seen: dict[str, int] = {}
    for raw in rows:
        row = normalize_row(raw)
        seen[row.product_key] = seen.get(row.product_key, 0) + 1
        row.variant_no = seen[row.product_key]
        result.append(row)
    return result


# ------------------------------------------------------------------------- raport


def summarize(rows: list[NormalizedRow]) -> dict:
    by_status: dict[str, int] = {}
    for row in rows:
        by_status[row.size_status] = by_status.get(row.size_status, 0) + 1
    prices = [r.price_ron for r in rows if r.price_ron is not None]
    total = len(rows) or 1
    unusable = by_status.get("ambiguous", 0) + by_status.get("unparsed", 0)
    return {
        "rows": len(rows),
        "size_status": by_status,
        "size_unusable_pct": round(100 * unusable / total, 2),
        "rows_with_errors": sum(1 for r in rows if r.errors),
        "organic": sum(1 for r in rows if r.is_organic),
        "keys_with_variants": len({r.product_key for r in rows if r.variant_no > 1}),
        "price_min": format(min(prices), "f") if prices else None,
        "price_max": format(max(prices), "f") if prices else None,
        "categories": len({r.category_normalized for r in rows if r.category_normalized}),
    }
