extends RefCounted

const UILayout = preload("res://scripts/core/ui_layout.gd")
const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const BattleStageScript := preload("res://scripts/battle/battle_stage.gd")
const BattlePanelScript := preload("res://scripts/battle/battle_panel.gd")

const HONEY := UIStyle.GOLD
const SKY := UIStyle.STEEL
const SKY_LIGHT := UIStyle.STEEL_SOFT
const LEAF_LIGHT := UIStyle.SAGE_SOFT
const ROSE := UIStyle.BLOOD
const ROSE_DARK := UIStyle.BLOOD_SOFT
const INK := UIStyle.TEXT
const MUTED := UIStyle.TEXT_MUTED

var battle
var _portrait_panel: Panel

var _turn_chip_pool: Array = []
var _turn_waiting_label: Label = null


func _init(owner: Control) -> void:
	battle = owner


func px(compact_value: float, desktop_value: float) -> float:
	if not battle._compact:
		return desktop_value
	return compact_value * battle._ui_scale


func font_size(desktop_size: int, compact_size: int) -> int:
	if not battle._compact:
		return maxi(UILayout.MIN_BODY_FONT, desktop_size)
	return maxi(UILayout.MIN_BODY_FONT, ceili(float(compact_size) * battle._ui_scale))


func physical_font_size(desktop_size: int, compact_size: int) -> int:
	if not battle._compact:
		return desktop_size
	return maxi(1, ceili(float(compact_size) * battle._ui_scale))


func _make_panel(panel_name: String, fill: Color, radius: int, padding: float, shadow: bool) -> PanelContainer:
	var panel := BattlePanelScript.new()
	panel.name = panel_name
	panel.clip_contents = true
	panel.configure(fill, radius, padding, shadow)
	return panel


func _make_indigo_panel(panel_name: String, horizontal: float, vertical: float) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = panel_name
	panel.clip_contents = true
	panel.add_theme_stylebox_override("panel", UIStyle.indigo_frame(horizontal, vertical))
	return panel


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	font_size = maxi(font_size, 13 if font_size <= 13 else 17)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if font_size >= 26:
		label.add_theme_font_override("font", UIStyle.get_heading_font())
	return label


func _make_button(text: String, desktop: int = UILayout.MIN_BODY_FONT, compact: int = UILayout.MIN_BODY_FONT) -> Button:
	var button := UIStyle.action(text, font_size(desktop, compact))
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_hover_color", UIStyle.GOLD_BRIGHT)
	button.add_theme_color_override("font_pressed_color", UIStyle.GOLD)
	button.add_theme_color_override("font_disabled_color", UIStyle.TEXT_DIM)
	UIStyle.indigo_action(button)
	return button


func build_interface() -> void:
	var b = battle
	b._stage = Control.new()
	b._stage.name = "Stage"
	b._stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b._stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(b._stage)

	b._backdrop = BattleStageScript.new()
	b._backdrop.name = "BrightStage"
	b._backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b._backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._stage.add_child(b._backdrop)
	var stage := DataDB.battle_stage(b.encounter_id, b.area_id, b.options)
	b._backdrop.setup(stage.path, stage.focus_y)

	var stage_scrim := ColorRect.new()
	stage_scrim.name = "StageScrim"
	stage_scrim.color = Color(0.02, 0.014, 0.03, 0.28)
	stage_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._stage.add_child(stage_scrim)

	b._fighter_layer = Control.new()
	b._fighter_layer.name = "Fighters"
	b._fighter_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b._fighter_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._stage.add_child(b._fighter_layer)

	b._fx_layer = Control.new()
	b._fx_layer.name = "Effects"
	b._fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b._fx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._stage.add_child(b._fx_layer)

	b._flash_overlay = ColorRect.new()
	b._flash_overlay.name = "Flash"
	b._flash_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b._flash_overlay.color = Color(1.0, 0.93, 0.66, 0.0)
	b._flash_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._stage.add_child(b._flash_overlay)
	b._fx.bind(b, b._stage, b._fx_layer, b._flash_overlay)

	b._ui_layer = Control.new()
	b._ui_layer.name = "HUD"
	b._ui_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b._ui_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(b._ui_layer)
	_portrait_panel = UILayout.add_portrait_dock(b._ui_layer)

	build_header()
	build_log_panel()
	build_command_panel()
	build_result_overlay()
	b._update_auto_button()


