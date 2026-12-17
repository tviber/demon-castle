#!/usr/bin/env python3
"""Project verified raised scenery from the original map grids onto HD rooms.

With the original JAR: build_room_scenery.py --jar /path/to/original.jar
Without the JAR: build_room_scenery.py --check (validates the packed manifest).
Coordinates refer to the original atlas and 16px grid, never an HD crop in a
particular room. Mask spans encode offset and width as hex nibbles; f is full.
"""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import struct
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "godot/data/room_scenery.json"
DATA = ROOT / "godot/data/rooms_walk.json"
MAPS = ROOT / "godot/assets/maps/fullroom"

# Bottom cell is the ground anchor. Include the actual furniture face only:
# do not project the floor around it, back-wall fixtures or carpet inlays.
# Each row selects a contiguous source-pixel span; repeat identical spans.
PROFILES = {
    "gold-lamp": (3, (31, 39), (
        "00 55 3a 2d 2d 1e 1e 1e 1e 1e 1e 1e 1e 1e 1e 1e",
        "1e 1e 0f 0f 0f 1e 3a 3a 3a 3a 3a 3a 48 56 00 00")),
    "altar-candle": (5, (118, 117), (
        "00 00 00 55 37 2b 2b 1d 1d 1d 1d 1d 1d 2b 1d 1d",
        "1d 1d 1d 1d 0f 0f 0f 1d 39 39 2b 2b 2b 39 49 56")),
    "tower-candelabra": (4, (44, 52), (
        "73 1d 1e 1e 1d 1d 19 1c 1c 1c 2b 71 00 62 3a 45",
        "63 63 63 63 63 63 63 46 2b 2b 2b 2b 2b 3a 47 00")),
    "candlestick": (2, (6,), (
        "63 63 63 63 63 63 63 55 3a 2b 2b 2b 3a 48 56 00",)),
    "red-chair-a": (3, (101,), (
        "00 1a 1a 1a 1a 1a 1b 1b 1a 1a 1a 1a 1a 0c 0c 0c",)),
    "red-chair-b": (3, (102,), (
        "00 5a 5a 5a 5a 5a 4b 4b 5a 5a 5a 5a 4b 4c 4c 4c",)),
    "green-planter": (5, (116,), (
        "48 2b 2b 1e 1e 1e 1e 1e 1e 2b 3a 2b 2b 2b 3a 48",)),
}
# Complete, full-width source cabinet/counter faces (rather than isolated
# tiles) ensure trim, tabletop and lower face share a depth.
for name, atlas, cells in [
    ("bookcase-left", 3, (24, 32, 40)), ("bookcase-right", 3, (25, 33, 41)),
    ("cabinet-left", 3, (16, 48, 56, 64)), ("cabinet-right", 3, (17, 49, 57, 65)),
    ("counter-left", 5, (64, 72)), ("counter-middle", 5, (65, 73)), ("counter-right", 5, (66, 74)),
]:
    PROFILES[name] = (atlas, cells, (" ".join(["f"] * 16),) * len(cells))


def mask_rows(spec):
    for span in spec.split():
        if span == "f":
            yield "ffff"
            continue
        start, width = (int(v, 16) for v in span)
        assert start + width <= 16
        yield f"{((1 << width) - 1) << start:04x}"


def grid(path):
    values = tuple(map(int, re.findall(r"\d+", path.read_text().split("PackedInt32Array(")[1])))
    return values[0], values[1:]


def generate(path, rooms):
    report = {"source_sha256": hashlib.sha256(path.read_bytes()).hexdigest(), "profiles": {}, "rooms": {}}
    for name, (atlas, cells, masks) in PROFILES.items():
        report["profiles"][name] = {"masks": ["".join(mask_rows(spec)) for spec in masks]}
    skipped = []
    with ZipFile(path) as jar:
        files = set(jar.namelist())
        for room, data in sorted(rooms.items()):
            source = f"mapdata/{data['source_map']}.map"
            if source not in files:
                skipped.append(room)
                continue
            raw = jar.read(source)
            width, height, code = struct.unpack(">IIB", raw[:9])
            if (width, height) != (data["width"], data["height"]):
                skipped.append(room)
                continue
            if code != 2:
                raise ValueError(f"{room}: original extra layers need separate art verification (code {code})")
            _, hd = grid(MAPS / (room + ".tres"))
            occupied = set()
            records = []
            for name, (atlas, cells, _) in PROFILES.items():
                if atlas != data["atlas_id"]:
                    continue
                for y in range(height - len(cells) + 1):
                    for x in range(width):
                        if any(raw[9 + (y + dy) * width + x] != cell for dy, cell in enumerate(cells)):
                            continue
                        placed = {(x, y + dy) for dy in range(len(cells))}
                        if placed & occupied:
                            raise ValueError(f"{room}: ambiguous scenery at {(x,y)}")
                        tiles = [hd[(y + dy) * width + x] for dy in range(len(cells))]
                        approved = report["profiles"][name].setdefault("tiles", tiles)
                        if approved != tiles:
                            raise ValueError(f"{room}: ambiguous HD atlas variants for {name}: {approved} and {tiles}")
                        records.append([name, x, y])
                        occupied |= placed
            if records:
                report["rooms"][room] = records
    report["excluded_source_grids"] = skipped
    return report


def validate(doc, rooms, maps=MAPS):
    counts = Counter()
    for room, records in doc["rooms"].items():
        data = rooms[room]
        width, layout = grid(maps / (room + ".tres"))
        assert width == data["width"] and len(layout) == width * data["height"], room
        occupied = set()
        for family, x, y in records:
            atlas, chain, specs = PROFILES[family]
            assert atlas == data["atlas_id"], (room, family)
            profile = doc["profiles"][family]
            assert profile["masks"] == ["".join(mask_rows(spec)) for spec in specs], family
            assert len(profile["tiles"]) == len(chain), family
            for i in range(len(chain)):
                assert 0 <= x < width and 0 <= y + i < data["height"], (room, x, y)
                assert (x, y + i) not in occupied, (room, x, y)
                occupied.add((x, y + i))
                assert layout[(y + i) * width + x] == profile["tiles"][i], (
                    f"{room}: stale HD atlas tile for {family} at {(x, y + i)}")
            counts[family] += 1
    assert counts["gold-lamp"] == 12, counts
    assert ["gold-lamp", 15, 9] in doc["rooms"]["orig-46"]
    print(f"Room scenery: {sum(counts.values())} placements in {len(doc['rooms'])} rooms")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--jar", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if not args.jar and not args.check:
        parser.error("--jar is required to regenerate placements")
    rooms = json.loads(DATA.read_text())["rooms"]
    doc = generate(args.jar, rooms) if args.jar else json.loads(MANIFEST.read_text())
    validate(doc, rooms)
    serialized = json.dumps(doc, separators=(",", ":"), ensure_ascii=False) + "\n"
    if not args.check:
        MANIFEST.write_text(serialized)
    elif args.jar and MANIFEST.read_text() != serialized:
        raise SystemExit("Room scenery manifest is stale")


if __name__ == "__main__":
    main()
