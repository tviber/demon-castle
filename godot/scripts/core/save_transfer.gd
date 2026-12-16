extends VBoxContainer

const UIStyle = preload("res://scripts/exploration/ui_style.gd")

signal imported
signal feedback(message: String, ok: bool)

var _editor := TextEdit.new()
var _actions := HFlowContainer.new()
var _confirmation := VBoxContainer.new()
var _activate: bool
var _cancel: Button
var _paste_button: Button
var _import_button: Button


func _init(activate: bool) -> void:
	_activate = activate
	add_theme_constant_override("separation", 8)
	_editor.name = "SaveTransferText"
	_editor.placeholder_text = "在这里粘贴存档 JSON"
	_editor.custom_minimum_size.y = 96
	_editor.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_editor.add_theme_font_size_override("font_size", 14)
	add_child(_editor)
	add_child(_actions)
	if activate:
		_button(_actions, "导出存档（并复制）", _export)
	_paste_button = _button(_actions, "粘贴", _paste)
	_import_button = _button(_actions, "导入存档", _submit.bind(false))
	add_child(_confirmation)
	_confirmation.hide()
	var warning := UIStyle.make_label("导入将覆盖当前进度，确定继续？", 18, UIStyle.GOLD)
	warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirmation.add_child(warning)
	var choices := HFlowContainer.new()
	_confirmation.add_child(choices)
	_cancel = _button(choices, "取消", _show_confirmation.bind(false))
	_button(choices, "确认覆盖", _submit.bind(true))


func _button(row: Container, caption: String, callback: Callable) -> Button:
	var button := UIStyle.make_button(caption, callback, UIStyle.DENSE_ACTION_FONT)
	button.custom_minimum_size = Vector2(108, 42)
	row.add_child(button)
	return button


func focus_paste() -> void:
	_paste_button.grab_focus()


func _export() -> void:
	_editor.text = GameState.export_save_json()
	DisplayServer.clipboard_set(_editor.text)
	feedback.emit("存档已复制到剪贴板。", true)


func _paste() -> void:
	var clip := DisplayServer.clipboard_get()
	if clip.is_empty():
		feedback.emit("剪贴板为空。", false)
	else:
		_editor.text = clip


func _show_confirmation(enabled: bool) -> void:
	_confirmation.visible = enabled
	_editor.visible = not enabled
	_actions.visible = not enabled
	(_cancel if enabled else _import_button).grab_focus()


func _submit(confirmed: bool) -> void:
	var result := GameState.import_save_json(_editor.text, _activate, not confirmed)
	if result.get("confirm", false):
		feedback.emit("", true)
		_show_confirmation(true)
		return
	if confirmed:
		_show_confirmation(false)
	feedback.emit(result.message, result.ok)
	if result.ok:
		imported.emit()