func build_header() -> void:
	var b = battle
	b._encounter_panel = _make_panel("EncounterPanel", Color.TRANSPARENT, 14, 2.0, false)
	b._ui_layer.add_child(b._encounter_panel)
	var encounter_box := VBoxContainer.new()
	encounter_box.add_theme_constant_override("separation", 0)
	b._encounter_panel.add_child(encounter_box)
	b._target_name = _make_label("", 22, INK)
	b._target_name.name = "TargetName"
	b._target_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	encounter_box.add_child(b._target_name)
	b._target_health = _make_label("", 15, INK)
	b._target_health.name = "TargetHealth"
	encounter_box.add_child(b._target_health)
	b._target_hp = ProgressBar.new()
	b._target_hp.name = "TargetHP"
	b._target_hp.show_percentage = false
	b._target_hp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b._target_hp.custom_minimum_size = Vector2(0, 7)
	b._target_hp.add_theme_stylebox_override("background", UIStyle.button_style(Color("#352233"), Color.TRANSPARENT, 3))
	b._target_hp.add_theme_stylebox_override("fill", UIStyle.button_style(ROSE, Color.TRANSPARENT, 3))
	encounter_box.add_child(b._target_hp)

	b._turn_panel = _make_panel("TurnPanel", Color.TRANSPARENT, 12, 1.0, false)
	b._ui_layer.add_child(b._turn_panel)
	var turn_root := HBoxContainer.new()
	turn_root.add_theme_constant_override("separation", 6)
	b._turn_panel.add_child(turn_root)
	b._turn_title = _make_label("行动顺序", 14, MUTED)
	b._turn_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	turn_root.add_child(b._turn_title)
	b._turn_row = HBoxContainer.new()
	b._turn_row.add_theme_constant_override("separation", 5)
	b._turn_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	turn_root.add_child(b._turn_row)
	_turn_waiting_label = Label.new()
	_turn_waiting_label.name = "TurnWaiting"
	_turn_waiting_label.text = "等待战斗开始…"
	_turn_waiting_label.add_theme_color_override("font_color", MUTED)
	b._turn_row.add_child(_turn_waiting_label)

	b._auto_button = Button.new()
	b._auto_button.name = "AutoBattleButton"
	b._auto_button.text = "AUTO  OFF"
	b._auto_button.focus_mode = Control.FOCUS_ALL
	b._auto_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b._auto_button.add_theme_color_override("font_color", MUTED)
	b._auto_button.add_theme_color_override("font_hover_color", UIStyle.GOLD_BRIGHT)
	b._auto_button.add_theme_color_override("font_pressed_color", UIStyle.GOLD)
	b._auto_button.add_theme_color_override("font_disabled_color", UIStyle.TEXT_DIM)

	b._auto_button.pressed.connect(b._toggle_auto_battle)
	b._ui_layer.add_child(b._auto_button)


func style_auto_button(portrait: bool) -> void:
	var b = battle
	if portrait:
		UIStyle.indigo_action(b._auto_button)
		return
	b._auto_button.add_theme_stylebox_override("normal", UIStyle.touch_style(
		Color(1, 1, 1, 0.035), Color.TRANSPARENT, 16
	))
	b._auto_button.add_theme_stylebox_override("hover", UIStyle.touch_style(
		Color(1, 1, 1, 0.075), Color.TRANSPARENT, 16
	))
	b._auto_button.add_theme_stylebox_override("pressed", UIStyle.touch_style(
		Color(0.874, 0.741, 0.510, 0.15), Color.TRANSPARENT, 16
	))
	b._auto_button.add_theme_stylebox_override("focus", UIStyle.focus_style())

func build_log_panel() -> void:
	var b = battle
	b._log_panel = _make_panel("BattleLogPanel", Color(UIStyle.BG, 0.36), 16, 6.0, false)
	b._ui_layer.add_child(b._log_panel)
	var log_box := VBoxContainer.new()
	log_box.add_theme_constant_override("separation", 0)
	b._log_panel.add_child(log_box)
	b._log_label = RichTextLabel.new()
	b._log_label.name = "LogText"
	b._log_label.bbcode_enabled = true
	b._log_label.fit_content = false
	b._log_label.scroll_active = true
	b._log_label.scroll_following = true
	b._log_label.selection_enabled = false
	b._log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b._log_label.add_theme_color_override("default_color", UIStyle.TEXT_MUTED)
	b._log_label.add_theme_font_size_override("normal_font_size", 16)
	b._log_label.add_theme_font_size_override("italics_font_size", 16)
	b._log_label.add_theme_font_size_override("bold_font_size", 16)
	log_box.add_child(b._log_label)


func build_command_panel() -> void:
	var b = battle
	b._command_panel = _make_indigo_panel("CommandPanel", 12.0, 9.0)
	b._ui_layer.add_child(b._command_panel)
	var command_root := VBoxContainer.new()
	command_root.add_theme_constant_override("separation", 4)
	b._command_panel.add_child(command_root)
	b._command_title = _make_label("行动", 17, UIStyle.GOLD_BRIGHT)
	command_root.add_child(b._command_title)
	b._command_box = VBoxContainer.new()
	b._command_box.add_theme_constant_override("separation", 3)
	b._command_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	command_root.add_child(b._command_box)
	b._command_notice = _make_label("", 14, MUTED)
	b._command_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b._command_notice.max_lines_visible = 2
	b._command_notice.visible = false
	command_root.add_child(b._command_notice)


