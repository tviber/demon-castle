#!/usr/bin/env python3
"""Generate source-backed fighter stats from the bundled edition's property table."""
import argparse
import json
from pathlib import Path

from scene_snapshot import read_snapshot

GAME_DATA = Path(__file__).resolve().parents[1] / "godot/data/game_data.json"
ELEMENTS = {0: "", 14: "fire", 15: "ice", 16: "lightning", 17: "holy"}
STAT_OFFSETS = {
    "hp": 4, "mp": 6, "atk": 8, "mag": 9, "def": 10, "mdef": 11, "spd": 12,
    "crit": 13, "dodge": 14, "flee": 15,
}


# Group only the source effects represented by the remake's status UI.
# Numeric magnitudes and durations below always come from the item table.
STATUS_ATTRIBUTES = {6: ("atk", 2), 7: ("mag", 2), 8: ("def", 2), 9: ("mdef", 2), 11: ("crit", 1)}
STATUS_NAMES = {
    (6,): "might", (7, 11): "focus", (6, 7): "weaken",
    (8, 9): "sunder", (8,): "iron_wall", (9,): "crystal_wall",
}


def source_status(item):
    effects = item.get("effects", [])
    if not effects:
        return None
    rows = list(zip(effects[::4], effects[1::4], effects[2::4], effects[3::4], strict=True))
    status = STATUS_NAMES[tuple(row[0] for row in rows)]
    turns, = {row[3] for row in rows}
    if any(kind != STATUS_ATTRIBUTES[attr][1] for attr, kind, _, _ in rows):
        raise ValueError(f"unexpected source status mode on {item['id']}")
    return {"id": status, "turns": turns,
            "modifiers": {STATUS_ATTRIBUTES[attr][0]: amount for attr, _, amount, _ in rows}}


def fighter_stats(row):
    return {stat: row["values"][index] for stat, index in STAT_OFFSETS.items()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    original = GAME_DATA.read_text(encoding="utf-8")
    game = json.loads(original)
    source = read_snapshot()["tables"]
    fighters, items = source["fighters"], source["items"]

    def set_source_effects(move, *, enemy=False):
        original_id = move.get("originalSkillId")
        if original_id is not None:
            item = items[str(original_id)]
            move["source_element"] = ELEMENTS[item["properties"][3]]
            if enemy:
                move["source_mp"] = item["properties"][2]
            status = source_status(item)
            if status is not None:
                move["source_status"] = status
            else:
                move.pop("source_status", None)

    for skill in game["skills"].values():
        set_source_effects(skill)
    by_name = {fighters[str(i)]["name"]: fighters[str(i)] for i in range(1, 7)}

    for hero in game["characters"].values():
        hero["base"].update(fighter_stats(by_name[hero["name"]]))
    count = 0
    for enemy in game["enemies"].values():
        if "originalFighterId" in enemy:
            fighter = fighters[str(enemy["originalFighterId"])]
            enemy.update(fighter_stats(fighter))
            enemy["resistances"] = {
                ELEMENTS[element]: fighter["values"][element + 2] for element in ELEMENTS if element
            }
            for move in enemy["moves"]:
                set_source_effects(move, enemy=True)
            count += 1
    rendered = json.dumps(game, ensure_ascii=False, indent=2) + "\n"
    if args.check:
        if rendered != original:
            raise SystemExit("game_data.json fighter stats differ from the bundled property table")
        print(f"FIGHTER_STATS_OK heroes={len(game['characters'])} source_enemies={count}")
    else:
        GAME_DATA.write_text(rendered, encoding="utf-8")


if __name__ == "__main__":
    main()
