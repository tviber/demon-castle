extends Node

const BATTLE := preload("res://scenes/battle.tscn")
const BattleRules := preload("res://scripts/battle/battle_rules.gd")

var failures: Array[String] = []


func _ready() -> void:
	GameState.new_game()
	_check_source_ids_and_drops()
	_check_starting_and_class_restricted_equipment()
	_check_restorative_and_save_alias()
	_check_fruits()
	_check_experience_settlement()
	await _check_original_recovery_rounding()
	await _check_full_restore_above_9999()
	await _check_battle_fruit()
	GameState.clear_save()
	for failure in failures:
		push_error("ORIGINAL_ITEMS_FAIL: " + failure)
	if failures.is_empty():
		print("ORIGINAL_ITEMS_OK")
	get_tree().quit(0 if failures.is_empty() else 1)


func _check_source_ids_and_drops() -> void:
	# Required source IDs independently of what happens to be in the catalog.
	for source in [6, 7, 8, 9, 10, 11, 18, 20, 21, 22, 37, 38, 39, 108]:
		_check(not DataDB.original_item_target(source).is_empty(), "Missing original item ID " + str(source))
	var seen := {}
	for kind in ["item", "equipment"]:
		var catalog := DataDB.items if kind == "item" else DataDB.equipment
		for id in catalog:
			var source := int(catalog[id].get("originalItemId", 0))
			if source <= 0 or seen.has(source):
				continue
			seen[source] = true
			var target := DataDB.original_item_target(source)
			_check(target.get("target_id") == id and target.get("kind") == kind, "wrong original ID " + str(source))
			target.clear()
			_check(not DataDB.original_item_target(source).is_empty(), "mutable catalog result")
	_check(not seen.is_empty(), "missing source inventory")
	_check(DataDB.original_item_target(11).get("target_id") == "golden-potion", "ID 11 must not resolve to holy water")
	_check(DataDB.original_item_target(108).get("target_id") == "holy-water", "ID 108 did not resolve to holy water")
	for source in [["boss-ice-apostle", "bone-key"], ["boss-fire-apostle", "candle-flame"], ["event-demon-cross", "cross"]]:
		var drops: Dictionary = {}
		var equipment: Array[String] = []
		BattleRules.collect_definition_drops(DataDB.enemies[source[0]], drops, equipment, DataDB.items, DataDB.equipment)
		_check(drops.get(source[1]) == 1, "%s missing guaranteed %s drop" % source)


func _check_starting_and_class_restricted_equipment() -> void:
	_check(GameState.xp_for_next_level(1) == 55, "Wrong first experience threshold")
	_check(GameState.xp_for_next_level(2) == 75, "Wrong second experience threshold")
	var kong: Dictionary = GameState.party["kong"]
	var helen: Dictionary = GameState.party["helen"]
	_check(kong["equipment"] == {"weapon": "weapon-kong-silver", "armor": "armor-kong-coat"}, "Wrong starting equipment for Kong")
	_check(helen["equipment"] == {"weapon": "weapon-helen-star", "armor": "armor-kong-coat"}, "Wrong starting equipment for Helen")
	_check(DataDB.equipment["relic-clockheart"]["name"] == "会心戒指", "Wrong name for original item 77")
	_check(DataDB.equipment["orig-item-79"]["bonus"]["mp_pct"] == -85, "Evil ring MP bonus is not a percentage")
	_check(DataDB.equipment["orig-item-85"]["bonus"]["hp_pct"] == 10, "Asura ring HP bonus is not a percentage")
	_check(DataDB.equipment["orig-item-85"]["bonus"]["mp_pct"] == 10, "Asura ring MP bonus is not a percentage")
	_check(DataDB.equipment["weapon-simpe-axe"]["elements"] == ["fire"], "Fire sword is missing its element")
	GameState.equipment_bag["weapon-helen-aurora"] = 1
	_check(not GameState.equip_item("kong", "weapon-helen-aurora")["ok"], "Kong equipped a class 2 staff")
	_check(GameState.equipment_bag["weapon-helen-aurora"] == 1, "Rejected equip consumed equipment")
	_check(GameState.equip_item("helen", "weapon-helen-aurora")["ok"], "Helen could not use class 2 equipment")
	_check(DataDB.equipment_allowed("barbara", "weapon-simpe-axe"), "Barbara is not class 1")
	_check(not DataDB.equipment_allowed("barbara", "weapon-barbara-lily"), "Barbara was treated as class 2")


