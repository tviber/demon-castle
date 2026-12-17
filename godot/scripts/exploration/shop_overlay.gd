extends Control

signal closed
signal purchase_made(message: String)

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const UILayout = preload("res://scripts/core/ui_layout.gd")
const EquipmentText := preload("res://scripts/exploration/equipment_text.gd")
const MAX_GOLD := 9223372036854775807

var _gold_label: Label
var _title_label: Label
var _stock_list: VBoxContainer
var _feedback: Label
var _room_id := ""
var _shop_mode := "all"
var _shop_ref := ""
var _scene_id := -1
var _selling := false
var _mode_button: Button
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
	_refresh()
	move_to_front()


func close_shop() -> void:
	if not visible:
		return
	_clear_sale_offer(false)
	visible = false
	closed.emit()


func _build_interface() -> void:
	var content := UIStyle.add_centered_panel(self, Vector2(960, 672), 7)
	_shop_panel = content.get_parent() as Control

	var header := HFlowContainer.new()
	content.add_child(header)
	header.add_child(UIStyle.make_icon("store", 24, UIStyle.GOLD))
	_title_label = UIStyle.make_heading("商店", 32, UIStyle.TEXT)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_label)
	var gold_row := HBoxContainer.new()
	gold_row.add_theme_constant_override("separation", 5)
	header.add_child(gold_row)
	_mode_button = UIStyle.action("", UIStyle.PRIMARY_ACTION_FONT)
	_mode_button.custom_minimum_size = Vector2(64, 44)
	_mode_button.pressed.connect(func() -> void:
		if not _sale_offer.is_empty():
			return
		_selling = not _selling
		_feedback.text = ""
		_refresh()
	)
	header.add_child(_mode_button)
	gold_row.add_child(UIStyle.make_icon("coins", 20, UIStyle.GOLD))
	_gold_label = UIStyle.make_label("0 G", 18, UIStyle.GOLD)
	gold_row.add_child(_gold_label)

	content.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	_scroll = scroll
	var scroll_wrap := Control.new()
	scroll_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(scroll_wrap)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.clip_contents = true
	UIStyle.apply_scroll_theme(scroll)
	UIStyle.enable_touch_scroll(scroll)
	scroll_wrap.add_child(scroll)
	scroll_wrap.add_child(UIStyle.make_scroll_fade())
	_stock_list = VBoxContainer.new()
	_stock_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stock_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_stock_list)

	_feedback = UIStyle.add_service_footer(content, "离开商店", close_shop)
	_build_quantity_modal()


func _refresh() -> void:
	# Retire every callback from the previous rows, including after a trade.
	_view_serial += 1
	_gold_label.text = "%d G" % maxi(GameState.gold, 0)
	UIStyle.clear_children(_stock_list)
	_mode_button.text = "购买" if _selling else "卖出"
	if _selling:
		_refresh_sell_rows()
		return
	var stock := _shop_stock()
	var item_rows: Array = [] if _shop_mode == "equipment" else stock.get("item_entries", [])
	var equipment_rows: Array = [] if _shop_mode == "items" else stock.get("equipment_entries", [])
	if item_rows.is_empty() and equipment_rows.is_empty():
		_stock_list.add_child(UIStyle.make_label("货架暂时空了。", 18, UIStyle.TEXT_MUTED))
		return
	if not item_rows.is_empty():
		_stock_list.add_child(UIStyle.make_label("道具", 16, UIStyle.SAGE))
	for entry in item_rows:
		_add_purchase_row(entry)
	if not equipment_rows.is_empty():
		_stock_list.add_child(UIStyle.make_label("装备", 16, UIStyle.STEEL))
	for entry in equipment_rows:
		_add_purchase_row(entry)
	var scroll_safe := Control.new()
	scroll_safe.custom_minimum_size = Vector2(0.0, 8.0)
	_stock_list.add_child(scroll_safe)


func _add_purchase_row(entry: Dictionary) -> void:
	var id := str(entry["target_id"])
	var kind := str(entry["kind"])
	var catalog := DataDB.equipment if kind == "equipment" else DataDB.items
	var definition: Dictionary = catalog.get(id, {})
	if definition.is_empty():
		return
	var description := EquipmentText.describe(definition) if kind == "equipment" else str(definition.get("description", ""))
	_add_stock_row(
		id, str(definition.get("name", id)), description, int(entry["price"]),
		_buy.bind(kind, id, _view_serial), _stock_button(entry), _sold_out(entry)
	)


