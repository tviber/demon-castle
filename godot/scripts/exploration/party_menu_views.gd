extends RefCounted

# Party menu views: builds the per-tab content panels (overview / items /
# equipment / status / formation / system).  All state and interaction logic
# stays on the party menu host; this module reads/writes it through the host
# reference and calls back into the host's handlers.

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const UILayout = preload("res://scripts/core/ui_layout.gd")
const SLOT_ICONS := {"weapon": "sword", "armor": "shield", "relic": "sparkles"}

var exp


func _init(host) -> void:
	exp = host


func _build_main_overview() -> void:
	var intro := UIStyle.make_heading("出战队列", 20, UIStyle.GOLD_BRIGHT)
	exp._content_box.add_child(intro)
	var active := GameState.active_heroes()
	for raw_id in active:
		var hero_id := str(raw_id)
		exp._content_box.add_child(exp._make_hero_card(hero_id, true, func() -> void:
			exp._selected_id = hero_id
			exp._select_layer(exp.LAYER_STATUS)
		))
	var standby: Array = []
	for raw_id in GameState.party_heroes():
		var hero_id := str(raw_id)
		if not active.has(hero_id):
			standby.append(hero_id)
	if not standby.is_empty():
		exp._content_box.add_child(UIStyle.make_heading("待命同伴", 20, UIStyle.GOLD_BRIGHT))
		for raw_id in standby:
			var hero_id := str(raw_id)
			exp._content_box.add_child(exp._make_hero_card(hero_id, false, func() -> void:
				exp._selected_id = hero_id
				exp._select_layer(exp.LAYER_STATUS)
			))


func _build_items_view() -> void:
	var consumables: Array = []
	var key_items: Array = []
	for raw_id in GameState.inventory.keys():
		var item_id := str(raw_id)
		var count := GameState.item_count(item_id)
		if count <= 0:
			continue
		var item: Dictionary = DataDB.items.get(item_id, {})
		if item.is_empty():
			continue
		if str(item.get("category", "")) == "consumable" and item.has("use"):
			consumables.append(item_id)
		else:
			key_items.append(item_id)

	exp._content_box.add_child(UIStyle.make_heading("消耗品", 20, UIStyle.GOLD_BRIGHT))
	if consumables.is_empty():
		exp._content_box.add_child(UIStyle.make_label("背包中暂无可用消耗品。", 16, UIStyle.TEXT_MUTED))
	else:
		for item_id in consumables:
			var item: Dictionary = DataDB.items[item_id]
			var count := GameState.item_count(item_id)
			var row_panel := PanelContainer.new()
			row_panel.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 14))
			exp._content_box.add_child(row_panel)
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 12)
			row_panel.add_child(row)
			var icon := UIStyle.make_item_icon(item_id, 28)
			icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(icon)
			var info := VBoxContainer.new()
			info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			info.add_theme_constant_override("separation", 2)
			row.add_child(info)
			info.add_child(UIStyle.make_label("%s  ×%d" % [str(item.get("name", item_id)), count], 18, UIStyle.TEXT))
			var desc := UIStyle.make_label(str(item.get("description", "")), 14, UIStyle.TEXT_MUTED)
			desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			info.add_child(desc)
			var use_btn := Button.new()
			use_btn.text = "使用"
			use_btn.custom_minimum_size = Vector2(96, 42)
			use_btn.focus_mode = Control.FOCUS_NONE
			use_btn.add_theme_font_size_override("font_size", 17)
			use_btn.pressed.connect(exp._begin_item_target.bind(item_id))
			row.add_child(use_btn)

	if not key_items.is_empty():
		exp._content_box.add_child(UIStyle.make_heading("重要物品与圣印", 20, UIStyle.GOLD_BRIGHT))
		for item_id in key_items:
			var item: Dictionary = DataDB.items[item_id]
			var count := GameState.item_count(item_id)
			var row_panel := PanelContainer.new()
			row_panel.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 14))
			exp._content_box.add_child(row_panel)
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 12)
			row_panel.add_child(row)
			row.add_child(UIStyle.make_item_icon(item_id, 26))
			var info := VBoxContainer.new()
			info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(info)
			info.add_child(UIStyle.make_label("%s  ×%d" % [str(item.get("name", item_id)), count], 17, UIStyle.TEXT))
			var desc := UIStyle.make_label(str(item.get("description", "")), 14, UIStyle.TEXT_MUTED)
			desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			info.add_child(desc)


