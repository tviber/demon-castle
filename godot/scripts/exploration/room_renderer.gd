extends RefCounted

const UILayout = preload("res://scripts/core/ui_layout.gd")
const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const EXPLORATION_HUD = preload("res://scripts/exploration/exploration_hud.gd")

# Original scene art: 17 guide, 18 healer, 19 merchant, 20 quest/magic.
# Swap indexed wing, hair and dress shades, not the entire RGBA sprite. A
# multiplicative tint on the green sheet darkens the wings and muddies skin.
const GUIDE_SHADES := [0x141f55, 0xa76bfe, 0xd4c6ff, 0x1f29d7, 0x868ef5, 0x647ccb]
const HEALER_SHADES := [0x0b2a1a, 0x77dca5, 0xc7f1ed, 0x29a270, 0x85dbb7, 0x5eaa7f]
const MAGIC_FAIRY := 21
const FAIRY_PALETTES := {
	MAGIC_FAIRY: [0x32175d, 0xbc6cff, 0xffecff, 0x8a28df, 0xe5adff, 0xb668fa],
	17: [0x162053, 0x2468ff, 0xb6f9ff, 0x214bde, 0x98dbff, 0x3e98ff],
	18: [0x083124, 0x35df86, 0xcaffdf, 0x159454, 0x8affa7, 0x48c984],
	19: [0x562116, 0xff8c18, 0xffefae, 0xde5f0d, 0xffce57, 0xffaa26],
	20: [0x550b2a, 0xff3652, 0xffd7d5, 0xdb1338, 0xff8297, 0xfe4568],
}
const FAIRY_FRAMES := [Rect2(0, 60, 18, 30), Rect2(18, 60, 18, 30)]
var _fairy_textures: Dictionary = {}
var _maze_tiles: Node2D
const ROOM_SCENERY := preload("res://scripts/exploration/room_scenery.gd")
var _scenery: Node2D
var _darkness: Sprite2D
var _drawn_cells: Array = []
var _encounter_markers: Dictionary = {}

var exp


func _init(host) -> void:
	exp = host


