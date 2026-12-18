extends Node

const SHOP_OVERLAY = preload("res://scripts/exploration/shop_overlay.gd")
const PRAYER_OVERLAY = preload("res://scripts/exploration/prayer_overlay.gd")
const BATTLE_RULES = preload("res://scripts/battle/battle_rules.gd")

var _failures: Array[String] = []


func _ready() -> void:
	GameState.new_game()
	_check(DataDB.rooms_walk.size() == 67, "expected 67 walkable rooms")
	_check(DataDB.characters.size() == 6, "expected 6 characters")
	_check(DataDB.enemies.size() >= 19, "expected at least 19 enemies")
	_check(DataDB.encounters.size() >= 36, "expected at least 36 encounters")
	_check_xp_curve()
	_check_original_services()
	_check_shop_prices()
	_check_art_manifest()
	_check_boss_routing()
	_check_battle_stages()
	_check_new_ux_and_original_fidelity()
	_check_cutscene_actor_positions()
	_check_restored_enemy_skills()
	_check_exit_tiles()
	_check_chapter_progress()

	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	_check(main.active_overlay != null, "title screen did not appear")
	await _check_title_settings(main)

	GameState.save_game()
	main._request_new_game()
	await get_tree().process_frame
	_check(main._modal_overlay != null, "new game confirm modal did not open when save exists")
	main._close_modal()
	await get_tree().process_frame
	_check(main._modal_overlay == null, "new game confirm modal did not close")
	_check(main.active_overlay != null, "cancelling new game confirm caused a black screen")

	main._show_guide()
	await get_tree().process_frame
	_check(main._modal_overlay != null, "guide modal did not open")
	main._handle_back_request()
	await get_tree().process_frame
	_check(main._modal_overlay == null and main.active_overlay != null, "closing guide via back request did not keep title screen")
	main._handle_back_request()
	await get_tree().process_frame
	_check(main.active_overlay != null, "back request on title screen caused a black screen")
	GameState.clear_save()

	main._begin_new_game()
	await get_tree().process_frame
	_check(main.intro_index == 0, "new game did not begin at the first intro slide")
	_check(is_equal_approx(AudioManager.get_music_volume(), 0.23), "new game reset the device volume")
	for _index in range(4):
		main._next_intro_slide()
	await get_tree().create_timer(0.8).timeout
	_check(main.world != null, "exploration scene did not start after the intro")
	_check(main.world.current_room_id == "gate-approach", "world did not open at gate-approach")

	if main.world != null:
		var world: Node = main.world
		if world._paused and not main.cutscene_lines.is_empty():
			main._finish_cutscene()
			await get_tree().process_frame
		var ready_waited := 0.0
		while not world._can_accept_world_input() and ready_waited < 2.0:
			await get_tree().create_timer(0.05).timeout
			ready_waited += 0.05
		var origin: Vector2i = world.player_tile
		var direction := ""
		var delta := Vector2i.ZERO
		for candidate in [
			["up", Vector2i.UP],
			["down", Vector2i.DOWN],
			["left", Vector2i.LEFT],
			["right", Vector2i.RIGHT],
		]:
			if world._is_tile_walkable_in(world.room, origin + candidate[1]):
				direction = candidate[0]
				delta = candidate[1]
				break
		_check(not direction.is_empty(), "no walkable tile beside the spawn")
		if not direction.is_empty():
			var target: Vector2i = origin + delta
			var target_walkable: bool = world._is_tile_walkable_in(world.room, target)
			world._try_step(direction)
			print("MOVE_START target=%s walkable=%s moving=%s tween=%s paused=%s" % [
				str(target),
				str(target_walkable),
				str(world._moving),
				str(world._step_tween != null and world._step_tween.is_valid()),
				str(world._paused),
			])
			await get_tree().create_timer(0.24).timeout
			print("MOVE_DEBUG direction=%s origin=%s expected=%s actual=%s moving=%s transition=%s" % [
				direction,
				str(origin),
				str(origin + delta),
				str(world.player_tile),
				str(world._moving),
				str(world._transitioning),
			])
			_check(world.player_tile == origin + delta, "grid movement was not exactly one tile")

		world._open_menu()
		await get_tree().process_frame
		var menu: Node = world._active_overlay
		_check(menu != null, "party menu did not open")
		if menu != null:
			menu._select_layer("system")
			await get_tree().process_frame
			_check(_has_button_text(menu, "退出游戏"), "system menu is missing the quit button")
			var audio := menu.find_children("*", "HSlider", true, false)
			_check(audio.size() == 2 and audio[0].value == 23 and audio[1].value == 0,
				"system menu and title audio controls disagree")
			if audio.size() == 2:
				audio[1].value = 81
				_check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX")), "could not unmute in game")
			world._close_overlay()
			await get_tree().process_frame
			_check(world._active_overlay == null, "closing the party menu left an active overlay")

	GameState.save_game()
	_check(GameState.has_save(), "save file was not written")
	GameState.clear_save()
	_check(not GameState.has_save(), "save file was not removed")

	if main.world != null:
		GameState.add_experience(400)
		main._start_battle("gate-patrol", {
			"pacing": 0.02,
			"auto_battle": true,
			"apply_rewards": true,
		})
		await get_tree().process_frame
		var battle: Node = main.battle_scene
		_check(battle != null, "battle scene did not open through main")
		if battle != null:
			await get_tree().process_frame
			var ally_ok: bool = not battle.allies.is_empty() and battle.allies[0].get("view") != null
			var enemy_ok: bool = not battle.enemies.is_empty() and battle.enemies[0].get("view") != null
			if ally_ok:
				_check(bool(battle.allies[0].view._has_frames), "hero battle sheet did not load")
			if enemy_ok:
				_check(bool(battle.enemies[0].view._has_art), "enemy illustration did not load")
				var first_enemy_frames: Dictionary = DataDB.enemy_battle_frames(
					str(battle.enemies[0].get("id", ""))
				)
				if not first_enemy_frames.is_empty():
					_check(
						bool(battle.enemies[0].view._has_frames),
						"enemy battle animation manifest did not load"
					)
			_check(bool(battle.auto_battle), "auto battle did not start enabled")
			var gold_before: int = GameState.gold
			var xp_before := int(GameState.party["kong"].get("xp", 0))
			var waited := 0.0
			while main.battle_scene != null and waited < 12.0:
				await get_tree().create_timer(0.1).timeout
				waited += 0.1
			_check(main.battle_scene == null, "battle did not finish and return control")
			_check(GameState.gold > gold_before, "victory rewards did not apply gold")
			var kong: Dictionary = GameState.party["kong"]
			_check(
				int(kong.get("xp", 0)) > xp_before or int(kong.get("level", 1)) > 4,
				"victory rewards did not apply experience"
			)
			await get_tree().create_timer(0.3).timeout
			_check(main.world != null, "exploration did not resume after battle")
			_check(not main.world._paused, "exploration stayed paused after battle")

	if _failures.is_empty():
		GameState.clear_save()
		print("INTEGRATION_OK party=%d rooms=%d enemies=%d auto=%s" % [
			GameState.party.size(),
			GameState.visited.size(),
			DataDB.enemies.size(),
			str(GameState.settings.get("auto_battle", false)),
		])
		get_tree().quit(0)
	else:
		GameState.clear_save()
		for failure in _failures:
			push_error("INTEGRATION_FAIL: " + failure)
		get_tree().quit(1)


