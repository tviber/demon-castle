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
	if is_portrait(context) and (OS.has_feature("android") or context.get_window().has_meta("test_dpi")):
		var dpi := maxf(160.0, float(context.get_window().get_meta("test_dpi", DisplayServer.screen_get_dpi())))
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
	if context.get_window().has_meta("test_safe_fraction"):
		var safe: Rect2 = context.get_window().get_meta("test_safe_fraction")
		return Rect2(safe.position * view_size, safe.size * view_size)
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
	# Godot rounds the stretched viewport and the canvas independently. Bleed
	# the opaque surface past all three edges, not the safe touch coordinates.
	var bleed := Vector2(2, 2)
	panel.position = Vector2(-bleed.x, floorf(dock.position.y))
	panel.size = view_size.ceil() + bleed - panel.position


# A preferred extent is a ceiling, never a minimum captured before OS rotation.
# A zero axis follows content; only scale if the natural minimum still cannot fit.
static func bind_panel(host: Control, panel: PanelContainer, preferred: Vector2, inset := Vector2(12, 12), at_bottom := false) -> void:
	var fit := func() -> void:
		if not panel.is_inside_tree() or host.size.x < 1 or host.size.y < 1:
			return
		var safe := portrait_safe_rect(host, host.size)
		place_panel(panel, safe, preferred, inset, at_bottom)
	host.resized.connect(fit)
	panel.minimum_size_changed.connect(fit)
	fit.call()


static func place_panel(panel: PanelContainer, safe: Rect2, preferred: Vector2, inset: Vector2, at_bottom := false) -> void:
	var available := (safe.size - inset * 2).max(Vector2.ONE)
	var extent := preferred.min(available).max(panel.get_combined_minimum_size()).max(Vector2.ONE)
	var ratio := minf(1.0, minf(available.x / extent.x, available.y / extent.y))
	panel.size = extent
	panel.scale = Vector2.ONE * ratio
	panel.position = (safe.get_center() - extent * ratio * 0.5).floor()
	if at_bottom:
		panel.position.y = floorf(safe.end.y - inset.y - extent.y * ratio)


# Depend on the available parent width, never the row's own intrinsic minimum.
static func adaptive_row(host: Control, stack_below: float = 440.0) -> BoxContainer:
	var row := BoxContainer.new()
	var adapt := func() -> void:
		if is_instance_valid(row):
			row.vertical = host.size.x < stack_below
	host.resized.connect(adapt)
	row.tree_exiting.connect(host.resized.disconnect.bind(adapt), CONNECT_ONE_SHOT)
	adapt.call()
	return row
