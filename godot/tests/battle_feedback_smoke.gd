extends Control

const BattleFighterScript := preload("res://scripts/battle/battle_fighter.gd")
const BattleFxScript := preload("res://scripts/battle/battle_fx.gd")
const BattleScene := preload("res://scenes/battle.tscn")
const UIStyle := preload("res://scripts/exploration/ui_style.gd")

const VIEWPORT_SIZE := Vector2(1280.0, 720.0)
const FEEDBACK_COLOR := Color("#e85b4d")

var _failures: Array[String] = []
var _stage: Control
var _fighter_layer: Control
var _fx_layer: Control
var _fx: Variant


func _ready() -> void:
	_build_test_stage()
	await get_tree().process_frame
	await _run_feedback_checks()
	await _run_battle_ui_checks()
	await _seeded_replay_checks()
	await _legacy_rescue_battle()
	if _failures.is_empty():
		print("BATTLE_FEEDBACK_OK")
		get_tree().quit(0)
	else:
		for failure in _failures:
			push_error("BATTLE_FEEDBACK_FAIL: " + failure)
		get_tree().quit(1)


func _build_test_stage() -> void:
	theme = load("res://themes/jrpg_theme.tres")
	var background := ColorRect.new()
	background.color = Color("#211a20")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

	_stage = Control.new()
	_stage.name = "Stage"
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stage)

	var ground := ColorRect.new()
	ground.color = Color("#493a39")
	ground.anchor_top = 0.58
	ground.anchor_bottom = 1.0
	ground.anchor_right = 1.0
	ground.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(ground)

	_fighter_layer = Control.new()
	_fighter_layer.name = "Fighters"
	_fighter_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fighter_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_fighter_layer)

	_fx_layer = Control.new()
	_fx_layer.name = "Effects"
	_fx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_fx_layer)

	var flash_overlay := ColorRect.new()
	flash_overlay.name = "Flash"
	flash_overlay.color = Color(1.0, 0.92, 0.72, 0.0)
	flash_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(flash_overlay)

	_fx = BattleFxScript.new()
	_fx.bind(self, _stage, _fx_layer, flash_overlay)


