extends Control

signal closed
signal save_imported
signal title_requested
signal map_requested

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const UILayout = preload("res://scripts/core/ui_layout.gd")
const PARTY_VIEWS = preload("res://scripts/exploration/party_menu_views.gd")

const LAYER_MAIN := "main"
const LAYER_ITEMS := "items"
const LAYER_ITEM_TARGET := "item_target"
const LAYER_SKILL_TARGET := "skill_target"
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

const EquipmentText := preload("res://scripts/exploration/equipment_text.gd")
const STAT_LABELS := EquipmentText.STAT_LABELS

var _selected_id := ""
var _layer := LAYER_MAIN
var _pending_item_id := ""
var _pending_skill_id := ""
var _skill_list_scroll := 0
var _equipment_category := "weapon"
var _inventory_view_serial := 0
var _role_tab_members: Array = []
var _role_tabs_epoch := 0
var _role_tabs: HBoxContainer
var _category_tabs: HBoxContainer

var _page_title: Label
var _header_meta: Label
var _nav_buttons: Dictionary = {}
var _content_box: VBoxContainer
var _feedback_label: Label
var _back_button: Button
var _quick_save_button: Button
var _nav_panel: PanelContainer
var _frame_panel: PanelContainer
var _menu_body: VBoxContainer
var _menu_columns: BoxContainer
var _menu_navigation: GridContainer
var _workspace: ScrollContainer
var _workspace_chrome: VBoxContainer
var _narrow := false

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
	_pending_skill_id = ""
	_equipment_category = "weapon"
	_workspace.scroll_vertical = 0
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
	if _layer in [LAYER_ITEM_TARGET, LAYER_SKILL_TARGET]:
		var is_skill := _layer == LAYER_SKILL_TARGET
		_pending_item_id = ""
		_pending_skill_id = ""
		_layer = LAYER_STATUS if is_skill else LAYER_ITEMS
		_set_feedback("", true)
		_refresh()
		if is_skill:
			_workspace.set_deferred("scroll_vertical", _skill_list_scroll)
		return true
	if _layer != LAYER_MAIN:
		_layer = LAYER_MAIN
		_set_feedback("", true)
		_refresh()
		return true
	close_menu()
	return true


func _build_interface() -> void:
	var root := UIStyle.add_centered_panel(self, Vector2(1000, 603), 12, 0.30)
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
	_header_meta.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_header_meta.size_flags_horizontal = SIZE_EXPAND_FILL
	_header_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_header_meta.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_header_meta)

	root.add_child(UIStyle.indigo_rule())

	var body := BoxContainer.new()
	_menu_columns = body
	body.size_flags_vertical = SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	root.add_child(body)

	_nav_panel = PanelContainer.new()
	var rail := UIStyle.row_style(false, Color("182137"), 14)
	rail.set_content_margin_all(6)
	_nav_panel.add_theme_stylebox_override("panel", rail)
	body.add_child(_nav_panel)

	var sidebar := GridContainer.new()
	_menu_navigation = sidebar
	sidebar.add_theme_constant_override("h_separation", 4)
	sidebar.add_theme_constant_override("v_separation", 2)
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
		var button := UIStyle.action(str(entry[1]))
		button.custom_minimum_size.y = 40
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.focus_mode = Control.FOCUS_NONE
		UIStyle.apply_button_icon(button, str(entry[2]), 17)
		button.add_theme_constant_override("h_separation", 8)
		button.pressed.connect(_select_layer.bind(key))
		sidebar.add_child(button)
		_nav_buttons[key] = button

	var map_button := UIStyle.make_button("地图", func() -> void: map_requested.emit())
	map_button.custom_minimum_size.y = 40
	map_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	UIStyle.apply_button_icon(map_button, "book-open", 17)
	map_button.add_theme_constant_override("h_separation", 8)
	_style_nav(map_button, false)
	sidebar.add_child(map_button)

	var workspace_column := VBoxContainer.new()
	workspace_column.name = "InventoryWorkspace"
	workspace_column.size_flags_horizontal = SIZE_EXPAND_FILL
	workspace_column.size_flags_vertical = SIZE_EXPAND_FILL
	workspace_column.add_theme_constant_override("separation", 4)
	body.add_child(workspace_column)
	body.move_child(workspace_column, 0)

	_workspace_chrome = VBoxContainer.new()
	_workspace_chrome.name = "InventoryFilters"
	_workspace_chrome.add_theme_constant_override("separation", 3)
	_workspace_chrome.hide()
	workspace_column.add_child(_workspace_chrome)

	var scroll := ScrollContainer.new()
	scroll.name = "InventoryList"
	_workspace = scroll
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Exceptionally long translated names may scroll the workspace, never the frame.
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.clip_contents = true
	UIStyle.apply_scroll_theme(scroll)
	UIStyle.enable_touch_scroll(scroll)
	workspace_column.add_child(scroll)

	_content_box = VBoxContainer.new()
	_content_box.size_flags_horizontal = SIZE_EXPAND_FILL
	_content_box.add_theme_constant_override("separation", 13)
	scroll.add_child(_content_box)

	root.add_child(UIStyle.indigo_rule())

	# Footer: feedback + contextual Back/Close button
	var footer := UILayout.adaptive_row(self, 520)
	footer.add_theme_constant_override("separation", 6)
	root.add_child(footer)
	_feedback_label = UIStyle.make_label("", 16, UIStyle.SAGE_SOFT)
	_feedback_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_feedback_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_feedback_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_child(_feedback_label)
	var actions := HFlowContainer.new()
	actions.alignment = FlowContainer.ALIGNMENT_END
	actions.size_flags_horizontal = SIZE_EXPAND_FILL
	footer.add_child(actions)

	# Save actions stay reachable even when the compact command rail scrolls.
	var quick_save := UIStyle.action("快速保存")
	_quick_save_button = quick_save
	quick_save.custom_minimum_size.y = 40
	quick_save.focus_mode = Control.FOCUS_NONE
	UIStyle.apply_button_icon(quick_save, "save", 16)
	UIStyle.indigo_action(quick_save, true)
	quick_save.pressed.connect(_save_game)
	actions.add_child(quick_save)

	_back_button = UIStyle.action("退出")
	_back_button.custom_minimum_size.y = 40
	_back_button.focus_mode = Control.FOCUS_NONE
	UIStyle.apply_button_icon(_back_button, "back", 18)
	UIStyle.indigo_action(_back_button)
	_back_button.pressed.connect(_on_back_pressed)
	actions.add_child(_back_button)

	resized.connect(_resize_frame)
	_resize_frame()


