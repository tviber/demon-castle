extends Node

const SAVE_PATH := "user://blood_summon_save.json"
const SAVE_BAK_PATH := "user://blood_summon_save.json.bak"
const SAVE_TMP_PATH := "user://blood_summon_save.json.tmp"

var _failures: Array[String] = []


func _ready() -> void:
	_check_round_trip()
	_check_backup_recovery()
	_check_legacy_migration()
	_check_story_skills()
	_check_import_export_round_trip()
	await _check_import_enters_scene()
	_check_invalid_imports()
	_check_load_failures()
	if _failures.is_empty():
		GameState.clear_save()
		_check_artifacts_cleared()
		if not _failures.is_empty():
			for failure in _failures:
				push_error("SAVE_ROBUSTNESS_FAIL: " + failure)
			get_tree().quit(1)
			return
		print("SAVE_ROBUSTNESS_OK")
		get_tree().quit(0)
		return
	GameState.clear_save()
	for failure in _failures:
		push_error("SAVE_ROBUSTNESS_FAIL: " + failure)
	get_tree().quit(1)


func _check_story_skills() -> void:
	GameState.new_game()
	var mend := DataDB.original_skill_id(102)
	var payload := GameState._build_save_payload()
	_check(GameState._apply_save_payload(payload) and mend not in GameState.skills_for_hero("kong"),
		"new save granted the rescue skill early")
	payload.erase("story_skill_grants")
	_check(GameState._apply_save_payload(payload) and mend in GameState.skills_for_hero("kong"),
		"legacy save lost its starting skill")


func _check_round_trip() -> void:
	GameState.clear_save()
	GameState.new_game()
	GameState.gold = 321
	GameState.chapter = 3
	GameState.flags["sigilIce"] = true
	GameState.inventory["potion"] = 9
	GameState.play_seconds = 42.5
	GameState.settings["auto_battle"] = true
	var saved_tile := GameState.player_tile
	_check(GameState.save_game(), "save_game should succeed")
	_check(FileAccess.file_exists(SAVE_PATH), "formal save file was not written")
	_check(not FileAccess.file_exists(SAVE_TMP_PATH), "tmp file was not removed after rename")
	GameState.gold = 1
	GameState.chapter = 1
	GameState.flags.clear()
	GameState.inventory.clear()
	GameState.play_seconds = 0.0
	GameState.settings["auto_battle"] = false
	GameState.player_tile = Vector2i(99, 99)
	_check(GameState.load_game(), "load_game should succeed after save")
	_check(GameState.gold == 321, "gold did not survive save/load")
	_check(GameState.chapter == 3, "chapter did not survive save/load")
	_check(bool(GameState.flags.get("sigilIce", false)), "flags did not survive save/load")
	_check(GameState.item_count("potion") == 9, "inventory did not survive save/load")
	_check(is_equal_approx(GameState.play_seconds, 42.5), "play_seconds did not survive save/load")
	_check(bool(GameState.settings.get("auto_battle", false)), "settings did not survive save/load")
	_check(GameState.player_tile == saved_tile, "player tile did not survive save/load")


func _check_backup_recovery() -> void:
	GameState.clear_save()
	GameState.new_game()
	_check(not FileAccess.file_exists(SAVE_BAK_PATH), "new_game should clear a stale backup")
	GameState.gold = 111
	_check(GameState.save_game(), "first save failed")
	_check(FileAccess.file_exists(SAVE_BAK_PATH), "backup should exist after a formal save is replaced")
	GameState.gold = 222
	_check(GameState.save_game(), "second save failed")
	_check(FileAccess.file_exists(SAVE_BAK_PATH), "backup was not created when overwriting a formal save")
	_write_text(SAVE_PATH, "garbage bytes that are not json {{{")
	GameState.gold = 0
	_check(GameState.load_game(), "load_game should recover from backup")
	_check(GameState.gold == 111, "backup recovery did not restore the previous save")
	_check(FileAccess.file_exists(SAVE_BAK_PATH), "backup should be kept after recovery")


