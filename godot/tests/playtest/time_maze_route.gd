extends "res://tests/playtest/feedback_route.gd"

const NW := "DDLLLLUUUUUUUUULLDDLLU"
const NE := "DDRRRRUUUUURRRRUUU"
const SW := "DDLLLLLLDDLLU"
const SE := "DDRRRRRRDDRRU"
const LONG_PASSAGE := "DDLDDDLLLUUUULLLLLLDLLLULLLLLLDDRDRDRDDDDDRDRDDLLULLU"
const TRUE_PASSAGE := "UULLUULLLLLLDLLLLLLLLDLLLLLUULUUUUUUURUURRRRRRRDDDDRRUURRUUUURU"

func run(runner: Node, _screenshots: String) -> Dictionary:
	host = runner
	var speed := Engine.time_scale
	Engine.time_scale = 6.0
	await _start(["orig-42", 42, 28, 16])
	if await _walk("LL", "orig-70", 108, 15, 9):
		_expect("original time maze enters from the corridor before Dracula falls",
			GameState.player_direction == "left" and not GameState.flags.get("draculaDefeated", false))
		if await _walk("R", "orig-42", 42, 26, 16):
			_expect("original return lands on the threshold without immediately re-triggering",
				GameState.player_direction == "right")
			await _walk("RL", "orig-70", 108, 15, 9)
	await _stop()
	await _start(["orig-70", 108, 7, 6])
	await _tap(KEY_UP)
	if _expect("no key leaves the source magic door closed", await _ready() and _where("orig-70", 108, 7, 6) and
			not GameState.flags.get("original-event-83", false)):
		# Fixture for the key only; the unlock is played with a real direction input.
		GameState.inventory["magic-key"] = 1
		await _tap(KEY_UP)
		_expect("unlock preserves magic key and starts source guard missions", _where("orig-70", 108, 7, 6) and
			GameState.flags.get("original-event-83", false) and GameState.item_count("magic-key") == 1 and
			GameState.mission_state("34") == 1 and GameState.mission_state("35") == 1)
		await _dismiss()
		if await _walk("U", "orig-71", 109, 21, 5):
			if await _walk(LONG_PASSAGE, "orig-72", 110, 12, 14):
				await _reset_paths()
	await _stop()
	for route in [[SW, 114, 5, 4, "event-time-gate-duke", "89", "34"],
			[SE, 115, 9, 20, "event-time-gate-dragon", "90", "35"]]:
		await _start(["orig-72", 110, 12, 14], route[6])
		await _trial(route)
		await _stop()
	await _start(["orig-72", 110, 12, 14])
	# The true gate still gives its original locked line before Dracula.
	await _real_gate()
	await _stop()
	await _book_chests()
	_scene_rules()
	Engine.time_scale = speed
	return {"id": "time-maze", "group": "feedback", "fixture": "initial rooms, key and active trial missions only; battle outcomes injected after directional contact",
		"no_wandering": true, "steps": rows, "passed": not failed}


func _start(location: Array, mission: String = "") -> void:
	GameState.new_game()
	if not mission.is_empty():
		GameState.flags["draculaDefeated"] = true
		GameState.start_mission(mission)
	GameState.enter_room(location[0], Vector2i(location[2], location[3]), false, location[1])
	await _boot()
	await _ready()


func _stop() -> void:
	main.queue_free()
	await host.get_tree().process_frame


func _reset_paths() -> void:
	if not await _walk("U", "orig-71", 109, 3, 17) or not await _walk("U", "orig-72", 110, 12, 14):
		return
	for path in [SW, SE, NE]:
		if not await _walk(path, "orig-72", 110, 12, 14):
			return
	if not await _walk(NW, "orig-72", 111, 12, 14):
		return
	if not await _walk(NE, "orig-72", 110, 12, 14):
		return
	if not await _walk(NW, "orig-72", 111, 12, 14):
		return
	if not await _walk("U", "orig-72", 110, 4, 9):
		return
	if await _walk("U", "orig-72", 111, 12, 14):
		if await _walk("U", "orig-72", 110, 4, 9):
			_expect("same-map return uses original facing", GameState.player_direction == "down")


const MERCHANT_SHOP := "scene-26-main"
const OTHER_SHOP := "scene-50-main"

