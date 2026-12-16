extends Control

signal closed
signal save_imported
signal title_requested
signal slots_requested
signal map_requested

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const UILayout = preload("res://scripts/core/ui_layout.gd")
const PARTY_VIEWS = preload("res://scripts/exploration/party_menu_views.gd")

const LAYER_MAIN := "main"
const LAYER_ITEMS := "items"
const LAYER_ITEM_TARGET := "item_target"
const LAYER_EQUIPMENT := "equipment"
const LAYER_STATUS := "status"
const LAYER_FORMATION := "formation"
const LAYER_SYSTEM := "system"
const LAYER_MISSIONS := "missions"

const SLOT_NAMES := {
	"weapon": "武器",
	"armor": "防具",
	"relic": "饰品",
}

const STAT_LABELS := {
	"hp": "生命",
	"mp": "魔力",
	"atk": "攻击",
	"def": "防御",
	"mag": "魔攻",
	"mdef": "魔防",
	"spd": "速度",
	"luck": "幸运",
}

const PCT_STAT_LABELS := {
	"hp_pct": "生命上限",
	"mp_pct": "魔力上限",
	"atk_pct": "攻击",
	"mag_pct": "魔攻",
	"spd_pct": "速度",
	"crit": "暴击率",
	"dodge": "闪避率",
	"flee": "逃跑率",
}

var _selected_id := ""
var _layer := LAYER_MAIN
var _pending_item_id := ""

var _page_title: Label
var _header_meta: Label
var _nav_buttons: Dictionary = {}
var _content_box: VBoxContainer
var _feedback_label: Label
var _back_button: Button
var _nav_panel: PanelContainer
var _frame_panel: PanelContainer
var _menu_body: VBoxContainer

# View builder split out of this file; state/logic stay here.
var _menu_views


