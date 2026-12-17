extends CanvasLayer

signal move_pressed(direction: String)
signal menu_pressed
signal map_requested
signal message_closed
signal virtual_stick_cancelled

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const DialogueCard = preload("res://scripts/exploration/dialogue_card.gd")
const UILayout = preload("res://scripts/core/ui_layout.gd")

var overlay_host: Control

var _theme: Theme
var _root: Control
var _area_panel: PanelContainer
var _room_label: Label
var _banner_panel: PanelContainer
var _banner_area_label: Label
var _banner_room_label: Label
var _banner_subtitle_label: Label
var _toast_panel: PanelContainer
var _toast_label: Label
var _message_dim: ColorRect
var dialogue: DialogueCard
var _message_close: Button
var _pages: Array = []
var dialogue_focus := Vector2i(-1, -1)
var _flash_rect: ColorRect
var _vignette_rect: TextureRect
var _heal_light: TextureRect
var _menu_button: Button
var _map_button: Button
var _room: Dictionary = {}
var _banner_tween: Tween
var _toast_tween: Tween
var _toast_queue: Array[Dictionary] = []
var _toast_showing := false
var _flash_tween: Tween
var _heal_tween: Tween
var _portrait_panel: Panel
var _stick_base: Control
var _stick_thumb: Control
var _message_open := false
var _controls_enabled := true


func _ready() -> void:
	layer = 40
	_theme = UIStyle.make_theme()
	_build_interface()
	_apply_responsive_layout()
	get_viewport().size_changed.connect(_on_viewport_resized)


func refresh_world_hud(room: Dictionary) -> void:
	_room = room
	if room.is_empty():
		return
	_room_label.text = DataDB.room_display_name(str(room.get("id", "")))
	if _area_panel != null:
		_area_panel.reset_size()


func show_room_banner(room: Dictionary) -> void:
	if room.is_empty():
		return
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_panel.visible = false
	_room_label.modulate = Color(1.0, 0.93, 0.78, 1.0)
	_banner_tween = create_tween()
	_banner_tween.tween_property(_room_label, "modulate", Color.WHITE, 0.7)


func show_toast(message: String, tone: String = "gold", duration: float = 2.4) -> void:
	if message.is_empty():
		return
	if _toast_queue.is_empty() or _toast_queue.back()["message"] != message:
		_toast_queue.append({"message": message, "tone": tone, "duration": duration})
	_drain_toasts()


func _show_toast_now(message: String, tone: String, duration: float) -> void:
	_toast_showing = true
	_toast_label.text = message
	_toast_panel.add_theme_stylebox_override("panel", _toast_style(tone))
	_toast_label.add_theme_color_override("font_color", _toast_text_color(tone))
	_toast_panel.visible = true
	_toast_panel.modulate = Color(1, 1, 1, 0)
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast_panel, "modulate", Color(1, 1, 1, 1), 0.12)
	_toast_tween.tween_interval(maxf(duration, 0.8))
	_toast_tween.tween_property(_toast_panel, "modulate", Color(1, 1, 1, 0), 0.28)
	_toast_tween.tween_callback(_hide_toast)


func set_controls_enabled(value: bool) -> void:
	_controls_enabled = value
	if value:
		_drain_toasts()
	if _menu_button != null:
		_menu_button.disabled = not value
		_menu_button.modulate = Color(1, 1, 1, 1) if value else Color(1, 1, 1, 0.55)
	if _map_button != null:
		_map_button.disabled = not value
	set_virtual_stick(Vector2.ZERO, Vector2.ZERO, false)


func set_world_hud_visible(value: bool) -> void:
	if _root != null:
		_root.visible = value
		if value:
			_drain_toasts()
	set_virtual_stick(Vector2.ZERO, Vector2.ZERO, false)


