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
		"prison-rescue-hint":
			exp._hud.show_dialogue([{"speaker": "箜", "portrait": "kong", "text": "我们应该把芭芭拉救出去。"}])
			exp._refresh_control_state()
		"dialogue":
			exp._hud.show_dialogue(interaction["data"]["pages"])
			exp._refresh_control_state()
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
		var pages := MissionDirector.passive_dialogue_pages(npc.get("commands", []), str(npc["label"]))
		if not pages.is_empty():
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
		"battle":
			exp._hud.show_message(npc["label"], npc["lines"][0])
			exp._refresh_control_state()
			await exp._hud.message_closed
			exp._trigger_boss({"event": npc["battle"]})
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
	if result.get("completed_service") == "save":
		exp._hud.show_toast("进度已保存。", "leaf", 1.8)
	if bool(result.get("rested", false)):
		exp._on_prayer_rested()
		if result.get("completed_service") == "heal":
			exp._hud.show_recovery_after_light()
	exp._room_renderer._rebuild_markers()
	exp._hud.refresh_world_hud(exp.room)
	if result.has("destination_room"):
		var host: Node = exp
		host.call_deferred("_teleport_original_service", result)


func show_reward(action: Dictionary) -> void:
	GameState.state_changed.emit()
	GameState.save_game()
	exp._room_renderer._rebuild_markers()
	exp._hud.refresh_world_hud(exp.room)
	AudioManager.play_sfx("confirm")
	_show_find(action.chest, action.message)


func _show_find(chest: Dictionary, message: String) -> void:
	var title := "发现物品" if chest.is_empty() or chest.get("hidden", false) else "宝箱"
	exp._hud.set_controls_enabled(false)
	exp._hud.show_message(title, message, "gold")
