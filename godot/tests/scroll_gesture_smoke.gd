extends Node

const Display = preload("res://scripts/core/display_settings.gd")
const Shop = preload("res://scripts/exploration/shop_overlay.gd")
const Menu = preload("res://scripts/exploration/party_menu.gd")

var failed := false


func _ready() -> void:
	var window := get_window()
	window.set_meta("test_dpi", 460)
	window.set_meta("test_mobile_layout", true)
	Display.apply(window, true)
	window.size = Vector2i(922, 2048)
	var host := Control.new()
	add_child(host)
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	GameState.new_game()
	GameState.inventory = _shop_inventory(1)
	GameState.equipment_bag = {"weapon-kong-moon": 1}
	for id in DataDB.equipment:
		if id in GameState.party["kong"]["equipment"].values():
			continue
		GameState.equipment_bag[id] = 1
	await _layout()
	var shop := Shop.new()
	host.add_child(shop)
	shop.open_shop("orig-50", "all", "", "scene-50-potions")
	await _layout()
	shop._mode_button.pressed.emit()
	await _layout()
	var gold := GameState.gold
	await _exercise(shop._stock_list, "卖出")
	_check(GameState.gold > gold, "single sale failed")
	GameState.inventory = _shop_inventory(3)
	shop._refresh()
	await _layout()
	var stale_row: Button = shop._stock_list.find_children("*", "Button", true, false)[0]
	gold = GameState.gold
	await _exercise(shop._stock_list, "卖出")
	await _layout()
	_check(shop._quantity_modal.visible and GameState.gold == gold and GameState.item_count("potion") == 3, "drag or tap bypassed quantity selection")
	if shop._quantity_modal.visible:
		_tap(shop._quantity_plus)
		_check(shop._quantity_count.text == "2 / 3", "quantity did not change exactly once")
		_tap(shop._quantity_sell)
		var expected := gold + 2 * shop._sell_price(DataDB.items["potion"])
		_check(not shop._quantity_modal.visible and GameState.gold == expected and GameState.item_count("potion") == 1, "incorrect confirmed sale")
		# A queued second activation of the old row must not sell the last copy.
		if is_instance_valid(stale_row):
			stale_row.pressed.emit()
		_check(GameState.gold == expected and GameState.item_count("potion") == 1, "retired row sold the remaining copy")
	shop.queue_free()
	await _layout()

	var menu := Menu.new()
	host.add_child(menu)
	menu.open_menu()
	menu._selected_id = "kong"
	menu._select_layer(menu.LAYER_EQUIPMENT)
	await _layout()
	var before: Dictionary = GameState.party["kong"]["equipment"].duplicate()
	await _exercise(menu._content_box, "装备")
	_check(GameState.party["kong"]["equipment"] != before, "equip failed")
	if not failed:
		print("SCROLL_GESTURE_OK")
	get_tree().quit(int(failed))



func _shop_inventory(potions: int) -> Dictionary:
	var stock := {"potion": potions}
	for id: String in DataDB.items:
		var item: Dictionary = DataDB.items[id]
		if id != "potion" and int(item.get("price", 0)) > 1 and not DataDB.is_key_item(item):
			stock[id] = 1
	return stock


func _exercise(content: Control, caption: String) -> void:
	var scroll: Node = content
	while not scroll is ScrollContainer:
		scroll = scroll.get_parent()
	var action: Button
	for candidate in content.find_children("*", "Button", true, false):
		if candidate.text == caption and not candidate.disabled:
			action = candidate
			break
	scroll.ensure_control_visible(action)
	await _layout()
	var start: Vector2 = action.get_global_rect().get_center()
	var presses := [0]
	action.pressed.connect(func(): presses[0] += 1)
	var offset: int = scroll.scroll_vertical
	_touch(start, true)
	_drag(start, -16)
	_touch(start + Vector2.UP * 16, false)
	await _layout()
	_check(presses[0] == 0, caption + " activated during swipe")
	if presses[0] != 0:
		return
	_check(scroll.scroll_vertical > offset, caption + " did not scroll")
	_check(not action.is_pressed(), caption + " stayed pressed")
	scroll.scroll_vertical = 0
	await _layout()
	if scroll.get_global_rect().encloses(action.get_global_rect()):
		start = action.get_global_rect().get_center()
		_touch(start, true)
		_drag(start, 16)
		_drag(start + Vector2.DOWN * 16, -16)
		_touch(start, false)
		_check(presses[0] == 0, caption + " activated at scroll limit")
	scroll.ensure_control_visible(action)
	await _layout()
	start = action.get_global_rect().get_center()
	_touch(start, true)
	_touch(start, false, true)
	_check(presses[0] == 0, caption + " activated on cancel")
	_touch(start, true)
	_drag(start, -18)
	_touch(start, true, false, 1)
	_touch(start, false, false, 1)
	_drag(start + Vector2.UP * 18, 18)
	_touch(start, false)
	_check(presses[0] == 0, caption + " activated after a second finger")
	_touch(start, true)
	_touch(start + Vector2.DOWN * 14, false)
	_check(presses[0] == 0, caption + " activated after coalesced motion")
	_mouse(start, true)
	var move := InputEventMouseMotion.new()
	move.position = start + Vector2.UP * 12
	move.button_mask = MOUSE_BUTTON_MASK_LEFT
	get_window().push_input(move, true)
	_mouse(move.position, false)
	_check(presses[0] == 0 and not action.is_pressed(), caption + " activated on mouse drag")
	await _layout()
	start = action.get_global_rect().get_center()
	_touch(start, true)
	_drag(start, 2)
	_touch(start + Vector2.DOWN * 2, false)
	_check(presses[0] == 1, caption + " expected one deliberate tap")


func _tap(button: Button) -> void:
	var point := button.get_global_rect().get_center()
	_touch(point, true)
	_touch(point, false)


func _layout() -> void:
	for frame in 4:
		await get_tree().process_frame


func _mouse(point: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	get_window().push_input(event, true)


func _touch(point: Vector2, down: bool, canceled := false, finger := 0) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.position = get_window().get_screen_transform() * point
	event.pressed = down
	event.canceled = canceled
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _drag(point: Vector2, dy: float) -> void:
	var event := InputEventScreenDrag.new()
	var transform := get_window().get_screen_transform()
	event.position = transform * (point + Vector2.DOWN * dy)
	event.relative = event.position - transform * point
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true
