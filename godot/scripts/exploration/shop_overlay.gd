extends Control

signal closed
signal purchase_made(message: String)

const GoldBalance = preload("res://scripts/exploration/gold_balance.gd")
const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const EquipmentText := preload("res://scripts/exploration/equipment_text.gd")
const OriginalNumbers := preload("res://scripts/core/original_numbers.gd")
const MAX_GOLD := 9223372036854775807

var _balance: GoldBalance
var _title_label: Label
var _stock_list: VBoxContainer
var _feedback: Label
var _room_id := ""
var _shop_mode := "all"
var _shop_ref := ""
var _scene_id := -1
var _selling := false
var _category := "items"
var _mode_button: Button
var _mode_tabs: VBoxContainer
var _category_tabs: VBoxContainer
var _scroll: ScrollContainer
var _shop_panel: Control
var _quantity_modal: Control
var _quantity_title: Label
var _quantity_count: Label
var _quantity_total: Label
var _quantity_minus: Button
var _quantity_plus: Button
var _quantity_all: Button
var _quantity_cancel: Button
var _quantity_sell: Button
var _quantity_confirm: Callable
var _sale_focus: Control
var _sale_offer: Dictionary = {}
var _sale_quantity := 1
var _sale_serial := 0
var _view_serial := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_interface()


func open_shop(room_id: String = "", shop_mode: String = "all", title_text: String = "", shop_ref: String = "") -> void:
	_clear_sale_offer(false)
	_room_id = room_id
	if _room_id.is_empty():
		_room_id = GameState.current_room
	_scene_id = DataDB.shop_scene_for_room(_room_id)
	_shop_ref = shop_ref
	_selling = false
	_shop_mode = shop_mode if not shop_mode.is_empty() else "all"
	_category = _default_category(_purchase_rows())
	if _title_label != null:
		if not title_text.is_empty():
			_title_label.text = title_text
		elif _shop_mode == "items":
			_title_label.text = "道具商店"
		elif _shop_mode == "equipment":
			_title_label.text = "装备商店"
		else:
			_title_label.text = "商店"
	visible = true
	_feedback.text = ""
	_refresh(false)
	move_to_front()


func close_shop() -> void:
	if not visible:
		return
	_clear_sale_offer(false)
	visible = false
	closed.emit()


func _build_interface() -> void:
	var content := UIStyle.add_centered_panel(self, Vector2(960, 672), 5)
	_shop_panel = content.get_parent() as Control

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	content.add_child(header)
	header.add_child(UIStyle.make_icon("store", 19, UIStyle.GOLD))
	_title_label = UIStyle.make_heading("商店", 23, UIStyle.TEXT)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_title_label)
	_balance = GoldBalance.new()
	header.add_child(_balance)
	_balance.amount.add_theme_font_size_override("font_size", 15)
	_balance.amount.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_balance.amount.custom_minimum_size.x = 94

	_mode_tabs = VBoxContainer.new()
	_mode_tabs.name = "ShopModeTabs"
	content.add_child(_mode_tabs)
	_category_tabs = VBoxContainer.new()
	_category_tabs.name = "ShopCategoryTabs"
	content.add_child(_category_tabs)
	content.add_child(UIStyle.indigo_rule())

	var scroll := ScrollContainer.new()
	scroll.name = "ShopListScroll"
	_scroll = scroll
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.clip_contents = true
	UIStyle.apply_scroll_theme(scroll)
	UIStyle.enable_touch_scroll(scroll)
	content.add_child(scroll)
	_stock_list = VBoxContainer.new()
	_stock_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stock_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_stock_list)

	_feedback = UIStyle.add_inventory_footer(content, "离开商店", close_shop)
	_build_quantity_modal()


func _set_mode(mode: String) -> void:
	if not _sale_offer.is_empty() or (mode == "sell") == _selling:
		return
	_selling = mode == "sell"
	var rows := _sell_rows() if _selling else _purchase_rows()
	if not rows.any(func(row: Dictionary) -> bool: return _row_category(row) == _category):
		_category = _default_category(rows)
	_feedback.text = ""
	_refresh(false)


