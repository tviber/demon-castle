extends Node

# End-to-end door traversal test for the clock tower / furnace seat fix.
# Boots the real game, drops the player at the two doorways that used to
# misbehave, and checks the actual landing room and tile.

var _failures: Array[String] = []


func _ready() -> void:
	GameState.new_game()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	main._begin_new_game()
	await get_tree().process_frame
	for _index in range(4):
		main._next_intro_slide()
	await get_tree().create_timer(0.8).timeout
	var world: Node = main.world
	if world == null:
		_failures.append("exploration world did not start")
		_finish()
		return

	# A closed warning must block both lanes before a movement ticket exists.
	GameState.flags["original-event-96"] = true
	GameState.flags.erase("original-event-38")
	for y in [19, 20]:
		var approach := Vector2i(1, y)
		await _place(main, world, "gate-hall", approach, "left")
		world._try_step("left")
		_check(world._hud.is_message_open() and not world._rules.moving()
			and world.player_tile == approach, "missing tower warning at " + str(approach))
		world._hud.close_message()
		await _settle(main, world)
		_check(world._rules.chosen_exit_at(Vector2i(0, y), "right").is_empty(), "reverse exit step")
		_check(not world._rules.is_exit_tile(approach), "inside lane became a trigger")

	# Keep independent expected landings. Deriving them from the map would hide a broken map.
	var cases := [
		["clock-bell", Vector2i(4, 7), "up", "clock-sanctum", Vector2i(12, 15)],
		["clock-sanctum", Vector2i(12, 15), "down", "clock-bell", Vector2i(4, 7)],
		["clock-sanctum", Vector2i(7, 6), "up", "library-atrium"],
		["library-atrium", Vector2i(13, 19), "right", "clock-sanctum", Vector2i(7, 6)],
		["clock-gears", Vector2i(7, 39), "down", "gate-hall"],
	]
	for x in range(9, 13):
		cases.append(["gate-bailey", Vector2i(x, 10), "up", "gate-hall"])
	for route in cases:
		await _place(main, world, route[0], route[1], route[2])
		world._try_step(route[2])
		await _settle(main, world)
		_check(world.current_room_id == route[3], "wrong destination: " + str(route))
		if route.size() > 4:
			_check(world.player_tile == route[4], "wrong arrival tile: " + str(route))

	await _check_corridor_light(main, world)
	_finish()


func _check_corridor_light(main: Node, world: Node) -> void:
	var door := Vector2i(20, 7)
	await _place(main, world, "orig-42", door, "up")
	var mask := world._player.get_node_or_null("Darkness") as Sprite2D
	if mask == null:
		_failures.append("Missing unlit corridor mask")
		return
	_check(mask.is_visible_in_tree(), "Corridor should be dark without a flame")
	_check(GameState.save_game(), "Save unlit corridor")
	await _place(main, world, "orig-50", Vector2i(10, 13), "down")
	_check(not mask.visible, "Darkness leaked into another room")
	_check(GameState.load_game(), "Load unlit corridor")
	world.refresh_room()
	_check(mask.visible and world.player_tile == door, "Darkness not restored")
	GameState.apply_loot({"items": {"candle-flame": 1}})
	world._activate_room("orig-42", door, "up", false, false, false)
	_check(GameState.flags.get("original-event-58", false) and not GameState.has_item("candle-flame"),
		"Entry should light candles and consume the flame")
	_check(not mask.visible, "Consuming the flame should leave the corridor lit")
	world._hud.close_message()
	_check(GameState.save_game(), "Save lit corridor")
	GameState.flags.erase("original-event-58")
	world.refresh_room()
	_check(mask.visible, "Refresh must recompute lighting")
	_check(GameState.load_game(), "Load lit corridor")
	world.refresh_room()
	_check(not mask.visible, "Lit corridor became dark after load")


func _place(main: Node, world: Node, room_id: String, tile: Vector2i, direction: String) -> void:
	world._activate_room(room_id, tile, direction, false, false, false)
	await get_tree().process_frame
	await _settle(main, world)


func _settle(main: Node, world: Node) -> void:
	var deadline := Time.get_ticks_msec() + 4000
	while not world._can_accept_world_input() and Time.get_ticks_msec() < deadline:
		if world._paused and not main.cutscene_lines.is_empty():
			main._finish_cutscene()
		# Both the foyer and the basement have first-entry dialogue.
		elif world.current_room_id in ["gate-hall", "library-atrium"] and world._hud.is_message_open():
			world._hud.close_message()
		await get_tree().process_frame
	_check(world._can_accept_world_input(), "input still locked in " + str(world.current_room_id))


func _check(condition: bool, description: String) -> void:
	if not condition:
		_failures.append(description)


func _finish() -> void:
	if _failures.is_empty():
		print("PORTAL_TRAVERSE_OK")
		get_tree().quit(0)
	else:
		for failure in _failures:
			push_error("PORTAL_TRAVERSE_FAIL: " + failure)
		get_tree().quit(1)
