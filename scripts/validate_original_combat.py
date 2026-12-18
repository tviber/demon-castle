#!/usr/bin/env python3
"""Check combat tables and scripted fights against the bundled original snapshot."""
import json
from pathlib import Path

from scene_snapshot import read_snapshot

ROOT = Path(__file__).resolve().parents[1]


def read_data(filename):
    return json.loads((ROOT / "godot/data" / filename).read_text(encoding="utf-8"))


def main():
    source = read_snapshot()
    fighters = source["tables"]["fighters"]
    fights = {row["scene"]: row["fights"] for row in source["scenes"]}
    game = read_data("game_data.json")
    rooms = read_data("rooms_walk.json")["rooms"]
    catalog = game["items"] | game["equipment"]
    # Numeric effect operands for the source-backed restorative/fruit items.
    source_stats = {2: "hp", 4: "mp", 6: "atk", 7: "mag", 10: "spd"}
    for item in game["items"].values():
        if "originalItemId" not in item:
            continue
        row = source["tables"]["items"][str(item["originalItemId"])]
        assert item["price"] == row["price"], (item["id"], "catalog price")
        if not item.get("use"):
            continue
        mode, target, hp_kind, hp, mp_kind, mp, *extra = row["properties"]
        recipient = "all-allies" if target == 37 else "ally"
        if mode == 7:
            expected = {"kind": "fruit", "target": recipient,
                        "bonus": {source_stats[attr]: amount
                                  for attr, amount in zip(extra[::2], extra[1::2], strict=True)}}
        elif mode == 5:
            expected = {"kind": "revive", "target": recipient, "power": hp / 100}
        elif hp and mp:
            assert hp_kind == mp_kind == 2, item["id"]
            expected = {"kind": "bless" if recipient == "all-allies" else "restore",
                        "target": recipient, "hp_pct": hp / 100, "mp_pct": mp / 100}
        else:
            amount, kind = (hp, hp_kind) if hp else (mp, mp_kind)
            assert kind in (1, 2), item["id"]
            if kind == 1:
                expected = {"kind": "heal" if hp else "mana", "target": recipient, "power": amount}
            else:
                expected = {"kind": "restore", "target": recipient,
                            "hp_pct" if hp else "mp_pct": amount / 100}
        assert item["use"] == expected, (item["id"], item["use"], expected)

    enemies = game["enemies"]
    cutscenes = game["story"]["cutscenes"]
    checked = 0
    art_by_source = {}
    source_by_art = {}

    for enemy_id, enemy in enemies.items():
        if "originalFighterId" not in enemy:
            continue
        fighter = fighters[str(enemy["originalFighterId"])]
        values = fighter["values"]
        source_sprite = values[0]
        art = enemy.get("sprite_id", enemy_id)
        assert art_by_source.setdefault(source_sprite, art) == art, (enemy_id, source_sprite, art)
        assert source_by_art.setdefault(art, source_sprite) == source_sprite, (enemy_id, source_sprite, art)
        assert (enemy["hp"], enemy["xp"], enemy["gold"]) == (values[4], values[3], values[20]), enemy_id
        assert enemy["originalAi"] == fighter["arrays"][1], enemy_id
        loot = fighter["arrays"][2]
        expected = sorted((num, chance / 100, 1) for num, chance in zip(loot[::2], loot[1::2], strict=True))
        observed = sorted(
            (catalog[drop["item"]]["originalItemId"], drop["chance"], drop["amount"])
            for drop in enemy.get("drops", [])
        )
        assert observed == expected, (enemy_id, observed, expected)
        checked += 1

    def check_fight(encounter, scene, source_ref=None, guards=None, command_ref=None):
        observed = [enemies[key]["originalFighterId"] for key in game["encounters"][encounter]["enemies"]]
        expected = [
            [enemy["id"] for enemy in fight["enemies"]]
            for fight in fights[scene]
            if (source_ref is None or fight["command_ref"].rsplit(":", 1)[0] == source_ref)
            and (guards is None or guards == fight["guards"])
            and (command_ref is None or command_ref == fight["command_ref"])
        ]
        assert observed in expected, (encounter, scene, observed, expected)

    for room in rooms.values():
        for event in [room.get("event", {})] + room.get("interactables", []):
            scene = event.get("originalSourceScene")
            encounter = event.get("encounter")
            if scene not in fights or not encounter:
                continue
            if scene == 92:
                check_fight(encounter, scene, guards=["!event[101]"])
                variants = event["encounter_variants"]
                assert len(variants) == 1 and variants[0]["requires"] == {"flags": ["original-event-101"]}
                check_fight(variants[0]["encounter"], scene, guards=["event[101]"])
            else:
                check_fight(encounter, scene, source_ref=event.get("source_ref"))
            if scene in (4, 16, 29, 31, 38, 40, 55):
                assert not event.get("reward"), (scene, "redundant event reward")
                aftermath = cutscenes.get(event.get("post"), {}).get("effects", [])
                assert not any(effect["type"] in ("gold", "equipment", "item") for effect in aftermath), scene

    for cutscene_id, scene, command_ref, defeat in (
        ("intro-gate", 122, "entry:20", False),
        ("intro-asura-guide", 124, "entry:21", False),
        ("intro-dracula-split", 124, "entry:53", True),
    ):
        battle = cutscenes[cutscene_id]["next_battle"]
        assert battle["apply_rewards"] is False and battle["scripted_defeat"] == defeat, cutscene_id
        check_fight(battle["encounter"], scene, command_ref=command_ref)
    scenes = {data["scene"]: data for data in source["scenes"]}
    gateway = next(row for row in scenes[51]["transitions"] if row["command_ref"] == "sprite:16:2")
    services = read_data("original_services.json")
    angel = services["npcs"]["npc-s051-16"]
    assert angel["service"] == "battle" and angel["source_ref"] == "sprite:16"
    assert angel["source_tile"] == [gateway["source"]["x"], gateway["source"]["y"]]
    assert gateway["guards"] == [f'!event[{angel["hide_if_event"]}]']
    check_fight(angel["battle"]["encounter"], gateway["target_scene"], command_ref="entry:1")
    return_command = next(command["raw"] for command in scenes[126]["entry_commands"] if command["op"] == "scene")
    victory_trigger = next(command["raw"] for command in scenes[51]["sprites"][16]["commands"] if command["op"] == "trigger")
    assert [command["raw"] for command in services["victory_scripts"]["51:sprite:16"]] == [
        return_command, victory_trigger,
    ], "angel victory must preserve the source return and event trigger"

    print(f"ORIGINAL_COMBAT_OK fighters={checked} unique_sprite_art={len(art_by_source)}")


if __name__ == "__main__":
    main()