func _check_restorative_and_save_alias() -> void:
	var kong: Dictionary = GameState.party["kong"]
	GameState.apply_loot({"items": {"golden-potion": 1, "orig-item-108": 2}})
	_check(GameState.item_count("holy-water") == 3, "Legacy loot did not merge with holy water")
	_check(GameState.item_count("orig-item-108") == 3, "Legacy alias did not read the canonical quantity")
	_check(not GameState.use_item_on_hero("golden-potion", "kong")["ok"], "Medicine used at full health and magic")
	_check(GameState.item_count("golden-potion") == 1, "Full health and magic consumed medicine")
	var stats := GameState.effective_hero_stats("kong")
	kong["hp"] = 1
	kong["mp"] = 0
	_check(GameState.use_item_on_hero("golden-potion", "kong")["ok"], "Single-target restorative failed")
	_check(kong["hp"] == 1 + int(stats["hp"]) * 60 / 100, "Golden potion did not restore 60% max HP")
	_check(kong["mp"] == int(stats["mp"]) * 60 / 100, "Golden potion did not restore 60% max MP")
	_check(GameState.item_count("golden-potion") == 0, "Successful golden potion use did not consume the item")
	var saved: Dictionary = JSON.parse_string(GameState.export_save_json())
	saved["version"] = 2
	saved["inventory"] = {"holy-water": 2, "orig-item-108": 3}
	saved["party"]["kong"]["equipment"]["weapon"] = "weapon-helen-star"
	var existing_staffs := int(GameState.equipment_bag.get("weapon-helen-star", 0))
	_check(GameState.import_save_json(JSON.stringify(saved))["ok"], "Legacy save could not be loaded")
	_check(GameState.inventory == {"holy-water": 5}, "Legacy alias quantities were not added together")
	_check(GameState.equipment_bag.get("weapon-helen-star") == existing_staffs + 1, "Incompatible legacy equipment was lost")
	_check(not GameState.party["kong"]["equipment"].has("weapon"), "Incompatible legacy equipment stayed equipped")


func _check_fruits() -> void:
	GameState.new_game()
	var records := [
		[12, "life-fruit", {"hp": 3}], [13, "magic-fruit", {"mp": 2}],
		[14, "power-fruit", {"atk": 3}], [15, "wisdom-fruit", {"mag": 2}],
		[16, "speed-fruit", {"spd": 2}], [17, "courage-fruit", {"hp": 2, "mp": 2, "atk": 2, "mag": 2, "spd": 2}],
	]
	var hero: Dictionary = GameState.party["helen"]
	hero["hp"] = 7
	hero["mp"] = 4
	var kong_before := GameState.effective_hero_stats("kong")
	for record in records:
		var id: String = record[1]
		var def: Dictionary = DataDB.items[id]
		_check(DataDB.original_item_target(record[0]).get("target_id") == id and def["category"] == "consumable", id + " incorrectly classified")
		GameState.inventory[id] = 1
		var before := GameState.effective_hero_stats("helen")
		_check(GameState.use_item_on_hero(id, "helen")["ok"] and GameState.item_count(id) == 0, id + " was not consumed exactly once")
		var after := GameState.effective_hero_stats("helen")
		for stat in before:
			_check(after[stat] == int(before[stat]) + int(record[2].get(stat, 0)), id + " wrong permanent delta for " + stat)
		_check(not GameState.use_item_on_hero(id, "helen")["ok"], id + " was used with no inventory")
	_check(GameState.effective_hero_stats("kong") == kong_before and hero["hp"] == 7 and hero["mp"] == 4,
		"Fruit changed the other hero or restored current HP/MP")
	GameState.inventory["power-fruit"] = 1
	hero["hp"] = 0
	_check(not GameState.use_item_on_hero("power-fruit", "helen")["ok"] and GameState.item_count("power-fruit") == 1,
		"Fruit was spent on a defeated ally")
	hero["hp"] = 7
	var saved := GameState.export_save_json()
	var before_save := GameState.effective_hero_stats("helen")
	GameState.new_game()
	_check(GameState.import_save_json(saved)["ok"] and GameState.effective_hero_stats("helen") == before_save,
		"Fruit gains did not survive save/load")
	GameState.add_experience(GameState.xp_for_next_level(1, "helen"))
	var leveled: Dictionary = GameState.party["helen"]
	var unboosted := leveled.duplicate(true)
	unboosted.erase("fruit_bonus")
	_check(leveled["level"] > 1 and GameState.effective_hero_stats("helen")["atk"] ==
		int(GameState.effective_hero_stats_for("helen", unboosted)["atk"]) + 5, "Level-up did not retain fruit gains")
	GameState.inventory["wood-key"] = 1
	_check(not GameState.use_item_on_hero("wood-key", "helen")["ok"] and GameState.item_count("wood-key") == 1,
		"Story key became usable as a consumable")


