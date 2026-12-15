extends Control

signal closed
signal service_committed(result: Dictionary)

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const DialogueCard = preload("res://scripts/exploration/dialogue_card.gd")
const Portraits = preload("res://scripts/exploration/dialogue_portraits.gd")

var _npc: Dictionary
var _feedback: Label
var _choices: Array[Button] = []
var _back: Button
var _finished := false
var dialogue: DialogueCard


func show_npc(npc: Dictionary) -> void:
	_npc = npc
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	dialogue = DialogueCard.new()
	dialogue.name = "Dialogue"
	dialogue.inlay = true
	add_child(dialogue)
	_feedback = UIStyle.make_body_label("", 16, UIStyle.SAGE_SOFT)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.hide()
	dialogue.content.add_child(_feedback)
	var actions := HFlowContainer.new()
	actions.alignment = FlowContainer.ALIGNMENT_END
	actions.size_flags_horizontal = SIZE_EXPAND_FILL
	actions.add_theme_constant_override("h_separation", 8)
	actions.add_theme_constant_override("v_separation", 4)
	dialogue.footer.add_child(actions)
	var options: Array = MissionDirector.service_options(str(npc["id"]))
	for i in range(options.size()):
		var button := _button(str(options[i].get("label", "确认")))
		_choices.append(button)
		UIStyle.apply_button_icon(button, "selection-diamond", 13)
		actions.add_child(button)
		button.pressed.connect(_select.bind(i))
	_back = _button("返回", true)
	UIStyle.apply_button_icon(_back, "back", 16)
	_back.pressed.connect(_close)
	actions.add_child(_back)
	var entrance := _intro(npc)
	var intro: String = entrance.text
	var actor := Portraits.npc_actor(npc)
	var speaker := str(npc.get("label", "小精灵"))
	# Inspection hotspots with authored hero lines use the speaker, never a generic fairy.
	if actor.is_empty():
		var original: String = entrance.actor
		if not original.is_empty():
			actor = original
			speaker = str(DataDB.characters[actor]["name"])
			intro = intro.replace("(%s：)" % speaker, "")
	dialogue.present(speaker, intro, actor)
	(_back if _choices.is_empty() else _choices[0]).grab_focus()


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
				actor = MissionDirector.HEROES.get(int(args[1]), "")
			lines.append(str(args[2]))
	if lines.is_empty() and str(npc.get("service", "")) == "dialogue":
		for line in npc.get("lines", []):
			lines.append(str(line))
	return {"text": "\n".join(lines) if not lines.is_empty() else "请选择。", "actor": actor}



func _intro_guards_match(raw_guards: Array) -> bool:
	for raw_guard in raw_guards:
		for raw_term in str(raw_guard).split("&", false):
			var term := str(raw_term)
			if term.contains("=") or term.begins_with("item[") or term.begins_with("money<"):
				return false
			var negated := term.begins_with("!")
			if negated:
				term = term.substr(1)
			if not term.begins_with("event[") or not term.ends_with("]"):
				return false
			var event_id := int(term.trim_prefix("event[").trim_suffix("]"))
			var active := bool(GameState.flags.get("original-event-%d" % event_id, false))
			if active == negated:
				return false
	return true


func _button(label: String, secondary: bool = false) -> Button:
	var button := Button.new()
	button.text = label
	button.custom_minimum_size = Vector2(114, 44)
	UIStyle.indigo_action(button, secondary)
	button.add_theme_font_size_override("font_size", 18)
	return button


func _select(index: int) -> void:
	if _finished:
		return
	var npc_id := str(_npc["id"])
	var result: Dictionary = MissionDirector.commit_npc(npc_id, index)
	if bool(result.get("declined", false)):
		_close()
		return
	var message := str(result.get("message", ""))
	message = message.trim_prefix(dialogue.body.text + "\n")
	_feedback.show()
	_feedback.text = message if not message.is_empty() else ("已完成。" if bool(result.get("ok", false)) else "条件不符。")
	_feedback.add_theme_color_override("font_color", UIStyle.SAGE if bool(result.get("ok", false)) else UIStyle.BLOOD_SOFT)
	if bool(result.get("ok", false)):
		if not DataDB.npc_active(GameState.current_room, _npc) or MissionDirector.service_options(npc_id).is_empty():
			_finished = true
			dialogue.body.hide()
			_feedback.text = _feedback.text.replace("\n", "    ")
			for choice in _choices:
				choice.disabled = true
				choice.hide()
			_back.grab_focus()
		AudioManager.play_sfx("confirm")
		service_committed.emit(result)
		if result.has("destination_room"):
			_close()


func _close() -> void:
	_finished = true
	hide()
	closed.emit()


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()
