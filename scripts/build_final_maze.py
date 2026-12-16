#!/usr/bin/env python3
"""Project original final-maze map mutations and walk-on transitions."""
from __future__ import annotations

import argparse
import json
from collections import defaultdict

from normalize_room_portals import ROOM_PATH, STEP_VECTORS, main_floor, tile_of
from scene_snapshot import SCENE_SNAPSHOT, read_snapshot

# Matches g.java's sprite direction and the original tile IDs in maps 60–62
# to their existing equivalents in the shared re-rendered atlas.
FACING = ("north", "east", "south", "west")
ATLAS_TILES = {16: 442, 18: 0, 20: 451, 29: 454, 30: 456, 34: 502}
# Source activation direction differs from destination facing at a few exits.
WEST, EAST, NORTH, SOUTH = "west", "east", "north", "south"
EDGE_DIRECTIONS = {(0, 10): WEST, (0, 15): WEST, (18, 10): EAST,
                   (18, 15): EAST, (9, 4): NORTH, (9, 17): SOUTH,
                   (32, 17): EAST, (16, 4): NORTH}
BINDINGS = {40: ("hotspot:2:0",), 92: ("hotspot:0:0",)}
SCENES = range(60, 92)
GEOMETRY_PATH = ROOM_PATH.with_name("final_maze_geometry.json")


def in_scope(scene, ref):
    return scene in SCENES or ref in BINDINGS.get(scene, ())


def maze_walls(source, patterns):
    edges = defaultdict(dict)
    for entry in source["entry_commands"]:
        if entry["op"] != "map":
            continue
        assert not entry.get("guards")
        _, layer, x, y, value = entry["args"]
        x, y, value = int(x), int(y), int(value)
        edge = WEST if x < 2 else EAST if x > 16 else NORTH if y < 5 else SOUTH
        cells = edges[edge]
        if layer == "0":
            cells.setdefault((x, y), [0, False])[0] = ATLAS_TILES[value]
        elif layer == "2":
            # A value of 8 marks an impassable original map cell.
            assert value == 8
            cells.setdefault((x, y), [0, False])[1] = True
        else:
            raise ValueError(f"unhandled final maze layer {layer}")
    for edge, cells in edges.items():
        pattern = [[x, y, atlas, blocked] for (x, y), (atlas, blocked) in sorted(cells.items())]
        assert patterns.setdefault(edge, pattern) == pattern
    return sorted(edges)


def apply_final_maze(data, snapshot):
    rooms = data["rooms"]
    scene_rooms = {n: k for k, room in rooms.items() for n in room.get("source_scenes", [])}
    scenes = {r["scene"]: r for r in snapshot["scenes"]}
    grouped = defaultdict(lambda: defaultdict(list))
    geometry = {"patterns": {}, "scenes": {}}
    for n in (40, *SCENES, 92):
        source = scenes[n]
        room_id = scene_rooms[n]
        if source["map"] in (60, 61, 62):
            geometry["scenes"][str(n)] = maze_walls(source, geometry["patterns"])
        for route in source["transitions"]:
            if not in_scope(n, route["command_ref"]):
                continue
            assert route["source"]["kind"] == "hotspot"
            coordinates = tuple(map(tuple, route["source"]["coords"]))
            direction = NORTH if n == 40 else SOUTH if n == 92 else EDGE_DIRECTIONS[coordinates[0]]
            target_scene = route["target_scene"]
            target = scene_rooms[target_scene]
            variant = {
                "room": target,
                "arrival_tile": [route["x"], route["y"]],
                "arrivalFacing": FACING[route["mode"]],
                "guards": route["guards"],
                "originalSourceScene": n,
                "originalTargetScene": target_scene,
                "originalCommand": route["command_ref"],
            }
            grouped[room_id][(coordinates, direction)].append(variant)
    floors = {name: main_floor(rooms[name]) for name in grouped}
    for room_id, all_doors in grouped.items():
        room = rooms[room_id]
        retained = []
        # Keep the existing gameplay prerequisites outside the maze graph,
        # and unrelated room exits. Scene 126 is a separate scripted battle
        # in the reused treasure room, not a physical maze connection.
        for door in room["exits"]:
            if (room_id == "orig-40" and door["room"] != "throne-antechamber"
                    or room_id == "orig-66" and door["room"] != "orig-65"):
                retained.append(door)
            if room_id == "orig-63" and door["room"] == "orig-51":
                retained.append(dict(door, sceneSpecific=True, originalSourceScene=126, one_way=False))
        saved_locks = {
            next((r["originalTargetScene"] for r in door.get("originalRoutes", [])),
                 door.get("target_scene")): {
                key: door[key] for key in ("requires", "lockedMessage", "unlock") if key in door
            }
            for door in room["exits"]
            if "requires" in door or "unlock" in door
        }
        for (coords, direction), variants in all_doors.items():
            tile = coords[len(coords) // 2]
            dx, dy = STEP_VECTORS[direction]
            spawn = (tile[0] - dx, tile[1] - dy)
            assert spawn in floors[room_id], (room_id, tile, spawn)
            first = variants[0]
            doorway = {
                "room": first["room"], "label": "前往" + rooms[first["room"]]["name"],
                "direction": direction, "tile": list(tile), "spawn_tile": list(spawn),
                "arrival_tile": first["arrival_tile"],
                "originalRoutes": variants, "routeRequired": True,
            }
            if len(coords) > 1:
                doorway["tiles"] = [list(p) for p in coords]
            if len(variants) == 1:
                doorway.update(saved_locks.get(first["originalTargetScene"], {}))
            retained.append(doorway)
        room["exits"] = sorted(retained, key=lambda door: (
            ("north", "south", "east", "west").index(door["direction"]), door["tile"][::-1]
        ))
        room["interactables"] = [i for i in room["interactables"] if i["type"] != "maze_switch"]
        room.pop("sceneGeometry", None)
    return geometry


def formatting(geometry):
    def compact(entries):
        return ",\n".join(f"    {json.dumps(key)}: {json.dumps(value)}"
                            for key, value in sorted(entries.items()))

    return ('{\n  "patterns": {\n' + compact(geometry["patterns"])
            + '\n  },\n  "scenes": {\n' + compact(geometry["scenes"]) + '\n  }\n}\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    original = ROOM_PATH.read_text(encoding="utf-8")
    data = json.loads(original)
    geometry = formatting(apply_final_maze(data, read_snapshot(SCENE_SNAPSHOT)))
    output = json.dumps(data, ensure_ascii=False, indent=2) + "\n"
    if args.check:
        if original != output or GEOMETRY_PATH.read_text(encoding="utf-8") != geometry:
            print("Final maze data is stale; run scripts/build_final_maze.py")
            return 1
    else:
        ROOM_PATH.write_text(output, encoding="utf-8")
        GEOMETRY_PATH.write_text(geometry, encoding="utf-8")
    print("FINAL MAZE DATA OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