func _check_xp_curve() -> void:
	_check(GameState.MAX_LEVEL == 25, "max level must match the original cap of 25")
	var prev := 0
	for lvl in range(1, GameState.MAX_LEVEL):
		var req := GameState.xp_for_next_level(lvl)
		_check(req >= prev, "xp_for_next_level must not decrease at level %d" % lvl)
		prev = req
	_check(GameState.xp_for_next_level(1) == 55, "level 1 xp curve mismatch")
	_check(GameState.xp_for_next_level(25) == 5800, "max level xp plateau mismatch")
	_check(GameState.xp_for_next_level(50) < 100000, "level 50 xp requirement too high")
	_check(GameState.xp_for_next_level(98) < 500000, "level 98 xp requirement too high")


func _check_art_manifest() -> void:
	for character_id in DataDB.character_order:
		var frames: Dictionary = DataDB.character_battle_frames(str(character_id))
		var sheet := str(frames.get("sheet", ""))
		var portrait := "res://assets/characters/%s/portrait.png" % str(character_id)
		_check(not frames.is_empty(), "missing battle manifest for " + str(character_id))
		_check(ResourceLoader.exists(sheet), "missing battle sheet for " + str(character_id))
		_check(ResourceLoader.exists(portrait), "missing portrait for " + str(character_id))
	for enemy_id in DataDB.enemies.keys():
		var art_path: String = DataDB.enemy_art(str(enemy_id))
		_check(ResourceLoader.exists(art_path), "missing enemy art for " + str(enemy_id))
		var enemy_frames: Dictionary = DataDB.enemy_battle_frames(str(enemy_id))
		if not enemy_frames.is_empty():
			var sheet := str(enemy_frames.get("sheet", ""))
			_check(
				ResourceLoader.exists(sheet),
				"missing enemy animation sheet for " + str(enemy_id)
			)
			_check(
				int(enemy_frames.get("frame_width", 0)) > 0
				and int(enemy_frames.get("frame_height", 0)) > 0,
				"invalid enemy animation frame size for " + str(enemy_id)
			)
			if sheet.ends_with(".webp"):
				var atlas := load(art_path) as AtlasTexture
				_check(atlas != null and atlas.atlas == load(sheet)
						and atlas.region == Rect2(0, 0, enemy_frames.frame_width, enemy_frames.frame_height),
						"enemy portrait must share its idle frame: " + str(enemy_id))
			var idle_frames: Array = enemy_frames.get("idle", [])
			var attack_frames: Array = enemy_frames.get("attack", [])
			_check(
				idle_frames.size() >= 2,
				"enemy animation needs at least two idle frames for " + str(enemy_id)
			)
			_check(
				attack_frames.size() >= 2,
				"enemy animation needs at least two attack frames for " + str(enemy_id)
			)
	for area_id in DataDB.areas.keys():
		var fallback := DataDB.battle_background(str(area_id))
		_check(ResourceLoader.exists(fallback), "missing battle background for " + str(area_id))
		var rooms := DataDB.rooms_walk.values().filter(func(room): return room.area == area_id)
		if rooms.is_empty():
			_check(fallback == DataDB.battle_map_background(101), "missing generic battle fallback")
		else:
			_check(rooms.any(func(room): return room.background == fallback), "wrong regional fallback: " + str(area_id))
	_check(
		ResourceLoader.exists("res://assets/ui/key-art.webp"),
		"missing title key art"
	)


func _check_battle_stages() -> void:
	for room_id in DataDB.rooms_walk:
		var room: Dictionary = DataDB.rooms_walk[room_id]
		for source in room.source_scenes:
			_check(DataDB.room_for_original_scene(int(source)) == room_id, "ambiguous scene: " + str(source))
		var texture := DataDB.scene_art(room.background)
		_check(texture == DataDB.scene_art(room.background), "room lost on cache hit")
		_check(DataDB._art_bytes <= DataDB.ART_BUDGET, "scene textures exceeded cache budget")
		_check(texture != null and texture.get_size() == Vector2(room.width, room.height) * room.tile_size,
			"room texture does not match collision grid: " + str(room_id))
		var scene := int(room.primary_scene)
		for encounter_id in room.get("encounters", []):
			var expected := DataDB.scene_battle_map_id(scene, false)
			var actual := DataDB.battle_stage(encounter_id, room.area, {"room_id": room_id})
			_check(expected > 0 and actual.path == DataDB.battle_map_background(expected), "wrong patrol backdrop: " + str(encounter_id))
	_check(DataDB._recent_art.size() < DataDB.rooms_walk.size(), "scene cache never evicted")
	DataDB.notification(NOTIFICATION_OS_MEMORY_WARNING)
	_check(DataDB._recent_art.is_empty() and DataDB._art_bytes == 0, "scene cache ignored memory warning")
	for entry in [["event-maid-alice", "catacomb-vault", 104], ["library-void", "library-observatory", 106]]:
		var stage := DataDB.battle_stage(entry[0], "gate", {"room_id": entry[1], "boss": true})
		_check(stage.path == DataDB.battle_map_background(entry[2]), "unmatched formation lost room backdrop: " + str(entry[0]))
	_check(DataDB.scene_battle_map_id(92, false) == 105, "maze patrol must not use Dracula's throne")
	_check(DataDB.scene_battle_map_id(92, true) == 109, "throne battle lost scripted backdrop")
	for encounter_id in ["boss-dracula-twin", "boss-dracula-ultimate"]:
		_check(DataDB.encounter_battle_map_id(encounter_id, "orig-66", 92) == 109, "wrong final backdrop: " + encounter_id)
	_check(DataDB.battle_map_background(109) == DataDB.rooms_walk["orig-66"].background, "throne must use the hall's own art")


func _check_shop_prices() -> void:
	var shop = SHOP_OVERLAY.new()
	add_child(shop)
	var expected := {
		39: {41:411600, 52:357000, 84:567000, 80:420000, 81:462000, 89:336000, 88:525000, 14:231000, 15:231000},
		51: {151:750000, 152:720000, 83:840000, 153:525000, 154:510000, 82:504000, 150:900000, 17:540000},
	}
	for scene in expected:
		var room := "orig-%d" % scene
		var ref := "scene-%d-main" % scene
		shop.open_shop(room, "all", "", ref)
		var stock := DataDB.shop_stock_for_room(room, scene, ref)
		_check(stock.resolved_stock_count == expected[scene].size(), "incorrect stock: " + ref)
		var expected_numbers: Array = expected[scene].keys()
		expected_numbers.sort()
		var listed_numbers: Array = []
		for row in shop._stock_list.get_children():
			listed_numbers.append(DataDB.catalog_item_number(str(row.get_meta("item_id", ""))))
		_check(listed_numbers == expected_numbers, "merchant list must sort mixed stock by catalog number")
		for original_id in expected[scene]:
			var target := DataDB.original_item_target(original_id)
			var id: String = target.target_id
			var price: int = expected[scene][original_id]
			var bag := GameState.equipment_bag if target.kind == "equipment" else GameState.inventory
			var before := int(bag.get(id, 0))
			_check(shop._stock_list.find_children("*", "Label", true, false).any(
				func(l): return l.text == "%d G" % price), "incorrect displayed price: " + id)
			GameState.gold = price - 1
			shop._buy(target.kind, id)
			_check(GameState.gold == price - 1 and int(bag.get(id, 0)) == before, "underfunded sale: " + id)
			GameState.gold = price
			shop._buy(target.kind, id)
			_check(GameState.gold == 0 and int(bag.get(id, 0)) == before + 1, "wrong purchase price: " + id)
	_check(shop._sell_price(DataDB.equipment["orig-item-82"]) == 10080, "resale must use 60% of the base price without the buy multiplier")
	shop.queue_free()
	GameState.new_game()