func build_result_overlay() -> void:
	var b = battle
	b._result_overlay = Control.new()
	b._result_overlay.name = "ResultOverlay"
	b._result_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	b._result_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._result_overlay.visible = false
	b._ui_layer.add_child(b._result_overlay)
	b._result_overlay.add_child(UIStyle.make_scrim(0.53))
	b._result_panel = _make_indigo_panel("ResultPanel", 24.0, 17.0)
	b._result_overlay.add_child(b._result_panel)
	var result_box := VBoxContainer.new()
	result_box.add_theme_constant_override("separation", 8)
	b._result_panel.add_child(result_box)
	b._result_title = _make_label("", 34, INK)
	b._result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_box.add_child(b._result_title)
	b._result_subtitle = _make_label("", 17, MUTED)
	b._result_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b._result_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result_box.add_child(b._result_subtitle)
	result_box.add_child(UIStyle.indigo_rule())
	b._result_body = RichTextLabel.new()
	b._result_body.bbcode_enabled = true
	b._result_body.scroll_active = true
	b._result_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b._result_body.add_theme_color_override("default_color", INK)
	b._result_body.add_theme_font_size_override("normal_font_size", 19)
	b._result_body.add_theme_font_size_override("bold_font_size", 19)
	b._result_body.add_theme_constant_override("line_separation", 6)
	result_box.add_child(b._result_body)
	result_box.add_child(UIStyle.indigo_rule())
	b._result_continue = _make_button("继续")
	b._result_continue.custom_minimum_size = Vector2(136.0, 48.0)
	b._result_continue.size_flags_horizontal = Control.SIZE_SHRINK_END
	UIStyle.apply_button_icon(b._result_continue, "arrow", 18)
	b._result_continue.pressed.connect(b._dismiss_result)
	result_box.add_child(b._result_continue)
	b._result_panel.minimum_size_changed.connect(layout_result)
	b._result_body.resized.connect(layout_result, CONNECT_DEFERRED)


func layout_result() -> void:
	var b = battle
	if not is_instance_valid(b) or not is_instance_valid(b._result_overlay) or not b._result_overlay.visible:
		return
	var portrait := UILayout.is_portrait(b)
	var scale: float = b._ui_scale
	var safe := UILayout.portrait_safe_rect(b, b.size)
	var preferred := Vector2(680, 290 if b._compact else 310) * scale
	b._log_panel.visible = not portrait
	if portrait:
		safe = UILayout.portrait_dock(b, b.size)
		# Measure only the scrollable reward text. Header and Continue stay pinned.
		var chrome: float = b._result_panel.get_combined_minimum_size().y - b._result_body.get_combined_minimum_size().y
		preferred.y = chrome + maxf(40 * scale, b._result_body.get_content_height() + 6 * scale)
	UILayout.place_panel(b._result_panel, safe, preferred, Vector2.ONE * 10 * scale, portrait)


func layout_ui() -> void:
	var b = battle
	if b._stage == null:
		return
	var view_size: Vector2 = b.size
	if view_size.x <= 0.0 or view_size.y <= 0.0:
		return
	var scale: float = b._ui_scale if b._compact else 1.0
	var design_size: Vector2 = view_size / scale
	var margin := 8.0 if b._compact else 18.0
	b._stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._fighter_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._fx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._flash_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if b._compact:
		b._encounter_panel.configure(Color(UIStyle.BG, 0.78), roundi(14.0 * scale), 5.0 * scale, true)
		b._turn_panel.configure(Color.TRANSPARENT, roundi(14.0 * scale), 1.0 * scale, false)
		b._log_panel.configure(Color(UIStyle.BG, 0.36), roundi(16.0 * scale), 6.0 * scale, false)
	else:
		b._encounter_panel.configure(Color(UIStyle.BG, 0.78), 14, 7.0, true)
		b._turn_panel.configure(Color.TRANSPARENT, 14, 1.0, false)
		b._log_panel.configure(Color(UIStyle.BG, 0.36), 16, 6.0, false)

	if b._compact:
		b._encounter_panel.position = Vector2(margin, 6.0) * scale
		b._encounter_panel.size = Vector2(240.0, 58.0) * scale
		b._auto_button.position = Vector2(design_size.x - margin - 112.0, 8.0) * scale
		b._auto_button.size = Vector2(112.0, 44.0) * scale
		var turn_x := margin + 248.0
		b._turn_panel.position = Vector2(turn_x, 6.0) * scale
		var turn_width := maxf(250.0, design_size.x - turn_x - margin - 118.0)
		b._turn_panel.size = Vector2(turn_width, 48.0) * scale
		b._turn_title.visible = false
		b._turn_row.add_theme_constant_override("separation", roundi(px(4.0, 5.0)))
		b._log_panel.position = Vector2(margin, 92.0) * scale
		b._log_panel.size = Vector2(240.0, 84.0) * scale
		layout_command_panel()
	else:
		b._encounter_panel.position = Vector2(margin, 12.0)
		b._encounter_panel.size = Vector2(330.0, 60.0)
		b._auto_button.position = Vector2(view_size.x - margin - 126.0, 14.0)
		b._auto_button.size = Vector2(126.0, 44.0)
		b._turn_panel.position = Vector2(404.0, 12.0)
		b._turn_panel.size = Vector2(maxf(340.0, b._auto_button.position.x - 420.0), 46.0)
		b._turn_title.visible = true
		b._turn_row.add_theme_constant_override("separation", 5)
		b._log_panel.position = Vector2(margin, 92.0)
		b._log_panel.size = Vector2(300.0, 92.0)
		layout_command_panel()

	var portrait := UILayout.is_portrait(b)
	_portrait_panel.visible = portrait
	if portrait:
		var dock := UILayout.portrait_dock(b, design_size)
		var safe := UILayout.portrait_safe_rect(b, design_size)
		var slot := UILayout.portrait_action_slot(dock)
		b._backdrop.offset_bottom = dock.position.y * scale - view_size.y
		b._backdrop.queue_redraw()
		UILayout.fit_portrait_dock(_portrait_panel, Rect2(dock.position * scale, dock.size * scale), view_size)
		b._auto_button.position = slot.position * scale
		b._auto_button.size = slot.size * scale
		b._encounter_panel.position = (safe.position + Vector2(8, 8)) * scale
		b._encounter_panel.size = Vector2(safe.size.x - 16, 58) * scale
		b._turn_panel.position = (safe.position + Vector2(8, 70)) * scale
		b._turn_panel.size = Vector2(safe.size.x - 16, 48) * scale
		b._log_panel.position = (dock.position + Vector2(8, 10)) * scale
		b._log_panel.size = Vector2(safe.size.x - slot.size.x - 38, 55) * scale

	apply_responsive_fonts()
	layout_result()
	layout_fighters(view_size)
	if not b.turn_order.is_empty():
		refresh_turn_chips()
	for unit in b._all_units():
		var view: Control = unit.get("view", null)
		if view != null:
			view.set_compact(b._compact, b._ui_scale)
	if b._waiting_for_command:
		refresh_command_menu()


