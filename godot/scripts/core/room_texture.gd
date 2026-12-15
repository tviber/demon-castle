extends ImageTexture
# Do not mark as a tool script: editor export would serialize the full RGB image.

# A room is a regular Texture2D for both exploration and combat. Assemble once
# on resource load, not per frame; keep just one shared atlas in CPU memory.
const SIDE := 64
static var atlas: Image

@export var layout: PackedInt32Array:
	set(value):
		layout = value
		if layout.is_empty():
			return
		if atlas == null:
			atlas = load("res://assets/maps/fullroom/atlas.webp").get_image()
		var cols := atlas.get_width() / SIDE
		var width := layout[0]
		var height := (layout.size() - 1) / width
		var image := Image.create_empty(width * SIDE, height * SIDE, false, atlas.get_format())
		for i in range(width * height):
			var tile := layout[i + 1]
			var src := Vector2i(tile % cols, tile / cols) * SIDE
			var dst := Vector2i(i % width, i / width) * SIDE
			image.blit_rect(atlas, Rect2i(src, Vector2i(SIDE, SIDE)), dst)
		set_image(image)