func _build_item_target_view() -> void:
	var item: Dictionary = DataDB.items.get(exp._pending_item_id, {})
	var count = GameState.item_count(exp._pending_item_id)
	if item.is_empty() or count <= 0:
		exp._layer = exp.LAYER_ITEMS
		exp._refresh()
		return
	var banner := PanelContainer.new()
	banner.add_theme_stylebox_override("panel", UIStyle.panel_style(
		Color(0.874, 0.741, 0.510, 0.12),
		Color(UIStyle.GOLD, 0.35),
		12,
		false
	))
	exp._content_box.add_child(banner)
	var banner_row := HBoxContainer.new()
	banner_row.add_theme_constant_override("separation", 10)
	banner.add_child(banner_row)
	banner_row.add_child(UIStyle.make_item_icon(exp._pending_item_id, 26))
	banner_row.add_child(UIStyle.make_label(
		"%s（剩余 ×%d）  —  %s" % [
			str(item.get("name", exp._pending_item_id)),
			count,
			str(item.get("description", "")),
		],
		16,
		UIStyle.TEXT
	))

	exp._content_box.add_child(UIStyle.make_label("点击下方同伴立即使用：", 15, UIStyle.TEXT_MUTED))
	for raw_id in GameState.party_heroes():
		var hero_id := str(raw_id)
		var is_active := GameState.active_party.has(hero_id)
		exp._content_box.add_child(exp._make_hero_card(hero_id, is_active, func() -> void:
			exp._apply_item_to_hero(hero_id)
		, "使用"))


func _build_equipment_view() -> void:
	exp._content_box.add_child(exp._make_hero_selector_bar())
	if exp._selected_id.is_empty() or not GameState.party.has(exp._selected_id):
		return
	var hero: Dictionary = GameState.party[exp._selected_id]
	var equipped: Dictionary = hero.get("equipment", {})
	var stats: Dictionary = GameState.effective_hero_stats(exp._selected_id)
	var compact := UILayout.is_compact(exp)

	var current := VBoxContainer.new()
	current.add_theme_constant_override("separation", 5 if compact else 7)
	exp._content_box.add_child(current)
	current.add_child(UIStyle.make_heading("当前装备", 20, UIStyle.GOLD_BRIGHT))
	var slots := HFlowContainer.new()
	slots.add_theme_constant_override("h_separation", 8)
	slots.add_theme_constant_override("v_separation", 8)
	current.add_child(slots)
	for slot in ["weapon", "armor", "relic"]:
		var piece: Dictionary = DataDB.equipment.get(str(equipped.get(slot, "")), {})
		var card := _equipment_panel(piece.is_empty(), compact)
		card.custom_minimum_size.x = 138
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slots.add_child(card)
		var info := VBoxContainer.new()
		info.add_theme_constant_override("separation", 1 if compact else 4)
		card.add_child(info)
		info.add_child(_equipment_slot(slot))
		var heading := HBoxContainer.new()
		info.add_child(heading)
		if not piece.is_empty():
			heading.add_child(UIStyle.make_item_icon(str(piece.id), 32.0))
		var name := UIStyle.make_heading(str(piece.get("name", "未装备")), 21 if compact else 22, UIStyle.TEXT_MUTED if piece.is_empty() else UIStyle.TEXT)
		name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		heading.add_child(name)
		if not piece.is_empty():
			var summary := UIStyle.make_body_label(exp._equipment_detail_text(piece), 17, UIStyle.STEEL_SOFT)
			summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			info.add_child(summary)

	var inventory := VBoxContainer.new()
	inventory.add_theme_constant_override("separation", 5 if compact else 7)
	exp._content_box.add_child(inventory)
	inventory.add_child(UIStyle.make_heading("可更换装备", 20, UIStyle.GOLD_BRIGHT))
	var any := false
	for raw_eq_id in GameState.equipment_bag.keys():
		var eq_id := str(raw_eq_id)
		var count := int(GameState.equipment_bag.get(eq_id, 0))
		var piece: Dictionary = DataDB.equipment.get(eq_id, {})
		if count <= 0 or piece.is_empty() or not DataDB.equipment_allowed(exp._selected_id, eq_id):
			continue
		any = true
		inventory.add_child(_equipment_option(eq_id, piece, count, stats, compact))
	if not any:
		var empty := _equipment_panel(true, compact)
		empty.add_child(UIStyle.make_body_label("背包里暂无此角色可更换的装备。", 18))
		inventory.add_child(empty)


