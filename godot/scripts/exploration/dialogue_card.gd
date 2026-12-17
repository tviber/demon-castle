extends Control
## Shared presentation for story, exploration, and NPC dialogue.
## Callers own sequencing, effects, choices and modal input.

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const UILayout = preload("res://scripts/core/ui_layout.gd")
const PORTRAITS = preload("res://scripts/exploration/dialogue_portraits.gd")

var story := false
var inlay := false
var choice_count := 0
var body: RichTextLabel
var content: VBoxContainer
var footer: BoxContainer
var portrait: TextureRect
var partner: TextureRect
var speaker: Label
var _panel: PanelContainer
var _badge: PanelContainer
var _scroll: ScrollContainer
var _style: StyleBoxTexture
var _tween: Tween
var _right := false


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	portrait = _make_portrait("Portrait")
	partner = _make_portrait("OtherPortrait")
	partner.modulate = Color(0.56, 0.54, 0.61)
	_panel = PanelContainer.new()
	_panel.mouse_filter = MOUSE_FILTER_STOP
	_style = UIStyle.indigo_frame(22, 11)
	_panel.add_theme_stylebox_override("panel", _style)
	add_child(_panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 5)
	_panel.add_child(stack)
	var clearance := Control.new()
	clearance.custom_minimum_size.y = 9
	stack.add_child(clearance)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# Keep wrapping stable when feedback makes the scrollbar appear or disappear.
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	_scroll.follow_focus = choice_count > 1
	UIStyle.apply_scroll_theme(_scroll)
	UIStyle.enable_touch_scroll(_scroll)
	stack.add_child(_scroll)
	content = VBoxContainer.new()
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll.add_child(content)
	body = RichTextLabel.new()
	body.name = "Body"
	body.fit_content = true
	body.scroll_active = false
	body.bbcode_enabled = story
	body.mouse_filter = MOUSE_FILTER_IGNORE
	body.add_theme_font_size_override("normal_font_size", 20)
	body.add_theme_font_size_override("bold_font_size", 20)
	body.add_theme_constant_override("line_separation", 4)
	body.add_theme_color_override("default_color", UIStyle.TEXT)
	content.add_child(body)
	footer = BoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	footer.add_theme_constant_override("separation", 8)
	stack.add_child(footer)
	_badge = PanelContainer.new()
	_badge.mouse_filter = MOUSE_FILTER_IGNORE
	_badge.add_theme_stylebox_override("panel", UIStyle.indigo_frame(13, 3))
	add_child(_badge)
	speaker = UIStyle.make_heading("", 21, UIStyle.GOLD_BRIGHT)
	speaker.name = "Speaker"
	speaker.mouse_filter = MOUSE_FILTER_IGNORE
	_badge.add_child(speaker)
	resized.connect(_layout)
	footer.minimum_size_changed.connect(_layout)
	content.minimum_size_changed.connect(_layout)
	_layout()