func _run_feedback_checks() -> void:
	var attacker: Variant = _create_fighter(
		"kong",
		DataDB.character_battle_frames("kong"),
		Vector2(170.0, 238.0),
		false,
		false
	)
	var target: Variant = _create_fighter(
		"bone-knight",
		DataDB.enemy_battle_frames("bone-knight"),
		Vector2(795.0, 220.0),
		true,
		true
	)
	await get_tree().process_frame

	_check(attacker._has_frames, "hero battle animation sheet loaded")
	_check(target._has_frames, "enemy battle animation sheet loaded")
	target.update_status(20, 20)
	_check(target._plate_name.text == target.display_name, "enemy nameplate uses the name alone")
	_check(attacker._sprite != null, "hero AnimatedSprite2D exists")
	_check(target._sprite != null, "enemy AnimatedSprite2D exists")
	if attacker._sprite == null or target._sprite == null:
		return

	var impact_position: Vector2 = target.get_impact_position()
	var plate_center: Vector2 = target._plate.get_global_rect().get_center()
	_check(
		plate_center.y - impact_position.y > target._plate.size.y,
		"enemy impact anchor excludes the nameplate"
	)
	_check(target.get_effect_scale() > 0.0, "enemy impact scale is positive")

	_play_attack(attacker)
	_check(attacker._sprite.animation == "attack", "attack call selects attack animation")
	_check(attacker._sprite.is_playing(), "attack animation starts playing")

	_fx.spawn_sword_slash(attacker, target, FEEDBACK_COLOR, true, 1.0)
	_fx.spawn_impact_particles(target, FEEDBACK_COLOR, true, 1.3, 1.0)
	_fx.spawn_impact_streak(target, FEEDBACK_COLOR, true, 1.0)
	_fx.spawn_critical_blood(target, 1.0)
	_fx.spawn_hit_fx(target, FEEDBACK_COLOR, true, 32.0, 12.0, 38.0, 2.5, 1.0)
	target.play_hurt(true)
	target.apply_hitstop(0.12)
	_check(_fx_layer.get_child_count() >= 5, "slash, blood spray and particles are added to the Effects layer")
	var has_blood_spray := false
	var has_white_ring := false
	for effect in _fx_layer.get_children():
		if effect is Node2D and (effect as Node2D).get_child_count() > 20:
			has_blood_spray = true
			for child in (effect as Node2D).get_children():
				if child is Line2D and (child as Line2D).default_color.r > 0.9 and (child as Line2D).width >= 5.0:
					has_white_ring = true
	_check(has_blood_spray, "critical blood spray emits droplets")
	_check(has_white_ring, "critical hit expands a white ring")
	var particle_burst: Node2D = _fx_layer.get_child(1)
	if DisplayServer.get_name() != "headless":
		await get_tree().create_timer(0.03).timeout
		_check(
			float(target._hit_material.get_shader_parameter("hit_flash")) > 0.1,
			"hurt flash reaches the visible character sprite"
		)
		_check(not target._sprite.is_playing(), "target animation pauses while impact effects play")
		_check(_fx_layer.get_child_count() >= 3, "slash, particles and streak remain visible during their lifetime")
		for effect in _fx_layer.get_children():
			_check(effect is Node2D, "impact effects are separate visual nodes")
		await RenderingServer.frame_post_draw
		_capture_feedback_if_requested()
	else:
		await get_tree().process_frame
		_check(_fx_layer.get_child_count() >= 3, "slash, particles and streak remain visible during their lifetime")
		for effect in _fx_layer.get_children():
			_check(effect is Node2D, "impact effects are separate visual nodes")
	await get_tree().create_timer(0.12).timeout

	attacker.play_idle()
	await get_tree().process_frame
	var idle_frame: int = attacker._sprite.frame
	attacker.apply_hitstop(0.12)
	await get_tree().create_timer(0.045).timeout
	_check(not attacker._sprite.is_playing(), "hitstop pauses the current animation")
	_check(attacker._sprite.frame == idle_frame, "sprite frame stays fixed during hitstop")

	attacker.apply_hitstop(0.18)
	await get_tree().create_timer(0.12).timeout
	_check(not attacker._sprite.is_playing(), "overlapping hitstop extends the pause")
	await get_tree().create_timer(0.11).timeout
	_check(attacker._sprite.is_playing(), "animation resumes after the extended hitstop")
	_check(attacker._sprite.animation == "idle", "hitstop resume preserves the current animation")

	target.apply_hitstop(0.16)
	target.play_enemy_defeat()
	var defeated_frame: int = target._sprite.frame
	await get_tree().create_timer(0.22).timeout
	_check(target._defeated, "defeat marks the fighter before hitstop expires")
	_check(not target._sprite.is_playing(), "defeated fighter remains stopped after hitstop")
	_check(target._sprite.frame == defeated_frame, "hitstop completion does not advance the defeated fighter")

	await get_tree().create_timer(0.35).timeout
	_check(_fx_layer.get_child_count() == 0, "temporary impact effects clean themselves up")


