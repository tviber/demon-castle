extends Node

const STEPS := {"up": Vector2i.UP, "right": Vector2i.RIGHT, "down": Vector2i.DOWN, "left": Vector2i.LEFT}
var _main: Node
var _world: Node
var _failures: Array[String] = []
var _traversals := 0


func _ready() -> void:
	Engine.time_scale = 6.0
	GameState.new_game()
	GameState.chapter = 4
	# Seed only the start in the church; every route step below uses input.
	GameState.enter_room("orig-40", Vector2i(22, 9), false, 40)
	_main = load("res://scenes/main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	_main._start_world()
	await _take_world()
	if not await _route():
		_check(false, "continuous journey stopped before the throne")
	if _failures.is_empty():
		print("FINAL_MAZE_OK traversals=", _traversals)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _route() -> bool:
	# Existing remake story gates + original reusable door key, separately.
	await _tap("move_up")
	_check(_world.player_tile == Vector2i(22, 9), "church route must preserve story gate")
	GameState.flags.merge({"sigilIce": true, "sigilFire": true}, true)
	await _tap("move_up")
	_check(_world.player_tile == Vector2i(22, 9), "church magic door requires the key")
	GameState.inventory["magic-key"] = 1
	await _tap("move_up")
	_check(_world.player_tile == Vector2i(22, 9) and GameState.flags.get("original-event-8", false),
		"first unlock must stop and record original event 8")
	await _tap("cancel")
	await _settled()
	if not await _walk(Vector2i(22, 8), 60, Vector2i(9, 16), "up"):
		return false
	_check(GameState.item_count("magic-key") == 1, "magic key must remain in bag")
	# Scene 60 west corridor is a wall, not a reused door that can go to 80.
	if not await _walk(Vector2i(2, 10)):
		return false
	_check(not _world._terrain_walkable(_world.room, Vector2i(1, 10)), "source wall missing")
	_check(DataDB.room("missing-room-for-probe", 60).is_empty() and GameState.current_original_scene == 60,
		"unknown target with explicit source scene is not a room")
	var other := DataDB.room(_world.current_room_id, 67)
	_check(_world._terrain_walkable(other, Vector2i(1, 10)) and not _world._terrain_walkable(other, Vector2i(17, 10))
		and GameState.current_original_scene == 60, "destination collision leaked from active scene")
	await _tap("move_left")
	_check(GameState.current_original_scene == 60 and _world.player_tile == Vector2i(2, 10),
		"closed west wall unexpectedly moves or changes scene")
	var walls: Node = _world._room_sprite.get_node_or_null("SceneMazeWalls")
	_check(walls != null and walls.get_child_count() == 14, "wall patches must have source tile footprint")
	# Wrong east branch: 86 is a distinct scene; its west portal returns to 60.
	if not await _walk(Vector2i(18, 10), 86, Vector2i(1, 10), "right"):
		return false
	if not await _walk(Vector2i(0, 10), 60, Vector2i(17, 10), "left"):
		return false
	for r in [
		[[9, 4], 61, [9, 16], "up"], [[0, 10], 62, [17, 10], "left"],
		[[9, 4], 65, [9, 16], "up"], [[9, 4], 66, [9, 16], "up"],
		[[0, 10], 68, [17, 15], "left"],
	]:
		if not await _row(r):
			return false
	# This dead end has its own chest, unrelated to the pictured identical room 77.
	if not await _walk(Vector2i(9, 7)):
		return false
	await _tap("move_up")
	_check(GameState.item_count("orig-material-36") == 1 and GameState.item_count("orig-material-23") == 0,
		"scene 68 chest must give only black gem")
	await _tap("cancel")
	await _settled()
	for r in [
		[[18, 15], 66, [1, 10], "right"], [[9, 4], 69, [9, 16], "up"],
		[[18, 10], 70, [1, 10], "right"], [[18, 10], 71, [1, 10], "right"],
		[[9, 17], 72, [9, 5], "down"], [[18, 10], 73, [1, 10], "right"],
	]:
		if not await _row(r):
			return false
	_check(GameState.save_game(), "save from maze branch")
	_main._continue_game()
	await _take_world()
	_check(GameState.current_original_scene == 73 and _world.player_tile == Vector2i(1, 10),
		"reload must retain exact scene 73 (not scene 60) and position")
	_check(GameState.item_count("orig-material-36") == 1 and GameState.flags.get("original-event-8", false),
		"key event and dead-end chest must survive reload")
	for r in [
		[[9, 4], 76, [9, 16], "up"], [[0, 10], 77, [17, 15], "left"],
		[[18, 15], 76, [1, 10], "right"], [[18, 10], 78, [1, 10], "right"],
		[[9, 17], 79, [9, 5], "down"], [[18, 10], 80, [1, 15], "right"],
		[[0, 15], 79, [17, 10], "left"], [[9, 4], 78, [9, 16], "up"],
		[[0, 10], 76, [17, 10], "left"], [[9, 17], 73, [9, 5], "down"],
		[[9, 17], 74, [9, 5], "down"], [[18, 10], 81, [1, 10], "right"],
		[[18, 10], 82, [1, 15], "right"], [[0, 15], 81, [17, 10], "left"],
		[[0, 10], 74, [17, 10], "left"], [[9, 4], 73, [9, 16], "up"],
		[[0, 10], 72, [17, 10], "left"], [[0, 10], 91, [31, 17], "left"],
		[[32, 17], 72, [1, 10], "right"], [[0, 10], 91, [31, 17], "left"],
	]:
		if not await _row(r):
			return false
	if not await _walk(Vector2i(16, 5)):
		return false
	await _tap("move_up")
	_check(GameState.current_original_scene == 91 and _world.player_tile == Vector2i(16, 5),
		"throne cannot be bypassed without dawn sigil")
	GameState.flags["sigilDawn"] = true
	return await _walk(Vector2i(16, 4), 92, Vector2i(13, 29), "up")


func _row(row: Array) -> bool:
	return await _walk(Vector2i(row[0][0], row[0][1]), row[1], Vector2i(row[2][0], row[2][1]), row[3])


func _take_world() -> void:
	_world = _main.world
	_world.debug_suppress_wandering = true
	_world._roam_controller._clear_roam_monsters()
	await get_tree().process_frame
	await _settled()


func _settled() -> void:
	for i in range(600):
		if not _world._moving and not _world._transitioning:
			return
		await get_tree().process_frame
	_check(false, "movement/transition timed out")


func _tap(action: String) -> void:
	for pressed in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		Input.parse_input_event(event)
	Input.flush_buffered_events()
	await get_tree().process_frame
	await _settled()


func _walk(goal: Vector2i, scene := -1, arrival := Vector2i.ZERO, facing := "") -> bool:
	var origin: int = GameState.current_original_scene
	var tile: Vector2i = _world.player_tile
	var path := _find_path(tile, goal)
	if tile != goal and path.is_empty():
		_check(false, "scene %d: no walk %s to %s" % [origin, tile, goal])
		return false
	for direction in path:
		await _tap("move_" + direction)
		tile += STEPS[direction]
		if tile != goal or scene < 0:
			if origin != GameState.current_original_scene or _world.player_tile != tile:
				_check(false, "scene %d: walk stopped at %s, expected %s" % [origin, _world.player_tile, tile])
				return false
	if scene >= 0:
		if not _check(GameState.current_original_scene == scene and _world.player_tile == arrival
				and _world.player_direction == facing,
				"scene %d gate %s: got %d %s %s; want %d %s %s" % [
					origin, goal, GameState.current_original_scene, _world.player_tile,
					_world.player_direction, scene, arrival, facing]):
			return false
		_traversals += 1
	return true


func _find_path(start: Vector2i, goal: Vector2i) -> Array:
	var avoid := {}
	for portal in _world.room.get("exits", []):
		if _world._resolve_original_portal(portal).is_empty():
			continue
		for p in portal.get("tiles", [portal.tile]):
			avoid[Vector2i(p[0], p[1])] = true
	avoid.erase(goal)
	var queue: Array[Vector2i] = [start]
	var paths := {start: []}
	var index := 0
	while index < queue.size():
		var cell := queue[index]
		index += 1
		if cell == goal:
			return paths[cell]
		for direction in STEPS:
			var next: Vector2i = cell + STEPS[direction]
			if paths.has(next) or avoid.has(next):
				continue
			if not _world._terrain_walkable(_world.room, next) or not _world._interaction_at(next).is_empty():
				continue
			queue.append(next)
			paths[next] = paths[cell] + [direction]
	return []


func _check(ok: bool, label: String) -> bool:
	if not ok:
		push_error("FINAL_MAZE_FAIL " + label)
		_failures.append(label)
	return ok