func apply_responsive_fonts() -> void:
	var b = battle
	if b._target_name == null:
		return
	b._target_name.add_theme_font_size_override("font_size", font_size(20, 22))
	b._target_health.add_theme_font_size_override("font_size", font_size(15, 16))
	b._turn_title.add_theme_font_size_override("font_size", 15)
	b._command_title.add_theme_font_size_override("font_size", font_size(17, 17))
	b._command_notice.add_theme_font_size_override("font_size", font_size(15, 16))
	b._command_notice.max_lines_visible = 1 if b._compact else 2
	b._log_label.add_theme_font_size_override("normal_font_size", font_size(16, 16))
	b._log_label.add_theme_font_size_override("italics_font_size", font_size(16, 16))
	b._log_label.add_theme_font_size_override("bold_font_size", font_size(16, 16))
	b._result_title.add_theme_font_size_override("font_size", font_size(32, 25 if UILayout.is_portrait(b) else 36))
	b._result_subtitle.add_theme_font_size_override("font_size", font_size(17, 18))
	b._result_body.add_theme_font_size_override("normal_font_size", font_size(18, 19))
	b._result_body.add_theme_font_size_override("bold_font_size", font_size(18, 19))
	b._result_continue.add_theme_font_size_override("font_size", font_size(UIStyle.PRIMARY_ACTION_FONT, 19))
	b._result_continue.custom_minimum_size = Vector2(px(112.0, 136.0), px(44.0, 48.0))
	b._update_auto_button()


func layout_fighters(view_size: Vector2) -> void:
	var b = battle
	if UILayout.is_portrait(b):
		var safe := UILayout.portrait_safe_rect(b, view_size)
		var dock := UILayout.portrait_dock(b, view_size)
		var top: float = minf(safe.position.y + px(119.0, 119.0), dock.position.y * 0.5)
		var region := Rect2(Vector2(safe.position.x, top), Vector2(safe.size.x, dock.position.y - top))
		var card := Vector2(region.size.x / 3.0, region.size.y * 0.49)
		var foes: Array[Vector2] = []
		var heroes := []
		for i in b.enemies.size():
			foes.append(Vector2(region.get_center().x + (i - b.enemies.size() * 0.5) * card.x, top))
		for i in b.allies.size():
			heroes.append({"position": Vector2(region.get_center().x + (i - b.allies.size() * 0.5) * card.x,
				dock.position.y - card.y - 3.0), "size": card, "plate_scale": 0.9})
		_position_fighters(foes, card, heroes, 1.0)
		return
	if b._compact:
		layout_compact_fighters()
		return
	var enemy_positions: Array[Vector2] = [
		Vector2(55.0, 278.0),
		Vector2(240.0, 238.0),
		Vector2(425.0, 286.0),
	]
	# Every enemy renders at the same size regardless of how many are in the
	# encounter; only the positions stagger to fit 1/2/3 combatants.  Scaling
	# the sprite by enemy count made a lone enemy huge and a trio tiny.
	var enemy_size := Vector2(184.0, 248.0)
	if b.enemies.size() == 2:
		enemy_positions = [Vector2(130.0, 270.0), Vector2(350.0, 236.0)]
	elif b.enemies.size() == 1:
		enemy_positions = [Vector2(300.0, 222.0)]

	_position_fighters(enemy_positions, enemy_size, ally_card_layout(b.allies.size(), view_size, false), 1.0)