func _check_original_services() -> void:
	_check(not DataDB.original_services.is_empty(), "original service data did not load")
	var shops: Dictionary = DataDB.original_services.get("shops", {})
	_check(shops.size() == 12, "expected 12 original shop stock groups")
	var prayers: Dictionary = DataDB.original_services.get("prayers", {})
	_check(prayers.size() == 7, "expected 7 original prayer definitions")

	var orig_50_stock := DataDB.shop_stock_for_room("orig-50", 50, "scene-50-potions")
	var orig_50_items: Array = orig_50_stock.get("items", [])
	_check("potion" in orig_50_items, "orig-50 does not expose the mapped potion")
	_check("ether" in orig_50_items, "orig-50 does not expose the mapped ether")
	_check(
		DataDB.shop_price_for_room("orig-50", "item", "potion", 50, "scene-50-potions") == 40,
		"orig-50 potion price is not the original 40 G"
	)
	_check(
		DataDB.shop_price_for_room("orig-50", "item", "ether", 50, "scene-50-potions") == 75,
		"orig-50 ether price is not the original 75 G"
	)
	# Original equipment ids are derived from game_data (originalItemId), so the
	# hut gear shop must show its own stock instead of the global relic fallback.
	var orig_50_equipment: Array = DataDB.shop_stock_for_room("orig-50", 50, "scene-50-gear").get("equipment", [])
	_check(
		"weapon-simpe-axe" in orig_50_equipment,
		"orig-50 did not derive original equipment 43 (weapon-simpe-axe)"
	)
	_check(
		DataDB.shop_price_for_room("orig-50", "equipment", "weapon-simpe-axe", 50, "scene-50-gear") == 1080,
		"orig-50 derived equipment price is not the original 1080 G"
	)
	_check(
		DataDB.shop_stock_for_room("library-atrium").is_empty(),
		"library-atrium should not expose a global shop fallback"
	)
	var gallery_services := DataDB.service_room("gallery-sanctum")
	_check(not gallery_services.is_empty(), "scene 26 is missing its gallery service mapping")
	var gallery_shop_found := false
	var gallery_interactables: Array = DataDB.room("gallery-sanctum").get("interactables", [])
	for raw_interactable in gallery_interactables:
		if raw_interactable is Dictionary:
			var interactable: Dictionary = raw_interactable
			if interactable.get("type") == "npc" and interactable.get("service") == "shop":
				gallery_shop_found = true
	_check(gallery_shop_found, "gallery-sanctum has no shop interactable")
	_check(
		DataDB.prayers_for_room("orig-51").size() == 6,
		"orig-51 prayer definitions did not load"
	)
	for heal_room_id in ["library-seal", "orig-32", "orig-53"]:
		var has_heal_npc := false
		for raw_item in DataDB.room(heal_room_id).get("interactables", []):
			if raw_item is Dictionary and raw_item.get("type") == "npc" and raw_item.get("service") == "heal-save":
				for option in DataDB.original_npc(raw_item["id"]).get("options", []):
					if option.get("action") == "heal":
						var cost := int(option.get("cost", 0))
						has_heal_npc = cost > 0
						_check(option.get("label") == "回复 · %d G" % cost, heal_room_id + " must show the healing price")
		_check(has_heal_npc, heal_room_id + " is missing paid heal_npc interactable")

	var shop = SHOP_OVERLAY.new()
	add_child(shop)
	shop.open_shop("orig-50", "all", "", "scene-50-potions")
	var gold_before: int = GameState.gold
	var potions_before := GameState.item_count("potion")
	shop.call("_buy_item", "potion")
	_check(
		GameState.gold == gold_before - 40,
		"orig-50 purchase did not use the original 40 G price"
	)
	_check(
		GameState.item_count("potion") == potions_before + 1,
		"orig-50 purchase did not add the potion"
	)
	var balance := GameState.gold
	var quantity := GameState.item_count("potion")
	shop._sell("item", "potion")
	_check(GameState.gold == balance and GameState.item_count("potion") == quantity, "stale sale in buy mode")
	shop._mode_button.pressed.emit()
	shop._buy("item", "potion")
	_check(GameState.gold == balance and GameState.item_count("potion") == quantity, "stale buy in sell mode")
	shop._sell("item", "potion")
	if quantity > 1:
		_check(shop._quantity_modal.visible and GameState.gold == balance and GameState.item_count("potion") == quantity, "a sale quote changed inventory before confirmation")
		shop._quantity_sell.pressed.emit()
	balance += 24 # Source red potion costs 40 G; 60% resale, not the buy multiplier.
	quantity -= 1
	_check(GameState.gold == balance and GameState.item_count("potion") == quantity, "valid sale rejected")
	shop.close_shop()
	shop._buy("item", "potion")
	shop._sell("item", "potion")
	_check(GameState.gold == balance and GameState.item_count("potion") == quantity, "stale callback after closing shop")
	shop.open_shop("library-atrium")
	gold_before = GameState.gold
	shop.call("_buy_item", "potion")
	_check(
		GameState.gold == gold_before,
		"room with no original shop charged the player"
	)
	shop.queue_free()

	var prayer = PRAYER_OVERLAY.new()
	add_child(prayer)
	prayer.open_prayer("orig-51")
	GameState.flags.erase("original-prayer-51-blessing-102")
	GameState.gold = 10000
	for price in [100, 1000, 10000]:
		_check(not prayer._perform_prayer("scene-51-lottery-%d" % price, [0]).ok and GameState.gold == 10000,
			"lottery bypassed the original counter's gate")
	GameState.gold = 500
	var blessing: Dictionary = prayer.call(
		"_perform_prayer",
		"scene-51-blessing-102"
	)
	_check(bool(blessing.get("ok", false)), "one-time blessing 102 did not execute")
	_check(GameState.gold == 600, "blessing 102 did not apply its 200 G reward")
	_check(prayer._balance.amount.text == "600 G", "prayer balance did not include the reward")
	_check(
		bool(GameState.flags.get("original-prayer-51-blessing-102", false)),
		"blessing 102 did not persist its one-time flag"
	)
	gold_before = GameState.gold
	var duplicate: Dictionary = prayer.call(
		"_perform_prayer",
		"scene-51-blessing-102"
	)
	_check(not bool(duplicate.get("ok", false)), "blessing 102 could be claimed twice")
	_check(GameState.gold == gold_before, "duplicate blessing still deducted gold")
	_check(prayer._feedback.text == duplicate.message and not duplicate.message.contains("获得"),
		"stale prayer action left a success message")

	GameState.gold = 600
	var third_early: Dictionary = prayer.call("_perform_prayer", "scene-51-blessing-104")
	_check(not bool(third_early.get("ok", false)) and GameState.gold == 600,
		"third blessing ran before its predecessor")
	_check(bool(prayer.call("_perform_prayer", "scene-51-blessing-103").get("ok", false)),
		"second original blessing did not run")
	var before_third := GameState.gold
	var ruby := str(DataDB.original_item_target(35).get("target_id", ""))
	var fruit := str(DataDB.original_item_target(14).get("target_id", ""))
	var ruby_count := GameState.item_count(ruby)
	var fruit_count := GameState.item_count(fruit)
	_check(bool(prayer.call("_perform_prayer", "scene-51-blessing-104").get("ok", false))
		and GameState.gold == before_third + 1400
		and GameState.item_count(ruby) == ruby_count + 1 and GameState.item_count(fruit) == fruit_count + 1,
		"third ordinary blessing did not apply the source cost and rewards")
	_check(GameState.save_game() and GameState.load_game(), "could not reload the prayer save")
	_check(not bool(prayer.call("_perform_prayer", "scene-51-blessing-104").get("ok", false))
		and GameState.gold == before_third + 1400, "third blessing repeated after reloading")

	GameState.flags["original-event-114"] = true
	GameState.gold = 10000
	_check(not prayer._perform_prayer("scene-51-lottery-10000", [0]).ok, "114 unlocked the wrong counter")
	_check(prayer._perform_prayer("scene-51-lottery-1000", [4, 4, 14]).ok and GameState.gold == 9000
		and GameState.owns_equipment(DataDB.original_item_target(80).target_id), "advanced prayer did not grant its last prize")
	GameState.flags["original-event-113"] = true
	GameState.gold = 10000
	_check(not prayer._perform_prayer("scene-51-lottery-10000", [0]).ok, "defeating the guard bypassed 115")
	GameState.flags["original-event-115"] = true
	var pair_before := GameState.item_count(fruit)
	var pair: Dictionary = prayer._perform_prayer("scene-51-lottery-10000", [4, 4, 8])
	_check(pair.ok and GameState.gold == 0 and GameState.item_count(fruit) == pair_before + 1,
		"ultimate prayer did not grant its last prize")
	_check(pair.message == prayer._feedback.text and pair.message.begins_with("获得：")
		and pair.message.contains("力量果实 ×1") and pair.message.contains("智慧果实 ×1"),
		"ultimate prayer omitted an item from its two-fruit award")
	GameState.gold = 100
	var insufficient: Dictionary = prayer.call(
		"_perform_prayer",
		"scene-51-lottery-1000",
		[0]
	)
	_check(not bool(insufficient.get("ok", false)), "1000 G lottery accepted insufficient gold")
	_check(GameState.gold == 100, "insufficient lottery attempt deducted gold")
	_check(prayer._feedback.text == "金币不足，还需要 900 G。" and prayer._feedback.text == insufficient.message,
		"no-funds prayer did not replace the old award with its actual failure")

	GameState.gold = 500
	var fruit_before := GameState.item_count("life-fruit")
	var fruit_reward: Dictionary = prayer.call("_perform_prayer", "scene-51-lottery-100", [4, 4, 5])
	_check(bool(fruit_reward.get("ok", false)), "original item 12 could not be awarded")
	_check(GameState.gold == 400 and GameState.item_count("life-fruit") == fruit_before + 1,
		"life-fruit branch did not award the original item and debit exactly 100 G")
	_check(fruit_reward.message == "获得：生命果实 ×1。" and fruit_reward.message == prayer._feedback.text,
		"original-item-only award was not displayed")

	# Item 69 (originally unresolved) is now derived from equipment data, so the
	# matching lottery branch must actually pay out instead of being rejected.
	GameState.gold = 500
	var derived_reward: Dictionary = prayer.call(
		"_perform_prayer",
		"scene-51-lottery-100",
		[4, 4, 3]
	)
	_check(bool(derived_reward.get("ok", false)), "derived lottery item 69 was rejected")
	_check(GameState.gold == 900, "derived lottery branch paid out the wrong gold")
	_check(derived_reward.message == "获得：500 金币、白金铠甲 ×1。" and derived_reward.message == prayer._feedback.text,
		"gold and equipment award was not displayed at its gross value")

	prayer.open_prayer("orig-39")
	GameState.gold = 500
	var stone_oracle: Dictionary = prayer.call(
		"_perform_prayer",
		"scene-39-stone-oracle",
		[0]
	)
	_check(not bool(stone_oracle.get("ok", false)), "stone oracle ran without its item")
	_check(GameState.gold == 500, "unavailable stone oracle deducted gold")
	var stone: String = DataDB.original_item_target(18).target_id
	GameState.inventory[stone] = 1
	var cost := {"original_item_id": 18, "quantity": 1}
	_check(not prayer._prayer_availability({"consume_original_items": [cost, cost]}).ok,
		"split costs overdrew one stone")
	_check(not prayer._resolve_prayer_rewards([{"type": "item", "target_id": "potion", "quantity": -1}]).ok,
		"negative quantity turned into a reward")
	var oracle: Dictionary = prayers["scene-39-stone-oracle"]
	var valid_tree: Dictionary = oracle["tree"]
	var had_cost := oracle.has("cost")
	var old_cost: Variant = oracle.get("cost")
	oracle["cost"] = 40
	for malformed in [{"choices": []}, {"choices": [{"label": "broken"}]}, {"effects": []}]:
		oracle["tree"] = malformed
		var bad: Dictionary = prayer._perform_prayer("scene-39-stone-oracle", [0])
		_check(not bad.ok and GameState.gold == 500 and GameState.item_count(stone) == 1,
			"invalid prayer leaf charged money or consumed a stone")
	oracle["tree"] = valid_tree
	if had_cost:
		oracle["cost"] = old_cost
	else:
		oracle.erase("cost")
	var first: Dictionary = prayer._perform_prayer("scene-39-stone-oracle", [0])
	_check(first.ok and GameState.item_count(stone) == 0 and first.message == prayer._feedback.text,
		"stone debit or reward display failed")
	const ASURA_WEAPON := "weapon-asura-abyss"
	const ASURA_ARMOR := "armor-asura-demon"
	var bundles := []
	for bundle in valid_tree.choices:
		bundles.append(bundle.effects.map(func(effect): return int(effect.original_item_id)))
	_check(bundles == [[88, 80, 72], [88, 81, 71], [88, 41, 89], [88, 52, 89], [88, 83, 89, 84, 14, 15]],
		"stone oracle must preserve original bundles and add only the Asura bundle")
	var weapons := int(GameState.equipment_bag.get(ASURA_WEAPON, 0))
	var armors := int(GameState.equipment_bag.get(ASURA_ARMOR, 0))
	var power_fruits := GameState.item_count("power-fruit")
	var wisdom_fruits := GameState.item_count("wisdom-fruit")
	var gold := GameState.gold
	GameState.inventory[stone] = 1
	prayer.open_prayer("orig-39")
	var rng_seed := 0
	seed(rng_seed)
	while randi_range(0, 4) != 4:
		rng_seed += 1
		seed(rng_seed)
	seed(rng_seed)
	var clicked := false
	for button in prayer.find_children("*", "Button", true, false):
		if button.text == "祈愿" and not button.disabled:
			button.pressed.emit()
			clicked = true
			break
	_check(clicked and GameState.item_count(stone) == 0 and GameState.gold == gold
		and int(GameState.equipment_bag.get(ASURA_WEAPON, 0)) == weapons + 1
		and int(GameState.equipment_bag.get(ASURA_ARMOR, 0)) == armors + 1
		and GameState.item_count("power-fruit") == power_fruits + 1
		and GameState.item_count("wisdom-fruit") == wisdom_fruits + 1
		and prayer._feedback.text.contains("修罗战刀 ×1")
		and prayer._feedback.text.contains("修罗战甲 ×1")
		and prayer._feedback.text.contains("力量果实 ×1")
		and prayer._feedback.text.contains("智慧果实 ×1"),
		"choosing the stone prayer must grant and display the Asura gear and both fruits for one stone")
	var party_before := GameState.party.duplicate(true)
	var active_before := GameState.active_party.duplicate()
	GameState.recruit_hero("asura", -1, false)
	_check(GameState.equip_item("asura", ASURA_WEAPON).ok
		and GameState.party["asura"].equipment.weapon == ASURA_WEAPON
		and int(GameState.equipment_bag.get(ASURA_WEAPON, 0)) == weapons,
		"Asura can equip the weapon won from the prayer")
	_check(GameState.equip_item("asura", ASURA_ARMOR).ok
		and GameState.party["asura"].equipment.armor == ASURA_ARMOR
		and int(GameState.equipment_bag.get(ASURA_ARMOR, 0)) == armors,
		"Asura can equip the armor won from the prayer")
	GameState.party = party_before
	GameState.active_party = active_before
	prayer.close_prayer()
	var before_close := GameState.gold
	_check(not prayer._perform_prayer("scene-39-stone-oracle", [0]).ok and GameState.gold == before_close,
		"stale prayer callback")
	prayer.queue_free()


