extends "res://tests/playtest/feedback_route.gd"

const ROOM := "gallery-approach"
const SCENE := 22
const POSITION := Vector2i(16, 8)
const FIRE_BOOK := "orig-book-27"
const INTRO := "我能够将你们各种属性的初级魔法等级提升到中级"
const CHOICES := [
	"炎系 · 消耗对应魔法书",
	"冰系 · 消耗对应魔法书",
	"雷系 · 消耗对应魔法书",
	"光系 · 消耗对应魔法书",
]


func run(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	GameState.new_game()
	GameState.inventory[FIRE_BOOK] = 1
	GameState.enter_room(ROOM, POSITION, false, SCENE)
	await _boot()
	if _expect("start below the original magic fairy", await _ready() and _where(ROOM, SCENE, POSITION.x, POSITION.y)):
		await _check_choices(screenshots)
	main.queue_free()
	await host.get_tree().process_frame
	return {
		"id": "npc-choices", "group": "feedback", "fixture": [ROOM, SCENE, POSITION.x, POSITION.y],
		"fixture_items": {FIRE_BOOK: 1}, "steps": rows, "passed": not failed,
	}


func _check_choices(screenshots: String) -> void:
	await _tap(KEY_UP)
	var overlay: Control = world._active_overlay
	if not _expect("bump opens magic fairy dialog", world._overlay_open and is_instance_valid(overlay)):
		return
	var buttons: Array[Button] = []
	for text in CHOICES:
		var choice := _find_button(overlay, text)
		if not _expect("choice is present: " + text, choice != null):
			return
		buttons.append(choice)
	var back := _find_button(overlay, "返回")
	if not _expect("back action is present", back != null):
		return
	var card: Control = overlay.dialogue
	var scroll := _nearest_scroll(buttons[0])
	var text_scroll := _nearest_scroll(card.body)
	_expect("choices share intro scroll, but Return is in the footer", scroll != null and scroll == text_scroll
		and _nearest_scroll(back) == null)
	if scroll == null:
		await _shot(screenshots, "npc-choices")
		return
	_expect("original introduction and text-only fairy", INTRO in card.body.text and card.body.is_visible_in_tree()
		and card.portrait.texture == null and not card.portrait.is_visible_in_tree())
	var first_rect := buttons[0].get_global_rect()
	var previous_end := 0.0
	for button in buttons:
		var rect := button.get_global_rect()
		var font := button.get_theme_font("font")
		var label_width := font.get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, button.get_theme_font_size("font_size")).x
		var margins := button.get_theme_stylebox("normal").get_minimum_size().x
		_expect("row never overlaps or truncates: " + button.text,
			is_equal_approx(rect.position.x, first_rect.position.x) and is_equal_approx(rect.size.x, first_rect.size.x)
			and rect.position.y >= previous_end - 0.1 and label_width + margins <= button.size.x)
		previous_end = rect.end.y
	var back_before := back.get_global_rect()
	await _shot(screenshots, "npc-choices")

	_expect("the potentially paid action is never preselected", back.has_focus() and not buttons[0].has_focus())
	await _tap(KEY_ENTER)
	if not _expect("Enter without choosing does not consume the book", await _ready()
		and GameState.item_count(FIRE_BOOK) == 1 and not GameState.flags.get("original-event-23", false)):
		return
	await _tap(KEY_UP)
	back = _find_button(world._active_overlay, "返回")
	card = world._active_overlay.dialogue
	overlay = world._active_overlay
	buttons = []
	for text in CHOICES:
		buttons.append(_find_button(overlay, text))
	scroll = _nearest_scroll(buttons[0])
	back_before = back.get_global_rect()
	await _tap(KEY_DOWN)
	_expect("Down navigates from the safe footer to the first choice", buttons[0].has_focus())
	await _tap(KEY_TAB)
	await host.get_tree().process_frame
	_expect("Tab reaches the ice option", buttons[1].has_focus() and _vertically_visible(scroll, buttons[1]))
	for index in [2, 3]:
		await _tap(KEY_DOWN)
		await host.get_tree().process_frame
		_expect("Down brings lower option into view: " + buttons[index].text,
			buttons[index].has_focus() and _vertically_visible(scroll, buttons[index]))
	_expect("Return does not move when the dialog scrolls", back.get_global_rect() == back_before)
	await _shot(screenshots, "npc-choices-focused")

	await _tap(KEY_ENTER)
	await host.get_tree().process_frame
	var feedback: Label = overlay._feedback
	_expect("Enter on light without its book shows the original message", feedback.is_visible_in_tree()
		and "你没有该属性的魔法书。" in feedback.text and _vertically_visible(scroll, feedback)
		and GameState.item_count(FIRE_BOOK) == 1 and not GameState.flags.get("original-event-26", false))
	await _shot(screenshots, "npc-choices-feedback")

	await _click(back)
	if not _expect("footer click closes without changing the room or book", await _ready()
		and _where(ROOM, SCENE, POSITION.x, POSITION.y) and GameState.item_count(FIRE_BOOK) == 1):
		return
	await _tap(KEY_UP)
	if not _expect("magic fairy can be reopened", world._overlay_open and is_instance_valid(world._active_overlay)):
		return
	await _click(_find_button(world._active_overlay, CHOICES[0]))
	_expect("clicking fire spends exactly the fire book and grants its original spell",
		GameState.item_count(FIRE_BOOK) == 0 and GameState.has_service_skill("helen", "fire-tornado")
		and GameState.flags.get("original-event-23", false) and not GameState.flags.get("original-event-26", false))
	await _dismiss()


func _nearest_scroll(control: Control) -> ScrollContainer:
	var ancestor := control.get_parent()
	while ancestor != null and not ancestor is ScrollContainer:
		ancestor = ancestor.get_parent()
	return ancestor as ScrollContainer


func _vertically_visible(scroll: ScrollContainer, control: Control) -> bool:
	var rect := control.get_global_rect()
	var visible_area := scroll.get_global_rect()
	return rect.position.y >= visible_area.position.y - 1.0 and rect.end.y <= visible_area.end.y + 1.0