func _position_fighters(enemy_positions: Array[Vector2], enemy_size: Vector2, ally_layout: Array, scale: float) -> void:
	var b = battle
	for index in range(b.enemies.size()):
		var view: Control = b.enemies[index].get("view", null)
		if view != null:
			view.position = enemy_positions[mini(index, enemy_positions.size() - 1)] * scale
			view.size = enemy_size * scale
	for index in range(b.allies.size()):
		var view: Control = b.allies[index].get("view", null)
		if view != null and not ally_layout.is_empty():
			var slot: Dictionary = ally_layout[mini(index, ally_layout.size() - 1)]
			view.position = slot["position"]
			view.size = slot["size"]
			view.set_plate_scale(float(slot["plate_scale"]))


func ally_card_layout(count: int, view_size: Vector2, compact: bool) -> Array:
	var b = battle
	if count <= 0:
		return []
	if not compact:
		if count <= 3:
			var positions: Array[Vector2] = [
				Vector2(675.0, 300.0),
				Vector2(860.0, 274.0),
				Vector2(1045.0, 312.0),
			]
			if count == 2:
				positions = [Vector2(760.0, 304.0), Vector2(955.0, 278.0)]
			elif count == 1:
				positions = [Vector2(825.0, 294.0)]
			var slots: Array = []
			for index in range(count):
				slots.append({"position": positions[index], "size": Vector2(205.0, 238.0), "plate_scale": 1.0})
			return slots
		var zone := Rect2(maxf(600.0, view_size.x - 662.0), 168.0, 640.0, 396.0)
		var gap := Vector2(22.0, 20.0)
		var card := Vector2((zone.size.x - gap.x * 2.0) / 3.0, (zone.size.y - gap.y) * 0.5)
		return _grid_slots(count, 3, zone, card, gap, clampf(card.y / 238.0, 0.6, 1.0), 1.0)
	var design := view_size / maxf(0.001, b._ui_scale)
	if count <= 3:
		var compact_positions: Array[Vector2] = [
			Vector2(570.0, 132.0),
			Vector2(650.0, 114.0),
			Vector2(730.0, 132.0),
		]
		if count == 2:
			compact_positions = [Vector2(620.0, 132.0), Vector2(720.0, 114.0)]
		elif count == 1:
			compact_positions = [Vector2(700.0, 118.0)]
		var compact_slots: Array = []
		for index in range(count):
			compact_slots.append({
				"position": compact_positions[index] * b._ui_scale,
				"size": Vector2(102.0, 116.0) * b._ui_scale,
				"plate_scale": 1.0,
			})
		return compact_slots
	var compact_zone := Rect2(design.x * 0.56, design.y * 0.38, design.x * 0.42, design.y * 0.34)
	var compact_gap := Vector2(4.0, 8.0)
	var compact_card := Vector2(
		(compact_zone.size.x - compact_gap.x * 2.0) / 3.0,
		(compact_zone.size.y - compact_gap.y) * 0.5
	)
	return _grid_slots(count, 3, compact_zone, compact_card, compact_gap, 0.55, b._ui_scale)


func _grid_slots(count: int, columns: int, zone: Rect2, card: Vector2, gap: Vector2, plate_scale: float, scale: float) -> Array:
	var slots: Array = []
	var rows := int(ceil(float(count) / float(columns)))
	for row in range(rows):
		var row_count := mini(count - row * columns, columns)
		var row_width := float(row_count) * card.x + float(row_count - 1) * gap.x
		var start_x := zone.position.x + (zone.size.x - row_width) * 0.5
		var row_y := zone.position.y + float(row) * (card.y + gap.y)
		for col in range(row_count):
			slots.append({
				"position": Vector2(start_x + float(col) * (card.x + gap.x), row_y) * scale,
				"size": card * scale,
				"plate_scale": plate_scale,
			})
	return slots


func layout_compact_fighters() -> void:
	var b = battle
	var scale: float = b._ui_scale
	var enemy_positions: Array[Vector2] = [
		Vector2(312.0, 96.0),
		Vector2(414.0, 76.0),
		Vector2(516.0, 96.0),
	]
	# Same fixed enemy size in compact mode too; encounter size only changes
	# where the enemies stand, never how big each one is drawn.
	var enemy_size := Vector2(98.0, 125.0)
	if b.enemies.size() == 2:
		enemy_positions = [Vector2(320.0, 90.0), Vector2(485.0, 64.0)]
	elif b.enemies.size() == 1:
		enemy_positions = [Vector2(340.0, 48.0)]

	_position_fighters(enemy_positions, enemy_size, ally_card_layout(b.allies.size(), b.size, true), scale)


