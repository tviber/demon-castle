extends Control

var stage_texture: Texture2D
var _focus_y := 0.5


func setup(path: String, focus_y: float = 0.5) -> void:
	stage_texture = load(path) as Texture2D
	_focus_y = focus_y
	queue_redraw()


func _draw() -> void:
	if stage_texture == null or size.x <= 0.0 or size.y <= 0.0:
		return
	var native := stage_texture.get_size()
	var region_size := size / maxf(size.x / native.x, size.y / native.y)
	var focus := Vector2(0.5, _focus_y) * native
	var origin := (focus - region_size * 0.5).clamp(Vector2.ZERO, native - region_size)
	draw_texture_rect_region(stage_texture, Rect2(Vector2.ZERO, size), Rect2(origin, region_size))