func set_virtual_stick(center: Vector2, offset: Vector2, visible_value: bool) -> void:
	if _stick_base == null:
		return
	var portrait := UILayout.is_portrait(self)
	_stick_base.visible = (visible_value or (portrait and _controls_enabled)) and _root.visible and not _message_open
	if not visible_value:
		if portrait:
			_stick_base.position = portrait_stick_zone().get_center() - _stick_base.size * 0.5
			_stick_thumb.position = (_stick_base.size - _stick_thumb.size) * 0.5
		return
	var local_center := _root.get_global_transform_with_canvas().affine_inverse() * center
	var radius := _stick_base.size * 0.5
	var thumb_travel := 42.0
	if portrait:
		var zone := portrait_stick_zone()
		var lower := zone.position + radius
		var upper := zone.end - radius
		# Keep the artwork in its zone without changing the world input origin.
		local_center = local_center.clamp(lower.min(zone.get_center()), upper.max(zone.get_center()))
		thumb_travel = minf(thumb_travel, radius.x - _stick_thumb.size.x * 0.5)
	_stick_base.position = local_center - radius
	_stick_thumb.position = (_stick_base.size - _stick_thumb.size) * 0.5 + offset.limit_length(thumb_travel)


func hide_room_banner() -> void:
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_hide_banner()


func show_dialogue(pages: Array) -> void:
	_pages = pages.duplicate()
	advance_message()


func advance_message() -> void:
	if _pages.is_empty():
		close_message()
		return
	var page: Dictionary = _pages.pop_front()
	var actor := str(page.get("portrait", ""))
	var speaker := str(page.get("speaker", ""))
	dialogue_focus = page.get("focus", Vector2i(-1, -1))
	var right := actor == "kong"
	if dialogue_focus.x >= 0:
		# Keep the highlighted doorway visible when the camera reaches a room edge.
		right = dialogue_focus.x * 2 < int(DataDB.room(GameState.current_room)["width"])
	_present_message(speaker, str(page["text"]), "gold", actor, right)


func show_message(title_value: String, body_value: String, tone: String = "gold") -> void:
	_pages.clear()
	dialogue_focus = Vector2i(-1, -1)
	_present_message(title_value, body_value, tone)


func _present_message(title_value: String, body_value: String, tone: String, actor: String = "", right: bool = false) -> void:
	hide_room_banner()
	dialogue.present(title_value, body_value, actor, right, not right, "",
		UIStyle.GOLD_BRIGHT if tone == "gold" else _toast_text_color(tone))
	_message_dim.color = Color(UIStyle.SCRIM, 0.0 if dialogue.portrait.visible else 0.13)
	_message_dim.show()
	if _message_open:
		return
	dialogue.modulate = Color(1, 1, 1, 0)
	_message_open = true
	set_virtual_stick(Vector2.ZERO, Vector2.ZERO, false)
	virtual_stick_cancelled.emit()
	var tween := create_tween()
	tween.tween_property(dialogue, "modulate", Color(1, 1, 1, 1), 0.14)


func close_message(emit_signal: bool = true) -> void:
	if not _message_open:
		return
	_message_open = false
	_pages.clear()
	dialogue_focus = Vector2i(-1, -1)
	_message_dim.hide()
	dialogue.clear()
	set_virtual_stick(Vector2.ZERO, Vector2.ZERO, false)
	if emit_signal:
		message_closed.emit()
	_drain_toasts()


func is_message_open() -> bool:
	return _message_open


func play_encounter_flash(accent: Color, callback: Callable) -> void:
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flash_rect.color = accent
	_flash_rect.modulate = Color(1, 1, 1, 0)
	_vignette_rect.modulate = Color(1, 1, 1, 0)
	_flash_tween = create_tween()
	_flash_tween.tween_property(_flash_rect, "modulate", Color(1, 1, 1, 0.78), 0.07)
	_flash_tween.parallel().tween_property(_vignette_rect, "modulate", Color(1, 1, 1, 0.72), 0.07)
	_flash_tween.tween_property(_flash_rect, "modulate", Color(1, 1, 1, 0), 0.18)
	_flash_tween.parallel().tween_property(_vignette_rect, "modulate", Color(1, 1, 1, 0), 0.18)
	_flash_tween.tween_callback(callback)


func show_recovery_after_light() -> void:
	var notify := show_toast.bind("全队 HP/MP 已恢复。", "leaf", 1.8)
	if _heal_tween != null and _heal_tween.is_valid():
		_heal_tween.tween_callback(notify)
	else:
		notify.call()


