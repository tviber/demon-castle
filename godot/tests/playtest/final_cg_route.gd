extends RefCounted

const MAIN := preload("res://scenes/main.tscn")

var _host: Node
var _main: Node
var _failures: Array[String] = []
var _stages: Array[String] = []


func run(host: Node) -> Dictionary:
	_host = host
	var old_time := Engine.time_scale
	Engine.time_scale = 3
	GameState.new_game()
	GameState.flags.merge({"sigilIce": true, "sigilFire": true, "sigilDawn": true}, true)
	GameState.enter_room("library-observatory", Vector2i(14, 13), false, 30)
	await _boot()
	await _press(KEY_UP)
	await _wait(func(): return _main.world._can_accept_world_input())
	_check(_main.world.player_tile == Vector2i(14, 12) and _main.battle_scene == null, "scene 30 fabricated ambush remains playable")
	_check(not GameState.party.has("asura"), "Asura recruited outside original scene")
	await _close_main()

	# Find the throne doorway fixture from the room definition so the same
	# real keypress test works with source-geometry corrections.
	var portal: Dictionary = DataDB.rooms_walk["orig-65"]["exits"].filter(
		func(exit): return exit.room == "orig-66"
	)[0]
	var tile := Vector2i(int(portal.tile[0]), int(portal.tile[1])) + Vector2i.DOWN
	GameState.enter_room("orig-65", tile, true, 91)
	await _boot()
	await _press(KEY_UP)
	_check(await _wait(func(): return GameState.current_original_scene == 92 and _main.overlay_kind == "cutscene"),
		"walking into scene 92 did not start the original theater")
	_check(not GameState.party.has("asura") and _main.battle_scene == null, "party/battle mutated before the entry dialogue")
	await _play("dracula-arrival")
	_check(not GameState.party.has("asura"), "Asura recruited before his acceptance speech")
	var supply_before := int(GameState.inventory.get("orig-item-110", 0))
	await _play("dracula-asura-joins")
	_check(GameState.party.has("asura") and GameState.active_party.has("asura"), "recruit not fielded after original scene")
	_check(GameState.flags.get("original-event-95", false), "recruit did not persist source event")
	if GameState.party.has("asura"):
		_check(GameState.party.asura.equipment == DataDB.characters.asura.startingEquipment, "original Asura's equipment missing")
		_check(GameState.skills_for_hero("asura").size() == 3, "original Asura's magic missing")
	_check(GameState.inventory.get("orig-item-110", 0) == supply_before + 1, "original prebattle supplies not granted before Dracula speaks")
	await _play("dracula-pre")
	_check(is_instance_valid(_main.battle_scene), "fight not dispatched after Dracula's final line")
	_check(_main.pending_boss_event.get("id") == "dracula"
		and _main.battle_scene.encounter_id == "boss-dracula-twin", "incorrect original normal formation")

	# Reload the persisted recruitment/supplies with the original event101
	# branch selected; then cover post-victory scene handoff independently of
	# grinding or battle outcome randomness.
	if GameState.party.has("asura"):
		GameState.party.asura.xp = 123
		GameState.party.asura.equipment["relic"] = ""
	# Older saves have the original replica flag and a built hero, not the
	# source event95 marker. Retain load order, custom gear and XP.
	GameState.flags.erase("original-event-95")
	GameState.flags["original-event-101"] = true
	_check(GameState.save_game(), "mid-theater save failed")
	await _close_main()
	await _boot(true)
	await _play("dracula-arrival")
	_check(_current_scene("dracula-pre"), "reload repeated the recruitment sequence")
	_check(GameState.flags.get("original-event-95", false), "legacy recruited Asura did not normalize source event95")
	if GameState.party.has("asura"):
		_check(GameState.party.asura.xp == 123 and GameState.party.asura.equipment.get("relic") == "",
			"reloading the encounter overwrote customized Asura")
	await _play("dracula-pre")
	_check(GameState.inventory.get("orig-item-110", 0) == supply_before + 1, "prebattle supplies duplicated after load")
	if is_instance_valid(_main.battle_scene):
		_check(_main.battle_scene.encounter_id == "boss-dracula-ultimate", "source event101 formation ignored")
		_main._on_battle_finished({"victory": true}) # Fixture: no claim of a fought victory.
		_check(GameState.current_original_scene == 93 and GameState.player_tile == Vector2i(13, 12)
			and GameState.player_direction == "up", "wrong source handoff from scene 92 to 93")
		await _close_main()
		await _boot(true)
		await _play("dracula-post")
		_check(_main.overlay_kind == "ending_credits" and GameState.flags.get("dracula-aftermath-complete", false),
			"scene 93 did not resume the credits from the persisted victory checkpoint")
		await _press(KEY_ENTER)
		await _press(KEY_ESCAPE)
		_check(_main.overlay_kind == "ending_credits", "input skipped the source's timed credits")
		await _check_credits_order()
		await _close_main()
		await _boot(true)
		_check(_main.overlay_kind != "cutscene" and _main.battle_scene == null, "completed scene 93 replayed after load")
		await _walk_out_after_credits()
		await _close_main()
		GameState.enter_room("orig-65", tile, true, 91)
		await _boot()
		await _press(KEY_UP)
		await _wait(func(): return GameState.current_original_scene == 92 and _main.world._can_accept_world_input())
		_check(GameState.current_original_scene == 92 and _main.overlay_kind != "cutscene"
			and _main.battle_scene == null, "completed final theater repeated on reentry")
		_check(GameState.player_tile == Vector2i(13, 29), "source entry lands three tiles inside the hall")
		for y in [30, 31]:
			await _press(KEY_DOWN)
			var expected := Vector2i(13, y)
			var reached := await _wait(func(): return _main.world.player_tile == expected and not _main.world._moving)
			_check(reached, "cannot approach source hall exit at y=%d" % y)
		await _press(KEY_DOWN)
		_check(await _wait(func(): return GameState.current_original_scene == 91)
			and GameState.player_tile == Vector2i(16, 5), "cannot exit the completed hall at original threshold")
	await _close_main()
	Engine.time_scale = old_time
	return {"id": "final-cg-handoff", "group": "feedback", "passed": _failures.is_empty(),
		"failures": _failures, "stages": _stages, "inputs": "directional key presses, Enter for dialogue",
		"provenance": "room/quest init, event101 and victory outcome are fixtures; movement and dialogue use production input"}