func _set_category(category: String) -> void:
	if not _sale_offer.is_empty() or category == _category or category not in ["weapon", "armor", "relic", "items"]:
		return
	_category = category
	_feedback.text = ""
	_refresh(false)


func _purchase_rows() -> Array:
	var stock := _shop_stock()
	var result: Array = []
	if _shop_mode != "equipment":
		result.append_array(stock.get("item_entries", []))
	if _shop_mode != "items":
		result.append_array(stock.get("equipment_entries", []))
	return result


func _sell_rows() -> Array:
	var rows: Array = []
	for kind in ["item", "equipment"]:
		var bag := GameState.equipment_bag if kind == "equipment" else GameState.inventory
		for raw_id in bag:
			var offer := _inventory_offer(kind, str(raw_id))
			if not offer.is_empty():
				rows.append(offer)
	return rows


func _row_category(row: Dictionary) -> String:
	var kind := str(row.get("kind", "item"))
	var catalog := DataDB.equipment if kind == "equipment" else DataDB.items
	return UIStyle.inventory_category(kind, catalog.get(str(row.get("target_id", row.get("id", ""))), {}))


func _default_category(rows: Array) -> String:
	for category in ["items", "weapon", "armor", "relic"]:
		if rows.any(func(row: Dictionary) -> bool: return _row_category(row) == category):
			return category
	return "items"


func _refresh(preserve_scroll := true) -> void:
	# Retire stale row callbacks, but do not move the list after a trade.
	var scroll_position := _scroll.scroll_vertical if preserve_scroll else 0
	_view_serial += 1
	_balance.refresh()
	_balance.amount.tooltip_text = _balance.amount.text
	_rebuild_tabs()
	UIStyle.clear_children(_stock_list)
	var rows := _sell_rows() if _selling else _purchase_rows()
	for row in rows:
		if _row_category(row) != _category:
			continue
		if _selling:
			_add_sale_row(row)
		else:
			_add_purchase_row(row)
	if _stock_list.get_child_count() == 0:
		_stock_list.add_child(UIStyle.make_label("没有可卖的此类物品。" if _selling else "本店暂无此类商品。", 15, UIStyle.TEXT_MUTED))
	_scroll.scroll_vertical = scroll_position
	_restore_scroll.call_deferred(_view_serial, scroll_position)


func _restore_scroll(serial: int, scroll_position: int) -> void:
	await get_tree().process_frame
	if is_inside_tree() and visible and _view_serial == serial:
		_scroll.scroll_vertical = scroll_position


func _rebuild_tabs() -> void:
	var selected_mode := "sell" if _selling else "buy"
	if _mode_tabs.get_child_count() == 0:
		var entries := [{"id": "buy", "label": "购买"}, {"id": "sell", "label": "卖出"}]
		_mode_tabs.add_child(UIStyle.inventory_tabs(entries, selected_mode, _set_mode))
	if _category_tabs.get_child_count() == 0:
		_category_tabs.add_child(UIStyle.inventory_tabs(UIStyle.inventory_categories(), _category, _set_category))
	var mode_bar := _mode_tabs.get_child(0) as HBoxContainer
	_mode_button = mode_bar.get_child(0 if _selling else 1) as Button
	UIStyle.select_inventory_tab(mode_bar, selected_mode)
	UIStyle.select_inventory_tab(_category_tabs.get_child(0) as HBoxContainer, _category)


func _description(kind: String, definition: Dictionary) -> String:
	return EquipmentText.describe(definition) if kind == "equipment" else str(definition.get("description", ""))


