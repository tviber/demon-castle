extends Node

const SaveTransfer = preload("res://scripts/core/save_transfer.gd")
const DisplaySettings = preload("res://scripts/core/display_settings.gd")
const AudioSettings = preload("res://scripts/core/audio_settings.gd")
const WorldRules = preload("res://scripts/exploration/world_rules.gd")
const DoorShutter = preload("res://scripts/exploration/door_shutter.gd")
const UILayout = preload("res://scripts/core/ui_layout.gd")
const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const DialogueCard = preload("res://scripts/exploration/dialogue_card.gd")

const INK := UIStyle.TEXT
const WINE := UIStyle.BLOOD_SOFT
const GOLD := UIStyle.GOLD

var ui_layer: CanvasLayer
var battle_layer: CanvasLayer
var world: Node
var battle_scene: Node
var active_overlay: Control
var _modal_overlay: Control
var overlay_kind := ""
var _modal_kind := ""
var _modal_origin: Control
var cutscene_lines: Array = []
var cutscene_index := 0
var cutscene_effects: Array = []
var cutscene_flag := ""
var _cutscene_autosave := true
var cutscene_done: Callable
var intro_index := 0
var pending_boss_event: Dictionary = {}
var pending_scripted_battle: Dictionary = {}
var cutscene_title := ""
var cutscene_stage_default: Dictionary = {}
var cutscene_next_battle: Dictionary = {}
var _prologue := false
var _stage_changing := false
var _stage_pan: Tween
var _walk_sheets: Dictionary
var _cutscene_dracula_split := false
var _cutscene_split_tiles: Array = []
var _cutscene_stage_tile_size := 64
var _cutscene_stage_signature := ""
var _cutscene_stage_map: Sprite2D
var _cutscene_stage_actors: Node2D
var _cutscene_stage_world: Node2D
var _cutscene_stage_label: Label
var _cutscene_stage_panel: PanelContainer
var _story_dialogue: DialogueCard
var _story_hint: Label
var _story_skip: Button
var _story_next: Button
var _cutscene_actor_holders: Dictionary = {}
var _cutscene_actor_room := ""


func _ready() -> void:
	DisplaySettings.restore(get_window())
	_walk_sheets = JSON.parse_string(FileAccess.get_file_as_string("res://assets/characters/walk/walk_frames.json"))
	set_process_unhandled_input(true)
	_show_title()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_handle_back_request()


func _handle_back_request() -> void:
	if _modal_overlay != null:
		if _modal_kind == "import":
			_show_settings()
		else:
			_close_modal()
		return
	if active_overlay != null:
		return
	if battle_scene != null:
		return
	if world != null and is_instance_valid(world) and world.has_method("handle_back_request"):
		world.handle_back_request()


func _quit_game() -> void:
	get_tree().quit()


func _show_title() -> void:
	_clear_world()
	_clear_overlay()
	overlay_kind = "title"
	AudioManager.play_theme("title")
	var base := _new_screen()
	var design := base.size
	var compact := UILayout.is_compact(self) or design.y < 680
	var short := design.y < 470
	var background := TextureRect.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	if ResourceLoader.exists("res://assets/ui/key-art.webp"):
		background.texture = load("res://assets/ui/key-art.webp")
	else:
		background.modulate = Color(0.18, 0.14, 0.22, 1.0)
	base.add_child(background)
	var wash := ColorRect.new()
	wash.color = Color(0.025, 0.018, 0.04, 0.46)
	wash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.add_child(wash)
	var vignette := TextureRect.new()
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([
		Color(0.03, 0.02, 0.05, 0.72),
		Color(0.03, 0.02, 0.05, 0.0),
	])
	gradient.offsets = PackedFloat32Array([0.0, 0.72])
	var gradient_texture := GradientTexture2D.new()
	gradient_texture.gradient = gradient
	gradient_texture.width = 512
	gradient_texture.height = 512
	gradient_texture.fill = GradientTexture2D.FILL_LINEAR
	gradient_texture.fill_from = Vector2(0.0, 0.5)
	gradient_texture.fill_to = Vector2(1.0, 0.5)
	vignette.texture = gradient_texture
	vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vignette.stretch_mode = TextureRect.STRETCH_SCALE
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.add_child(vignette)

	var panel := PanelContainer.new()
	panel.name = "TitleCard"
	var style := UIStyle.glass_panel_style(18, Color(UIStyle.GLASS_ELEVATED, 0.84))
	if short:
		style.content_margin_top = 6
		style.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", style)
	base.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22 if compact else 36)
	margin.add_theme_constant_override("margin_right", 22 if compact else 36)
	margin.add_theme_constant_override("margin_top", 0 if short else (14 if compact else 32))
	margin.add_theme_constant_override("margin_bottom", 0 if short else (10 if compact else 22))
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 3 if compact else 10)
	margin.add_child(column)

	var heading := BoxContainer.new()
	heading.vertical = not short
	heading.add_theme_constant_override("separation", 12 if short else 4)
	column.add_child(heading)
	var title := UIStyle.make_heading("恶魔城", 32 if short else (38 if compact else 72))
	title.add_theme_constant_override("outline_size", 0)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 4)
	heading.add_child(title)
	heading.add_child(UIStyle.make_heading("血之召唤", 22 if compact else 38, UIStyle.BLOOD_SOFT))
	if not compact:
		var spacer := Control.new()
		spacer.custom_minimum_size.y = 20
		column.add_child(spacer)

	var start := _title_action(column, "开始游戏", "play", _request_new_game)
	var resume := _title_action(column, "继续游戏", "rotate-ccw", _continue_game)
	resume.disabled = not GameState.any_slot_saved()
	_title_action(column, "操作说明", "book-open", _show_guide)
	_title_action(column, "系统设置", "settings", _show_settings)
	_title_action(column, "退出游戏", "close", _quit_game)

	if not short:
		var note_spacer := Control.new()
		note_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		column.add_child(note_spacer)
	var note := Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.text = "原作版权归原权利人所有 · 非商业同人作品"
	note.add_theme_color_override("font_color", Color(UIStyle.TEXT_DIM, 0.86))
	note.add_theme_font_size_override("font_size", 15)
	column.add_child(note)
	var fit := func() -> void:
		var portrait := UILayout.is_portrait(self)
		var safe := UILayout.portrait_safe_rect(base, base.size)
		var preferred := Vector2(422, 330) if compact else Vector2(560, 610)
		var inset := Vector2(10 if compact or portrait else 64, 8)
		UILayout.place_panel(panel, safe, preferred, inset)
		if not portrait:
			panel.position.x = safe.position.x + inset.x
	base.resized.connect(fit)
	panel.minimum_size_changed.connect(fit)
	fit.call()
	(start if resume.disabled else resume).grab_focus()
	_fade_in(base)


func _title_action(column: VBoxContainer, caption: String, icon: String, callback: Callable) -> Button:
	var button := UIStyle.make_button(caption, callback, UIStyle.PRIMARY_ACTION_FONT)
	button.custom_minimum_size.y = 44 if UILayout.is_compact(self) else 52
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	UIStyle.apply_button_icon(button, icon, UIStyle.PRIMARY_ACTION_FONT)
	column.add_child(button)
	return button


func _modal_back_button() -> Button:
	var close := UIStyle.make_button("返回", _close_modal)
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	close.custom_minimum_size = Vector2(130, 44)
	UIStyle.apply_button_icon(close, "back", 18)
	return close


func _show_settings() -> void:
	_close_modal()
	_modal_kind = "settings"
	var screen := _new_modal_screen()
	var column := UIStyle.add_centered_panel(screen, Vector2(660, 0), 10, 0.60)
	column.add_child(UIStyle.make_heading("系统设置", 28))
	column.add_child(UIStyle.indigo_rule())
	var audio := AudioSettings.new()
	column.add_child(audio)
	column.add_child(DisplaySettings.new())
	var export_button := UIStyle.make_button("导出存档", _copy_title_save)
	export_button.name = "TitleSaveExport"
	export_button.custom_minimum_size.y = 44
	export_button.disabled = not GameState.any_slot_saved()
	var row := HBoxContainer.new()
	column.add_child(row)
	var import_button := UIStyle.make_button("导入存档", _show_title_import)
	import_button.name = "TitleSaveImport"
	for button: Button in [import_button, export_button]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
	column.add_child(_modal_back_button())
	audio.focus_music()
	_fade_in(screen)


func _show_title_import() -> void:
	_close_modal()
	_modal_kind = "import"
	var screen := _new_modal_screen()
	var column := UIStyle.add_centered_panel(screen, Vector2(660, 0), 10, 0.60)
	column.add_child(UIStyle.make_heading("导入存档", 28))
	var transfer := SaveTransfer.new(false)
	column.add_child(transfer)
	var status := UIStyle.add_service_footer(column, "返回", _show_settings)
	transfer.feedback.connect(func(message: String, ok: bool):
		status.text = message
		status.add_theme_color_override("font_color", UIStyle.SAGE if ok else UIStyle.BLOOD_SOFT)
	)
	transfer.imported.connect(func():
		_show_title()
		_show_toast("存档已导入。")
	)
	transfer.focus_paste()
	_fade_in(screen)


func _copy_title_save() -> void:
	var exported := GameState.export_saved_game_json()
	if exported.is_empty():
		_show_toast("没有可读取的存档，原文件未改动。")
		return
	DisplayServer.clipboard_set(exported)
	_show_toast("存档已复制到剪贴板。")