func play_heal_light(duration: float = 1.0) -> void:
	# 全屏白光：中心最亮，向边缘渐隐，但最外圈仍保留 50% 不透明度，
	# 随后整体淡出。用于小精灵治疗与祈祷室休息。
	if _heal_light == null:
		return
	if _heal_tween != null and _heal_tween.is_valid():
		_heal_tween.kill()
	_heal_light.modulate = Color(1, 1, 1, 0)
	_heal_tween = create_tween()
	_heal_tween.tween_property(
		_heal_light, "modulate", Color(1, 1, 1, 1), maxf(0.10, duration * 0.22)
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_heal_tween.tween_interval(maxf(0.05, duration * 0.16))
	_heal_tween.tween_property(
		_heal_light, "modulate", Color(1, 1, 1, 0), maxf(0.25, duration * 0.62)
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _build_interface() -> void:
	_root = Control.new()
	_root.name = "HUD"
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = _theme
	add_child(_root)
	UILayout.apply_design_canvas(_root, self)
	_portrait_panel = UILayout.add_portrait_dock(_root)
	_build_top_left()
	_build_virtual_stick()
	_build_touch_controls()
	_build_room_banner()
	_build_toast()
	_build_overlay_layer()
	_build_flash_layer()
	_ignore_passive_input(_root)


func _on_viewport_resized() -> void:
	set_virtual_stick(Vector2.ZERO, Vector2.ZERO, false)
	virtual_stick_cancelled.emit()
	call_deferred("_apply_responsive_layout")


func _ignore_passive_input(node: Node) -> void:
	if node is BaseButton:
		return
	if node is Control:
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		_ignore_passive_input(child)


func _build_top_left() -> void:
	var panel := PanelContainer.new()
	panel.name = "AreaPanel"
	_area_panel = panel
	var area_panel_style := StyleBoxFlat.new()
	area_panel_style.bg_color = Color(0.06, 0.05, 0.09, 0.78)
	area_panel_style.border_color = Color(UIStyle.GOLD, 0.36)
	area_panel_style.border_width_left = 3
	area_panel_style.border_width_top = 1
	area_panel_style.border_width_right = 1
	area_panel_style.border_width_bottom = 1
	area_panel_style.corner_radius_top_left = 4
	area_panel_style.corner_radius_bottom_left = 4
	area_panel_style.corner_radius_top_right = 12
	area_panel_style.corner_radius_bottom_right = 12
	area_panel_style.corner_detail = 12
	area_panel_style.anti_aliasing = true
	area_panel_style.shadow_color = Color(0, 0, 0, 0.36)
	area_panel_style.shadow_size = 10
	area_panel_style.shadow_offset = Vector2(0, 3)
	area_panel_style.content_margin_left = 10.0
	area_panel_style.content_margin_top = 5.0
	area_panel_style.content_margin_right = 14.0
	area_panel_style.content_margin_bottom = 5.0
	panel.add_theme_stylebox_override("panel", area_panel_style)
	_root.add_child(panel)

	var content := HBoxContainer.new()
	content.add_theme_constant_override("separation", 7)
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(content)

	var emblem := UIStyle.make_icon("sparkles", 14, UIStyle.GOLD)
	emblem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	content.add_child(emblem)

	_room_label = UIStyle.make_heading("探索", 17, UIStyle.TEXT)
	_room_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.65))
	_room_label.add_theme_constant_override("shadow_offset_y", 1)
	content.add_child(_room_label)



func _build_virtual_stick() -> void:
	var base := Panel.new()
	base.name = "FloatingStick"
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	base.size = Vector2(128.0, 128.0)
	base.visible = false
	var base_style := StyleBoxFlat.new()
	base_style.bg_color = Color(UIStyle.BG, 0.48)
	base_style.border_color = Color(UIStyle.GOLD, 0.46)
	base_style.set_border_width_all(0)
	base_style.set_corner_radius_all(64)
	base_style.corner_detail = 20
	base_style.anti_aliasing = true
	base.add_theme_stylebox_override("panel", base_style)
	_root.add_child(base)
	_stick_base = base
	var thumb := Panel.new()
	thumb.name = "Thumb"
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thumb.size = Vector2(54.0, 54.0)
	var thumb_style := StyleBoxFlat.new()
	thumb_style.bg_color = Color(UIStyle.GOLD, 0.52)
	thumb_style.set_corner_radius_all(27)
	thumb_style.corner_detail = 20
	thumb_style.anti_aliasing = true
	thumb_style.shadow_color = Color(0, 0, 0, 0.18)
	thumb_style.shadow_size = 6
	thumb.add_theme_stylebox_override("panel", thumb_style)
	base.add_child(thumb)
	_stick_thumb = thumb


