extends PanelContainer


func configure(fill: Color, radius: int, padding: float, shadow: bool) -> void:
	radius = clampi(radius, 12, 18)
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_border_width_all(0)
	if fill.a > 0.01:
		style.border_width_top = 1
		style.border_color = Color(1, 1, 1, 0.065)
		style.border_blend = true
	style.set_corner_radius_all(radius)
	style.corner_detail = 8
	style.content_margin_left = padding
	style.content_margin_right = padding
	style.content_margin_top = padding
	style.content_margin_bottom = padding
	if shadow:
		style.shadow_color = Color(0, 0, 0, 0.38)
		style.shadow_size = maxi(8, radius + 2)
		style.shadow_offset = Vector2(0.0, 5.0)
		style.anti_aliasing = true
	add_theme_stylebox_override("panel", style)
	queue_redraw()