func _build_world() -> void:
	exp._backdrop_fill = ColorRect.new()
	exp._backdrop_fill.name = "StageBackdrop"
	exp._backdrop_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	exp._backdrop_fill.color = Color(0.035, 0.032, 0.055, 1.0)
	exp._backdrop_fill.position = Vector2(-2400.0, -2400.0)
	exp._backdrop_fill.size = Vector2(9600.0, 9600.0)
	exp._backdrop_fill.z_index = -30
	exp.add_child(exp._backdrop_fill)

	exp._fallback_map = ColorRect.new()
	exp._fallback_map.name = "MapFallback"
	exp._fallback_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	exp._fallback_map.color = UIStyle.PARCHMENT
	exp._fallback_map.z_index = -20
	exp.add_child(exp._fallback_map)

	exp._map_frame = Line2D.new()
	exp._map_frame.name = "MapFrame"
	exp._map_frame.width = 3.0
	exp._map_frame.default_color = Color(UIStyle.GOLD, 0.42)
	exp._map_frame.closed = true
	exp._map_frame.z_index = -5
	exp.add_child(exp._map_frame)

	exp._room_sprite = Sprite2D.new()
	exp._room_sprite.name = "RoomBackground"
	exp._room_sprite.centered = false
	exp._room_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	exp._room_sprite.z_index = -10
	exp.add_child(exp._room_sprite)

	# Sort ground anchors across both groups and the player. Each holder is
	# atomic: shadows, sprite offsets and idle bobbing never change depth.
	exp.y_sort_enabled = true
	_scenery = ROOM_SCENERY.new()
	_scenery.name = "RoomScenery"
	_scenery.y_sort_enabled = true
	exp.add_child(_scenery)
	exp._marker_layer = Node2D.new()
	exp._marker_layer.name = "RoomMarkers"
	exp._marker_layer.y_sort_enabled = true
	exp.add_child(exp._marker_layer)

	exp._roam_layer = Node2D.new()
	exp._roam_layer.name = "RoamMonsters"
	exp._roam_layer.y_sort_enabled = true
	exp.add_child(exp._roam_layer)

	exp._player = Node2D.new()
	exp._player.name = "Player"
	exp.add_child(exp._player)

	var shadow := _make_ellipse(22.0, 7.0, Color(0, 0, 0, 0.38))
	shadow.name = "PlayerShadow"
	shadow.position.y = 21.0
	exp._player.add_child(shadow)

	exp._player_sprite = Sprite2D.new()
	exp._player_sprite.name = "WalkSheet"
	exp._player_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	exp._player_sprite.hframes = 3
	exp._player_sprite.vframes = 4
	exp._player_sprite.frame = 7
	exp._player.add_child(exp._player_sprite)

	exp._player_fallback = UIStyle.make_label("旅人", 16, UIStyle.TEXT)
	exp._player_fallback.position = Vector2(-34, -72)
	exp._player_fallback.size = Vector2(68, 56)
	exp._player_fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	exp._player_fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	exp._player_fallback.add_theme_font_override("font", UIStyle.get_ui_font())
	exp._player_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	exp._player_fallback.visible = false
	exp._player.add_child(exp._player_fallback)

	exp._camera = Camera2D.new()
	exp._camera.name = "FollowCamera"
	exp._camera.enabled = true
	exp._camera.position_smoothing_enabled = true
	exp._camera.position_smoothing_speed = 9.0
	exp._camera.limit_smoothed = true
	exp.add_child(exp._camera)
	exp._camera.make_current()
	exp.get_viewport().size_changed.connect(_resize_camera)

	exp._hud = EXPLORATION_HUD.new()
	exp._hud.name = "ExplorationHUD"
	exp.add_child(exp._hud)
	exp._hud.move_pressed.connect(exp._try_step)
	exp._hud.menu_pressed.connect(exp._open_menu)
	exp._hud.message_closed.connect(exp._on_message_closed)
	exp._hud.virtual_stick_cancelled.connect(exp._cancel_virtual_stick)


func _rebuild_room(preserve_roamers: bool = false) -> void:
	var map_width = maxi(int(exp.room.get("width", 1)), 1) * exp.tile_size
	var map_height = maxi(int(exp.room.get("height", 1)), 1) * exp.tile_size
	var map_size := Vector2(float(map_width), float(map_height))

	var area: Dictionary = DataDB.areas.get(str(exp.room.get("area", "")), {})
	var accent_value := str(area.get("accent", "#d9b36a"))
	var accent := Color.from_string(accent_value, UIStyle.GOLD_BRIGHT)
	exp._fallback_map.position = Vector2.ZERO
	exp._fallback_map.size = map_size
	exp._fallback_map.color = UIStyle.PARCHMENT_LIGHT.lerp(accent, 0.16)

	exp._room_sprite.texture = DataDB.scene_art(str(exp.room.get("background", "")))
	exp._room_sprite.position = Vector2.ZERO
	_scenery.rebuild(exp.room, exp._room_sprite.texture)
	_scenery.apply_map_patches(exp._rules.patches(), exp._rules.scene_scenery())

	_rebuild_markers()
	if preserve_roamers:
		exp._roam_controller._remove_triggered_roam_monster()
	else:
		exp._spawn_roam_monsters()
	exp._update_player_texture()
	exp._player.position = exp._tile_center(exp.player_tile)
	exp._walk_row = exp._walk_row_for_direction(exp.player_direction)
	exp._set_walk_column(1)
	_sync_darkness(map_size)
	_configure_camera(map_width, map_height)
	exp._hud.refresh_world_hud(exp.room)


