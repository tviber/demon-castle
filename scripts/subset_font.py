#!/usr/bin/env python3
"""Check bundled Chinese font coverage or regenerate compact weights from Noto CJK.

Get the three NotoSansCJKsc-{Regular,Medium,Bold}.otf source files from
https://github.com/notofonts/noto-cjk/tree/Sans2.004/Sans/OTF/SimplifiedChinese
Use: python3 scripts/subset_font.py --source-dir /path/to/Noto-source
Without --source-dir, checks the checked-in subsets (requires fontTools).
"""

from __future__ import annotations

import argparse
import string
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont

PROJECT = Path(__file__).resolve().parents[1] / "godot"
FONTS = PROJECT / "assets/ui/fonts"
WEIGHTS = ("Regular", "Medium", "Bold")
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
    parser.add_argument("--source-dir", type=Path, help="write subsets from unmodified Noto CJK OTFs")
    args = parser.parse_args()
    required = required_characters()
    for weight in WEIGHTS:
        output = FONTS / f"NotoSansSC-{weight}.otf"
        if args.source_dir:
            source = args.source_dir / f"NotoSansCJKsc-{weight}.otf"
            options = subset.Options()
            options.layout_features = ["*"]
            options.name_IDs = ["*"]
            with TTFont(source, recalcTimestamp=False) as font:
                check(font, required, str(source))
                build = subset.Subsetter(options=options)
                build.populate(text=required)
                build.subset(font)
                check(font, required, str(output))
                font.save(output)
        with TTFont(output) as font:
            check(font, required, str(output))
        print(f"{output.name}: {len(required)} required characters, {output.stat().st_size:,} bytes")


if __name__ == "__main__":
    main()
