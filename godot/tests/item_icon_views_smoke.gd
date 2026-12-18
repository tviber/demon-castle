extends Control

const UI := preload("res://scripts/exploration/ui_style.gd")
const MENU := preload("res://scripts/exploration/party_menu.gd")
const SHOP := preload("res://scripts/exploration/shop_overlay.gd")
const BATTLE := preload("res://scenes/battle.tscn")

var failures: Array[String] = []


func _ready() -> void:
	await get_tree().process_frame
	GameState.new_game()
	GameState.inventory = {"potion": 2, "wood-key": 1}
	GameState.equipment_bag = {"weapon-kong-moon": 1}
	var item := UI.make_item_icon("potion")
	_check(item.texture is AtlasTexture and item.modulate == Color.WHITE, "color not preserved")
	_check(item.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "pixel filter not nearest")
	var navigation := UI.make_icon("sword", 16.0, UI.GOLD)
	_check(navigation.modulate == UI.GOLD, "non-item action tint was changed")
	item.free()
	navigation.free()

	var party := MENU.new()
	add_child(party)
	party.open_menu()
	party._selected_id = "kong"
	party._select_layer(party.LAYER_ITEMS)
	await _show(party._content_box, [1, 50], "inventory")
	party._select_layer(party.LAYER_EQUIPMENT)
	await _show(party._content_box, [10, 12], "equipment-weapon")
	party._select_equipment_category("armor")
	await _show(party._content_box, [48], "equipment-armor")
	party.queue_free()
	await get_tree().process_frame

	var shop := SHOP.new()
	add_child(shop)
	shop.visible = true
	shop._add_stock_row("ether", "蓝色药瓶", "魔法值回复+30", 75, func(): pass)
	shop._add_stock_row("weapon-simpe-lion", "雷霆战刀", "物攻+136 魔攻+100", 20000, func(): pass)
	await _show(shop._stock_list, [3, 67], "shop")
	shop.queue_free()
	await get_tree().process_frame

	var battle := BATTLE.instantiate()
	add_child(battle)
	battle.setup("gate-patrol", {"pacing": 0.05})
	await get_tree().process_frame
	battle._command_mode = "items"
	battle._ui.refresh_command_menu()
	await _show(battle._command_box, [1], "battle-items")
	battle._pending_action = {"item_id": "potion"}
	battle._command_mode = "item_target"
	battle._ui.refresh_command_menu()
	await _show(battle._command_box, [1], "battle-target")
	battle.queue_free()
	await get_tree().process_frame

	for failure in failures:
		push_error(failure)
	if failures.is_empty():
		print("ITEM_ICON_VIEWS_OK")
	get_tree().quit(0 if failures.is_empty() else 1)


func _cells(parent: Node) -> Array[int]:
	var cells: Array[int] = []
	for child in parent.get_children():
		if child is TextureRect and child.texture is AtlasTexture:
			var atlas := child.texture as AtlasTexture
			if atlas.atlas == UI.ITEM_ICON_ATLAS:
				_check(child.modulate == Color.WHITE and child.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "altered item colors/filter")
				cells.append(int(atlas.region.position.y / 16) * 10 + int(atlas.region.position.x / 16))
		cells.append_array(_cells(child))
	return cells


func _show(parent: Node, expected: Array, name: String) -> void:
	var cells := _cells(parent)
	for cell in expected:
		_check(cells.has(cell), "%s missing native atlas cell %d (got %s)" % [name, cell, cells])
	var screenshots := OS.get_environment("DC_ICON_SHOTS")
	if not screenshots.is_empty() and DisplayServer.get_name() != "headless":
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(screenshots.path_join(name + ".png"))


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
