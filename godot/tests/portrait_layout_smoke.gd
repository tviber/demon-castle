extends Node

const Layout = preload("res://scripts/core/ui_layout.gd")
const Services = preload("res://scripts/exploration/npc_service_overlay.gd")
const Display = preload("res://scripts/core/display_settings.gd")

var screenshots := ""


func _ready() -> void:
	run.call_deferred()


func sample(file: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not screenshots.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(screenshots.path_join(file + ".png"))


func touch(point: Vector2, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.position = point
	event.pressed = pressed
	return event


func button_in(root: Node, caption: String) -> Button:
	for button: Button in root.find_children("*", "Button", true, false):
		if button.text == caption and button.is_visible_in_tree():
			return button
	assert(false, "Missing action: " + caption)
	return null


func check_bounds(control: Control) -> void:
	var safe := Layout.portrait_safe_rect(self, Layout.viewport_size(self))
	assert(control.is_visible_in_tree() and control.size.x > 0 and control.size.y > 0)
	assert(safe.grow(1).encloses(control.get_global_rect()), str(control, control.get_global_rect(), safe))
	var parent := control.get_parent()
	while parent is Control:
		if parent.clip_contents:
			assert(parent.get_global_rect().grow(1).encloses(control.get_global_rect()), str(control, control.get_global_rect(), " clipped by ", parent.get_global_rect()))
		parent = parent.get_parent()


func click(button: Button) -> void:
	check_bounds(button)
	var point := button.get_global_rect().get_center()
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		get_window().push_input(event, true)


func check_settings(root: Node) -> void:
	for control in root.find_children("*", "Control", true, false):
		if control is Button or control is HSlider:
			check_bounds(control)
	for slider: HSlider in root.find_children("*", "HSlider", true, false):
		slider.value = 50
		click(button_in(slider.get_parent(), "＋"))
		assert(slider.value == 60)
		click(button_in(slider.get_parent(), "－"))
		assert(slider.value == 50)


func check_field_magic(menu: Control) -> void:
	# Restore the portrait smoke's world fixture before it continues to battle.
	var before := GameState._build_save_payload().duplicate(true)
	GameState.new_game()
	GameState.grant_service_skill("kong", "kong-mend")
	GameState.party.kong.hp = 10
	GameState.party.kong.mp = 3
	GameState.party.helen.hp = 1
	GameState.active_party = ["kong"] # Reserve members can be treated too.
	menu._selected_id = "kong"
	menu._select_layer("status")
	await sample("field-magic")
	var heal := menu.find_child("FieldSkill_kong-mend", true, false) as Button
	assert(heal != null and not heal.disabled)
	assert(menu.find_child("FieldSkill_holy-orb", true, false) == null)
	menu._workspace.ensure_control_visible(heal)
	menu._workspace.scroll_vertical += 6
	await sample("field-magic-action")
	click(heal)
	await sample("field-magic-target")
	assert(menu._layer == "skill_target")
	click(button_in(menu, "返回技能"))
	assert(GameState.party.kong.mp == 3 and GameState.party.helen.hp == 1)
	menu._begin_skill_target("kong", "kong-mend")
	await sample("field-magic-target-apply")
	var targets: Array[Node] = menu._content_box.find_children("*", "Button", true, false)
	assert(targets.size() == 2)
	var recipient := targets[1] as Button
	menu._workspace.ensure_control_visible(recipient)
	menu._workspace.scroll_vertical += 6
	await sample("field-magic-target-scroll")
	click(recipient)
	assert(GameState.party.helen.hp == mini(46, GameState.effective_hero_stats("helen").hp))
	assert(GameState.party.kong.mp == 0 and menu._layer == "status")
	assert(not GameState.cast_field_skill("kong", "kong-mend", "kong").ok)
	GameState.grant_service_skill("kong", "kong-recover")
	menu._refresh()
	assert(menu.find_child("FieldSkill_kong-recover", true, false).disabled)
	assert(menu.find_child("FieldSkill_kong-mend", true, false) == null)
	GameState.party.kong.mp = 6
	GameState.party.kong.hp = 1
	# Replay the reported issue through the exploration menu, not just the rule API.
	GameState.party.helen.hp = GameState.effective_hero_stats("helen").hp
	menu._refresh()
	await sample("field-recover")
	var recover := menu.find_child("FieldSkill_kong-recover", true, false) as Button
	assert(recover != null and not recover.disabled)
	menu._workspace.ensure_control_visible(recover)
	menu._workspace.scroll_vertical += 6
	await sample("field-recover-action")
	click(recover)
	await sample("field-recover-target")
	assert(menu._layer == "skill_target")
	var self_target := button_in(menu, "施放")
	assert(self_target != null)
	menu._workspace.ensure_control_visible(self_target)
	menu._workspace.scroll_vertical += 6
	await sample("field-recover-target-scroll")
	click(self_target)
	assert(menu._layer == "status" and GameState.party.kong.mp == 0)
	assert(GameState.party.kong.hp == mini(91, GameState.effective_hero_stats("kong").hp))
	GameState.party.kong.mp = 6
	GameState.party.helen.hp = 0
	assert(not GameState.cast_field_skill("kong", "kong-recover", "helen").ok and GameState.party.kong.mp == 6)
	assert(not GameState.cast_field_skill("kong", "holy-orb", "helen").ok)
	assert(not GameState.cast_field_skill("helen", "kong-recover", "kong").ok)

	GameState.recruit_hero("asura", 25)
	GameState.party.asura.mp = 30
	GameState.party.kong.hp = 1
	GameState.party.asura.hp = 1
	assert(GameState.cast_field_skill("asura", "holy-rain").ok)
	assert(GameState.party.asura.mp == 18 and GameState.party.asura.hp == 121)
	assert(GameState.party.helen.hp == 0 and GameState.party.kong.hp == mini(121, GameState.effective_hero_stats("kong").hp))
	assert(GameState.cast_field_skill("asura", "blessing", "helen").ok)
	assert(GameState.party.asura.mp == 8)
	assert(GameState.party.helen.hp == floori(GameState.effective_hero_stats("helen").hp * 0.2))
	assert(not GameState.is_field_skill("iron-wall") and not GameState.is_field_skill("crystal-wall"))
	assert(not GameState.cast_field_skill("asura", "blessing", "helen").ok and GameState.party.asura.mp == 8)
	GameState.party.asura.hp = 0
	assert(not GameState.cast_field_skill("asura", "blessing", "asura").ok and GameState.party.asura.mp == 8)
	assert(GameState._apply_save_payload(GameState._build_save_payload()))
	assert(GameState.party.asura.mp == 8 and GameState.party.helen.hp > 0)
	assert(GameState._apply_save_payload(before))
	print("FIELD_MAGIC_OK")


func check_dock(panel: Control) -> void:
	var rect := panel.get_global_rect()
	var view := Layout.viewport_size(self)
	assert(rect.position.x < 0 and rect.end.x > view.x and rect.end.y > view.y)


func check_items(menu: Control) -> void:
	var actions: Array[Button] = []
	for button: Button in menu._content_box.find_children("*", "Button", true, false):
		if button.text == "使用":
			actions.append(button)
			check_bounds(button)
			var row := button.get_parent().get_parent().get_parent() as Control
			assert(row.get_global_rect().grow(1).encloses(button.get_global_rect()))
	assert(actions.size() == 2 and actions[0].size == actions[1].size)
	assert(actions[0].size.y >= 44)


func check_equipment_tabs(menu: Control) -> void:
	var old := GameState._build_save_payload().duplicate(true)
	GameState.recruit_hero("asura", 25)
	GameState.equipment_bag.clear()
	for id: String in DataDB.equipment:
		GameState.equipment_bag[id] = 1
	menu._selected_id = "kong"
	menu._select_layer("equipment")
	menu._select_equipment_category("weapon")
	await sample("compact-equipment")
	var heroes := menu.find_child("HeroTabs", true, false) as Control
	var categories := menu.find_child("EquipmentTabs", true, false) as Control
	assert(is_instance_valid(heroes) and is_instance_valid(categories))
	assert(not menu._nav_panel.visible and not menu._quick_save_button.visible)
	check_bounds(button_in(menu, "返回菜单"))
	var frame_rect: Rect2 = menu._frame_panel.get_global_rect()
	var list_rect: Rect2 = menu._workspace.get_global_rect()
	assert(list_rect.size.y >= frame_rect.size.y * 0.60, str(list_rect, frame_rect))
	var last := 0
	var current_id := str(GameState.party.kong.equipment.weapon)
	assert(menu._content_box.get_child(0).get_meta("item_id") == current_id)
	for row in menu._content_box.get_children():
		if row == menu._content_box.get_child(0) or not row.has_meta("item_id"):
			continue  # the current item has its own slot, independent of the bag order
		var id := str(row.get_meta("item_id"))
		assert(id != current_id)
		var number := DataDB.catalog_item_number(id)
		assert(number > last)
		last = number
	assert(last > 0)
	print("PORTRAIT_EQUIPMENT_LIST_RATIO=", list_rect.size.y / frame_rect.size.y)
	var large_size := get_window().size
	get_window().size = Vector2i(412, 915)
	await sample("compact-equipment-412")
	check_bounds(button_in(menu, "返回菜单"))
	assert(menu._workspace.size.y >= 260)
	get_window().size = large_size
	await sample("compact-equipment-restored")
	assert(not menu._workspace.is_ancestor_of(heroes) and not menu._workspace.is_ancestor_of(categories))
	for button: Button in heroes.find_children("*", "Button", true, false):
		check_bounds(button)
		assert(button.size.y >= 44)
	var heroes_before := heroes.get_global_rect()
	var types_before := categories.get_global_rect()
	assert(menu._workspace.get_v_scroll_bar().visible)
	menu._workspace.scroll_vertical = 180
	await sample("compact-equipment-scrolled")
	assert(menu._workspace.scroll_vertical > 0)
	assert(heroes.get_global_rect().is_equal_approx(heroes_before))
	assert(categories.get_global_rect().is_equal_approx(types_before))
	var helen_tab := button_in(heroes, "海伦")
	helen_tab.grab_focus()
	helen_tab.pressed.emit()
	await sample("compact-equipment-helen")
	assert(helen_tab.has_focus() and heroes == menu.find_child("HeroTabs", true, false))
	assert(menu._selected_id == "helen" and menu._equipment_category == "weapon")
	assert(menu._workspace.scroll_vertical == 0)
	click(button_in(menu.find_child("HeroTabs", true, false), "阿修罗"))
	await sample("compact-equipment-asura")
	assert(menu._selected_id == "asura")
	var relic_tab := button_in(categories, "饰品")
	relic_tab.grab_focus()
	relic_tab.pressed.emit()
	await sample("compact-equipment-relics")
	assert(relic_tab.has_focus() and categories == menu.find_child("EquipmentTabs", true, false))
	assert(menu._selected_id == "asura" and menu._equipment_category == "relic")
	var items_tab := button_in(categories, "道具")
	items_tab.grab_focus()
	items_tab.pressed.emit()
	await sample("compact-equipment-items")
	assert(items_tab.has_focus() and categories == menu.find_child("EquipmentTabs", true, false))
	assert(menu._layer == "items")
	assert(not menu._workspace.is_ancestor_of(menu.find_child("EquipmentTabs", true, false)))
	click(button_in(menu, "返回菜单"))
	await sample("compact-menu-return")
	assert(menu._layer == "main" and menu._nav_panel.visible)
	assert(GameState._apply_save_payload(old))


func check_switch(scene: int, event: int, feedback: String) -> void:
	var npc := DataDB.original_npc("npc-s%03d-00" % scene)
	var flag := "original-event-%d" % event
	GameState.enter_room(DataDB.room_for_original_scene(scene), Vector2i(-1, -1), false, scene)
	for action in ["返回", "开启"]:
		var overlay := Services.new()
		add_child(overlay)
		overlay.closed.connect(overlay.queue_free)
		overlay.show_npc(npc)
		await sample("switch-%d" % scene)
		check_bounds(overlay.dialogue.body)
		assert(overlay.dialogue.body.text == "发现一个开关，是否开启？")
		click(button_in(overlay, action))
		await sample("switch-%d-result" % scene)
		assert(bool(GameState.flags.get(flag, false)) == (action == "开启"))
		if action == "开启":
			assert(overlay._feedback.text == feedback, overlay._feedback.text)
			check_bounds(overlay._feedback)
			assert(not overlay._choices[0].visible)
			click(button_in(overlay, "继续"))
			await sample("switch-closed")
		assert(not is_instance_valid(overlay))


func check_balance(root: Control) -> void:
	var labels := root.find_children("GoldBalance", "", true, false)
	assert(labels.size() == 1)
	var amount: Label = labels[0].amount
	check_bounds(amount)
	assert(amount.text == "%d G" % GameState.gold)


func check_paid_dialogue() -> void:
	GameState.enter_room(DataDB.room_for_original_scene(103), Vector2i(-1, -1), false, 103)
	GameState.gold = 20000
	var canvas := Control.new()
	add_child(canvas)
	Layout.apply_design_canvas(canvas, self)
	var overlay := Services.new()
	canvas.add_child(overlay)
	overlay.show_npc(DataDB.original_npc("npc-s103-00"))
	await sample("gold-magic")
	check_balance(overlay)
	assert(overlay._back.has_focus())
	click(overlay._choices[0])
	await sample("gold-spent")
	assert(GameState.gold == 0)
	check_balance(overlay)
	click(overlay._choices[1])
	await sample("gold-insufficient")
	assert(GameState.gold == 0 and overlay._feedback.visible)
	check_balance(overlay)
	click(overlay._back)
	canvas.queue_free()


func check_shop_sales(shop: Control) -> void:
	var gear := "weapon-kong-moon"
	var gear_name := str(DataDB.equipment[gear]["name"])
	var potion_name := str(DataDB.items["potion"]["name"])
	var potion_price := 24 # Original red potion: 60% of 40.
	var gear_price := 9000 # Original sword: 60% of 15000.
	var original_gold := GameState.gold
	var original_inventory := GameState.inventory.duplicate()
	var original_bag := GameState.equipment_bag.duplicate()
	var original_equipment: Dictionary = GameState.party["kong"]["equipment"].duplicate()
	GameState.inventory = {"potion": 4, "wood-key": 2}
	GameState.equipment_bag = {gear: 4}
	GameState.party["kong"]["equipment"]["weapon"] = gear
	var trades := [0]
	shop.purchase_made.connect(func(_message: String) -> void: trades[0] += 1)
	click(shop._mode_button)
	await sample("sell")
	assert(shop._selling)
	shop._sell("item", "wood-key")
	assert(GameState.item_count("wood-key") == 2 and GameState.gold == original_gold)
	click(shop_sale_button(shop, potion_name))
	await sample("sell-quantity")
	assert(shop._quantity_count.text == "1 / 4")
	assert(shop._quantity_total.text == "共获得 %d G" % potion_price)
	for button: Button in shop._quantity_modal.find_children("*", "Button", true, false):
		check_bounds(button)
		assert(button.size.y >= 44.0)
	var expired: Callable = shop._confirm_sale.bind(shop._sale_serial)
	var back := InputEventAction.new()
	back.action = "ui_cancel"
	back.pressed = true
	get_window().push_input(back)
	assert(not shop._quantity_modal.visible and GameState.gold == original_gold)
	assert(GameState.item_count("potion") == 4 and trades[0] == 0)
	await sample("sell-cancelled")
	click(shop_sale_button(shop, potion_name))
	await sample("sell-quantity-again")
	expired.call()
	assert(shop._quantity_modal.visible and trades[0] == 0)
	var right := InputEventAction.new()
	right.action = "ui_right"
	right.pressed = true
	get_window().push_input(right)
	assert(shop._quantity_count.text == "2 / 4")
	click(shop._quantity_all)
	click(shop._quantity_minus)
	assert(shop._quantity_count.text == "3 / 4")
	assert(shop._quantity_total.text == "共获得 %d G" % (3 * potion_price))
	click(shop._quantity_sell)
	assert(not shop._quantity_modal.visible and GameState.item_count("potion") == 1)
	assert(GameState.gold == original_gold + 3 * potion_price and trades[0] == 1)
	await sample("sell-partial")
	check_balance(shop)
	click(shop_sale_button(shop, potion_name))
	assert(not shop._quantity_modal.visible and not GameState.inventory.has("potion"))
	assert(GameState.gold == original_gold + 4 * potion_price and trades[0] == 2)
	await sample("sell-single")
	click(shop_sale_button(shop, gear_name))
	await sample("sell-gear")
	click(shop._quantity_all)
	assert(shop._quantity_count.text == "4 / 4" and shop._quantity_plus.disabled)
	GameState.equipment_bag[gear] = 2 # Goods changed while the quote was open.
	click(shop._quantity_sell)
	assert(GameState.equipment_bag[gear] == 2 and trades[0] == 2)
	await sample("sell-stale-stock")
	click(shop_sale_button(shop, gear_name))
	await sample("sell-gear-again")
	click(shop._quantity_all)
	click(shop._quantity_sell)
	assert(not GameState.equipment_bag.has(gear) and trades[0] == 3)
	assert(GameState.party["kong"]["equipment"]["weapon"] == gear)
	assert(GameState.gold == original_gold + 4 * potion_price + 2 * gear_price)
	assert(shop._feedback.text.contains("×2") and shop._feedback.text.contains("%d G" % (2 * gear_price)))
	await sample("sell-result")
	var before_limit := GameState.gold
	GameState.equipment_bag[gear] = 9223372036854775807
	shop._refresh()
	await sample("sell-huge-stack")
	click(shop_sale_button(shop, gear_name))
	await sample("sell-huge-open")
	click(shop._quantity_all)
	assert(shop._quantity_sell.disabled and shop._quantity_total.text.contains("超出上限"))
	assert(GameState.equipment_bag[gear] == 9223372036854775807 and GameState.gold == before_limit and trades[0] == 3)
	click(shop._quantity_cancel)
	GameState.equipment_bag[gear] = 1
	GameState.gold = 9223372036854775807
	shop._refresh()
	await sample("sell-gold-limit")
	click(shop_sale_button(shop, gear_name))
	assert(GameState.equipment_bag[gear] == 1 and GameState.gold == 9223372036854775807 and trades[0] == 3)
	assert(shop._feedback.text.contains("超出上限"))
	GameState.inventory = original_inventory
	GameState.equipment_bag = original_bag
	GameState.party["kong"]["equipment"] = original_equipment
	GameState.gold = original_gold
	assert(GameState.save_game())



func check_compact_merchant(shop: Control) -> void:
	var old_gold := GameState.gold
	var old_bag := GameState.inventory.duplicate()
	var old_equipment := GameState.equipment_bag.duplicate()
	var old_flags := GameState.flags.duplicate()
	GameState.gold = 1221292
	var fruit := str(DataDB.original_item_target(17)["target_id"])
	var sword := str(DataDB.original_item_target(151)["target_id"])
	GameState.inventory.erase(fruit)
	GameState.inventory["potion"] = 1
	GameState.equipment_bag[sword] = 1
	shop.open_shop("orig-51", "all", "商店精灵", "scene-51-main")
	await sample("compact-shop-before-buy")
	assert(shop.find_child("ShopCategoryTabs", true, false) == null)
	assert(not shop._scroll.is_ancestor_of(shop._mode_tabs))
	for tab: Button in shop._mode_tabs.find_children("*", "Button", true, false):
		assert(tab.size.y >= 44)
		check_bounds(tab)
	var fruit_row := merchant_row(shop, fruit)
	var before_rect: Rect2 = shop._scroll.get_global_rect()
	var before_height := fruit_row.size.y
	click(button_in(fruit_row, "购买"))
	await sample("compact-shop-after-buy")
	assert(GameState.gold == 681292 and GameState.item_count(fruit) == 1)
	check_balance(shop)
	assert(shop._scroll.get_global_rect().is_equal_approx(before_rect))
	assert(is_equal_approx(merchant_row(shop, fruit).size.y, before_height))
	assert(merchant_row(shop, fruit).find_children("*", "Label", true, false).any(
		func(label: Label) -> bool: return "持有 1" in label.text))
	assert("540000 G" in shop._feedback.text)
	await sample("compact-shop-cant-afford")
	var sword_button := button_in(merchant_row(shop, sword), "金币不足")
	shop._scroll.ensure_control_visible(sword_button)
	shop._scroll.scroll_vertical += 6
	await sample("compact-shop-sword")
	assert(sword_button.disabled)
	var prior := GameState.gold
	var owned := int(GameState.equipment_bag.get(sword, 0))
	click(sword_button)
	assert(GameState.gold == prior and int(GameState.equipment_bag.get(sword, 0)) == owned)
	click(button_in(shop._mode_tabs, "卖出"))
	await sample("compact-mixed-sale")
	assert(is_instance_valid(merchant_row(shop, "potion")) and is_instance_valid(merchant_row(shop, sword)))
	var last := 0
	for row in shop._stock_list.get_children():
		var number := DataDB.catalog_item_number(str(row.get_meta("item_id")))
		assert(number > last)
		last = number
	click(button_in(shop, "离开商店"))
	GameState.gold = old_gold
	GameState.inventory = old_bag
	GameState.equipment_bag = old_equipment
	GameState.flags = old_flags
	assert(GameState.save_game())


func merchant_row(shop: Control, item_id: String) -> Control:
	for child: Node in shop._stock_list.get_children():
		if child.get_meta("item_id", "") == item_id:
			return child as Control
	assert(false, "Missing merchant row: " + item_id)
	return null


func shop_sale_button(shop: Control, display_name: String) -> Button:
	for panel in shop._stock_list.get_children():
		for label: Label in panel.find_children("*", "Label", true, false):
			if label.text == display_name:
				return button_in(panel, "卖出")
	assert(false, "Missing sell row: " + display_name)
	return null


func run() -> void:
	var window := get_window()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshots="):
			screenshots = arg.trim_prefix("--screenshots=")
	window.size = Vector2i(2048, 922)
	window.set_meta("test_dpi", 460)
	assert(not Display.supported(window))
	assert(not Layout.is_portrait(self))
	window.set_meta("test_mobile_layout", true)
	Display.apply(window, true)
	window.set_meta("test_safe_fraction", Rect2(0.02, 0.04, 0.96, 0.92))
	window.size = Vector2i(922, 2048)
	await sample("switch-portrait")
	assert(Layout.is_portrait(self))
	GameState.new_game()
	await check_switch(11, 97, "轰．．轰．．．\n断开道路修复")
	await check_switch(15, 11, "轰．．轰．．．")
	await check_paid_dialogue()
	window.remove_meta("test_safe_fraction")
	Display.apply(window, false)
	window.size = Vector2i(2048, 922)
	GameState.new_game()
	GameState.party["simpe"] = GameState.new_hero_state("simpe")
	GameState.active_party.append("simpe")
	GameState.enter_room("gate-hall", Vector2i(13, 8), false, 7)
	var main := preload("res://scenes/main.tscn").instantiate()
	add_child(main)
	# Reproduce control from the real title screen and reload from its file.
	main._show_settings()
	var toggle := main._modal_overlay.find_child("PortraitMode", true, false) as CheckButton
	toggle.set_pressed_no_signal(false)
	await sample("settings-landscape")
	check_settings(main._modal_overlay)
	click(toggle)
	await sample("rotation-pending")
	window.size = Vector2i(922, 2048)
	await sample("settings-rotated")
	check_settings(main._modal_overlay)
	Display.apply(window, false)
	Display.restore(window)
	await sample("title-settings")
	assert(Layout.is_portrait(self))
	check_settings(main._modal_overlay)
	click(button_in(main._modal_overlay, "导入存档"))
	await sample("import")
	var editor := main._modal_overlay.find_child("SaveTransferText", true, false) as TextEdit
	editor.text = "not json"
	click(button_in(main._modal_overlay, "导入存档"))
	window.size = Vector2i(1039, 2309)
	await sample("invalid-import")
	assert(editor.text == "not json")
	click(button_in(main._modal_overlay, "返回"))
	await sample("settings-362")
	check_settings(main._modal_overlay)
	click(button_in(main._modal_overlay, "返回"))
	assert(main._modal_overlay == null)
	await sample("portrait-title")
	var guide := button_in(main.active_overlay, "操作说明")
	assert(guide.get_global_rect().size.y / Layout.design_scale(self) >= 44)
	click(guide)
	await sample("guide")
	click(button_in(main._modal_overlay, "返回"))
	main._show_confirm("确认", "原有存档将被覆盖。", "开始游戏", Callable())
	await sample("confirm")
	check_bounds(button_in(main._modal_overlay, "开始游戏"))
	click(button_in(main._modal_overlay, "取消"))
	window.remove_meta("test_dpi")
	window.size = Vector2i(390, 844)
	main._start_world()
	await sample("dialogue")
	var world: Node = main.world
	var hud: CanvasLayer = world._hud
	hud.close_message(false)
	world._refresh_control_state()
	await sample("exploration")
	var dock := Layout.portrait_dock(hud, hud._root.size)
	var map_rect: Rect2 = hud._map_button.get_rect()
	assert(hud._portrait_panel.visible and world._camera.offset.y > 0)
	var player_y: float = (world.get_canvas_transform() * world._player.position).y
	assert(player_y > 0.0 and player_y < dock.position.y * hud._root.scale.y)
	assert(dock.encloses(map_rect))
	var map_canvas_rect: Rect2 = hud._root.get_global_transform_with_canvas() * map_rect
	var original_pos: Vector2 = world._player.position
	var map_bounds: Vector2 = world._map_frame.points[2]
	world._player.position.y = map_bounds.y - world.tile_size * 0.5
	world._camera.position = world._player.position
	world._camera.reset_smoothing()
	world._camera.force_update_scroll()
	var last_row: float = (world.get_canvas_transform() * world._player.position).y
	assert(last_row < dock.position.y * hud._root.scale.y)
	world._player.position = original_pos
	world._camera.position = original_pos
	world._camera.reset_smoothing()
	assert(hud._stick_base.visible)
	world._unhandled_input(touch(Vector2(22, 124), true))
	assert(world._stick_touch_index == -1)
	var zone: Rect2 = hud.portrait_stick_zone()
	var canvas: Transform2D = hud._root.get_global_transform_with_canvas()
	# The visible idle stick must not swallow a real viewport touch.
	var p: Vector2 = canvas * zone.get_center()
	window.push_input(touch(p, true), true)
	assert(world._stick_touch_index == 0)
	window.push_input(touch(p, false), true)
	assert(world._stick_touch_index == -1)
	# An edge touch still steers from the exact physical contact point.
	p = canvas * (zone.end - Vector2.ONE)
	window.push_input(touch(p, true), true)
	assert(world._stick_touch_index == 0 and world._stick_origin.is_equal_approx(p))
	var drag := InputEventScreenDrag.new()
	drag.position = p + Vector2(80, 0)
	window.push_input(drag, true)
	assert(world._stick_direction == "right")
	assert(zone.grow(0.01).encloses(hud._stick_base.get_rect()))
	assert(Rect2(Vector2.ZERO, hud._stick_base.size).grow(0.01).encloses(hud._stick_thumb.get_rect()))
	# Physical resize/rotation cancels the captured finger.
	window.size = Vector2i(400, 810)
	await sample("short-exploration")
	assert(world._stick_touch_index == -1 and world._stick_direction.is_empty())
	world._unhandled_input(touch(p, false))
	window.size = Vector2i(390, 844)
	await sample("exploration")
	window.set_meta("test_safe_fraction", Rect2(0.025, 0.037, 0.96, 0.91))
	window.size = Vector2i(391, 869)
	await sample("dock-odd")
	check_dock(hud._portrait_panel)
	check_bounds(hud._map_button)
	check_bounds(hud._menu_button)
	assert(hud._map_button.size == hud._menu_button.size)
	world._open_map()
	await sample("map")
	assert(world._overlay_open and not hud._root.visible)
	var map: Control = world._active_overlay
	assert(map._switch.get_global_rect().position.y >= map._map.get_global_rect().end.y)
	click(map._switch)
	assert(map._upper)
	window.size = Vector2i(869, 391)
	await sample("map-landscape")
	assert(map._upper and map._switch.get_global_rect().end.y <= map._map.get_global_rect().position.y)
	window.size = Vector2i(391, 869)
	await sample("map-return")
	assert(map._upper)
	click(button_in(map, "返回"))
	assert(not world._overlay_open)
	window.remove_meta("test_safe_fraction")
	window.size = Vector2i(390, 844)
	await sample("restore")
	hud.show_message("侍女", "知道我的厉害了吧。")
	await sample("short-dialogue")
	var short_height: float = hud.dialogue._panel.size.y
	assert(short_height < hud._root.size.y * 0.22)
	check_bounds(hud._message_close)
	hud.show_message("长对话", "需要换行并允许滚动的内容。".repeat(40))
	await sample("scrolling-dialogue")
	assert(hud.dialogue._panel.size.y > short_height)
	assert(hud.dialogue._scroll.get_v_scroll_bar().visible)
	check_bounds(hud._message_close)
	hud.close_message(false)
	var choices := Services.new()
	world._open_overlay(choices)
	choices.show_npc(DataDB.original_npc("npc-s022-00"))
	await sample("long-choices")
	assert(choices.find_child("GoldBalance", true, false) == null)
	assert(choices._choices.size() >= 4)
	assert(choices._back.get_global_rect().end.y <= Layout.viewport_size(self).y)
	assert(choices._choices[0].position.y < choices._choices[1].position.y)
	world._close_overlay()
	world._open_menu()
	await sample("party-menu")
	assert(world._overlay_open and world._active_overlay._menu_columns.vertical)
	window.set_meta("test_dpi", 460)
	window.size = Vector2i(922, 2048)
	GameState.inventory = {"golden-potion": 1, "potion": 2}
	world._active_overlay._select_layer("items")
	await sample("items")
	var menu: Control = world._active_overlay
	check_items(menu)
	assert(str(menu._content_box.get_child(0).get_meta("item_id")) == "potion")
	assert(menu._content_box.find_child("CatalogNumber", true, false).text == "#006")
	window.size = Vector2i(1280, 720)
	await sample("items-landscape")
	check_items(menu)
	window.size = Vector2i(922, 2048)
	await sample("items-rotated")
	click(button_in(menu, "使用"))
	assert(menu._layer == "item_target")
	await sample("target")
	check_bounds(button_in(menu, "返回道具栏"))
	var use := button_in(menu, "使用")
	menu._workspace.ensure_control_visible(use)
	menu._workspace.scroll_vertical += 6
	await sample("target-scroll")
	GameState.party["kong"]["hp"] = 1
	click(use)
	assert(GameState.item_count("potion") == 1)
	await sample("consumed")
	await check_field_magic(menu)
	await check_equipment_tabs(menu)
	menu._select_layer("system")
	await sample("party-settings")
	assert(world._active_overlay.find_child("PortraitMode", true, false) != null)
	for caption in ["竖屏掌机模式", "导入存档", "导出存档（并复制）"]:
		var action := button_in(menu, caption)
		menu._workspace.ensure_control_visible(action)
		# Scroll past the fractional device-pixel edge, as a swipe would.
		menu._workspace.scroll_vertical += 6
		await sample("scroll-" + caption)
		check_bounds(action)
	click(button_in(menu, "返回菜单"))
	await sample("party-settings-return")
	click(button_in(menu, "地图"))
	await sample("menu-map")
	map = world._active_overlay
	click(map._switch)
	assert(map._upper)
	click(button_in(map, "返回"))
	assert(not world._overlay_open)
	var shop := preload("res://scripts/exploration/shop_overlay.gd").new()
	world._open_overlay(shop)
	shop.open_shop("orig-50", "all", "", "scene-50-potions")
	await sample("shop")
	check_bounds(shop._stock_list.find_children("*", "Button", true, false)[0])
	await check_shop_sales(shop)
	await check_compact_merchant(shop)
	var prayer := preload("res://scripts/exploration/prayer_overlay.gd").new()
	world._open_overlay(prayer)
	prayer.open_prayer("orig-51")
	await sample("prayer")
	check_balance(prayer)
	prayer.open_prayer("orig-39")
	assert(not prayer._balance.visible)
	check_bounds(button_in(prayer, "保存"))
	click(button_in(prayer, "离开"))
	window.remove_meta("test_dpi")
	window.size = Vector2i(390, 844)
	await sample("prebattle")
	main._start_battle("prologue-hall-mobs", {"room_id": "gate-hall"})
	var battle: Control = main.battle_scene
	for i in range(320):
		await get_tree().process_frame
		if battle._waiting_for_command:
			break
	await sample("battle")
	assert(battle.enemies.size() == 3 and battle.allies.size() == 3)
	assert(battle._waiting_for_command)
	battle._auto_button.pressed.emit()
	assert(battle.auto_speed_mode == 1)
	battle._auto_button.pressed.emit()
	assert(battle.auto_speed_mode == 2)
	battle._auto_button.pressed.emit()
	assert(battle.auto_speed_mode == 0)
	var scale: float = battle._ui_scale
	var battle_dock := Layout.portrait_dock(battle, battle.size / scale)
	var slot := Layout.portrait_action_slot(battle_dock)
	assert(battle._auto_button.position.is_equal_approx(slot.position * scale))
	assert(battle._auto_button.get_global_rect().is_equal_approx(map_canvas_rect))
	assert(battle._ui._portrait_panel.visible)
	check_dock(battle._ui._portrait_panel)
	assert(battle._command_box.find_children("*", "GridContainer", true, false).size() == 1)
	window.set_meta("test_dpi", 460)
	window.size = Vector2i(922, 2048)
	await sample("battle-narrow")
	check_fighter_bounds(battle)
	battle._on_skills_pressed()
	await sample("skills-narrow")
	check_bounds(button_in(battle._command_box, "施放"))
	click(button_in(battle._command_box, "返回"))
	battle._on_items_pressed()
	await sample("items-narrow")
	click(button_in(battle._command_box, "使用"))
	await sample("item-target-narrow")
	assert(battle._command_mode == "item_target")
	check_bounds(button_in(battle._command_box, "使用"))
	click(button_in(battle._command_box, "返回"))
	await sample("items-return")
	click(button_in(battle._command_box, "返回"))
	battle._on_attack_pressed()
	await sample("battle-target")
	check_fighter_bounds(battle)
	assert(battle._command_mode == "target")
	for action: Button in battle._command_box.find_children("*", "Button", true, false):
		check_bounds(action)
	Display.apply(window, false)
	window.size = Vector2i(1000, 680)
	await sample("battle-landscape")
	check_fighter_bounds(battle)
	assert(not battle._ui._portrait_panel.visible)
	main.queue_free()
	await get_tree().process_frame
	await check_fighter_layouts()
	await check_results()
	print("PORTRAIT_LAYOUT_OK")
	get_tree().quit()


func check_fighter_layouts() -> void:
	var window := get_window()
	var trio := [{"id": "kong", "level": 8}, {"id": "helen", "level": 8}, {"id": "asura", "level": 25}]
	for composition in [Vector2i(3, 3), Vector2i(3, 1), Vector2i(6, 3)]:
		var battle := preload("res://scenes/battle.tscn").instantiate()
		var party := trio.duplicate()
		if composition.x == 6:
			party.append_array(["william", "simpe", "barbara"])
		var encounter := "gate-gargoyle" if composition.y == 1 else "prologue-hall-mobs"
		battle.setup(encounter, {"apply_rewards": false, "party_override": party})
		add_child(battle)
		battle.finished = true  # Hold the stage while exercising the real layout and resize callbacks.
		assert(battle.allies.size() == party.size() and battle.enemies.size() == composition.y)
		var asura: Control = battle.allies[2].view
		assert(asura.character_id == "asura" and asura.level == 25)
		asura.set_active(true)
		battle.enemies[0].view.set_targetable(true)
		battle.enemies[0].view.set_targeted(true)
		for resolution in [Vector2i(922, 2048), Vector2i(320, 560), Vector2i(640, 360), Vector2i(1280, 720)]:
			Display.apply(window, resolution.x < resolution.y)
			window.size = resolution
			battle._refresh_ui()
			asura.update_status(300, 300, 230, 230)
			battle.allies[0].view.update_status(12345, 12345, 20, 30)
			await sample("party-%s-%s" % [composition, resolution.x])
			assert(asura._plate_value.text == "300/300")
			check_fighter_bounds(battle)
			asura.update_status(0, 12345, 0, 230, {"iron_wall": 2, "burn": 2, "chill": 1}, false)
			battle.enemies[0].view.update_status(1, 150, 0, 0, {"shield": 2, "chill": 2})
			await sample("party-status-%s-%s" % [composition, resolution.x])
			check_fighter_bounds(battle)
		battle.queue_free()
		await get_tree().process_frame


func check_fighter_bounds(battle: Control) -> void:
	var slots: Array[Rect2] = []
	var header: Rect2 = battle._encounter_panel.get_global_rect()
	var turns: Rect2 = battle._turn_panel.get_global_rect()
	assert(not header.intersects(turns))
	for chip in battle._turn_row.get_children():
		if chip.visible:
			check_bounds(chip)
			assert(turns.grow(1).encloses(chip.get_global_rect()))
	for unit in battle._all_units():
		var view: Control = unit.view
		var slot := view.get_global_rect()
		assert(view._plate_hp.is_visible_in_tree())
		var plate: Rect2 = view._plate.get_global_rect()
		assert(slot.grow(1).encloses(plate), str(view.display_name, " plate ", plate, " outside ", slot))
		for other in slots:
			assert(not other.intersects(slot.grow(-1)), str(slot, " overlaps ", other))
		slots.append(slot)
		if battle._ui._portrait_panel.visible:
			assert(plate.end.y <= battle._ui._portrait_panel.get_global_rect().position.y)
		else:
			assert(not plate.intersects(battle._command_panel.get_global_rect()))
		assert(view._plate_mp.visible == (view.kind == "ally" and int(unit.max_mp) > 0))
		for bar: ProgressBar in [view._plate_hp, view._plate_mp]:
			if bar == view._plate_mp and not bar.visible:
				continue
			check_bounds(bar)
			assert(plate.grow(1).encloses(bar.get_global_rect()))
		if view.kind == "ally":
			var label: Label = view._plate_value
			var font := label.get_theme_font("font")
			assert(font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x <= label.size.x)


func check_results() -> void:
	var window := get_window()
	Display.apply(window, true)
	window.set_meta("test_safe_fraction", Rect2(0.02, 0.04, 0.96, 0.92))
	window.set_meta("test_dpi", 460)
	window.size = Vector2i(923, 2049)
	for kind in ["victory", "defeat", "fled", "scripted_defeat", "rewards"]:
		var battle := preload("res://scenes/battle.tscn").instantiate()
		battle.setup("gate-patrol", {"apply_rewards": false})
		add_child(battle)
		battle._finish_combat(kind)
		var levels := []
		if kind == "rewards":
			for i in range(8):
				levels.append({"hero": "kong", "level": i + 2, "learned_skills": ["治疗术"]})
		battle.result_data = {"rewards": {"xp": 8, "gold": 18, "levels": levels}}
		battle._present_result("victory" if kind == "rewards" else kind)
		await sample("result-" + kind)
		var dock := Layout.portrait_dock(battle, battle.size)
		assert(dock.encloses(battle._result_panel.get_global_rect()))
		assert(not battle._auto_button.visible and not battle._command_panel.visible and not battle._log_panel.visible)
		assert(battle._result_body.size.y > 0)
		check_bounds(battle._result_continue)
		assert(battle._result_continue.get_global_rect().size.y / Layout.design_scale(battle) >= 43.99)
		if kind == "victory":
			assert(battle._result_panel.size.y < dock.size.y * 0.90)
			assert(not battle._result_body.get_v_scroll_bar().visible)
			window.size = Vector2i(1280, 720)
			await sample("result-landscape")
			check_bounds(battle._result_continue)
			assert(not battle._auto_button.visible and battle._log_panel.visible)
			window.size = Vector2i(923, 2049)
			await sample("result-portrait-again")
			assert(dock.encloses(battle._result_panel.get_global_rect()))
			assert(not battle._log_panel.visible)
		if kind == "rewards":
			assert(battle._result_body.get_v_scroll_bar().visible)
			battle._result_body.scroll_to_line(10)
			await sample("result-long-scroll")
			assert(battle._result_body.get_v_scroll_bar().value > 0)
			check_bounds(battle._result_continue)
		click(battle._result_continue)
		assert(battle.result_emitted)
		battle.queue_free()
		await get_tree().process_frame
