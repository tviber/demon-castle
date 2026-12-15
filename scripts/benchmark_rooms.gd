# Run scripts/benchmark-rooms.sh in a graphical session.
# Measures synchronous activation (not the shutter, frame time or GPU completion).
extends SceneTree


func _initialize() -> void:
	var expected := OS.get_environment("DEMON_CASTLE_PLAYTEST_USER_DIR")
	if expected.is_empty() or OS.get_user_data_dir().simplify_path() != expected.simplify_path():
		printerr("Use scripts/benchmark-rooms.sh to isolate saves.")
		quit(2)
		return
	_run.call_deferred()


func _run() -> void:
	root.get_node("GameState").new_game()
	var world = load("res://scenes/exploration.tscn").instantiate()
	root.add_child(world)
	var db = root.get_node("DataDB")
	var ids := []
	for room in db.rooms_walk.values():
		ids.append_array(room.get("source_scenes", []))
	var lookup_start := Time.get_ticks_usec()
	var resolved := []
	for id in ids:
		resolved.append(db.room_for_original_scene(int(id)))
	print("SCENE_LOOKUP ", ids.size(), " ", Time.get_ticks_usec() - lookup_start, " us ", hash(resolved))
	var samples := {}
	var sweep := "--sweep" in OS.get_cmdline_user_args()
	var routes := [["gate-approach", "gate-bailey", "orig-3"], ["library-seal", "throne-hall", "orig-5"]]
	if sweep:
		routes = [db.rooms_walk.keys()]
	for route in routes:
		var first := []
		var repeat := []
		var spawns := []
		for cycle in range(1 if sweep else 9):
			for room in route:
				seed(20261215 + cycle)
				var start := Time.get_ticks_usec()
				world._activate_room(room, Vector2i(-1, -1), "down", false, false, false, false)
				var elapsed := Time.get_ticks_usec() - start
				if world.current_room_id != room or world._room_sprite.texture == null:
					quit(1)
					return
				(first if cycle == 0 else repeat).append(elapsed)
				var tiles := []
				for roamer in world._roam_monsters:
					tiles.append(roamer.tile)
				spawns.append(tiles)
				await process_frame
		samples[route[0]] = {"first_us": first, "revisit_us": repeat, "spawns": hash(spawns)}
	print("ROOM_BENCH ", JSON.stringify(samples))
	quit()