func _equipment_panel(empty: bool, compact: bool) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := UIStyle.row_style(false, Color("222c45") if empty else Color("2a3652"))
	style.set_corner_radius_all(7)
	style.content_margin_top = 6 if compact else 10
	style.content_margin_bottom = 6 if compact else 10
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _equipment_slot(slot: String) -> HBoxContainer:
	var label := HBoxContainer.new()
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.add_theme_constant_override("separation", 6)
	var icon := UIStyle.make_icon(str(SLOT_ICONS.get(slot, "bag")), 16, UIStyle.GOLD)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.add_child(icon)
	label.add_child(UIStyle.make_label(str(exp.SLOT_NAMES.get(slot, "装备")), 17, UIStyle.GOLD))
	return label


func _equipment_option(eq_id: String, piece: Dictionary, count: int, stats: Dictionary, compact: bool) -> PanelContainer:
	var panel := _equipment_panel(false, compact)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2 if compact else 4)
	row.add_child(UIStyle.make_item_icon(eq_id, 32.0))
	row.add_child(info)
	var header := HFlowContainer.new()
	header.add_theme_constant_override("h_separation", 9)
	header.add_theme_constant_override("v_separation", 2)
	info.add_child(header)
	header.add_child(_equipment_slot(str(piece.get("slot", ""))))
	header.add_child(UIStyle.make_heading(str(piece.get("name", eq_id)), 21 if compact else 22, UIStyle.TEXT))
	var quantity := UIStyle.make_label("×%d" % count, 17, UIStyle.STEEL_SOFT)
	quantity.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(quantity)

	var detail: String = exp._equipment_detail_text(piece)
	if not detail.is_empty():
		var summary := UIStyle.make_body_label(detail, 17, UIStyle.STEEL_SOFT)
		summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(summary)
	var comparison := HFlowContainer.new()
	comparison.add_theme_constant_override("h_separation", 11)
	comparison.add_theme_constant_override("v_separation", 3)
	info.add_child(comparison)
	var changes: Array[Dictionary] = exp._stat_changes(exp._selected_id, eq_id, stats)
	comparison.add_child(UIStyle.make_label("属性不变" if changes.is_empty() else "换装后", 17, UIStyle.TEXT_MUTED))
	for change in changes:
		var value := int(change["value"])
		var ink := UIStyle.SAGE_SOFT if value > 0 else Color("f2a1a9")
		comparison.add_child(UIStyle.make_heading("%s %+d%s" % [change["label"], value, change.get("suffix", "")], 17, ink))

	var equip_btn := Button.new()
	equip_btn.text = "装备"
	equip_btn.custom_minimum_size = Vector2(88, 42)
	equip_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	equip_btn.focus_mode = Control.FOCUS_NONE
	equip_btn.add_theme_font_size_override("font_size", 18)
	equip_btn.pressed.connect(exp._equip.bind(eq_id))
	row.add_child(equip_btn)
	return panel


