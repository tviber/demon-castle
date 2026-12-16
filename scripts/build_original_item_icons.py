"""Verify or regenerate item icon IDs from the original item records.

The single atlas was taken unchanged from other/20.png. No JAR is bundled.
Use --jar PATH to verify the source bytes for that art.
"""
import argparse
import hashlib
import json
from pathlib import Path
from zipfile import ZipFile

from scene_snapshot import read_snapshot

ROOT = Path(__file__).resolve().parents[1]
ITEMS = ROOT / "godot/assets/ui/items"
ATLAS_SHA256 = "2bf223063d34be410afb96c69d2cf6c4d5accb194b2f20f325b87ff256301383"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true")
    parser.add_argument("--jar", type=Path)
    args = parser.parse_args()

    art = (ITEMS / "original.png").read_bytes()
    if hashlib.sha256(art).hexdigest() != ATLAS_SHA256:
        raise SystemExit("The checked-in item atlas must be byte-identical to original other/20.png")
    if args.jar:
        with ZipFile(args.jar) as jar:
            if art != jar.read("other/20.png"):
                raise SystemExit("The supplied JAR has a different item atlas")

    source = read_snapshot()["tables"]["items"]
    game = json.loads((ROOT / "godot/data/game_data.json").read_text())
    icons = {}
    for key, entry in (game["items"] | game["equipment"]).items():
        record = source.get(str(entry["originalItemId"]), {})
        properties = record.get("properties", [])
        if not properties or not 0 <= properties[0] <= 83:
            raise SystemExit(f"{key}: no colored cell in original item {entry['originalItemId']}")
        icons[key] = properties[0]
    out = ITEMS / "manifest.json"
    expected = json.dumps(icons, ensure_ascii=False, indent=2, sort_keys=True) + "\n"
    if args.write:
        out.write_text(expected)
    elif out.read_text() != expected:
        raise SystemExit("Item icon mappings changed; regenerate with --write")
    print(f"ORIGINAL_ITEM_ICONS_OK {len(icons)} items/equipment, {len(set(icons.values()))} distinct cells")


if __name__ == "__main__":
    main()