func _resize_frame() -> void:
	var compact := UILayout.is_compact(self)
	_narrow = size.x < 760.0
	_frame_panel.add_theme_stylebox_override("panel", UIStyle.indigo_frame(16 if compact else 20, 8 if compact else 14))
	_menu_body.add_theme_constant_override("separation", 7 if compact else 12)
	_content_box.add_theme_constant_override("separation", 4 if _layer in [LAYER_EQUIPMENT, LAYER_ITEMS] else (8 if compact else 13))
	var portrait := UILayout.is_portrait(self)
	_menu_columns.vertical = portrait
	_menu_navigation.columns = 2 if portrait else 1
	_menu_columns.move_child(_nav_panel, 0 if portrait else 1)
	_nav_panel.custom_minimum_size = Vector2(0, 178) if portrait else Vector2(136.0 if compact else 168.0, 0)
	for button: Button in _nav_buttons.values():
		button.custom_minimum_size.y = 35 if compact else 40
	_page_title.add_theme_font_size_override("font_size", 23 if portrait else (25 if compact else 29))
	_update_menu_chrome()



func _select_layer(next_layer: String) -> void:
	UIStyle.haptic_tap()
	AudioManager.play_sfx("confirm")
	_pending_item_id = ""
	_pending_skill_id = ""
	_layer = next_layer
	_set_feedback("", true)
	_workspace.scroll_horizontal = 0
	_workspace.scroll_vertical = 0
	_refresh()


func _on_back_pressed() -> void:
	UIStyle.haptic_tap()
	AudioManager.play_sfx("cancel")
	if _layer in [LAYER_ITEM_TARGET, LAYER_SKILL_TARGET] or UILayout.is_portrait(self):
		handle_back()
	else:
		close_menu()


func _refresh() -> void:
	if _content_box == null:
		return
	var heroes := GameState.party_heroes()
	if not heroes.is_empty() and not heroes.has(_selected_id):
		_selected_id = str(heroes[0])
	var room_name := DataDB.room_display_name(GameState.current_room)
	_header_meta.text = "%d G" % GameState.gold if _narrow else "%s  ·  金币 %d G  ·  探索 %d 室" % [
		room_name,
		GameState.gold,
		GameState.visited.size(),
	]
	_update_nav_styles()
	_update_title_and_back()
	_inventory_view_serial += 1
	_refresh_workspace_chrome(heroes)
	UIStyle.clear_children(_content_box)
	match _layer:
		LAYER_ITEMS:
			_menu_views._build_items_view()
		LAYER_ITEM_TARGET:
			_menu_views._build_item_target_view()
		LAYER_SKILL_TARGET:
			_menu_views._build_skill_target_view()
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
	if _layer == LAYER_SKILL_TARGET:
		active_nav = LAYER_STATUS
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