func _build_status_view() -> void:
	exp._content_box.add_child(exp._make_hero_selector_bar())
	if exp._selected_id.is_empty() or not GameState.party.has(exp._selected_id):
		return
	var hero: Dictionary = GameState.party[exp._selected_id]
	var def: Dictionary = DataDB.characters.get(exp._selected_id, {})
	var stats = GameState.effective_hero_stats(exp._selected_id)
	var level := int(hero.get("level", 1))
	var xp := int(hero.get("xp", 0))
	var next_xp := GameState.xp_for_next_level(level, exp._selected_id)

	exp._content_box.add_child(exp._make_hero_card(exp._selected_id, GameState.active_party.has(exp._selected_id), Callable()))

	var stat_panel := PanelContainer.new()
	stat_panel.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 14))
	exp._content_box.add_child(stat_panel)
	var stat_grid := GridContainer.new()
	stat_grid.columns = 4
	stat_grid.add_theme_constant_override("h_separation", 18)
	stat_grid.add_theme_constant_override("v_separation", 8)
	stat_panel.add_child(stat_grid)
	for key in ["atk", "def", "mag", "mdef", "spd", "luck"]:
		stat_grid.add_child(UIStyle.make_label(
			"%s  %d" % [str(exp.STAT_LABELS.get(key, key)), int(stats.get(key, 0))],
			16,
			UIStyle.TEXT
		))
	var luck_val := maxi(0, int(stats.get("luck", 0)))
	var crit_bonus := int(stats.get("crit_bonus", 0))
	var crit_pct := clampf(4.5 + float(luck_val) * 0.35 + float(crit_bonus), 3.0, 75.0)
	var dodge_pct := clampi(int(stats.get("dodge_bonus", 0)), 0, 70)
	var flee_bonus := int(stats.get("flee_bonus", 0))
	stat_grid.add_child(UIStyle.make_label(
		"暴击率  %.1f%%" % crit_pct,
		16,
		UIStyle.GOLD_BRIGHT if crit_bonus > 0 else UIStyle.TEXT
	))
	stat_grid.add_child(UIStyle.make_label(
		"闪避率  %d%%" % dodge_pct,
		16,
		UIStyle.SAGE_SOFT if dodge_pct > 0 else UIStyle.TEXT
	))
	stat_grid.add_child(UIStyle.make_label(
		"逃跑加成  +%d%%" % flee_bonus if flee_bonus > 0 else "逃跑加成  0%",
		16,
		UIStyle.STEEL_SOFT if flee_bonus > 0 else UIStyle.TEXT_MUTED
	))
	stat_grid.add_child(UIStyle.make_label(
		"升级还需  %d 经验" % maxi(0, next_xp - xp) if level < GameState.MAX_LEVEL else "已达最高等级",
		16,
		UIStyle.GOLD
	))

	exp._content_box.add_child(UIStyle.make_label("已习得技能", 15, UIStyle.GOLD))
	var unlocks: Array = []
	var available := GameState.skills_for_hero(exp._selected_id)
	for skill_id in available:
		unlocks.append({"skill": skill_id, "level": 1})
	for raw_unlock in def.get("unlocks", []):
		if raw_unlock is Dictionary and int(raw_unlock.get("level", 1)) > level:
			unlocks.append(raw_unlock)
	var skill_count := 0
	for raw_unlock in unlocks:
		if not (raw_unlock is Dictionary):
			continue
		var unlock: Dictionary = raw_unlock
		var req_lv := int(unlock.get("level", 1))
		var skill_id := str(unlock.get("skill", ""))
		var skill: Dictionary = DataDB.skills.get(skill_id, {})
		if skill.is_empty():
			continue
		var unlocked := level >= req_lv
		if unlocked:
			skill_count += 1
		var s_panel := PanelContainer.new()
		s_panel.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 12))
		exp._content_box.add_child(s_panel)
		var s_row := HBoxContainer.new()
		s_row.add_theme_constant_override("separation", 10)
		s_panel.add_child(s_row)
		var title_text := str(skill.get("name", skill_id))
		if not unlocked:
			title_text += "（Lv.%d 习得）" % req_lv
		var s_info := VBoxContainer.new()
		s_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s_row.add_child(s_info)
		s_info.add_child(UIStyle.make_label(title_text, 17, UIStyle.TEXT if unlocked else UIStyle.TEXT_MUTED))
		var desc := UIStyle.make_label(str(skill.get("description", "")), 14, UIStyle.TEXT_MUTED)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		s_info.add_child(desc)
		var mp_label := UIStyle.make_label("MP %d" % int(skill.get("mp", 0)), 15, UIStyle.STEEL_SOFT if unlocked else UIStyle.TEXT_DIM)
		mp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		s_row.add_child(mp_label)
	if skill_count == 0 and unlocks.is_empty():
		exp._content_box.add_child(UIStyle.make_label("暂无技能数据。", 15, UIStyle.TEXT_MUTED))