func _boot(from_save: bool = false) -> void:
	_main = MAIN.instantiate()
	_host.add_child(_main)
	await _host.get_tree().process_frame
	if from_save:
		_main._continue_game()
	else:
		_main._start_world()
	if is_instance_valid(_main.world):
		_main.world.debug_suppress_wandering = true
	await _wait(func(): return is_instance_valid(_main.world) and not _main.world._transitioning)


func _close_main() -> void:
	_main.queue_free()
	await _host.get_tree().process_frame


func _current_scene(id: String) -> bool:
	return _main.overlay_kind == "cutscene" and _main.cutscene_title == DataDB.story.cutscenes[id].title 		and _main.cutscene_lines == DataDB.story.cutscenes[id].lines


func _play(id: String) -> void:
	if not _current_scene(id):
		_check(false, "missing cutscene: " + id)
		return
	_stages.append(id)
	while _current_scene(id):
		var index: int = _main.cutscene_index
		var line: Dictionary = _main.cutscene_lines[index]
		if not line.has("beat"):
			await _press(KEY_ENTER)
		if not await _wait(func(): return not _current_scene(id) or _main.cutscene_index != index, 2400):
			_check(false, "dialogue stopped advancing: %s %d" % [id, index])
			return


func _press(code: int) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		await _host.get_tree().process_frame


func _check_credits_order() -> void:
	var images: Array[String] = []
	var dots: Array[String] = []
	var previous_scale := Engine.time_scale
	Engine.time_scale = 16.0
	var finished := await _wait(func() -> bool:
		if _main.overlay_kind != "ending_credits":
			return true
		var text: String = _main.active_overlay.get_node("DesignCanvas/CreditsText").text
		if not text.is_empty() and text not in dots:
			dots.append(text)
		var art: Texture2D = _main.active_overlay.get_node("DesignCanvas/CreditsCard").texture
		if art != null and art.resource_path.get_file() not in images:
			images.append(art.resource_path.get_file())
		return false
	, 12000)
	Engine.time_scale = previous_scale
	_check(finished and _main.overlay_kind == "title" and GameState.flags.get("dracula-credits-seen", false),
		"timed credits did not return to title and save completion")
	var expected: Array[String] = []
	for id in range(90, 99):
		expected.append("%d.png" % id)
	_check(images == expected, "original credits image order or file is wrong: " + str(images))
	_check(dots == ["．", "．．", "．．．"], "wrong original credits lead-in: " + str(dots))


func _walk_out_after_credits() -> void:
	_check(GameState.current_original_scene == 92 and GameState.player_tile == Vector2i(13, 12),
		"completed credits did not resume on the same tile in the hall's walkable variant")
	var exit_portal: Dictionary = DataDB.rooms_walk["orig-66"].exits.filter(
		func(exit): return exit.room == "orig-65"
	)[0]
	var last_y: int = int(exit_portal.tile[1])
	for y in range(13, last_y):
		await _press(KEY_DOWN)
		if not await _wait(func(): return _main.world.player_tile == Vector2i(13, y) and _main.world._can_accept_world_input()):
			_check(false, "loaded hall walk blocked in front of tile (13, %d)" % y)
			return
	await _press(KEY_DOWN)
	_check(await _wait(func(): return GameState.current_original_scene == 91),
		"loaded completed credits blocked the original south exit")


func _wait(condition: Callable, timeout_ms: int = 1600) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while not bool(condition.call()) and Time.get_ticks_msec() < deadline:
		await _host.get_tree().process_frame
	return bool(condition.call())


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