func _request_new_game() -> void:
	if not GameState.has_save():
		_begin_new_game()
		return
	_show_confirm(
		"覆盖现有存档？",
		"新游戏会覆盖当前存档，已有的队伍、装备和探索进度将不会保留。",
		"开始新游戏",
		Callable(self, "_begin_new_game")
	)


func _begin_new_game() -> void:
	GameState.new_game()
	intro_index = 0
	_show_intro_slide()


func _continue_game() -> void:
	if GameState.load_game():
		_start_world()
		return
	_show_toast("存档无法读取，原文件仍保留。" if GameState.any_slot_saved() else "没有可用存档。")


func _show_intro_slide() -> void:
	_clear_overlay()
	overlay_kind = "intro"
	AudioManager.play_theme("intro")
	var slides: Array = DataDB.story.get("introSlides", [])
	if intro_index >= slides.size():
		_start_world()
		return
	var slide: Dictionary = slides[intro_index]
	var screen := _new_screen()
	var compact := UILayout.is_compact(self)
	var background := TextureRect.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	var art_path := "res://assets/ui/key-art.webp"
	if intro_index == 2:
		art_path = DataDB.battle_background("gate")
	if ResourceLoader.exists(art_path):
		background.texture = load(art_path)
	else:
		background.modulate = Color(0.12, 0.09, 0.14, 1.0)
	screen.add_child(background)
	var wash := ColorRect.new()
	wash.color = Color(0.03, 0.02, 0.05, 0.52)
	wash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(wash)
	var panel := PanelContainer.new()
	panel.name = "IntroCard"
	panel.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(
		18,
		UIStyle.GLASS_ELEVATED,
		true
	))
	screen.add_child(panel)
	UILayout.bind_panel(screen, panel, Vector2(INF, 218) if compact else Vector2(780, 256), Vector2(12, 12), true)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20 if compact else 34)
	margin.add_theme_constant_override("margin_right", 20 if compact else 34)
	margin.add_theme_constant_override("margin_top", 14 if compact else 22)
	margin.add_theme_constant_override("margin_bottom", 12 if compact else 22)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 5 if compact else 8)
	margin.add_child(column)
	column.add_child(_label(str(slide.get("kicker", "")), 14 if compact else 16, GOLD))
	column.add_child(_label(str(slide.get("title", "")), 30 if compact else 42, WINE))
	var text := _label(str(slide.get("text", "")), 16 if compact else 21, INK)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(text)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	column.add_child(footer)
	var spacer_intro := Control.new()
	spacer_intro.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer_intro)
	if intro_index < slides.size() - 1:
		var skip_button := UIStyle.make_button("跳过", Callable(self, "_skip_intro"))
		skip_button.custom_minimum_size = Vector2(78, 44)
		skip_button.focus_mode = Control.FOCUS_NONE
		footer.add_child(skip_button)
	var next_text := "进入恶魔城" if intro_index >= slides.size() - 1 else "继续"
	var next_button := UIStyle.make_button(next_text, Callable(self, "_next_intro_slide"))
	next_button.custom_minimum_size = Vector2(102, 44)
	next_button.focus_mode = Control.FOCUS_NONE
	footer.add_child(next_button)
	var counter := _label("%d / %d" % [intro_index + 1, slides.size()], 16 if compact else 17, UIStyle.TEXT_MUTED)
	if compact:
		var counter_panel := PanelContainer.new()
		counter_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		counter_panel.offset_left = -106.0
		counter_panel.offset_top = 16.0
		counter_panel.size = Vector2(92.0, 36.0)
		var counter_style := StyleBoxFlat.new()
		counter_style.bg_color = UIStyle.BG
		counter_style.set_border_width_all(0)
		counter_style.set_corner_radius_all(14)
		counter_panel.add_theme_stylebox_override("panel", counter_style)
		counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		counter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		counter.add_theme_color_override("font_color", UIStyle.TEXT)
		counter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		counter_panel.add_child(counter)
		screen.add_child(counter_panel)
	else:
		counter.position = Vector2(886.0, 620.0)
		counter.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
		screen.add_child(counter)
	screen.gui_input.connect(_on_story_input.bind(_next_intro_slide))
	_fade_in(screen)


func _on_story_input(event: InputEvent, advance: Callable) -> void:
	# Android may deliver both a touch and its emulated mouse press.
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or \
			(event is InputEventScreenTouch and event.pressed and event.index == 0):
		if active_overlay != null:
			active_overlay.accept_event()
		advance.call()


func _skip_intro() -> void:
	_start_world()


func _next_intro_slide() -> void:
	intro_index += 1
	_show_intro_slide()


func _start_world() -> void:
	_clear_overlay()
	_clear_world()
	if ui_layer == null:
		ui_layer = CanvasLayer.new()
		ui_layer.layer = 50
		add_child(ui_layer)
	_instantiate_world()


func _instantiate_world() -> void:
	if not ResourceLoader.exists("res://scenes/exploration.tscn"):
		_show_missing_scene("探索场景尚未就绪")
		return
	for node in get_tree().get_nodes_in_group("exploration_world"):
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		node.queue_free()
	var packed: PackedScene = load("res://scenes/exploration.tscn")
	world = packed.instantiate()
	world.add_to_group("exploration_world")
	add_child(world)
	if world.has_signal("encounter_requested"):
		world.connect("encounter_requested", Callable(self, "_on_encounter_requested"))
	if world.has_signal("boss_requested"):
		world.connect("boss_requested", Callable(self, "_on_boss_requested"))
	if world.has_signal("room_entered"):
		world.connect("room_entered", Callable(self, "_on_room_entered"))
	if world.has_signal("cutscene_requested"):
		world.connect("cutscene_requested", Callable(self, "_on_cutscene_requested"))
	if world.has_signal("title_requested"):
		world.connect("title_requested", Callable(self, "_on_title_requested"))
	if world.has_method("setup"):
		world.setup(GameState.current_room, GameState.player_tile, GameState.player_direction)


func _on_title_requested() -> void:
	# Save first so the title screen's "Continue" resumes at the current room,
	# then tear the world down and show the title.
	GameState.save_game()
	_show_title()


func _reload_world() -> void:
	if world != null and is_instance_valid(world) and world.has_method("refresh_room"):
		world.refresh_room()
		if world.has_method("set_world_paused"):
			world.set_world_paused(false)
		var room: Dictionary = DataDB.room(GameState.current_room)
		AudioManager.play_room(room)
		return
	if world != null:
		world.queue_free()
		world = null
	await get_tree().process_frame
	_instantiate_world()


func _clear_world() -> void:
	if world != null and is_instance_valid(world):
		world.queue_free()
	world = null
	for node in get_tree().get_nodes_in_group("exploration_world"):
		if is_instance_valid(node):
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			node.queue_free()


func _on_room_entered(room_data: Dictionary) -> void:
	# 单一存档职责：换房自动存档统一由探索层 exploration._announce_room_entry
	# 内的 _gameState_autosave_if_needed 负责，这里只做章节同步/音频/横幅，
	# 不再重复 save_game()，保证每次换房只写一次盘。
	var room_id := str(room_data.get("id", GameState.current_room))
	var room: Dictionary = DataDB.room(room_id)
	GameState.sync_chapter_to_progress()
	GameState.state_changed.emit()
	AudioManager.play_room(room)
	var event: Dictionary = room.get("event", {})
	if _resume_interrupted_victory(event):
		return
	var arrival := str(event.get("arrival", ""))
	if not arrival.is_empty() and not GameState.flags.get(str(event.get("flag", "")), false):
		_play_cutscene(arrival, Callable(self, "_finish_dracula_arrival").bind(event))
	elif GameState.current_original_scene == 93 and GameState.flags.get("draculaDefeated", false):
		if not GameState.flags.get("dracula-aftermath-complete", false):
			_play_cutscene("dracula-post", Callable(self, "_show_dracula_credits"))
		elif not GameState.flags.get("dracula-credits-seen", false):
			_show_dracula_credits()


func _resume_interrupted_victory(event: Dictionary) -> bool:
	# v0.0.3 could save a victory without its progression sigil.
	# Complete only the missing aftermath, never the fight's reward.
	var scene := GameState.current_original_scene
	if int(event.get("originalSourceScene", -1)) != scene or not GameState.flags.get(str(event.get("flag", "")), false):
		return false
	var destination := {}
	match scene:
		31:
			if GameState.flags.get("sigilIce", false):
				return false
			var post: Dictionary = DataDB.story.get("cutscenes", {}).get(str(event["post"]), {})
			GameState.apply_story_effects(post.get("effects", []))
			GameState.save_game()
			return true
		38:
			if GameState.flags.get("sigilFire", false):
				return false
			destination = {"destination_scene": 105, "destination_tile": Vector2i(4, 8), "destination_direction": "down"}
		55:
			if GameState.flags.get("sigilDawn", false):
				return false
			destination = {"destination_scene": 107}
		_:
			return false
	destination["destination_room"] = DataDB.room_for_original_scene(int(destination["destination_scene"]))
	destination["ok"] = true
	_play_cutscene(str(event["post"]), Callable(self, "_after_boss_cutscene").bind(str(event["id"]), destination), false)
	return true


func _finish_dracula_arrival(event: Dictionary) -> void:
	# Old saves could recruit Asura in the basement. Do not take him out of
	# the roster, reset his build, or grant his starting gear a second time.
	if GameState.party.has("asura"):
		GameState.flags["asuraJoined"] = true
		GameState.flags["original-event-95"] = true
		_start_dracula_confrontation(event)
	else:
		_play_cutscene("dracula-asura-joins", Callable(self, "_start_dracula_confrontation").bind(event))