func _make_hud_action_style(fill: Color, border: Color, radius: int = 12) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.border_width_left = 3
	style.set_corner_radius_all(radius)
	style.corner_radius_top_left = 5
	style.corner_radius_bottom_left = 5
	style.corner_detail = 12
	style.anti_aliasing = true
	style.shadow_color = Color(0, 0, 0, 0.42)
	style.shadow_size = 10
	style.shadow_offset = Vector2(0, 3)
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	return style


func _build_touch_controls() -> void:
	_menu_button = UIStyle.action("菜单")
	_menu_button.name = "MenuButton"
	_menu_button.focus_mode = Control.FOCUS_NONE
	_menu_button.add_theme_constant_override("h_separation", 8)
	UIStyle.apply_button_icon(_menu_button, "settings", 18)
	_style_menu_action(false)
	_menu_button.pressed.connect(_on_menu_pressed)
	_root.add_child(_menu_button)
	_map_button = UIStyle.make_button("地图", func() -> void: map_requested.emit())
	_map_button.name = "MapButton"
	_map_button.focus_mode = Control.FOCUS_NONE
	_root.add_child(_map_button)


func _style_menu_action(portrait: bool) -> void:
	if portrait:
		UIStyle.indigo_action(_menu_button)
		return
	_menu_button.add_theme_stylebox_override("normal", _make_hud_action_style(Color(0.06, 0.05, 0.09, 0.80), Color(UIStyle.GOLD, 0.34), 12))
	_menu_button.add_theme_stylebox_override("hover", _make_hud_action_style(Color(0.11, 0.09, 0.14, 0.88), Color(UIStyle.GOLD, 0.65), 12))
	_menu_button.add_theme_stylebox_override("pressed", _make_hud_action_style(Color(0.18, 0.14, 0.10, 0.92), UIStyle.GOLD_BRIGHT, 12))
	_menu_button.add_theme_stylebox_override("disabled", _make_hud_action_style(Color(0.05, 0.04, 0.07, 0.45), Color(UIStyle.GOLD, 0.12), 12))


func _build_room_banner() -> void:
	_banner_panel = PanelContainer.new()
	_banner_panel.name = "RoomBanner"
	_banner_panel.anchor_left = 0.5
	_banner_panel.anchor_top = 0.5
	_banner_panel.anchor_right = 0.5
	_banner_panel.anchor_bottom = 0.5
	_banner_panel.offset_left = -310.0
	_banner_panel.offset_top = -70.0
	_banner_panel.offset_right = 310.0
	_banner_panel.offset_bottom = 70.0
	_banner_panel.pivot_offset = Vector2(310, 70)
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_panel.add_theme_stylebox_override("panel", UIStyle.panel_style(
		Color(UIStyle.BG, 0.58),
		Color.TRANSPARENT,
		16,
		false
	))
	_banner_panel.visible = false
	_root.add_child(_banner_panel)
	var content := VBoxContainer.new()
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 2)
	_banner_panel.add_child(content)
	_banner_area_label = UIStyle.make_label("", 14, UIStyle.GOLD)
	_banner_area_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_banner_area_label)
	_banner_room_label = UIStyle.make_heading("", 24, UIStyle.TEXT)
	_banner_room_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_banner_room_label)
	_banner_subtitle_label = UIStyle.make_label("", 15, UIStyle.TEXT_MUTED)
	_banner_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_banner_subtitle_label)


func _build_toast() -> void:
	_toast_panel = PanelContainer.new()
	_toast_panel.name = "Toast"
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_top = 0.0
	_toast_panel.anchor_right = 0.5
	_toast_panel.anchor_bottom = 0.0
	_toast_panel.offset_left = -300.0
	_toast_panel.offset_top = 220.0
	_toast_panel.offset_right = 300.0
	_toast_panel.offset_bottom = 282.0
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.visible = false
	_root.add_child(_toast_panel)
	_toast_label = UIStyle.make_label("", 17, UIStyle.TEXT)
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_panel.add_child(_toast_label)