func _sync_darkness(map_size: Vector2) -> void:
	if not exp._rules.has_darkness():
		if _darkness != null:
			_darkness.hide()
		return
	# World space follows the stride, even at camera limits. The HUD, menus
	# and dialogue live in separate CanvasLayers and never receive the mask.
	if _darkness == null:
		var shade := Color("#060613")
		var ramp := Gradient.new()
		ramp.offsets = PackedFloat32Array([0.0, 0.29, 0.49, 0.73, 1.0])
		ramp.colors = PackedColorArray([Color(shade, 0), Color(shade, 0),
			Color(shade, 0.24), Color(shade, 0.76), Color(shade, 0.98)])
		var mask := GradientTexture2D.new()
		mask.width = 512
		mask.height = 512
		mask.gradient = ramp
		mask.fill = GradientTexture2D.FILL_RADIAL
		mask.fill_from = Vector2(0.5, 0.5)
		_darkness = Sprite2D.new()
		_darkness.name = "Darkness"
		_darkness.texture = mask
		_darkness.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_darkness.z_index = 20
		exp._player.add_child(_darkness)
	var tile: float = exp.tile_size
	var diameter := 2.0 * (maxf(map_size.x, map_size.y) + tile * 2.0)
	var texture := _darkness.texture as GradientTexture2D
	texture.fill_to = texture.fill_from + Vector2.RIGHT * (4.5 * tile / diameter)
	_darkness.scale = Vector2.ONE * diameter / texture.width
	_darkness.position.y = -0.4 * tile
	_darkness.show()


func _rebuild_tile_patches() -> void:
	var cells: Array = exp._rules.patches()
	if cells == _drawn_cells and (cells.is_empty() or is_instance_valid(_maze_tiles)):
		return
	_drawn_cells = cells
	_scenery.apply_map_patches(cells, exp._rules.scene_scenery())
	if is_instance_valid(_maze_tiles):
		_maze_tiles.get_parent().remove_child(_maze_tiles)
		_maze_tiles.queue_free()
		_maze_tiles = null
	if cells.is_empty():
		return
	_maze_tiles = Node2D.new()
	_maze_tiles.name = "SceneMazeWalls"
	exp._room_sprite.add_child(_maze_tiles)
	var atlas := load("res://assets/maps/fullroom/atlas.webp") as Texture2D
	var side: int = exp.tile_size
	var cols := atlas.get_width() / side
	for cell in cells:
		var tile := Vector2i(int(cell[0]), int(cell[1]))
		var index := int(cell[2])
		var overlay := Sprite2D.new()
		overlay.texture = atlas
		overlay.centered = false
		overlay.position = Vector2(tile * side)
		overlay.region_enabled = true
		overlay.region_filter_clip_enabled = true
		overlay.region_rect = Rect2(index % cols * side, index / cols * side, side, side)
		_maze_tiles.add_child(overlay)


func _resize_camera() -> void:
	if exp._map_frame == null or exp._map_frame.points.size() < 3:
		return
	var bounds: Vector2 = exp._map_frame.points[2]
	_configure_camera(roundi(bounds.x), roundi(bounds.y))


func _configure_camera(map_width: int, map_height: int) -> void:
	var viewport_size = exp.get_viewport_rect().size
	exp._camera.zoom = Vector2.ONE
	exp._camera.offset = Vector2.ZERO
	var visible_height: float = viewport_size.y
	if UILayout.is_portrait(exp):
		var dock := UILayout.portrait_dock(exp, viewport_size)
		var safe := UILayout.portrait_safe_rect(exp, viewport_size)
		exp._camera.offset.y = (viewport_size.y - safe.position.y - dock.position.y) * 0.5
		visible_height = dock.position.y - safe.position.y
	if float(map_width) < viewport_size.x:
		var pad_x := int(round((viewport_size.x - float(map_width)) * 0.5))
		exp._camera.limit_left = -pad_x
		exp._camera.limit_right = map_width + pad_x
	else:
		exp._camera.limit_left = 0
		exp._camera.limit_right = map_width
	# Camera2D clamps the full viewport; the effective view ends at the dock.
	var pad_y := roundi((maxf(visible_height, map_height) - map_height + viewport_size.y - visible_height) * 0.5)
	exp._camera.limit_top = -pad_y
	exp._camera.limit_bottom = map_height + pad_y
	if exp._map_frame != null:
		exp._map_frame.points = PackedVector2Array([
			Vector2(0.0, 0.0),
			Vector2(float(map_width), 0.0),
			Vector2(float(map_width), float(map_height)),
			Vector2(0.0, float(map_height)),
		])
	exp._camera.position = exp._player.position
	exp._camera.reset_smoothing()