func _start_dracula_confrontation(event: Dictionary) -> void:
	# Original scene 92 grants these before Dracula speaks. Treat reloading
	# the encounter checkpoint as a retry, not an unlimited source of items.
	if not GameState.flags.get("dracula-supplies-granted", false):
		GameState.flags["dracula-supplies-granted"] = true
		GameState.apply_loot({"items": {"orig-item-109": 1, "orig-item-110": 1, "golden-potion": 1}})
	_on_boss_requested(event)


func _on_encounter_requested(encounter_id: String) -> void:
	if not DataDB.encounters.has(encounter_id):
		_reload_world()
		return
	_start_battle(encounter_id, {"boss": false})


func _on_boss_requested(event_data: Dictionary) -> void:
	if event_data.is_empty():
		_reload_world()
		return
	if not WorldRules.encounter_available(event_data, GameState.flags, GameState.visit_flags):
		_reload_world()
		return
	pending_boss_event = event_data.duplicate(true)
	var pre_id := str(event_data.get("pre", ""))
	if not pre_id.is_empty() and DataDB.story.get("cutscenes", {}).has(pre_id):
		_play_cutscene(pre_id, Callable(self, "_start_pending_boss_battle"))
	else:
		_start_pending_boss_battle()


func _start_pending_boss_battle() -> void:
	var encounter_id := _resolve_boss_encounter(pending_boss_event)
	if encounter_id.is_empty() or not DataDB.encounters.has(encounter_id):
		pending_boss_event = {}
		_reload_world()
		return
	var options := {"boss": true, "event": pending_boss_event}
	var scene := int(pending_boss_event.get("source_scene", -1))
	if int(TIME_MAZE_RESTOCK_SCENES.get(encounter_id, -2)) == scene:
		options.merge(DataDB.time_maze_fight_rules(scene))
	_start_battle(encounter_id, options)


func _resolve_boss_encounter(event_data: Dictionary) -> String:
	# GDScript's `or` always returns a bool, so `x.get("key", []) or []` makes
	# the loop iterate over `false`.  Keep the value as a Variant and type-check
	# it explicitly before iterating.
	var variants_value: Variant = event_data.get("encounter_variants", [])
	if variants_value is Array:
		for raw_variant in variants_value:
			if not (raw_variant is Dictionary):
				continue
			var variant: Dictionary = raw_variant
			var requirement_value: Variant = variant.get("requires", {})
			var requirement: Dictionary = requirement_value if requirement_value is Dictionary else {}
			if bool(GameState.meets_requirement(requirement).get("ok", false)):
				return str(variant.get("encounter", ""))
	return str(event_data.get("encounter", ""))


func _start_battle(encounter_id: String, options: Dictionary = {}) -> void:
	if battle_scene != null and is_instance_valid(battle_scene):
		return
	AudioManager.play_sfx("encounter")
	AudioManager.play_theme("boss" if bool(options.get("boss", false)) else "battle")
	if not ResourceLoader.exists("res://scenes/battle.tscn"):
		_show_missing_scene("战斗场景尚未就绪")
		_reload_world()
		return
	if world != null and world.has_method("set_world_paused"):
		world.set_world_paused(true)
	var packed: PackedScene = load("res://scenes/battle.tscn")
	battle_scene = packed.instantiate()
	if battle_layer == null:
		battle_layer = CanvasLayer.new()
		battle_layer.layer = 60
		add_child(battle_layer)
	battle_layer.add_child(battle_scene)
	if battle_scene.has_signal("battle_finished"):
		battle_scene.connect("battle_finished", Callable(self, "_on_battle_finished"))
	if battle_scene.has_method("setup"):
		battle_scene.setup(encounter_id, options)


# The two illusion trials and the true gate's repeatable guardian. Dracula
# and ordinary fights use different encounters and never restock the shop.
const TIME_MAZE_RESTOCK_SCENES := {
	"event-dread-lord": 113,
	"event-time-gate-duke": 114,
	"event-time-gate-dragon": 115,
}


func _on_battle_finished(result: Dictionary) -> void:
	var victory := bool(result.get("victory", false))
	var defeat := bool(result.get("defeat", false))
	var fled := bool(result.get("fled", false))
	if battle_scene != null:
		battle_scene.queue_free()
		battle_scene = null
	if not pending_scripted_battle.is_empty():
		var after_id := str(pending_scripted_battle.get("after_cutscene", ""))
		pending_scripted_battle = {}
		if not after_id.is_empty() and DataDB.story.get("cutscenes", {}).has(after_id):
			_play_cutscene(after_id, Callable(self, "_reload_world"))
		else:
			_reload_world()
		return
	if defeat:
		var boss := pending_boss_event
		pending_boss_event = {}
		var defeat_scene := str(boss.get("originalDefeat", ""))
		if (
			not defeat_scene.is_empty()
			and str(boss.get("encounter", "")) == str(result.get("encounter_id", ""))
			and DataDB.active_scene_for_room(GameState.current_room) == int(boss.get("originalSourceScene", -1))
			and not GameState.flags.get(str(boss.get("flag", "")), false)
			and not GameState.flags.get("original-event-%d" % int(boss.get("originalDoneEvent", -1)), false)
		):
			# Scene 16's lost battle restores the party and resumes at Alice.
			GameState.rest_party()
			_play_cutscene(defeat_scene, Callable(self, "_reload_world"))
			return
		AudioManager.play_sfx("defeat")
		_show_game_over()
		return
	if victory and not fled and not pending_boss_event.is_empty():
		var event := pending_boss_event.duplicate(true)
		pending_boss_event = {}
		var encounter := str(event.get("encounter", ""))
		if TIME_MAZE_RESTOCK_SCENES.has(encounter) \
				and event.get("source_scene") == TIME_MAZE_RESTOCK_SCENES[encounter] \
				and result.get("encounter_id", "") == encounter:
			GameState.restock_limited_shop("scene-26-main")
		var flag := str(event.get("flag", ""))
		if not flag.is_empty():
			GameState.flags[flag] = true
		var visit_group := str(event.get("visit_group", ""))
		if not visit_group.is_empty():
			GameState.visit_flags[visit_group] = true
		var reward: Dictionary = event.get("reward", {})
		if not reward.is_empty():
			GameState.apply_loot(reward)
		var original_result: Dictionary = MissionDirector.resolve_victory(GameState.current_room, event)
		var event_id := str(event.get("id", ""))
		if event_id == "dracula":
			# Scene 93 has its own resumable dialogue and credits checkpoint.
			GameState.enter_room(GameState.current_room, Vector2i(13, 12), false, 93)
			GameState.player_direction = "up"
			GameState.save_game()
		var post_id := str(event.get("post", ""))
		var post: Dictionary = DataDB.story.get("cutscenes", {}).get(post_id, {})
		if not post.get("lines", []).is_empty():
			# Commit victory, aftermath rewards and (when applicable) arrival
			# together. A quit before then can retry from the pre-fight save.
			_play_cutscene(post_id, Callable(self, "_after_boss_cutscene").bind(event_id, original_result), false)
		else:
			if not post.get("effects", []).is_empty():
				GameState.apply_story_effects(post["effects"])
			_after_boss_cutscene(str(event.get("id", "")), original_result)
		return
	pending_boss_event = {}
	if fled:
		_show_toast("成功脱离战斗。")
	GameState.save_game()
	_reload_world()


func _after_boss_cutscene(event_id: String, original_result: Dictionary = {}) -> void:
	if event_id == "dracula":
		GameState.save_game()
		_show_dracula_credits()
	elif is_instance_valid(world) and original_result.get("ok", false) and original_result.has("destination_room"):
		# Exploration owns the arrival checkpoint.
		world.set_world_paused(false)
		world._teleport_original_service(original_result)
	else:
		GameState.save_game()
		_reload_world()


func _show_game_over() -> void:
	_clear_overlay()
	overlay_kind = "game_over"
	AudioManager.play_theme("sorrow")
	var screen := _new_screen()
	var compact := UILayout.is_compact(self)
	screen.add_child(UIStyle.make_scrim(0.62))
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(26))
	screen.add_child(panel)
	UILayout.bind_panel(screen, panel, Vector2(640, 350))
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24 if compact else 40)
	margin.add_theme_constant_override("margin_right", 24 if compact else 40)
	margin.add_theme_constant_override("margin_top", 18 if compact else 30)
	margin.add_theme_constant_override("margin_bottom", 18 if compact else 30)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8 if compact else 12)
	margin.add_child(column)
	column.add_child(_label("旅途尚未结束", 44, WINE))
	var text := _label(
		"伙伴们在祈祷的烛光中重新站起。\n"
		+ "没有存档会消失，也不会失去任何同伴。\n"
		+ "回到最近的祈祷点，再试一次吧。",
		20,
		INK
	)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(text)
	var buttons := UILayout.adaptive_row(screen, 540)
	buttons.add_theme_constant_override("separation", 14)
	column.add_child(buttons)
	var retry := UIStyle.make_button("回到祈祷点", Callable(self, "_retry_from_sanctuary"), UIStyle.PRIMARY_ACTION_FONT)
	retry.custom_minimum_size = Vector2(210, 44 if compact else 52)
	UIStyle.apply_button_icon(retry, "rotate-ccw", 18)
	buttons.add_child(retry)
	var title_button := UIStyle.make_button("回到标题", Callable(self, "_return_to_title"), UIStyle.PRIMARY_ACTION_FONT)
	title_button.custom_minimum_size = Vector2(160, 44 if compact else 52)
	UIStyle.apply_button_icon(title_button, "back", 18)
	buttons.add_child(title_button)
	_fade_in(screen)