func _build_overlay_layer() -> void:
	overlay_host = Control.new()
	overlay_host.name = "Overlays"
	overlay_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay_host.theme = _theme
	add_child(overlay_host)
	UILayout.apply_design_canvas(overlay_host, self)

	_message_dim = ColorRect.new()
	_message_dim.name = "MessageDim"
	_message_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_message_dim.color = UIStyle.SCRIM
	_message_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_message_dim.visible = false
	_message_dim.gui_input.connect(_on_message_dim_input)
	overlay_host.add_child(_message_dim)

	dialogue = DialogueCard.new()
	dialogue.name = "Dialogue"
	overlay_host.add_child(dialogue)
	dialogue.hide()

	_message_close = UIStyle.action("")
	DialogueCard.use_continue(_message_close)
	_message_close.focus_mode = Control.FOCUS_NONE
	_message_close.custom_minimum_size = Vector2(96, 42)
	_message_close.pressed.connect(advance_message)
	dialogue.footer.add_child(_message_close)


func _build_flash_layer() -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.48, 1.0])
	gradient.colors = PackedColorArray([
		Color(1, 1, 1, 0),
		Color(0.55, 0.12, 0.18, 0.92),
	])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 512
	texture.height = 512
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.05, 1.05)

	_vignette_rect = TextureRect.new()
	_vignette_rect.name = "EncounterVignette"
	_vignette_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vignette_rect.texture = texture
	_vignette_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_vignette_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_vignette_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette_rect.modulate = Color(1, 1, 1, 0)
	add_child(_vignette_rect)

	# 治疗白光：中心纯白，边缘保持 50% 不透明度，整体铺满屏幕。
	var heal_gradient := Gradient.new()
	heal_gradient.offsets = PackedFloat32Array([0.0, 0.38, 0.82, 1.0])
	heal_gradient.colors = PackedColorArray([
		Color(1, 1, 1, 1.0),
		Color(1, 1, 1, 0.92),
		Color(1, 1, 1, 0.68),
		Color(1, 1, 1, 0.5),
	])
	var heal_texture := GradientTexture2D.new()
	heal_texture.gradient = heal_gradient
	heal_texture.width = 512
	heal_texture.height = 512
	heal_texture.fill = GradientTexture2D.FILL_RADIAL
	heal_texture.fill_from = Vector2(0.5, 0.5)
	heal_texture.fill_to = Vector2(0.98, 0.98)
	_heal_light = TextureRect.new()
	_heal_light.name = "HealLight"
	_heal_light.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_heal_light.texture = heal_texture
	_heal_light.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_heal_light.stretch_mode = TextureRect.STRETCH_SCALE
	_heal_light.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_heal_light.modulate = Color(1, 1, 1, 0)
	# 保持 visible：Godot 在整帧无绘制时会跳过 frame_post_draw，
	# 截图/等待逻辑会因此卡住，透明度为 0 已经足够隐藏。
	_heal_light.visible = true
	add_child(_heal_light)

	_flash_rect = ColorRect.new()
	_flash_rect.name = "EncounterFlash"
	_flash_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash_rect.color = UIStyle.GOLD_BRIGHT
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_rect.modulate = Color(1, 1, 1, 0)
	add_child(_flash_rect)