func _ready() -> void:
	_menu_views = PARTY_VIEWS.new(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_interface()


func open_menu() -> void:
	visible = true
	_layer = LAYER_MAIN
	_pending_item_id = ""
	var heroes := GameState.party_heroes()
	if not heroes.is_empty() and not heroes.has(_selected_id):
		_selected_id = str(heroes[0])
	_set_feedback("", true)
	_refresh()
	move_to_front()


func close_menu() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func handle_back() -> bool:
	if not visible:
		return false
	if _layer == LAYER_ITEM_TARGET:
		_pending_item_id = ""
		_layer = LAYER_ITEMS
		_set_feedback("", true)
		_refresh()
		return true
	if _layer != LAYER_MAIN:
		_layer = LAYER_MAIN
		_set_feedback("", true)
		_refresh()
		return true
	close_menu()
	return true


func _build_interface() -> void:
	var root := UIStyle.add_centered_panel(self, Vector2.ZERO, 12, 0.30)
	_frame_panel = root.get_parent() as PanelContainer
	_menu_body = root

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	root.add_child(header)
	var crest := UIStyle.make_icon("crown", 25, UIStyle.GOLD)
	crest.size_flags_vertical = SIZE_SHRINK_CENTER
	header.add_child(crest)
	_page_title = UIStyle.make_heading("队伍总览", 28, UIStyle.TEXT)
	_page_title.size_flags_horizontal = SIZE_EXPAND_FILL
	_page_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(_page_title)
	_header_meta = UIStyle.make_label("", 17, UIStyle.TEXT_MUTED)
	_header_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_header_meta.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_header_meta)

	root.add_child(UIStyle.indigo_rule())

	var body := HBoxContainer.new()
	body.size_flags_vertical = SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	root.add_child(body)

	_nav_panel = PanelContainer.new()
	var rail := UIStyle.row_style(false, Color("182137"), 14)
	rail.set_content_margin_all(6)
	_nav_panel.add_theme_stylebox_override("panel", rail)
	body.add_child(_nav_panel)

	var sidebar := VBoxContainer.new()
	sidebar.add_theme_constant_override("separation", 2)
	var nav_scroll := ScrollContainer.new()
	nav_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	nav_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	UIStyle.apply_scroll_theme(nav_scroll)
	UIStyle.enable_touch_scroll(nav_scroll)
	sidebar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_nav_panel.add_child(nav_scroll)
	nav_scroll.add_child(sidebar)

	var nav_defs := [
		[LAYER_MAIN, "队伍总览", "crown"],
		[LAYER_ITEMS, "道具", "flask"],
		[LAYER_EQUIPMENT, "装备", "sword"],
		[LAYER_STATUS, "状态与技能", "book-open"],
		[LAYER_FORMATION, "编队", "shield"],
		[LAYER_MISSIONS, "任务", "scroll"],
		[LAYER_SYSTEM, "系统", "settings"],
	]
	for entry in nav_defs:
		var key := str(entry[0])
		var button := Button.new()
		button.text = str(entry[1])
		button.custom_minimum_size.y = 40
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 18)
		UIStyle.apply_button_icon(button, str(entry[2]), 17)
		button.add_theme_constant_override("h_separation", 8)
		button.pressed.connect(_select_layer.bind(key))
		sidebar.add_child(button)
		_nav_buttons[key] = button

	var map_button := UIStyle.make_button("地图", func() -> void: map_requested.emit(), 17)
	map_button.custom_minimum_size.y = 38
	map_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	UIStyle.apply_button_icon(map_button, "book-open", 17)
	map_button.add_theme_constant_override("h_separation", 8)
	_style_nav(map_button, false)
	sidebar.add_child(map_button)

	# Workspace scroll
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.clip_contents = true
	UIStyle.apply_scroll_theme(scroll)
	UIStyle.enable_touch_scroll(scroll)
	body.add_child(scroll)
	body.move_child(scroll, 0)

	_content_box = VBoxContainer.new()
	_content_box.size_flags_horizontal = SIZE_EXPAND_FILL
	_content_box.add_theme_constant_override("separation", 13)
	scroll.add_child(_content_box)

	root.add_child(UIStyle.indigo_rule())

	# Footer: feedback + contextual Back/Close button
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 6)
	root.add_child(footer)
	_feedback_label = UIStyle.make_label("", 16, UIStyle.SAGE_SOFT)
	_feedback_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_feedback_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_feedback_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_child(_feedback_label)

	# Save actions stay reachable even when the compact command rail scrolls.
	var slot_button := UIStyle.make_button("换档", func() -> void: slots_requested.emit(), 17)
	slot_button.custom_minimum_size.y = 40
	UIStyle.apply_button_icon(slot_button, "rotate-ccw", 16)
	UIStyle.indigo_action(slot_button, true)
	footer.add_child(slot_button)
	var quick_save := Button.new()
	quick_save.text = "快速保存"
	quick_save.custom_minimum_size.y = 40
	quick_save.focus_mode = Control.FOCUS_NONE
	quick_save.add_theme_font_size_override("font_size", 17)
	UIStyle.apply_button_icon(quick_save, "save", 16)
	UIStyle.indigo_action(quick_save, true)
	quick_save.pressed.connect(_save_game)
	footer.add_child(quick_save)

	_back_button = Button.new()
	_back_button.text = "返回探索"
	_back_button.custom_minimum_size.y = 40
	_back_button.focus_mode = Control.FOCUS_NONE
	_back_button.add_theme_font_size_override("font_size", 18)
	UIStyle.apply_button_icon(_back_button, "back", 18)
	UIStyle.indigo_action(_back_button)
	_back_button.pressed.connect(_on_back_pressed)
	footer.add_child(_back_button)

	resized.connect(_resize_frame)
	_resize_frame()