static var _circle := PackedVector2Array()


func _make_ellipse(rx: float, ry: float, fill: Color) -> Polygon2D:
	if _circle.is_empty():
		for i in range(24):
			_circle.append(Vector2.from_angle(TAU * float(i) / 24.0))
	var poly := Polygon2D.new()
	poly.color = fill
	poly.polygon = Transform2D.IDENTITY.scaled(Vector2(rx, ry)) * _circle
	return poly


func _make_diamond(radius: float, fill: Color) -> Polygon2D:
	var poly := Polygon2D.new()
	poly.color = fill
	poly.polygon = PackedVector2Array([
		Vector2(0.0, -radius),
		Vector2(radius * 0.72, 0.0),
		Vector2(0.0, radius),
		Vector2(-radius * 0.72, 0.0),
	])
	return poly


func _rebuild_markers() -> void:
	_rebuild_tile_patches()
	exp._animated_props.clear()
	for child in exp._marker_layer.get_children():
		child.queue_free()
		# Keep names stable when replacing a marker in the same scene.
		if child is LockedDoor or _encounter_markers.has(child):
			exp._marker_layer.remove_child(child)
	_encounter_markers.clear()
	var layouts: Dictionary = exp.room.get("encounter_marker_groups", {})
	var grouped := {}
	var interactables_value: Variant = exp.room.get("interactables", [])
	if interactables_value is Array:
		var interactables: Array = interactables_value
		for idx in range(interactables.size()):
			var raw_interactable: Variant = interactables[idx]
			if not (raw_interactable is Dictionary):
				continue
			var interactable: Dictionary = raw_interactable
			var type_value := str(interactable.get("type", ""))
			if type_value == "npc":
				var active := DataDB.npc_active(exp.current_room_id, interactable)
				# An active map overlay supersedes even the hidden chest alias
				# generated for scene 46. Its bare tabletop remains after pickup.
				var npc := DataDB.original_npc(interactable["id"])
				if active and npc.has("rescue"):
					var captive: Dictionary = npc["rescue"]
					_add_door(interactable, captive)
					_add_actor(exp._rules.tile_from_array(captive["tile"], Vector2i.ZERO), captive["hero"])
					continue
				if active and interactable.has("book_tile"):
					type_value = "book"
				elif interactable.has("chest") and (active or DataDB.chest_opened(interactable)):
					type_value = "chest"
				elif not active:
					continue
			if type_value == "chest" and not exp._rules.physical_chest(interactable):
				continue
			if type_value == "battle":
				var group := str(interactable.get("visit_group", ""))
				if layouts.has(group):
					if not grouped.has(group):
						grouped[group] = []
					grouped[group].append(interactable)
				else:
					_add_encounter_marker(interactable, interactable.get("tile", []), float(idx) * 1.1)
				continue
			if type_value == "dialogue":
				continue
			var marker_tile = exp._rules.tile_from_array(interactable.get("tile", []), Vector2i(-1, -1))
			if marker_tile.x < 0:
				continue
			_add_world_prop(marker_tile, type_value, interactable, float(idx) * 1.1)
	for group: String in grouped:
		var profile: Dictionary = layouts[group]
		_add_encounter_group(group, grouped[group], float(profile.get("height_tiles", 0.0)))
	_rebuild_lock_markers()
	_add_encounter_marker(exp.room.get("event", {}), exp.room.get("event_tile", []), 0.0)
	refresh_encounter_markers()


func refresh_encounter_markers() -> void:
	for marker in _encounter_markers:
		marker.visible = exp._rules.encounter_active(_encounter_markers[marker])