func present(name_text: String, text: String, actor: String = "", right: bool = false, flip: bool = false,
		companion: String = "", color: Color = UIStyle.GOLD_BRIGHT) -> void:
	var texture := PORTRAITS.load_portrait(actor)
	var animate := story and texture != null and texture != portrait.texture and companion.is_empty()
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_right = right
	portrait.texture = texture
	portrait.flip_h = flip
	portrait.visible = texture != null
	portrait.modulate.a = 1.0
	partner.texture = PORTRAITS.load_portrait(companion)
	partner.flip_h = right
	partner.visible = partner.texture != null
	speaker.text = name_text
	speaker.add_theme_color_override("font_color", color)
	_badge.visible = not name_text.is_empty()
	body.text = text
	show_intro()
	show()
	_layout()
	if animate:
		var target := portrait.position.x
		portrait.position.x += 18.0 if right else -18.0
		portrait.modulate.a = 0.0
		_tween = create_tween().set_parallel(true)
		_tween.tween_property(portrait, "position:x", target, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_tween.tween_property(portrait, "modulate:a", 1.0, 0.18)


static func use_continue(button: Button) -> void:
	button.text = "继续"
	UIStyle.apply_button_icon(button, "arrow", 16)


func show_intro() -> void:
	_scroll.scroll_vertical = 0


func clear() -> void:
	hide()
	portrait.texture = null
	portrait.hide()
	partner.hide()


func _make_portrait(node_name: String) -> TextureRect:
	var image := TextureRect.new()
	image.name = node_name
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.mouse_filter = MOUSE_FILTER_IGNORE
	image.hide()
	add_child(image)
	return image


# The action rail is never part of the scrolling message. Measure visible
# actions independently of the previous orientation to avoid sticky stacking.
func _fit_actions(width: float) -> void:
	var required := 0.0
	for action: Control in footer.get_children():
		if action.visible:
			if required > 0:
				required += footer.get_theme_constant("separation")
			required += action.get_combined_minimum_size().x
	footer.vertical = required > width


func _layout() -> void:
	var compact := UILayout.is_compact(self)
	var inset := 12.0 if compact else 22.0
	var vertical := UILayout.is_portrait(self)
	var safe := UILayout.portrait_safe_rect(self, size)
	var limit := 800.0 if choice_count > 1 else (1120.0 if story else 1040.0)
	var width := maxf(80, minf(limit, safe.size.x - 2 * inset))
	_fit_actions(width - 44)
	var max_height := maxf(1, safe.size.y - 2 * inset)
	if vertical or choice_count > 1:
		max_height = minf(max_height, safe.size.y * 0.71)
	var height := (164.0 if compact else 186.0) if story else clampf(size.y * 0.23, 140.0, 158.0)
	if choice_count > 1:
		height = 148.0 + 54.0 * choice_count
	elif inlay:
		height = clampf(size.y * 0.28, 168.0, 196.0)
	if vertical:
		# RichTextLabel reports its wrapped minimum after the container has
		# assigned its width; content.minimum_size_changed runs this again.
		var chrome := _panel.get_combined_minimum_size().y - _scroll.get_combined_minimum_size().y
		height = chrome + maxf(38.0, content.get_combined_minimum_size().y) + 8.0
		if portrait.visible:
			height = maxf(height, 168.0)
	else:
		height = maxf(height, footer.get_combined_minimum_size().y + 100.0)
	height = minf(height, max_height)
	var frame := Rect2(safe.get_center().x - width * 0.5, safe.end.y - height - inset, width, height)
	var inline := inlay and portrait.visible and width >= 560
	var dim := clampf(minf(width * 0.25, 280.0 if story else 246.0), 32.0, maxf(32.0, frame.position.y + 18.0))
	if inline:
		dim = minf(dim, height + 55.0)
	_style.content_margin_left = dim + 24 if inline else 22.0
	_style.content_margin_top = 23 if inline else 11.0
	_panel.position = frame.position
	_panel.size = frame.size
	var x := frame.end.x - dim - 16.0 if _right else frame.position.x + 16.0
	var y := frame.end.y - dim - 3.0 if inline else frame.position.y - dim + 18.0
	portrait.position = Vector2(x, y)
	portrait.size = Vector2.ONE * dim
	partner.position = Vector2(2.0 * frame.get_center().x - x - dim, y)
	partner.size = portrait.size
	# The NPC bust sits beside its text; story/world busts sit above the frame.
	portrait.z_index = 1 if inline else 0
	_badge.z_index = 2
	var badge_size := _badge.get_combined_minimum_size()
	var badge_x := frame.position.x + 22.0
	if portrait.visible:
		badge_x = x - badge_size.x if _right else x + dim
	_badge.position = Vector2(clampf(badge_x, frame.position.x + 8.0, maxf(frame.position.x + 8.0, frame.end.x - badge_size.x - 8.0)),
		frame.position.y - badge_size.y * 0.57)
	_badge.size = badge_size