func _check_legacy_migration() -> void:
	GameState.clear_save()
	var legacy := {
		"version": 1,
		"current_room": "gate-hall",
		"player_tile": [2, 3],
		"party": {
			"kong": {"level": 5, "xp": 10, "hp": 50, "mp": 20, "equipment": {}},
		},
		"gold": 777,
		"inventory": {"potion": 2},
		"settings": {"music": false},
	}
	_write_text(SAVE_PATH, JSON.stringify(legacy))
	_check(GameState.load_game(), "version 1 save was not migrated")
	_check(GameState.gold == 777, "migrated save lost gold")
	_check(GameState.current_room == "gate-hall", "migrated save lost current room")
	_check(GameState.player_tile == Vector2i(2, 3), "migrated save lost player tile")
	_check(GameState.chapter == 1, "migrated save did not default chapter to 1")
	_check(GameState.active_party == ["kong"], "migrated save did not filter active party")
	_check(GameState.settings.get("music") == false, "migrated save lost the music setting")
	_check(bool(GameState.settings.get("sfx", false)), "migrated save did not default sfx to true")
	_check(GameState.equipment_bag.is_empty(), "migrated save did not default equipment bag")
	_check(GameState.visited is Dictionary, "migrated save did not default visited")
	_check(GameState.event_seen is Dictionary, "migrated save did not default event_seen")
	_check(GameState.flags is Dictionary, "migrated save did not default flags")
	_check(GameState.save_game(), "migrated save could not be saved again")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	_check(parsed is Dictionary, "rewritten save is not valid json")
	if parsed is Dictionary:
		_check(int((parsed as Dictionary).get("version", 0)) == GameState.SAVE_VERSION, "migrated save was not stamped with the current version")

	GameState.clear_save()
	var previous := legacy.duplicate(true)
	previous["version"] = 2
	_write_text(SAVE_PATH, JSON.stringify(previous))
	_check(GameState.load_game(), "version 2 save was not migrated")
	_check(GameState.gold == 777 and GameState.missions.is_empty(), "version 2 migration lost progress or created missions")

	GameState.clear_save()
	var unversioned := {
		"party": {
			"kong": {"level": 2, "xp": 0, "hp": 30, "mp": 10, "equipment": {}},
		},
		"gold": 44,
	}
	_write_text(SAVE_PATH, JSON.stringify(unversioned))
	_check(GameState.load_game(), "unversioned legacy save was not migrated")
	_check(GameState.gold == 44, "unversioned legacy save lost gold")


func _check_import_export_round_trip() -> void:
	GameState.clear_save()
	GameState.new_game()
	GameState.gold = 456
	GameState.settings["sfx"] = false
	GameState.flags["asuraJoined"] = true
	GameState.chapter = 7
	var exported := GameState.export_save_json()
	GameState.gold = 1
	GameState.settings["sfx"] = true
	GameState.flags.clear()
	GameState.chapter = 1
	GameState.visit_flags["test-visit"] = true
	_check(not GameState.import_save_json("{}").get("ok", false) and GameState.visit_flags.has("test-visit"),
		"an invalid import changed the current visit")
	var result: Dictionary = GameState.import_save_json(exported)
	_check(GameState.visit_flags.is_empty(), "a valid import kept the previous visit flags")
	_check(bool(result.get("ok", false)), "import_save_json rejected its own export")
	_check(GameState.gold == 456, "import lost gold")
	_check(GameState.settings.get("sfx") == false, "import lost sfx setting")
	_check(GameState.chapter == 7, "import lost chapter progress")
	_check(bool(GameState.flags.get("asuraJoined", false)), "import lost story flag")
	_check(GameState.has_save(), "import did not persist the formal save")


func _press_import(menu: Node) -> void:
	for caption in ["导入存档", "确认覆盖"]:
		for button in menu.find_children("*", "Button", true, false):
			if button.text == caption and button.is_visible_in_tree():
				button.pressed.emit()
				break


