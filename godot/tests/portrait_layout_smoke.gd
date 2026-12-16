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


func run() -> void:
	var window := get_window()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshots="):
			screenshots = arg.trim_prefix("--screenshots=")
	window.size = Vector2i(390, 844)
	assert(not Display.supported(window))
	assert(not Layout.is_portrait(self))
	window.set_meta("test_mobile_layout", true)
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
	toggle.button_pressed = true
	Display.apply(window, false)
	Display.restore(window)
	await sample("title-settings")
	assert(Layout.is_portrait(self))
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
	world._open_map()
	await sample("map")
	assert(world._overlay_open and not hud._root.visible)
	world._close_overlay()
	var choices := Services.new()
	world._open_overlay(choices)
	choices.show_npc(DataDB.original_npc("npc-s022-00"))
	await sample("long-choices")
	assert(choices._choices.size() >= 4)
	assert(choices._back.get_global_rect().end.y <= Layout.viewport_size(self).y)
	assert(choices._choices[0].position.y < choices._choices[1].position.y)
	world._close_overlay()
	world._open_menu()
	await sample("party-menu")
	assert(world._overlay_open and world._active_overlay._menu_columns.vertical)
	world._active_overlay._select_layer("system")
	await sample("party-settings")
	assert(world._active_overlay.find_child("PortraitMode", true, false) != null)
	world._close_overlay()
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
	assert(battle._command_box.find_children("*", "GridContainer", true, false).size() == 1)
	battle._on_attack_pressed()
	await sample("battle-target")
	assert(battle._command_mode == "target")
	Display.apply(window, false)
	window.size = Vector2i(1000, 680)
	await sample("battle-landscape")
	assert(not battle._ui._portrait_panel.visible)
	main.queue_free()
	await get_tree().process_frame
	print("PORTRAIT_LAYOUT_OK")
	get_tree().quit()