func _rebuild_lock_markers() -> void:
	for raw in exp.room.get("exits", []):
		var portal: Dictionary = exp._resolve_original_portal(raw)
		if portal.has("unlock"):
			_add_door(portal, portal["unlock"])
	for lock in exp.room.get("walk_locks", []):
		_add_door(lock, lock)
	var seal: Dictionary = exp.room.get("sealed_door", {})
	if not seal.is_empty() and DataDB.active_scene_for_room(exp.current_room_id) in PackedInt32Array(seal["scenes"]):
		_add_door(seal, seal)


func _add_door(location: Dictionary, lock: Dictionary) -> void:
	if not lock.has("doorFrames") or exp._rules.door_is_open(lock):
		return
	var tile: Vector2i = exp._rules.tile_from_array(location["tile"], Vector2i.ZERO)
	var door := LockedDoor.new()
	door.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	door.name = lock.get("flag", "SealedDoor")
	door.rows = lock["doorFrames"]
	if location.has("unlock"):
		door.columns = maxi(1, location.get("tiles", []).size())
	door.position = exp._tile_center(tile)
	door.scale = Vector2.ONE * exp.tile_size
	exp._marker_layer.add_child(door)


func open_door(flag: String) -> void:
	_rebuild_tile_patches()
	var door := exp._marker_layer.get_node_or_null(flag) as LockedDoor
	if flag.begins_with("door-cross-"):
		# A seal, not a gate drawn across the cemetery path.
		door = LockedDoor.new()
		door.position = exp._tile_center(exp.player_tile + exp._rules.direction_vector(exp.player_direction))
		door.scale = Vector2.ONE * exp.tile_size
		exp._marker_layer.add_child(door)
	if door == null:
		return
	var tween: Tween = exp.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(door, "lift", 1.0, 0.34)
	await tween.finished
	if is_instance_valid(door):
		door.queue_free()


func _fairy_texture(art: int) -> Texture2D:
	if _fairy_textures.has(art):
		return _fairy_textures[art]
	var guide := art == 17
	var path := "res://assets/characters/npc/fairy_guide.png" if guide else "res://assets/characters/npc/fairy_heal.png"
	if not ResourceLoader.exists(path):
		return null
	var sheet := (load(path) as Texture2D).get_image()
	var shades: Array = FAIRY_PALETTES[art]
	var indexed := GUIDE_SHADES if guide else HEALER_SHADES
	var palette := {}
	for i in indexed.size():
		palette[indexed[i]] = Color.hex((int(shades[i]) << 8) | 0xff)
	for y in range(60, 90):
		for x in sheet.get_width():
			var pixel := sheet.get_pixel(x, y)
			if pixel.a > 0.0:
				var key := pixel.to_rgba32() >> 8
				if palette.has(key):
					sheet.set_pixel(x, y, palette[key])
	var texture := ImageTexture.create_from_image(sheet)
	_fairy_textures[art] = texture
	return texture


func _add_fairy(root: Node2D, art: int, phase: float) -> void:
	const BASE_Y := -14.0
	var fairy := Sprite2D.new()
	fairy.name = "Fairy%d" % art
	fairy.texture = _fairy_texture(art)
	fairy.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	fairy.region_enabled = true
	fairy.region_rect = FAIRY_FRAMES[0]
	fairy.position.y = BASE_Y
	fairy.scale = Vector2(3.0, 3.0)
	var shadow := _make_ellipse(17.0, 5.0, Color(0.02, 0.01, 0.07, 0.45))
	shadow.position.y = BASE_Y + 30.0
	root.add_child(shadow)
	root.add_child(fairy)
	exp._animated_props.append({
		"node": fairy, "base_y": BASE_Y, "amp": 3.0, "speed": 3.4, "phase": phase,
		"anim_frames": FAIRY_FRAMES, "anim_fps": 4.5,
	})