func _check_import_enters_scene() -> void:
	var main: Node = preload("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	for scenario in [[92, false, "德古拉大殿，我们终于到了。"], [93, true, "可．．可恶！我德古拉竟然会败在你们几个手里！"]]:
		GameState.clear_save()
		GameState.new_game()
		GameState.enter_room("gate-bailey", Vector2i(11, 35), false, 2)
		main._start_world()
		await get_tree().process_frame
		await get_tree().process_frame
		var world: Node = main.world
		var arrivals: Array[int] = []
		world.room_entered.connect(func(_room): arrivals.append(GameState.current_original_scene))
		var pre_import := FileAccess.get_file_as_string(GameState.slot_path(GameState.current_slot))
		var payload := GameState._build_save_payload()
		payload.current_room = "orig-66"
		payload.current_original_scene = scenario[0]
		payload.player_tile = [13, 16]
		payload.player_direction = "up"
		payload.flags = {"draculaDefeated": bool(scenario[1])}
		world._open_menu()
		var menu: Node = world._active_overlay
		if menu == null:
			_check(false, "could not open the real system menu")
			continue
		menu._nav_buttons["system"].pressed.emit()
		var transfer: TextEdit = menu.find_child("SaveTransferText", true, false)
		transfer.text = JSON.stringify(payload)
		_press_import(menu)
		await get_tree().process_frame
		await get_tree().process_frame
		_check(arrivals == [int(scenario[0])] and world.current_room_id == "orig-66"
			and world.player_tile == Vector2i(13, 16) and world.player_direction == "up",
			"import did not enter canonical scene %d exactly once" % scenario[0])
		var lines: Array = main.cutscene_lines
		_check(main.overlay_kind == "cutscene" and lines.any(func(line): return line.get("text", "") == scenario[2]),
			"import omitted the source entry CG for scene %d" % scenario[0])
		_check(not pre_import.is_empty() and FileAccess.get_file_as_string(GameState.slot_path(GameState.current_slot) + ".bak") == pre_import,
			"import scene %d wrote the entry checkpoint a second time" % scenario[0])
	await _check_import_same_room_collision(main)
	main.queue_free()
	await get_tree().process_frame


func _check_import_same_room_collision(main: Node) -> void:
	GameState.clear_save()
	GameState.new_game()
	GameState.enter_room("throne-antechamber", Vector2i(2, 10), false, 60)
	main._start_world()
	await get_tree().process_frame
	await get_tree().process_frame
	var world: Node = main.world
	var tile := Vector2i(1, 10)
	_check(not world._terrain_walkable(world.room, tile), "scene 60 must start with a west wall")
	var payload := GameState._build_save_payload()
	payload.current_original_scene = 67
	payload.player_tile = [tile.x, tile.y]
	world._open_menu()
	var menu: Node = world._active_overlay
	if menu == null:
		_check(false, "could not open the same-room collision test menu")
		return
	menu._nav_buttons["system"].pressed.emit()
	var transfer: TextEdit = menu.find_child("SaveTransferText", true, false)
	transfer.text = JSON.stringify(payload)
	_press_import(menu)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(GameState.current_original_scene == 67 and world.player_tile == tile and GameState.player_tile == tile
		and world._terrain_walkable(world.room, tile),
		"same-room import incorrectly applies the previous scene's wall")


func _check_load_failures() -> void:
	GameState.clear_save()
	_check(not GameState.load_game(), "load_game should fail when no save exists")
	_write_text(SAVE_PATH, "corrupt save without backup")
	_check(not GameState.load_game(), "load_game should fail when only a corrupt formal save exists")
	_check(GameState.has_save(), "has_save should only look at the formal save path")
	GameState.clear_save()
	var future := {
		"version": GameState.SAVE_VERSION + 1,
		"party": {
			"kong": {"level": 1, "xp": 0, "hp": 1, "mp": 1, "equipment": {}},
		},
	}
	_write_text(SAVE_PATH, JSON.stringify(future))
	_check(not GameState.load_game(), "load_game should reject a save from a newer version")
	_check(not FileAccess.file_exists(SAVE_TMP_PATH), "load should not leave a tmp file behind")


func _check_artifacts_cleared() -> void:
	_check(not FileAccess.file_exists(SAVE_PATH), "clear_save did not remove the formal save")
	_check(not FileAccess.file_exists(SAVE_BAK_PATH), "clear_save did not remove the backup save")
	_check(not FileAccess.file_exists(SAVE_TMP_PATH), "clear_save did not remove the tmp save")


func _write_text(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_check(false, "could not write test file: " + path)
		return
	file.store_string(text)
	file.close()


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)

func _check_invalid_imports() -> void:
	GameState.new_game()
	var path := GameState.slot_path(GameState.current_slot)
	var before := FileAccess.get_file_as_string(path)
	GameState.updated_at = 1
	GameState.export_save_json()
	_check(GameState.updated_at == 1, "export changed the last-save timestamp")
	var previous := GameState.gold
	for test in [
		["version", GameState.SAVE_VERSION + 0.5],
		["inventory", {"potion": -1}], ["equipment_bag", {"rod": 0.5}],
		["gold", -5], ["steps_taken", 0.5], ["player_tile", [1.5, 0]],
		["active_party", [12]], ["play_seconds", -1],
		["party.kong.hp", -1], ["party.kong.level", 1000000000],
		["party.kong.service_skills", [[]]], ["party.kong.equipment", {"weapon": {}}]
	]:
		var payload := GameState._build_save_payload().duplicate(true)
		var node := payload
		var keys := str(test[0]).split(".")
		for i in keys.size() - 1:
			node = node[keys[i]]
		node[keys[-1]] = test[1]
		var result := GameState.import_save_json(JSON.stringify(payload))
		_check(not result.ok and GameState.gold == previous and GameState.updated_at == 1
			and FileAccess.get_file_as_string(path) == before, "unsafe import: " + str(test[0]))
	var valid := GameState._build_save_payload()
	valid["active_party"] = ["kong", "kong"]
	_check(GameState.import_save_json(JSON.stringify(valid)).ok and GameState.active_party == ["kong"],
		"duplicate active members survived import")
