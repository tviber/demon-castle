extends Node2D

const Rules = preload("res://scripts/exploration/world_rules.gd")
const UILayout = preload("res://scripts/core/ui_layout.gd")
signal encounter_requested(encounter_id: String)
signal boss_requested(event_data: Dictionary)
signal room_entered(room_data: Dictionary)
signal cutscene_requested(cutscene_id: String)
signal title_requested

const DOOR_SHUTTER = preload("res://scripts/exploration/door_shutter.gd")
const PARTY_MENU = preload("res://scripts/exploration/party_menu.gd")
const SHOP_OVERLAY = preload("res://scripts/exploration/shop_overlay.gd")
const PRAYER_OVERLAY = preload("res://scripts/exploration/prayer_overlay.gd")
const ROOM_RENDERER = preload("res://scripts/exploration/room_renderer.gd")
const ROAM_CONTROLLER = preload("res://scripts/exploration/roam_controller.gd")
const INTERACTION_RESOLVER = preload("res://scripts/exploration/interaction_resolver.gd")
const ENCOUNTER_DIRECTOR = preload("res://scripts/exploration/encounter_director.gd")

const WALK_MANIFEST_PATH := "res://assets/characters/walk/walk_frames.json"
const STEP_DURATION := 0.15
const STICK_DEADZONE := 18.0
const TAP_MAX_DRAG := 12.0
const MOVE_PRIORITY := ["up", "down", "left", "right"]
const DIRECTION_ORDER := ["up", "left", "down", "right"]

var current_room_id := ""
var room: Dictionary = {}
var tile_size := 64
var player_tile := Vector2i.ZERO
var player_direction := "down"

var _ready_complete := false
var _pending_room_id := ""
var _pending_tile := Vector2i(-1, -1)
var _pending_direction := ""
var _pending_autosave := true
var _room_epoch := 0

var _walk_manifest: Dictionary = {}
var _walk_rows: Array[String] = ["up", "left", "down", "right"]
var _walk_row := 2
var _leader_id := ""

var _room_sprite: Sprite2D
var _backdrop_fill: ColorRect
var _map_frame: Line2D
var _fallback_map: ColorRect
var _marker_layer: Node2D
var _boss_marker: Node2D
var _boss_sprite: Sprite2D
var _boss_aura: Polygon2D
var _boss_marker_base_position := Vector2.ZERO
var _animated_props: Array[Dictionary] = []
var _roam_layer: Node2D
var _roam_monsters: Array[Dictionary] = []
var _roam_grace_timer := 0.0
var _last_triggered_roam_id := -1
var _next_roam_id := 1
var _runtime_encounter_ids: Array[String] = []
var _shutter: CanvasLayer
var _player: Node2D
var _player_sprite: Sprite2D
var _player_fallback: Label
var _camera: Camera2D
var _hud: CanvasLayer

var _room_renderer
var _roam_controller
var _interaction_resolver = INTERACTION_RESOLVER.new(self)
var _encounter_director

var _paused := false
var _rules := Rules.new(GameState, DataDB, MissionDirector)
var _moving: bool:
	get: return _rules.moving()
var _transitioning := false
var _overlay_open := false
var _active_overlay: Control
var _encounter_locked := false
var _encounter_emitted := false
var _step_tween: Tween
var _walk_clock := 0.0
var _step_parity := 0
var _clock := 0.0
var _stick_touch_index := -1
var _stick_mouse_active := false
var _stick_origin := Vector2.ZERO
var _stick_direction := ""
var _stick_moved := false
var _blocked_direction := ""
var _opening_door := ""


func _ready() -> void:
	_room_renderer = ROOM_RENDERER.new(self)
	_roam_controller = ROAM_CONTROLLER.new(self)
	_encounter_director = ENCOUNTER_DIRECTOR.new(self)
	_walk_manifest = _load_walk_manifest()
	_room_renderer._build_world()
	GameState.state_changed.connect(_on_game_state_changed)
	GameState.mission_started.connect(_on_mission_started)
	GameState.key_item_received.connect(_on_key_item_received)
	_hud.map_requested.connect(_open_map)
	_ready_complete = true
	if not _pending_room_id.is_empty():
		setup(_pending_room_id, _pending_tile, _pending_direction, _pending_autosave)
	else:
		call_deferred("_ensure_initial_room")