func _apply_responsive_layout() -> void:
	if _root == null:
		return
	UILayout.apply_design_canvas(_root, self)
	if overlay_host != null:
		UILayout.apply_design_canvas(overlay_host, self)
	var compact := UILayout.is_compact(self)
	var design := _root.size
	var outer := 10.0 if compact else 16.0
	_area_panel.anchor_left = 0.0
	_area_panel.anchor_top = 0.0
	_area_panel.anchor_right = 0.0
	_area_panel.anchor_bottom = 0.0
	_area_panel.position = Vector2(outer, outer)
	_area_panel.reset_size()

	_place_control(_map_button, Rect2(design.x - 90.0, 14.0, 76.0, 44.0))
	if compact:
		_place_control(_menu_button, Rect2(design.x - 134.0, design.y - 60.0, 120.0, 46.0))
		_place_control(_banner_panel, Rect2((design.x - 280.0) * 0.5, 150.0, 280.0, 40.0))
		_place_control(_toast_panel, Rect2((design.x - 400.0) * 0.5, 278.0, 400.0, 46.0))

	else:
		_place_control(_menu_button, Rect2(design.x - 144.0, design.y - 64.0, 126.0, 46.0))
		_place_control(_banner_panel, Rect2((design.x - 420.0) * 0.5, 86.0, 420.0, 58.0))
		_place_control(_toast_panel, Rect2((design.x - 520.0) * 0.5, 250.0, 520.0, 50.0))

	var portrait := UILayout.is_portrait(self)
	_portrait_panel.visible = portrait
	_style_menu_action(portrait)
	var stick_style := _stick_base.get_theme_stylebox("panel") as StyleBoxFlat
	stick_style.set_border_width_all(1 if portrait else 0)
	if portrait:
		var dock := UILayout.portrait_dock(self, design)
		var slot := UILayout.portrait_action_slot(dock)
		UILayout.fit_portrait_dock(_portrait_panel, dock, design)
		_place_control(_map_button, slot)
		_place_control(_menu_button, Rect2(slot.position + Vector2(0, 58), slot.size))
		var safe := UILayout.portrait_safe_rect(self, design)
		_area_panel.position = safe.position + Vector2(outer, outer)
		_place_control(_toast_panel, Rect2(safe.position + Vector2(12, 66), Vector2(safe.size.x - 24, 46)))
	set_virtual_stick(Vector2.ZERO, Vector2.ZERO, false)
	_banner_panel.pivot_offset = _banner_panel.size * 0.5
	_room_label.add_theme_font_size_override("font_size", 16 if compact else 18)
	_banner_area_label.add_theme_font_size_override("font_size", 13)
	_banner_room_label.add_theme_font_size_override("font_size", 19 if compact else 24)
	_banner_subtitle_label.add_theme_font_size_override("font_size", 15)
	_banner_area_label.visible = false


func portrait_stick_zone() -> Rect2:
	var dock := UILayout.portrait_dock(self, _root.size)
	return Rect2(dock.position + Vector2(10, 10), Vector2(dock.size.x * 0.57 - 10, dock.size.y - 20))


func accepts_stick_at(point: Vector2) -> bool:
	return not UILayout.is_portrait(self) or portrait_stick_zone().has_point(
		_root.get_global_transform_with_canvas().affine_inverse() * point)


func _place_control(control: Control, rect: Rect2) -> void:
	if control == null:
		return
	control.anchor_left = 0.0
	control.anchor_top = 0.0
	control.anchor_right = 0.0
	control.anchor_bottom = 0.0
	control.offset_left = rect.position.x
	control.offset_top = rect.position.y
	control.offset_right = rect.position.x + rect.size.x
	control.offset_bottom = rect.position.y + rect.size.y


func _toast_style(tone: String) -> StyleBoxFlat:
	var bg_color := Color(UIStyle.BG, 0.84)
	if tone == "rose":
		bg_color = Color(0.35, 0.10, 0.15, 0.78)
	elif tone == "sky":
		bg_color = Color(0.10, 0.17, 0.22, 0.78)
	elif tone == "leaf":
		bg_color = Color(0.10, 0.18, 0.13, 0.78)
	return UIStyle.panel_style(bg_color, Color.TRANSPARENT, 16, false)


func _toast_text_color(tone: String) -> Color:
	match tone:
		"rose":
			return UIStyle.BLOOD_SOFT
		"sky":
			return UIStyle.STEEL_SOFT
		"leaf":
			return UIStyle.SAGE_SOFT
		_:
			return UIStyle.TEXT


func _on_menu_pressed() -> void:
	if _controls_enabled:
		UIStyle.haptic_tap()
		AudioManager.play_sfx("confirm")
		menu_pressed.emit()


func _on_message_dim_input(event: InputEvent) -> void:
	if not _message_open:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_message_dim.accept_event()
		advance_message()
	elif event is InputEventScreenTouch and event.pressed and event.index == 0:
		_message_dim.accept_event()
		advance_message()


func _hide_banner() -> void:
	_banner_panel.visible = false


func _hide_toast() -> void:
	_toast_panel.visible = false
	_toast_showing = false
	_drain_toasts()


func _drain_toasts() -> void:
	if _toast_showing or _message_open or not _controls_enabled or not _root.visible:
		return
	if not _toast_queue.is_empty():
		var next: Dictionary = _toast_queue.pop_front()
		_show_toast_now(str(next["message"]), str(next["tone"]), float(next["duration"]))