func _resize_frame() -> void:
	var compact := UILayout.is_compact(self)
	_frame_panel.custom_minimum_size = Vector2(
		minf(1000.0, maxf(0.0, size.x - (24.0 if compact else 64.0))),
		minf(603.0, maxf(0.0, size.y - (24.0 if compact else 76.0)))
	)
	_frame_panel.add_theme_stylebox_override("panel", UIStyle.indigo_frame(16 if compact else 20, 8 if compact else 14))
	_menu_body.add_theme_constant_override("separation", 7 if compact else 12)
	_content_box.add_theme_constant_override("separation", 8 if compact else 13)
	_nav_panel.custom_minimum_size.x = 136.0 if compact else 168.0
	for button: Button in _nav_buttons.values():
		button.custom_minimum_size.y = 35 if compact else 40
	_page_title.add_theme_font_size_override("font_size", 25 if compact else 29)


func _select_layer(next_layer: String) -> void:
	UIStyle.haptic_tap()
	AudioManager.play_sfx("confirm")
	_pending_item_id = ""
	_layer = next_layer
	_set_feedback("", true)
	_refresh()


func _on_back_pressed() -> void:
	UIStyle.haptic_tap()
	AudioManager.play_sfx("cancel")
	handle_back()


func _refresh() -> void:
	if _content_box == null:
		return
	var heroes := GameState.party_heroes()
	if not heroes.is_empty() and not heroes.has(_selected_id):
		_selected_id = str(heroes[0])
	var room_name := DataDB.room_display_name(GameState.current_room)
	_header_meta.text = "%s  ·  金币 %d G  ·  探索 %d 室" % [
		room_name,
		GameState.gold,
		GameState.visited.size(),
	]
	_update_nav_styles()
	_update_title_and_back()
	UIStyle.clear_children(_content_box)
	match _layer:
		LAYER_ITEMS:
			_menu_views._build_items_view()
		LAYER_ITEM_TARGET:
			_menu_views._build_item_target_view()
		LAYER_EQUIPMENT:
			_menu_views._build_equipment_view()
		LAYER_STATUS:
			_menu_views._build_status_view()
		LAYER_FORMATION:
			_menu_views._build_formation_view()
		LAYER_SYSTEM:
			_menu_views._build_system_view()
		LAYER_MISSIONS:
			_build_missions_view()
		_:
			_menu_views._build_main_overview()


func _update_nav_styles() -> void:
	var active_nav := LAYER_ITEMS if _layer == LAYER_ITEM_TARGET else _layer
	for key in _nav_buttons.keys():
		var button: Button = _nav_buttons[key]
		var selected := str(key) == active_nav
		_style_nav(button, selected)


func _style_nav(button: Button, selected: bool) -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var tone := Color.TRANSPARENT
		if state != "normal" or selected:
			tone = Color("34486a") if state != "normal" else Color("2e405f")
		var accent := UIStyle.GOLD if selected else Color.TRANSPARENT
		var style := UIStyle.button_style(tone, Color.TRANSPARENT)
		style.border_color = accent
		style.border_width_left = 2 if selected else 0
		style.content_margin_left = 11
		style.content_margin_right = 10
		style.content_margin_top = 5
		style.content_margin_bottom = 5
		button.add_theme_stylebox_override(state, style)
	var ink := UIStyle.GOLD_BRIGHT if selected else UIStyle.TEXT
	button.add_theme_font_override("font", UIStyle.get_heading_font() if selected else UIStyle.get_medium_font())
	button.add_theme_color_override("font_color", ink)
	button.add_theme_color_override("icon_normal_color", UIStyle.GOLD if selected else UIStyle.TEXT_MUTED)