func _check_boss_routing() -> void:
	var expected := {
		"library-seal": "iceApostle",
		"orig-38": "fireApostle",
		"orig-55": "williamFallen",
		"orig-66": "dracula",
	}
	for room_id in expected:
		var event_data: Dictionary = DataDB.room(room_id).get("event", {})
		_check(
			str(event_data.get("id", "")) == str(expected[room_id]),
			"boss event %s is not on %s" % [expected[room_id], room_id]
		)
	for old_room in ["catacomb-sanctum", "clock-sanctum", "gallery-sanctum"]:
		_check(
			DataDB.room(old_room).get("event", {}).is_empty(),
			"old boss room %s still triggers an event" % old_room
		)
	_check(
		str(DataDB.room("throne-hall").get("event", {}).get("id", "")) == "demonCross",
		"throne-hall (map 4) should host the original S4 demonCross event"
	)
	for exit_data in DataDB.room("library-seal").get("exits", []):
		_check(str(exit_data.get("room", "")) != "throne-antechamber",
			"water dungeon still exposes an invented path to the final maze")
	var final_door_ok := false
	for exit_data in DataDB.room("orig-65").get("exits", []):
		if str(exit_data.get("room", "")) != "orig-66":
			continue
		var flags: Array = exit_data.get("requires", {}).get("flags", [])
		final_door_ok = "sigilDawn" in flags
	if not final_door_ok:
		_failures.append("orig-65 -> orig-66 is not gated by sigilDawn")
	var no_self_loop := true
	var exit_requires_victory := false
	for exit_data in DataDB.room("orig-66").get("exits", []):
		var target_room := str(exit_data.get("room", ""))
		if target_room == "orig-66":
			no_self_loop = false
		if target_room == "gate-approach":
			var flags: Array = exit_data.get("requires", {}).get("flags", [])
			exit_requires_victory = "draculaDefeated" in flags
	_check(no_self_loop, "orig-66 still contains a self-loop exit")
	_check(exit_requires_victory, "orig-66 exit is not gated by draculaDefeated")


