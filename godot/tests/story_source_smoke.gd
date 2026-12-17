extends Node

const MAIN := preload("res://scenes/main.tscn")
const FIRE_INTRO := [
	"是来救同伴吧，圣血源的战士们。",
	"你们把他们怎么样了！",
	"辛普的力量在你们几个中最强，所以德古拉大人把他关在塔楼的黑暗空间里，慢慢耗尽他的体力，现在差不多已经死了。",
	"等我收拾掉你们，你们很快就可以见面了！",
]
var _main: Node
var _errors := 0


func _ready() -> void:
	await _fixture("throne-hall", Vector2i(19, 33), 4)
	await _press(KEY_UP)
	_check(await _wait_battle() and _main.pending_boss_event.get("id") == "demonCross"
		and GameState.player_tile == Vector2i(19, 32), "stepping onto cemetery (19,32) starts the battle with no invented prelude")
	if _main.battle_scene:
		await _finish_test_battle(350, 900, {"cross": 1})
		_check(_main.overlay_kind != "cutscene" and GameState.flags.get("original-event-65", false),
			"cemetery victory records the source guard with no invented dialogue")
		await _settle()
		_check(_main.world.player_tile == Vector2i(19, 32), "victory leaves the player on the original trigger tile")

	await _fixture("orig-40", Vector2i(14, 27), 40)
	await _press(KEY_UP)
	_check(await _wait_battle() and _main.pending_boss_event.get("id") == "fireSpirits"
		and GameState.player_tile == Vector2i(14, 26),
		"church right flank (14,26) starts the fight without cutscene")
	if _main.battle_scene:
		_main._on_battle_finished({"defeat": true, "encounter_id": "event-fire-spirits"})
		_check(_main.overlay_kind == "game_over", "other defeat routes still open the normal game-over screen")

	await _fixture("catacomb-vault", Vector2i(15, 9), 16)
	await _press(KEY_RIGHT)
	var alice_ready := await _wait_story()
	_check(alice_ready and _main.cutscene_lines.size() == 1 and
		_main.cutscene_lines[0].text == "我是魔王德古拉的侍女。", "Alice uses her exact original line at (16,9)")
	if alice_ready:
		await _press(KEY_ENTER)
		if await _wait_battle():
			var gold: int = GameState.gold
			var enemy: Dictionary = _main.battle_scene.enemies[0]
			_check(enemy["definition"]["originalFighterId"] == 69
				and not enemy["ai"]["sequence"].has("逃跑"), "Alice's fixed scene uses the non-fleeing original fighter")
			GameState.party["kong"]["hp"] = 0
			GameState.party["kong"]["mp"] = 0
			_main._on_battle_finished({"defeat": true, "encounter_id": "event-maid-alice"})
			var recovered: Dictionary = GameState.effective_hero_stats_for("kong", GameState.party["kong"])
			_check(_main.overlay_kind == "cutscene" and _main.cutscene_lines[0].text == "知道我的厉害了吧。"
				and GameState.party["kong"]["hp"] == recovered["hp"] and GameState.party["kong"]["mp"] == recovered["mp"]
				and GameState.gold == gold and not GameState.flags.get("original-event-111", false),
				"Alice's defeat restores the original party without rewarding or consuming the encounter")
			_check(not _main._story_hint.visible and not _main._story_skip.visible, "one-line story has no redundant controls")
			_check(_main._story_dialogue.get_parent().modulate.a == 1.0, "story backdrop hides the exploration camera from frame one")
			await _shot("alice-defeat")
			await _press(KEY_ENTER)
			_check(await _until(func(): return _main.world._can_accept_world_input())
				and _main.world.player_tile == Vector2i(15, 9), "Alice defeat resumes at the same tile")
			await _press(KEY_RIGHT)
			if not await _wait_story():
				_check(false, "losing to Alice leaves her encounter available")
			else:
				await _press(KEY_ENTER)
				_check(await _wait_battle(), "Alice retry opens the fight")
			await _finish_test_battle(999, 2500)
			_check(GameState.flags.get("original-event-111", false) and _main.overlay_kind != "cutscene",
				"Alice victory stores original guard and does not show invented dialogue")
		else:
			_check(false, "Alice dialogue advances to fight")

	await _fixture("catacomb-vault", Vector2i(15, 9), 101)
	await _press(KEY_RIGHT)
	await _settle()
	_check(_main.battle_scene == null and _main.overlay_kind != "cutscene",
		"Alice is not repeated in alternate source scene 101")

	await _fixture("library-archive", Vector2i(15, 5), 29)
	await _press(KEY_RIGHT)
	var ice_ready := await _wait_story()
	_check(ice_ready and _main.cutscene_lines.size() == 1 and _main.cutscene_lines[0].text ==
		"这里的宝箱由我们看守，不许靠近。", "ice guards speak only the source line")

	await _fixture("library-seal", Vector2i(6, 27), 31)
	await _press(KEY_UP)
	var prison_ready := await _wait_story()
	_check(prison_ready and _main.cutscene_lines.size() == 2, "water prison flank starts exact two-line exchange")
	if prison_ready:
		await _press(KEY_ENTER)
		await _press(KEY_ENTER)
		if await _wait_battle():
			await _finish_test_battle(160, 800, {"bone-key": 1, "golden-potion": 1})
			_check(_main.overlay_kind != "cutscene" and GameState.flags.get("sigilIce", false),
				"prison victory applies progression with no premature rescue reminder")
		else:
			_check(false, "ice apostle dialogue advances to fight")

	await _fixture("library-seal", Vector2i(6, 26), 31, {"iceApostleDefeated": true, "original-event-36": true})
	_check(GameState.flags.get("sigilIce", false) and GameState.equipment_bag.get("armor-helen-aurora", 0) == 0,
		"a legacy ice victory without its sigil completes progression without bonus armor")
	var ice_saved_gold: int = GameState.gold
	var ice_saved_inventory := GameState.inventory.duplicate()
	_main._continue_game()
	_check(await _until(func(): return _main.world._can_accept_world_input())
		and GameState.flags.get("sigilIce", false) and GameState.gold == ice_saved_gold
		and GameState.inventory == ice_saved_inventory and GameState.equipment_bag.get("armor-helen-aurora", 0) == 0,
		"another Continue does not recreate any ice reward")

	await _fixture("library-seal", Vector2i(12, 27), 31, {"original-event-36": true})
	await _press(KEY_RIGHT)
	_check(_main.world._hud.is_message_open() and
		_main.world._hud.dialogue.body.text == "我们应该把芭芭拉救出去。" and
		_main.world._hud.dialogue.portrait.texture != null,
		"prison reminder is only on the original guarded exit, with Kong's portrait")

	await _fixture("library-seal", Vector2i(12, 27), 31,
		{"original-event-36": true, "original-event-37": true})
	await _press(KEY_RIGHT)
	await _settle()
	_check(not _main.world._hud.is_message_open() and _main.world.player_tile == Vector2i(13, 27),
		"the prison exit warning stops after the original rescue flag")

	await _fixture("orig-38", Vector2i(8, 28), 38)
	await _press(KEY_RIGHT)
	await _settle()
	_check(GameState.current_original_scene == 38 and _main.world.player_tile == Vector2i(9, 28)
		and not GameState.flags.get("original-event-56", false), "the tower floor cannot enter the post-rescue hut")

	await _fixture("orig-38", Vector2i(10, 5), 38)
	await _press(KEY_UP)
	var original_gold: int = GameState.gold
	var fire_ready := await _wait_story()
	_check(fire_ready and _main.cutscene_lines.map(func(line): return line.text) == FIRE_INTRO,
		"tower east flank uses four original lines, no early Simpe or Barbara")
	if fire_ready:
		_check(_main._story_dialogue.portrait.texture == null, "fire demon lacks an invented original portrait")
		await _shot("tower-intro")
		for i in range(FIRE_INTRO.size()):
			await _press(KEY_ENTER)
		if await _wait_battle() and await _retry_interrupted_fire_victory():
			await _finish_test_battle(400, 2000, {"candle-flame": 1, "golden-potion": 1})
			_check(_main.overlay_kind == "cutscene" and _main.cutscene_lines.size() == 7
				and _main.cutscene_lines[4].speaker == "辛普" and _main.cutscene_lines[4].text == "．．．",
				"victory restores Simpe's second pause before agreeing to leave")
			var actors: Node2D = _main._cutscene_stage_actors
			var simpe: Node2D = _main._cutscene_actor_holders.get("simpe")
			var beam: Node2D = _main._cutscene_stage_world.get_node_or_null("StageReveal")
			_check(beam != null and beam.get_index() > actors.get_index() and beam.get_child_count() == 4 and not simpe.visible,
				"the four original streaks precede the actor reveal")
			var visibility: Array[bool] = [simpe.visible]
			simpe.visibility_changed.connect(func(): visibility.append(simpe.visible))
			await _shot("tower-light")
			_check(await _until(func(): return _main.cutscene_index == 1) and simpe.visible
				and visibility == [false, true, false, true, false, true],
				"Simpe blinks in source order and stays visible on the first original rescue line")
			await _press(KEY_ENTER)
			await _shot("tower-rescue")
			for i in range(5):
				await _press(KEY_ENTER)
			_check(await _until(func(): return GameState.current_original_scene == 105) and GameState.party_heroes() == ["kong", "helen"]
				and GameState.active_party == ["kong", "helen"] and not GameState.flags.has("joined-simpe"),
				"finish rescue before moving to the original restored-hut scene")
			_check(GameState.load_game() and GameState.current_original_scene == 105 and GameState.flags.get("sigilFire", false)
				and GameState.flags.get("original-event-55", false) and not GameState.party.has("simpe")
				and not GameState.has_service_skill("kong", "iron-wall"),
				"arrival persists the aftermath and its sigil together")
			_check(GameState.gold == original_gold + 2000
				and GameState.item_count("candle-flame") == 1 and GameState.item_count("golden-potion") == 1
				and GameState.equipment_bag.get("weapon-simpe-lion", 0) == 0,
				"fire retry and saved aftermath together apply only one original victory reward")
		else:
			_check(false, "fire apostle dialogue advances to fight")

	await _fixture("orig-55", Vector2i(12, 17), 55)
	await _press(KEY_UP)
	if await _wait_story():
		_check(await _until(func(): return _main.cutscene_index == 2), "tomb approach auto-advances two motion stages")
		var kong: Node2D = _main._cutscene_actor_holders.get("kong")
		_check(kong != null and kong.position.is_equal_approx(Vector2(12.5, 11.5) * 64.0),
			"Kong finishes the original five-tile northward approach")
		await _shot("tomb-approach")
	else:
		_check(false, "tomb south approach triggers the original scene")

	if _errors == 0:
		print("STORY_SOURCE_OK")
	get_tree().quit(0 if _errors == 0 else 1)


