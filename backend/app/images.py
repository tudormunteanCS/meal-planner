"""Pozele din planner.image și fișierele lor din static/ (vezi sql/005_recipe_images.sql).

În bază stă referința (path, relativ la STATIC_DIR) și metadatele; fișierul stă pe disc. Comanda de mai jos
verifică că fiecare rând are fișierul lui și că hash-ul, dimensiunile și mărimea se potrivesc:

    uv run python -m app.images            # doar raportează; cod de ieșire 1 dacă ceva nu se potrivește
    uv run python -m app.images --update   # rescrie sha256/width/height/bytes după fișiere (după ce înlocuiești o poză)
"""

from __future__ import annotations

import hashlib
import struct
import sys
from dataclasses import dataclass
from pathlib import Path

STATIC_DIR = Path(__file__).resolve().parents[1] / "static"


@dataclass(frozen=True)
class ImageInfo:
    sha256: str
    width: int
    height: int
    bytes: int


def image_size(data: bytes) -> tuple[int, int]:
    """(lățime, înălțime) pentru JPEG sau PNG, din antet, fără Pillow."""
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return struct.unpack(">II", data[16:24])
    if data[:2] != b"\xff\xd8":
        raise ValueError("nu e JPEG sau PNG")
    i = 2
    while i + 4 <= len(data):
        if data[i] != 0xFF:
            raise ValueError("JPEG invalid")
        marker = data[i + 1]
        if marker == 0xFF:  # octeți de umplutură între segmente
            i += 1
            continue
        length = struct.unpack(">H", data[i + 2 : i + 4])[0]
        # SOF0..SOF15 au dimensiunile; C4 (DHT), C8 (JPG) și CC (DAC) nu sunt SOF
        if 0xC0 <= marker <= 0xCF and marker not in (0xC4, 0xC8, 0xCC):
            height, width = struct.unpack(">HH", data[i + 5 : i + 9])
            return width, height
        i += 2 + length
    raise ValueError("JPEG fără segment SOF")


def image_info(path: Path) -> ImageInfo:
    data = path.read_bytes()
    width, height = image_size(data)
    return ImageInfo(hashlib.sha256(data).hexdigest(), width, height, len(data))


def check(update: bool = False) -> int:
    from .db import create_pool

    problems = 0
    with create_pool() as pool, pool.connection() as conn:
        rows = conn.execute(
            "SELECT id, path, sha256, width, height, bytes FROM planner.image ORDER BY path"
        ).fetchall()
        for r in rows:
            file = STATIC_DIR / r["path"]
            if not file.is_file():
                print(f"LIPSĂ   {r['path']}")
                problems += 1
                continue
            info = image_info(file)
            stored = ImageInfo(r["sha256"], r["width"], r["height"], r["bytes"])
            if info == stored:
                continue
            if update:
                conn.execute(
                    "UPDATE planner.image SET sha256 = %s, width = %s, height = %s, bytes = %s WHERE id = %s",
                    (info.sha256, info.width, info.height, info.bytes, r["id"]),
                )
                print(f"ACTUAL. {r['path']}")
            else:
                print(f"DIFERĂ  {r['path']}: în bază {stored}, pe disc {info}")
                problems += 1
        print(f"{len(rows)} poze verificate, {problems} probleme")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(check(update="--update" in sys.argv[1:]))