func _retry_from_sanctuary() -> void:
	_clear_overlay()
	GameState.rest_party()
	GameState.enter_room(GameState.last_sanctuary, Vector2i(-1, -1))
	GameState.save_game()
	_reload_world()


func _on_cutscene_requested(cutscene_id: String) -> void:
	if cutscene_id.is_empty():
		return
	_play_cutscene(cutscene_id, Callable(self, "_resume_world"))


func _play_cutscene(cutscene_id: String, on_done: Callable = Callable(), autosave: bool = true) -> void:
	_cutscene_autosave = autosave
	var cutscenes: Dictionary = DataDB.story.get("cutscenes", {})
	if not cutscenes.has(cutscene_id):
		if on_done.is_valid():
			on_done.call()
		return
	if world != null and world.has_method("set_world_paused"):
		world.set_world_paused(true)
	var scene: Dictionary = cutscenes[cutscene_id]
	_prologue = cutscene_id.begins_with("intro-")
	_stage_changing = false
	cutscene_lines = scene.get("lines", [])
	cutscene_index = 0
	cutscene_effects = scene.get("effects", [])
	cutscene_flag = str(scene.get("flag", ""))
	cutscene_title = str(scene.get("title", ""))
	cutscene_stage_default = scene.get("stage", {}).duplicate(true) if scene.get("stage") is Dictionary else {}
	cutscene_next_battle = scene.get("next_battle", {}) if scene.get("next_battle") is Dictionary else {}
	_cutscene_dracula_split = false
	_cutscene_split_tiles = []
	_cutscene_stage_signature = ""
	_cutscene_actor_holders.clear()
	_cutscene_actor_room = ""
	cutscene_done = on_done
	GameState.event_seen[cutscene_id] = true
	_build_cutscene_overlay(scene)
	_render_cutscene_line()


func _build_cutscene_overlay(scene: Dictionary) -> void:
	_clear_overlay()
	overlay_kind = "cutscene"
	var screen := _new_screen()
	var compact := UILayout.is_compact(self)

	var backdrop_fill := ColorRect.new()
	backdrop_fill.color = Color(0.04, 0.03, 0.06, 1.0)
	backdrop_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(backdrop_fill)

	var stage_clip := Control.new()
	stage_clip.name = "CutsceneStageClip"
	stage_clip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage_clip.clip_contents = true
	stage_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(stage_clip)

	_cutscene_stage_world = Node2D.new()
	_cutscene_stage_world.name = "CutsceneWorld"
	stage_clip.add_child(_cutscene_stage_world)

	_cutscene_stage_map = Sprite2D.new()
	_cutscene_stage_map.name = "StageMap"
	_cutscene_stage_map.centered = false
	_cutscene_stage_map.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_cutscene_stage_world.add_child(_cutscene_stage_map)

	_cutscene_stage_actors = Node2D.new()
	_cutscene_stage_actors.name = "StageActors"
	_cutscene_stage_actors.y_sort_enabled = true
	_cutscene_stage_world.add_child(_cutscene_stage_actors)

	var bottom_grad := Gradient.new()
	bottom_grad.offsets = PackedFloat32Array([0.0, 0.62, 1.0])
	bottom_grad.colors = PackedColorArray([
		Color(0.03, 0.02, 0.05, 0.0),
		Color(0.03, 0.02, 0.05, 0.14),
		Color(0.03, 0.02, 0.05, 0.72),
	])
	var bottom_tex := GradientTexture2D.new()
	bottom_tex.gradient = bottom_grad
	bottom_tex.width = 64
	bottom_tex.height = 256
	bottom_tex.fill = GradientTexture2D.FILL_LINEAR
	bottom_tex.fill_from = Vector2(0.5, 0.0)
	bottom_tex.fill_to = Vector2(0.5, 1.0)
	var vignette := TextureRect.new()
	vignette.texture = bottom_tex
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vignette.stretch_mode = TextureRect.STRETCH_SCALE
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(vignette)

	_cutscene_stage_panel = PanelContainer.new()
	_cutscene_stage_panel.name = "StageLabelPanel"
	_cutscene_stage_panel.position = Vector2(12.0 if compact else 18.0, 12.0 if compact else 16.0)
	_cutscene_stage_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var badge_style := StyleBoxFlat.new()
	badge_style.bg_color = Color(0.06, 0.05, 0.09, 0.80)
	badge_style.border_color = Color(UIStyle.GOLD, 0.38)
	badge_style.border_width_left = 3
	badge_style.border_width_top = 1
	badge_style.border_width_right = 1
	badge_style.border_width_bottom = 1
	badge_style.corner_radius_top_left = 4
	badge_style.corner_radius_bottom_left = 4
	badge_style.corner_radius_top_right = 12
	badge_style.corner_radius_bottom_right = 12
	badge_style.content_margin_left = 10.0
	badge_style.content_margin_top = 5.0
	badge_style.content_margin_right = 14.0
	badge_style.content_margin_bottom = 5.0
	_cutscene_stage_panel.add_theme_stylebox_override("panel", badge_style)
	screen.add_child(_cutscene_stage_panel)
	var badge_row := HBoxContainer.new()
	badge_row.add_theme_constant_override("separation", 7)
	_cutscene_stage_panel.add_child(badge_row)
	badge_row.add_child(UIStyle.make_icon("sparkles", 14, UIStyle.GOLD))
	_cutscene_stage_label = UIStyle.make_heading(str(scene.get("title", "剧情")), 16 if compact else 17, UIStyle.TEXT)
	badge_row.add_child(_cutscene_stage_label)

	_story_dialogue = DialogueCard.new()
	_story_dialogue.name = "StoryDialogue"
	_story_dialogue.story = true
	screen.add_child(_story_dialogue)
	_story_hint = _label("", 15, UIStyle.TEXT_MUTED)
	_story_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_story_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_story_dialogue.footer.add_child(_story_hint)
	_story_skip = UIStyle.make_button("跳过", Callable(self, "_finish_cutscene").bind(true))
	_story_skip.focus_mode = Control.FOCUS_NONE
	UIStyle.indigo_action(_story_skip, true)
	_story_dialogue.footer.add_child(_story_skip)
	_story_next = UIStyle.make_button("继续", Callable(self, "_advance_cutscene"))
	_story_next.focus_mode = Control.FOCUS_NONE
	DialogueCard.use_continue(_story_next)
	_story_dialogue.footer.add_child(_story_next)

	screen.gui_input.connect(_on_story_input.bind(_advance_cutscene))
	# The stage already fades over its own opaque backdrop. Fading the canvas
	# too would expose the paused exploration camera beneath that backdrop.
	_fade_in(_story_dialogue)


func _reveal_stage(shutter: CanvasLayer) -> void:
	await shutter.move_to(0.0)
	shutter.queue_free()


func _render_cutscene_line() -> void:
	if active_overlay == null:
		return
	if cutscene_index >= cutscene_lines.size():
		_finish_cutscene(false)
		return
	var line: Dictionary = cutscene_lines[cutscene_index]
	var screen := active_overlay
	var my_index := cutscene_index
	var shutter: CanvasLayer
	if line.get("shutter", false):
		_stage_changing = true
		shutter = DoorShutter.new()
		screen.add_child(shutter)
		shutter.layer = ui_layer.layer + 1
		await shutter.move_to(1.0)
		if screen != active_overlay or cutscene_index != my_index:
			return
	if line.has("music"):
		AudioManager.play_theme(str(line.music))
	# A stage is a keyframe. Hold it through all the intervening dialogue.
	if _prologue:
		if line.has("stage"):
			cutscene_stage_default = line.stage.duplicate(true)
			_cutscene_dracula_split = false
		if line.has("splitTiles"):
			_cutscene_dracula_split = true
			_cutscene_split_tiles = line.splitTiles
		if line.has("focus"):
			cutscene_stage_default.focus = line.focus
		if line.has("turn"):
			for actor in cutscene_stage_default.actors:
				actor.dir = line.turn.get(actor.id, actor.dir)
	_render_cutscene_stage(line)
	if shutter:
		_reveal_stage(shutter)
		_stage_changing = false
	match str(line.get("fx", "")):
		"dracula_split":
			_play_dracula_split_fx(line)
		"dracula_blink":
			var dracula: Node2D = _cutscene_actor_holders.get("boss-dracula")
			if dracula:
				var blink := dracula.create_tween().set_loops(4)
				blink.tween_property(dracula, "modulate:a", 0.0, 0.11)
				blink.tween_property(dracula, "modulate:a", 1.0, 0.11)
	var title_card := screen.get_node_or_null("Intertitle")
	if title_card:
		title_card.queue_free()
	if line.has("intertitle"):
		var card := ColorRect.new()
		card.name = "Intertitle"
		card.color = Color.BLACK
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		screen.add_child(card)
		var title := _label(str(line.intertitle), 32, Color.WHITE)
		title.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(title)
		_fade_in(title)
	# ---- Text-less "beat" line: pure stage motion, auto-advances ----
	# No narration box is shown; the stage (walk tween above) speaks for itself.
	var is_beat := bool(line.get("beat", false)) or (
		str(line.get("text", "")).strip_edges().is_empty()
		and str(line.get("speaker", "")).is_empty()
		and line.has("stage")
	)
	if is_beat:
		_story_dialogue.clear()
		if line.has("stageReveal"):
			_play_stage_reveal(line.stageReveal)
		var beat_time := float(line.get("beat", 0.6))
		await get_tree().create_timer(maxf(0.15, beat_time)).timeout
		if screen == active_overlay and overlay_kind == "cutscene" and cutscene_index == my_index:
			_advance_cutscene()
		return
	var actor := _speaker_actor_id(line)
	var right := not actor.is_empty() and not (actor in ["kong", "helen", "william", "simpe", "barbara", "asura"])
	if _prologue and actor == "kong":
		right = true
	var companion := ""
	if line.get("duet", false):
		companion = "helen" if right else "kong"
	_story_dialogue.present(str(line.get("speaker", "")), str(line.get("text", "")), str(line.get("portrait", actor)),
		right, _prologue and actor == "helen", companion, WINE if right and actor != "kong" else GOLD)
	var is_last := cutscene_index >= cutscene_lines.size() - 1
	_story_hint.visible = cutscene_lines.size() > 1
	_story_hint.text = "%d / %d" % [cutscene_index + 1, cutscene_lines.size()] if _story_hint.visible else ""
	_story_skip.visible = not is_last
	_story_next.text = "迎战" if (is_last and not cutscene_next_battle.is_empty()) else ("结束" if is_last else "继续")


