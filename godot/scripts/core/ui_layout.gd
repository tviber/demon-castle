extends RefCounted

const COMPACT_MAX_HEIGHT := 640.0
const COMPACT_MAX_WIDTH := 1000.0
const MIN_BODY_FONT := 17
const MIN_TITLE_FONT := 18
const MIN_UI_SCALE := 1.0
const MAX_UI_SCALE := 2.4


static func window_size(context: Node) -> Vector2:
	var window := context.get_window()
	if window != null:
		var size := Vector2(window.size)
		if size.x > 1.0 and size.y > 1.0:
			return size
	var display_size := Vector2(DisplayServer.window_get_size())
	if display_size.x > 1.0 and display_size.y > 1.0:
		return display_size
	var viewport := context.get_viewport()
	if viewport != null:
		return viewport.get_visible_rect().size
	return Vector2(1280.0, 720.0)


static func viewport_size(context: Node) -> Vector2:
	var viewport := context.get_viewport()
	if viewport == null:
		return Vector2(1280.0, 720.0)
	return viewport.get_visible_rect().size


static func window_to_viewport_scale(context: Node) -> float:
	var physical := window_size(context)
	var logical := viewport_size(context)
	if physical.x <= 1.0 or physical.y <= 1.0 or logical.x <= 1.0 or logical.y <= 1.0:
		return 1.0
	return minf(physical.x / logical.x, physical.y / logical.y)


static func is_compact(context: Node) -> bool:
	var physical := window_size(context)
	return is_portrait(context) or physical.x < COMPACT_MAX_WIDTH or physical.y < COMPACT_MAX_HEIGHT


static func design_scale(context: Node) -> float:
	if is_portrait(context) and OS.has_feature("android"):
		var dpi := maxf(160.0, float(DisplayServer.screen_get_dpi()))
		var design_width := clampf(window_size(context).x * 160.0 / dpi, 320.0, 540.0)
		return viewport_size(context).x / design_width
	var stretch := window_to_viewport_scale(context)
	if stretch <= 0.001:
		return MIN_UI_SCALE
	return clampf(1.0 / stretch, MIN_UI_SCALE, MAX_UI_SCALE)


static func design_size(context: Node) -> Vector2:
	var logical := viewport_size(context)
	return logical / design_scale(context)


static func apply_design_canvas(canvas: Control, context: Node) -> void:
	var scale_value := design_scale(context)
	canvas.scale = Vector2(scale_value, scale_value)
	canvas.size = viewport_size(context) / scale_value
	canvas.pivot_offset = Vector2.ZERO


static func is_portrait(context: Node) -> bool:
	return bool(context.get_window().get_meta("portrait_layout", false)) and window_size(context).aspect() < 1.0


static func portrait_safe_rect(context: Node, view_size: Vector2) -> Rect2:
	if not OS.has_feature("android"):
		return Rect2(Vector2.ZERO, view_size)
	var window := context.get_window()
	var physical := Rect2(Vector2(DisplayServer.window_get_position(window.get_window_id())), window_size(context))
	var area := physical.intersection(Rect2(DisplayServer.get_display_safe_area()))
	if not area.has_area():
		return Rect2(Vector2.ZERO, view_size)
	var scale := view_size / physical.size
	return Rect2((area.position - physical.position) * scale, area.size * scale)


static func portrait_dock(context: Node, view_size: Vector2) -> Rect2:
	var safe := portrait_safe_rect(context, view_size)
	var height := clampf(safe.size.y * 0.40, safe.size.x * 0.63, safe.size.x * 0.91)
	return Rect2(safe.end - Vector2(safe.size.x, height), Vector2(safe.size.x, height))


static func portrait_action_slot(dock: Rect2) -> Rect2:
	var button_width := minf(dock.size.x * 0.34, 144.0)
	return Rect2(Vector2(dock.end.x - button_width - 14.0, dock.position.y + 14.0),
		Vector2(button_width, 48.0))


static func add_portrait_dock(parent: Control) -> Panel:
	var dock := Panel.new()
	dock.name = "PortraitDock"
	dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dock.visible = false
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#181f36")
	style.border_color = Color("#ad8153")
	style.border_width_top = 2
	dock.add_theme_stylebox_override("panel", style)
	parent.add_child(dock)
	parent.move_child(dock, 0)
	return dock


static func fit_portrait_dock(panel: Control, dock: Rect2, view_size: Vector2) -> void:
	panel.position = Vector2(0, dock.position.y)
	panel.size = Vector2(view_size.x, view_size.y - dock.position.y)