func _build_formation_view() -> void:
	exp._content_box.add_child(UIStyle.make_label("调整出战成员（最多 6 人，全队一同参战）与探索领队", 15, UIStyle.GOLD))
	var heroes := GameState.party_heroes()
	for raw_id in heroes:
		var hero_id := str(raw_id)
		var is_active := GameState.active_party.has(hero_id)
		var is_leader := not GameState.active_party.is_empty() and str(GameState.active_party[0]) == hero_id
		var row_panel := PanelContainer.new()
		row_panel.add_theme_stylebox_override("panel", UIStyle.row_style(is_leader, UIStyle.ROW_SOFT, 14))
		exp._content_box.add_child(row_panel)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row_panel.add_child(row)
		var def: Dictionary = DataDB.characters.get(hero_id, {})
		var hero: Dictionary = GameState.party[hero_id]
		var stats := GameState.effective_hero_stats(hero_id)
		var badge := "领队" if is_leader else ("出战" if is_active else "待命")
		var badge_color := UIStyle.GOLD_BRIGHT if is_leader else (UIStyle.SAGE_SOFT if is_active else UIStyle.TEXT_MUTED)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)
		info.add_child(UIStyle.make_label(
			"%s  Lv.%d  [%s]" % [str(def.get("name", hero_id)), int(hero.get("level", 1)), badge],
			18,
			badge_color
		))
		info.add_child(UIStyle.make_label(
			"HP %d/%d   MP %d/%d   %s" % [
				int(hero.get("hp", 0)),
				int(stats.get("hp", 1)),
				int(hero.get("mp", 0)),
				int(stats.get("mp", 0)),
				str(def.get("title", "")),
			],
			14,
			UIStyle.TEXT_MUTED
		))
		if not is_leader:
			var leader_btn := Button.new()
			leader_btn.text = "设为领队"
			leader_btn.custom_minimum_size = Vector2(104, 42)
			leader_btn.focus_mode = Control.FOCUS_NONE
			leader_btn.add_theme_font_size_override("font_size", 16)
			leader_btn.pressed.connect(exp._set_leader.bind(hero_id))
			row.add_child(leader_btn)
		var toggle_btn := Button.new()
		toggle_btn.text = "设为待命" if is_active else "加入出战"
		toggle_btn.custom_minimum_size = Vector2(104, 42)
		toggle_btn.focus_mode = Control.FOCUS_NONE
		toggle_btn.add_theme_font_size_override("font_size", 16)
		toggle_btn.pressed.connect(exp._toggle_member.bind(hero_id))
		row.add_child(toggle_btn)