func _add_stock_row(icon_id: String, title_value: String, description: String, price: int, buy_action: Callable, caption: String = "购买", disabled: bool = false, unit_price: bool = false) -> void:
	var row_panel := PanelContainer.new()
	row_panel.custom_minimum_size = Vector2(0, 50)
	var row_style := UIStyle.row_style(
		false,
		UIStyle.ROW_SOFT,
		14
	)
	row_style.content_margin_top = 4.0
	row_style.content_margin_bottom = 4.0
	row_panel.add_theme_stylebox_override("panel", row_style)
	_stock_list.add_child(row_panel)
	var row := UILayout.adaptive_row(self, 500)
	row.add_theme_constant_override("separation", 10)
	row_panel.add_child(row)
	row.add_child(UIStyle.make_item_icon(icon_id, 28))
	var text_content := VBoxContainer.new()
	text_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_content.add_theme_constant_override("separation", 1)
	row.add_child(text_content)
	var title_label := UIStyle.make_label(title_value, 18, UIStyle.TEXT)
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_label.tooltip_text = title_value
	text_content.add_child(title_label)
	var description_label := UIStyle.make_label(description, 15, UIStyle.TEXT_MUTED)
	description_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_content.add_child(description_label)
	var price_label := UIStyle.make_label(("%d G / 件" if unit_price else "%d G") % maxi(price, 0), 18, UIStyle.GOLD)
	price_label.custom_minimum_size = Vector2(76, 0)
	price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	price_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(price_label)
	var buy_button := UIStyle.row_action(caption, 92, UIStyle.PRIMARY_ACTION_FONT)
	buy_button.disabled = disabled
	UIStyle.apply_button_icon(buy_button, "bag", 18)
	buy_button.pressed.connect(buy_action)
	row.add_child(buy_button)


func _entry(kind: String, id: String) -> Dictionary:
	var key := "equipment_entries" if kind == "equipment" else "item_entries"
	for row in _shop_stock().get(key, []):
		if str(row.get("target_id", "")) == id:
			return row
	return {}


func _limit_key(entry: Dictionary) -> String:
	return "shop-purchase:%s:%d" % [entry.get("shop_ref", ""), int(entry.get("original_item_id", 0))]


func _remaining(entry: Dictionary) -> int:
	var limit := int(entry.get("limit", 0))
	return limit - int(GameState.flags.get(_limit_key(entry), 0)) if limit > 0 else -1


func _sold_out(entry: Dictionary) -> bool:
	return int(entry.get("limit", 0)) > 0 and _remaining(entry) <= 0


func _stock_button(entry: Dictionary) -> String:
	if _sold_out(entry):
		return "售罄"
	if int(entry.get("limit", 0)) > 0:
		return "限购 %d" % _remaining(entry)
	return "购买"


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
	_commit_trade("购买了 %s。" % str(catalog.get(id, {}).get("name", id)))


func _refresh_sell_rows() -> void:
	for kind in ["item", "equipment"]:
		var bag := GameState.equipment_bag if kind == "equipment" else GameState.inventory
		for raw_id in bag:
			var id := str(raw_id)
			var offer := _inventory_offer(kind, id)
			if offer.is_empty():
				continue
			_add_stock_row(id, offer["name"], "持有 %d 件" % offer["count"], offer["price"],
				_sell.bind(kind, id, _view_serial), "卖出", false, true)
	if _stock_list.get_child_count() == 0:
		_stock_list.add_child(UIStyle.make_label("背包没有可卖的物品。", 18, UIStyle.TEXT_MUTED))


func _sell_price(definition: Dictionary) -> int:
	if DataDB.is_key_item(definition):
		return 0
	return int(definition.get("price", 0)) >> 1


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
	_mode_button.grab_focus()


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
	var scroll_position := _scroll.scroll_vertical
	_commit_trade("卖出了 %s ×%d，获得 %d G。" % [current["name"], quantity, total])
	_scroll.set_deferred("scroll_vertical", scroll_position)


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
	_feedback.add_theme_color_override(
		"font_color",
		UIStyle.SAGE if success else UIStyle.BLOOD_SOFT
	)


func _shop_stock() -> Dictionary:
	return DataDB.shop_stock_for_room(_room_id, _scene_id, _shop_ref)