func setup(room_id: String, tile: Vector2i, direction: String, autosave: bool = true) -> void:
	if not _ready_complete:
		_pending_room_id = room_id
		_pending_tile = tile
		_pending_direction = direction
		_pending_autosave = autosave
		return
	var chosen_room_id := room_id
	if not DataDB.rooms_walk.has(chosen_room_id):
		chosen_room_id = "gate-approach"
	var chosen_room := DataDB.room(chosen_room_id)
	if chosen_room.is_empty():
		push_error("Exploration setup received an unknown room: " + room_id)
		return
	var chosen_direction := player_direction
	if not direction.is_empty():
		chosen_direction = _rules.normalize_direction(direction)
	else:
		chosen_direction = _rules.normalize_direction(GameState.player_direction)
	var previous_room := GameState.current_room
	var chosen_tile := _rules.resolve_arrival_tile(chosen_room, tile, previous_room, true)
	_transitioning = true
	_activate_room(chosen_room_id, chosen_tile, chosen_direction, true, autosave, true)


func handle_back_request() -> void:
	if _hud != null and _hud.is_message_open():
		_hud.close_message(true)
		return
	if _overlay_open:
		if _active_overlay != null and is_instance_valid(_active_overlay) and _active_overlay.has_method("handle_back"):
			_active_overlay.call("handle_back")
		else:
			_close_overlay()


func set_world_paused(value: bool) -> void:
	_paused = value
	if value:
		_cancel_virtual_stick()
	if _step_tween != null and _step_tween.is_valid():
		if value:
			_step_tween.pause()
		else:
			_step_tween.play()
	_refresh_control_state()
	_hud.set_world_hud_visible(not value and not _overlay_open)


func refresh_room() -> void:
	if not _ready_complete:
		return
	_cancel_virtual_stick()
	_opening_door = ""
	if _hud.is_message_open():
		_hud.close_message(false)
	if _active_overlay != null:
		_close_overlay()
	_halt_step_motion()
	_transitioning = false
	_encounter_locked = false
	_encounter_emitted = false
	var target_room_id := GameState.current_room
	if not DataDB.rooms_walk.has(target_room_id):
		target_room_id = current_room_id if not current_room_id.is_empty() else "gate-approach"
	var target_tile := GameState.player_tile
	var target_direction := _rules.normalize_direction(GameState.player_direction)
	var same_room := target_room_id == current_room_id and int(room.get("_source_scene", -1)) == DataDB.active_scene_for_room(target_room_id)
	_roam_grace_timer = 2.2
	_display_room(target_room_id, target_tile, target_direction, same_room)
	_refresh_control_state()


func _process(delta: float) -> void:
	if _paused and not is_visible_in_tree():
		return
	_clock += delta
	var held := _held_move_direction()
	if held != _blocked_direction:
		_blocked_direction = ""
	if not held.is_empty() and _can_accept_world_input():
		_try_step(held, true)
	if _player != null and _camera != null:
		var focus: Vector2i = _hud.dialogue_focus
		_camera.position = _tile_center(focus) if focus.x >= 0 else _player.position
	if _moving and _player_sprite != null:
		_walk_clock += delta
		# Natural JRPG stride: alternate left-step (col 0) and right-step (col 2) per tile, returning to neutral (col 1) at landing
		var stride_col := 0 if (_step_parity % 2 == 0) else 2
		_set_walk_column(stride_col if _walk_clock < STEP_DURATION * 0.68 else 1)
	if _boss_marker != null and _boss_marker.visible:
		var bob := sin(_clock * 2.6) * 2.6
		if _boss_sprite != null:
			_boss_sprite.position = Vector2(0.0, -24.0 + bob)
		if _boss_aura != null:
			var phase_wave := sin(_clock * 3.4)
			var pulse := 1.0 + phase_wave * 0.08
			_boss_aura.scale = Vector2(pulse, pulse)
			_boss_aura.modulate.a = 0.55 + phase_wave * 0.18
	for prop in _animated_props:
		var node: Node2D = prop.get("node")
		if node == null or not is_instance_valid(node):
			continue
		var base_y: float = float(prop.get("base_y", 0.0))
		var amp: float = float(prop.get("amp", 3.0))
		var speed: float = float(prop.get("speed", 3.0))
		var phase: float = float(prop.get("phase", 0.0))
		node.position.y = base_y + sin(_clock * speed + phase) * amp
		var anim_frames: Variant = prop.get("anim_frames", null)
		if anim_frames is Array and not (anim_frames as Array).is_empty() and node is Sprite2D:
			var frames_arr: Array = anim_frames
			var fps: float = float(prop.get("anim_fps", 4.0))
			var idx := int(floor((_clock + phase) * fps)) % frames_arr.size()
			(node as Sprite2D).region_rect = frames_arr[idx]
	_update_roam_monsters(delta)