# The generated HD strips contain the source's front-facing row only.
# Other source orientations keep their existing original sprite sheets.
const HD_MAP_NPC_ART := [12, 13]
const ORIGINAL_MAP_NPC_CELL := Vector2(18, 30)
const HD_MAP_NPC_SCALE := 6.0


func _add_map_npc(root: Node2D, data: Dictionary, art: int, phase: float) -> void:
	var npc := DataDB.original_npc(data["id"])
	var sheet: Dictionary = npc.get("map_sheet", {})
	if sheet.is_empty():
		push_error("Missing NPC sprite layout for %s (art %d)" % [data["id"], art])
		return
	var row := int(sheet["row"])
	var hd := art in HD_MAP_NPC_ART and row == 2
	var cell := ORIGINAL_MAP_NPC_CELL * (HD_MAP_NPC_SCALE if hd else 1.0)
	var path := "res://assets/characters/npc/source_sprites/%d%s" % [art, "-hd.webp" if hd else ".png"]
	if not ResourceLoader.exists(path):
		push_error("Missing NPC sprite for %s (art %d)" % [data["id"], art])
		return
	var texture := load(path) as Texture2D
	var columns := int(sheet["columns"])
	if texture == null or texture.get_size() != Vector2(columns * cell.x, cell.y * (1 if hd else 4)):
		push_error("Invalid NPC sprite sheet: " + path)
		return
	# Source sprites use 18×30 cells on a 16×16 tile grid. Anchor the
	# bottom edge of each cell to its tile, just like hero walk sheets.
	var actor := Sprite2D.new()
	actor.name = data["id"]
	actor.texture = texture
	actor.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	actor.region_enabled = true
	actor.scale = Vector2.ONE * (exp.tile_size / 16.0) * (ORIGINAL_MAP_NPC_CELL.y / cell.y)
	actor.position.y = (exp.tile_size - cell.y * actor.scale.y) * 0.5
	var frames := []
	for col in columns:
		frames.append(Rect2(Vector2(col * cell.x, 0.0 if hd else row * cell.y), cell))
	actor.region_rect = frames[0]
	root.add_child(actor)
	if sheet["animated"]:
		exp._animated_props.append({
			"node": actor, "base_y": actor.position.y, "amp": 0.0, "phase": phase,
			"anim_frames": frames, "anim_fps": 4.5,
		})


func _add_actor(tile: Vector2i, hero: String) -> void:
	var entry: Dictionary = exp._walk_entry_for_character(hero)
	var sprite := Sprite2D.new()
	sprite.name = hero
	sprite.texture = load(entry["path"])
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.hframes = int(entry["columns"])
	sprite.vframes = int(entry["rows"])
	sprite.frame = entry["row_order"].find("down") * sprite.hframes + 1
	sprite.position = exp._tile_center(tile)
	sprite.offset.y = (float(exp.tile_size) - float(entry["frame_height"])) * 0.5
	exp._marker_layer.add_child(sprite)


func _add_world_prop(tile: Vector2i, type_value: String, data: Dictionary, phase: float) -> void:
	var art := int(data.get("visual_art", data.get("art", 0)))
	if type_value == "npc" and MissionDirector.HEROES.has(art):
		_add_actor(tile, MissionDirector.HEROES[art])
		return
	if type_value == "npc" and art in [30, 42]:
		return # Invisible scenery hotspots have no world sprite.
	var prop_root := Node2D.new()
	prop_root.position = exp._tile_center(exp._rules.tile_from_array(data.get("visual_tile", []), tile))
	exp._marker_layer.add_child(prop_root)
	match type_value:
		"book":
			var book := TableBook.new()
			book.name = "MagicBook"
			book.green = int(data["book_tile"]) == 60
			book.scale = Vector2(4, 4)
			prop_root.add_child(book)
		"npc":
			if art == 20 and data.get("service") == "magic":
				art = MAGIC_FAIRY
			if FAIRY_PALETTES.has(art):
				_add_fairy(prop_root, art, phase)
			else:
				_add_map_npc(prop_root, data, art, phase)
		"chest":
			_render_chest(prop_root, data)
		_:
			var glint := _make_diamond(9.0, Color(0.98, 0.90, 0.62, 0.80))
			glint.position = Vector2(0.0, -8.0)
			prop_root.add_child(glint)
			exp._animated_props.append({"node": glint, "base_y": -8.0, "amp": 2.5, "speed": 3.0, "phase": phase})


