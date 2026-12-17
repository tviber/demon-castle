extends Control

signal closed
signal service_committed(result: Dictionary)

const Rules = preload("res://scripts/exploration/world_rules.gd")
const GoldBalance = preload("res://scripts/exploration/gold_balance.gd")
const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const DialogueCard = preload("res://scripts/exploration/dialogue_card.gd")
const Portraits = preload("res://scripts/exploration/dialogue_portraits.gd")

var _npc: Dictionary
var _feedback: Label
var _choices: Array[Button] = []
var _back: Button
var _finished := false
var _pages: Array[Dictionary] = []
var _read_page := false
var dialogue: DialogueCard


func show_npc(npc: Dictionary) -> void:
	_npc = npc
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	var options: Array = MissionDirector.service_options(str(npc["id"]))
	var vertical := options.size() > 1
	dialogue = DialogueCard.new()
	dialogue.name = "Dialogue"
	dialogue.inlay = true
	dialogue.choice_count = options.size()
	add_child(dialogue)
	_feedback = UIStyle.make_body_label("", 16, UIStyle.SAGE_SOFT)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.hide()
	dialogue.content.add_child(_feedback)
	# Scripted services price the NPC; mixed services price individual actions.
	if not options.is_empty() and (GoldBalance.costs_gold(npc) or options.any(GoldBalance.costs_gold)):
		var balance := GoldBalance.new()
		balance.size_flags_horizontal = SIZE_EXPAND_FILL
		dialogue.footer.add_child(balance)
	var actions: Container = dialogue.footer
	if vertical:
		actions = VBoxContainer.new()
		actions.name = "Choices"
		actions.add_theme_constant_override("separation", 6)
		dialogue.content.add_child(actions)
	for i in range(options.size()):
		var button := _button(str(options[i].get("label", "确认")))
		_choices.append(button)
		UIStyle.apply_button_icon(button, "selection-diamond", 13)
		if vertical:
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.size_flags_horizontal = SIZE_EXPAND_FILL
		actions.add_child(button)
		button.pressed.connect(_select.bind(i))
	_back = _button("返回", not _choices.is_empty())
	dialogue.footer.add_child(_back)
	if _choices.is_empty():
		DialogueCard.use_continue(_back)
		_back.pressed.connect(_continue)
		_pages = MissionDirector.passive_dialogue_pages(npc.get("commands", []), str(npc["label"]), npc.get("service") == "read")
		if _pages.is_empty() and npc.get("commands", []).is_empty():
			for text in npc.get("lines", []):
				_pages.append({"speaker": str(npc["label"]), "text": str(text)})
		_continue.call_deferred()
	else:
		UIStyle.apply_button_icon(_back, "back", 16)
		_back.pressed.connect(_close)
		_back.focus_next = _back.get_path_to(_choices[0])
		if vertical:
			_link_vertical_focus()
		else:
			_back.focus_neighbor_left = _back.get_path_to(_choices[0])
			_choices[0].focus_neighbor_right = _choices[0].get_path_to(_back)
		var entrance := _intro(npc)
		var intro: String = entrance.text
		var actor: String = entrance.actor
		var speaker := str(npc["label"]) if actor.is_empty() else Portraits.original_speaker(actor)
		dialogue.present(speaker, intro.trim_prefix("(%s：)" % speaker), actor)
		dialogue.body.visible = not intro.is_empty()
	# Enter immediately after opening a choice list must not buy or consume anything.
	_back.grab_focus()


func _continue() -> void:
	if _pages.is_empty():
		if _read_page:
			var result := MissionDirector.finish_passive_npc(str(_npc["id"]))
			if result.get("ok", false):
				service_committed.emit(result)
		_close()
		return
	var page := _pages.pop_front() as Dictionary
	_read_page = true
	dialogue.present(page["speaker"], page["text"], page.get("portrait", ""))


func _link_vertical_focus() -> void:
	for i in range(_choices.size()):
		var choice := _choices[i]
		if i > 0:
			choice.focus_neighbor_top = choice.get_path_to(_choices[i - 1])
		var next := _choices[i + 1] if i + 1 < _choices.size() else _back
		choice.focus_neighbor_bottom = choice.get_path_to(next)
	_back.focus_neighbor_top = _back.get_path_to(_choices.back())
	_back.focus_neighbor_bottom = _back.get_path_to(_choices[0])


func _intro(npc: Dictionary) -> Dictionary:
	var lines: Array[String] = []
	var actor := ""
	for cmd in npc.get("commands", []):
		if not _intro_guards_match(cmd.get("guards", [])):
			continue
		var op := str(cmd.get("op", ""))
		if op == "halt":
			break
		if op != "say":
			continue
		var args: Array = cmd.get("args", [])
		if args.size() >= 3 and not str(args[2]).is_valid_int():
			if lines.is_empty():
				actor = Portraits.original_actor(int(args[1]))
			lines.append(str(args[2]))
	if lines.is_empty():
		lines.append(MissionDirector.inspection_prompt(npc))
	return {"text": "\n".join(lines), "actor": actor}


func _intro_guards_match(raw_guards: Array) -> bool:
	return Rules.events_match(raw_guards, GameState.flags)


func _button(label: String, secondary: bool = false) -> Button:
	var button := UIStyle.action(label)
	button.custom_minimum_size = Vector2(114, 44)
	UIStyle.indigo_action(button, secondary)
	return button


func _select(index: int) -> void:
	if _finished or not visible or index < 0 or index >= _choices.size():
		return
	if _npc.get("service") == "read":
		var options := MissionDirector.service_options(str(_npc["id"]))
		if index >= options.size():
			return
		var pages := MissionDirector.passive_dialogue_pages(
			_npc.get("commands", []), str(_npc["label"]), true, int(options[index]["choice"])
		)
		var lines := PackedStringArray()
		for page in pages:
			lines.append(str(page["text"]))
		_feedback.text = "\n".join(lines)
		_feedback.visible = not _feedback.text.is_empty()
		dialogue.show_intro.call_deferred()
		AudioManager.play_sfx("confirm")
		return
	var npc_id := str(_npc["id"])
	var result: Dictionary = MissionDirector.commit_npc(npc_id, index)
	if bool(result.get("declined", false)):
		_close()
		return
	var message := str(result.get("message", ""))
	message = message.trim_prefix(dialogue.body.text + "\n")
	var ok := bool(result.get("ok", false))
	_feedback.text = message if ok or not message.is_empty() else "无法完成此操作。"
	_feedback.visible = not _feedback.text.is_empty()
	_feedback.add_theme_color_override("font_color", UIStyle.SAGE if ok else UIStyle.BLOOD_SOFT)
	if dialogue.choice_count > 1:
		dialogue.show_intro.call_deferred()
	if ok:
		AudioManager.play_sfx("confirm")
		var leave := result.has("completed_service") or result.has("destination_room")
		if not leave and (not DataDB.npc_active(GameState.current_room, _npc) or MissionDirector.service_options(npc_id).is_empty()):
			leave = not _feedback.visible
			if not leave:
				_finished = true
				dialogue.body.hide()
				DialogueCard.use_continue(_back)
				UIStyle.indigo_action(_back)
				for choice in _choices:
					choice.disabled = true
					choice.hide()
				_back.grab_focus()
		service_committed.emit(result)
		if leave:
			_close()


func _close() -> void:
	if not visible:
		return
	_finished = true
	hide()
	closed.emit()


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()