func _add_purchase_row(entry: Dictionary) -> void:
	var id := str(entry["target_id"])
	var kind := str(entry["kind"])
	var catalog := DataDB.equipment if kind == "equipment" else DataDB.items
	var definition: Dictionary = catalog.get(id, {})
	if definition.is_empty():
		return
	var bag := GameState.equipment_bag if kind == "equipment" else GameState.inventory
	var price := int(entry["price"])
	var remaining := _remaining(entry)
	var sold_out := _sold_out(entry)
	var caption := "售罄" if sold_out else ("金币不足" if price > GameState.gold else "购买")
	var owned := maxi(0, int(bag.get(id, 0)))
	var worn := 0
	if kind == "equipment":
		var slot := str(definition.get("slot", ""))
		for hero_id in GameState.party:
			var hero: Dictionary = GameState.party[hero_id]
			if str(hero.get("equipment", {}).get(slot, "")) == id:
				worn += 1
	var stock_detail := "持有 %d" % (owned + mini(worn, MAX_GOLD - owned))
	if worn > 0:
		stock_detail += " · 已装备 %d" % worn
	if remaining >= 0 or sold_out:
		stock_detail += " · 库存 %d" % maxi(remaining, 0)
	var description := _description(kind, definition)
	if not description.is_empty():
		description += "\n"
	_add_stock_row(id, str(definition.get("name", id)), description + stock_detail, price,
		_buy.bind(kind, id, _view_serial), caption, sold_out or price > GameState.gold)


func _add_sale_row(offer: Dictionary) -> void:
	var id := str(offer["id"])
	var kind := str(offer["kind"])
	var catalog := DataDB.equipment if kind == "equipment" else DataDB.items
	var description := _description(kind, catalog.get(id, {}))
	if not description.is_empty():
		description += "\n"
	_add_stock_row(id, offer["name"], "%s可卖 %d" % [description, offer["count"]], offer["price"],
		_sell.bind(kind, id, _view_serial), "卖出", false, true)


func _add_stock_row(icon_id: String, title_value: String, description: String, price: int, trade: Callable, caption: String = "购买", disabled: bool = false, unit_price: bool = false) -> void:
	var button := UIStyle.inventory_action(caption, 76)
	button.disabled = disabled
	button.pressed.connect(trade)
	var row := UIStyle.inventory_row(icon_id, title_value, description,
		("%d G / 件" if unit_price else "%d G") % maxi(price, 0), button)
	row.set_meta("item_id", icon_id)
	_stock_list.add_child(row)


func _entry(kind: String, id: String) -> Dictionary:
	var key := "equipment_entries" if kind == "equipment" else "item_entries"
	for row in _shop_stock().get(key, []):
		if str(row.get("target_id", "")) == id:
			return row
	return {}


func _limit_key(entry: Dictionary) -> String:
	return GameState.shop_purchase_key(str(entry.get("shop_ref", "")), int(entry.get("original_item_id", 0)))


func _remaining(entry: Dictionary) -> int:
	var limit := int(entry.get("limit", 0))
	return limit - int(GameState.flags.get(_limit_key(entry), 0)) if limit > 0 else -1


func _sold_out(entry: Dictionary) -> bool:
	return int(entry.get("limit", 0)) > 0 and _remaining(entry) <= 0


func _buy_item(item_id: String) -> void:
	_buy("item", item_id)


func _buy_equipment(equipment_id: String) -> void:
	_buy("equipment", equipment_id)


func _can_trade(selling: bool, view_serial: int) -> bool:
	return visible and _selling == selling and _sale_offer.is_empty() \
		and (view_serial == -1 or view_serial == _view_serial) \
		and DataDB.shop_scene_for_room(_room_id) == _scene_id


func _buy(kind: String, id: String, view_serial: int = -1) -> void:
	if not _can_trade(false, view_serial):
		return
	var entry := _entry(kind, id)
	if entry.is_empty():
		return
	if _sold_out(entry):
		_set_feedback("该店的限购商品已售罄。", false)
		return
	var price := int(entry.get("price", -1))
	if price < 0:
		return
	if GameState.gold < price:
		_set_feedback("金币不足，还差 %d G。" % (price - GameState.gold), false)
		return
	var bag := GameState.equipment_bag if kind == "equipment" else GameState.inventory
	GameState.gold -= price
	bag[id] = int(bag.get(id, 0)) + 1
	if int(entry.get("limit", 0)) > 0:
		var flag := _limit_key(entry)
		GameState.flags[flag] = int(GameState.flags.get(flag, 0)) + 1
	var catalog := DataDB.equipment if kind == "equipment" else DataDB.items
	_commit_trade("购买了 %s，花费 %d G。" % [str(catalog.get(id, {}).get("name", id)), price])