func _exhaust_merchant() -> void:
	for entry in DataDB.original_services.shops[MERCHANT_SHOP].stock:
		GameState.flags[GameState.shop_purchase_key(MERCHANT_SHOP, int(entry.original_item_id))] = int(entry.limit)
	GameState.flags[GameState.shop_purchase_key(OTHER_SHOP, 108)] = 1


func _check_merchant_restock(restocked: bool) -> bool:
	for entry in DataDB.original_services.shops[MERCHANT_SHOP].stock:
		var key := GameState.shop_purchase_key(MERCHANT_SHOP, int(entry.original_item_id))
		if int(GameState.flags.get(key, 0)) != (0 if restocked else int(entry.limit)):
			return false
	return GameState.flags[GameState.shop_purchase_key(OTHER_SHOP, 108)] == 1


func _trial(route: Array) -> void:
	var scene: int = route[1]
	var edge: int = route[2]
	var event_key := "original-event-" + str(route[5])
	var mission: String = route[6]
	if not await _walk(NW, "orig-72", 111, 12, 14):
		return
	if not await _walk(route[0], "orig-74", scene, 7, 24):
		return
	_expect("illusion landing faces north", GameState.player_direction == "up")
	var own := "timeGateGuardians" if scene == 114 else "time-gate-dragon-knight"
	var other := "time-gate-dragon-knight" if scene == 114 else "timeGateGuardians"
	_expect("only the correct guard is drawn at the center of its five-cell hotspot",
		_guard_visible(own, route[4]) and world._marker_layer.get_node_or_null("Encounter_" + other) == null)
	var lateral := "LL" if edge == 5 else "RR"
	if not await _walk("U".repeat(16) + lateral, "orig-74", scene, edge, 8):
		return
	await _tap(KEY_UP)
	if not await _battle(route[4]):
		return
	_expect("fight starts on original outside hotspot", _where("orig-74", scene, edge, 7) and not GameState.flags.get(event_key, false))
	_exhaust_merchant()
	var first_fight: Node = main.battle_scene
	await first_fight._attempt_flee(first_fight.allies[0])
	_expect("the original guardian fight forbids escaping",
		not first_fight.options.get("allow_flee", true) and not first_fight.finished and _check_merchant_restock(false))
	# Force a non-win result to verify the world cannot consume the fight.
	main._on_battle_finished({"fled": true})
	_expect("a non-win result does not restock", _check_merchant_restock(false))
	if not await _walk("D", "orig-74", scene, edge, 8):
		return
	_expect("failed attempt keeps the guard, event and mission available",
		_guard_visible(own, route[4]) and not GameState.flags.get(event_key, false) and GameState.mission_state(mission) != 2)
	await _tap(KEY_UP)
	if not await _battle(route[4]):
		return
	var gold := GameState.gold
	main._on_battle_finished({"victory": true, "encounter_id": route[4]})
	_expect("trial victory restocks the merchant, not other shops", _check_merchant_restock(true))
	_expect("source victory records mission and flag without remake gold bonus",
		GameState.flags.get(event_key, false) and GameState.mission_state(mission) == 2 and GameState.gold == gold)
	_expect("post-Dracula trial victory does not return to ending or title",
		main.overlay_kind.is_empty() and is_instance_valid(main.world))
	_expect("defeated guard is not drawn", not _guard_visible(own, route[4]))
	var toward_center := "RR" if edge == 5 else "LL"
	if not await _walk(toward_center, "orig-74", scene, 7, 7):
		return
	await _tap(KEY_UP)
	_portrait("kong", "这里只是虚幻的时空之门入口，我们无法进去。")
	await _dismiss()
	if not await _walk("D".repeat(18), "orig-72", 110, route[3], 18):
		return
	_expect("illusion return preserves southern facing", GameState.player_direction == "down")
	if not await _walk("U", "orig-72", 110, 12, 14) or not await _walk(NW, "orig-72", 111, 12, 14):
		return
	if not await _walk(route[0], "orig-74", scene, 7, 24):
		return
	_expect("illusion guard respawns without erasing saved first-win progress",
		_guard_visible(own, route[4]) and GameState.flags.get(event_key, false) and GameState.mission_state(mission) == 2)
	if not await _walk("U".repeat(16) + lateral, "orig-74", scene, edge, 8):
		return
	await _tap(KEY_UP)
	if not await _battle(route[4]):
		return
	var fight: Node = main.battle_scene
	fight.enemies[0].hp = 0
	var rewards: Dictionary = fight._collect_rewards()
	var drop_id := "weapon-simpe-lion" if scene == 114 else "orig-item-156"
	_expect("rematch has source gold and both guaranteed drops", rewards.get("gold", 0) == (12000 if scene == 114 else 18000) and
		rewards.get("items", {}).get("orig-material-26", 0) == 1 and
		(drop_id in rewards.get("equipment", []) or rewards.get("items", {}).has(drop_id)))
	_exhaust_merchant()
	main._on_battle_finished({"victory": true, "encounter_id": route[4]})
	_expect("another win restocks again but does not re-trigger the mission",
		_check_merchant_restock(true) and GameState.mission_state(mission) == 2 and not _guard_visible(own, route[4]))
	if not _expect("first-win flags and completed mission survive save and reload",
		GameState.load_game() and GameState.flags.get(event_key, false) and GameState.mission_state(mission) == 2):
		return
	main._reload_world()
	world = main.world
	if not await _walk("D", "orig-74", scene, edge, 8):
		return
	await _tap(KEY_UP)
	if await _battle(route[4]):
		_exhaust_merchant()
		main._on_battle_finished({"defeat": true, "encounter_id": route[4]})
		_expect("an actual defeat result neither restocks nor erases first-win progress",
			main.overlay_kind == "game_over" and _check_merchant_restock(false) and GameState.mission_state(mission) == 2)