func _update_title_and_back() -> void:
	match _layer:
		LAYER_MAIN:
			_page_title.text = "队伍总览"
			_back_button.text = "返回探索"
		LAYER_ITEMS:
			_page_title.text = "道具"
			_back_button.text = "返回主菜单"
		LAYER_ITEM_TARGET:
			var item_name := str(DataDB.items.get(_pending_item_id, {}).get("name", "道具"))
			_page_title.text = "使用 %s" % item_name
			_back_button.text = "返回道具栏"
		LAYER_EQUIPMENT:
			_page_title.text = "装备"
			_back_button.text = "返回主菜单"
		LAYER_STATUS:
			_page_title.text = "状态与技能"
			_back_button.text = "返回主菜单"
		LAYER_FORMATION:
			_page_title.text = "编队"
			_back_button.text = "返回主菜单"
		LAYER_MISSIONS:
			_page_title.text = "任务"
			_back_button.text = "返回主菜单"
		LAYER_SYSTEM:
			_page_title.text = "系统"
			_back_button.text = "返回主菜单"


func _build_missions_view() -> void:
	var ids: Array = DataDB.missions.keys()
	ids.sort_custom(func(a, b):
		return int(DataDB.mission(str(a)).get("order", a)) < int(DataDB.mission(str(b)).get("order", b))
	)
	for state in [GameState.MISSION_ACTIVE, GameState.MISSION_DONE, 0]:
		var title := "进行中" if state == GameState.MISSION_ACTIVE else ("已完成" if state == GameState.MISSION_DONE else "未开启")
		_content_box.add_child(UIStyle.make_heading(title, 20, UIStyle.GOLD_BRIGHT))
		var count := 0
		for id in ids:
			if GameState.mission_state(str(id)) != state:
				continue
			count += 1
			var text := str(DataDB.mission(str(id)).get("text", "")) if state != 0 else "???"
			var label := UIStyle.make_body_label(text, 17, UIStyle.TEXT_MUTED if state == 0 else UIStyle.TEXT)
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_content_box.add_child(label)
		if count == 0:
			_content_box.add_child(UIStyle.make_body_label("暂无", 16, UIStyle.TEXT_MUTED))


func _begin_item_target(item_id: String) -> void:
	UIStyle.haptic_tap()
	AudioManager.play_sfx("confirm")
	_pending_item_id = item_id
	_layer = LAYER_ITEM_TARGET
	_set_feedback("请选择要使用「%s」的同伴。" % str(DataDB.items.get(item_id, {}).get("name", item_id)), true)
	_refresh()


func _apply_item_to_hero(hero_id: String) -> void:
	UIStyle.haptic_tap()
	var result := GameState.use_item_on_hero(_pending_item_id, hero_id)
	var ok := bool(result.get("ok", false))
	AudioManager.play_sfx("confirm" if ok else "cancel")
	_set_feedback(str(result.get("message", "")), ok)
	if GameState.item_count(_pending_item_id) <= 0:
		_pending_item_id = ""
		_layer = LAYER_ITEMS
	_refresh()


func _equip(equipment_id: String) -> void:
	if _selected_id.is_empty():
		return
	var result := GameState.equip_item(_selected_id, equipment_id)
	var ok := bool(result.get("ok", false))
	AudioManager.play_sfx("confirm" if ok else "cancel")
	_set_feedback(str(result.get("message", "")), ok)
	_refresh()