# Opt-in visual profiles fold adjacent source records into one actor. The
# records themselves still drive movement, victory, and room re-entry.
func _add_encounter_group(id: String, entries: Array, height_tiles: float) -> void:
	var footprint := Rect2i()
	var tiles := {}
	var first: Dictionary = entries[0]
	var compatible := height_tiles > 0.0 and entries.size() > 1
	for entry: Dictionary in entries:
		var cell: Vector2i = exp._rules.tile_from_array(entry.get("tile", []), Vector2i(-1, -1))
		if cell.x < 0 or cell.y < 0 or entry.get("hiddenMarker", false) \
				or (entry.get("hotspot", false) and not entry.has("markerTile")) \
				or entry.get("encounter") != first.get("encounter") \
				or entry.get("flag") != first.get("flag") \
				or entry.get("originalDoneEvent") != first.get("originalDoneEvent"):
			compatible = false
			break
		var rect := Rect2i(cell, Vector2i.ONE)
		footprint = footprint.merge(rect) if footprint.has_area() else rect
		tiles[cell] = true
	if compatible and footprint.size.y == 1 and tiles.size() == footprint.size.x:
		_add_encounter_marker(first, first.get("tile", []), 0.0, footprint, height_tiles, id)
		return
	for i in entries.size():
		var entry: Dictionary = entries[i]
		_add_encounter_marker(entry, entry.get("tile", []), float(i) * 1.1)


func _add_encounter_marker(data: Dictionary, default_tile: Variant, phase: float,
		footprint := Rect2i(), height_tiles := 0.0, group_id := "") -> void:
	# Walking into a hotspot and drawing its optional visible actor are separate.
	# Room snapshots are already filtered to the active original scene.
	if data.is_empty() or data.get("hiddenMarker", false):
		return
	if data.get("hotspot", false) and not data.has("markerTile"):
		return
	var tile: Vector2i = exp._rules.tile_from_array(data.get("markerTile", default_tile), Vector2i(-1, -1))
	if tile.x < 0 or tile.y < 0:
		return
	var encounter_id := str(data.get("encounter", ""))
	var encounter: Dictionary = DataDB.encounters.get(encounter_id, {})
	var enemies: Array = encounter.get("enemies", [])
	if enemies.is_empty():
		return
	var tex: Texture2D = DataDB.scene_art(DataDB.enemy_art(str(enemies[0])))
	if tex == null:
		return
	var marker := Node2D.new()
	marker.name = "Encounter_" + (str(data.get("id", encounter_id)) if group_id.is_empty() else group_id)
	marker.position = exp._tile_center(tile)
	var tile_size: float = exp.tile_size
	if footprint.has_area():
		marker.position = Vector2(footprint.position.x + footprint.size.x * 0.5, footprint.end.y) * tile_size
	exp._marker_layer.add_child(marker)
	_encounter_markers[marker] = data
	var floor_width := float(footprint.size.x) * tile_size
	var floor_y := -3.0 if footprint.has_area() else 18.0
	var aura := _make_ellipse(floor_width * 0.47 if footprint.has_area() else 30.0,
		12.0, Color(0.78, 0.16, 0.24, 0.40))
	aura.position.y = floor_y
	marker.add_child(aura)
	var shadow := _make_ellipse(floor_width * 0.41 if footprint.has_area() else 24.0,
		8.0, Color(0.0, 0.0, 0.0, 0.48))
	shadow.position.y = floor_y
	marker.add_child(shadow)
	var sprite := Sprite2D.new()
	sprite.name = "EncounterSprite"
	sprite.texture = tex
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if footprint.has_area():
		var height := height_tiles * tile_size
		sprite.scale = Vector2(floor_width, height) / tex.get_size()
		sprite.position.y = -height * 0.5
	else:
		sprite.scale = Vector2.ONE * DataDB.enemy_scale(tex, 104.0, 0.14, 1.8)
		sprite.position.y = -24.0
		exp._animated_props.append({"node": sprite, "base_y": -24.0, "amp": 3.0, "speed": 2.6, "phase": phase})
	marker.add_child(sprite)