func _sell_price(definition: Dictionary) -> int:
	if DataDB.is_key_item(definition):
		return 0
	return OriginalNumbers.percent_of(int(definition.get("price", 0)), 60)


func _sell_offer(kind: String, id: String, view_serial: int = -1) -> Dictionary:
	if not _can_trade(true, view_serial) or _shop_stock().is_empty():
		return {}
	return _inventory_offer(kind, id)


func _inventory_offer(kind: String, id: String) -> Dictionary:
	if kind not in ["item", "equipment"]:
		return {}
	# Equipped copies live on characters, not in equipment_bag.
	var bag := GameState.equipment_bag if kind == "equipment" else GameState.inventory
	var catalog := DataDB.equipment if kind == "equipment" else DataDB.items
	var definition: Dictionary = catalog.get(id, {})
	var count := int(bag.get(id, 0))
	var price := _sell_price(definition)
	if count <= 0 or price <= 0:
		return {}
	return {"kind": kind, "id": id, "count": count, "price": price, "name": str(definition.get("name", id))}


func _sell(kind: String, id: String, view_serial: int = -1) -> void:
	var offer := _sell_offer(kind, id, view_serial)
	if offer.is_empty():
		return
	if int(offer["count"]) == 1:
		_complete_sale(offer, 1)
	else:
		_open_quantity(offer)


func _open_quantity(offer: Dictionary) -> void:
	_sale_offer = offer
	_sale_serial += 1
	_sale_quantity = 1
	_sale_focus = get_viewport().gui_get_focus_owner()
	_quantity_confirm = _confirm_sale.bind(_sale_serial)
	_quantity_sell.pressed.connect(_quantity_confirm)
	_quantity_title.text = "卖出 %s" % offer["name"]
	_update_quantity()
	_quantity_modal.show()
	_shop_panel.hide()
	_quantity_cancel.grab_focus()


func _clear_sale_offer(restore_focus: bool) -> void:
	if _sale_offer.is_empty():
		return
	_sale_offer = {}
	_sale_serial += 1
	_quantity_sell.pressed.disconnect(_quantity_confirm)
	_quantity_confirm = Callable()
	_quantity_modal.hide()
	_shop_panel.show()
	if restore_focus and is_instance_valid(_sale_focus) and _sale_focus.is_visible_in_tree():
		_sale_focus.grab_focus()
	_sale_focus = null


func _confirm_sale(sale_serial: int) -> void:
	if _sale_offer.is_empty() or sale_serial != _sale_serial:
		return
	var offer := _sale_offer
	var quantity := _sale_quantity
	_clear_sale_offer(false)
	_complete_sale(offer, quantity)
	(_mode_tabs.get_child(0).get_child(1) as Button).grab_focus()


func _complete_sale(offer: Dictionary, quantity: int) -> void:
	var kind: String = offer["kind"]
	var id: String = offer["id"]
	var current := _sell_offer(kind, id)
	if current.is_empty() or quantity < 1 or quantity > int(current["count"]) or current["price"] != offer["price"]:
		_set_feedback("持有数量或价格已变化，请重新选择。", false)
		_refresh()
		return
	var total := _sale_proceeds(int(current["price"]), quantity)
	if total < 0:
		_set_feedback("卖出后金币将超出上限，请减少数量。", false)
		return
	var bag := GameState.equipment_bag if kind == "equipment" else GameState.inventory
	var remaining := int(current["count"]) - quantity
	if remaining == 0:
		bag.erase(id)
	else:
		bag[id] = remaining
	GameState.gold += total
	_commit_trade("卖出了 %s ×%d，获得 %d G。" % [current["name"], quantity, total])


func _sale_proceeds(price: int, quantity: int) -> int:
	if price <= 0 or quantity <= 0:
		return -1
	# Check the exact integer bound before multiplying, not after wraparound.
	@warning_ignore("integer_division")
	var max_quantity := MAX_GOLD / price
	if quantity > max_quantity:
		return -1
	var total := price * quantity
	return total if GameState.gold <= MAX_GOLD - total else -1


