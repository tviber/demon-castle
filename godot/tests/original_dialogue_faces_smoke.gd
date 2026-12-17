extends Node

const Portraits = preload("res://scripts/exploration/dialogue_portraits.gd")
const MAIN = preload("res://scenes/main.tscn")

var failed := false


func _ready() -> void:
	await get_tree().process_frame
	for id in [1, 2, 3, 4, 5, 6, 11]:
		_check(Portraits.load_portrait(Portraits.original_actor(id)) != null, "missing source face %d" % id)
	for id in [0, 17, 19, 21, 26]:
		_check(Portraits.original_actor(id).is_empty(), "non-dialogue face %d" % id)
	_check(Portraits.load_portrait("fairy-red") == null, "invented fairy portrait")
	var passive := MissionDirector.passive_dialogue_pages([
		{"op": "halt", "guards": ["event[700]"]},
		{"op": "say", "args": ["0", "5", "未触发"], "guards": ["event[700]"]},
		{"op": "say", "args": ["0", "5", "原版立绘"], "guards": ["!event[700]"]},
		{"op": "halt", "guards": ["!event[700]"]},
		{"op": "say", "args": ["0", "5", "不会到达"], "guards": []},
	], "芭芭拉")
	_check(passive.size() == 1 and passive[0].text == "原版立绘", "passive original guards and halt")
	var scene := await _fixture("orig-54", 54, Vector2i(5, 6))
	Engine.time_scale = 10.0
	await _tap(KEY_LEFT)
	var world: Node = scene.world
	var index := 0
	for face in ["kong", "william", "kong", "helen", "kong"]:
		var deadline := Time.get_ticks_msec() + 5000
		while scene._story_dialogue == null or not scene._story_dialogue.portrait.visible:
			if Time.get_ticks_msec() > deadline:
				_check(false, "timed out awaiting cutscene portrait " + face)
				get_tree().quit(1)
				return
			await get_tree().process_frame
		var card: Control = scene._story_dialogue
		_check(card.portrait.texture == Portraits.load_portrait(face), "visible source portrait " + face)
		var william: Node2D = scene._cutscene_actor_holders.get("william")
		if index == 0:
			_check(world.player_tile == Vector2i(4, 6), "entered original hotspot")
			_check(is_instance_valid(william) and william.position == world._tile_center(Vector2i(15, 6)), "William original start")
		if index == 1:
			_check(is_instance_valid(william) and william.position == world._tile_center(Vector2i(15, 5)), "William advances north one tile")
			_check(_william_facing(william) == "down", "William turns back for his original silent line")
		if index == 2:
			_check(william == null, "William vanishes before the camera returns")
		await _shot(world, "scene54-cutscene-%d" % index)
		await _tap(KEY_ENTER)
		index += 1
	_check(GameState.flags.get("original-event-70", false) and scene.overlay_kind.is_empty(), "cutscene commits event once")
	await _tap(KEY_RIGHT)
	await _tap(KEY_LEFT)
	await get_tree().create_timer(0.45).timeout
	_check(scene.overlay_kind.is_empty(), "sighting should not replay")
	Engine.time_scale = 1
	scene.queue_free()
	await get_tree().process_frame

	scene = await _fixture("orig-32", 32, Vector2i(8, 10))
	world = scene.world
	await _tap(KEY_UP)
	_check(world.player_tile == Vector2i(8, 10), "source backward instruction keeps player beside advisory tile")
	_check_face(world, "kong")
	_check("芭芭拉" in world._hud.dialogue.body.text, "genuine rescue warning")
	await _tap(KEY_ENTER)
	GameState.flags["original-event-37"] = true
	await _tap(KEY_UP)
	_check(world.player_tile == Vector2i(8, 9) and not world._hud.is_message_open(), "rescued flag removes the obstacle")
	scene.queue_free()
	await get_tree().process_frame

	scene = await _fixture("gate-hall", 7, Vector2i(1, 19))
	world = scene.world
	for y in [19, 20]:
		var approach := Vector2i(1, y)
		_check(world.player_tile == approach and not world._hud.is_message_open(), "inside foyer lane stays open")
		await _tap(KEY_LEFT)
		_check(world.player_tile == approach, "tower warning blocks the west threshold")
		_check_face(world, "kong")
		_check("铁门钥匙" in world._hud.dialogue.body.text, "genuine tower warning")
		await _tap(KEY_ENTER)
		if y == 19:
			await _tap(KEY_DOWN)
	scene.queue_free()
	await get_tree().process_frame
	await _check_source_readables()
	await _check_prayer_guide()
	if not failed:
		print("ORIGINAL_DIALOGUE_FACES_OK")
	get_tree().quit(1 if failed else 0)