func _legacy_rescue_battle() -> void:
	GameState.new_game()
	GameState.enter_room("orig-50", Vector2i(10, 13), false, 105)
	GameState.flags.merge({"joined-simpe": true, "sigilFire": true, "original-event-55": true})
	GameState.recruit_hero("simpe", 24, false).hp = 215
	GameState.party.kong.hp = 0
	GameState.party.helen.hp = 40
	GameState.active_party = ["kong", "simpe"]
	var raw := GameState.export_save_json()
	_check(GameState.import_save_json(raw, false).ok and GameState.load_game()
		and GameState.save_game() and GameState.load_game() and GameState.active_party == ["kong", "helen"]
		and GameState.party.kong.hp == 0 and GameState.party.helen.hp == 40,
		"legacy rescue promotes the living reserve once without healing the leader")
	var battle = BattleScene.instantiate()
	battle.setup("gate-patrol", {"battle_seed": 147, "pacing": 0.05})
	add_child(battle)
	_check(await _until(func() -> bool: return battle._waiting_for_command or battle.finished)
		and battle._waiting_for_command and battle.active_uid == "ally-helen",
		"the migrated party can act in the next battle")
	battle.queue_free()
	await get_tree().process_frame
	var old: Dictionary = JSON.parse_string(raw)
	old.party.helen.hp = 0
	_check(GameState.import_save_json(JSON.stringify(old)).ok and GameState.save_game() and GameState.load_game()
		and GameState.active_party == ["kong"] and GameState.party.kong.hp == 1 and GameState.party.helen.hp == 0,
		"last living rescue removed with no reserve restores only one HP")
	old.party.simpe.hp = 0
	_check(GameState.import_save_json(JSON.stringify(old)).ok and GameState.party.kong.hp == 0,
		"already defeated legacy party stays defeated")
	old.party.simpe.hp = 215
	old.active_party = ["kong"]
	old.party.helen.hp = 40
	_check(GameState.import_save_json(JSON.stringify(old)).ok and GameState.active_party == ["kong"]
		and GameState.party.kong.hp == 0, "removing a benched rescue does not change the formation")


func _run_battle_ui_checks() -> void:
	for opening in [false, true]:
		GameState.new_game()
		var encounter_id := "gate-patrol"
		var options := {"pacing": 0.18, "apply_rewards": false}
		if opening:
			options.merge(DataDB.story.cutscenes["intro-gate"].next_battle, true)
			encounter_id = options.encounter
		var battle = BattleScene.instantiate()
		battle.setup(encounter_id, options)
		add_child(battle)
		_check(await _until(func() -> bool: return battle._waiting_for_command), "party reaches real battle input")
		if not battle._waiting_for_command:
			battle.queue_free()
			continue
		var ids: Array = battle.allies.map(func(ally): return str(ally.id))
		var expected := ["william", "simpe", "barbara"] if opening else ["kong", "helen"]
		_check(ids == expected and battle._command_title.text == "%s · 行动" % battle._active_ally().name,
				"battle actor reflects the actual prologue or main party")
		_check_indigo_frame(battle._command_panel, "shared command frame")
		_check_command_buttons(battle._command_box.get_child(0), false)
		await _capture_battle_ui("battle-opening-commands" if opening else "battle-main-commands")

		# Check the disabled rendering directly without racing the auto-turn timer.
		battle._waiting_for_command = false
		battle._ui.refresh_command_menu()
		_check_command_buttons(battle._command_box.get_child(0), true)
		battle._waiting_for_command = true
		battle._ui.refresh_command_menu()
		for pair in [[KEY_1, "target"], [KEY_2, "skills"], [KEY_3, "items"]]:
			await _tap_key(pair[0])
			_check(battle._command_mode == pair[1], "keyboard reaches shared %s command" % pair[1])
			_check_indigo_frame(battle._command_panel, "shared submenu frame")
			await _tap_key(KEY_ESCAPE)
			_check(battle._command_mode == "root", "Escape returns to shared command row")

		# Set up only the outcome; the game's own settlement emits the final result.
		if opening:
			battle._complete_defeat()
		else:
			for enemy in battle.enemies:
				enemy.hp = 0
			battle._check_outcome()
		battle.command_submitted.emit()
		_check(await _until(func() -> bool: return battle._result_waiting), "battle reaches settlement")
		_check_indigo_frame(battle._result_panel, "settlement shares command and menu frame")
		var result_title := "战斗败北" if opening else "战斗胜利"
		_check(battle._result_title.text == result_title and battle._result_continue.text == "继续" and
				not battle._command_panel.visible,
				"settlement retains outcome and continue")
		if not opening:
			_check("经验 +%d" % battle.result_data.rewards.xp in battle._result_body.get_parsed_text() and
					"金币 +%d" % battle.result_data.rewards.gold in battle._result_body.get_parsed_text(),
					"settlement retains experience and gold amounts")
		await _capture_battle_ui("battle-opening-settlement" if opening else "battle-main-settlement")
		if not opening:
			await _check_settlement_resize(battle)
		await _tap_key(KEY_ENTER)
		_check(battle.result_emitted and not battle._result_overlay.visible, "continue emits result")
		battle.queue_free()
		await get_tree().process_frame