func _fixture(room: String, tile: Vector2i, scene: int, flags: Dictionary = {}) -> void:
	if is_instance_valid(_main):
		_main.queue_free()
		await get_tree().process_frame
	GameState.new_game()
	GameState.flags.merge(flags, true)
	GameState.enter_room(room, tile, false, scene)
	_main = MAIN.instantiate()
	add_child(_main)
	await get_tree().process_frame
	_main._start_world()
	await get_tree().process_frame
	_main.world.debug_suppress_wandering = true
	_main.world._spawn_roam_monsters()
	_check(await _until(func(): return _main.world._can_accept_world_input()), "fixture is ready: " + room)
	_check(_main.world.player_tile == tile, "fixture uses source coordinate: " + room)


func _retry_interrupted_fire_victory() -> bool:
	var gold_before: int = GameState.gold
	var inventory_before := GameState.inventory.duplicate()
	await _finish_test_battle(400, 2000, {"candle-flame": 1, "golden-potion": 1})
	_check(_main.overlay_kind == "cutscene" and GameState.flags.get("fireApostleDefeated", false),
		"first fire victory begins its aftermath")
	_main.queue_free()
	await get_tree().process_frame
	_main = MAIN.instantiate()
	add_child(_main)
	await get_tree().process_frame
	_main._continue_game()
	_check(await _until(func(): return _main.world != null and _main.world._can_accept_world_input())
		and not GameState.flags.get("fireApostleDefeated", false) and not GameState.flags.get("sigilFire", false)
		and GameState.gold == gold_before and GameState.inventory == inventory_before,
		"closing mid-aftermath reloads the pre-fight checkpoint without a consumed encounter or extra loot")
	await _press(KEY_DOWN)
	await _settle()
	await _press(KEY_UP)
	if not await _wait_story():
		return false
	for i in range(FIRE_INTRO.size()):
		await _press(KEY_ENTER)
	return await _wait_battle()