func _render_cutscene_stage(line: Dictionary) -> void:
	if _cutscene_stage_world == null or _cutscene_stage_map == null or _cutscene_stage_actors == null:
		return
	var stage_val: Variant = line.get("stage", cutscene_stage_default)
	var stage: Dictionary = stage_val if (stage_val is Dictionary and not (stage_val as Dictionary).is_empty()) else cutscene_stage_default
	var room_id := str(stage.get("room", GameState.current_room))
	var room_data: Dictionary = DataDB.room(room_id)
	if room_data.is_empty():
		room_id = "gate-bailey"
		room_data = DataDB.room(room_id)
	var stage_label := str(stage.get("label", DataDB.room_display_name(str(room_data.get("id", GameState.current_room)))))
	if _cutscene_stage_label != null:
		_cutscene_stage_label.text = stage_label
		if _cutscene_stage_panel != null:
			_cutscene_stage_panel.reset_size()
	var bg_path := str(room_data.get("background", ""))
	if not bg_path.is_empty() and ResourceLoader.exists(bg_path):
		_cutscene_stage_map.texture = DataDB.scene_art(bg_path)
	var tile_size := maxi(int(room_data.get("tile_size", 64)), 1)
	var map_w := float(maxi(int(room_data.get("width", 1)), 1) * tile_size)
	var map_h := float(maxi(int(room_data.get("height", 1)), 1) * tile_size)
	var design := UILayout.design_size(self)
	var focus_arr: Variant = stage.get("focus", room_data.get("spawn_tile", [10, 10]))
	var fx := 10.0
	var fy := 10.0
	if focus_arr is Array and (focus_arr as Array).size() >= 2:
		fx = float((focus_arr as Array)[0])
		fy = float((focus_arr as Array)[1])
	var focus_px := Vector2((fx + 0.5) * float(tile_size), (fy + 0.5) * float(tile_size))
	var zoom := maxf(design.x / maxf(map_w, 1.0), design.y / maxf(map_h, 1.0))
	zoom = clampf(maxf(zoom, 1.08), 1.08, 1.45)
	_cutscene_stage_world.scale = Vector2(zoom, zoom)
	var target_screen := Vector2(design.x * 0.5, design.y * 0.40)
	var bounds := (design - Vector2(map_w, map_h) * zoom).min(Vector2.ZERO)
	if stage.get("focusAboveDialogue", false):
		# Let edge scenes pan behind the lower dialogue overlay, so it covers
		# unused map margin rather than the speaking characters.
		bounds.y = minf(bounds.y, design.y * 0.64 - focus_px.y * zoom)
	var desired_pos := (target_screen - focus_px * zoom).clamp(bounds, Vector2.ZERO)
	if _stage_pan != null and _stage_pan.is_valid():
		_stage_pan.kill()
	if line.has("pan_from"):
		var start := Vector2(float(line.pan_from[0]) + 0.5, float(line.pan_from[1]) + 0.5)
		_cutscene_stage_world.position = (target_screen - start * tile_size * zoom).clamp(bounds, Vector2.ZERO)
	if line.has("walk_time") and (room_id == _cutscene_actor_room or line.has("pan_from")):
		_stage_pan = _cutscene_stage_world.create_tween()
		_stage_pan.tween_property(_cutscene_stage_world, "position", desired_pos, float(line.walk_time))
	else:
		_cutscene_stage_world.position = desired_pos

	var sig := room_id + "|" + str(stage.get("actors", []))
	var stage_changed := sig != _cutscene_stage_signature
	var room_changed := room_id != _cutscene_actor_room or bool(line.get("cut", false))
	_cutscene_stage_signature = sig
	var speaker_id := _speaker_actor_id(line)
	_cutscene_stage_tile_size = tile_size
	# Retain actors and animate between keyframes unless this is a hard cut.
	var walk_actors_v: Variant = stage.get("actors", [])
	if (
		not room_changed
		and not _cutscene_dracula_split
		and walk_actors_v is Array
		and not (walk_actors_v as Array).is_empty()
	):
		_animate_stage_walk(walk_actors_v, tile_size, float(line.get("walk_time", 0.55)), speaker_id)
		return
	var reveal := _cutscene_stage_world.get_node_or_null("StageReveal")
	if reveal != null:
		_cutscene_stage_world.remove_child(reveal)
		reveal.queue_free()
	for child in _cutscene_stage_actors.get_children():
		_cutscene_stage_actors.remove_child(child)
		child.queue_free()
	_cutscene_actor_holders.clear()
	_cutscene_actor_room = room_id
	var actors_val: Variant = stage.get("actors", []).duplicate(true)
	if not (actors_val is Array):
		return
	var actors: Array = actors_val
	if _cutscene_dracula_split:
		for raw_actor in actors.duplicate():
			if not (raw_actor is Dictionary):
				continue
			var base_actor: Dictionary = raw_actor
			if str(base_actor.get("id", "")) != "boss-dracula" or bool(base_actor.get("split_clone", false)):
				continue
			var clone_index := 0
			for raw_clone_tile in _cutscene_split_tiles:
				if not (raw_clone_tile is Array) or (raw_clone_tile as Array).size() < 2:
					continue
				clone_index += 1
				actors.append({
					"id": "boss-dracula",
					"kind": "enemy",
					"tile": [float((raw_clone_tile as Array)[0]), float((raw_clone_tile as Array)[1])],
					"dir": str(base_actor.get("dir", "down")),
					"split_clone": true,
					"clone_index": clone_index,
				})
			break
		var kept_actors: Array = []
		for raw_actor in actors:
			if raw_actor is Dictionary and str((raw_actor as Dictionary).get("id", "")) == "boss-dracula" and not bool((raw_actor as Dictionary).get("split_clone", false)):
				continue
			kept_actors.append(raw_actor)
		actors = kept_actors
	for raw_actor in actors:
		if not (raw_actor is Dictionary):
			continue
		var actor: Dictionary = raw_actor
		var holder := _create_stage_actor(actor, tile_size, fx, fy, speaker_id)
		if room_changed and actor.has("from"):
			holder.position = _stage_actor_position({"tile": actor.from}, tile_size, fx, fy)
			_walk_stage_actor(holder, actor, tile_size, float(line.get("walk_time", 0.55)))
		elif room_changed and not _prologue and str(actor.get("kind", "hero")) == "hero":
			holder.position.y += float(tile_size) * 1.5
			_walk_stage_actor(holder, actor, tile_size, 0.45)
	if stage_changed:
		_cutscene_stage_world.modulate.a = 0.2
		var tw := create_tween()
		tw.tween_property(_cutscene_stage_world, "modulate:a", 1.0, 0.24)


func _stage_actor_position(actor: Dictionary, tile_size: int, fallback_x: float, fallback_y: float) -> Vector2:
	var tile_arr: Variant = actor.get("tile", [fallback_x, fallback_y])
	var tx := fallback_x
	var ty := fallback_y
	if tile_arr is Array and (tile_arr as Array).size() >= 2:
		tx = float((tile_arr as Array)[0])
		ty = float((tile_arr as Array)[1])
	return Vector2((tx + 0.5) * float(tile_size), (ty + 0.5) * float(tile_size))


func _create_stage_actor(actor: Dictionary, tile_size: int, fallback_x: float, fallback_y: float, speaker_id: String) -> Node2D:
	var actor_id := str(actor.get("id", ""))
	var kind := str(actor.get("kind", "hero"))
	var is_clone := bool(actor.get("split_clone", false))
	var is_speaking := not speaker_id.is_empty() and actor_id == speaker_id and not is_clone
	var holder := Node2D.new()
	holder.name = "%s-split%d" % [actor_id, int(actor.get("clone_index", 1))] if is_clone else actor_id
	holder.position = _stage_actor_position(actor, tile_size, fallback_x, fallback_y)
	_cutscene_stage_actors.add_child(holder)
	if not is_clone:
		_cutscene_actor_holders[actor_id] = holder
	_set_stage_speaker_ring(holder, is_speaking, kind)
	var shadow := _make_stage_ellipse(24.0 if kind == "enemy" else 20.0, 8.0, Color(0.0, 0.0, 0.0, 0.44))
	shadow.position = Vector2(0.0, 18.0)
	holder.add_child(shadow)
	if kind == "enemy":
		var aura := _make_stage_ellipse(30.0, 11.0, Color(0.75, 0.14, 0.22, 0.36))
		aura.position = Vector2(0.0, 18.0)
		holder.add_child(aura)
		var art_path := DataDB.enemy_art(actor_id)
		if ResourceLoader.exists(art_path):
			var sp := Sprite2D.new()
			var tex: Texture2D = load(art_path)
			sp.texture = tex
			var sf := DataDB.enemy_scale(tex, 96.0, 0.14, 1.4)
			sp.scale = Vector2(sf, sf)
			sp.position = Vector2(0.0, -28.0 + (-4.0 if is_speaking else 0.0))
			holder.add_child(sp)
	elif kind == "prop":
		_make_stage_mirror_gate(holder)
	else:
		var walk_path := "res://assets/characters/walk/%s.png" % actor_id
		if ResourceLoader.exists(walk_path):
			var sp := Sprite2D.new()
			sp.texture = load(walk_path)
			sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			sp.hframes = 3
			sp.vframes = 4
			sp.name = "WalkSheet"
			_set_walk_frame(sp, actor_id, str(actor.get("dir", "down")), 1)
			sp.offset = Vector2(0.0, -60.0 + float(tile_size) * 0.5 + (-4.0 if is_speaking else 0.0))
			holder.add_child(sp)
	return holder