func _check_settlement_resize(battle: Control) -> void:
	var window := get_window()
	var original := window.size
	window.size = Vector2i(640, 360)
	await get_tree().process_frame
	await get_tree().process_frame
	var compact_font: int = battle._result_continue.get_theme_font_size("font_size")
	_check(battle._compact and battle._ui_scale > 1.0 and compact_font == ceili(19 * battle._ui_scale),
		"settlement fonts use compact scale on first resize")
	window.size = Vector2i(1280, 720)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(not battle._compact and is_equal_approx(battle._ui_scale, 1.0)
		and battle._result_continue.get_theme_font_size("font_size") == UIStyle.PRIMARY_ACTION_FONT,
		"settlement fonts return to desktop size when expanded")
	window.size = original
	await get_tree().process_frame


func _check_command_buttons(row: Container, disabled: bool) -> void:
	var captions: Array[String] = ["攻击", "技能", "道具", "撤退"]
	_check(row.get_child_count() == captions.size(), "four shared battle commands")
	for i in mini(row.get_child_count(), captions.size()):
		var button := row.get_child(i) as Button
		_check(button != null and button.text == captions[i] and button.icon != null and
				button.disabled == disabled, "original action, icon and availability: " + captions[i])
		for state in ["normal", "hover", "pressed", "focus", "disabled"]:
			var actual := button.get_theme_stylebox(state) as StyleBoxFlat
			var expected := UIStyle.indigo_button(state)
			_check(actual != null and actual.bg_color == expected.bg_color and
					actual.border_color == expected.border_color, "shared button style: " + state)


func _check_indigo_frame(panel: PanelContainer, description: String) -> void:
	var style := panel.get_theme_stylebox("panel") as StyleBoxTexture
	_check(style != null and style.texture == UIStyle.INDIGO_FRAME, description)


func _until(predicate: Callable) -> bool:
	for i in range(60):
		if predicate.call():
			return true
		await get_tree().create_timer(0.03).timeout
	return false


func _tap_key(key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = key
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await get_tree().process_frame


func _capture_battle_ui(id: String) -> void:
	var capture_dir := OS.get_environment("FEEDBACK_CAPTURE_DIR")
	if capture_dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await get_tree().create_timer(0.05).timeout
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(capture_dir)
	_check(get_viewport().get_texture().get_image().save_png(capture_dir.path_join(id + ".png")) == OK,
			"battle screenshot saved: " + id)


func _create_fighter(
	unit_id: String,
	manifest: Dictionary,
	position_value: Vector2,
	show_plate: bool,
	is_boss: bool
) -> Variant:
	var fighter: Control = BattleFighterScript.new()
	fighter.name = unit_id.capitalize()
	fighter.position = position_value
	fighter.size = Vector2(300.0, 390.0)
	fighter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fighter_layer.add_child(fighter)
	fighter.call("setup", {
		"uid": unit_id,
		"kind": "enemy" if show_plate else "ally",
		"name": "骨骑士" if show_plate else "康",
		"level": 9,
		"character_id": "kong" if not show_plate else "",
		"enemy_id": "bone-knight" if show_plate else "",
		"boss": is_boss,
		"color": "#d99a35",
		"manifest": manifest,
		"show_plate": show_plate,
	})
	return fighter


func _play_attack(fighter: Variant) -> void:
	fighter.call("play_attack", 1.0)


func _capture_feedback_if_requested() -> void:
	var capture_dir := OS.get_environment("FEEDBACK_CAPTURE_DIR")
	if capture_dir.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(capture_dir))
	var image := get_viewport().get_texture().get_image()
	var output_path := capture_dir.path_join("battle-feedback-impact.png")
	var error := image.save_png(output_path)
	_check(error == OK, "impact screenshot saved to " + output_path)
	if error == OK:
		print("BATTLE_FEEDBACK_CAPTURE=" + output_path)