func _book_chests() -> void:
	# Old saves from the generic chest implementation use an orig-chest flag.
	# A re-entered scene already has the globally learned unseal operation.
	await _start(["orig-74", 114, 10, 5])
	var before := GameState.gold
	await _tap(KEY_UP)
	_expect("ice book shows a seal instead of granting the item", world._overlay_open and
		_contains(world._active_overlay, "魔法封印") and GameState.item_count("orig-book-28") == 0)
	await _dismiss()
	_expect("cancelled unseal changes no progress", not GameState.flags.get("original-event-116", false) and
		not GameState.flags.get("original-event-92", false) and GameState.gold == before)
	await _tap(KEY_UP)
	if await _choose("解除封印"):
		_expect("confirm learns the shared unseal and grants the ice book once, for free",
			GameState.flags.get("original-event-116", false) and GameState.flags.get("original-event-92", false)
			and GameState.item_count("orig-book-28") == 1 and GameState.gold == before)
	await _stop()

	GameState.enter_room("orig-74", Vector2i(10, 5), false, 115)
	await _boot()
	if await _ready():
		await _tap(KEY_UP)
		_expect("the learned unseal opens the light book without prompting", not world._overlay_open and
			GameState.flags.get("original-event-94", false) and GameState.item_count("orig-book-30") == 1)
		await _dismiss()
		GameState.flags["orig-chest-115-4-4"] = true
		_expect("old saves with an already opened chest cannot claim it a second time",
			world._interaction_at(Vector2i(4, 4)).is_empty() and
			not MissionDirector.commit_npc("npc-s115-01", 0).get("ok", false))
	await _stop()


func _scene_rules() -> void:
	for scene in range(108, 116):
		var room_id := DataDB.room_for_original_scene(scene)
		GameState.enter_room(room_id, Vector2i(-1, -1), false, scene)
		var room := DataDB.room(room_id)
		var ids: Array = []
		for record: Dictionary in room.get("randomEncounter", {}).get("records", []):
			ids.append(int(DataDB.enemies[record["enemy"]]["originalFighterId"]))
		var expected := [32, 33, 34, 35] if scene == 108 else (
			[53, 54, 55] if scene in [112, 113] else [43, 44, 45, 46])
		_expect("original scene %d owns its encounter table and manual-save rule" % scene,
			ids == expected and room.get("encounters", []).is_empty() and
			DataDB.manual_save_allowed() == (scene not in [108, 110, 111]))


func _guard_visible(id: String, encounter: String) -> bool:
	var marker := world._marker_layer.get_node_or_null("Encounter_" + id) as Node2D
	if marker == null or not marker.visible or not marker.is_visible_in_tree():
		return false
	var sprite := marker.get_node_or_null("EncounterSprite") as Sprite2D
	var enemy_id := str(DataDB.encounters[encounter]["enemies"][0])
	return marker.position == world._tile_center(Vector2i(7, 7)) and marker.z_index == 0 and sprite != null and 		sprite.texture == DataDB.scene_art(DataDB.enemy_art(enemy_id))


