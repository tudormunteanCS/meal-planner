"""Porțile de calitate: un fișier care pică oricare poartă nu ajunge în catalog."""

from __future__ import annotations

from dataclasses import asdict, dataclass
from datetime import date
from decimal import Decimal

from .extract import ExtractResult
from .normalize import NormalizedRow

MIN_ROWS = 1000              # lista completă are ~2.500 de rânduri; un PDF trunchiat are mult mai puține
VOLUME_TOLERANCE = 0.20      # ±20% rânduri față de ultima publicare
MAX_PRICE = Decimal("1000")  # RON
MAX_UNUSABLE_SIZE_PCT = 6.0  # ambiguous + unparsed
MAX_ERROR_ROWS_PCT = 1.0     # rânduri respinse (preț ilizibil, denumire sau categorie lipsă)


@dataclass(frozen=True)
class PreviousPublish:
    run_id: int
    valid_from: date
    rows_valid: int


@dataclass(frozen=True)
class Gate:
    name: str
    ok: bool
    detail: str


def validate(
    extracted: ExtractResult,
    rows: list[NormalizedRow],
    valid_from: date,
    previous: PreviousPublish | None,
) -> list[Gate]:
    gates: list[Gate] = []
    total = len(rows)
    valid = sum(1 for r in rows if not r.errors)

    ok = extracted.headers == extracted.pages and not extracted.problems
    detail = f"{extracted.headers} antete / {extracted.pages} pagini"
    if extracted.problems:
        detail += f"; {len(extracted.problems)} probleme: {extracted.problems[0]}"
    gates.append(Gate("headers_match_pages", ok, detail))

    gates.append(Gate(
        "min_rows", total >= MIN_ROWS,
        f"{total} rânduri (minim {MIN_ROWS}; un PDF trunchiat are mai puține)",
    ))

    if previous is None:
        gates.append(Gate("volume_vs_last", True, "prima publicare: verificarea de volum se sare"))
    else:
        low = previous.rows_valid * (1 - VOLUME_TOLERANCE)
        high = previous.rows_valid * (1 + VOLUME_TOLERANCE)
        change = (valid - previous.rows_valid) / previous.rows_valid * 100 if previous.rows_valid else 0
        gates.append(Gate(
            "volume_vs_last", low <= valid <= high,
            f"{valid} rânduri valide față de {previous.rows_valid} la rularea #{previous.run_id} ({change:+.1f}%)",
        ))
        gates.append(Gate(
            "valid_from_not_before_last", valid_from >= previous.valid_from,
            f"--valid-from {valid_from} față de ultima publicare {previous.valid_from}",
        ))

    prices = [r.price_ron for r in rows if r.price_ron is not None]
    out_of_range = [p for p in prices if not (0 < p <= MAX_PRICE)]
    gates.append(Gate(
        "price_range", not out_of_range,
        f"{len(out_of_range)} prețuri în afara (0, {MAX_PRICE}] RON"
        + (f"; min {min(prices)}, max {max(prices)}" if prices else ""),
    ))

    errors_pct = 100 * (total - valid) / total if total else 100.0
    gates.append(Gate(
        "error_rows", errors_pct <= MAX_ERROR_ROWS_PCT,
        f"{total - valid} rânduri cu erori ({errors_pct:.2f}%, maxim {MAX_ERROR_ROWS_PCT}%)",
    ))

    unusable = sum(1 for r in rows if r.size_status in ("ambiguous", "unparsed"))
    unusable_pct = 100 * unusable / total if total else 100.0
    gates.append(Gate(
        "size_unusable", unusable_pct < MAX_UNUSABLE_SIZE_PCT,
        f"{unusable} gramaje ambigue sau neparsabile ({unusable_pct:.2f}%, sub {MAX_UNUSABLE_SIZE_PCT}%)",
    ))
    return gates


def passed(gates: list[Gate]) -> bool:
    return all(g.ok for g in gates)


def gates_json(gates: list[Gate]) -> list[dict]:
    return [asdict(g) for g in gates]
