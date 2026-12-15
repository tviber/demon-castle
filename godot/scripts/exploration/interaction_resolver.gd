extends RefCounted

const NPC_OVERLAY = preload("res://scripts/exploration/npc_service_overlay.gd")

var exp


func _init(host) -> void:
	exp = host


# Services (including synthesis, prayer and healing) are scripted NPCs,
# not separate interactable types. Preserve their scene guards and costs.
func _execute_interaction(interaction: Dictionary) -> void:
	var type_value := str(interaction.get("type", ""))
	match type_value:
		"npc":
			_interact_npc(interaction)
		"boss":
			exp._trigger_boss(interaction)
		"chest":
			_interact_chest(interaction)
		"maze_switch":
			_interact_maze_switch(interaction)
		"battle":
			exp._trigger_battle_interaction(interaction)
		_:
			exp._hud.show_toast("这里没有反应。", "sky", 1.2)


func _interact_npc(interaction: Dictionary) -> void:
	var director: Node = exp.get_node_or_null("/root/MissionDirector")
	if director == null or not exp._can_accept_world_input():
		return
	var npc: Dictionary = director.call("on_interact", exp.current_room_id, interaction)
	if npc.is_empty():
		return
	if npc.has("rescue"):
		exp._begin_rescue(npc)
		return
	if npc.get("service") == "dialogue" and MissionDirector.HEROES.has(int(npc["art"])) and not npc["lines"].is_empty():
		var pages: Array[Dictionary] = []
		for text in npc["lines"]:
			pages.append({"speaker": npc["label"], "portrait": MissionDirector.HEROES[int(npc["art"])], "text": text})
		exp._hud.show_dialogue(pages)
		exp._refresh_control_state()
		return
	# Light columns and scripted pickups run on a bump, never on proximity.
	# Don't auto-pick a choice or charge for a service.
	var chest: Dictionary = interaction.get("data", {}).get("chest", {})
	var light_column: bool = npc.get("service") == "heal"
	var inspection := MissionDirector.is_inspection(npc)
	if light_column or inspection or npc.has("book_tile") or not chest.is_empty():
		var options: Array = director.service_options(npc["id"])
		if (
			options.size() == 1 and options[0].get("action") == "script"
			and int(options[0].get("choice", -1)) < 0 and int(options[0].get("cost", 0)) == 0
		):
			var result: Dictionary = director.commit_npc(npc["id"], 0)
			if result.get("ok", false):
				_on_npc_service(result)
				if light_column and result.get("rested", false):
					exp._hud.show_recovery_after_light()
				AudioManager.play_sfx("confirm")
			if not light_column:
				var message := str(result.get("message", "")).replace("(", "").replace(")", "")
				if message.is_empty() and result.get("ok", false):
					message = str(chest.get("label", ""))
				var pages: Array = result.get("pages", [])
				if pages.any(func(page): return not str(page.get("portrait", "")).is_empty()):
					exp._hud.show_dialogue(pages)
					exp._refresh_control_state()
				elif inspection and chest.is_empty() and (not result.get("ok", false) or npc.get("service") == "task"):
					exp._hud.show_message(npc["label"], message)
					exp._refresh_control_state()
				else:
					_show_find(chest, message)
			return
	match str(npc.get("service", "")):
		"shop":
			exp._open_shop(npc)
		"prayer":
			exp._open_prayer(npc.get("prayer_refs", []))
		_:
			var overlay := NPC_OVERLAY.new()
			overlay.service_committed.connect(_on_npc_service)
			exp._open_overlay(overlay)
			overlay.show_npc(npc)


func _on_npc_service(result: Dictionary) -> void:
	if bool(result.get("rested", false)):
		exp._on_prayer_rested()
	exp._room_renderer._rebuild_markers()
	exp._hud.refresh_world_hud(exp.room)
	if result.has("destination_room"):
		var host: Node = exp
		host.call_deferred("_teleport_original_service", result)


func _interaction_at(room_data: Dictionary, tile: Vector2i) -> Dictionary:
	if exp._boss_event_active(room_data):
		var event_tile: Vector2i = exp._tile_from_array(room_data.get("event_tile", []), Vector2i(-1, -1))
		var event_value: Variant = room_data.get("event", {})
		if tile == event_tile and event_value is Dictionary:
			return {"type": "boss", "event": event_value, "tile": tile}
	for candidate in room_data.get("interactables", []):
		if not candidate is Dictionary:
			continue
		if tile != exp._tile_from_array(candidate.get("tile", []), Vector2i(-1, -1)):
			continue
		var type_value := str(candidate.get("type", ""))
		var flag := ""
		match type_value:
			"npc":
				if not DataDB.npc_active(str(room_data.get("id", "")), candidate):
					continue
			"chest":
				if not candidate.get("chest") is Dictionary or DataDB.chest_opened(candidate):
					continue
			"maze_switch":
				flag = str(candidate.get("flag", "mazeShiftUnlocked"))
			"battle":
				flag = str(candidate.get("flag", ""))
		if not flag.is_empty() and GameState.flags.get(flag, false):
			continue
		return {"type": type_value, "data": candidate, "tile": tile}
	return {}


func _interact_chest(interaction: Dictionary) -> void:
	var interactable = exp._dictionary_value(interaction.get("data", {}))
	var chest_data = exp._dictionary_value(interactable.get("chest", {}))
	if chest_data.is_empty():
		exp._hud.show_toast("这里已经没有宝箱了。", "sky", 1.6)
		return
	var chest_id := str(chest_data.get("id", ""))
	var flag := str(chest_data.get("flag", ""))
	if flag.is_empty():
		flag = chest_id
	if not flag.is_empty() and bool(GameState.flags.get(flag, false)):
		exp._hud.show_toast("这个宝箱已经打开了。", "sky", 1.6)
		return
	var required_flag := str(chest_data.get("requiresFlag", ""))
	if not required_flag.is_empty() and not bool(GameState.flags.get(required_flag, false)):
		exp._hud.show_toast(str(chest_data.get("lockedMessage", "这个宝箱暂时无法开启。")), "rose", 2.4)
		return
	var loot = exp._dictionary_value(chest_data.get("loot", {}))
	var rewards: Array = GameState.apply_loot(loot)
	GameState.flags[flag] = true
	GameState.state_changed.emit()
	GameState.save_game()
	exp._room_renderer._rebuild_markers()
	exp._hud.refresh_world_hud(exp.room)
	AudioManager.play_sfx("confirm")
	_show_find(chest_data, "\n".join(rewards))


func _show_find(chest: Dictionary, message: String) -> void:
	var title := "发现物品" if chest.is_empty() or chest.get("hidden", false) else "宝箱"
	exp._hud.set_controls_enabled(false)
	exp._hud.show_message(title, message, "gold")


func _interact_maze_switch(interaction: Dictionary) -> void:
	var data = exp._dictionary_value(interaction.get("data", {}))
	var flag := str(data.get("flag", "mazeShiftUnlocked"))
	var label := str(data.get("label", "血月共鸣机关"))
	var message := str(data.get("message", "石壁轰然移位，隐藏捷径已经开启。"))
	if bool(GameState.flags.get(flag, false)):
		exp._hud.show_toast("%s已经启动，前方的捷径保持开启。" % label, "sky", 2.0)
		return
	GameState.flags[flag] = true
	GameState.state_changed.emit()
	GameState.save_game()
	AudioManager.play_sfx("confirm")
	exp._room_renderer._rebuild_markers()
	exp._hud.set_controls_enabled(false)
	exp._hud.show_message(label, message, "gold")
