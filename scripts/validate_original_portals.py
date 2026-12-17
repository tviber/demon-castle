#!/usr/bin/env python3
"""Cross-check traced walking doors against the original scene dump, not room copies."""

from __future__ import annotations

import json
from pathlib import Path

from scene_snapshot import SCENE_SNAPSHOT, read_snapshot
from typing import Any

from normalize_room_portals import authored_span, distance, main_floor, tile_of, trigger_tiles, reachable_tiles, TOWER_LANDINGS

ROOT = Path(__file__).resolve().parents[1]
SNAPSHOT = SCENE_SNAPSHOT

# These used to be absent or routed to the wrong map in the remake. Treat a
# removed binding as an error, not as a reduction in the sample denominator.
REQUIRED_REFS = {
    6: ("hotspot:1:0",),
    7: ("hotspot:1:5",),
    8: ("hotspot:2:0", "hotspot:3:0", "hotspot:4:0", "hotspot:5:1",
        "hotspot:5:5", "hotspot:5:8"),
    9: ("hotspot:1:0", "hotspot:2:0", "hotspot:3:0"),
    10: ("hotspot:3:0",),
    11: ("hotspot:0:0",),
    12: ("hotspot:0:0",),
    13: ("hotspot:0:0",),
    14: ("hotspot:0:0",),
    15: ("hotspot:0:0",),
    16: ("hotspot:0:0", "hotspot:1:0"),
    17: ("hotspot:0:0",),
    22: ("hotspot:1:0",),
    23: ("hotspot:0:0",),
    24: ("hotspot:1:0",),
    25: ("hotspot:0:0",),
    28: ("hotspot:1:0", "hotspot:2:0"),
    29: ("hotspot:0:0",),
    30: ("hotspot:0:0", "hotspot:1:0"),
    31: ("hotspot:0:0",),
    32: ("hotspot:0:0",),
    42: ("hotspot:1:0", "hotspot:8:0", "hotspot:9:0"),
    43: ("hotspot:0:0", "hotspot:1:0"),
    44: ("hotspot:0:0", "hotspot:2:0"),
    52: ("hotspot:1:0",),
    53: ("hotspot:0:0",),
    66: ("hotspot:3:0",),
    76: ("hotspot:1:0",),
    77: ("hotspot:0:0",),
    101: ("hotspot:0:0",),
    104: ("hotspot:0:0",),
    106: ("hotspot:0:0",),
    108: ("hotspot:0:0", "hotspot:1:0"),
    109: ("hotspot:0:0", "hotspot:1:0"),
    110: ("hotspot:0:0", "hotspot:1:0", "hotspot:2:0"),
    111: ("hotspot:0:0", "hotspot:1:0", "hotspot:2:0", "hotspot:3:0", "hotspot:4:0"),
    112: ("hotspot:0:0", "hotspot:1:0"),
    113: ("hotspot:0:0",),
    114: ("hotspot:0:0",),
    115: ("hotspot:0:0",),
}

# These are not automatic walking exits. Do not manufacture return doors.
SCRIPTED_REFS = {
    (29, "sprite:0:4"): "选择传送至炼金室",
    (31, "sprite:2:20"): "救援完成后前往忆之小屋",
    (31, "sprite:5:16"): "服务选项选择传送",
    (32, "sprite:2:17"): "服务选项选择传送",
    (51, "sprite:16:2"): "恶魔天使的独立战斗，不是迷宫的地板出口",
    (53, "sprite:2:17"): "绿精灵传送至忆之小屋，北门返回地下墓穴一层",
}

# Exact deviations where the threshold is culled by the current artwork/mask.
# A future remaster of those two maps should fix the real art and remove this.
PROJECTED_THRESHOLDS = {
    (10, "hotspot:5:0"): ((39, 11), "东廊末端可走格止于第 39 列，原热点在第 47 列"),
    (25, "hotspot:1:0"): ((18, 7), "北壁原热点被遮挡，入口落在藏书馆北侧可达格"),
}


def tower_errors(rooms):
    # Follow stairs, not the room graph: different landings on one floor
    # need not be connected. A stair ends a walk, so never cross its tile.
    pending = [("orig-32", (8, 16))]
    seen = set()
    for key, start in pending:
        if key not in rooms or start is None or (key, start) in seen:
            continue
        room = rooms[key]
        area = reachable_tiles(room, start, trigger_tiles(room))
        seen.update((key, tile) for tile in area)
        for door in room["exits"]:
            if door.get("originalTargetScene") in range(32, 39) and tile_of(door.get("spawn_tile")) in area:
                pending.append((door.get("room"), tile_of(door.get("arrival_tile"))))
    chests = json.loads((ROOT / "godot/data/original_chests.json").read_text())["rooms"]
    for key, landings in TOWER_LANDINGS.items():
        for chest in chests[key]:
            x, y = chest["tile"]
            if not any((key, p) in seen for p in ((x+1, y), (x-1, y), (x, y+1), (x, y-1))):
                yield f"{key}: chest {x},{y} unreachable from the tower entrance"
        for tile in landings:
            if (key, tile) not in seen:
                yield f"{key}: branch landing {tile} unreachable from the tower entrance"


