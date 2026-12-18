extends RefCounted

const UILayout = preload("res://scripts/core/ui_layout.gd")

const PRIMARY_ACTION_FONT := 20
const ACTION_FONT := 18
const DENSE_ACTION_FONT := 16

const UI_FONT := preload("res://assets/ui/fonts/NotoSansSC-Game.otf")
const ICON_DIR := "res://assets/ui/icons"
const ITEM_ICON_ATLAS := preload("res://assets/ui/items/original.png")
const ITEM_ICON_CELL := 16
const ITEM_ICON_COLUMNS := 10
const ITEM_MANIFEST_PATH := "res://assets/ui/items/manifest.json"

const INDIGO_FRAME := preload("res://assets/ui/frames/indigo-copper.svg")
const INDIGO := Color("202944")
const INDIGO_HOVER := Color("354567")
const COPPER := Color("b08762")

const TEXT := Color("f1e7d5")
const TEXT_MUTED := Color("b9a68c")
const TEXT_DIM := Color("8d7d6d")
const GOLD := Color("dfbd82")
const GOLD_BRIGHT := Color("f0d3a1")
const GOLD_DIM := Color("a98b5e")
const BLOOD := Color("b4475a")
const BLOOD_SOFT := Color("d18391")
const STEEL := Color("9fb8c8")
const STEEL_SOFT := Color("c5d3dc")
const SAGE := Color("91aa86")
const SAGE_SOFT := Color("c5d2bc")

const BG := Color(12 / 255.0, 10 / 255.0, 16 / 255.0, 0.84)
const GLASS_SOFT := Color(16 / 255.0, 13 / 255.0, 21 / 255.0, 0.72)
const GLASS_ELEVATED := Color(14 / 255.0, 11 / 255.0, 18 / 255.0, 0.86)
const SCRIM := Color(2 / 255.0, 1 / 255.0, 3 / 255.0, 0.60)
const ROW_PRIMARY := Color(1, 1, 1, 0.055)
const ROW_SOFT := Color(1, 1, 1, 0.035)
const ROW_SELECTED := Color(0.874, 0.741, 0.510, 0.14)
const SHADOW := Color(0, 0, 0, 0.42)

const PARCHMENT := BG
const PARCHMENT_LIGHT := GLASS_ELEVATED

static var _body_font: Font = null
static var _heading_font: Font = null
static var _icon_cache: Dictionary = {}
static var _item_icon_cache: Dictionary = {}
static var _item_manifest: Dictionary = {}


static func _weight(weight: int) -> FontVariation:
	var variation := FontVariation.new()
	variation.base_font = UI_FONT
	variation.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
	return variation


static func get_body_font() -> Font:
	if _body_font == null:
		_body_font = _weight(500)
	return _body_font


static func get_medium_font() -> Font:
	return get_body_font()


static func get_heading_font() -> Font:
	if _heading_font == null:
		_heading_font = _weight(700)
	return _heading_font


static func get_ui_font() -> Font:
	return get_body_font()


static func icon_texture(icon_name: String) -> Texture2D:
	if _icon_cache.has(icon_name):
		return _icon_cache[icon_name] as Texture2D
	var path := ICON_DIR.path_join(icon_name + ".svg")
	if not ResourceLoader.exists(path):
		return null
	var loaded: Resource = load(path)
	if loaded is Texture2D:
		_icon_cache[icon_name] = loaded
		return loaded as Texture2D
	return null