func _make_volume_control_row(title_text: String, initial_volume: float, on_changed: Callable) -> PanelContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 14))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)

	var title_lbl := UIStyle.make_label(title_text, 17, UIStyle.TEXT)
	title_lbl.custom_minimum_size = Vector2(150, 0)
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(title_lbl)

	var value_lbl := UIStyle.make_label("", 16, UIStyle.GOLD)
	value_lbl.custom_minimum_size = Vector2(58, 0)
	value_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 5.0
	slider.value = roundf(clampf(initial_volume, 0.0, 1.0) * 100.0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size = Vector2(140, 32)
	slider.focus_mode = Control.FOCUS_NONE

	var update_label := func(pct_val: float) -> void:
		var pct := roundi(pct_val)
		value_lbl.text = "静音" if pct <= 0 else "%d%%" % pct
		value_lbl.add_theme_color_override("font_color", UIStyle.TEXT_MUTED if pct <= 0 else UIStyle.GOLD)
	update_label.call(slider.value)

	var minus_btn := Button.new()
	minus_btn.text = "－"
	minus_btn.custom_minimum_size = Vector2(44, 40)
	minus_btn.focus_mode = Control.FOCUS_NONE
	minus_btn.add_theme_font_size_override("font_size", 18)
	minus_btn.pressed.connect(func() -> void:
		slider.value = maxf(0.0, slider.value - 10.0)
	)
	row.add_child(minus_btn)
	row.add_child(slider)

	var plus_btn := Button.new()
	plus_btn.text = "＋"
	plus_btn.custom_minimum_size = Vector2(44, 40)
	plus_btn.focus_mode = Control.FOCUS_NONE
	plus_btn.add_theme_font_size_override("font_size", 18)
	plus_btn.pressed.connect(func() -> void:
		slider.value = minf(100.0, slider.value + 10.0)
	)
	row.add_child(plus_btn)
	row.add_child(value_lbl)

	slider.value_changed.connect(func(next_pct: float) -> void:
		update_label.call(next_pct)
		if on_changed.is_valid():
			on_changed.call(clampf(next_pct / 100.0, 0.0, 1.0))
	)
	return card


func _make_hero_selector_bar() -> HFlowContainer:
	var bar := HFlowContainer.new()
	bar.add_theme_constant_override("h_separation", 6)
	bar.add_theme_constant_override("v_separation", 6)
	for raw_id in GameState.party_heroes():
		var hero_id := str(raw_id)
		var def: Dictionary = DataDB.characters.get(hero_id, {})
		var btn := Button.new()
		btn.text = str(def.get("name", hero_id))
		btn.custom_minimum_size = Vector2(86, 34 if UILayout.is_compact(self) else 38)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 18)
		_style_nav(btn, hero_id == _selected_id)
		btn.pressed.connect(func() -> void:
			_selected_id = hero_id
			_refresh()
		)
		bar.add_child(btn)
	return bar


func _make_hero_card(hero_id: String, is_active: bool, on_click: Callable, action_text: String = "") -> PanelContainer:
	var hero: Dictionary = GameState.party.get(hero_id, {})
	var def: Dictionary = DataDB.characters.get(hero_id, {})
	var stats := GameState.effective_hero_stats(hero_id)
	var hp := int(hero.get("hp", 0))
	var max_hp := maxi(1, int(stats.get("hp", 1)))
	var mp := int(hero.get("mp", 0))
	var max_mp := maxi(0, int(stats.get("mp", 0)))

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 14))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	var portrait_path := "res://assets/characters/%s/portrait.png" % hero_id
	if ResourceLoader.exists(portrait_path):
		var tex := TextureRect.new()
		tex.texture = load(portrait_path)
		tex.custom_minimum_size = Vector2(56, 56)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(tex)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 4)
	row.add_child(info)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	info.add_child(top)
	var status_tag := "倒下" if hp <= 0 else ("出战" if is_active else "待命")
	top.add_child(UIStyle.make_heading(str(def.get("name", hero_id)), 19, UIStyle.TEXT))
	top.add_child(UIStyle.make_label("Lv.%d" % int(hero.get("level", 1)), 15, UIStyle.GOLD))
	top.add_child(UIStyle.make_label(
		status_tag,
		14,
		UIStyle.BLOOD_SOFT if hp <= 0 else (UIStyle.SAGE_SOFT if is_active else UIStyle.TEXT_MUTED)
	))

	var bars := HBoxContainer.new()
	bars.add_theme_constant_override("separation", 16)
	info.add_child(bars)
	bars.add_child(_make_bar_block("HP", hp, max_hp, UIStyle.BLOOD))
	bars.add_child(_make_bar_block("MP", mp, maxi(1, max_mp), UIStyle.STEEL))

	if on_click.is_valid():
		var btn := Button.new()
		btn.text = action_text if not action_text.is_empty() else "详情"
		btn.custom_minimum_size = Vector2(88, 42)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 17)
		btn.pressed.connect(on_click)
		row.add_child(btn)
	return card