func _render_chest(prop_root: Node2D, data: Dictionary) -> void:
	# The map already contains chest pixels. Cover the exact tile without bobbing.
	var sprite := Sprite2D.new()
	sprite.texture = preload("res://assets/props/chest_open.png") if DataDB.chest_opened(data) else preload("res://assets/props/chest_closed_1.png")
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	prop_root.add_child(sprite)


# Each cell fills one map tile. Rows are ordered from lintel to threshold
# as in the scene's sprite-30 placements, including the two-wide gate.
class LockedDoor extends Node2D:
	const SHEET := preload("res://assets/props/door_panels.png")
	const CELL := 24
	# One-based source frame -> local panel (wood, bars, crest,
	# lintel, magic, final seal). The two iron styles share a crest.
	const PANEL := {4: 0, 9: 1, 5: 2, 10: 2, 6: 3, 7: 4, 8: 5}
	var rows: Array = []
	var columns := 1
	var lift := 0.0:
		set(value):
			lift = value
			queue_redraw()

	func _draw() -> void:
		if rows.is_empty():
			var glow := Color(1.0, 0.88, 0.58, 1.0 - lift)
			draw_rect(Rect2(-0.06, -0.48 - lift, 0.12, 0.94), glow)
			draw_rect(Rect2(-0.32 - lift, -0.19, 0.64 + lift * 2, 0.12), glow)
			return
		# Retract into the wall. Clip the uppermost visible panel at the
		# lintel instead of scaling the whole door or painting over the arch.
		var rise := roundf(lift * rows.size() * CELL) / CELL
		for y in rows.size():
			var clipped := clampf(rise - y, 0.0, 1.0)
			if clipped >= 1.0:
				continue
			var src := Rect2(PANEL[int(rows[y])] * CELL, clipped * CELL, CELL, (1.0 - clipped) * CELL)
			for x in columns:
				var dst := Rect2(x - 0.5, y + 0.5 - rows.size() - rise + clipped, 1.0, 1.0 - clipped)
				draw_texture_rect_region(SHEET, dst, src)


# A closed, gilt-edged volume at the same 16px grid as the tabletop books.
class TableBook extends Node2D:
	var green := false

	func _draw() -> void:
		draw_rect(Rect2(-7, -5, 15, 13), Color("130e1b88"))
		draw_rect(Rect2(-7, -6, 14, 13), Color("231326"))
		draw_rect(Rect2(-6, -7, 12, 14), Color("133730" if green else "521221"))
		draw_rect(Rect2(-6, 5, 12, 1), Color("196346" if green else "aa2725"))
		draw_rect(Rect2(-4, 3, 10, 2), Color("b37841"))
		draw_rect(Rect2(-3, 3, 8, 1), Color("ffedac"))
		draw_rect(Rect2(-5, -7, 11, 9), Color("125232" if green else "95181b"))
		draw_rect(Rect2(-4, -6, 9, 7), Color("1a7841" if green else "b1261e"))
		draw_rect(Rect2(-6, -5, 1, 9), Color("44a966" if green else "ed4831"))
		draw_rect(Rect2(-5, -7, 11, 1), Color("49ad63" if green else "e6522b"))
		var gold := Color("ffcf62")
		draw_rect(Rect2(-3, -5, 7, 2), Color("682020"))
		draw_rect(Rect2(-2, -5, 5, 1), gold)
		for x in [-2, 0, 2]:
			draw_rect(Rect2(x, -2, 1, 1), gold)
		draw_rect(Rect2(-4, 0, 9, 1), gold)
