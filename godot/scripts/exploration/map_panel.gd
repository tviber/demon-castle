extends Control

signal closed

const UILayout = preload("res://scripts/core/ui_layout.gd")
const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const ROOM := Color("18a0e7")
const PASSAGE := Color("2a53d2")
const HUT := Color("1fcc23")
const SEAL := Color("e7df19")
const BLINK_SECONDS := 4.0 / 16.0

# Keys are representative scene numbers, not physical room IDs. Backgrounds
# are shared by distinct bedrooms, side passages and memory hut entrances.
# This landscape schematic is drawn on a new grid; no bitmap is needed.
const FIRST := {
	1: [Rect2(31, 45, 10, 4)], 2: [Rect2(31, 40, 10, 4)], 7: [Rect2(26, 33, 20, 6)],
	5: [Rect2(9, 35, 17, 2)], 6: [Rect2(9, 26, 2, 9)], 32: [Rect2(7, 22, 6, 4)],
	8: [Rect2(28, 17, 2, 16)], 9: [Rect2(42, 17, 2, 16)],
	13: [Rect2(20, 28, 7, 4)], 14: [Rect2(20, 23, 7, 4)], 15: [Rect2(20, 18, 7, 4)],
	50: [Rect2(31, 26, 6, 4)], 91: [Rect2(33, 18, 6, 6)],
	16: [Rect2(44, 30, 8, 2)], 17: [Rect2(47, 25, 6, 4)],
	101: [Rect2(44, 22, 8, 2)], 18: [Rect2(47, 18, 6, 3)], 19: [Rect2(54, 18, 5, 3)],
	20: [Rect2(46, 35, 16, 2)], 21: [Rect2(60, 31, 2, 4)], 39: [Rect2(58, 25, 6, 6)],
	10: [Rect2(5, 15, 30, 2)], 11: [Rect2(36, 15, 31, 2)],
	12: [Rect2(2, 10, 6, 4)], 49: [Rect2(10, 10, 6, 4)],
	23: [Rect2(18, 10, 7, 4)], 22: [Rect2(26, 10, 7, 4)],
	104: [Rect2(44, 10, 6, 4)], 40: [Rect2(51, 6, 9, 8)], 51: [Rect2(61, 10, 6, 4)],
	60: [Rect2(54, 1, 6, 4)], 41: [Rect2(44, 5, 6, 4)],
	44: [Rect2(34, 6, 10, 2)], 4: [Rect2(27, 0, 13, 5)],
}
const SECOND := {
	24: [Rect2(8, 34, 25, 7)], 25: [Rect2(5, 27, 11, 6)], 26: [Rect2(9, 21, 7, 5)],
	48: [Rect2(7, 15, 10, 5)], 103: [Rect2(7, 9, 10, 5)],
	47: [Rect2(21, 17, 10, 5)], 45: [Rect2(21, 10, 10, 5)],
	46: [Rect2(3, 0, 10, 5)], 106: [Rect2(23, 0, 7, 5)],
	42: [Rect2(18, 8, 2, 26), Rect2(7, 6, 37, 2), Rect2(42, 8, 2, 19), Rect2(40, 27, 6, 4)],
	108: [Rect2(34, 20, 8, 2)], 109: [Rect2(34, 14, 7, 5)], 43: [Rect2(40, 34, 14, 5)],
}

# A doorway spans the gap between two rooms, not the distance between centers.
const FIRST_DOORS := [
	Rect2(35, 44, 2, 1), Rect2(35, 39, 2, 1),
	Rect2(27, 29, 1, 2), Rect2(27, 24, 1, 2), Rect2(27, 19, 1, 2), Rect2(30, 27, 1, 2),
	Rect2(49, 29, 2, 1), Rect2(49, 21, 2, 1), Rect2(53, 18.5, 1, 2),
	Rect2(35, 15, 1, 2), Rect2(5, 14, 2, 1), Rect2(12, 14, 2, 1),
	Rect2(20, 14, 2, 1), Rect2(28, 14, 2, 1), Rect2(25, 11, 1, 2),
	Rect2(46, 14, 2, 1), Rect2(54, 14, 2, 1), Rect2(63, 14, 2, 1),
	Rect2(56, 5, 2, 1), Rect2(50, 6, 1, 2), Rect2(34, 5, 2, 1),
]
const SECOND_DOORS := [
	Rect2(11, 33, 2, 1), Rect2(11, 26, 2, 1), Rect2(17, 16, 1, 2), Rect2(17, 10, 1, 2),
	Rect2(20, 18, 1, 2), Rect2(20, 11, 1, 2), Rect2(7, 5, 2, 1), Rect2(25, 5, 2, 1),
	Rect2(37, 19, 2, 1), Rect2(42, 31, 2, 3),
]

var room_id := ""
var _here := 0
var _upper := false
var _page: Dictionary
var _title: Label
var _switch: Button
var _map: Control
var _lit := true