func _real_gate() -> void:
	if not await _walk(NW, "orig-72", 111, 12, 14):
		return
	if not await _walk(NW, "orig-73", 112, 25, 19):
		return
	if not await _walk("D", "orig-72", 111, 4, 9) or not await _walk("U", "orig-73", 112, 25, 19):
		return
	if not await _walk(TRUE_PASSAGE, "orig-74", 113, 7, 24):
		return
	_expect("the real gate has no illusion guards",
		world._marker_layer.get_node_or_null("Encounter_timeGateGuardians") == null and
		world._marker_layer.get_node_or_null("Encounter_time-gate-dragon-knight") == null)
	var dread := world._marker_layer.get_node_or_null("Encounter_time-gate-dread-lords") as Node2D
	_expect("the real gate shows one Dread Lord over five contact tiles",
		dread != null and dread.visible and world._marker_layer.find_children("Encounter_time-gate-dread-lord*", "Node2D", false, false).size() == 1)
	if not await _walk("U".repeat(15), "orig-74", 113, 7, 9):
		return
	await _tap(KEY_UP)
	if not await _battle("event-dread-lord"):
		return
	_exhaust_merchant()
	main._on_battle_finished({"victory": true, "encounter_id": "event-dread-lord"})
	var defeated := world._marker_layer.get_node_or_null("Encounter_time-gate-dread-lords") as Node2D
	_expect("the grouped Dread Lord disappears after victory", defeated == null or not defeated.visible)
	_expect("first guardian victory restocks the merchant", _check_merchant_restock(true))
	_expect("victory clears all five contact tiles only for this visit", GameState.visit_flags.has("time-gate-dread-lords") and
		world._interaction_at(Vector2i(5, 8)).is_empty() and world._interaction_at(Vector2i(9, 8)).is_empty())
	if not await _walk("UU", "orig-74", 113, 7, 7):
		return
	await _tap(KEY_UP)
	_portrait("kong", "时空之门，打败德古拉才会开启。")
	await _dismiss()
	# Synthesis itself is a separate multi-quest route; the chest acquisition
	# below must be played in the true hall before Dracula's battle.
	GameState.flags["original-event-98"] = true
	if not await _walk("LLUUL", "orig-74", 113, 4, 5):
		return
	await _tap(KEY_UP)
	_expect("first ultimate chest alone does not select the stronger formation",
		GameState.flags.get("original-event-99", false) and not GameState.flags.get("original-event-101", false))
	await _dismiss()
	if not await _walk("RDDRRRRUUR", "orig-74", 113, 10, 5):
		return
	await _tap(KEY_UP)
	_expect("both original ultimate chests trigger the stronger Dracula formation before victory",
		GameState.flags.get("original-event-100", false) and GameState.flags.get("original-event-101", false)
		and not GameState.flags.get("draculaDefeated", false))
	await _dismiss()
	if not await _walk("LDDLL", "orig-74", 113, 7, 7):
		return
	if not await _walk("D".repeat(18), "orig-73", 112, 16, 4):
		return
	if not await _walk("U", "orig-74", 113, 7, 24):
		return
	var respawned := world._marker_layer.get_node_or_null("Encounter_time-gate-dread-lords") as Node2D
	_expect("the grouped Dread Lord returns on a new visit", respawned != null and respawned.visible)
	if await _walk("U".repeat(15), "orig-74", 113, 7, 9):
		await _tap(KEY_UP)
		if await _battle("event-dread-lord"):
			_exhaust_merchant()
			main._on_battle_finished({"victory": true, "encounter_id": "event-dread-lord"})
			_expect("repeated guardian victory restocks again and survives reload",
				_check_merchant_restock(true) and GameState.load_game() and _check_merchant_restock(true))
			_exhaust_merchant()
			main._on_battle_finished({"victory": true, "encounter_id": "event-dread-lord"})
			_expect("same encounter without a maze boss event cannot restock", _check_merchant_restock(false))


func _battle(id: String) -> bool:
	var limit := Time.get_ticks_msec() + 2400
	while main.battle_scene == null and Time.get_ticks_msec() < limit:
		await host.get_tree().process_frame
	return _expect("direction reaches source encounter " + id,
		main.battle_scene != null and main.battle_scene.encounter_id == id)