func layout_command_panel() -> void:
	var b = battle
	if b._command_panel == null:
		return
	var view_size: Vector2 = b.size
	if view_size.x <= 0.0 or view_size.y <= 0.0:
		return
	var scale: float = b._ui_scale if b._compact else 1.0
	var design_size: Vector2 = view_size / scale
	var expanded: bool = b._command_mode in ["skills", "items", "item_target"]
	if UILayout.is_portrait(b):
		var dock := UILayout.portrait_dock(b, design_size)
		var top := dock.position.y + 70.0
		b._command_panel.position = Vector2(dock.position.x + 8.0, top) * scale
		b._command_panel.size = Vector2(dock.size.x - 16.0, dock.end.y - top - 8.0) * scale
		return
	if expanded:
		var panel_w := minf(700.0, design_size.x - 28.0) if b._compact else minf(760.0, view_size.x - 48.0)
		var panel_h := minf(310.0, design_size.y - 84.0) if b._compact else minf(390.0, view_size.y - 140.0)
		var px_pos: float = ((design_size.x - panel_w) * 0.5) * scale if b._compact else (view_size.x - panel_w) * 0.5
		var py_pos: float = ((design_size.y - panel_h) * 0.54) * scale if b._compact else (view_size.y - panel_h) * 0.56
		b._command_panel.position = Vector2(px_pos, py_pos)
		b._command_panel.size = Vector2(panel_w, panel_h) * (scale if b._compact else 1.0)
	else:
		var bar_w := minf(640.0, design_size.x - 24.0) if b._compact else minf(680.0, view_size.x - 40.0)
		var bar_h := 92.0 if b._compact else 102.0
		if b._command_mode == "target":
			bar_h += 27.0
		var margin_b := 10.0 if b._compact else 16.0
		var px_pos: float = ((design_size.x - bar_w) * 0.5) * scale if b._compact else (view_size.x - bar_w) * 0.5
		var py_pos: float = (design_size.y - margin_b - bar_h) * scale if b._compact else (view_size.y - margin_b - bar_h)
		b._command_panel.position = Vector2(px_pos, py_pos)
		b._command_panel.size = Vector2(bar_w, bar_h) * (scale if b._compact else 1.0)


func refresh_command_menu() -> void:
	var b = battle
	if b._command_box == null:
		return
	layout_command_panel()
	UIStyle.clear_children(b._command_box)
	match b._command_mode:
		"skills":
			build_skill_menu()
		"items":
			build_item_menu()
		"item_target":
			build_item_target_menu()
		"target":
			build_target_menu()
		_:
			build_root_menu()


func build_root_menu() -> void:
	var b = battle
	var actor: Dictionary = b._active_ally()
	var actor_name := str(actor.get("name", "行动"))
	b._command_title.text = "%s · 行动" % actor_name if not actor.is_empty() else "行动"
	var row: Container
	if UILayout.is_portrait(b):
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 8)
		grid.add_theme_constant_override("v_separation", 8)
		row = grid
	else:
		row = HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
	b._command_box.add_child(row)
	var disabled: bool = b.auto_battle or not b._waiting_for_command
	var defs := [
		["攻击", "sword", b._on_attack_pressed],
		["技能", "scroll", b._on_skills_pressed],
		["道具", "flask", b._on_items_pressed],
		["撤退", "arrow-left", b._on_flee_pressed],
	]
	for index in range(defs.size()):
		var definition: Array = defs[index]
		var button := make_command_button(str(definition[0]), str(definition[1]), disabled)
		var callback: Callable = definition[2]
		button.pressed.connect(callback)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)


func make_command_button(text: String, icon_name: String, disabled: bool) -> Button:
	var b = battle
	var button := _make_button(text, 19, 17)
	button.disabled = disabled
	button.custom_minimum_size = Vector2(0.0, px(44.0, 48.0))
	button.add_theme_constant_override("h_separation", 5 if b._compact else 7)
	UIStyle.apply_button_icon(button, icon_name, 16 if b._compact else 18)
	button.pressed.connect(UIStyle.haptic_tap)
	return button


func _menu_scroll(summary: Control, on_back: Callable) -> ScrollContainer:
	var box: VBoxContainer = battle._command_box
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	box.add_child(header)
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if summary is Label:
		summary.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.add_child(summary)
	var back := _make_button("返回")
	back.custom_minimum_size = Vector2(px(96.0, 108.0), px(38.0, 40.0))
	UIStyle.apply_button_icon(back, "back", 16)
	back.pressed.connect(on_back)
	header.add_child(back)
	box.add_child(UIStyle.indigo_rule())
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIStyle.apply_scroll_theme(scroll)
	UIStyle.enable_touch_scroll(scroll)
	box.add_child(scroll)
	return scroll


func _item_list(summary: Control, on_back: Callable) -> VBoxContainer:
	var scroll := _menu_scroll(summary, on_back)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	return list


func _row_action(text: String) -> Button:
	var button := _make_button(text)
	UIStyle.fit_row_action(button, 80 if battle._compact else 88, battle._ui_scale)
	button.pressed.connect(UIStyle.haptic_tap)
	return button