func _update_menu_chrome() -> void:
	var child_page := UILayout.is_portrait(self) and _layer != LAYER_MAIN
	_nav_panel.visible = not child_page
	_quick_save_button.visible = not child_page
	if _layer == LAYER_ITEM_TARGET:
		_back_button.text = "返回道具栏"
	elif _layer == LAYER_SKILL_TARGET:
		_back_button.text = "返回技能"
	else:
		_back_button.text = "返回菜单" if child_page else "退出"


func _update_title_and_back() -> void:
	_update_menu_chrome()
	match _layer:
		LAYER_MAIN:
			_page_title.text = "队伍总览"
		LAYER_ITEMS:
			_page_title.text = "道具"
		LAYER_ITEM_TARGET:
			var item_name := str(DataDB.items.get(_pending_item_id, {}).get("name", "道具"))
			_page_title.text = "使用 %s" % item_name
		LAYER_SKILL_TARGET:
			_page_title.text = "使用 %s" % str(DataDB.skills[_pending_skill_id].name)
		LAYER_EQUIPMENT:
			_page_title.text = "装备"
		LAYER_STATUS:
			_page_title.text = "状态与技能"
		LAYER_FORMATION:
			_page_title.text = "编队"
		LAYER_MISSIONS:
			_page_title.text = "任务"
		LAYER_SYSTEM:
			_page_title.text = "系统"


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


func _begin_skill_target(caster_id: String, skill_id: String) -> void:
	if _layer != LAYER_STATUS or _selected_id != caster_id:
		return
	var targets := GameState.field_skill_targets(skill_id)
	if targets.is_empty() or DataDB.skills[skill_id].target == "all-allies":
		_cast_field_skill(skill_id, "")
		return
	UIStyle.haptic_tap()
	AudioManager.play_sfx("confirm")
	_pending_skill_id = skill_id
	_skill_list_scroll = _workspace.scroll_vertical
	_layer = LAYER_SKILL_TARGET
	_set_feedback("", true)
	_workspace.scroll_vertical = 0
	_refresh()


func _apply_skill_to_hero(skill_id: String, hero_id: String) -> void:
	if _layer != LAYER_SKILL_TARGET or _pending_skill_id != skill_id:
		return
	_cast_field_skill(skill_id, hero_id)


func _cast_field_skill(skill_id: String, hero_id: String) -> void:
	UIStyle.haptic_tap()
	var result := GameState.cast_field_skill(_selected_id, skill_id, hero_id)
	var ok := bool(result.get("ok", false))
	AudioManager.play_sfx("confirm" if ok else "cancel")
	_set_feedback(str(result.get("message", "")), ok)
	var return_to_skill_list := ok and _layer == LAYER_SKILL_TARGET
	if return_to_skill_list:
		_pending_skill_id = ""
		_layer = LAYER_STATUS
	_refresh()
	if return_to_skill_list:
		_workspace.set_deferred("scroll_vertical", _skill_list_scroll)


func _refresh_workspace_chrome(heroes: Array) -> void:
	var shows_roles := _layer in [LAYER_EQUIPMENT, LAYER_STATUS]
	var shows_categories := _layer in [LAYER_EQUIPMENT, LAYER_ITEMS]
	_workspace.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED if shows_categories else ScrollContainer.SCROLL_MODE_AUTO
	_content_box.add_theme_constant_override("separation", 4 if shows_categories else (8 if UILayout.is_compact(self) else 13))
	_workspace_chrome.visible = shows_roles or shows_categories
	if shows_roles and (_role_tabs == null or _role_tab_members != heroes):
		_role_tabs_epoch += 1
		_role_tab_members = heroes.duplicate()
		var focus_id := ""
		var focus := get_viewport().gui_get_focus_owner()
		if is_instance_valid(_role_tabs):
			if focus != null and _role_tabs.is_ancestor_of(focus):
				focus_id = str(focus.get_meta("inventory_tab", ""))
			_workspace_chrome.remove_child(_role_tabs)
			_role_tabs.queue_free()
		var members: Array = []
		for hero_id in heroes:
			var definition: Dictionary = DataDB.characters.get(hero_id, {})
			members.append({"id": str(hero_id), "label": str(definition.get("name", hero_id))})
		var epoch := _role_tabs_epoch
		_role_tabs = UIStyle.inventory_tabs(members, _selected_id, func(hero_id: String) -> void:
			if visible and epoch == _role_tabs_epoch and _layer in [LAYER_EQUIPMENT, LAYER_STATUS] and GameState.party.has(hero_id) and _selected_id != hero_id:
				_selected_id = hero_id
				_set_feedback("", true)
				_workspace.scroll_vertical = 0
				_refresh()
		)
		_role_tabs.name = "HeroTabs"
		_workspace_chrome.add_child(_role_tabs)
		_workspace_chrome.move_child(_role_tabs, 0)
		if not focus_id.is_empty():
			var next_focus := _role_tabs.get_node_or_null("Tab_" + focus_id) as Button
			if next_focus == null:
				next_focus = _role_tabs.get_node_or_null("Tab_" + _selected_id) as Button
			if next_focus != null:
				next_focus.grab_focus()
	if _role_tabs != null:
		_role_tabs.visible = shows_roles and not heroes.is_empty()
		UIStyle.select_inventory_tab(_role_tabs, _selected_id)
	if shows_categories and _category_tabs == null:
		_category_tabs = UIStyle.inventory_tabs(UIStyle.inventory_categories(), _equipment_category, func(category: String) -> void:
			if visible and _category_tabs.visible:
				_select_equipment_category(category)
		)
		_category_tabs.name = "EquipmentTabs"
		_workspace_chrome.add_child(_category_tabs)
	if _category_tabs != null:
		_category_tabs.visible = shows_categories
		UIStyle.select_inventory_tab(_category_tabs, "items" if _layer == LAYER_ITEMS else _equipment_category)