func _check_new_ux_and_original_fidelity() -> void:
	# 1. Original William + Simpe + Barbara + Asura 4-part / 3-battle opening sequence + aftermath
	var cutscenes: Dictionary = DataDB.story.get("cutscenes", {})
	var intro_gate: Dictionary = cutscenes.get("intro-gate", {})
	var intro_asura: Dictionary = cutscenes.get("intro-asura-guide", {})
	var intro_split: Dictionary = cutscenes.get("intro-dracula-split", {})
	var aftermath_cutscene: Dictionary = cutscenes.get("intro-gate-aftermath", {})
	_check(str(intro_gate.get("next_battle", {}).get("encounter", "")) == "prologue-hall-mobs", "intro-gate should lead to prologue-hall-mobs")
	_check(str(intro_asura.get("next_battle", {}).get("encounter", "")) == "prologue-dracula-solo", "intro-asura-guide should lead to prologue-dracula-solo")
	_check(str(intro_split.get("next_battle", {}).get("encounter", "")) == "prologue-dracula-twin", "intro-dracula-split should lead to prologue-dracula-twin")
	_check(aftermath_cutscene.get("lines", []).size() >= 5, "intro-gate-aftermath missing Kong & Helen arrival lines")
	var speakers := {}
	for cs in [intro_gate, intro_asura, intro_split, aftermath_cutscene]:
		for line in cs.get("lines", []):
			if line is Dictionary:
				speakers[str(line.get("speaker", ""))] = true
	for req_speaker in ["威廉", "辛普", "芭芭拉", "阿修罗", "魔王德古拉", "箜", "海伦"]:
		_check(speakers.has(req_speaker), "opening flow missing speaker: " + req_speaker)

	# 2. Restored free healing/save fairy at gate-bailey, and NO boss/lock blocking gate-hall
	var bailey: Dictionary = DataDB.room("gate-bailey")
	var bailey_fairy := false
	for raw_item in bailey.get("interactables", []):
		if raw_item is Dictionary and raw_item.get("id") == "npc-s002-01":
			for option in DataDB.original_npc("npc-s002-01").get("options", []):
				if option.get("action") == "heal" and int(option.get("cost", -1)) == 0:
					bailey_fairy = true
					_check(option.get("label") == "回复", "Free healing should say just 回复")
	_check(bailey_fairy, "gate-bailey should have the original free healing/save fairy")
	_check(bailey.get("event", {}).is_empty(), "gate-bailey should NOT have a blocking boss event")
	for raw_exit in bailey.get("exits", []):
		if raw_exit is Dictionary and str(raw_exit.get("room", "")) == "gate-hall":
			_check(raw_exit.get("requires", {}).is_empty(), "gate-bailey -> gate-hall should NOT be locked")

	# 3. Original per-map monster alignment from scene-events.json
	var outer_encs: Array = DataDB.room("orig-5").get("encounters", [])
	_check("orig-map-5-a" in outer_encs, "orig-5 encounters not aligned with original map 5")
	var tower_encs: Array = DataDB.room("orig-32").get("encounters", [])
	_check("orig-map-32-a" in tower_encs, "orig-32 encounters not aligned with original fire tower")
	_check(DataDB.room("gate-approach").get("encounters", []).is_empty(), "gate-approach (map 1) should be a safe zone")
	_check(DataDB.room("gate-bailey").get("encounters", []).is_empty(), "gate-bailey (map 2) should be a safe zone")

	# 4. Out-of-battle consumable item usage
	GameState.new_game()
	GameState.party["kong"]["hp"] = 10
	var potions_before := GameState.item_count("potion")
	var use_res := GameState.use_item_on_hero("potion", "kong")
	_check(bool(use_res.get("ok", false)), "out-of-battle potion usage failed")
	_check(int(GameState.party["kong"]["hp"]) > 10, "potion did not restore Kong HP")
	_check(GameState.item_count("potion") == potions_before - 1, "potion count did not decrement")

	# 5. Original level-up full HP/MP restore
	GameState.party["kong"]["hp"] = 1
	GameState.party["kong"]["mp"] = 0
	var level_ups := GameState.add_experience(GameState.xp_for_next_level(int(GameState.party["kong"]["level"])))
	_check(not level_ups.is_empty(), "expected Kong to level up")
	var stats := GameState.effective_hero_stats("kong")
	_check(int(GameState.party["kong"]["hp"]) == int(stats["hp"]), "level up did not fully restore HP")
	_check(int(GameState.party["kong"]["mp"]) == int(stats["mp"]), "level up did not fully restore MP")

	# 6. Battle starts with AUTO OFF and cycles OFF -> 1x -> 2x -> OFF
	GameState.settings["auto_battle"] = true
	var battle_script: Script = load("res://scripts/battle/battle.gd")
	var test_battle: Node = battle_script.new()
	test_battle.setup("orig-hall1-a", {"pacing": 1.0})
	test_battle.call("_load_encounter")
	_check(not bool(test_battle.auto_battle) and int(test_battle.auto_speed_mode) == 0, "battle must default to AUTO OFF")
	test_battle.free()
	GameState.new_game()

	# 7. UX feedback: hit-shake amplitudes and the heal white-light overlay
	var constants: Dictionary = battle_script.get_script_constant_map()
	_check(is_equal_approx(float(constants.get("SHAKE_HIT", 0.0)), 2.0), "normal hit shake must be 2.0")
	_check(is_equal_approx(float(constants.get("SHAKE_CRITICAL", 0.0)), 14.25), "critical hit shake must be 14.25")
	var hud_script: Script = load("res://scripts/exploration/exploration_hud.gd")
	var test_hud: CanvasLayer = hud_script.new()
	add_child(test_hud)
	var heal_light := test_hud.find_child("HealLight", true, false) as TextureRect
	_check(heal_light != null, "exploration HUD must ship a HealLight overlay")
	if heal_light != null:
		_check(heal_light.visible, "HealLight must stay visible so its alpha fade still draws")
		_check(is_zero_approx(heal_light.modulate.a), "HealLight must start fully transparent")
		_check(heal_light.mouse_filter == Control.MOUSE_FILTER_IGNORE, "HealLight must not block input")
	test_hud.free()


