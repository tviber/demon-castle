# Run against the exported PCK, not the editor's imported source files.
extends SceneTree

func _valid_strip(sheet: Texture2D, frames: Dictionary) -> bool:
	if sheet == null or frames.frame_width <= 0 or sheet.get_height() != frames.frame_height:
		return false
	if sheet.get_width() % int(frames.frame_width) != 0:
		return false
	for action in ["idle", "attack", "hurt", "victory"]:
		for index in frames.get(action, []):
			if index < 0 or (index + 1) * frames.frame_width > sheet.get_width():
				return false
	return true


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
	var characters: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://assets/characters/animations.json"))
	for id in characters:
		if not _valid_strip(load(characters[id].sheet), characters[id]):
			printerr("Invalid exported character strip: ", id)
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
		if portrait == null or portrait.get_width() < 128 or not _valid_strip(sheet, enemy_frames[enemy_id]):
			printerr("Invalid exported enemy artwork: ", enemy_id)
			quit(1)
			return
		if uses_atlas:
			var atlas := portrait as AtlasTexture
			var cell := float(sheet.get_height())
			if atlas == null or atlas.atlas != sheet or atlas.region != Rect2(0, 0, cell, cell):
				printerr("Invalid first-frame portrait: ", enemy_id)
				quit(1)
				return
			shared += 1
	var entities: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://data/game_data.json")).enemies
	var covered := {}
	for id in entities:
		var sprite := str(entities[id].get("sprite_id", id))
		if covered.has(sprite):
			continue
		covered[sprite] = true
		if enemy_frames.has(sprite):
			continue
		var portrait := load("res://assets/enemies/%s.png" % sprite) as Texture2D
		if portrait == null or maxi(portrait.get_width(), portrait.get_height()) < 128:
			printerr("Missing HD static enemy artwork: ", id)
			quit(1)
			return
	for art in [12, 13]:
		var sheet := load("res://assets/characters/npc/source_sprites/%d-hd.webp" % art) as Texture2D
		if sheet == null or sheet.get_width() != 324 or sheet.get_height() != 180:
			printerr("Invalid HD map NPC sheet: ", art)
			quit(1)
			return
	if shared != enemy_frames.size():
		printerr("Animated enemy portraits must reuse their exported animation strip")
		quit(1)
		return
	print("RELEASE_BACKGROUNDS_OK distinct=", paths.size(), " enemy_portraits=", enemy_frames.size(), " shared=", shared, " distinct_enemy_art=", covered.size(), " enemies=", entities.size())
	quit()