func _build_quantity_modal() -> void:
	_quantity_modal = Control.new()
	_quantity_modal.name = "SaleQuantity"
	_quantity_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_quantity_modal)
	_quantity_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var content := UIStyle.add_centered_panel(_quantity_modal, Vector2(470, 310), 10, 0.0)
	_quantity_title = UIStyle.make_heading("卖出", 24, UIStyle.TEXT)
	_quantity_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_quantity_title)
	var stepper := HBoxContainer.new()
	stepper.add_theme_constant_override("separation", 8)
	content.add_child(stepper)
	_quantity_minus = UIStyle.row_action("−", 44, UIStyle.PRIMARY_ACTION_FONT)
	_quantity_minus.pressed.connect(_change_quantity.bind(-1))
	stepper.add_child(_quantity_minus)
	_quantity_count = UIStyle.make_label("", 20, UIStyle.TEXT)
	_quantity_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_quantity_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_quantity_count.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_quantity_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stepper.add_child(_quantity_count)
	_quantity_plus = UIStyle.row_action("+", 44, UIStyle.PRIMARY_ACTION_FONT)
	_quantity_plus.pressed.connect(_change_quantity.bind(1))
	stepper.add_child(_quantity_plus)
	_quantity_all = UIStyle.row_action("全部", 68, UIStyle.PRIMARY_ACTION_FONT)
	_quantity_all.pressed.connect(func() -> void:
		_set_quantity(int(_sale_offer.get("count", 0)))
	)
	stepper.add_child(_quantity_all)
	_quantity_total = UIStyle.make_label("", 19, UIStyle.GOLD)
	_quantity_total.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_quantity_total)
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 10)
	content.add_child(actions)
	_quantity_cancel = UIStyle.row_action("取消", 76, UIStyle.PRIMARY_ACTION_FONT)
	_quantity_cancel.pressed.connect(_clear_sale_offer.bind(true))
	actions.add_child(_quantity_cancel)
	_quantity_sell = UIStyle.row_action("确认卖出", 116, UIStyle.PRIMARY_ACTION_FONT)
	actions.add_child(_quantity_sell)
	_quantity_modal.hide()


func _change_quantity(delta: int) -> void:
	if not _sale_offer.is_empty() and ((delta < 0 and _sale_quantity > 1) or (delta > 0 and _sale_quantity < int(_sale_offer["count"]))):
		_set_quantity(_sale_quantity + delta)


func _set_quantity(value: int) -> void:
	if _sale_offer.is_empty():
		return
	_sale_quantity = clampi(value, 1, int(_sale_offer["count"]))
	_update_quantity()


func _update_quantity() -> void:
	var count := int(_sale_offer["count"])
	_quantity_count.text = "%d / %d" % [_sale_quantity, count]
	_quantity_count.tooltip_text = _quantity_count.text
	var total := _sale_proceeds(int(_sale_offer["price"]), _sale_quantity)
	_quantity_total.text = "共获得 %d G" % total if total >= 0 else "卖出后金币将超出上限。"
	_quantity_sell.disabled = total < 0
	_quantity_minus.disabled = _sale_quantity == 1
	_quantity_plus.disabled = _sale_quantity == count
	_quantity_all.disabled = _sale_quantity == count


func _input(event: InputEvent) -> void:
	if not visible or _sale_offer.is_empty():
		return
	if event.is_action_pressed("ui_cancel"):
		_clear_sale_offer(true)
	elif event.is_action_pressed("ui_left", true):
		_change_quantity(-1)
	elif event.is_action_pressed("ui_right", true):
		_change_quantity(1)
	else:
		return
	get_viewport().set_input_as_handled()

func _commit_trade(message: String) -> void:
	GameState.state_changed.emit()
	var saved := GameState.save_game()
	if not saved:
		message += "进度未保存。"
	_refresh()
	_set_feedback(message, saved)
	purchase_made.emit(message)


func _set_feedback(message: String, success: bool) -> void:
	_feedback.text = message
	_feedback.tooltip_text = message
	_feedback.add_theme_color_override(
		"font_color",
		UIStyle.SAGE if success else UIStyle.BLOOD_SOFT
	)


func _shop_stock() -> Dictionary:
	return DataDB.shop_stock_for_room(_room_id, _scene_id, _shop_ref)