func _check_cutscene_actor_positions() -> void:
	var cutscenes: Dictionary = DataDB.story.get("cutscenes", {})
	for cutscene_id in cutscenes.keys():
		var scene: Dictionary = cutscenes[cutscene_id]
		var default_stage: Dictionary = scene.get("stage", {}) if scene.get("stage") is Dictionary else {}
		var lines: Array = scene.get("lines", [])
		for line_index in lines.size():
			var line: Dictionary = lines[line_index]
			var stage: Dictionary = default_stage
			var line_stage: Variant = line.get("stage", {})
			if line_stage is Dictionary and not (line_stage as Dictionary).is_empty():
				stage = line_stage
			var room_id := str(stage.get("room", default_stage.get("room", "")))
			if room_id.is_empty():
				continue
			var room: Dictionary = DataDB.rooms_walk.get(room_id, {})
			_check(not room.is_empty(), "cutscene %s line %d uses unknown room %s" % [cutscene_id, line_index, room_id])
			if room.is_empty():
				continue
			var solid: Array = room.get("solid", [])
			var width := int(room.get("width", 0))
			var height := int(room.get("height", 0))
			var seen := {}
			for raw_actor in stage.get("actors", []):
				if not (raw_actor is Dictionary):
					continue
				var actor: Dictionary = raw_actor
				var tile: Array = actor.get("tile", [])
				if tile.size() < 2:
					_check(false, "cutscene %s line %d actor %s has no tile" % [cutscene_id, line_index, str(actor.get("id", ""))])
					continue
				var x := int(tile[0])
				var y := int(tile[1])
				var walkable := x >= 0 and y >= 0 and x < width and y < height and str(solid[y])[x] != "1"
				_check(
					walkable,
					"cutscene %s line %d actor %s stands on a wall in %s" % [cutscene_id, line_index, str(actor.get("id", "")), room_id]
				)
				var key := "%d,%d" % [x, y]
				_check(
					not seen.has(key),
					"cutscene %s line %d has overlapping actors at %s in %s" % [cutscene_id, line_index, key, room_id]
				)
				seen[key] = true
			for raw_clone_tile in line.get("fxTiles", []):
				if not (raw_clone_tile is Array) or (raw_clone_tile as Array).size() < 2:
					_check(false, "cutscene %s line %d has a malformed fxTiles entry" % [cutscene_id, line_index])
					continue
				var cx := int(raw_clone_tile[0])
				var cy := int(raw_clone_tile[1])
				var clone_walkable := cx >= 0 and cy >= 0 and cx < width and cy < height and str(solid[cy])[cx] != "1"
				_check(
					clone_walkable,
					"cutscene %s line %d split clone stands on a wall in %s" % [cutscene_id, line_index, room_id]
				)
				_check(
					not seen.has("%d,%d" % [cx, cy]),
					"cutscene %s line %d split clone overlaps an actor in %s" % [cutscene_id, line_index, room_id]
				)


func _check_restored_enemy_skills() -> void:
	var split_a: Dictionary = DataDB.enemies.get("prologue-dracula-a", {})
	var split_b: Dictionary = DataDB.enemies.get("prologue-dracula-b", {})
	var ai_a: Dictionary = split_a.get("ai", {})
	var ai_b: Dictionary = split_b.get("ai", {})
	_check(str(ai_a.get("sequence", [])) == "[\"狂雷\"]", "split Dracula A lost its original skill sequence")
	_check(str(ai_b.get("sequence", [])) == "[\"地狱震魂歌\"]", "split Dracula B lost its original skill sequence")
	var magic_move: Dictionary = (split_b.get("moves", []) as Array)[0]
	_check(str(magic_move.get("kind", "")) == "magic" and float(magic_move.get("power", 0.0)) >= 1.5, "hellsong no longer uses original magic power")
	var hit: Dictionary = BATTLE_RULES.calculate_skill_damage(
		{"mag": int(split_b.get("mag", 0)), "luck": int(split_b.get("luck", 0))},
		{"mdef": 174, "hp": 207},
		float(magic_move.get("power", 1.0)),
		true
	)
	_check(int(hit.get("amount", 0)) >= 207, "scripted split Dracula can no longer one-shot a Lv.20 hero")
	var final_ids: Array = DataDB.encounters.get("boss-dracula-twin", {}).get("enemies", [])
	_check(
		["dracula-fake", "boss-dracula"] == final_ids,
		"final Dracula battle must keep the original fake + real pair"
	)
	var chest: Dictionary = DataDB.enemies.get("orig-demon-chest", {})
	_check("逃跑" in str(chest.get("ai", {}).get("sequence", [])), "demon chest no longer flees like the original")
	_check(DataDB.equipment.size() == 57, "equipment table does not contain all 57 original pieces")
	var time_gate_room: Dictionary = DataDB.room("orig-74")
	var dread_points := 0
	var duel_points := 0
	var room_event: Dictionary = time_gate_room.get("event", {})
	if str(room_event.get("encounter", "")).begins_with("event-time-gate-"):
		duel_points += 1
	for raw_interactable in time_gate_room.get("interactables", []):
		if not (raw_interactable is Dictionary):
			continue
		var interactable: Dictionary = raw_interactable
		if str(interactable.get("encounter", "")) == "event-dread-lord":
			dread_points += 1
		if str(interactable.get("encounter", "")).begins_with("event-time-gate-"):
			duel_points += 1
	_check(dread_points == 5, "Dread Lord should retain all five original trigger records")
	_check(duel_points == 2, "time-gate guardians should be two separate battles")
	var post_lines: Array = (DataDB.story.get("cutscenes", {}).get("dracula-post", {}) as Dictionary).get("lines", [])
	var has_mirror_gates := false
	if post_lines.size() > 3 and post_lines[3] is Dictionary:
		has_mirror_gates = str((post_lines[3] as Dictionary).get("stage", {})).contains("mirror-gate")
	_check(has_mirror_gates, "mirror gates are not rendered after Dracula's defeat")


