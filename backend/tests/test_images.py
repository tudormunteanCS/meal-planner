import struct

import pytest

from app.images import STATIC_DIR, image_info, image_size


def test_jpeg_size_from_real_photo():
    info = image_info(STATIC_DIR / "recipes" / "sarmale.jpg")
    assert (info.width, info.height) == (960, 720)
    assert len(info.sha256) == 64


def test_png_size():
    header = b"\x89PNG\r\n\x1a\n" + struct.pack(">I", 13) + b"IHDR" + struct.pack(">II", 640, 480)
    assert image_size(header) == (640, 480)


def test_rejects_other_formats():
    with pytest.raises(ValueError):
        image_size(b"GIF89a....")