func _unhandled_input(event: InputEvent) -> void:
	if not _ready_complete or _hud == null:
		return
	if not _blocked_direction.is_empty() and event.is_action_released("move_" + _blocked_direction):
		_blocked_direction = ""
	if _hud.is_message_open():
		if (
			event.is_action_pressed("cancel")
			or event.is_action_pressed("interact")
			or event.is_action_pressed("confirm")
		):
			if event.is_action_pressed("cancel"):
				_hud.close_message()
			else:
				_hud.advance_message()
			get_viewport().set_input_as_handled()
		return
	if _overlay_open:
		if event.is_action_pressed("cancel"):
			handle_back_request()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("menu"):
			_close_overlay()
			get_viewport().set_input_as_handled()
		return
	if _paused or _transitioning:
		return
	if event.is_action_pressed("menu"):
		_open_menu()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("map") or event.is_action_pressed("confirm"):
		_open_map()
		get_viewport().set_input_as_handled()
		return
	for direction in MOVE_PRIORITY:
		if event.is_action_pressed("move_" + direction):
			_try_step(direction, true)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventScreenTouch:
		var touch_event := event as InputEventScreenTouch
		if touch_event.index != 0:
			return
		if touch_event.pressed:
			if not _hud.accepts_stick_at(touch_event.position):
				return
			_stick_touch_index = 0
			_stick_mouse_active = false
			_stick_origin = touch_event.position
			_stick_direction = ""
			_stick_moved = false
			_hud.set_virtual_stick(_stick_origin, Vector2.ZERO, true)
		elif _stick_touch_index == 0:
			var was_moved := _stick_moved
			var drag := touch_event.position - _stick_origin
			_cancel_virtual_stick()
			if not UILayout.is_portrait(self) and not was_moved and drag.length() <= TAP_MAX_DRAG:
				_try_tap_to_move(touch_event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var drag_event := event as InputEventScreenDrag
		if drag_event.index != 0 or _stick_touch_index != 0:
			return
		var drag := drag_event.position - _stick_origin
		_hud.set_virtual_stick(_stick_origin, drag, true)
		if drag.length() >= STICK_DEADZONE:
			_stick_moved = true
			_stick_direction = _direction_from_delta(drag)
		else:
			_stick_direction = ""
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.button_index == MOUSE_BUTTON_LEFT and _stick_touch_index < 0:
			if mouse_event.pressed:
				if not _hud.accepts_stick_at(mouse_event.position):
					return
				_stick_mouse_active = true
				_stick_origin = mouse_event.position
				_stick_direction = ""
				_stick_moved = false
				_hud.set_virtual_stick(_stick_origin, Vector2.ZERO, true)
			elif _stick_mouse_active:
				var was_moved := _stick_moved
				var drag := mouse_event.position - _stick_origin
				_cancel_virtual_stick()
				if not UILayout.is_portrait(self) and not was_moved and drag.length() <= 8.0:
					_try_tap_to_move(mouse_event.position)
	elif event is InputEventMouseMotion:
		if _stick_mouse_active and _stick_touch_index < 0:
			var motion_event := event as InputEventMouseMotion
			var drag := motion_event.position - _stick_origin
			_hud.set_virtual_stick(_stick_origin, drag, true)
			if drag.length() >= STICK_DEADZONE:
				_stick_moved = true
				_stick_direction = _direction_from_delta(drag)
			else:
				_stick_direction = ""


func _cancel_virtual_stick() -> void:
	_stick_touch_index = -1
	_stick_mouse_active = false
	_stick_direction = ""
	_stick_moved = false
	if _hud != null:
		_hud.set_virtual_stick(Vector2.ZERO, Vector2.ZERO, false)


func _held_move_direction() -> String:
	if not _stick_direction.is_empty():
		return _stick_direction
	for direction in MOVE_PRIORITY:
		if Input.is_action_pressed("move_" + direction):
			return direction
	return ""


func _direction_from_delta(delta: Vector2) -> String:
	if absf(delta.x) >= absf(delta.y):
		return "right" if delta.x > 0.0 else "left"
	return "down" if delta.y > 0.0 else "up"


func _try_tap_to_move(screen_position: Vector2) -> void:
	if not _can_accept_world_input():
		return
	var world_position: Vector2 = get_canvas_transform().affine_inverse() * screen_position
	var target_tile := Vector2i(
		floori(world_position.x / float(tile_size)),
		floori(world_position.y / float(tile_size))
	)
	var delta := target_tile - player_tile
	if delta != Vector2i.ZERO:
		_try_step(_direction_from_delta(Vector2(delta)))


func _ensure_initial_room() -> void:
	if not current_room_id.is_empty() or not _ready_complete:
		return
	var room_id := GameState.current_room
	if not DataDB.rooms_walk.has(room_id):
		room_id = "gate-approach"
	var tile := GameState.player_tile
	var direction := _rules.normalize_direction(GameState.player_direction)
	setup(room_id, tile, direction)


func _activate_room(
	room_id: String,
	tile: Vector2i,
	direction: String,
	announce: bool,
	autosave: bool,
	trigger_on_enter: bool,
	allow_chapter_advance: bool = true,
	original_scene: int = -1
) -> void:
	_cancel_virtual_stick()
	var room_data: Dictionary = DataDB.room(room_id, original_scene)
	if room_data.is_empty():
		push_error("Cannot activate unknown room: " + room_id)
		_transitioning = false
		return
	_halt_step_motion()
	var normalized_direction := _rules.normalize_direction(direction)
	var previous_room := current_room_id
	_rules.enter(room_data, tile, normalized_direction, allow_chapter_advance, original_scene)
	_notify_mission_enter_room(room_id)
	_display_room(room_id, GameState.player_tile, normalized_direction)
	_refresh_control_state()
	if announce:
		call_deferred(
			"_announce_room_entry",
			_room_epoch,
			autosave,
			trigger_on_enter,
			previous_room
		)
	else:
		_transitioning = false


func _display_room(room_id: String, target: Vector2i, direction: String, preserve_roamers: bool = false) -> void:
	# Re-read after entry scripts: same room ID can represent a different scene.
	_room_epoch += 1
	room = DataDB.room(room_id)
	_rules.bind_room(room, target, direction)
	current_room_id = room_id
	tile_size = maxi(int(room.get("tile_size", 64)), 1)
	player_tile = GameState.player_tile
	player_direction = GameState.player_direction
	_room_renderer._rebuild_room(preserve_roamers)


func _announce_room_entry(
	epoch: int,
	autosave: bool,
	trigger_on_enter: bool,
	previous_room: String
) -> void:
	if epoch != _room_epoch or not is_inside_tree():
		return
	_gameState_autosave_if_needed(autosave)
	var room_snapshot := room.duplicate(true)
	_hud.show_room_banner(room_snapshot)
	room_entered.emit(room_snapshot)
	if epoch != _room_epoch or not is_inside_tree():
		return
	if trigger_on_enter:
		_emit_on_enter_cutscene_if_needed(previous_room)
	if _shutter == null:
		_transitioning = false
	_refresh_control_state()


func _transition_to_room(room_id: String, tile: Vector2i, direction: String, original_scene: int = -1) -> void:
	if _shutter != null or not is_inside_tree():
		return
	_transitioning = true
	_halt_step_motion()
	_cancel_virtual_stick()
	_refresh_control_state()
	_shutter = DOOR_SHUTTER.new()
	add_child(_shutter)
	await _shutter.move_to(1.0)
	if not is_inside_tree():
		return
	_activate_room(room_id, tile, direction, true, true, true, true, original_scene)
	await _shutter.move_to(0.0)
	if not is_inside_tree():
		return
	_shutter.queue_free()
	_shutter = null
	_transitioning = false
	_refresh_control_state()


func _gameState_autosave_if_needed(enabled: bool) -> void:
	if not enabled:
		return
	if GameState.party.is_empty():
		return
	if not GameState.save_game():
		_hud.show_toast("自动保存失败。")


func _emit_on_enter_cutscene_if_needed(previous_room: String) -> void:
	var cutscene_id := str(room.get("onEnter", ""))
	if cutscene_id.is_empty():
		return
	var from_value: Variant = room.get("onEnterFrom", [])
	if from_value is Array and not (from_value as Array).is_empty():
		var allowed := false
		for raw_from in (from_value as Array):
			if str(raw_from) == previous_room:
				allowed = true
				break
		if not allowed:
			return
	var flag := str(room.get("onEnterFlag", "cutscene_" + cutscene_id))
	if bool(GameState.flags.get(flag, false)):
		return
	GameState.flags[flag] = true
	_gameState_autosave_if_needed(true)
	cutscene_requested.emit(cutscene_id)


func _update_boss_marker() -> void:
	var event_data: Dictionary = room.get("event", {})
	var hidden_hotspot := bool(event_data.get("hotspot", false)) and not event_data.has("markerTile")
	if not _rules.boss_event_active() or event_data.get("hiddenMarker", false) or hidden_hotspot:
		_boss_marker.visible = false
		return
	var event_tile := _rules.tile_from_array(event_data.get("markerTile", room.get("event_tile", [])), Vector2i(-1, -1))
	if event_tile.x < 0:
		_boss_marker.visible = false
		return
	var encounter_id := str(event_data.get("encounter", ""))
	var encounter_def: Dictionary = DataDB.encounters.get(encounter_id, {})
	var boss_enemy_id := ""
	var enemies_list: Variant = encounter_def.get("enemies", [])
	if enemies_list is Array and not (enemies_list as Array).is_empty():
		boss_enemy_id = str((enemies_list as Array)[0])
	var art_path := DataDB.enemy_art(boss_enemy_id) if not boss_enemy_id.is_empty() else "res://assets/enemies/boss-bone-sentinel.tres"
	if ResourceLoader.exists(art_path):
		var tex: Texture2D = DataDB.scene_art(art_path)
		if tex != null:
			_boss_sprite.texture = tex
			var scale_factor := DataDB.enemy_scale(tex, 88.0, 0.14, 1.4)
			_boss_sprite.scale = Vector2(scale_factor, scale_factor)
	_boss_marker_base_position = _tile_center(event_tile)
	_boss_marker.position = _boss_marker_base_position
	_boss_marker.visible = true


func _update_player_texture() -> void:
	_leader_id = _select_leader_id()
	var entry := _walk_entry_for_character(_leader_id)
	var texture_path := str(entry.get("path", "res://assets/characters/walk/%s.png" % _leader_id))
	var texture: Texture2D = null
	if ResourceLoader.exists(texture_path):
		var loaded: Resource = load(texture_path)
		if loaded is Texture2D:
			texture = loaded
	if texture == null and _leader_id != "kong":
		var fallback_path := "res://assets/characters/walk/kong.png"
		if ResourceLoader.exists(fallback_path):
			var fallback_loaded: Resource = load(fallback_path)
			if fallback_loaded is Texture2D:
				texture = fallback_loaded
				entry = _walk_entry_for_character("kong")
	if texture == null:
		_player_sprite.visible = false
		_player_fallback.visible = true
		_player_fallback.text = str(DataDB.characters.get(_leader_id, {}).get("name", "旅人"))
		return
	_player_fallback.visible = false
	_player_sprite.visible = true
	_player_sprite.texture = texture
	_player_sprite.hframes = maxi(int(entry.get("columns", 3)), 1)
	_player_sprite.vframes = maxi(int(entry.get("rows", 4)), 1)
	var frame_height := int(entry.get("frame_height", texture.get_height() / _player_sprite.vframes))
	_player_sprite.offset = Vector2(0.0, -float(frame_height) * 0.5 + float(tile_size) * 0.5)
	var raw_rows: Variant = entry.get("row_order", DIRECTION_ORDER)
	var rows: Array[String] = []
	if raw_rows is Array:
		var row_values: Array = raw_rows
		for raw_row in row_values:
			rows.append(str(raw_row))
	if rows.is_empty():
		rows.assign(DIRECTION_ORDER)
	_walk_rows = rows
	_walk_row = _walk_row_for_direction(player_direction)
	_set_walk_column(1)


func _select_leader_id() -> String:
	for raw_id in GameState.active_party:
		var character_id := str(raw_id)
		if GameState.party.has(character_id):
			return character_id
	var heroes: Array = GameState.party_heroes()
	if not heroes.is_empty():
		return str(heroes[0])
	return "kong"


func _walk_entry_for_character(character_id: String) -> Dictionary:
	var entry := _rules.dictionary_value(_walk_manifest.get(character_id, {}))
	return entry if not entry.is_empty() else _rules.dictionary_value(_walk_manifest.get("kong", {}))


func _walk_row_for_direction(direction: String) -> int:
	var normalized := _rules.normalize_direction(direction)
	var index := _walk_rows.find(normalized)
	return index if index >= 0 else DIRECTION_ORDER.find(normalized)


func _set_walk_column(column: int) -> void:
	if _player_sprite == null:
		return
	var clamped_column := clampi(column, 0, 2)
	var frame := _walk_row * 3 + clamped_column
	if _player_sprite.frame != frame:
		_player_sprite.frame = frame


func _try_step(direction: String, continuous: bool = false) -> void:
	if not _can_accept_world_input():
		return
	var normalized := _rules.normalize_direction(direction)
	if continuous and normalized == _blocked_direction:
		return
	var action := _rules.step(normalized)
	player_direction = GameState.player_direction
	_walk_row = _walk_row_for_direction(normalized)
	if action.kind != "move":
		_set_walk_column(1)
		if continuous:
			_blocked_direction = normalized
		_present_action(action)
		return
	var target: Vector2i = action.to
	_step_parity = (_step_parity + 1) % 2
	_walk_clock = 0.0
	_set_walk_column(0 if (_step_parity % 2 == 0) else 2)
	_step_tween = create_tween()
	if continuous:
		_step_tween.set_trans(Tween.TRANS_LINEAR)
	else:
		_step_tween.set_trans(Tween.TRANS_SINE)
		_step_tween.set_ease(Tween.EASE_IN_OUT)
	_step_tween.tween_property(_player, "position", _tile_center(target), STEP_DURATION)
	_step_tween.tween_callback(_finish_step.bind(action.ticket))


func _finish_step(ticket: int) -> void:
	if not is_inside_tree():
		return
	var action := _rules.finish(ticket)
	if action.kind == "stale":
		return
	player_tile = GameState.player_tile
	player_direction = GameState.player_direction
	_player.position = _tile_center(player_tile)
	if action.kind != "landed":
		_set_walk_column(1)
		_present_action(action)
		return
	if _check_roam_contact():
		_set_walk_column(1)
		return
	if _can_accept_world_input():
		var next_dir := _held_move_direction()
		if not next_dir.is_empty():
			_try_step(next_dir, true)
			return
	_set_walk_column(1)


func _present_action(action: Dictionary) -> void:
	match action.kind:
		"interaction":
			_cancel_virtual_stick()
			_interaction_resolver._execute_interaction(action.hit)
		"reward":
			_cancel_virtual_stick()
			_interaction_resolver.show_reward(action)
		"missing":
			_hud.show_toast(action.message, "sky", 1.6)
		"dialogue":
			_cancel_virtual_stick()
			_hud.show_dialogue(action.pages)
			_refresh_control_state()
		"cutscene":
			cutscene_requested.emit(action.id)
		"locked":
			_hud.show_toast(action.message, "rose", 2.8)
		"opened":
			GameState.state_changed.emit()
			_gameState_autosave_if_needed(true)
			_opening_door = action.flag
			_hud.show_message(DataDB.room_display_name(current_room_id), action.message, "gold")
			_refresh_control_state()
		"travel":
			_transition_to_room(action.room, action.tile, action.direction, action.scene)


func _check_roam_contact() -> bool:
	return _roam_controller._check_player_contact()


func _halt_step_motion() -> void:
	# Immediately stop any in-flight step so an encounter trigger cannot leave
	# the avatar sliding an extra tile or two ("inertia" after contact).
	if _step_tween != null and _step_tween.is_valid():
		_step_tween.kill()
	_step_tween = null
	_rules.cancel()
	if _player != null:
		_player.position = _tile_center(player_tile)
	_set_walk_column(1)


func _exit_step_direction(exit_data: Dictionary) -> String:
	return _rules.exit_step_direction(exit_data)


func _portal_guards_match(guards: Array) -> bool:
	return _rules.portal_guards_match(guards)


func _resolve_original_portal(exit_data: Dictionary) -> Dictionary:
	return _rules.resolve_original_portal(exit_data)


func _handle_exit_at(tile: Vector2i, step_direction: String = "") -> bool:
	if _moving or _transitioning or _hud.is_message_open():
		return false
	var portal := _rules.chosen_exit_at(tile, step_direction)
	if portal.is_empty():
		return false
	var result := _rules.check_portal(portal)
	_present_action(result)
	return result.kind == "travel"


var debug_suppress_wandering := false


func _trigger_room_encounter(roam_id: int) -> void:
	if OS.is_debug_build() and debug_suppress_wandering:
		return
	_encounter_director._trigger_room_encounter(roam_id)


func _spawn_roam_monsters() -> void:
	if OS.is_debug_build() and debug_suppress_wandering:
		_roam_controller._clear_roam_monsters()
		_encounter_director._clear_runtime_encounters()
		return
	_roam_controller._spawn_roam_monsters()


func _update_roam_monsters(delta: float) -> void:
	_roam_controller._update_roam_monsters(delta)


func _is_exit_tile(tile: Vector2i) -> bool:
	return _rules.is_exit_tile(tile)


func _interaction_at(tile: Vector2i) -> Dictionary:
	return _rules.interaction_at(room, tile)


func _trigger_boss(interaction: Dictionary) -> void:
	var event_data := _rules.dictionary_value(interaction.get("event", {}))
	if event_data.is_empty():
		return
	_cancel_virtual_stick()
	_transitioning = true
	_hud.set_controls_enabled(false)
	var payload := event_data.duplicate(true)
	payload["source_scene"] = DataDB.active_scene_for_room(current_room_id)
	payload["source_ref"] = str(event_data.get("source_ref", ""))
	_hud.play_encounter_flash(Color("d95b65"), func() -> void:
		if not is_inside_tree():
			return
		boss_requested.emit(payload)
	)


func _trigger_battle_interaction(interaction: Dictionary) -> void:
	var data := _rules.dictionary_value(interaction.get("data", {}))
	var encounter_id := str(data.get("encounter", ""))
	if encounter_id.is_empty() or not DataDB.encounters.has(encounter_id):
		_hud.show_toast("这里没有反应。", "sky", 1.2)
		return
	var flag := str(data.get("flag", ""))
	if not flag.is_empty() and bool(GameState.flags.get(flag, false)):
		_hud.show_toast("这里的强敌已经被击败。", "sky", 1.8)
		return
	_cancel_virtual_stick()
	_transitioning = true
	_hud.set_controls_enabled(false)
	var payload := {
		"id": str(data.get("id", encounter_id)),
		"encounter": encounter_id,
		"flag": flag,
		"reward": _rules.dictionary_value(data.get("reward", {})),
		"pre": str(data.get("pre", "")),
		"post": str(data.get("post", "")),
		"visit_group": str(data.get("visit_group", "")),
		"source_scene": DataDB.active_scene_for_room(current_room_id),
		"source_ref": str(data.get("source_ref", "")),
	}
	_hud.play_encounter_flash(Color("d95b65"), func() -> void:
		if not is_inside_tree():
			return
		boss_requested.emit(payload)
	)


func _mission_director() -> Node:
	return get_node_or_null("/root/MissionDirector")


func _notify_mission_enter_room(room_id: String) -> void:
	var director := _mission_director()
	if director != null and director.has_method("on_enter_room"):
		var result: Dictionary = director.call("on_enter_room", room_id)
		if result.get("ok", false) and not result.get("pages", []).is_empty():
			_hud.show_dialogue(result["pages"])


func _open_map() -> void:
	var map_screen := get_node_or_null("/root/MapScreen")
	if map_screen != null and map_screen.has_method("open_map"):
		map_screen.call("open_map", self, current_room_id)
	else:
		_hud.show_toast("地图功能不可用。", "sky", 1.6)


func _open_menu() -> void:
	if not _can_accept_world_input():
		return
	var menu := PARTY_MENU.new()
	menu.map_requested.connect(func() -> void:
		_close_overlay()
		_open_map()
	)
	menu.save_imported.connect(func() -> void:
		_close_overlay()
		# Import already wrote the new checkpoint. Run the ordinary room
		# entry without repeating its generic autosave.
		setup(GameState.current_room, GameState.player_tile, GameState.player_direction, false)
	)
	menu.title_requested.connect(func() -> void:
		_close_overlay()
		title_requested.emit()
	)
	_open_overlay(menu)
	menu.open_menu()


func _open_shop(data: Dictionary) -> void:
	if not _can_accept_world_input():
		return
	var shop_mode := str(data.get("shop_mode", "all"))
	var shop_title := str(data.get("label", ""))
	var shop := SHOP_OVERLAY.new()
	shop.purchase_made.connect(_on_shop_purchase)
	_open_overlay(shop)
	shop.open_shop(current_room_id, shop_mode, shop_title, str(data.get("shop_ref", "")))


func _open_prayer(prayer_refs: Array = []) -> void:
	if not _can_accept_world_input():
		return
	var prayer := PRAYER_OVERLAY.new()
	prayer.teleport_requested.connect(_on_prayer_teleport)
	prayer.rested.connect(_on_prayer_rested)
	_open_overlay(prayer)
	prayer.open_prayer(current_room_id, prayer_refs)


func _on_prayer_rested() -> void:
	_hud.play_heal_light(1.05)
	_hud.refresh_world_hud(room)


func _open_overlay(overlay: Control) -> void:
	_cancel_virtual_stick()
	_overlay_open = true
	_active_overlay = overlay
	overlay.connect(&"closed", _close_overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud.overlay_host.add_child(overlay)
	_hud.hide_room_banner()
	_hud.set_world_hud_visible(false)
	_hud.set_controls_enabled(false)


func _close_overlay() -> void:
	if not _overlay_open:
		return
	if _active_overlay != null and is_instance_valid(_active_overlay):
		_active_overlay.queue_free()
	_active_overlay = null
	_overlay_open = false
	_hud.set_world_hud_visible(not _paused)
	_refresh_control_state()


func _on_shop_purchase(message: String) -> void:
	_hud.refresh_world_hud(room)
	if not message.is_empty():
		_hud.show_toast(message, "leaf", 1.8)


func _begin_rescue(npc: Dictionary) -> void:
	var result := MissionDirector.commit_npc(npc["id"], 0)
	if not result.get("ok", false):
		_hud.show_toast(str(result["message"]), "rose")
		return
	_transitioning = true
	_refresh_control_state()
	_hud.show_message(DataDB.room_display_name(current_room_id), "铁门已打开。")
	await _hud.message_closed
	await _room_renderer.open_door(npc["rescue"]["flag"])
	_hud.show_dialogue(result["pages"])
	await _hud.message_closed
	GameState.recruit_hero(npc["rescue"]["hero"])
	_teleport_original_service(result)


func _teleport_original_service(result: Dictionary) -> void:
	var room_id := str(result.get("destination_room", ""))
	var scene := int(result.get("destination_scene", -1))
	var destination := DataDB.room(room_id, scene)
	if destination.is_empty():
		return
	_close_overlay()
	_transitioning = true
	var target: Vector2i = result.get("destination_tile", Vector2i(-1, -1))
	if target.x < 0 or target.y < 0:
		target = _rules.default_spawn_for_room(destination)
	_activate_room(
		room_id, target, str(result.get("destination_direction", "down")),
		true, true, false, false, scene
	)
	if result.has("arrival_dialogue"):
		_hud.show_dialogue(result["arrival_dialogue"])
		_refresh_control_state()


func _on_prayer_teleport(room_id: String) -> void:
	if not DataDB.rooms_walk.has(room_id):
		return
	_close_overlay()
	_transitioning = true
	var destination: Dictionary = DataDB.room(room_id)
	var destination_tile := _rules.default_spawn_for_room(destination)
	_activate_room(room_id, destination_tile, "down", true, true, false, false)


func _on_message_closed() -> void:
	if not _opening_door.is_empty():
		var flag := _opening_door
		_opening_door = ""
		_transitioning = true
		await _room_renderer.open_door(flag)
		# Ignore movement held or re-pressed while the door was opening.
		_blocked_direction = _held_move_direction()
		_transitioning = false
	_refresh_control_state()


func _on_game_state_changed() -> void:
	if not _ready_complete or room.is_empty() or _hud == null:
		return
	_hud.refresh_world_hud(room)
	_update_boss_marker()
	if _leader_id != _select_leader_id():
		_update_player_texture()


func _on_mission_started(_mission_id: String, _text: String) -> void:
	_hud.call_deferred("show_toast", "新任务开启", "gold", 2.6)


func _on_key_item_received(item_id: String) -> void:
	var item: Dictionary = DataDB.items.get(item_id, {})
	_hud.call_deferred("show_toast", "获得关键道具：%s" % str(item.get("name", item_id)), "gold", 2.8)


func _can_accept_world_input() -> bool:
	if _paused or _moving or _transitioning or _overlay_open or _encounter_locked:
		return false
	if _hud == null or _hud.is_message_open():
		return false
	return true


func _refresh_control_state() -> void:
	if _hud == null:
		return
	var message_visible: bool = bool(_hud.is_message_open())
	var enabled: bool = (
		not _paused
		and not _transitioning
		and not _overlay_open
		and not message_visible
	)
	_hud.set_controls_enabled(enabled)


func _is_tile_walkable_in(room_data: Dictionary, tile: Vector2i) -> bool:
	return _rules.is_tile_walkable_in(room_data, tile)


func _terrain_walkable(room_data: Dictionary, tile: Vector2i) -> bool:
	return _rules.terrain_walkable(room_data, tile)


func _tile_center(tile: Vector2i) -> Vector2:
	return Vector2(
		float(tile.x * tile_size) + float(tile_size) * 0.5,
		float(tile.y * tile_size) + float(tile_size) * 0.5
	)


func _load_walk_manifest() -> Dictionary:
	if not FileAccess.file_exists(WALK_MANIFEST_PATH):
		return {}
	var text := FileAccess.get_file_as_string(WALK_MANIFEST_PATH)
	if text.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		var manifest: Dictionary = parsed
		return manifest
	return {}