static func item_icon_texture(item_id: String) -> Texture2D:
	if _item_icon_cache.has(item_id):
		return _item_icon_cache[item_id] as Texture2D
	if _item_manifest.is_empty():
		var manifest_text := FileAccess.get_file_as_string(ITEM_MANIFEST_PATH)
		if not manifest_text.is_empty():
			var parsed: Variant = JSON.parse_string(manifest_text)
			if parsed is Dictionary:
				_item_manifest = parsed
	# Index 0 is real artwork; -1 denotes an item without a source record.
	var cell := int(_item_manifest.get(item_id, -1))
	if cell < 0:
		return null
	var texture := AtlasTexture.new()
	texture.atlas = ITEM_ICON_ATLAS
	texture.filter_clip = true
	texture.region = Rect2((cell % ITEM_ICON_COLUMNS) * ITEM_ICON_CELL,
		floori(float(cell) / ITEM_ICON_COLUMNS) * ITEM_ICON_CELL, ITEM_ICON_CELL, ITEM_ICON_CELL)
	_item_icon_cache[item_id] = texture
	return texture


static func make_icon(icon_name: String, icon_size: float = 22.0, tint: Color = TEXT) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = icon_texture(icon_name)
	rect.custom_minimum_size = Vector2(icon_size, icon_size)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.modulate = tint
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


static func make_item_icon(item_id: String, icon_size: float = 24.0) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = item_icon_texture(item_id)
	rect.custom_minimum_size = Vector2(icon_size, icon_size)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


static func apply_button_icon(button: Button, icon_name: String, icon_size: float = 22.0) -> void:
	if button == null:
		return
	var texture := icon_texture(icon_name)
	if texture == null:
		return
	button.icon = texture
	button.expand_icon = false
	button.add_theme_constant_override("icon_max_width", roundi(icon_size))


static func haptic_tap() -> void:
	if DisplayServer.get_name() == "headless":
		return
	Input.vibrate_handheld(20)


static func make_theme() -> Theme:
	var theme := Theme.new()
	var body := get_body_font()
	var heading := get_heading_font()
	theme.default_font = body
	theme.default_font_size = 21

	theme.set_font("font", "Label", body)
	theme.set_font("font", "Button", heading)
	theme.set_font("normal_font", "RichTextLabel", body)
	theme.set_font("bold_font", "RichTextLabel", heading)

	theme.set_stylebox("panel", "Panel", panel_style(BG, Color.TRANSPARENT, 16))
	theme.set_stylebox("panel", "PanelContainer", panel_style(BG, Color.TRANSPARENT, 16))
	theme.set_color("font_color", "Label", TEXT)
	theme.set_color("font_outline_color", "Label", Color(0.02, 0.01, 0.03, 0.72))
	theme.set_constant("outline_size", "Label", 2)
	theme.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.0))
	theme.set_constant("shadow_offset_x", "Label", 0)
	theme.set_constant("shadow_offset_y", "Label", 0)

	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		theme.set_stylebox(state, "Button", indigo_button(state))
	theme.set_color("font_color", "Button", TEXT)
	theme.set_color("font_hover_color", "Button", GOLD_BRIGHT)
	theme.set_color("font_pressed_color", "Button", GOLD)
	theme.set_color("font_disabled_color", "Button", TEXT_DIM)
	theme.set_color("icon_normal_color", "Button", TEXT_MUTED)
	theme.set_color("icon_hover_color", "Button", GOLD)
	theme.set_color("icon_pressed_color", "Button", GOLD_BRIGHT)
	theme.set_color("icon_disabled_color", "Button", Color(TEXT_DIM, 0.55))
	theme.set_font_size("font_size", "Button", 21)
	theme.set_constant("outline_size", "Button", 0)
	theme.set_constant("h_separation", "Button", 7)

	theme.set_stylebox("background", "ProgressBar", bar_background())
	theme.set_stylebox("fill", "ProgressBar", bar_fill(SAGE))
	theme.set_color("font_color", "ProgressBar", TEXT)
	theme.set_font_size("font_size", "ProgressBar", 16)

	theme.set_constant("separation", "VBoxContainer", 7)
	theme.set_constant("separation", "HBoxContainer", 8)
	theme.set_constant("h_separation", "GridContainer", 8)
	theme.set_constant("v_separation", "GridContainer", 6)

	theme.set_stylebox("scroll", "VScrollBar", scroll_track())
	theme.set_stylebox("grabber", "VScrollBar", scroll_grabber(GOLD_DIM))
	theme.set_stylebox("grabber_highlight", "VScrollBar", scroll_grabber(GOLD))
	theme.set_stylebox("grabber_pressed", "VScrollBar", scroll_grabber(BLOOD_SOFT))
	theme.set_stylebox("separator", "HSeparator", separator_style())
	theme.set_color("default_color", "RichTextLabel", TEXT)
	theme.set_color("font_color", "CheckBox", TEXT)
	theme.set_color("font_color", "OptionButton", TEXT)
	return theme


