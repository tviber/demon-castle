extends Node

const MAIN = preload("res://scenes/main.tscn")
const MAP_PANEL = preload("res://scripts/exploration/map_panel.gd")
const BATTLE = preload("res://scenes/battle.tscn")
const SHOP = preload("res://scripts/exploration/shop_overlay.gd")
const NPC_SERVICE = preload("res://scripts/exploration/npc_service_overlay.gd")

var _failures: Array[String] = []
var _main: Node
var _world: Node


func _ready() -> void:
	var profile := OS.get_environment("DEMON_CASTLE_TEST_PROFILE")
	var project_name := str(ProjectSettings.get_setting("application/config/name", ""))
	if profile.is_empty() or project_name != profile or not profile.begins_with("DCRegression-"):
		push_error("Run issue_2_regression through tests/run_issue_2_regression.sh; it writes save files.")
		get_tree().quit(2)
		return
	get_tree().create_timer(25.0).timeout.connect(_watchdog)
	preload("res://tests/world_rules_probe.gd").new().run(_check)
	_slot_isolation()
	GameState.new_game()
	_main = MAIN.instantiate()
	add_child(_main)
	await get_tree().process_frame
	_main._start_world()
	await get_tree().process_frame
	_world = _main.world
	if _world == null:
		_check(false, "main did not create an exploration world")
	else:
		await _doors()
		await _hut_variant()
		await _map_and_world_input()
		await _source_variant_scenes()
	await _services()
	await _secret_book_gate()
	await _battle_target()
	if _world != null:
		await _map_scenery_depth()
	if _failures.is_empty():
		print("ISSUE_2_REGRESSION_OK")
	else:
		for failure in _failures:
			push_error("ISSUE_2_REGRESSION_FAIL: " + failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _slot_isolation() -> void:
	for slot in range(3):
		GameState.delete_slot(slot)
	GameState.new_game()
	var old_path := "user://blood_summon_save.json"
	_check(GameState.slot_path(0) == old_path, "slot 0 no longer uses legacy path")
	for slot in range(3):
		GameState.gold = 101 + slot
		GameState.play_seconds = 41.0 + slot
		if slot == 1:
			GameState.start_mission("1")
		if slot == 2:
			GameState.complete_mission("1")
		_check(GameState.save_slot(slot), "could not write test slot %d" % slot)
	for slot in range(3):
		var summary := GameState.slot_summary(slot)
		_check(bool(summary.get("exists", false)) and int(summary.get("gold", -1)) == 101 + slot, "wrong summary for slot %d" % slot)
		_check(not str(summary.get("room_name", "")).is_empty() and not summary.get("heroes", []).is_empty(), "slot %d lacks room and hero metadata" % slot)
		_check(float(summary.get("play_seconds", 0.0)) == 41.0 + slot, "slot %d lacks play time" % slot)
		_check(GameState.load_slot(slot) and GameState.current_slot == slot, "loading slot %d did not select it" % slot)
		_check(GameState.mission_state("1") == slot, "slot %d shared mission state with another slot" % slot)
	_check(GameState.load_slot(1), "selecting slot 1 for autosave failed")
	GameState.gold = 225
	_check(GameState.save_game(), "autosave of selected slot failed")
	_check(GameState.slot_summary(0).get("gold") == 101 and GameState.slot_summary(2).get("gold") == 103, "autosave overwrote an inactive slot")
	_check(GameState.slot_summary(1).get("gold") == 225, "autosave missed the selected slot")
	var corrupt := FileAccess.open(GameState.slot_path(1), FileAccess.WRITE)
	if corrupt != null:
		corrupt.store_string("{corrupt}")
		corrupt.close()
		_check(GameState.load_game() and GameState.current_slot == 1 and GameState.gold == 102,
			"Continue did not prefer the selected slot backup")
	else:
		_check(false, "couldn't simulate corruption")
	var truncated := FileAccess.open(GameState.slot_path(1), FileAccess.WRITE)
	if truncated != null:
		truncated.store_string('{"version":3,"party":{"kong":{}}}')
		truncated.close()
		_check(bool(GameState.slot_summary(1).get("recovered", false)),
			"syntactically valid but truncated v3 did not report backup recovery")
		_check(GameState.load_slot(1) and GameState.gold == 102 and GameState.party["kong"].has("hp"),
			"truncated v3 was accepted instead of recovering the intact backup")
	else:
		_check(false, "could not exercise truncated v3 recovery")

	GameState.delete_slot(1)
	_check(not GameState.load_slot(1) and not bool(GameState.slot_summary(1).get("exists")), "deleted slot still loads")

	# Give the two recoverable legacy slots distinct timestamps; their initial
	# writes can land in the same second.
	for slot in [0, 2]:
		var path := GameState.slot_path(slot)
		var payload: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		payload["updated_at"] = 100 + slot
		var fixture := FileAccess.open(path, FileAccess.WRITE)
		fixture.store_string(JSON.stringify(payload))
		fixture.close()
	var original_save := FileAccess.get_file_as_string(old_path)
	_check(GameState.load_game() and GameState.current_slot == 2 and GameState.gold == 103,
		"Continue did not recover the newest readable legacy save")
	_check(FileAccess.get_file_as_string(GameState.SLOT_SELECTION_PATH).strip_edges() == "2",
		"Continue did not persist the recovered legacy slot")
	GameState.gold = 777
	_check(GameState.save_game() and GameState.slot_summary(2).get("gold") == 777,
		"quick save did not write the recovered journey")
	_check(FileAccess.get_file_as_string(old_path) == original_save and not FileAccess.file_exists(GameState.slot_path(1)),
		"recovering a legacy save touched an inactive journey")
	_check(GameState.load_slot(0) and GameState.gold == 101 and GameState.any_slot_saved(), "deleting slot 1 affected its neighbor")


func _lock_fixture(flag: String) -> Dictionary:
	# The flag and original trigger are fixed provenance. Derive the runtime
	# tile from that record so room renames don't create unrelated test failures.
	var rooms: Dictionary = DataDB.rooms_walk
	for id in rooms:
		var room_data: Dictionary = DataDB.room(str(id))
		for exit in room_data.get("exits", []):
			if str(exit.get("unlock", {}).get("flag", "")) == flag:
				return {"room": str(id), "exit": exit}
	return {}


func _doors() -> void:
	var wood_key := str(DataDB.original_item_target(20).get("target_id", ""))
	var cross := str(DataDB.original_item_target(38).get("target_id", ""))
	_check(not wood_key.is_empty() and not cross.is_empty(), "original wood key and cross did not resolve")
	for trigger in [14, 9]:
		var flag := "door-wood-%d" % trigger
		var fixture := _lock_fixture(flag)
		if fixture.is_empty():
			_check(false, "no world exit for " + flag)
			continue
		var door: Dictionary = fixture["exit"]
		await _stand_at_lock(str(fixture["room"]), door)
		if trigger == 14:
			GameState.inventory.erase(wood_key)
			var before: Dictionary = GameState.flags.duplicate(true)
			var bag: Dictionary = GameState.inventory.duplicate(true)
			_check(not _step_into_lock(door), "wood door opened without its key")
			_check(GameState.flags == before and GameState.inventory == bag, "blocked door changed flags or inventory")
			GameState.inventory[wood_key] = 1
		await _open_door(door, "木门已打开。")
		_check(_step_into_lock(door), "wood key failed at " + flag)
		_check(bool(GameState.flags.get(flag, false)) and GameState.item_count(wood_key) == 1, "wood lock did not persist or consumed reusable key")
		await _settle_world()
	if GameState.save_game() and GameState.load_game():
		_check(bool(GameState.flags.get("door-wood-14", false)) and bool(GameState.flags.get("door-wood-9", false)), "wood door flags did not survive reload")
	else:
		_check(false, "could not round-trip door flags")
	var fixture := _lock_fixture("door-cross-66")
	if fixture.is_empty():
		_check(false, "no world exit for door-cross-66")
		return
	var door: Dictionary = fixture["exit"]
	await _stand_at_lock(str(fixture["room"]), door)
	GameState.inventory.erase(cross)
	var before: Dictionary = GameState.flags.duplicate(true)
	_check(not _step_into_lock(door) and GameState.flags == before, "cross door opened or set flags without a cross")
	GameState.inventory[cross] = 1
	_check(_world._room_renderer._drawn_cells.is_empty(), "stairs appeared before the seal opened")
	await _open_door(door, "封印已解除。")
	_check(_world._room_renderer._drawn_cells.size() == 8, "cross did not reveal source stairs")
	_check(_step_into_lock(door) and GameState.item_count(cross) == 0 and bool(GameState.flags.get("door-cross-66", false)), "cross door did not consume exactly one cross and persist its trigger")
	await _settle_world()
	_check(GameState.save_game() and GameState.load_game(), "couldn't round-trip cross door")
	await _stand_at_lock(str(fixture["room"]), door)
	_check(_world._room_renderer._drawn_cells.size() == 8, "stairs lost on return after reload")
	_check(_step_into_lock(door) and GameState.item_count(cross) == 0, "saved cross door required another cross")
	await _settle_world()

	# The tower gate fills two walkable cells, including the approach from above.
	GameState.inventory.erase("bone-key")
	_world._activate_room("orig-32", Vector2i(8, 9), "down", false, false, false, false)
	await get_tree().process_frame
	_world._try_step("down")
	_check(not _world._moving and _world._marker_layer.has_node("door-iron-6"), "tower gate missing on reverse approach")
	_world._activate_room("orig-32", Vector2i(8, 12), "up", false, false, false, false)
	await get_tree().process_frame
	_world._try_step("up")
	_check(not _world._moving, "tower gate did not stop the forward approach")
	GameState.inventory["bone-key"] = 1
	_world._try_step("up")
	_check(GameState.player_tile == Vector2i(8, 12) and _world._hud.is_message_open()
		and _world._hud.dialogue.body.text == "铁门已打开。", "internal gate skipped opening dialog")
	_world._hud.close_message()
	_check(_world._transitioning, "tower gate lost its animation after rebuilding markers")
	await _settle_world()
	_world._try_step("up")
	await _settle_world()
	_check(GameState.player_tile == Vector2i(8, 11) and GameState.item_count("bone-key") == 1
		and not _world._marker_layer.has_node("door-iron-6"), "internal gate remained blocked or consumed key")

	var time_fixture := _lock_fixture("door-magic-83")
	_check(not time_fixture.is_empty(), "late original magic door missing")
	if not time_fixture.is_empty():
		var late_door: Dictionary = time_fixture["exit"]
		var into: Array = late_door.get("tile", [-1, -1])
		var target := Vector2i(int(into[0]), int(into[1]))
		var original_magic := str(DataDB.original_item_target(22).get("target_id", ""))
		GameState.inventory[original_magic] = 1
		await _stand_at_lock(str(time_fixture["room"]), late_door)
		_check(_world._is_tile_walkable_in(_world.room, target),
			"a blocking prop still covers the Time Gate magic door")
		await _open_door(late_door, "魔法门已打开。")
		_world._try_step(str(late_door.get("direction", "up")))
		await get_tree().create_timer(0.65).timeout
		await _settle_world()
		_check(_world.current_room_id == "orig-71" and GameState.item_count(original_magic) == 1,
			"physically crossing the scene-108 magic door failed or consumed the key")


func _open_door(door: Dictionary, message: String) -> void:
	var origin := GameState.current_room
	var approach := GameState.player_tile
	var steps := GameState.steps_taken
	var flag := str(door["unlock"]["flag"])
	var direction: String = _world._exit_step_direction(door)
	var action := "move_" + direction
	Input.action_press(action)
	_world._try_step(direction, true)
	_check(_world._hud.is_message_open() and _world._hud.dialogue.body.text == message, "wrong door dialog: " + flag)
	_check(not _world._moving and not _world._transitioning and not _step_into_lock(door), "early crossing: " + flag)
	_world._hud.close_message(true)
	_check(_world._transitioning and not _world._can_accept_world_input(), "missing opening animation: " + flag)
	await _settle_world()
	await get_tree().process_frame
	_check(not _world._moving and origin == GameState.current_room and approach == GameState.player_tile and steps == GameState.steps_taken,
		"holding the direction crossed the newly opened door: " + flag)
	_check(not _world._marker_layer.has_node(flag), "open door still visible: " + flag)
	Input.action_release(action)
	await get_tree().process_frame


func _stand_at_lock(room_id: String, door: Dictionary) -> void:
	var raw: Array = door.get("spawn_tile", [-1, -1])
	_world._activate_room(room_id, Vector2i(int(raw[0]), int(raw[1])), "down", false, false, false, false)
	await get_tree().process_frame
	await _settle_world()


func _step_into_lock(door: Dictionary) -> bool:
	var raw: Array = door.get("tile", [-1, -1])
	return bool(_world._handle_exit_at(Vector2i(int(raw[0]), int(raw[1])), _world._exit_step_direction(door)))


func _settle_world() -> void:
	for _i in range(40):
		if _world._can_accept_world_input():
			return
		if not _main.cutscene_lines.is_empty():
			_main._finish_cutscene()
		await get_tree().create_timer(0.05).timeout


func _hut_variant() -> void:
	_check(DataDB.room("orig-104").is_empty() and DataDB.room("orig-107").is_empty(), "shop scene variants became duplicate physical rooms")
	_world._activate_room("clock-bridge", Vector2i(-1, -1), "north", false, false, false, false)
	var variant_door: Dictionary = {}
	for raw in _world.room.get("exits", []):
		if int(raw.get("target_scene", -1)) == 104:
			variant_door = raw
			break
	if variant_door.is_empty():
		_check(false, "clock bridge lost the original entrance to hut scene 104")
		return
	await _stand_at_lock("clock-bridge", variant_door)
	if not _step_into_lock(variant_door):
		_check(false, "clock bridge could not enter hut scene 104")
		return
	await _settle_world()
	_check(_world.current_room_id == "orig-50", "hut scene 104 did not use the shared physical room")
	if not DataDB.has_method("active_scene_for_room"):
		_check(false, "runtime cannot query the active hut variant")
		return
	_check(int(DataDB.call("active_scene_for_room", "orig-50")) == 104, "clock bridge arrival did not activate the original 104 scene")
	await _hut_depth()
	var purchases: Dictionary = DataDB.shop_stock_for_room("orig-50", 104, "scene-104-potions")
	var early: Dictionary = DataDB.shop_stock_for_room("orig-50", 50, "scene-50-potions")
	var large_potion := str(DataDB.original_item_target(7).get("target_id", ""))
	_check(not large_potion.is_empty() and large_potion in purchases.get("items", []) and not large_potion in early.get("items", []), "hut variant 104 stock leaked into the early scene 50 stock")
	_check(GameState.save_game() and GameState.load_game() and int(DataDB.call("active_scene_for_room", "orig-50")) == 104, "hut scene variant did not survive reload")


func _hut_depth() -> void:
	var asura := _world._marker_layer.get_node_or_null("asura") as Sprite2D
	_check(asura != null, "missing Asura at the hut")
	if asura == null:
		return
	var player: Node2D = _world._player
	_check(asura.position == _world._tile_center(Vector2i(2, 8)), "Asura is not sorted at his ground tile")
	for layer: Node2D in [_world, _world._marker_layer, _world._roam_layer]:
		_check(layer.y_sort_enabled, "isolated depth group: " + str(layer.name))
	for node: Node2D in [player, _world._marker_layer, _world._roam_layer, asura]:
		_check(node.z_index == 0, "fixed depth overrides feet: " + str(node.name))
	if DisplayServer.get_name() == "headless":
		return
	# Compare overlapping artwork shared by both poses, not the actor names or tree order.
	var saved := player.position
	for side in [-1, 0, 1]:
		player.position = asura.position + Vector2(0, side * _world.tile_size)
		_world._camera.position = player.position
		_world._camera.reset_smoothing()
		await get_tree().process_frame
		var front: Node2D = asura if side < 0 else player
		var back: Node2D = player if side < 0 else asura
		await RenderingServer.frame_post_draw
		var both := get_viewport().get_texture().get_image()
		back.hide()
		await RenderingServer.frame_post_draw
		var foreground := get_viewport().get_texture().get_image()
		front.hide()
		await RenderingServer.frame_post_draw
		var empty := get_viewport().get_texture().get_image()
		back.show()
		await RenderingServer.frame_post_draw
		var background := get_viewport().get_texture().get_image()
		front.show()
		var overlap := 0
		var correct := 0
		var center := Vector2i(back.get_global_transform_with_canvas().origin)
		var area := Rect2i(center - Vector2i(24, 24), Vector2i(48, 56)).intersection(Rect2i(Vector2i.ZERO, both.get_size()))
		for y in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				var a := foreground.get_pixel(x, y)
				var b := background.get_pixel(x, y)
				var ground := empty.get_pixel(x, y)
				if a != b and a != ground and b != ground:
					overlap += 1
					if both.get_pixel(x, y) == a:
						correct += 1
		print("HUT_DEPTH ", front.name, " in front: ", correct, "/", overlap)
		_check(overlap > 20 and correct > overlap * 0.6, "wrong front actor %s: %d/%d" % [front.name, correct, overlap])
	player.position = saved
	_world._camera.position = saved
	_world._camera.reset_smoothing()


func _map_scenery_depth() -> void:
	var cases := [
		["orig-46", 46, Vector2i(15, 8), Vector2i(15, 9), "gold-lamp_15_9"],
		["catacomb-cistern", 14, Vector2i(10, 8), Vector2i(10, 8), "gold-lamp_10_9"],
		["orig-40", 40, Vector2i(7, 18), Vector2i(7, 18), "altar-candle_7_22"],
	]
	for fixture: Array in cases:
		_world._activate_room(fixture[0], fixture[2], "down", false, false, false, false, fixture[1])
		await get_tree().process_frame
		_world.debug_suppress_wandering = true
		_world._spawn_roam_monsters()
		_check(_world.player_tile == fixture[2], "scenery fixture relocated: " + str(fixture))
		var layer := _world.get_node_or_null("RoomScenery") as Node2D
		var prop := layer.get_node_or_null(fixture[4]) as Node2D if layer != null else null
		_check(prop != null and layer.y_sort_enabled and layer.z_index == 0, "missing sorted scenery: " + str(fixture))
		if prop == null:
			continue
		var top := prop.get_child(0) as Sprite2D
		var side := int(_world.tile_size)
		_check(top.texture.get_image().get_pixel(0, 0).a == 0.0 and
			top.texture.get_image().get_pixel(side / 2, side / 2).a == 1.0,
			"lamp mask edits background or loses center: " + str(fixture))
		if fixture[2] != fixture[3]:
			await _press_map_key(KEY_DOWN)
			await _settle_world()
			_check(_world.player_tile == fixture[3], "laboratory lamp changed the actual walkable lane")
			await _press_map_key(KEY_DOWN)
			await _settle_world()
			_check(_world.player_tile == fixture[3], "laboratory lamp base no longer blocks by map geometry")
			if DisplayServer.get_name() != "headless":
				await _expect_lamp_pixels(prop, top)
			var source: Texture2D = _world._room_sprite.texture
			var swapped := source.duplicate()
			var cells: PackedInt32Array = source.layout.duplicate()
			cells[1 + 9 * cells[0] + 15] = cells[1]
			swapped.layout = cells
			layer.rebuild(_world.room, swapped)
			_check(layer.get_node_or_null(fixture[4]) == null, "stale scenery must not cover changed layout tiles")
			layer.rebuild(_world.room, source)
			_check(layer.get_node_or_null(fixture[4]) != null, "restoring the baked chain restores scenery")
		_world.debug_suppress_wandering = false


func _expect_lamp_pixels(prop: Node2D, top: Sprite2D) -> void:
	var player: Node2D = _world._player
	var original := player.position
	var side := int(_world.tile_size)
	# The exact screenshot position is followed by a synthetic lower-depth
	# pose. The lamp's base tile itself remains non-walkable.
	for south: bool in [false, true]:
		player.position = prop.position + Vector2(0, 1) if south else original
		_world._camera.position = player.position
		_world._camera.reset_smoothing()
		await get_tree().process_frame
		var corner := Vector2i(top.get_global_transform_with_canvas().origin) - Vector2i.ONE * (side / 2)
		await RenderingServer.frame_post_draw
		var combined := get_viewport().get_texture().get_image()
		prop.hide()
		await RenderingServer.frame_post_draw
		var no_scenery := get_viewport().get_texture().get_image()
		player.hide()
		await RenderingServer.frame_post_draw
		var empty := get_viewport().get_texture().get_image()
		player.show()
		prop.show()
		var mask := top.texture.get_image()
		var area := Rect2i(corner, Vector2i.ONE * side).intersection(Rect2i(Vector2i.ZERO, combined.get_size()))
		var covered := 0
		var uncovered := 0
		var wrong := 0
		for y in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				var back := empty.get_pixel(x, y)
				var hero := no_scenery.get_pixel(x, y)
				if hero == back:
					continue
				var pixel := combined.get_pixel(x, y)
				if mask.get_pixel(x - corner.x, y - corner.y).a > 0.0 and not south:
					covered += 1
					wrong += int(pixel != back)
				else:
					uncovered += 1
					wrong += int(pixel != hero)
		print("LAMP_DEPTH south=", south, " hidden=", covered, " visible=", uncovered, " wrong=", wrong)
		_check(wrong <= 3 and uncovered > 20 and (south or covered > 20), "scenery/depth mismatch")
	player.position = original
	_world._camera.position = original
	_world._camera.reset_smoothing()


func _press_map_key(code: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = pressed
		get_viewport().push_input(event, true)
		await get_tree().process_frame


func _map_and_world_input() -> void:
	for room: Dictionary in DataDB.rooms_walk.values():
		for scene in room["source_scenes"]:
			var region := MAP_PANEL.region_for(int(scene))
			_check(MAP_PANEL.FIRST.has(region) != MAP_PANEL.SECOND.has(region),
				"scene %d must resolve to exactly one map page" % int(scene))
	for page in [MAP_PANEL.FIRST, MAP_PANEL.SECOND]:
		var occupied: Array[Rect2] = []
		for parts: Array in page.values():
			for rect: Rect2 in parts:
				for other in occupied:
					_check(not rect.intersects(other), "overlapping map rooms")
				occupied.append(rect)
	_check(MAP_PANEL.SECOND[42].size() == 4 and MAP_PANEL.region_for(31) == 12,
		"multipart middle hall or grouped dungeon was split")
	_check(MAP_PANEL.SECOND.has(MAP_PANEL.region_for(103)) and MAP_PANEL.FIRST.has(MAP_PANEL.region_for(14)),
		"bedroom variants resolved by physical map instead of scene")
	await _settle_world()
	await _press_map_key(KEY_ENTER)
	var map_overlay: Variant = _world._active_overlay
	if not (map_overlay is Control) or not map_overlay.has_method("handle_back"):
		_check(false, "exploration did not open MapScreen")
		return
	_check(not _world._can_accept_world_input(), "opening map leaked input to world")
	_check(map_overlay._here == 104 and not map_overlay._upper, "wrong memory hut entrance")
	map_overlay._lit = true
	_check(map_overlay._region_color(104, 0) == Color.RED and map_overlay._region_color(50, 0) == MAP_PANEL.HUT,
		"current hut must flash independently of its other entrances")
	map_overlay._blink()
	_check(map_overlay._region_color(104, 0) == MAP_PANEL.HUT, "blink did not restore green room")
	await _press_map_key(KEY_KP_1)
	_check(_world._can_accept_world_input(), "closing map did not restore exploration controls")
	_world._activate_room("orig-42", Vector2i(-1, -1), "up", false, false, false, false, 42)
	await _press_map_key(KEY_1)
	map_overlay = _world._active_overlay
	if map_overlay != null:
		_check(map_overlay._upper and map_overlay._here == 42, "middle hall opened wrong map page")
		map_overlay._lit = true
		for index in 4:
			_check(map_overlay._region_color(42, index) == Color.RED, "middle hall pulse must cover all four parts")
		await _press_map_key(KEY_ENTER)
	else:
		_check(false, "1 did not open the map")
	_check(_world._can_accept_world_input(), "confirm did not return to exploration")
	var start: Vector2i = _world.player_tile
	await _press_map_key(KEY_TAB)
	if _world._active_overlay != null:
		await _press_map_key(KEY_LEFT)
		_check(not _world._active_overlay._upper and _world.player_tile == start, "paging moved the player")
		await _press_map_key(KEY_ESCAPE)
	else:
		_check(false, "Tab did not open the map")
	_check(_world._can_accept_world_input(), "Esc did not close the map")
	_world._hud.show_message("海伦", "地图")
	await _press_map_key(KEY_1)
	_check(_world._hud.is_message_open() and not _world._overlay_open, "map shortcut stole dialogue input")
	await _press_map_key(KEY_ENTER)
	_check(_world._can_accept_world_input() and _world.player_tile == start, "dialogue confirm leaked to the world")
	_world.set_world_paused(true)
	get_node("/root/MapScreen").call("open_map", _world, _world.current_room_id)
	await get_tree().process_frame
	var nested: Variant = _world._active_overlay
	if nested != null and nested.has_method("handle_back"):
		nested.handle_back()
		await get_tree().process_frame
	_check(_world._paused and not _world._can_accept_world_input(), "map closure incorrectly unpaused an already-paused world")
	_world.set_world_paused(false)


func _source_variant_scenes() -> void:
	for scene in [113, 114, 115]:
		GameState.new_game()
		_world._activate_room("orig-74", Vector2i(-1, -1), "down", false, false, false, false, scene)
		var variant: Dictionary = DataDB.room("orig-74")
		var dread_count := 0
		var dragon_count := 0
		var book_ids: Array[String] = []
		for raw in variant.get("interactables", []):
			if not (raw is Dictionary):
				continue
			var item: Dictionary = raw
			if str(item.get("encounter", "")) == "event-dread-lord":
				dread_count += 1
			if str(item.get("id", "")) == "time-gate-dragon-knight":
				dragon_count += 1
			var chest_value: Variant = item.get("chest", {})
			if chest_value is Dictionary:
				var loot: Dictionary = chest_value.get("loot", {})
				var items: Dictionary = loot.get("items", {})
				for book_id in items:
					book_ids.append(str(book_id))
		var event: Dictionary = variant.get("event", {})
		match scene:
			113:
				_check(dread_count == 5 and dragon_count == 0 and event.is_empty(),
					"scene 113 should keep five Dread Lord contact tiles and no later guardian")
				_check_dread_lord_footprint(variant)
			114:
				_check(dread_count == 0 and dragon_count == 0 and str(event.get("flag", "")) == "timeGateDukeDefeated",
					"scene 114 should show only the duke boss event")
				_check(book_ids.has("orig-book-27") and book_ids.has("orig-book-28"),
					"scene 114 lost its variant magic-book chests")
			115:
				_check(dread_count == 0 and dragon_count == 1 and event.is_empty(),
					"scene 115 should show the dragon without the duke event")
				_check(book_ids.has("orig-book-29") and book_ids.has("orig-book-30"),
					"scene 115 lost its variant magic-book chests")


func _check_dread_lord_footprint(variant: Dictionary) -> void:
	var markers: Node = _world._marker_layer
	var actor := markers.get_node_or_null("Encounter_time-gate-dread-lords") as Node2D
	_check(actor != null and actor.visible and markers.find_children("Encounter_time-gate-dread-lord*", "Node2D", false, false).size() == 1,
		"five contacts must render just one Dread Lord")
	var scale_value: float = _world.tile_size
	if actor != null:
		var sprite := actor.get_node_or_null("EncounterSprite") as Sprite2D
		_check(sprite != null, "missing Dread Lord art")
		if sprite != null:
			var art_size := sprite.texture.get_size() * sprite.scale
			_check(is_equal_approx(art_size.x, 5.0 * scale_value) and art_size.y > 4.0 * scale_value,
				"Dread Lord art should span five columns and grow upward")
			_check(actor.position.is_equal_approx(Vector2(7.5, 9.0) * scale_value)
				and is_zero_approx(sprite.position.y + art_size.y * 0.5) and actor.z_index == 0,
				"Dread Lord feet must align with the bottom contact edge")
	var rules: RefCounted = _world._rules
	var saved_tile := GameState.player_tile
	var saved_direction := GameState.player_direction
	for x in range(5, 10):
		rules.bind_room(variant, Vector2i(x, 9), "up")
		var step: Dictionary = rules.step("up")
		var hit: Dictionary = step.get("hit", {})
		var encounter: Dictionary = hit.get("data", {})
		_check(step.get("kind") == "interaction" and hit.get("tile") == Vector2i(x, 8)
			and encounter.get("encounter") == "event-dread-lord" and encounter.get("visit_group") == "time-gate-dread-lords",
			"Dread Lord no longer triggers from below on column %d" % x)
	GameState.visit_flags["time-gate-dread-lords"] = true
	_world._room_renderer.refresh_encounter_markers()
	_check(actor == null or not actor.visible, "defeat left the grouped actor visible")
	for x in range(5, 10):
		_check(rules.interaction_at(variant, Vector2i(x, 8)).is_empty(), "victory left a blocked contact tile")
	GameState.visit_flags.erase("time-gate-dread-lords")
	_world._room_renderer.refresh_encounter_markers()
	_check(actor == null or actor.visible, "clearing the visit flag did not restore the grouped actor")
	rules.bind_room(_world.room, saved_tile, saved_direction)


func _services() -> void:
	GameState.new_game()
	_world._activate_room("orig-50", Vector2i(-1, -1), "down", false, false, false, false, 50)
	for exact_tile in [Vector2i(5, 4), Vector2i(6, 4)]:
		var match: Dictionary = _world._interaction_at(exact_tile)
		_check(match.get("tile", Vector2i(-1, -1)) == exact_tile and match.get("type") == "npc",
			"an adjacent service intercepted the exact tile " + str(exact_tile))
	var director := get_node_or_null("/root/MissionDirector")
	if director == null:
		_check(false, "MissionDirector not registered")
	else:
		_world._activate_room("gate-hall", Vector2i(-1, -1), "down", false, false, false, false)
		_check(GameState.mission_state("1") == 1, "scene 7 did not start the fairy mission")
		_world._activate_room("catacomb-ossuary", Vector2i(-1, -1), "down", false, false, false, false)
		var before: Dictionary = GameState.missions.duplicate(true)
		var cancelled: Dictionary = director.call("commit_npc", "npc-s015-01", -1)
		_check(not bool(cancelled.get("ok", false)) and GameState.missions == before, "cancelled fairy choice changed missions")
		var result: Dictionary = director.call("commit_npc", "npc-s015-01", 0)
		_check(bool(result.get("ok", false)) and GameState.mission_state("1") == 2 and GameState.mission_state("2") == 1, "one fairy choice did not complete mission 1 and start mission 2 together")
		var wood_key := str(DataDB.original_item_target(20).get("target_id", ""))
		_world._activate_room("gallery-portrait-hall", Vector2i(-1, -1), "down", false, false, false, false)
		_check(not wood_key.is_empty() and GameState.item_count(wood_key) == 1, "scene 25 did not grant the original wood key after the escort")
		_world._activate_room("gallery-portrait-hall", Vector2i(-1, -1), "down", false, false, false, false)
		_check(GameState.item_count(wood_key) == 1, "reentering scene 25 duplicated the wood key")
		_check_upgrade(director)
		_check_synthesis(director)
		_world._activate_room("orig-50", Vector2i(-1, -1), "down", false, false, false, false, 50)
		GameState.gold = 321
		var save_result: Dictionary = director.call("commit_npc", "npc-s050-00", 0)
		_check(bool(save_result.get("ok", false)) and int(GameState.slot_summary(GameState.current_slot).get("gold", -1)) == 321,
			"save fairy script option did not write the active save slot")
		_world._activate_room("orig-40", Vector2i(-1, -1), "down", false, false, false, false, 40)
		var ice_book := str(DataDB.original_item_target(28).get("target_id", ""))
		GameState.inventory.erase(ice_book)
		var book_result: Dictionary = director.call("commit_npc", "npc-s040-04", 0)
		_check(bool(book_result.get("ok", false)) and GameState.item_count(ice_book) == 1,
			"original scene 40 ice-book source was not connected to an NPC service")
		var intro := NPC_SERVICE.new()
		GameState.flags.erase("original-event-12")
		var escort: Dictionary = DataDB.original_npc("npc-s015-01")
		_check("你们可以把我安全送回去吗" in intro._intro(escort).text,
			"guarded escort request is missing from the fairy introduction")
		GameState.flags["original-event-13"] = true
		var librarian: Dictionary = DataDB.original_npc("npc-s025-02")
		var library_intro := str(intro._intro(librarian).text)
		_check("长桌子" in library_intro and not "同伴不见了" in library_intro,
			"guarded rescued-library hint is missing from the fairy introduction")
		intro.free()
		GameState.new_game()
		GameState.flags["original-event-12"] = true
		_world._activate_room("gallery-portrait-hall", Vector2i(-1, -1), "down", false, false, false, false, 25)
		_check(_world._hud.is_message_open() and "这里就是藏书馆" in _world._hud.dialogue.body.text,
			"library introduction did not precede the escort reward")
		_world._hud.advance_message()
		_check("谢谢你们送我回来" in _world._hud.dialogue.body.text, "escort reward dialogue was discarded")
		_world._hud.close_message()
		await get_tree().process_frame
		if _world._hud._toast_tween != null and _world._hud._toast_tween.is_valid():
			_world._hud._toast_tween.kill()
		_world._hud._toast_queue.clear()
		_world._hud._toast_showing = false
		_world._hud._toast_panel.visible = false
		_world._hud.show_toast("toast one", "gold", 0.8)
		_world._hud.show_toast("toast two", "rose", 0.8)
		await get_tree().create_timer(0.4).timeout
		_check(_world._hud._toast_label.text == "toast one", "queued toast replaced the active message")
		await get_tree().create_timer(0.85).timeout
		_check(_world._hud._toast_label.text == "toast two" and _world._hud._toast_showing,
			"queued toast was not shown after the active message")
	_check_shop()


func _secret_book_gate() -> void:
	GameState.new_game()
	_world._activate_room("gallery-portrait-hall", Vector2i(-1, -1), "down", false, false, false, false, 25)
	var door: Dictionary = {}
	for raw in _world.room.get("exits", []):
		if raw is Dictionary and str(raw.get("room", "")) == "gallery-sanctum":
			door = raw
			break
	if door.is_empty():
		_check(false, "library secret-room exit is missing")
		return
	var director := get_node_or_null("/root/MissionDirector")
	var book_id := str(DataDB.original_item_target(39).get("target_id", ""))
	var tile: Array = door.get("tile", [-1, -1])
	var target := Vector2i(int(tile[0]), int(tile[1]))
	_world.player_tile = Vector2i(17, 7)
	_check(not _world._handle_exit_at(target, _world._exit_step_direction(door)) and GameState.current_room == "gallery-portrait-hall",
		"library secret room opened before returning the alchemy book")
	GameState.inventory[book_id] = 1
	var result: Dictionary = director.call("commit_npc", "npc-s025-06", 0)
	_check(bool(result.get("ok", false)) and GameState.flags.get("original-event-80", false) and GameState.item_count(book_id) == 0,
		"returning the alchemy book did not trigger the shelf secret")
	_world.player_tile = Vector2i(17, 7)
	_check(_world._handle_exit_at(target, _world._exit_step_direction(door)),
		"library secret room stayed locked after the shelf event")
	await _settle_world()
	_check(GameState.current_room == "gallery-sanctum", "opened secret door did not enter the hidden room")


func _check_upgrade(director: Node) -> void:
	var from_id := str(DataDB.original_item_target(54).get("target_id", ""))
	var to_id := str(DataDB.original_item_target(55).get("target_id", ""))
	var crystal_id := str(DataDB.original_item_target(23).get("target_id", ""))
	if from_id.is_empty() or to_id.is_empty() or crystal_id.is_empty():
		_check(false, "original enhancement ingredients/output did not resolve")
		return
	GameState.equipment_bag[from_id] = 1
	GameState.inventory[crystal_id] = 1
	GameState.start_mission("4")
	_world._activate_room("gallery-mirror-hall", Vector2i(-1, -1), "down", false, false, false, false)
	GameState.gold = 499
	var inventory_before: Dictionary = GameState.inventory.duplicate(true)
	var equipment_before: Dictionary = GameState.equipment_bag.duplicate(true)
	var failure: Dictionary = director.call("commit_npc", "npc-s023-01", 0)
	_check(not bool(failure.get("ok", false)) and GameState.gold == 499 and GameState.inventory == inventory_before and GameState.equipment_bag == equipment_before and GameState.mission_state("4") == 1, "failed enhancement spent materials or completed the mission")
	GameState.gold = 500
	var success: Dictionary = director.call("commit_npc", "npc-s023-01", 0)
	_check(bool(success.get("ok", false)) and GameState.gold == 0 and GameState.item_count(crystal_id) == 0 and GameState.owns_equipment(to_id) and not GameState.owns_equipment(from_id) and GameState.mission_state("4") == 2, "successful enhancement did not consume its exact recipe and finish mission 4")


func _check_synthesis(director: Node) -> void:
	var ingredients: Dictionary = {}
	for original_id in [44, 46, 48, 50, 34, 35, 36]:
		var resolved := DataDB.original_item_target(original_id)
		var target_id := str(resolved.get("target_id", ""))
		if target_id.is_empty():
			_check(false, "synthesis cannot resolve original ingredient %d" % original_id)
			return
		ingredients[target_id] = str(resolved.get("kind", ""))
	var output_id := str(DataDB.original_item_target(41).get("target_id", ""))
	if output_id.is_empty():
		_check(false, "synthesis cannot resolve original output 41")
		return
	_world._activate_room("orig-46", Vector2i(-1, -1), "down", false, false, false, false)
	GameState.gold = 10000
	for id in ingredients:
		if ingredients[id] == "equipment":
			GameState.equipment_bag[id] = 1
		else:
			GameState.inventory[id] = 1
	var missing := str(DataDB.original_item_target(36).get("target_id", ""))
	GameState.inventory.erase(missing)
	var items_before: Dictionary = GameState.inventory.duplicate(true)
	var gear_before: Dictionary = GameState.equipment_bag.duplicate(true)
	var failure: Dictionary = director.call("commit_npc", "npc-s046-02", 0)
	_check(not bool(failure.get("ok", false)) and GameState.gold == 10000 and GameState.inventory == items_before and GameState.equipment_bag == gear_before, "incomplete synthesis consumed ingredients")
	GameState.inventory[missing] = 1
	var success: Dictionary = director.call("commit_npc", "npc-s046-02", 0)
	_check(bool(success.get("ok", false)) and GameState.gold == 0 and GameState.owns_equipment(output_id), "successful synthesis did not spend 10000G and grant sword 41")
	for id in ingredients:
		_check(GameState.item_count(id) == 0 and not GameState.owns_equipment(id), "successful synthesis retained input " + id)


func _check_shop() -> void:
	var overlay: Control = SHOP.new()
	add_child(overlay)
	for info in overlay.get_method_list():
		if info["name"] == "open_shop" and info["args"].size() < 4:
			_check(false, "shop UI does not accept an independent shop_ref")
			overlay.queue_free()
			return
	overlay.call("open_shop", "gallery-sanctum", "all", "", "scene-26-main")
	var id := str(DataDB.original_item_target(108).get("target_id", ""))
	if id.is_empty():
		_check(false, "limited stock 108 is unresolved")
		overlay.queue_free()
		return
	GameState.gold = 6000
	var initial := GameState.item_count(id)
	overlay.call("_buy_item", id)
	_check(GameState.gold == 4500 and GameState.item_count(id) == initial + 1, "scene 26 item 108 did not sell once at the original price")
	overlay.call("_buy_item", id)
	_check(GameState.gold == 4500 and GameState.item_count(id) == initial + 1, "scene 26 exceeded per-item purchase limit")
	_check(GameState.save_game() and GameState.load_game(), "couldn't round-trip purchase limit")
	overlay.call("open_shop", "gallery-sanctum", "all", "", "scene-26-main")
	overlay.call("_buy_item", id)
	_check(GameState.gold == 4500 and GameState.item_count(id) == initial + 1, "reopening shop after reload reset the original purchase cap")
	GameState.restock_limited_shop("scene-26-main")
	_check(GameState.save_game() and GameState.load_game(), "couldn't round-trip refreshed stock")
	overlay.call("open_shop", "gallery-sanctum", "all", "", "scene-26-main")
	overlay.call("_buy_item", id)
	_check(GameState.gold == 3000 and GameState.item_count(id) == initial + 2, "refreshed stock is not for sale")
	overlay.call("_buy_item", id)
	_check(GameState.gold == 3000 and GameState.item_count(id) == initial + 2, "refreshed stock exceeded the original limit")
	overlay.queue_free()


func _start_without_announcement(encounter_id: String) -> Node:
	var battle: Node = BATTLE.instantiate()
	battle.setup(encounter_id, {"auto_battle": false, "pacing": 0.25})
	add_child(battle)
	for _i in range(5):
		await get_tree().process_frame
		if not battle._log_history.is_empty():
			break
	_check(battle.find_child("IntroOverlay", true, false) == null, encounter_id + ": announcement covers fighters")
	_check(battle.round_number == 1 and battle._log_label.get_parsed_text() == "第 1 回合",
		encounter_id + ": battle log should begin with round one, without an entry message")
	for enemy in battle.enemies:
		_check(enemy["view"].is_visible_in_tree(), encounter_id + ": enemy hidden on entry")
	return battle


func _battle_target() -> void:
	for map_id in range(101, 112):
		var image_path := DataDB.battle_map_background(map_id)
		_check(not image_path.is_empty() and ResourceLoader.exists(image_path), "no original battle background for map %d" % map_id)
	var boss := await _start_without_announcement("prologue-dracula-solo")
	boss.queue_free()
	await get_tree().process_frame
	var battle := await _start_without_announcement("gate-patrol")
	for _i in range(80):
		if battle.phase == "choose":
			break
		await get_tree().create_timer(0.025).timeout
	_check(battle.phase == "choose", "battle did not enter a command turn without skipping")
	var name_view: Label = battle.find_child("TargetName", true, false) as Label
	var hp_view: ProgressBar = battle.find_child("TargetHP", true, false) as ProgressBar
	if name_view == null or hp_view == null or battle.enemies.size() != 2:
		_check(false, "battle missing target HUD or two-enemy fixture")
		battle.queue_free()
		return
	battle._on_attack_pressed()
	_check(name_view.text == str(battle.enemies[0]["name"]), "initial attack target wrong in HUD")
	battle._cycle_target(1)
	var enemy: Dictionary = battle.enemies[1]
	var other: Dictionary = battle.enemies[0]
	_check(name_view.text == str(enemy["name"]), "target switch did not refresh name")
	battle._apply_damage_to_unit(enemy, 1, false, "physical")
	_check(is_equal_approx(hp_view.value / maxf(hp_view.max_value, 1.0), float(enemy["hp"]) / float(enemy["max_hp"])), "damage did not refresh current target HP")
	battle._apply_damage_to_unit(enemy, int(enemy["hp"]), false, "physical")
	_check(name_view.text == str(other["name"]) or is_zero_approx(hp_view.value), "dead target retained positive HP in HUD")
	battle.queue_free()
	await get_tree().process_frame


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _watchdog() -> void:
	push_error("ISSUE_2_REGRESSION_FAIL: exceeded the 25-second scenario budget")
	get_tree().quit(1)