# The original map omits the prologue, throne and unused cemetery scenes.
# Keep those inspectable at the corresponding landmark for old saves/playtests.
static func region_for(scene: int) -> int:
	match scene:
		3: return 44
		4, 52, 53, 54, 55: return 4
		12, 27, 28, 29, 30, 31: return 12
		32, 33, 34, 35, 36, 37, 38: return 32
		50, 105, 107: return 50
		91, 92, 93, 123, 124: return 91
		102: return 11
		109, 110, 111, 112, 113, 114, 115: return 109
		120, 125: return 1
		121: return 2
		122: return 7
		126: return 60
	return 60 if scene >= 60 and scene <= 90 else scene


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	var background := ColorRect.new()
	background.color = Color.BLACK
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var body := VBoxContainer.new()
	body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(body)
	var actions := HBoxContainer.new()
	var heading := HBoxContainer.new()
	body.add_child(heading)
	var fit := func() -> void:
		var safe := UILayout.portrait_safe_rect(self, size)
		var bottom := UILayout.is_portrait(self) or safe.size.x < 480
		var parent: BoxContainer = body if bottom else heading
		if actions.get_parent() != parent:
			actions.reparent(parent, false)
		for button: Button in actions.get_children():
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL if bottom else Control.SIZE_FILL
		body.offset_left = safe.position.x + 14
		body.offset_top = safe.position.y + 10
		body.offset_right = safe.end.x - size.x - 14
		body.offset_bottom = safe.end.y - size.y - 12
	resized.connect(fit)
	_title = UIStyle.make_heading("", 20)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(_title)
	_switch = UIStyle.make_button("", _turn_page)
	var close := UIStyle.make_button("返回", handle_back)
	for button in [_switch, close]:
		button.custom_minimum_size = Vector2(86, 44)
		button.focus_mode = Control.FOCUS_NONE
		actions.add_child(button)
	_map = Control.new()
	_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map.draw.connect(_draw_map)
	_map.resized.connect(_map.queue_redraw)
	body.add_child(_map)
	heading.add_child(actions)
	fit.call()
	_here = region_for(DataDB.active_scene_for_room(room_id))
	_show_floor(SECOND.has(_here))
	var blink := Timer.new()
	blink.wait_time = BLINK_SECONDS
	blink.timeout.connect(_blink)
	add_child(blink)
	blink.start()


func handle_back() -> bool:
	closed.emit()
	return true


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("map") or event.is_action_pressed("confirm"):
		get_viewport().set_input_as_handled()
		handle_back()
	elif event.is_action_pressed("move_left") or event.is_action_pressed("move_right"):
		get_viewport().set_input_as_handled()
		_turn_page()


func _turn_page() -> void:
	_show_floor(not _upper)


func _show_floor(upper: bool) -> void:
	_upper = upper
	_page = SECOND if upper else FIRST
	_switch.text = "查看一层" if upper else "查看二层"
	_title.text = "二层" if upper else "一层"
	if _page.has(_here):
		var scene := DataDB.active_scene_for_room(room_id)
		var name_override := {101: "宴会厅过道", 103: "二层卧室"}
		_title.text = str(name_override.get(scene, DataDB.room_display_name(room_id)))
	_lit = true
	_map.queue_redraw()


func _blink() -> void:
	if _page.has(_here):
		_lit = not _lit
		_map.queue_redraw()


func _region_color(region: int, index: int) -> Color:
	if _lit and region == _here:
		return Color.RED
	match region:
		50, 104, 106: return HUT
		91: return SEAL
		5, 6, 8, 9, 10, 11, 16, 20, 21, 44, 101, 108: return PASSAGE
		42: return ROOM if index == 3 else PASSAGE
	return ROOM


func _draw_map() -> void:
	var grid := Vector2(57, 43) if _upper else Vector2(69, 51)
	var unit := minf(_map.size.x / grid.x, _map.size.y / grid.y)
	var origin := (_map.size - grid * unit) * 0.5 + Vector2(0, unit)
	var doors := SECOND_DOORS if _upper else FIRST_DOORS
	# Outline the silhouette once, without seams at adjoining passage segments.
	for edge in [maxf(1.0, roundf(unit * 0.2)), 0.0]:
		for region: int in _page:
			var parts: Array = _page[region]
			for i in parts.size():
				_fill(parts[i], origin, unit, edge, _region_color(region, i))
		for door: Rect2 in doors:
			_fill(door, origin, unit, edge, PASSAGE)
	# Front stairs and the rear passage are the two crossings between pages.
	for region: int in ([24, 43] if _upper else [7, 44]):
		if region == _here and _lit:
			continue
		var rect: Rect2 = _page[region][0]
		var center := (origin + rect.get_center() * unit).round()
		var step := maxf(1.0, roundf(unit * 0.3))
		for i in 3:
			var y := i - 1 if _upper else 1 - i
			_map.draw_rect(Rect2(center + Vector2(2 * i - 3, y) * step, Vector2(2, 1) * step), Color.WHITE)


func _fill(rect: Rect2, origin: Vector2, unit: float, edge: float, color: Color) -> void:
	var start := (origin + rect.position * unit).round()
	var end := (origin + rect.end * unit).round()
	_map.draw_rect(Rect2(start, end - start).grow(edge), Color("e6e6e6") if edge > 0.0 else color)
