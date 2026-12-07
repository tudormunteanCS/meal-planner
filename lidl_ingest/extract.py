"""PDF -> rânduri brute (denumire, gramaj, categorie, preț, pagină).

Fiecare pagină din lista Lidl are un singur tabel cu 4 coloane și rândul de antet
„Denumire comerciala | Gramaj | Categorie | Pret vanzare”. Rândurile complet goale
(apar la finalul ultimei pagini) sunt sărite și numărate separat.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path

import pdfplumber

HEADER = ("Denumire comerciala", "Gramaj", "Categorie", "Pret vanzare")


@dataclass(frozen=True)
class RawRow:
    page_no: int
    row_no: int  # 1..N, în ordinea din PDF, peste toate paginile
    name: str
    size: str
    category: str
    price: str


@dataclass
class ExtractResult:
    rows: list[RawRow]
    pages: int
    headers: int
    empty_rows: int
    problems: list[str] = field(default_factory=list)  # rânduri cu alt număr de coloane etc.

    def stats(self) -> dict:
        return {
            "pages": self.pages,
            "headers": self.headers,
            "rows": len(self.rows),
            "empty_rows_skipped": self.empty_rows,
            "problems": self.problems,
        }


def _cell(value: str | None) -> str:
    # pdfplumber întoarce None pentru celule goale și poate păstra '\n' în celule înalte
    return " ".join((value or "").split())


def extract(path: str | Path) -> ExtractResult:
    rows: list[RawRow] = []
    headers = 0
    empty = 0
    problems: list[str] = []

    with pdfplumber.open(str(path)) as pdf:
        pages = len(pdf.pages)
        for page_no, page in enumerate(pdf.pages, start=1):
            tables = page.extract_tables()
            if len(tables) != 1:
                problems.append(f"pagina {page_no}: {len(tables)} tabele în loc de 1")
            for table in tables:
                for cells in table:
                    values = tuple(_cell(c) for c in cells)
                    if values == HEADER:
                        headers += 1
                        continue
                    if not any(values):
                        empty += 1
                        continue
                    if len(values) != 4:
                        problems.append(f"pagina {page_no}: rând cu {len(values)} coloane: {values!r}")
                        continue
                    name, size, category, price = values
                    rows.append(RawRow(page_no, len(rows) + 1, name, size, category, price))

    return ExtractResult(rows=rows, pages=pages, headers=headers, empty_rows=empty, problems=problems)
