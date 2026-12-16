"""Verify every original say/choose portrait field against the remake's face table."""
from collections import Counter
from pathlib import Path
import argparse
import json
import re
from zipfile import ZipFile

from scene_snapshot import read_snapshot

ROOT = Path(__file__).resolve().parents[1]


# Scene 31 is part of the rescue cutscene; 113–115 are owned by the time-gate route.
DIALOGUE_HOTSPOTS = {7: 1, 32: 3, 42: 7}
HOTSPOT_DATA = ROOT / "godot/data/original_dialogue_hotspots.json"


def hotspot_data(scenes):
    result = {}
    for scene in scenes:
        scene_id = scene["scene"]
        if scene_id not in DIALOGUE_HOTSPOTS:
            continue
        source = DIALOGUE_HOTSPOTS[scene_id]
        hotspot = next(h for h in scene["hotspots"] if h["index"] == source)
        commands = hotspot["commands"]
        result[str(scene_id)] = {
            "ref": hotspot["source_ref"], "tiles": hotspot["coords"],
            "blocks_step": any(c["op"] == "backward" for c in commands),
            "commands": [{"op": c["op"], "args": c["args"][1:], "guards": c["guards"]}
                         for c in commands if c["op"] in {"say", "pcenter", "scenter", "trigger"}],
        }
    return json.dumps(result, ensure_ascii=False, indent=2) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--occurrences", action="store_true")
    parser.add_argument("--write-hotspots", action="store_true")
    parser.add_argument("--jar", type=Path, help="verify local original Java ME face resources")
    args = parser.parse_args()
    mapper = (ROOT / "godot/scripts/exploration/dialogue_portraits.gd").read_text()
    faces = dict((int(n), name) for n, name in re.findall(
        r'(\d+): "([\w-]+)"', mapper.split("const ORIGINAL_FACES :=", 1)[1].split("}", 1)[0]))
    keys = {"dialogue", "choice"}
    count = Counter()
    scenes = read_snapshot()["scenes"]
    hotspots = hotspot_data(scenes)
    if args.write_hotspots:
        HOTSPOT_DATA.write_text(hotspots)
    elif HOTSPOT_DATA.read_text() != hotspots:
        raise SystemExit("Source dialogue hotspots changed; regenerate with --write-hotspots")
    for scene in scenes:
        for kind in sorted(keys):
            for line in scene["actions"].get(kind, []):
                face = line["portrait"]
                if args.occurrences:
                    print(scene["scene"], line["command_ref"], face, faces.get(face, "-"),
                          line.get("text", line.get("prompt", "")), sep="\t")
                count[face] += 1
    source_sighting = next(s for s in scenes if s["scene"] == 54)["hotspots"][2]["commands"]
    kept = [c["args"][2:] for c in source_sighting if c["op"] == "say"]
    stage = json.loads((ROOT / "godot/data/game_data.json").read_text())["story"]["cutscenes"]["william-sighting"]
    actual = [(line["portrait"], line["text"]) for line in stage["lines"] if not line.get("beat")]
    expected_sighting = [(faces[int(face)], text.removeprefix("(海伦：)")) for face, text in kept]
    if actual != expected_sighting:
        raise SystemExit("Scene 54 staging must preserve all five original portrait lines")
    if set(faces) != (set(count) - {0}):
        raise SystemExit(f"Unsupported or extraneous face IDs: {set(faces) ^ (set(count) - {0})}")
    if args.jar:
        with ZipFile(args.jar) as jar:
            art_ids = {int(n.group(1)) for path in jar.namelist() if (n := re.fullmatch(r"face/(\d+)\.png", path))}
        if art_ids != set(faces) | {21, 22, 23, 24, 25, 26}:
            raise SystemExit(f"Unexpected source face resources: {sorted(art_ids)}")
    for name in faces.values():
        if not (ROOT / f"godot/assets/characters/{name}/portrait.png").is_file():
            raise SystemExit(f"Missing remastered dialogue face: {name}")
    print("ORIGINAL_DIALOGUE_FACES_OK", dict(sorted(count.items())))


if __name__ == "__main__":
    main()
