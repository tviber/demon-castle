extends Node2D
## Read-only overlay. Never probe by taking a step or calling check_lock (consumes keys).

var world
var reference: Dictionary
var nearest: Dictionary
var landing := Vector2i(-1, -1)
var _scene := -1
var _signature: Array = []
var _caption := Label.new()


func _ready() -> void:
	name = "PortalGraybox"
	world = get_parent()
	z_index = 3000
	reference = JSON.parse_string(FileAccess.get_file_as_string("res://dev/portal_reference.json"))
	var layer := CanvasLayer.new()
	layer.layer = 80
	add_child(layer)
	layer.add_child(_caption)
	_caption.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_caption.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption.add_theme_font_size_override("font_size", 17)
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("#07101de8")
	_caption.add_theme_stylebox_override("normal", panel)
	GameState.state_changed.connect(func(): _signature.clear())
	_process(0)


func _process(_delta: float) -> void:
	var scene := int(GameState.current_original_scene)
	var screen: Vector2 = get_canvas_transform() * world._tile_center(world.player_tile)
	var top := screen.y > get_viewport_rect().size.y * 0.6
	var signature := [scene, world.current_room_id, world.player_tile, top]
	if signature == _signature:
		return
	if _scene != scene and _scene >= 0:
		landing = world.player_tile
	_signature = signature
	_scene = scene
	queue_redraw()
	nearest = {}
	var distance := INF
	for raw in world.room.get("exits", []):
		var link: Dictionary = world._rules.resolve_original_portal(raw)
		if link.is_empty():
			continue
		for tile in _tiles(link):
			var d: float = tile.distance_squared_to(world.player_tile)
			if d < distance:
				distance = d
				nearest = link
	var text := "场景 %d  绿：可走  红：阻挡  金：门格与步向  紫：原作门格  青：实际落点 %s" % [_scene, str(landing) if landing.x >= 0 else "—"]
	if not nearest.is_empty():
		var command := str(nearest.get("originalCommand", ""))
		var src: Dictionary = reference.get(str(_scene), {}).get(command, {})
		text += "\n最近门 %s %s → %s %s" % [_tiles(nearest), world._rules.exit_step_direction(nearest), nearest.get("room", ""), nearest.get("arrival_tile", [])]
		for condition in [nearest, nearest.get("unlock", {})]:
			for flag in condition.get("requires", {}).get("flags", []):
				text += "  %s=%s" % [flag, GameState.flags.get(flag, false)]
		if not src.is_empty():
			text += "\n原作 %s %s → 场景 %d %s  mode=%d" % [command, src.tiles, src.scene, src.landing, src.mode]
	_caption.text = text
	_caption.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE)
	_caption.grow_vertical = Control.GROW_DIRECTION_END if top else Control.GROW_DIRECTION_BEGIN


func _tiles(link: Dictionary) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for pair in [link.get("tile", [])] + link.get("tiles", []):
		if pair.size() == 2 and Vector2i(pair[0], pair[1]) not in result:
			result.append(Vector2i(pair[0], pair[1]))
	return result


func _cell(tile: Vector2i) -> Rect2:
	var size := Vector2.ONE * float(world.tile_size)
	return Rect2(world._tile_center(tile) - size * 0.5, size)


func _draw() -> void:
	for y in int(world.room.get("height", 0)):
		for x in int(world.room.get("width", 0)):
			var tile := Vector2i(x, y)
			var free: bool = world._rules.is_tile_walkable_in(world.room, tile)
			draw_rect(_cell(tile).grow(-1), Color("#40ff8840") if free else Color("#ff305040"))
	for src in reference.get(str(_scene), {}).values():
		for pair in src.tiles:
			draw_rect(_cell(Vector2i(pair[0], pair[1])).grow(-3), Color.MAGENTA, false, 4)
	for raw in world.room.get("exits", []):
		var link: Dictionary = world._rules.resolve_original_portal(raw)
		if link.is_empty():
			continue
		var axis := Vector2(world._rules.direction_vector(world._rules.exit_step_direction(link)))
		for tile in _tiles(link):
			var center := _cell(tile).get_center()
			draw_rect(_cell(tile).grow(-8), Color.GOLD, false, 4)
			for side in [-1, 1]:
				draw_line(center + axis * 9, center - axis * 6 + axis.orthogonal() * 13 * side, Color.GOLD, 5)
	if landing.x >= 0:
		draw_rect(_cell(landing).grow(-5), Color.CYAN, false, 5)