func _check(condition: bool, description: String) -> void:
	if not condition:
		_failures.append(description)
	else:
		print("BATTLE_FEEDBACK_CHECK=" + description)


class ReplayFx extends BattleFxScript:
	var numbers: Array = []
	var beats: Array = []

	func spawn_damage_number(view: Control, amount: int, color: Color, prefix: String,
			critical: bool, font_size: int, pacing: float) -> void:
		numbers.append([view.uid, amount, critical])
		super.spawn_damage_number(view, amount, color, prefix, critical, font_size, pacing)

	func play_impact(critical: bool, strength: float, pacing: float) -> void:
		beats.append([numbers.size(), critical, strength])
		super.play_impact(critical, strength, pacing)


func _seeded_replay_checks() -> void:
	var baseline: Array = []
	var counts: Array = []
	for detail in [BattleFxScript.Detail.FULL, BattleFxScript.Detail.REDUCED, BattleFxScript.Detail.OFF]:
		GameState.new_game()
		var battle = BattleScene.instantiate()
		var fx := ReplayFx.new()
		battle._fx = fx
		battle.setup("prologue-hall-mobs", {
			"battle_seed": 147, "fx_detail": detail, "apply_rewards": false,
			"party_override": ["kong", "helen", "asura"], "pacing": 0.05,
		})
		add_child(battle)
		var spawned: Array = []
		battle._fx_layer.child_entered_tree.connect(func(node): spawned.append(node.get_class()))
		for unit in battle._all_units():
			unit.hp = 9999
			unit.max_hp = 9999
			unit.dodge = -1
			unit.dodge_bonus = 0
		var actor: Dictionary = battle.allies[0]
		actor.spd = 999
		actor.crit_bonus = 100
		if not await _until(func() -> bool: return battle._waiting_for_command):
			_check(false, "replay reaches battle input")
			battle.queue_free()
			return
		seed(1000 + detail) # Global random calls must not affect a seeded encounter.
		var wave: Dictionary = DataDB.skills["holy-orb"].duplicate(true)
		wave.merge({"hits": 2, "status": "burn", "statusChance": 1.0}, true)
		await battle._resolve_damage_skill(actor, wave, "")
		_check(fx.beats.map(func(b): return b[0]) == [3, 6], "one shared impact per hit wave")
		_check(fx.beats.all(func(b): return not b[1]), "spells cannot produce ordinary critical feedback")
		_check(battle.enemies.all(func(e): return e.statuses.has("burn")), "per-target status")
		var enemy: Dictionary = battle.enemies[0]
		enemy.ai = {}
		enemy.moves = [{"kind": "aoe", "power": 1.0}]
		await battle._perform_enemy_turn(enemy)
		_check(fx.beats.size() == 3 and fx.numbers.size() == 9, "enemy group shares one impact")
		enemy.dodge = 99
		await battle._perform_attack(actor, {"target_uid": enemy.uid})
		_check(fx.numbers.size() == 9, "100% dodge blocks an ordinary attack")
		enemy.dodge = -1
		await battle._perform_attack(actor, {"target_uid": enemy.uid})
		_check(fx.numbers.size() == 10 and fx.numbers[-1][2] and fx.beats[-1][1], "ordinary critical drives the same impact feedback")
		for target in battle.enemies:
			target.hp = 1
			target.definition = {"drops": [{"item": "potion", "chance": 0.5}]}
		await battle._perform_skill(actor, "holy-orb", "")
		battle._check_outcome()
		battle.command_submitted.emit()
		_check(battle.result_data.get("victory", false), "replay settles victory")
		var trace := [fx.numbers, fx.beats, battle.result_data, battle._rng.state]
		if baseline.is_empty():
			baseline = trace
		else:
			_check(trace == baseline, "seeded damage, dodge, critical, rewards and outcome match")
		counts.append(spawned.size())
		battle._dismiss_result()
		battle.queue_free()
		await get_tree().process_frame
	_check(counts[0] > counts[1] and counts[1] > counts[2] and counts[2] == 0, "distinct FX workloads")