func build_skill_menu() -> void:
	var b = battle
	var actor: Dictionary = b._active_ally()
	b._command_title.text = "%s · 技能" % str(actor.get("name", "同伴"))
	var mp_label := _make_label("MP  %d / %d" % [int(actor.get("mp", 0)), int(actor.get("max_mp", 0))], font_size(17, 16), SKY_LIGHT)
	var scroll := _menu_scroll(mp_label, b._return_to_root)
	var grid := GridContainer.new()
	grid.columns = 1 if UILayout.is_portrait(b) else 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(grid)
	var skills: Array = b._skills_for(actor)
	if skills.is_empty():
		grid.add_child(_make_label("还没有可用技能。", font_size(17, 16), MUTED))
		return
	for skill in skills:
		var cost := int(skill.get("mp", 0))
		var can_cast := int(actor.get("mp", 0)) >= cost
		var skill_id := str(skill.get("id", ""))
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 12))
		grid.add_child(card)
		var card_row := HBoxContainer.new()
		card_row.add_theme_constant_override("separation", 8)
		card.add_child(card_row)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		card_row.add_child(info)
		var title_row := HBoxContainer.new()
		title_row.add_theme_constant_override("separation", 6)
		info.add_child(title_row)
		var name_lbl := _make_label(str(skill.get("name", "技能")), font_size(17, 16), INK if can_cast else MUTED)
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title_row.add_child(name_lbl)
		title_row.add_child(_make_label("MP %d" % cost, font_size(15, 14), SKY_LIGHT if can_cast else ROSE_DARK))
		var desc := _make_label(str(skill.get("description", "")), font_size(14, 13), MUTED)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(desc)
		var cast_btn := _row_action("施放")
		cast_btn.disabled = not can_cast
		cast_btn.pressed.connect(b._choose_skill.bind(skill_id))
		card_row.add_child(cast_btn)


func build_item_menu() -> void:
	var b = battle
	b._command_title.text = "道具"
	var gold_label := _make_label("金币  %d G" % GameState.gold, font_size(17, 16), HONEY)
	var list := _item_list(gold_label, b._return_to_root)
	var any := false
	for item_id_variant in GameState.inventory.keys():
		var item_id := str(item_id_variant)
		var count := GameState.item_count(item_id)
		if count <= 0:
			continue
		var item: Dictionary = DataDB.items.get(item_id, {})
		if (item.is_empty() or not item.has("use") or str(item.get("category", "")) != "consumable"
				or not b._battle_item_allowed(item)):
			continue
		any = true
		var row_panel := PanelContainer.new()
		row_panel.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 12))
		list.add_child(row_panel)
		var item_row := HBoxContainer.new()
		item_row.add_theme_constant_override("separation", 10)
		row_panel.add_child(item_row)
		var item_icon := UIStyle.make_item_icon(item_id, 28)
		item_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		item_row.add_child(item_icon)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		item_row.add_child(info)
		var name := _make_label("%s  ×%d" % [str(item.get("name", item_id)), count], font_size(17, 16), INK)
		name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(name)
		var desc := _make_label(str(item.get("description", "")), font_size(14, 13), MUTED)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(desc)
		var use_btn := _row_action("使用")
		use_btn.pressed.connect(b._choose_item.bind(item_id))
		item_row.add_child(use_btn)
	if not any:
		list.add_child(_make_label("没有可用道具。", font_size(17, 16), MUTED))


func build_item_target_menu() -> void:
	var b = battle
	var item_id := str(b._pending_action.get("item_id", ""))
	var item: Dictionary = DataDB.items.get(item_id, {})
	b._command_title.text = "道具  ›  使用 %s" % str(item.get("name", item_id))
	var desc_lbl := _make_label(str(item.get("description", "")), font_size(15, 14), MUTED)
	var summary := HBoxContainer.new()
	summary.add_child(UIStyle.make_item_icon(item_id, 28))
	desc_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.add_child(desc_lbl)
	var list := _item_list(summary, func() -> void:
		b._pending_action.clear()
		b._command_mode = "items"
		refresh_command_menu()
	)
	for ally in b.allies:
		var uid := str(ally.get("uid", ""))
		var can_target: bool = b._target_candidates.has(uid)
		var hero_id := str(ally.get("id", ""))
		var hp := int(ally.get("hp", 0))
		var max_hp := maxi(1, int(ally.get("max_hp", 1)))
		var mp := int(ally.get("mp", 0))
		var max_mp := maxi(1, int(ally.get("max_mp", 1)))
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 12))
		list.add_child(card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)
		var portrait_path := "res://assets/characters/%s/portrait.png" % hero_id
		if ResourceLoader.exists(portrait_path):
			var tex := TextureRect.new()
			tex.texture = load(portrait_path)
			tex.custom_minimum_size = Vector2(46, 46)
			tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			row.add_child(tex)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 3)
		row.add_child(info)
		var top := HFlowContainer.new()
		top.add_theme_constant_override("h_separation", 8)
		info.add_child(top)
		top.add_child(_make_label("%s  Lv.%d" % [str(ally.get("name", hero_id)), int(ally.get("level", 1))], font_size(17, 16), INK if can_target else MUTED))
		if hp <= 0:
			top.add_child(_make_label("倒下", font_size(14, 13), ROSE_DARK))
		var stats := _make_label("HP %d/%d    MP %d/%d" % [hp, max_hp, mp, max_mp], font_size(14, 13), MUTED)
		stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(stats)
		var apply_btn := _row_action("使用")
		apply_btn.disabled = not can_target
		apply_btn.pressed.connect(func() -> void:
			b._submit_command({"type": "item", "item_id": item_id, "target_uid": uid})
		)
		row.add_child(apply_btn)


