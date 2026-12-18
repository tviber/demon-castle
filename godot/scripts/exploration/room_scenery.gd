extends Node2D

const ROOM_TEXTURE := preload("res://scripts/core/room_texture.gd")
const MANIFEST := "res://data/room_scenery.json"

static var _manifest: Dictionary
static var _textures: Dictionary
var _pieces: Dictionary
var _replacement_props: Array[Node2D]


func rebuild(room: Dictionary, base: Texture2D) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_pieces.clear()
	_replacement_props.clear()
	if not base is ROOM_TEXTURE:
		return
	if _manifest.is_empty():
		_manifest = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	var layout: PackedInt32Array = base.layout
	if layout.size() < 2 or layout[0] <= 0:
		return
	var width := layout[0]
	for row in _manifest.rooms.get(room.id, []):
		var family: String = row[0]
		var x := int(row[1])
		var y := int(row[2])
		var profile: Dictionary = _manifest.profiles[family]
		if _matches_layout(layout, width, x, y, profile.tiles):
			_add_object(family, x, y, profile, true)


func _add_object(family: String, x: int, y: int, profile: Dictionary, base: bool) -> Node2D:
	var side := ROOM_TEXTURE.SIDE
	var masks: Array = profile.masks
	var object := Node2D.new()
	object.name = "%s_%d_%d" % [family, x, y]
	# A prop's bottom cell and the player use the same tile-center depth.
	# All parts move as one CanvasItem; the top never gets its own depth.
	object.position = Vector2(x + 0.5, y + masks.size() - 0.5) * side
	add_child(object)
	for dy in range(masks.size()):
		var part := Sprite2D.new()
		part.texture = _tile_texture(int(profile.tiles[dy]), masks[dy])
		part.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		part.position.y = (dy + 1 - masks.size()) * side
		object.add_child(part)
		if base:
			_pieces[Vector2i(x, y + dy)] = part
	return object


static func _matches_layout(layout: PackedInt32Array, width: int, x: int, y: int, tiles: Array) -> bool:
	if x < 0 or x >= width or y < 0:
		return false
	for dy in tiles.size():
		var index := 1 + (y + dy) * width + x
		if index >= layout.size() or layout[index] != int(tiles[dy]):
			return false
	return true


func apply_map_patches(cells: Array, records: Array) -> void:
	# A live source tile replacement always wins over baked scenery art.
	var replaced := {}
	for cell in cells:
		replaced[Vector2i(int(cell[0]), int(cell[1]))] = int(cell[2])
	for tile in _pieces:
		_pieces[tile].visible = not replaced.has(tile)
	for node in _replacement_props:
		remove_child(node)
		node.queue_free()
	_replacement_props.clear()
	for record in records:
		var family: String = record[0]
		var x := int(record[1])
		var y := int(record[2])
		var profile: Dictionary = _manifest.profiles[family]
		var matches := true
		for dy in profile.tiles.size():
			if replaced.get(Vector2i(x, y + dy), -1) != int(profile.tiles[dy]):
				matches = false
				break
		if matches:
			_replacement_props.append(_add_object(family, x, y, profile, false))


static func _tile_texture(tile: int, mask: String) -> Texture2D:
	var key := "%d:%s" % [tile, mask]
	if _textures.has(key):
		return _textures[key]
	var atlas: Image = ROOM_TEXTURE.atlas
	var side := ROOM_TEXTURE.SIDE
	var scale := side / 16
	var cols := atlas.get_width() / side
	var cell := atlas.get_region(Rect2i(Vector2i(tile % cols, tile / cols) * side, Vector2i.ONE * side))
	cell.convert(Image.FORMAT_RGBA8)
	var pixels := cell.get_data()
	for sy in range(16):
		var row := mask.substr(sy * 4, 4).hex_to_int()
		for sx in range(16):
			if row & (1 << sx):
				continue
			for dy in range(scale):
				for dx in range(scale):
					var offset := ((sy * scale + dy) * side + sx * scale + dx) * 4
					pixels[offset + 3] = 0
	cell.set_data(side, side, false, Image.FORMAT_RGBA8, pixels)
	var texture := ImageTexture.create_from_image(cell)
	_textures[key] = texture
	return texture
