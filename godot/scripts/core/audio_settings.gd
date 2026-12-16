extends VBoxContainer

const UILayout = preload("res://scripts/core/ui_layout.gd")
const UIStyle = preload("res://scripts/exploration/ui_style.gd")

var _music: HSlider


func _ready() -> void:
	name = "AudioSettings"
	_music = _add_channel("背景音乐", AudioManager.get_music_volume(), AudioManager.set_music_volume)
	_add_channel("音效", AudioManager.get_sfx_volume(), AudioManager.set_sfx_volume, true)


func focus_music() -> void:
	_music.grab_focus()


func _add_channel(caption: String, volume: float, change: Callable, preview: bool = false) -> HSlider:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 14))
	add_child(card)
	var row := HBoxContainer.new()
	card.add_child(row)
	var label := UIStyle.make_label(caption, 18)
	label.custom_minimum_size.x = 78
	row.add_child(label)
	var slider := HSlider.new()
	slider.tooltip_text = caption
	slider.max_value = 100
	slider.step = 1
	slider.value = roundf(volume * 100)
	slider.custom_minimum_size = Vector2(64, 36)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_step_button("－", slider, -10))
	row.add_child(slider)
	row.add_child(_step_button("＋", slider, 10))
	var value := UIStyle.make_label(_percent(slider.value), 18, UIStyle.GOLD)
	value.custom_minimum_size.x = 60
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)
	var adapt := func() -> void:
		var portrait := UILayout.is_portrait(self)
		label.custom_minimum_size.x = 58 if portrait else 78
		label.add_theme_font_size_override("font_size", 15 if portrait else 18)
		value.custom_minimum_size.x = 44 if portrait else 60
		value.add_theme_font_size_override("font_size", 15 if portrait else 18)
		slider.custom_minimum_size.x = 36 if portrait else 64
	get_viewport().size_changed.connect(adapt)
	adapt.call()
	slider.value_changed.connect(func(percent: float) -> void:
		value.text = _percent(percent)
		change.call(percent / 100)
		if preview and percent > 0:
			AudioManager.play_sfx("cursor")
	)
	return slider


func _step_button(caption: String, slider: HSlider, delta: int) -> Button:
	var button := UIStyle.action(caption)
	button.custom_minimum_size = Vector2(44, 44)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(func() -> void: slider.value += delta)
	return button


func _percent(value: float) -> String:
	return "静音" if value <= 0 else "%d%%" % roundi(value)