func _finish_test_battle(xp: int, gold: int, guaranteed_items: Dictionary = {}) -> void:
	if not is_instance_valid(_main.battle_scene):
		_check(false, "reward fixture failed to open battle")
		return
	var battle: Node = _main.battle_scene
	var gold_before: int = GameState.gold
	var kong_before: Dictionary = GameState.party["kong"].duplicate()
	var level_before := int(kong_before.level)
	var xp_before := int(kong_before.xp)
	var threshold := GameState.xp_for_next_level(level_before, "kong")
	var earned_xp := xp_before + xp if level_before < 25 else xp_before
	var original_level_up := level_before < 25 and earned_xp >= threshold
	var expected_xp := earned_xp % threshold if original_level_up else earned_xp
	var inventory_before := GameState.inventory.duplicate()
	var encounter_id: String = battle.encounter_id
	for enemy in battle.enemies:
		enemy["hp"] = 0
	# Skip the fight itself, not the real completion, result and aftermath.
	battle._complete_victory()
	if not await _until(func(): return battle._result_waiting):
		_check(false, "expected victory screen: " + encounter_id)
		return
	var rewards: Dictionary = battle.result_data["rewards"]
	_check(rewards["xp"] == xp and rewards["gold"] == gold, "exact battle reward: " + encounter_id)
	for item in guaranteed_items:
		_check(rewards["items"].get(item, 0) == guaranteed_items[item], "guaranteed drop: " + item)
	for item in rewards["items"]:
		inventory_before[item] = inventory_before.get(item, 0) + rewards["items"][item]
	battle._dismiss_result()
	var kong: Dictionary = GameState.party["kong"]
	_check(GameState.gold == gold_before + gold and int(kong.xp) == expected_xp
		and int(kong.level) == level_before + int(original_level_up)
		and GameState.inventory == inventory_before, "only the displayed victory reward applied: " + encounter_id)


func _press(code: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	await get_tree().process_frame


func _settle() -> void:
	await get_tree().create_timer(0.40).timeout


func _wait_story() -> bool:
	return await _until(func(): return _main.overlay_kind == "cutscene")


func _wait_battle() -> bool:
	return await _until(func(): return is_instance_valid(_main.battle_scene))


func _until(condition: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 3500
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().process_frame
	return false


func _check(ok: bool, assertion: String) -> void:
	if not ok:
		_errors += 1
		push_error("STORY_SOURCE_FAIL " + assertion)



func _shot(name: String) -> void:
	var directory := OS.get_environment("DC_STORY_SHOTS")
	if directory.is_empty() or DisplayServer.get_name() == "headless":
		return
	await _settle()
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	_check(image.save_png(directory.path_join(name + ".png")) == OK, "save screenshot: " + name)