func _check_experience_settlement() -> void:
	GameState.new_game()
	var kong: Dictionary = GameState.party["kong"]
	var helen: Dictionary = GameState.party["helen"]
	_check(GameState.character_level_cap("kong") == 25 and GameState.character_level_cap("helen") == 25
		and GameState.character_level_cap("william") == 20 and GameState.character_level_cap("simpe") == 20
		and GameState.character_level_cap("barbara") == 20 and GameState.character_level_cap("asura") == 25,
		"source fighter growth table caps changed")
	var levels := GameState.add_experience(140)
	_check(levels.size() == 2 and kong.level == 2 and kong.xp == 30 and helen.level == 2 and helen.xp == 30,
		"one battle must level up each hero at most once, taking the previous threshold remainder")
	GameState.add_experience(45)
	_check(kong.level == 3 and kong.xp == 0, "remainder did not count toward the next level")
	kong.level = 24
	var last_threshold := GameState.xp_for_next_level(24, "kong")
	GameState.add_experience(last_threshold + 14)
	_check(kong.level == 25 and kong.xp == 14, "reaching the table cap lost earned remainder")
	var william := GameState.recruit_hero("william", 22)
	william.xp = 123
	_check(GameState._apply_save_payload(GameState._build_save_payload().duplicate(true))
		and GameState.party.william.level == 22 and GameState.party.william.xp == 123,
		"legacy over-cap role did not survive save/load")
	GameState.add_experience(50000)
	_check(GameState.party.william.level == 22 and GameState.party.william.xp == 123
		and GameState.party.kong.level == 25 and GameState.party.kong.xp == 14,
		"cap removed existing progress or allowed further experience")


func _check_original_recovery_rounding() -> void:
	GameState.new_game()
	var kong: Dictionary = GameState.party["kong"]
	kong["fruit_bonus"] = {"hp": 5, "mp": 5}
	var stats := GameState.effective_hero_stats("kong")
	_check(stats.hp == 53 and stats.mp == 29, "recovery fixture lost odd maxima")
	GameState.inventory["golden-potion"] = 2
	GameState.inventory["revive-candle"] = 2
	GameState.inventory["orig-item-110"] = 2
	kong.hp = 1
	kong.mp = 0
	_check(GameState.use_item_on_hero("golden-potion", "kong").ok and kong.hp == 32 and kong.mp == 17,
		"field golden potion rounded 60% up")
	kong.hp = 0
	_check(GameState.use_item_on_hero("revive-candle", "kong").ok and kong.hp == 10,
		"field revival potion rounded 20% up")
	kong.hp = 1
	kong.mp = 0
	_check(GameState.use_item_on_hero("orig-item-110", "kong").ok and kong.hp == 27 and kong.mp == 14,
		"field party restoration rounded 50% up")

	kong.hp = 1
	kong.mp = 0
	var battle := BATTLE.instantiate()
	battle.setup("gate-patrol", {"pacing": 0.05})
	add_child(battle)
	battle.finished = true
	var actor: Dictionary = battle.allies[1]
	var target: Dictionary = battle.allies[0]
	await battle._perform_item(actor, "golden-potion", target.uid)
	_check(target.hp == 32 and target.mp == 17 and GameState.item_count("golden-potion") == 0,
		"battle golden potion did not match field rounding")
	target.hp = 0
	await battle._perform_item(actor, "revive-candle", target.uid)
	_check(target.hp == 10 and GameState.item_count("revive-candle") == 0,
		"battle revival potion did not match field rounding")
	target.hp = 0
	await battle._resolve_revive_skill(DataDB.skills["blessing"], target.uid)
	_check(target.hp == 10, "battle Blessing did not match field rounding")
	target.hp = 40
	await battle._resolve_revive_skill(DataDB.skills["blessing"], target.uid)
	_check(target.hp == 40, "battle Blessing lowered the HP of a living target")
	target.hp = 1
	target.mp = 0
	await battle._perform_item(actor, "orig-item-110", target.uid)
	_check(target.hp == 27 and target.mp == 14 and GameState.item_count("orig-item-110") == 0,
		"battle party restoration did not match field rounding")
	battle.queue_free()
	await get_tree().process_frame