def validate_source_portals(
    rooms: dict[str, Any],
    snapshot: Path = SNAPSHOT,
) -> tuple[list[str], dict[str, int]]:
    source = read_snapshot(snapshot)
    by_scene = {scene["scene"]: scene for scene in source["scenes"]}
    refs = {
        (scene_id, command["command_ref"]): command
        for scene_id, scene in by_scene.items()
        for command in scene.get("transitions", [])
    }
    scene_rooms = {
        scene: room_id
        for room_id, room in rooms.items()
        for scene in room.get("source_scenes", [])
    }
    floors = {room_id: main_floor(room) for room_id, room in rooms.items()}
    trigger_cells = {room_id: trigger_tiles(room) for room_id, room in rooms.items()}
    problems: list[str] = list(tower_errors(rooms))
    checked: set[tuple[int, str]] = set()
    exact_tiles: dict[tuple[int, str], set[tuple[int, int]]] = {}
    for room_id, room in rooms.items():
        for doorway in room["exits"]:
            tile = tile_of(doorway.get("tile"))
            for link in (doorway, *doorway.get("originalRoutes", [])):
                ref = link.get("originalCommand")
                if not ref:
                    continue
                scene_id = link.get("originalSourceScene")
                source_key = (scene_id, ref)
                original = refs.get(source_key)
                if original is None:
                    problems.append(f"{room_id}: source transition {source_key} does not exist")
                    continue
                checked.add(source_key)
                target = link.get("room")
                target_scene = original["target_scene"]
                if scene_rooms.get(scene_id) != room_id or scene_rooms.get(target_scene) != target:
                    problems.append(f"{room_id}: {source_key} does not walk to {target!r} in snapshot")
                if link.get("originalTargetScene") != target_scene:
                    problems.append(f"{room_id}: {source_key} target scene must be {target_scene}")
                if link.get("guards", []) != original.get("guards", []):
                    problems.append(f"{room_id}: {source_key} guard order differs from snapshot")
                hotspot = original["source"]
                coords = [tuple(coord) for coord in hotspot.get("coords") or []]
                if hotspot["kind"] != "hotspot" or not coords:
                    problems.append(f"{room_id}: {source_key} is scripted, not a floor hotspot")
                    continue
                if source_key in PROJECTED_THRESHOLDS:
                    expected, _ = PROJECTED_THRESHOLDS[source_key]
                    if tile != expected:
                        problems.append(f"{room_id}: {source_key} moved from documented projection {expected}")
                elif tile is None or min(distance(tile, original_tile) for original_tile in coords) > 1:
                    problems.append(f"{room_id}: {source_key} door {tile} is not at original threshold {coords}")
                arrival = tile_of(link.get("arrival_tile"))
                exact_time_maze = 108 <= scene_id <= 115 or source_key == (42, "hotspot:9:0")
                exact_tower = 32 <= scene_id <= 38 and 32 <= target_scene <= 38
                if exact_time_maze or exact_tower or authored_span(doorway, by_scene, floors[room_id]):
                    tiles = [tile, *(tile_of(coord) for coord in doorway.get("tiles", []))]
                    exact_tiles.setdefault(source_key, set()).update(coord for coord in tiles if coord is not None)
                if exact_time_maze or exact_tower or "arrivalFacing" in link:
                    original_facing = ("north", "east", "south", "west")[original["mode"]]
                    if arrival != (original["x"], original["y"]) or link.get("arrivalFacing") != original_facing:
                        problems.append(f"{room_id}: {source_key} exact landing/facing differs from snapshot")
                # Returning to the source threshold is safe: only stepping
                # onto a tile (not landing from a transition) dispatches it.
                source_time_return = source_key == (108, "hotspot:0:0") and arrival == (26, 16)
                if target not in floors or arrival not in floors[target] or (
                    arrival in trigger_cells[target] and not source_time_return
                ):
                    problems.append(f"{room_id}: {source_key} arrival {arrival} is not a safe interior tile")
    for key, tiles in exact_tiles.items():
        if tiles != {tuple(coord) for coord in refs[key]["source"]["coords"]}:
            problems.append(f"source transition {key} changed its original set of trigger tiles: {sorted(tiles)}")
    required = {(scene, ref) for scene, commands in REQUIRED_REFS.items() for ref in commands}
    required.update(
        (scene_id, ref)
        for (scene_id, ref), command in refs.items()
        if ((32 <= scene_id <= 38 and 32 <= command["target_scene"] <= 38) or 60 <= scene_id <= 91 or (scene_id, ref) in {(40, "hotspot:2:0"), (92, "hotspot:0:0")})
        and command["source"]["kind"] == "hotspot"
    )
    for source_key in sorted(required - checked):
        problems.append(f"required original walk portal missing: {source_key}")
    for source_key, reason in SCRIPTED_REFS.items():
        original = refs.get(source_key)
        if original is None or original["source"]["kind"] not in ("entry", "sprite"):
            problems.append(f"scripted exception {source_key} ({reason}) has changed in the source")
        if source_key in checked:
            problems.append(f"scripted exception {source_key} ({reason}) became a walking door")
    return problems, {
        "traced": len(checked),
        "snapshot": len(refs),
        "required": len(required),
        "scripted": len(SCRIPTED_REFS),
        "projections": len(PROJECTED_THRESHOLDS),
    }


if __name__ == "__main__":
    rooms = json.loads((ROOT / "godot" / "data" / "rooms_walk.json").read_text())["rooms"]
    errors, counts = validate_source_portals(rooms)
    for error in errors:
        print(error)
    print("ORIGINAL PORTALS " + ("FAILED" if errors else "OK"), counts)
    raise SystemExit(bool(errors))