func _check_source_readables() -> void:
	for row in [
		["gallery-portrait-hall", 25, Vector2i(4, 28), "", "四把钥匙"],
		["gallery-portrait-hall", 25, Vector2i(12, 17), "二层", "藏书馆密室"],
		["gallery-portrait-hall", 25, Vector2i(7, 23), "", "圣之血源战士"],
		["catacomb-cistern", 103, Vector2i(17, 9), "宝石", "黑宝石"],
		["orig-55", 55, Vector2i(12, 9), "", "德古拉石棺"],
		["gallery-rest", 24, Vector2i(26, 12), "", "关闭的最终之门"],
	]:
		var main := await _fixture(row[0], row[1], row[2])
		var flags: Dictionary = GameState.flags.duplicate(true)
		var gold: int = GameState.gold
		await _tap(KEY_UP)
		var overlay: Control = main.world._active_overlay
		_check(is_instance_valid(overlay), "source readable bump: " + str(row))
		if is_instance_valid(overlay):
			_check(not overlay.dialogue.portrait.visible, "source readable stays text-only")
			if not str(row[3]).is_empty():
				var chosen := false
				for control in overlay.find_children("*", "Button", true, false):
					if control.text == row[3]:
						control.pressed.emit()
						chosen = true
						break
				_check(chosen and str(row[4]) in overlay._feedback.text, "source readable selected branch: " + str(row))
			else:
				if row[1] in [25, 103]:
					await _tap(KEY_ENTER)
				_check(str(row[4]) in overlay.dialogue.body.text, "source readable contents: " + str(row))
		_check(GameState.flags == flags and GameState.gold == gold, "reading changed progression or gold")
		main.queue_free()
		await get_tree().process_frame


func _check_prayer_guide() -> void:
	var main := await _fixture("clock-bridge", 11, Vector2i(32, 9))
	await _tap(KEY_UP)
	var overlay: Control = main.world._active_overlay
	_check(is_instance_valid(overlay), "prayer guide was not present")
	if is_instance_valid(overlay):
		_check("恶魔祈祷场" in overlay.dialogue.body.text, "prayer guide original greeting")
		await _tap(KEY_ESCAPE)
		_check(not GameState.flags.get("original-event-110", false), "cancelling the prayer guide advanced its event")
		await _tap(KEY_UP)
		overlay = main.world._active_overlay
		_check(is_instance_valid(overlay), "prayer guide could not be reopened after cancelling")
	if is_instance_valid(overlay):
		_check(not GameState.flags.get("original-event-110", false), "guide vanished before completing dialogue")
		await _tap(KEY_ENTER)
		_check("大奖" in overlay.dialogue.body.text, "prayer guide original second line")
		await _tap(KEY_ENTER)
		_check(GameState.flags.get("original-event-110", false)
			and not DataDB.npc_active("clock-bridge", {"id": "npc-s011-01"}), "guide did not leave after its last line")
	main.queue_free()
	await get_tree().process_frame


func _fixture(room: String, source_scene: int, tile: Vector2i) -> Node:
	GameState.new_game()
	if source_scene == 7:
		GameState.flags["original-event-96"] = true
	GameState.enter_room(room, tile, false, source_scene)
	var main := MAIN.instantiate()
	add_child(main)
	await get_tree().process_frame
	main._start_world()
	await get_tree().process_frame
	main.world.debug_suppress_wandering = true
	main.world._spawn_roam_monsters()
	return main


func _tap(key: int) -> void:
	for pressed in [true, false]:
		var input := InputEventKey.new()
		input.keycode = key
		input.physical_keycode = key
		input.pressed = pressed
		Input.parse_input_event(input)
		Input.flush_buffered_events()
	await get_tree().create_timer(0.25).timeout


func _william_facing(holder: Node2D) -> String:
	var sprite: Sprite2D = holder.get_node("WalkSheet")
	var rows: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/characters/walk/walk_frames.json"))
	return rows["william"]["row_order"][floori(float(sprite.frame) / 3)]


func _shot(world: Node, name: String) -> void:
	var output := OS.get_environment("DC_FACE_SHOTS")
	if not output.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		world.get_viewport().get_texture().get_image().save_png(output.path_join(name + ".png"))


func _check_face(world: Node, id: String) -> void:
	_check(world._hud.is_message_open() and world._hud.dialogue.portrait.visible
		and world._hud.dialogue.portrait.texture == Portraits.load_portrait(id), "visible source portrait " + id)


func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error("ORIGINAL_DIALOGUE_FACES_FAIL " + message)
