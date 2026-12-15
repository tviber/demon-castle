# Run against the exported PCK, not the editor's imported source files.
extends SceneTree

func _initialize() -> void:
	var rooms: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/rooms_walk.json")).rooms
	var battles: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/battle_backgrounds.json")).source.assets
	var paths := {}
	for room in rooms.values():
		paths[room.background] = true
	for entry in battles.values():
		paths[entry.image.replace("godot/", "res://")] = true
	for path in paths:
		var texture := load(path) as Texture2D
		if texture == null or texture.get_width() <= 0 or texture.get_height() <= 0 or texture.get_image().is_empty():
			printerr("Invalid exported background: ", path)
			quit(1)
			return
	var enemy_frames: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://assets/enemies/animations.json"))
	var shared := 0
	for enemy_id in enemy_frames:
		var atlas_path := "res://assets/enemies/%s.tres" % enemy_id
		var uses_atlas := ResourceLoader.exists(atlas_path)
		var portrait := load(atlas_path if uses_atlas else "res://assets/enemies/%s.png" % enemy_id) as Texture2D
		var sheet := load(enemy_frames[enemy_id].sheet) as Texture2D
		if portrait == null or portrait.get_width() <= 0 or sheet == null or sheet.get_width() <= 0:
			printerr("Invalid exported enemy artwork: ", enemy_id)
			quit(1)
			return
		if uses_atlas:
			shared += 1
	if shared == 0:
		printerr("No shared enemy portraits found in exported pack")
		quit(1)
		return
	print("RELEASE_BACKGROUNDS_OK distinct=", paths.size(), " enemy_portraits=", enemy_frames.size(), " shared=", shared)
	quit()