func _build_system_view() -> void:
	exp._content_box.add_child(UIStyle.make_label("存档与音频设置", 15, UIStyle.GOLD))
	var save_btn := Button.new()
	save_btn.text = "立即保存进度"
	save_btn.custom_minimum_size = Vector2(0, 48)
	save_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	save_btn.focus_mode = Control.FOCUS_NONE
	save_btn.add_theme_font_size_override("font_size", 18)
	UIStyle.apply_button_icon(save_btn, "save", 18)
	save_btn.pressed.connect(exp._save_game)
	exp._content_box.add_child(save_btn)

	var return_title_btn := Button.new()
	return_title_btn.text = "返回标题画面"
	return_title_btn.custom_minimum_size = Vector2(0, 48)
	return_title_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return_title_btn.focus_mode = Control.FOCUS_NONE
	return_title_btn.add_theme_font_size_override("font_size", 18)
	UIStyle.apply_button_icon(return_title_btn, "door-open", 18)
	var return_title_confirm := [false]
	return_title_btn.pressed.connect(func() -> void:
		if not return_title_confirm[0]:
			return_title_confirm[0] = true
			return_title_btn.text = "确认返回标题？（会先保存进度）"
			AudioManager.play_sfx("cursor")
			exp._set_feedback("返回标题前会先保存当前进度，再次点击以确认。", true)
			return
		AudioManager.play_sfx("confirm")
		exp.title_requested.emit()
	)
	exp._content_box.add_child(return_title_btn)

	var quit_btn := Button.new()
	quit_btn.text = "退出游戏"
	quit_btn.custom_minimum_size = Vector2(0, 48)
	quit_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	quit_btn.focus_mode = Control.FOCUS_NONE
	quit_btn.add_theme_font_size_override("font_size", 18)
	UIStyle.apply_button_icon(quit_btn, "close", 18)
	var quit_confirm := [false]
	quit_btn.pressed.connect(func() -> void:
		if not quit_confirm[0]:
			quit_confirm[0] = true
			quit_btn.text = "确认退出游戏？（会先保存进度）"
			AudioManager.play_sfx("cursor")
			exp._set_feedback("退出前会先保存当前进度，再次点击以确认。", true)
			return
		AudioManager.play_sfx("confirm")
		GameState.save_game()
		exp.get_tree().quit()
	)
	exp._content_box.add_child(quit_btn)

	exp._content_box.add_child(exp._make_volume_control_row(
		"背景音乐（BGM）",
		AudioManager.get_music_volume(),
		func(vol: float) -> void:
			AudioManager.set_music_volume(vol)
			GameState.save_game()
			var pct := roundi(vol * 100.0)
			exp._set_feedback("背景音乐音量：%s" % ("静音" if pct <= 0 else "%d%%" % pct), true)
	))

	exp._content_box.add_child(exp._make_volume_control_row(
		"音效（SFX）",
		AudioManager.get_sfx_volume(),
		func(vol: float) -> void:
			AudioManager.set_sfx_volume(vol)
			GameState.save_game()
			if vol > 0.001:
				AudioManager.play_sfx("cursor")
			var pct := roundi(vol * 100.0)
			exp._set_feedback("音效音量：%s" % ("静音" if pct <= 0 else "%d%%" % pct), true)
	))

	exp._content_box.add_child(UIStyle.make_label("存档导入 / 导出（JSON 文本）", 15, UIStyle.GOLD))
	var transfer_card := PanelContainer.new()
	transfer_card.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 14))
	exp._content_box.add_child(transfer_card)
	var transfer_col := VBoxContainer.new()
	transfer_col.add_theme_constant_override("separation", 8)
	transfer_card.add_child(transfer_col)

	var transfer_text := TextEdit.new()
	transfer_text.name = "SaveTransferText"
	transfer_text.placeholder_text = "点击「导出存档」生成 JSON 并复制到剪贴板，或在此粘贴存档 JSON 后点击「导入存档」…"
	transfer_text.custom_minimum_size = Vector2(0, 96)
	transfer_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	transfer_text.add_theme_font_size_override("font_size", 14)
	transfer_col.add_child(transfer_text)

	var transfer_btns := HBoxContainer.new()
	transfer_btns.add_theme_constant_override("separation", 10)
	transfer_col.add_child(transfer_btns)

	var export_btn := Button.new()
	export_btn.text = "导出存档（并复制）"
	export_btn.custom_minimum_size = Vector2(180, 42)
	export_btn.focus_mode = Control.FOCUS_NONE
	export_btn.add_theme_font_size_override("font_size", 16)
	export_btn.pressed.connect(func() -> void:
		var exported := GameState.export_save_json()
		transfer_text.text = exported
		DisplayServer.clipboard_set(exported)
		AudioManager.play_sfx("confirm")
		exp._set_feedback("已导出存档并复制到剪贴板（%d 字符）。" % exported.length(), true)
	)
	transfer_btns.add_child(export_btn)

	var paste_btn := Button.new()
	paste_btn.text = "粘贴剪贴板"
	paste_btn.custom_minimum_size = Vector2(126, 42)
	paste_btn.focus_mode = Control.FOCUS_NONE
	paste_btn.add_theme_font_size_override("font_size", 16)
	paste_btn.pressed.connect(func() -> void:
		var clip := DisplayServer.clipboard_get()
		transfer_text.text = clip
		AudioManager.play_sfx("cursor")
		exp._set_feedback("已从剪贴板粘贴内容。" if not clip.is_empty() else "剪贴板为空。", not clip.is_empty())
	)
	transfer_btns.add_child(paste_btn)

	var import_btn := Button.new()
	import_btn.text = "导入存档"
	import_btn.custom_minimum_size = Vector2(126, 42)
	import_btn.focus_mode = Control.FOCUS_NONE
	import_btn.add_theme_font_size_override("font_size", 16)
	import_btn.pressed.connect(func() -> void:
		var res := GameState.import_save_json(transfer_text.text)
		var ok := bool(res.get("ok", false))
		AudioManager.play_sfx("confirm" if ok else "cancel")
		exp._set_feedback(str(res.get("message", "")), ok)
		if ok:
			exp.save_imported.emit()
	)
	transfer_btns.add_child(import_btn)

	var tips := UIStyle.make_label(
		"操作提示：方向键 / WASD 或触屏滑动移动 · 朝人物或物件移动即可交谈或调查 · M / Esc 打开或逐层返回菜单 · 升级自动恢复全部 HP/MP。",
		15,
		UIStyle.TEXT_MUTED
	)
	tips.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	exp._content_box.add_child(tips)
