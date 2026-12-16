extends VBoxContainer

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const PATH := "user://display.cfg"
const KEY := "portrait_layout"


static func supported(window: Window) -> bool:
	return OS.has_feature("android") or bool(window.get_meta("test_mobile_layout", false))


static func restore(window: Window) -> void:
	if not supported(window):
		return
	var config := ConfigFile.new()
	config.load(PATH)
	apply(window, bool(config.get_value("display", KEY, false)))


static func apply(window: Window, portrait: bool) -> void:
	window.set_meta(KEY, portrait)
	window.content_scale_size = Vector2i(720, 1280) if portrait else Vector2i(1280, 720)
	if OS.has_feature("android"):
		DisplayServer.screen_set_orientation(
			DisplayServer.SCREEN_PORTRAIT if portrait else DisplayServer.SCREEN_LANDSCAPE)


func _ready() -> void:
	var window := get_window()
	if not supported(window):
		queue_free()
		return
	var toggle := CheckButton.new()
	toggle.name = "PortraitMode"
	toggle.text = "竖屏掌机模式"
	toggle.custom_minimum_size.y = 44
	toggle.button_pressed = bool(window.get_meta(KEY, false))
	UIStyle.indigo_action(toggle, true)
	toggle.toggled.connect(func(portrait: bool) -> void:
		var config := ConfigFile.new()
		config.set_value("display", KEY, portrait)
		if config.save(PATH) != OK:
			toggle.set_pressed_no_signal(not portrait)
			return
		apply(window, portrait)
	)
	add_child(toggle)