func _set_stage_speaker_ring(holder: Node2D, is_speaking: bool, kind: String) -> void:
	var ring := holder.get_node_or_null("SpeakerRing") as Polygon2D
	if is_speaking:
		if ring == null:
			ring = _make_stage_ellipse(28.0 if kind == "enemy" else 24.0, 10.0, Color(0.95, 0.80, 0.45, 0.45))
			ring.name = "SpeakerRing"
			ring.position = Vector2(0.0, 18.0)
			holder.add_child(ring)
			holder.move_child(ring, 0)
	elif ring != null:
		holder.remove_child(ring)
		ring.queue_free()


func _animate_stage_walk(actors: Array, tile_size: int, duration: float, speaker_id: String) -> void:
	_cutscene_stage_tile_size = tile_size
	var wanted: Dictionary = {}
	var step_time := maxf(0.05, duration)
	for raw in actors:
		if not (raw is Dictionary):
			continue
		var actor: Dictionary = raw
		var aid := str(actor.get("id", ""))
		if aid.is_empty():
			continue
		wanted[aid] = true
		var holder: Node2D = _cutscene_actor_holders.get(aid)
		if not is_instance_valid(holder):
			holder = _create_stage_actor(actor, tile_size, 0.0, 0.0, speaker_id)
			if actor.has("from"):
				holder.position = _stage_actor_position({"tile": actor.from}, tile_size, 0, 0)
			else:
				holder.modulate.a = 0.0
				holder.create_tween().tween_property(holder, "modulate:a", 1.0, 0.25)
		_set_stage_speaker_ring(holder, aid == speaker_id, str(actor.get("kind", "hero")))
		_walk_stage_actor(holder, actor, tile_size, step_time)
	# Departing cast members fade away instead of vanishing between lines.
	for raw_id in _cutscene_actor_holders.keys():
		var aid := str(raw_id)
		if wanted.has(aid):
			continue
		var holder: Node2D = _cutscene_actor_holders.get(aid)
		_cutscene_actor_holders.erase(aid)
		if holder == null or not is_instance_valid(holder):
			continue
		var tw := holder.create_tween()
		tw.tween_property(holder, "modulate:a", 0.0, 0.22)
		tw.tween_callback(holder.queue_free)


func _set_walk_frame(sprite: Sprite2D, actor_id: String, direction: String, column: int) -> void:
	var rows: Array = _walk_sheets[actor_id].row_order
	# Both side rows of Asura's sheet face left.
	sprite.flip_h = actor_id == "asura" and direction == "right"
	sprite.frame = rows.find(direction) * sprite.hframes + column


func _walk_stage_actor(holder: Node2D, actor: Dictionary, tile_size: int, duration: float) -> void:
	var old: Tween = holder.get_meta("walk") if holder.has_meta("walk") else null
	if old != null and old.is_valid():
		old.kill()
	var target := _stage_actor_position(actor, tile_size, 0, 0)
	var travel := target - holder.position
	var sprite := holder.get_node_or_null("WalkSheet") as Sprite2D
	var facing := str(actor.get("dir", "down"))
	if travel.length() < 0.5:
		if sprite:
			_set_walk_frame(sprite, actor.id, facing, 1)
		return
	var tween := holder.create_tween()
	holder.set_meta("walk", tween)
	tween.tween_property(holder, "position", target, duration)
	if sprite:
		# The keyframe describes where to look *after* walking, not the gait.
		var heading := "up" if travel.y < 0.0 else "down"
		if absf(travel.x) > absf(travel.y):
			heading = "left" if travel.x < 0.0 else "right"
		var steps := maxi(2, roundi(duration / 0.115))
		_set_walk_frame(sprite, actor.id, heading, 0)
		tween.parallel().tween_method(func(progress: float) -> void:
			_set_walk_frame(sprite, actor.id, heading, [0, 1, 2, 1][int(progress) % 4]),
			0.0, float(steps), duration)
		tween.tween_callback(_set_walk_frame.bind(sprite, actor.id, facing, 1))


func _play_stage_reveal(cue: Dictionary) -> void:
	var actor: Node2D = _cutscene_actor_holders.get(str(cue["actor"]))
	var texture := DataDB.scene_art(str(cue["texture"]))
	if actor == null or texture == null:
		return
	actor.hide()
	var effect := Node2D.new()
	effect.name = "StageReveal"
	effect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# Keep beams above all actors, but below the dialogue UI.
	_cutscene_stage_world.add_child(effect)
	var beams: Array[Sprite2D] = []
	for tile in cue["tiles"]:
		var beam := Sprite2D.new()
		beam.texture = texture
		beam.hframes = 2
		beam.vframes = 4
		beam.scale = Vector2.ONE * (_cutscene_stage_tile_size / 16.0)
		beam.position = _stage_actor_position({"tile": tile}, _cutscene_stage_tile_size, 0.0, 0.0)
		effect.add_child(beam)
		beams.append(beam)
	# Source scene 38 hotspot:1: four two-cell beams, then the actor blinks.
	# Frame pairs advance every four ticks in the original 16 Hz loop.
	var clock := effect.create_tween()
	for tick in range(31):
		clock.tween_callback(func():
			for row in beams.size():
				beams[row].visible = tick >= row and tick < 18 + row
				beams[row].frame = 2 * row + ((maxi(0, tick - row) >> 2) & 1)
			if is_instance_valid(actor):
				actor.visible = tick >= 22 and ((tick - 22) % 4 < 2)
		)
		clock.tween_interval(1.0 / 16.0)
	clock.tween_callback(effect.queue_free)


func _play_dracula_split_fx(line: Dictionary) -> void:
	if active_overlay == null or _cutscene_stage_actors == null or _cutscene_stage_world == null:
		return
	var dracula_holder: Node2D = null
	for child in _cutscene_stage_actors.get_children():
		if child is Node2D and child.name == "boss-dracula":
			dracula_holder = child as Node2D
			break
	if dracula_holder == null:
		return
	var origin_pos := dracula_holder.position
	AudioManager.play_sfx("encounter")
	# Crimson-violet flash across the stage
	var flash := ColorRect.new()
	flash.color = Color(0.86, 0.10, 0.24, 0.0)
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	active_overlay.add_child(flash)
	var flash_tw := create_tween()
	flash_tw.tween_property(flash, "color:a", 0.58, 0.14)
	flash_tw.tween_property(flash, "color:a", 0.0, 0.42)
	flash_tw.tween_callback(flash.queue_free)

	# Subtle camera shake on the stage world
	var base_pos := _cutscene_stage_world.position
	var shake_tw := create_tween()
	for offset in [Vector2(-10, 5), Vector2(10, -5), Vector2(-7, -4), Vector2(7, 4), Vector2.ZERO]:
		shake_tw.tween_property(_cutscene_stage_world, "position", base_pos + offset, 0.055)

	var tiles_val: Variant = line.get("fxTiles", [])
	if tiles_val is Array and not (tiles_val as Array).is_empty():
		_cutscene_split_tiles = (tiles_val as Array).duplicate(true)
	elif _cutscene_split_tiles.is_empty():
		var tile_px := float(maxi(_cutscene_stage_tile_size, 1))
		var base_tx := origin_pos.x / tile_px - 0.5
		var base_ty := origin_pos.y / tile_px - 0.5
		_cutscene_split_tiles = [[base_tx - 1.0, base_ty], [base_tx + 1.0, base_ty]]
	_cutscene_dracula_split = true
	_render_cutscene_stage(line)
	var has_clone := false
	for child in _cutscene_stage_actors.get_children():
		if not (child is Node2D) or not str(child.name).begins_with("boss-dracula-split"):
			continue
		var clone := child as Node2D
		has_clone = true
		var target := clone.position
		clone.position = origin_pos
		clone.modulate = Color(1.4, 0.55, 0.72, 0.75)
		var split_tw := clone.create_tween().set_parallel(true)
		split_tw.tween_property(clone, "position", target, 0.52).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		split_tw.tween_property(clone, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.56)
	if not has_clone:
		_cutscene_dracula_split = false


func _make_stage_ellipse(rx: float, ry: float, fill: Color) -> Polygon2D:
	var poly := Polygon2D.new()
	poly.color = fill
	var pts := PackedVector2Array()
	for i in range(24):
		var a := TAU * float(i) / 24.0
		pts.append(Vector2(cos(a) * rx, sin(a) * ry))
	poly.polygon = pts
	return poly