func _make_bar_block(tag: String, value: int, maximum: int, color: Color) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 6)
	row.add_child(UIStyle.make_label(tag, 13, color))
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = float(maxi(1, maximum))
	bar.value = float(clampi(value, 0, maxi(1, maximum)))
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.custom_minimum_size = Vector2(72, 7)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.08)
	bg.set_corner_radius_all(4)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	row.add_child(bar)
	row.add_child(UIStyle.make_label("%d/%d" % [value, maximum], 14, UIStyle.TEXT_MUTED))
	return row


func _stat_changes(hero_id: String, equipment_id: String, current_stats: Dictionary) -> Array[Dictionary]:
	var hero: Dictionary = GameState.party.get(hero_id, {}).duplicate(true)
	var piece: Dictionary = DataDB.equipment.get(equipment_id, {})
	if hero.is_empty() or piece.is_empty():
		return []
	var slot := str(piece.get("slot", ""))
	if slot.is_empty():
		return []
	hero["equipment"][slot] = equipment_id
	var next_stats := GameState.effective_hero_stats_for(hero_id, hero)
	var parts: Array[Dictionary] = []
	for stat in ["atk", "def", "mag", "mdef", "spd", "hp", "mp"]:
		var diff := int(next_stats.get(stat, 0)) - int(current_stats.get(stat, 0))
		if diff != 0:
			parts.append({"label": str(STAT_LABELS.get(stat, stat)), "value": diff})
	for h_pair in [["crit_bonus", "暴击率"], ["dodge_bonus", "闪避率"], ["flee_bonus", "逃跑率"]]:
		var hkey := str(h_pair[0])
		var diff := int(next_stats.get(hkey, 0)) - int(current_stats.get(hkey, 0))
		if diff != 0:
			parts.append({"label": str(h_pair[1]), "value": diff, "suffix": "%"})
	return parts


func _bonus_summary(bonus: Dictionary, slot: String = "") -> String:
	var parts: Array[String] = []
	for key in bonus.keys():
		var k := str(key)
		var val := int(bonus[key])
		if val == 0:
			continue
		if PCT_STAT_LABELS.has(k):
			parts.append("%s %+d%%" % [str(PCT_STAT_LABELS[k]), val])
		elif k == "mag" and slot == "armor":
			parts.append("魔防 %+d" % val)
		elif STAT_LABELS.has(k):
			parts.append("%s %+d" % [str(STAT_LABELS[k]), val])
	return "  ".join(parts)


func _equipment_detail_text(piece: Dictionary) -> String:
	var bonus_txt := _bonus_summary(piece.get("bonus", {}), str(piece.get("slot", "")))
	var desc := str(piece.get("description", "")).strip_edges()
	if not bonus_txt.is_empty():
		return bonus_txt
	return desc


func _toggle_member(hero_id: String) -> void:
	var result := GameState.toggle_active_member(hero_id)
	AudioManager.play_sfx("confirm" if bool(result.get("ok", false)) else "cancel")
	_set_feedback(str(result.get("message", "")), bool(result.get("ok", false)))
	_refresh()


func _set_leader(hero_id: String) -> void:
	var result := GameState.set_party_leader(hero_id)
	AudioManager.play_sfx("confirm" if bool(result.get("ok", false)) else "cancel")
	_set_feedback(str(result.get("message", "")), bool(result.get("ok", false)))
	_refresh()


func _save_game() -> void:
	var ok := GameState.save_game()
	AudioManager.play_sfx("confirm" if ok else "cancel")
	_set_feedback("游戏进度已保存。" if ok else "保存失败。", ok)


func _set_feedback(message: String, ok: bool) -> void:
	if _feedback_label == null:
		return
	_feedback_label.text = message
	_feedback_label.add_theme_color_override("font_color", UIStyle.SAGE_SOFT if ok else UIStyle.BLOOD_SOFT)