func build_target_menu() -> void:
	var b = battle
	var target_name := "目标"
	if not b._target_candidates.is_empty():
		var target: Dictionary = b._unit_by_uid(b._target_candidates[clampi(b._target_index, 0, b._target_candidates.size() - 1)])
		target_name = str(target.get("name", "目标"))
		if target.get("kind") == "ally":
			target_name += "  Lv.%d" % int(target.get("level", 1))
	b._command_title.text = "选择目标"
	var target_label := _make_label(target_name, font_size(19, 17), ROSE_DARK)
	target_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	target_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b._command_box.add_child(target_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	b._command_box.add_child(row)
	var portrait := UILayout.is_portrait(b)
	var previous := make_command_button("上个" if portrait else ("" if b._compact else "上一个"), "back", false)
	var next := make_command_button("下个" if portrait else ("" if b._compact else "下一个"), "arrow", false)
	var confirm := make_command_button("确认", "sword", false)
	var cancel := make_command_button("取消", "close", false)
	previous.pressed.connect(b._cycle_target.bind(-1))
	next.pressed.connect(b._cycle_target.bind(1))
	confirm.pressed.connect(b._confirm_selected_target)
	cancel.pressed.connect(b._return_to_root)
	for button in [previous, next, confirm, cancel]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)


# ---------------------------------------------------------------------------
# 回合顺序 chip：对象池复用（只更新文本/配色/头像，头像 uid 未变则不重新 load）
# ---------------------------------------------------------------------------

func refresh_turn_chips() -> void:
	var b = battle
	if b._turn_row == null:
		return
	_turn_waiting_label.visible = b.turn_order.is_empty()
	if _turn_waiting_label.visible:
		_turn_waiting_label.add_theme_font_size_override("font_size", font_size(15, 15))
	var shown_count := mini(b.turn_order.size(), 6)
	var chip_width := px(84.0, 94.0)
	if b._compact:
		var available := maxf(px(52.0, 64.0), b._turn_panel.size.x - px(10.0, 16.0))
		var gap := px(4.0, 5.0)
		var fitted := floorf((available - gap * float(maxi(0, shown_count - 1))) / float(maxi(1, shown_count)))
		chip_width = clampf(fitted, px(54.0, 64.0), px(82.0, 94.0))
	var used := 0
	for index in range(shown_count):
		var uid := str(b.turn_order[index])
		var unit: Dictionary = b._unit_by_uid(uid)
		if unit.is_empty() or int(unit.get("hp", 0)) <= 0:
			continue
		if used == _turn_chip_pool.size():
			_turn_chip_pool.append(_create_turn_chip())
		_configure_turn_chip(_turn_chip_pool[used], unit, uid == b.active_uid, chip_width)
		used += 1
	# Keep pooled controls parented so the battle owns their lifetime.
	for i in _turn_chip_pool.size():
		_turn_chip_pool[i]["chip"].visible = i < used


func _create_turn_chip() -> Dictionary:
	var chip := BattlePanelScript.new()
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var content := HBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 4)
	chip.add_child(content)
	battle._turn_row.add_child(chip)
	var portrait := TextureRect.new()
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait.visible = false
	content.add_child(portrait)
	var label := Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(label)
	return {"chip": chip, "content": content, "portrait": portrait, "label": label, "portrait_uid": "", "active": null}


func _configure_turn_chip(slot: Dictionary, unit: Dictionary, active: bool, chip_width: float) -> void:
	var b = battle
	var chip: Control = slot["chip"]
	var content: HBoxContainer = slot["content"]
	var portrait: TextureRect = slot["portrait"]
	var label: Label = slot["label"]
	var uid := str(unit.get("uid", ""))
	chip.custom_minimum_size = Vector2(chip_width, px(32.0, 34.0))
	content.add_theme_constant_override("separation", 4)
	if slot["active"] != active:
		chip.configure(
			Color(0.874, 0.741, 0.510, 0.15) if active else Color(0, 0, 0, 0.32),
			roundi(px(12.0, 12.0)),
			px(3.0, 4.0),
			false
		)
		slot["active"] = active
	var portrait_path := ""
	if str(unit.get("kind", "")) == "ally":
		portrait_path = "res://assets/characters/%s/portrait.png" % str(unit.get("id", ""))
	else:
		portrait_path = DataDB.enemy_art(str(unit.get("id", "")))
	if not portrait_path.is_empty() and ResourceLoader.exists(portrait_path):
		if str(slot["portrait_uid"]) != uid:
			portrait.texture = load(portrait_path)
			slot["portrait_uid"] = uid
		portrait.custom_minimum_size = Vector2(px(22.0, 24.0), px(22.0, 24.0))
		portrait.visible = true
	else:
		slot["portrait_uid"] = ""
		portrait.visible = false
	var chip_text := turn_chip_name(str(unit.get("name", "?")), 3 if b._compact else 6)
	label.text = chip_text
	label.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT if active else INK)
	label.add_theme_font_size_override("font_size", physical_font_size(14, 14))
	label.custom_minimum_size = Vector2(px(30.0, 56.0), 0.0)


func turn_chip_name(value: String, limit: int) -> String:
	var clean := value.strip_edges()
	if clean.length() <= limit:
		return clean
	return clean.substr(0, limit)
