#!/usr/bin/env python3
"""Check or regenerate the single variable-weight Chinese font.

Source: notofonts/noto-cjk Sans2.004, Sans/Variable/OTF/Subset/NotoSansSC-VF.otf.
Use: python3 scripts/subset_font.py --source /path/to/NotoSansSC-VF.otf
Without --source, verifies the checked-in font (requires fontTools).
"""

from __future__ import annotations

import argparse
import string
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

PROJECT = Path(__file__).resolve().parents[1] / "godot"
FONTS = PROJECT / "assets/ui/fonts"
OUTPUT = FONTS / "NotoSansSC-Game.otf"
EXTRA = string.printable + "，。！？、；：“”‘’（）【】《》—…·×−▶◀◆•°"


def required_characters() -> str:
    paths = [PROJECT / "project.godot"]
    for pattern in ("data/*.json", "scripts/**/*.gd", "scenes/**/*.tscn", "themes/*.tres"):
        paths.extend(PROJECT.glob(pattern))
    chars = set(EXTRA)
    for path in paths:
        chars.update(path.read_text(encoding="utf-8"))
    return "".join(sorted(c for c in chars if c.isprintable()))


def check(font: TTFont, required: str, label: str) -> None:
    missing = set(map(ord, required)) - font.getBestCmap().keys()
    if missing:
        raise SystemExit(f"{label}: missing glyphs {''.join(map(chr, sorted(missing)))}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, help="write the subset from the upstream variable OTF")
    args = parser.parse_args()
    required = required_characters()
    if args.source:
        options = subset.Options()
        options.layout_features = ["*"]
        options.name_IDs = ["*"]
        with TTFont(args.source, recalcTimestamp=False) as font:
            check(font, required, str(args.source))
            build = subset.Subsetter(options=options)
            build.populate(text=required)
            build.subset(font)
            instantiateVariableFont(font, {"wght": (400, 400, 700)}, inplace=True, updateFontNames=True)
            font.save(OUTPUT)
    with TTFont(OUTPUT) as font:
        check(font, required, str(OUTPUT))
        ranges = {axis.axisTag: (axis.minValue, axis.defaultValue, axis.maxValue) for axis in font["fvar"].axes}
        if ranges != {"wght": (400.0, 400.0, 700.0)}:
            raise SystemExit(f"Unexpected variable weights: {ranges}")
    print(f"{OUTPUT.name}: {len(required)} required characters, {OUTPUT.stat().st_size:,} bytes")


if __name__ == "__main__":
    main()