func _make_stage_mirror_gate(holder: Node2D) -> void:
	var glow := _make_stage_ellipse(30.0, 52.0, Color(0.36, 0.72, 0.92, 0.20))
	glow.position = Vector2(0.0, -38.0)
	holder.add_child(glow)
	var surface := _make_stage_ellipse(20.0, 42.0, Color(0.66, 0.90, 1.0, 0.52))
	surface.position = Vector2(0.0, -40.0)
	holder.add_child(surface)
	var core := _make_stage_ellipse(13.0, 33.0, Color(0.08, 0.12, 0.26, 0.88))
	core.position = Vector2(0.0, -40.0)
	holder.add_child(core)
	for index in range(3):
		var ring := Line2D.new()
		var points := PackedVector2Array()
		for step in range(25):
			var angle := TAU * float(step) / 24.0
			points.append(Vector2(cos(angle) * (17.0 + float(index) * 4.0), sin(angle) * (39.0 + float(index) * 5.0)))
		ring.points = points
		ring.width = 1.6 if index == 0 else 1.0
		ring.default_color = Color(0.80, 0.94, 1.0, 0.72 - float(index) * 0.18)
		ring.position = Vector2(0.0, -40.0)
		holder.add_child(ring)
	var shimmer := _make_stage_ellipse(4.0, 26.0, Color(1.0, 1.0, 1.0, 0.42))
	shimmer.position = Vector2(-7.0, -42.0)
	holder.add_child(shimmer)


func _speaker_actor_id(line: Dictionary) -> String:
	var pid := str(line.get("portrait", ""))
	if not pid.is_empty():
		return pid
	match str(line.get("speaker", "")):
		"箜": return "kong"
		"海伦": return "helen"
		"威廉": return "william"
		"辛普": return "simpe"
		"芭芭拉": return "barbara"
		"阿修罗": return "asura"
		"幽灵使徒": return "boss-bone-sentinel"
		"冰魔使徒": return "boss-ice-apostle"
		"炎魔使徒": return "boss-fire-apostle"
		"魔王德古拉": return "boss-dracula"
		_: return ""


func _advance_cutscene() -> void:
	if _stage_changing or overlay_kind != "cutscene":
		return
	cutscene_index += 1
	_render_cutscene_line()


func _finish_cutscene(skipped: bool = true) -> void:
	var enter_castle := (
		_prologue and (skipped or cutscene_next_battle.is_empty())
		and is_instance_valid(world) and GameState.current_room == "gate-approach"
	)
	_prologue = false
	_stage_changing = false
	var effects := cutscene_effects.duplicate(true)
	var flag := cutscene_flag
	var callback := cutscene_done
	var autosave := _cutscene_autosave
	_cutscene_autosave = true
	var next_battle := cutscene_next_battle.duplicate(true)
	cutscene_lines = []
	cutscene_index = 0
	cutscene_effects = []
	cutscene_flag = ""
	cutscene_stage_default = {}
	cutscene_next_battle = {}
	_cutscene_dracula_split = false
	_cutscene_split_tiles = []
	_cutscene_stage_signature = ""
	_cutscene_actor_holders.clear()
	_cutscene_actor_room = ""
	_cutscene_stage_map = null
	_cutscene_stage_actors = null
	_cutscene_stage_world = null
	_cutscene_stage_label = null
	_cutscene_stage_panel = null
	_story_dialogue = null
	_story_hint = null
	_story_skip = null
	_story_next = null
	cutscene_done = Callable()
	if not effects.is_empty():
		GameState.apply_story_effects(effects)
	if not flag.is_empty():
		GameState.flags[flag] = true
	if enter_castle:
		# Scene 125 ends at the south threshold of the main gate. Land one
		# step inside it so walking down still returns to the entrance.
		GameState.event_seen["intro-gate-aftermath"] = true
		GameState.enter_room("gate-bailey", Vector2i(11, 35), true, 2)
		GameState.player_direction = "up"
	if autosave:
		GameState.save_game()
	_clear_overlay()
	if enter_castle:
		_reload_world()
		return
	if not skipped and not next_battle.is_empty():
		var enc_id := str(next_battle.get("encounter", ""))
		if not enc_id.is_empty() and DataDB.encounters.has(enc_id):
			pending_scripted_battle = next_battle
			_start_battle(enc_id, next_battle)
			return
	if callback.is_valid():
		callback.call()
	else:
		_resume_world()


func _resume_world() -> void:
	if world != null and world.has_method("set_world_paused"):
		world.set_world_paused(false)


func _show_ending() -> void:
	_clear_overlay()
	_clear_world()
	AudioManager.play_theme("ending")
	_build_ending_screen()


func _show_dracula_credits() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/ending_credits.json"))
	if not data is Dictionary or not data.get("commands") is Array or float(data.get("fps", 0)) <= 0:
		push_error("Missing scene 93 credits data")
		_show_ending()
		return
	_clear_overlay()
	_clear_world()
	AudioManager.stop_music()
	overlay_kind = "ending_credits"
	var screen := _new_screen()
	var overlay := active_overlay
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(bg)
	var card := TextureRect.new()
	card.name = "CreditsCard"
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	card.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	card.stretch_mode = TextureRect.STRETCH_SCALE
	card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(card)
	var dots := _label("", 30, Color.WHITE)
	dots.name = "CreditsText"
	dots.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dots.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	dots.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(dots)
	var scale := minf(screen.size.x / 240.0, screen.size.y / 320.0)
	# Source `black` consumes render ticks and blocks all key input, even
	# while text or a centered credit image is visible.
	for command: Dictionary in data.commands:
		if command.has("music"):
			AudioManager.play_theme("ending-once", "", true)
			continue
		dots.text = str(command.get("text", ""))
		card.texture = load("res://assets/ui/credits/" + str(command.image)) if command.has("image") else null
		if card.texture != null:
			var half := card.texture.get_size() * scale * 0.5
			card.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
			card.offset_left = -half.x
			card.offset_right = half.x
			card.offset_top = -half.y
			card.offset_bottom = half.y
		await get_tree().create_timer(float(command.frames) / float(data.fps)).timeout
		if not is_instance_valid(screen) or active_overlay != overlay:
			return
	GameState.flags["dracula-credits-seen"] = true
	# Scene 93 is theater-only. A completed save resumes on the same hall
	# tile in its walkable variant, so scene 92's south exit still matches.
	GameState.enter_room(GameState.current_room, GameState.player_tile, false, 92)
	GameState.save_game()
	_return_to_title()


func _build_ending_screen() -> void:
	_clear_overlay()
	overlay_kind = "ending"
	var screen := _new_screen()
	var compact := UILayout.is_compact(self)
	var bg := ColorRect.new()
	bg.color = Color(0.035, 0.024, 0.05, 0.86)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(bg)
	var art := TextureRect.new()
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	if ResourceLoader.exists("res://assets/ui/key-art.webp"):
		art.texture = load("res://assets/ui/key-art.webp")
		art.modulate = Color(1, 1, 1, 0.32)
	screen.add_child(art)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(
		18,
		UIStyle.GLASS_ELEVATED,
		true
	))
	screen.add_child(panel)
	UILayout.bind_panel(screen, panel, Vector2(760, 520))
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20 if compact else 46)
	margin.add_theme_constant_override("margin_right", 20 if compact else 46)
	margin.add_theme_constant_override("margin_top", 12 if compact else 36)
	margin.add_theme_constant_override("margin_bottom", 12 if compact else 34)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8 if compact else 14)
	margin.add_child(column)
	column.add_child(_label("终 章", 16, GOLD))
	column.add_child(_label("血月落尽", 46 if compact else 52, WINE))
	var lines: Array = DataDB.story.get("endingLines", [])
	var body := RichTextLabel.new()
	body.bbcode_enabled = true
	body.custom_minimum_size = Vector2(0.0, 0.0)
	body.fit_content = false
	body.scroll_active = true
	body.add_theme_constant_override("line_separation", 4 if compact else 6)
	body.add_theme_font_size_override("normal_font_size", 21)
	body.add_theme_color_override("default_color", INK)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var ending_text := ""
	for line in lines:
		var speaker := str(line.get("speaker", ""))
		var text := str(line.get("text", ""))
		if speaker == "旁白":
			ending_text += text + "\n\n"
		else:
			ending_text += "[b]%s[/b]　%s\n\n" % [speaker, text]
	body.text = ending_text
	column.add_child(body)
	var stats_text := "队伍 %d / %d　·　探索 %d / %d　·　金币 %d G" % [
		GameState.party_heroes().size(),
		DataDB.character_order.size(),
		GameState.visited.size(),
		DataDB.rooms_walk.size(),
		GameState.gold
	]
	var stats := _label(stats_text, 18, UIStyle.TEXT_MUTED)
	stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(stats)
	var buttons := UILayout.adaptive_row(screen, 540)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(buttons)
	var title_button := UIStyle.make_button("回到标题", Callable(self, "_return_to_title"), UIStyle.PRIMARY_ACTION_FONT)
	title_button.custom_minimum_size = Vector2(170, 44 if compact else 48)
	UIStyle.apply_button_icon(title_button, "back", 18)
	buttons.add_child(title_button)
	_fade_in(screen)


func _return_to_title() -> void:
	_clear_overlay()
	_clear_world()
	AudioManager.play_theme("title")
	_show_title()


