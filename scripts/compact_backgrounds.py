"""Bound RGB loss on finished, opaque backgrounds, without changing filtering.

Run after editing background art or rebuilding the fullroom atlas:
    python scripts/compact_backgrounds.py godot/assets/backgrounds/*.webp
    python scripts/compact_backgrounds.py godot/assets/maps/fullroom/atlas.webp
Already quantized images are skipped. Requires Pillow and NumPy.
"""
import argparse
from io import BytesIO
from pathlib import Path

import numpy as np
from PIL import Image


def compact(path: Path) -> None:
    with Image.open(path) as original:
        if original.format != "WEBP" or original.mode != "RGB" or original.is_animated:
            raise ValueError(f"Expected static opaque WebP: {path}")
        rgb = np.asarray(original, dtype=np.int16)
    # Each channel moves by at most three. Keep both black and white exact.
    rounded = np.minimum((rgb + 3) // 6 * 6, 255).astype(np.uint8)
    if np.array_equal(rounded, rgb):
        return
    data = BytesIO()
    Image.fromarray(rounded).save(data, "WEBP", lossless=True, quality=91, method=5)
    with Image.open(data) as result:
        if result.mode != "RGB" or result.size != original.size:
            raise ValueError(f"Geometry or format changed: {path}")
        delta = rgb - np.asarray(result)
        if np.abs(delta).max() > 3:
            raise ValueError(f"Color bound exceeded: {path}")
    old, new = path.stat().st_size, data.getbuffer().nbytes
    if new < old:
        path.write_bytes(data.getvalue())
        psnr = 10 * np.log10(255**2 / np.mean(delta**2))
        print(f"{path}: {old} -> {new} bytes, PSNR {psnr:.2f} dB")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("paths", nargs="+", type=Path)
    for path in parser.parse_args().paths:
        compact(path)