func _check_full_restore_above_9999() -> void:
	GameState.new_game()
	var kong: Dictionary = GameState.party["kong"]
	kong.fruit_bonus = {"hp": 12000, "mp": 12000}
	kong.hp = 1
	kong.mp = 1
	GameState.inventory["holy-water"] = 3
	GameState.inventory["orig-item-109"] = 3
	_check(GameState.use_item_on_hero("holy-water", "kong").ok and kong.hp == 12048 and kong.mp == 1,
		"field holy water failed to restore 100% HP or changed MP")
	_check(not GameState.use_item_on_hero("holy-water", "kong").ok and GameState.item_count("holy-water") == 2,
		"field holy water was spent for an MP-only deficit")
	_check(GameState.use_item_on_hero("orig-item-109", "kong").ok and kong.mp == 12024,
		"field tears failed to restore 100% MP")
	kong.hp = 1
	kong.mp = 1
	var battle := BATTLE.instantiate()
	battle.setup("gate-patrol", {"pacing": 0.05})
	add_child(battle)
	battle.finished = true
	var actor: Dictionary = battle.allies[1]
	var target: Dictionary = battle.allies[0]
	await battle._perform_item(actor, "holy-water", target.uid)
	_check(target.hp == 12048 and target.mp == 1, "battle holy water failed to restore 100% HP")
	await battle._perform_item(actor, "holy-water", target.uid)
	_check(GameState.item_count("holy-water") == 1, "battle holy water was spent for an MP-only deficit")
	await battle._perform_item(actor, "orig-item-109", target.uid)
	_check(target.mp == 12024 and GameState.item_count("orig-item-109") == 1,
		"battle tears failed to restore 100% MP")
	battle.queue_free()
	await get_tree().process_frame


func _check_battle_fruit() -> void:
	GameState.new_game()
	GameState.inventory["power-fruit"] = 2
	GameState.inventory["life-fruit"] = 1
	var battle := BATTLE.instantiate()
	battle.setup("gate-patrol", {"pacing": 0.05})
	add_child(battle)
	battle.finished = true # Keep the turn scheduler idle while exercising item effects.
	var actor: Dictionary = battle.allies[0]
	var target: Dictionary = battle.allies[1]
	var before_atk := int(target["atk"])
	var before_max_hp := int(target["max_hp"])
	target["hp"] = 7
	await battle._perform_item(actor, "power-fruit", target["uid"])
	await battle._perform_item(actor, "life-fruit", target["uid"])
	_check(target["atk"] == before_atk + 3 and GameState.effective_hero_stats(target["id"])["atk"] == target["atk"],
		"Normal battle did not update the current and persistent attack stat")
	_check(target["max_hp"] == before_max_hp + 3 and target["hp"] == 7 and int(GameState.party[target["id"]]["hp"]) == 7,
		"Battle fruit exceeded scope or changed current HP")
	_check(GameState.item_count("power-fruit") == 1 and GameState.item_count("life-fruit") == 0,
		"Battle fruit did not spend exactly once")
	battle.queue_free()
	await get_tree().process_frame
	var borrowed := BATTLE.instantiate()
	borrowed.setup("gate-patrol", {"pacing": 0.05, "party_override": ["william"]})
	add_child(borrowed)
	borrowed.finished = true
	var borrowed_actor: Dictionary = borrowed.allies[0]
	_check(not borrowed._battle_item_allowed(DataDB.items["power-fruit"]), "Borrowed story party offered permanent items")
	await borrowed._perform_item(borrowed_actor, "power-fruit", borrowed_actor["uid"])
	_check(GameState.item_count("power-fruit") == 1, "Borrowed story party spent a permanent item")
	borrowed.queue_free()
	await get_tree().process_frame


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