func _select_equipment_category(category: String) -> void:
	if not _layer in [LAYER_EQUIPMENT, LAYER_ITEMS]:
		return
	if category == "items":
		if _layer == LAYER_ITEMS:
			return
		_layer = LAYER_ITEMS
	elif SLOT_NAMES.has(category):
		if _layer == LAYER_EQUIPMENT and category == _equipment_category:
			return
		_layer = LAYER_EQUIPMENT
		_equipment_category = category
	else:
		return
	_set_feedback("", true)
	_workspace.scroll_vertical = 0
	_refresh()


func _equip_from_row(equipment_id: String, hero_id: String, category: String, serial: int) -> void:
	if not visible or _layer != LAYER_EQUIPMENT or serial != _inventory_view_serial or hero_id != _selected_id or category != _equipment_category:
		return
	_equip(equipment_id)


func _equip(equipment_id: String) -> void:
	if _selected_id.is_empty():
		return
	var offset := _workspace.scroll_vertical
	var result := GameState.equip_item(_selected_id, equipment_id)
	var ok := bool(result.get("ok", false))
	AudioManager.play_sfx("confirm" if ok else "cancel")
	_set_feedback(str(result.get("message", "")), ok)
	_refresh()
	_restore_equipment_scroll.call_deferred(_inventory_view_serial, offset)


func _restore_equipment_scroll(serial: int, offset: int) -> void:
	if serial != _inventory_view_serial or _layer != LAYER_EQUIPMENT:
		return
	_workspace.scroll_vertical = offset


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
	var row := UILayout.adaptive_row(self)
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

	var top := HFlowContainer.new()
	top.add_theme_constant_override("h_separation", 8)
	info.add_child(top)
	var status_tag := "倒下" if hp <= 0 else ("出战" if is_active else "待命")
	top.add_child(UIStyle.make_heading(str(def.get("name", hero_id)), 19, UIStyle.TEXT))
	top.add_child(UIStyle.make_label("Lv.%d" % int(hero.get("level", 1)), 15, UIStyle.GOLD))
	top.add_child(UIStyle.make_label(
		status_tag,
		14,
		UIStyle.BLOOD_SOFT if hp <= 0 else (UIStyle.SAGE_SOFT if is_active else UIStyle.TEXT_MUTED)
	))

	var bars := BoxContainer.new()
	bars.vertical = _narrow
	bars.add_theme_constant_override("separation", 3 if _narrow else 16)
	info.add_child(bars)
	bars.add_child(_make_bar_block("HP", hp, max_hp, UIStyle.BLOOD))
	bars.add_child(_make_bar_block("MP", mp, maxi(1, max_mp), UIStyle.STEEL))

	if on_click.is_valid():
		var btn := UIStyle.row_action(action_text if not action_text.is_empty() else "详情")
		btn.focus_mode = Control.FOCUS_NONE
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


func _equipment_detail_text(piece: Dictionary) -> String:
	return EquipmentText.describe(piece)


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
	_feedback_label.visible = not message.is_empty()
	_feedback_label.text = message
	_feedback_label.add_theme_color_override("font_color", UIStyle.SAGE_SOFT if ok else UIStyle.BLOOD_SOFT)