func _show_guide() -> void:
	_close_modal()
	_modal_kind = "guide"
	var screen := _new_modal_screen()
	var compact := UILayout.is_compact(self)
	screen.add_child(UIStyle.make_scrim(0.62))
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(
		18,
		UIStyle.GLASS_ELEVATED,
		true
	))
	screen.add_child(panel)
	UILayout.bind_panel(screen, panel, Vector2(820, 620) if compact else Vector2(940, 620))
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20 if compact else 36)
	margin.add_theme_constant_override("margin_right", 20 if compact else 36)
	margin.add_theme_constant_override("margin_top", 16 if compact else 28)
	margin.add_theme_constant_override("margin_bottom", 16 if compact else 24)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8 if compact else 12)
	margin.add_child(column)
	column.add_child(UIStyle.make_heading("操作说明", 30 if compact else 36, UIStyle.TEXT))
	var scroll_wrap := Control.new()
	scroll_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll_wrap)
	var scroll := ScrollContainer.new()
	scroll.name = "GuideScroll"
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.clip_contents = true
	UIStyle.apply_scroll_theme(scroll)
	UIStyle.enable_touch_scroll(scroll)
	scroll_wrap.add_child(scroll)
	scroll_wrap.add_child(UIStyle.make_scroll_fade())
	var scroll_content := VBoxContainer.new()
	scroll_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(scroll_content)
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.fit_content = true
	text.scroll_active = false
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_font_size_override("normal_font_size", 18 if compact else 20)
	text.add_theme_font_size_override("bold_font_size", 18 if compact else 20)
	text.add_theme_color_override("default_color", INK)
	text.add_theme_constant_override("line_separation", 5 if compact else 7)
	text.text = (
		"[b][color=#dfbd82]探索[/color][/b]\n"
		+ (
			"触屏：滑动摇杆或轻点移动，朝人物或物件再走一步即可交谈或调查。菜单键打开队伍。\n\n"
			if compact
			else "按住 WASD / 方向键连续移动，或按住鼠标拖动摇杆。朝人物或物件再走一步即可交谈或调查。M 打开/关闭队伍菜单。\n\n"
		)
		+ "[b][color=#dfbd82]战斗[/color][/b]\n"
		+ "回合制，全队成员一同出战。选择攻击、技能、道具或撤退。\n"
		+ "AUTO 只执行普通攻击。鼠标和触屏可直接选择指令与目标。\n\n"
		+ "[b][color=#dfbd82]成长[/color][/b]\n"
		+ "战斗获得经验并升级；在队伍菜单更换武器、防具与饰品。\n"
		+ "祈祷点可休息、保存与传送。"
	)
	scroll_content.add_child(text)
	var scroll_safe := Control.new()
	scroll_safe.custom_minimum_size = Vector2(0.0, 10.0)
	scroll_content.add_child(scroll_safe)
	var footer_rule := HSeparator.new()
	column.add_child(footer_rule)
	var buttons := UILayout.adaptive_row(screen, 540)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(buttons)
	var close := _modal_back_button()
	buttons.add_child(close)
	close.grab_focus()
	_fade_in(screen)


func _show_confirm(title_text: String, message: String, confirm_text: String, on_confirm: Callable) -> void:
	_close_modal()
	_modal_kind = "confirm"
	var screen := _new_modal_screen()
	var compact := UILayout.is_compact(self)
	screen.add_child(UIStyle.make_scrim(0.62))
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(
		18,
		UIStyle.GLASS_ELEVATED,
		true
	))
	screen.add_child(panel)
	UILayout.bind_panel(screen, panel, Vector2(600, 320))
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22 if compact else 32)
	margin.add_theme_constant_override("margin_right", 22 if compact else 32)
	margin.add_theme_constant_override("margin_top", 18 if compact else 26)
	margin.add_theme_constant_override("margin_bottom", 16 if compact else 24)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 9 if compact else 14)
	margin.add_child(column)
	column.add_child(_label(title_text, 30, WINE))
	var body_scroll := ScrollContainer.new()
	body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIStyle.apply_scroll_theme(body_scroll)
	UIStyle.enable_touch_scroll(body_scroll)
	column.add_child(body_scroll)
	var body := RichTextLabel.new()
	body.fit_content = true
	body.scroll_active = false
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_font_size_override("normal_font_size", 20)
	body.add_theme_color_override("default_color", INK)
	body.text = message
	body_scroll.add_child(body)
	var rule := HSeparator.new()
	column.add_child(rule)
	var buttons := UILayout.adaptive_row(screen, 540)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 12)
	column.add_child(buttons)
	var cancel := UIStyle.make_button("取消", Callable(self, "_close_modal"))
	cancel.custom_minimum_size = Vector2(110, 44)
	UIStyle.apply_button_icon(cancel, "close", 18)
	buttons.add_child(cancel)
	var confirm := UIStyle.make_button(confirm_text, Callable(self, "_confirm_and_close").bind(on_confirm))
	confirm.custom_minimum_size = Vector2(180, 44)
	UIStyle.apply_button_icon(confirm, "check", 18)
	buttons.add_child(confirm)
	cancel.grab_focus()
	_fade_in(screen)


func _confirm_and_close(callback: Callable) -> void:
	_close_modal()
	if callback.is_valid():
		callback.call()


func _show_missing_scene(message: String) -> void:
	_show_toast(message + "。请稍后重试。", 4.0)


func _dismiss_modal() -> void:
	if is_instance_valid(_modal_overlay):
		_modal_overlay.queue_free()
	_modal_overlay = null
	_modal_kind = ""
	if is_instance_valid(active_overlay):
		active_overlay.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	if is_instance_valid(_modal_origin) and _modal_origin.is_visible_in_tree():
		_modal_origin.grab_focus()
	_modal_origin = null


func _close_modal() -> void:
	_dismiss_modal()
	if active_overlay == null and world != null and world.has_method("set_world_paused"):
		world.set_world_paused(false)
	elif active_overlay == null and world == null and battle_scene == null:
		_show_title()


func _clear_overlay() -> void:
	_dismiss_modal()
	if active_overlay != null and is_instance_valid(active_overlay):
		active_overlay.queue_free()
	active_overlay = null
	overlay_kind = ""
	if ui_layer != null:
		for child in ui_layer.get_children():
			child.queue_free()


func _close_overlay() -> void:
	if _modal_overlay != null:
		_close_modal()
		return
	if active_overlay != null and is_instance_valid(active_overlay):
		active_overlay.queue_free()
	active_overlay = null
	overlay_kind = ""
	if world != null and world.has_method("set_world_paused"):
		world.set_world_paused(false)
	elif world == null and battle_scene == null:
		_show_title()


func _make_design_screen(canvas_name: String, as_modal: bool) -> Control:
	if world != null and world.has_method("set_world_paused"):
		world.set_world_paused(true)
	var screen := Control.new()
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_STOP
	if ui_layer == null:
		ui_layer = CanvasLayer.new()
		ui_layer.layer = 50
		add_child(ui_layer)
	else:
		ui_layer.layer = 50
	ui_layer.add_child(screen)
	if as_modal:
		_modal_origin = get_viewport().gui_get_focus_owner()
		if active_overlay != null:
			active_overlay.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
		_modal_overlay = screen
	else:
		active_overlay = screen
	var canvas := Control.new()
	canvas.name = canvas_name
	canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	UILayout.apply_design_canvas(canvas, self)
	screen.add_child(canvas)
	var resize := func() -> void: UILayout.apply_design_canvas(canvas, self)
	get_viewport().size_changed.connect(resize)
	canvas.tree_exiting.connect(get_viewport().size_changed.disconnect.bind(resize), CONNECT_ONE_SHOT)
	return canvas


func _new_modal_screen() -> Control:
	return _make_design_screen("ModalCanvas", true)


func _new_screen() -> Control:
	return _make_design_screen("DesignCanvas", false)


func _show_toast(message: String, duration: float = 2.4) -> void:
	if ui_layer == null:
		ui_layer = CanvasLayer.new()
		ui_layer.layer = 50
		add_child(ui_layer)
	var compact := UILayout.is_compact(self)
	var design := UILayout.design_size(self)
	var toast_width := minf(600.0 if not compact else 560.0, design.x - 32.0)
	var canvas := Control.new()
	canvas.name = "ToastCanvas"
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UILayout.apply_design_canvas(canvas, self)
	ui_layer.add_child(canvas)
	var toast := PanelContainer.new()
	toast.position = Vector2((design.x - toast_width) * 0.5, design.y - 82.0)
	toast.size = Vector2(toast_width, 58.0)
	toast.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(
		16,
		UIStyle.GLASS_ELEVATED,
		true
	))
	var label := _label(message, 16 if compact else 17, INK)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	toast.add_child(label)
	canvas.add_child(toast)
	var tween := create_tween()
	tween.tween_interval(duration)
	tween.tween_property(toast, "modulate:a", 0.0, 0.35)
	tween.tween_callback(canvas.queue_free)


func _label(text: String, font_size: int, color: Color) -> Label:
	return UIStyle.make_label(text, font_size, color)


func _fade_in(control: Control) -> void:
	control.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(control, "modulate:a", 1.0, 0.28)


func _unhandled_input(event: InputEvent) -> void:
	if _modal_overlay != null:
		if event.is_action_pressed("cancel"):
			_handle_back_request()
			get_viewport().set_input_as_handled()
		elif _modal_kind == "guide" and (event.is_action_pressed("confirm") or event.is_action_pressed("interact")):
			_close_modal()
			get_viewport().set_input_as_handled()
		return
	if active_overlay == null:
		return
	if event.is_action_pressed("confirm") or event.is_action_pressed("interact"):
		if overlay_kind == "cutscene" and cutscene_lines.size() > 0 and cutscene_index < cutscene_lines.size():
			_advance_cutscene()
			get_viewport().set_input_as_handled()
		elif overlay_kind == "intro":
			_next_intro_slide()
			get_viewport().set_input_as_handled()
		elif overlay_kind == "ending":
			_return_to_title()
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("cancel"):
		if overlay_kind == "ending":
			_return_to_title()
		get_viewport().set_input_as_handled()