func _check_exit_tiles() -> void:
	var gears: Dictionary = DataDB.room("clock-gears")
	var east_exit: Dictionary = {}
	for raw_exit in gears.get("exits", []):
		if raw_exit is Dictionary and str((raw_exit as Dictionary).get("room", "")) == "orig-50":
			east_exit = raw_exit
			break
	var east_tile: Array = east_exit.get("tile", [])
	_check(east_tile.size() >= 2 and int(east_tile[0]) == 13 and int(east_tile[1]) == 27, "clock-gears east door should be on the room boundary")
	var east_spawn: Array = east_exit.get("spawn_tile", [])
	_check(
		east_spawn.size() >= 2 and absi(int(east_spawn[0]) - 13) + absi(int(east_spawn[1]) - 27) == 1,
		"clock-gears east door needs an inside tile next to it"
	)
	_check(_room_tile_walkable(gears, east_spawn), "clock-gears east door inside tile is inside a wall")
	# A wide doorway must fire on every walkable tile of its opening, and its
	# trigger list must contain the primary door tile.  gate-bailey's north
	# archway is the reported case: only the middle column used to switch rooms.
	if east_exit.has("tiles"):
		var east_keys: Array = []
		for raw_tile in east_exit.get("tiles", []):
			if raw_tile is Array and (raw_tile as Array).size() >= 2:
				east_keys.append("%d,%d" % [int(raw_tile[0]), int(raw_tile[1])])
		_check(
			east_keys.has("%d,%d" % [int(east_tile[0]), int(east_tile[1])]),
			"clock-gears east door trigger list omits its own door tile"
		)
	var bailey: Dictionary = DataDB.room("gate-bailey")
	for raw_exit in bailey.get("exits", []):
		if raw_exit is Dictionary and str((raw_exit as Dictionary).get("room", "")) == "gate-hall":
			var arch: Array = (raw_exit as Dictionary).get("tiles", [])
			_check(arch.size() == 4, "gate-bailey north archway must fire on all four tiles")
			for raw_tile in arch:
				_check(_room_tile_walkable(bailey, raw_tile), "gate-bailey archway trigger tile is inside a wall")
			break
	# The furnace seat must lead back to the bell tower on the way down and to
	# the library atrium through the upper archway; it must not shortcut to the
	# bridge and it must not reuse the bell tower's arrival tile.
	var sanctum: Dictionary = DataDB.room("clock-sanctum")
	var sanctum_targets: Dictionary = {}
	for raw_exit in sanctum.get("exits", []):
		if raw_exit is Dictionary:
			sanctum_targets[str((raw_exit as Dictionary).get("room", ""))] = raw_exit
	_check(sanctum_targets.has("library-atrium"), "clock-sanctum has no exit through the upper archway")
	_check(sanctum_targets.has("clock-bell"), "clock-sanctum has no exit back to the bell tower")
	_check(not sanctum_targets.has("clock-bridge"), "clock-sanctum still has an invented clock-bridge exit")
	var up_exit: Dictionary = sanctum_targets.get("library-atrium", {})
	var up_tile: Array = up_exit.get("tile", [])
	_check(
		up_tile.size() >= 2 and _room_tile_walkable(sanctum, up_tile),
		"clock-sanctum upper archway door tile is not walkable"
	)
	var down_exit: Dictionary = sanctum_targets.get("clock-bell", {})
	var down_spawn: Array = down_exit.get("spawn_tile", [])
	_check(
		down_spawn.size() >= 2 and int(down_spawn[0]) == 12 and int(down_spawn[1]) == 15,
		"clock-sanctum return door must be entered from the landing tile (12,15)"
	)
	# The upper-left archway in clock-bell is a visible door, so its trigger has
	# to sit on the walkable pocket tile, not in the wall above it.
	var bell: Dictionary = DataDB.room("clock-bell")
	var sanctum_exit: Dictionary = {}
	for raw_exit in bell.get("exits", []):
		if raw_exit is Dictionary and str((raw_exit as Dictionary).get("room", "")) == "clock-sanctum":
			sanctum_exit = raw_exit
			break
	var sanctum_tile: Array = sanctum_exit.get("tile", [])
	_check(
		sanctum_tile.size() >= 2 and int(sanctum_tile[0]) == 4 and int(sanctum_tile[1]) == 6,
		"clock-bell stair portal must use original scene 10 threshold (4,6)"
	)
	_check(_room_tile_walkable(bell, sanctum_tile), "clock-bell west door tile is inside a wall")

	for room_id in DataDB.rooms_walk.keys():
		var room_data: Dictionary = DataDB.rooms_walk[room_id]
		var owners: Dictionary = {}
		for raw_exit in room_data.get("exits", []):
			if not (raw_exit is Dictionary):
				continue
			var tiles: Array = []
			var main_tile: Array = raw_exit.get("tile", [])
			if main_tile.size() >= 2:
				tiles.append("%d,%d" % [int(main_tile[0]), int(main_tile[1])])
			for raw_tile in raw_exit.get("tiles", []):
				if raw_tile is Array and (raw_tile as Array).size() >= 2:
					tiles.append("%d,%d" % [int(raw_tile[0]), int(raw_tile[1])])
			for key in tiles:
				if not owners.has(key):
					owners[key] = []
				(owners[key] as Array).append(str(raw_exit.get("room", "")))
		for key in owners.keys():
			var destinations: Array = owners[key]
			var unique: Dictionary = {}
			for destination in destinations:
				unique[destination] = true
			_check(unique.size() <= 1, "%s has overlapping exits at %s: %s" % [room_id, key, str(destinations)])