static func panel_style(
	bg_color: Color = BG,
	_border_color: Color = Color.TRANSPARENT,
	radius: int = 16,
	shadow: bool = true
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg_color
	style.set_border_width_all(0)
	style.set_corner_radius_all(clampi(radius, 14, 18))
	style.corner_detail = 8
	style.content_margin_left = 14.0
	style.content_margin_top = 10.0
	style.content_margin_right = 14.0
	style.content_margin_bottom = 10.0
	if shadow:
		style.shadow_color = SHADOW
		style.shadow_size = maxi(10, radius + 2)
		style.shadow_offset = Vector2(0, 6)
		style.anti_aliasing = true
	return style


static func glass_panel_style(
	radius: int = 18,
	tone: Color = GLASS_ELEVATED,
	elevated: bool = true
) -> StyleBoxFlat:
	var style := panel_style(tone, Color.TRANSPARENT, radius, elevated)
	style.content_margin_left = 20.0
	style.content_margin_top = 16.0
	style.content_margin_right = 20.0
	style.content_margin_bottom = 16.0
	return style


static func row_style(
	selected: bool = false,
	tint: Color = ROW_PRIMARY,
	radius: int = 14
) -> StyleBoxFlat:
	var style := panel_style(
		ROW_SELECTED if selected else tint,
		Color.TRANSPARENT,
		radius,
		false
	)
	style.border_width_top = 0
	style.content_margin_left = 13.0
	style.content_margin_top = 8.0
	style.content_margin_right = 13.0
	style.content_margin_bottom = 8.0
	return style


static func indigo_frame(horizontal: float = 20.0, vertical: float = 14.0) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = INDIGO_FRAME
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_texture_margin(side, 12.0)
		style.set_content_margin(side, horizontal if side in [SIDE_LEFT, SIDE_RIGHT] else vertical)
	return style


static func indigo_rule() -> HSeparator:
	var separator := HSeparator.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(COPPER, 0.62)
	style.content_margin_top = 1
	style.content_margin_bottom = 0
	separator.add_theme_stylebox_override("separator", style)
	return separator


static func button_style(
	bg_color: Color,
	border_color: Color,
	_radius: int = 14
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = border_color
	style.set_border_width_all(1 if border_color.a > 0.0 else 0)
	style.content_margin_left = 15.0
	style.content_margin_top = 9.0
	style.content_margin_right = 15.0
	style.content_margin_bottom = 9.0
	return style


static func indigo_button(state: String, secondary: bool = false) -> StyleBoxFlat:
	match state:
		"hover":
			return button_style(INDIGO_HOVER, COPPER)
		"pressed":
			return button_style(Color("414a63"), GOLD_BRIGHT)
		"disabled":
			return button_style(Color(INDIGO, 0.22), Color(COPPER, 0.18))
		"focus":
			return focus_style()
		_:
			return button_style(Color.TRANSPARENT, Color.TRANSPARENT) if secondary else button_style(
				Color("2b3858"), Color(COPPER, 0.65))


static func indigo_action(button: Button, secondary: bool = false) -> void:
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		button.add_theme_stylebox_override(state, indigo_button(state, secondary))


static func touch_style(
	bg_color: Color = Color(1, 1, 1, 0.06),
	_border_color: Color = Color.TRANSPARENT,
	radius: int = 16
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg_color
	style.set_border_width_all(0)
	style.set_corner_radius_all(clampi(radius, 14, 38))
	style.corner_detail = 8
	style.content_margin_left = 8.0
	style.content_margin_top = 6.0
	style.content_margin_right = 8.0
	style.content_margin_bottom = 6.0
	style.shadow_color = Color(0, 0, 0, 0.34)
	style.shadow_size = 7
	style.shadow_offset = Vector2(0, 4)
	style.anti_aliasing = true
	return style


static func focus_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color.TRANSPARENT
	style.border_color = Color(GOLD, 0.52)
	style.set_border_width_all(1)
	style.expand_margin_left = 2.0
	style.expand_margin_top = 2.0
	style.expand_margin_right = 2.0
	style.expand_margin_bottom = 2.0
	return style


static func bar_background() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1, 1, 1, 0.075)
	style.set_border_width_all(0)
	style.set_corner_radius_all(5)
	return style


static func bar_fill(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(5)
	return style


static func scroll_track() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1, 1, 1, 0.025)
	style.set_corner_radius_all(4)
	style.content_margin_left = 2.0
	style.content_margin_right = 2.0
	return style


static func scroll_grabber(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(color, 0.46)
	style.set_corner_radius_all(4)
	style.content_margin_left = 2.0
	style.content_margin_right = 2.0
	return style


static func separator_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1, 1, 1, 0.075)
	style.content_margin_top = 1.0
	style.content_margin_bottom = 1.0
	return style


static func make_scrim(alpha: float = 0.60) -> ColorRect:
	var scrim := ColorRect.new()
	scrim.name = "Scrim"
	scrim.color = Color(SCRIM, clampf(alpha, 0.0, 1.0))
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return scrim


static func add_centered_panel(
	host: Control, preferred: Vector2, separation: int, dim: float = 0.24
) -> VBoxContainer:
	host.add_child(make_scrim(dim))
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", indigo_frame())
	host.add_child(panel)
	UILayout.bind_panel(host, panel, preferred)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", separation)
	panel.add_child(content)
	return content


static func add_service_footer(content: VBoxContainer, caption: String, close: Callable) -> Label:
	content.add_child(indigo_rule())
	var footer := UILayout.adaptive_row(content, 410)
	footer.add_theme_constant_override("separation", 12)
	content.add_child(footer)
	var feedback := make_label("", 16, SAGE)
	feedback.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	feedback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feedback.max_lines_visible = 2
	footer.add_child(feedback)
	var button := action(caption, PRIMARY_ACTION_FONT)
	button.custom_minimum_size = Vector2(150, 44)
	button.size_flags_horizontal = Control.SIZE_SHRINK_END
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	apply_button_icon(button, "back", 18)
	indigo_action(button, true)
	button.pressed.connect(close)
	footer.add_child(button)
	return feedback


static func apply_scroll_theme(scroll: ScrollContainer) -> void:
	if scroll == null:
		return
	scroll.add_theme_constant_override("scroll_width", 8)
	var style := StyleBoxFlat.new()
	style.bg_color = Color.TRANSPARENT
	style.draw_center = false
	style.set_border_width_all(0)
	style.set_corner_radius_all(0)
	style.content_margin_left = 0.0
	style.content_margin_top = 0.0
	style.content_margin_right = 0.0
	style.content_margin_bottom = 0.0
	scroll.add_theme_stylebox_override("panel", style)


static func make_scroll_fade(fade_color: Color = Color(0.04, 0.03, 0.055, 0.94)) -> TextureRect:
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([Color(fade_color, 0.0), fade_color])
	gradient.offsets = PackedFloat32Array([0.0, 1.0])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 4
	texture.height = 64
	texture.fill_from = Vector2(0.0, 0.0)
	texture.fill_to = Vector2(0.0, 1.0)
	var fade := TextureRect.new()
	fade.texture = texture
	fade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fade.stretch_mode = TextureRect.STRETCH_SCALE
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade.anchor_left = 0.0
	fade.anchor_top = 1.0
	fade.anchor_right = 1.0
	fade.anchor_bottom = 1.0
	fade.offset_left = 0.0
	fade.offset_top = -28.0
	fade.offset_right = 0.0
	fade.offset_bottom = 0.0
	return fade


static func make_label(
	text_value: String,
	font_size: int = 20,
	color: Color = TEXT
) -> Label:
	var label := Label.new()
	label.text = text_value
	font_size = maxi(UILayout.MIN_BODY_FONT, font_size)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if font_size >= 28:
		label.add_theme_font_override("font", get_heading_font())
	return label


static func make_heading(
	text_value: String,
	font_size: int = 32,
	color: Color = TEXT
) -> Label:
	var label := make_label(text_value, font_size, color)
	label.add_theme_font_override("font", get_heading_font())
	return label


static func make_body_label(
	text_value: String,
	font_size: int = 20,
	color: Color = TEXT_MUTED
) -> Label:
	var label := make_label(text_value, font_size, color)
	label.add_theme_font_override("font", get_body_font())
	return label


# Components own their signals and sounds. Only standard confirm actions
# opt into make_button's click sound.
static func action(caption: String, font_size: int = ACTION_FONT) -> Button:
	var button := Button.new()
	button.text = caption
	button.add_theme_font_override("font", get_heading_font())
	button.add_theme_font_size_override("font_size", font_size)
	return button


static func row_action(caption: String, width := 88, font_size := ACTION_FONT) -> Button:
	var button := action(caption, font_size)
	fit_row_action(button, width)
	return button


static func fit_row_action(button: Button, width: float, scale := 1.0) -> void:
	# A scrolling gesture may still cancel a press until the finger lifts.
	button.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
	button.custom_minimum_size = Vector2(width, 44) * scale
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.size_flags_horizontal = Control.SIZE_SHRINK_END


static func inventory_categories() -> Array:
	return [
		{"id": "weapon", "label": "武器"},
		{"id": "armor", "label": "防具"},
		{"id": "relic", "label": "饰品"},
		{"id": "items", "label": "道具"},
	]


static func inventory_category(kind: String, definition: Dictionary = {}) -> String:
	if kind != "equipment":
		return "items"
	var slot := str(definition.get("slot", ""))
	return slot if slot in ["weapon", "armor", "relic"] else ""


static func _inventory_button_style(bg: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(5)
	style.content_margin_left = 4
	style.content_margin_right = 4
	style.content_margin_top = 2
	style.content_margin_bottom = 2
	return style


static func inventory_action(caption: String, width := 62) -> Button:
	var button := row_action(caption, width, DENSE_ACTION_FONT)
	button.add_theme_stylebox_override("normal", _inventory_button_style(Color("2b3858"), Color(COPPER, 0.65)))
	button.add_theme_stylebox_override("hover", _inventory_button_style(Color("344265"), COPPER))
	button.add_theme_stylebox_override("pressed", _inventory_button_style(Color("414a63"), GOLD_BRIGHT))
	button.add_theme_stylebox_override("disabled", _inventory_button_style(Color("222d48"), Color(COPPER, 0.25)))
	var focus := _inventory_button_style(Color.TRANSPARENT, GOLD_BRIGHT)
	focus.draw_center = false
	button.add_theme_stylebox_override("focus", focus)
	button.add_theme_color_override("font_disabled_color", TEXT_MUTED)
	return button


static func inventory_tabs(entries: Array, selected: String, changed: Callable) -> HBoxContainer:
	var tabs := HBoxContainer.new()
	tabs.name = "InventoryTabs"
	tabs.add_theme_constant_override("separation", 4)
	var group := ButtonGroup.new()
	for entry: Dictionary in entries:
		var id := str(entry["id"])
		var tab := inventory_action(str(entry["label"]), 44)
		tab.name = "Tab_" + id
		tab.set_meta("inventory_tab", id)
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.toggle_mode = true
		tab.button_group = group
		tab.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tab.set_pressed_no_signal(id == selected)
		tab.disabled = bool(entry.get("disabled", false))
		tab.add_theme_stylebox_override("normal", _inventory_button_style(Color("222c46"), Color.TRANSPARENT))
		tab.add_theme_stylebox_override("hover", _inventory_button_style(Color("303a55"), Color.TRANSPARENT))
		var active := _inventory_button_style(Color("303b58"), GOLD)
		active.set_border_width_all(0)
		active.border_width_bottom = 2
		tab.add_theme_stylebox_override("pressed", active)
		tab.add_theme_stylebox_override("hover_pressed", active)
		tab.add_theme_color_override("font_pressed_color", GOLD_BRIGHT)
		if changed.is_valid():
			tab.pressed.connect(changed.bind(id))
		tabs.add_child(tab)
	return tabs


static func select_inventory_tab(bar: HBoxContainer, id: String) -> void:
	for tab: Button in bar.get_children():
		tab.set_pressed_no_signal(str(tab.get_meta("inventory_tab", "")) == id)


static func _inventory_label(text_value: String, size: int, ink: Color) -> Label:
	var result := make_label(text_value, size, ink)
	result.add_theme_font_size_override("font_size", size)
	result.add_theme_constant_override("outline_size", 0)
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return result


# Only the growing description wraps. The icon and the action column keep
# their widths, instead of turning into four stacked rows on a phone.
static func inventory_row(icon_id: String, title: String, details: String, meta: String, action_button: Button = null, equipped := false) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "InventoryRow"
	panel.set_meta("item_id", icon_id)
	var style := row_style(false, Color("303953") if equipped else ROW_SOFT, 6)
	style.content_margin_left = 7
	style.content_margin_right = 7
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	panel.add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	panel.add_child(row)
	if not icon_id.is_empty():
		var icon := make_item_icon(icon_id, 23)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(icon)
	var text := VBoxContainer.new()
	text.name = "RowText"
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text.add_theme_constant_override("separation", 1)
	row.add_child(text)
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 6)
	text.add_child(title_row)
	var number := DataDB.catalog_item_number(icon_id)
	if number > 0:
		var id_label := _inventory_label("#%03d" % number, 12, TEXT_MUTED)
		id_label.name = "CatalogNumber"
		id_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title_row.add_child(id_label)
	var heading := _inventory_label(title, 17, TEXT)
	heading.add_theme_font_override("font", get_heading_font())
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	heading.tooltip_text = title
	title_row.add_child(heading)
	if not details.is_empty():
		var detail := _inventory_label(details, 15, TEXT_MUTED)
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.add_child(detail)
	if not meta.is_empty() or action_button != null:
		var trailing := VBoxContainer.new()
		trailing.name = "RowActions"
		trailing.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		trailing.add_theme_constant_override("separation", 0)
		row.add_child(trailing)
		if not meta.is_empty():
			var value := _inventory_label(meta, 15, GOLD)
			value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			trailing.add_child(value)
		if action_button != null:
			trailing.add_child(action_button)
	return panel


static func add_inventory_footer(content: VBoxContainer, caption: String, close: Callable) -> Label:
	content.add_child(indigo_rule())
	var footer := HBoxContainer.new()
	footer.name = "InventoryFooter"
	footer.custom_minimum_size.y = 50
	footer.add_theme_constant_override("separation", 6)
	content.add_child(footer)
	var feedback := _inventory_label("", 15, SAGE)
	feedback.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	feedback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feedback.max_lines_visible = 2
	footer.add_child(feedback)
	var button := inventory_action(caption, 83)
	button.pressed.connect(close)
	footer.add_child(button)
	return feedback


static func make_button(caption: String, callback: Callable, font_size: int = ACTION_FONT) -> Button:
	var button := action(caption, font_size)
	button.add_theme_color_override("font_color", TEXT)
	button.add_theme_color_override("font_hover_color", GOLD_BRIGHT)
	button.add_theme_color_override("font_pressed_color", GOLD)
	button.add_theme_color_override("font_disabled_color", TEXT_DIM)
	indigo_action(button)
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(func() -> void: AudioManager.play_sfx("confirm"))
	if callback.is_valid():
		button.pressed.connect(callback)
	return button


static func clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


class _TouchScrollHelper extends Node:
	const DRAG_THRESHOLD := 8.0
	const MOUSE := -1
	const IDLE := -2

	var scroll: ScrollContainer
	var _pointer := IDLE
	var _dragging := false
	var _origin_y := 0.0
	var _last_y := 0.0

	func _init(target: ScrollContainer) -> void:
		scroll = target
		scroll.visibility_changed.connect(_finish)

	func _finish() -> void:
		_pointer = IDLE
		if _dragging:
			_dragging = false
			scroll.propagate_notification(Control.NOTIFICATION_SCROLL_END)

	func _can_start(pos: Vector2) -> bool:
		if not scroll.get_global_rect().has_point(pos):
			return false
		var current: Node = get_viewport().gui_get_hovered_control()
		if current is Control and current.get_global_rect().has_point(pos) and current != scroll and not scroll.is_ancestor_of(current):
			return false
		while current != null and current != scroll:
			if current is ScrollContainer or current is Slider or current is TextEdit or current is LineEdit or current is ScrollBar:
				if current.get_global_rect().has_point(pos):
					return false
			current = current.get_parent()
		return true

	func _cancel_press() -> void:
		if not _dragging:
			_dragging = true
			# Match native ScrollContainer: cancel BaseButton even if already at the edge.
			scroll.propagate_notification(Control.NOTIFICATION_SCROLL_BEGIN)

	func _input(event: InputEvent) -> void:
		if not scroll.is_visible_in_tree() or scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
			return
		if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT:
			return
		var touch := event is InputEventScreenTouch or event is InputEventScreenDrag
		if not touch and not (event is InputEventMouseButton or event is InputEventMouseMotion):
			return
		var motion := event is InputEventScreenDrag or event is InputEventMouseMotion
		var pos: Vector2 = event.position
		# Godot sends emulated mouse events before the corresponding touch.
		# Let GUI releases through for capture cleanup, but cancel before either one fires.
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			if _pointer >= 0 and not touch:
				if motion and (_dragging or absf(pos.y - _origin_y) >= DRAG_THRESHOLD):
					get_viewport().set_input_as_handled()
				elif not motion and not event.is_pressed():
					_check_release(event, pos)
			return
		var pointer: int = event.index if touch else MOUSE
		if not motion and event.is_pressed():
			if _pointer == IDLE and _can_start(pos):
				_pointer = pointer
				_origin_y = pos.y
				_last_y = pos.y
			elif _pointer != IDLE and touch and pointer != _pointer and scroll.get_global_rect().has_point(pos):
				get_viewport().set_input_as_handled()
			return
		if pointer != _pointer:
			return
		if not motion:
			_check_release(event, pos)
			_finish()
			return
		if _dragging or absf(pos.y - _origin_y) >= DRAG_THRESHOLD:
			_cancel_press()
			scroll.scroll_vertical -= roundi(pos.y - _last_y)
			_last_y = pos.y
			get_viewport().set_input_as_handled()

	func _check_release(event: InputEvent, pos: Vector2) -> void:
		if event.is_canceled() or absf(pos.y - _origin_y) >= DRAG_THRESHOLD:
			_cancel_press()


static func enable_touch_scroll(scroll: ScrollContainer) -> void:
	if scroll == null:
		return
	if scroll.has_meta("_touch_scroll_enabled"):
		return
	scroll.set_meta("_touch_scroll_enabled", true)
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	var helper := _TouchScrollHelper.new(scroll)
	helper.name = "TouchScrollHelper"
	scroll.add_child(helper)
