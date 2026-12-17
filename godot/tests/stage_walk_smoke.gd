extends Node

# Walk the real prologue, stubbing only battle results. The full-route test
# plays those battles but fast-forwards cutscenes, so it cannot verify staging.
var _main: Node
var _failures: Array[String] = []
var _capture := OS.get_environment("DC_STAGE_SHOTS")
var _walk_frames := {}
var _dracula: Array[String] = []
var _dialogue_count := 0
var _duet_count := 0
var _seen := {}


func _check(ok: bool, label: String) -> void:
	if not ok and not label in _failures:
		_failures.append(label)
		push_error("STAGE_WALK_FAIL " + label)


func _ready() -> void:
	get_window().size = Vector2i(1280, 720)
	_main = load("res://scenes/main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	_main._begin_new_game()
	_main._skip_intro()
	await get_tree().process_frame
	var battles := []
	for tick in 3000:
		if _main.battle_scene != null:
			var encounter: String = _main.pending_scripted_battle.encounter
			battles.append(encounter)
			var expected := "res://assets/backgrounds/battle-101.webp" if encounter == "prologue-hall-mobs" else "res://assets/maps/fullroom/orig-66.tres"
			var stage: Texture2D = _main.battle_scene._backdrop.stage_texture
			_check(stage != null and stage.resource_path == expected, "wrong prologue backdrop: " + encounter)
			if not _capture.is_empty():
				await _shot("battle-" + encounter)
			_main._on_battle_finished({"victory": not _main.pending_scripted_battle.scripted_defeat})
		elif _main.overlay_kind != "cutscene":
			break
		elif not _main._stage_changing:
			var line: Dictionary = _main.cutscene_lines[_main.cutscene_index]
			if line.has("beat"):
				_sample_walk()
				if line.has("intertitle"):
					_check(_main.active_overlay.has_node("Intertitle"), "missing two-days-later card")
				if not _capture.is_empty() and line.has("walk_time") and line.walk_time > 1.0:
					await _shot("%d-walk-%d" % [battles.size(), _main.cutscene_index])
			else:
				await _check_dialogue(line)
				var press := InputEventAction.new()
				press.action = "confirm"
				press.pressed = true
				Input.parse_input_event(press)
				var release := press.duplicate()
				release.pressed = false
				Input.parse_input_event(release)
		await get_tree().create_timer(0.04).timeout
	_check(battles == ["prologue-hall-mobs", "prologue-dracula-solo", "prologue-dracula-twin"], "battle order")
	for actor in ["william", "simpe", "barbara", "kong", "helen"]:
		_check(_walk_frames.get(actor, {}).size() == 3, actor + " did not animate all three upward walk frames")
	_check(_dialogue_count == 68, "expected 68 source dialogue lines; got " + str(_dialogue_count))
	_check(_dracula.size() == 6 and _dracula[0].begins_with("你们是圣血源战士") and _dracula[-1].begins_with("哈哈哈"), "Dracula before/after both fights")
	_check(_duet_count == 7, "Kong and Helen conversation")
	var world: Node = _main.world
	_check(world.current_room_id == "gate-bailey" and world.player_tile == Vector2i(11, 35), "scene 125 handoff")
	world._try_step("down")
	await get_tree().create_timer(1.0).timeout
	_check(world.current_room_id == "gate-approach" and not world._paused, "walk back to the entrance without restarting prologue")
	if _failures.is_empty():
		print("STAGE_WALK_OK lines=", _dialogue_count, " dracula=", _dracula.size(), " duet=", _duet_count)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _sample_walk() -> void:
	for id in _main._cutscene_actor_holders:
		var actor: Node2D = _main._cutscene_actor_holders[id]
		_check(actor.get_parent().y_sort_enabled and actor.z_index == 0, "stage actor ignores ground depth: " + str(id))
		if not actor.has_node("WalkSheet"):
			continue
		var sheet: Sprite2D = actor.get_node("WalkSheet")
		var before: Vector2 = actor.get_meta("previous", actor.position)
		if actor.position.y < before.y - 0.5 and actor.position.x == before.x:
			if actor.has_meta("walk") and actor.get_meta("walk").is_running():
				_check(sheet.frame < 3, id + " facing backwards while going up")
				_walk_frames.get_or_add(id, {})[sheet.frame] = true
		actor.set_meta("previous", actor.position)


func _check_dialogue(line: Dictionary) -> void:
	_dialogue_count += 1
	var label: RichTextLabel = _main.active_overlay.find_child("Body", true, false)
	_check(label.is_visible_in_tree() and label.text == line.text, "missing dialogue: " + line.text)
	if not line.portrait.is_empty():
		var portrait: TextureRect = _main._story_dialogue.portrait
		_check(portrait.is_visible_in_tree() and portrait.texture != null and line.portrait in portrait.texture.resource_path, "missing portrait: " + line.speaker)
	if line.speaker == "魔王德古拉":
		var bust: Texture2D = _main._story_dialogue.portrait.texture
		_check(bust != null and bust.resource_path == "res://assets/characters/boss-dracula/portrait.png",
			"Dracula dialogue must use the dedicated bust, not the full battle sprite")
		_dracula.append(line.text)
	if line.get("duet", false):
		_duet_count += 1
		var partner: TextureRect = _main._story_dialogue.partner
		_check(partner.is_visible_in_tree() and partner.texture != _main._story_dialogue.portrait.texture, "both portraits visible")
	if not _capture.is_empty():
		await _shot(line.portrait + ("-duet" if line.get("duet", false) else ""))


func _shot(key: String) -> void:
	if _seen.has(key):
		return
	_seen[key] = true
	await get_tree().create_timer(0.31).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_capture.path_join(key + ".png"))