func _check_title_settings(main: Node) -> void:
	var titles := ["开始游戏", "继续游戏", "操作说明", "系统设置", "退出游戏"]
	var actions: Array = main.active_overlay.find_children("*", "Button", true, false)
	_check(actions.size() == titles.size(), "title action count changed")
	if actions.size() != titles.size():
		return
	for i in titles.size():
		var button: Button = actions[i]
		_check(button.text == titles[i] and button.get_theme_font_size("font_size") == 20
			and button.size.y == actions[0].size.y, "inconsistent title action: " + button.text)
	for label in main.active_overlay.find_children("*", "Label", true, false):
		_check(not label.text.contains("公元1779"), "obsolete title tagline")

	var path := GameState.slot_path(GameState.current_slot)
	var save := FileAccess.get_file_as_string(path)
	actions[3].grab_focus()
	actions[3].pressed.emit()
	await get_tree().process_frame
	_check(main._modal_kind == "settings" and main.world == null, "title settings started gameplay")
	if main._modal_overlay == null:
		return
	var sliders: Array = main._modal_overlay.find_children("*", "HSlider", true, false)
	_check(sliders.size() == 2 and not _has_button_text(main._modal_overlay, "立即保存"), "unexpected title settings")
	if sliders.size() != 2:
		return
	var export_button := main._modal_overlay.find_child("TitleSaveExport", true, false) as Button
	_check(export_button != null and not export_button.disabled, "title settings cannot export an existing save")
	var disk_save: Dictionary = JSON.parse_string(save)
	var live_gold := GameState.gold
	GameState.gold = int(disk_save.gold) + 123
	var exported: Dictionary = JSON.parse_string(GameState.export_saved_game_json())
	_check(exported.gold == disk_save.gold and exported.updated_at == disk_save.updated_at,
		"title export used unsaved progress instead of the on-disk save")
	if export_button != null:
		export_button.pressed.emit()
		_check(main.world == null and main._modal_kind == "settings", "title export left settings")
		_check(not main.ui_layer.find_children("ToastCanvas", "Control", true, false).is_empty(),
			"title export did not show clipboard feedback")
		if DisplayServer.get_name() != "headless":
			_check(DisplayServer.clipboard_get() == JSON.stringify(exported), "title did not copy the saved JSON")
	_check(GameState.gold == int(disk_save.gold) + 123 and FileAccess.get_file_as_string(path) == save,
		"title export rewrote progress")
	GameState.gold = live_gold
	sliders[0].value = 23
	sliders[1].value = 0
	var preferences := ConfigFile.new()
	_check(preferences.load(AudioManager.AUDIO_PATH) == OK
		and is_equal_approx(preferences.get_value("volume", "music", -1.0), 0.23)
		and is_zero_approx(preferences.get_value("volume", "sfx", -1.0)), "device preferences not persisted")
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX")), "SFX did not mute")
	main._handle_back_request()
	await get_tree().process_frame
	_check(main._modal_overlay == null and actions[3].has_focus(), "settings back lost focus")
	_check(FileAccess.get_file_as_string(path) == save, "title settings rewrote the journey")
	_check(GameState.load_game() and is_equal_approx(AudioManager.get_music_volume(), 0.23),
		"continue replaced local volume with stale save data")
	_check(GameState.import_save_json(save).ok and is_zero_approx(AudioManager.get_sfx_volume()),
		"import replaced local mute setting")
	_check(GameState.settings.sfx == JSON.parse_string(save).settings.sfx,
		"local audio leaked into the imported save")
	_check_title_export_fallback()
	GameState.clear_save()
	main._show_title()
	await get_tree().process_frame
	actions = main.active_overlay.find_children("*", "Button", true, false)
	actions[3].pressed.emit()
	await get_tree().process_frame
	sliders = main._modal_overlay.find_children("*", "HSlider", true, false)
	export_button = main._modal_overlay.find_child("TitleSaveExport", true, false) as Button
	_check(export_button != null and export_button.disabled and GameState.export_saved_game_json().is_empty(),
		"title could export without an existing save")
	sliders[0].value = 33
	sliders[0].value = 23
	main._close_modal()
	_check(actions[1].disabled and not GameState.has_save(), "settings created a playable save")
	main._show_settings()
	_open_title_import(main)
	var editor := main._modal_overlay.find_child("SaveTransferText", true, false) as TextEdit
	editor.text = "{}"
	_press_transfer(main, "导入存档")
	_check(not GameState.has_save() and main._modal_kind == "import", "invalid title import saved")
	editor.text = save
	_press_transfer(main, "导入存档")
	await get_tree().process_frame
	actions = main.active_overlay.find_children("*", "Button", true, false)
	_check(main.world == null and main._modal_overlay == null and not actions[1].disabled,
		"title import didn't refresh Continue")
	var original := FileAccess.get_file_as_string(path)
	main._show_settings()
	_open_title_import(main)
	editor = main._modal_overlay.find_child("SaveTransferText", true, false) as TextEdit
	disk_save.gold = GameState.gold + 999
	editor.text = JSON.stringify(disk_save)
	_press_transfer(main, "导入存档")
	_press_transfer(main, "取消")
	_check(FileAccess.get_file_as_string(path) == original and editor.visible, "cancel overwrote a save")
	var tmp := ProjectSettings.globalize_path(path + ".tmp")
	_check(DirAccess.make_dir_absolute(tmp) == OK, "could not block tmp")
	_press_transfer(main, "导入存档")
	_press_transfer(main, "确认覆盖")
	_check(FileAccess.get_file_as_string(path) == original and main._modal_kind == "import"
		and GameState.gold != disk_save.gold, "write failure changed live or disk state")
	DirAccess.remove_absolute(tmp)
	_press_transfer(main, "导入存档")
	_press_transfer(main, "确认覆盖")
	await get_tree().process_frame
	_check(main.world == null and GameState.gold != disk_save.gold and is_zero_approx(AudioManager.get_sfx_volume())
		and JSON.parse_string(GameState.export_saved_game_json()).gold == disk_save.gold, "incorrect title overwrite")
	GameState.save_game()
	main._show_title()
	await get_tree().process_frame


func _open_title_import(main: Node) -> void:
	main._modal_overlay.find_child("TitleSaveImport", true, false).pressed.emit()


func _press_transfer(main: Node, caption: String) -> void:
	for button in main._modal_overlay.find_children("*", "Button", true, false):
		if button.text == caption and button.is_visible_in_tree():
			button.pressed.emit()
			return
	_check(false, "missing transfer button: " + caption)


func _check_title_export_fallback() -> void:
	var slot := GameState.current_slot
	var path := GameState.slot_path(slot)
	var save := FileAccess.get_file_as_string(path)
	var backup_path := path + ".bak"
	var legacy_slot := (slot + 1) % GameState.SLOT_COUNT
	var legacy_path := GameState.slot_path(legacy_slot)
	var payload: Dictionary = JSON.parse_string(save)
	payload["gold"] = 717
	FileAccess.open(legacy_path, FileAccess.WRITE).store_string(JSON.stringify(payload))
	payload["gold"] = 616
	FileAccess.open(backup_path, FileAccess.WRITE).store_string(JSON.stringify(payload))
	FileAccess.open(path, FileAccess.WRITE).store_string("{}")
	var data = JSON.parse_string(GameState.export_saved_game_json())
	_check(data is Dictionary and data.get("gold") == 616 and data.get("slot") == slot,
		"title export did not prefer the current slot backup")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(backup_path))
	data = JSON.parse_string(GameState.export_saved_game_json())
	_check(data is Dictionary and data.get("gold") == 717 and data.get("slot") == legacy_slot,
		"title export did not recover the readable legacy slot")
	_check(GameState.current_slot == slot and FileAccess.get_file_as_string(path) == "{}",
		"title export changed the active slot or its corrupt original")
	GameState.delete_slot(legacy_slot)
	FileAccess.open(path, FileAccess.WRITE).store_string(save)


func _has_button_text(root: Node, needle: String) -> bool:
	if root == null:
		return false
	for child in root.find_children("*", "Button", true, false):
		if (child as Button).text.begins_with(needle):
			return true
	return false


func _room_tile_walkable(room_data: Dictionary, tile: Array) -> bool:
	if tile.size() < 2:
		return false
	var x := int(tile[0])
	var y := int(tile[1])
	var solid: Array = room_data.get("solid", [])
	if y < 0 or y >= solid.size():
		return false
	var row := str(solid[y])
	return x >= 0 and x < row.length() and row.substr(x, 1) != "1"


func _check_chapter_progress() -> void:
	GameState.new_game()
	GameState.chapter = 5
	GameState.sync_chapter_to_progress()
	_check(GameState.chapter == 1, "chapter leaked ahead without any story progress")
	_check(not GameState.chapter_unlocked_for("orig-50"), "memory hut teleport unlocked before its chapter")
	GameState.flags["sigilDawn"] = true
	GameState.chapter = 5
	GameState.sync_chapter_to_progress()
	_check(GameState.chapter == 5, "story flag did not unlock its chapter")
	_check(GameState.chapter_unlocked_for("orig-50"), "memory hut teleport stayed locked after its chapter")
	GameState.new_game()
	GameState.enter_room("gate-hall", Vector2i(1, 1), true)
	_check(GameState.chapter == 2, "walking into a chapter-2 room did not advance the chapter")
	GameState.new_game()


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
