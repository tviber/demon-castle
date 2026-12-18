extends Node

const Rules = preload("res://scripts/exploration/world_rules.gd")

const Portraits = preload("res://scripts/exploration/dialogue_portraits.gd")

const HEROES := {1: "kong", 2: "helen", 3: "william", 4: "simpe", 5: "barbara", 6: "asura"}
const BATTLE_SOURCES := {
	"demonCrossDefeated": "4:hotspot:1", "iceDemonsDefeated": "29:hotspot:1",
	"iceApostleDefeated": "31:hotspot:1", "fireApostleDefeated": "38:hotspot:1",
	"fireSpiritsDefeated": "40:hotspot:3", "williamFreed": "55:hotspot:1",
}


func on_enter_room(room_id: String) -> Dictionary:
	var scene := DataDB.active_scene_for_room(room_id)
	var scripts: Dictionary = DataDB.original_services.get("entry_scripts", {})
	if not scripts.has(str(scene)):
		return {}
	return _resolve(scene, "entry", scripts[str(scene)], {})


static var _dialogue_hotspots: Dictionary = JSON.parse_string(
	FileAccess.get_file_as_string("res://data/original_dialogue_hotspots.json"))


func original_hotspot_dialogue(scene: int, tile: Vector2i, before_step: bool) -> Array:
	var script: Dictionary = _dialogue_hotspots.get(str(scene), {})
	if script.is_empty() or bool(script["blocks_step"]) != before_step:
		return []
	if not script["tiles"].any(func(cell): return tile == Vector2i(int(cell[0]), int(cell[1]))):
		return []
	# The pure dialogue warnings still yield pages without changing any flags.
	var result := _resolve(scene, str(script["ref"]), script["commands"], {"inspection": true})
	return result.get("pages", [])


# Passive conversations have no effects, but still honor original branches.
func passive_dialogue_pages(
	commands: Array, fallback_speaker: String, read_only: bool = false, choice: int = -1
) -> Array[Dictionary]:
	var pages: Array[Dictionary] = []
	for cmd in commands:
		var guards: Array = cmd.get("guards", [])
		if not _guards(guards, {"choice": choice}):
			continue
		if choice >= 0 and not guards.any(func(guard): return str(guard).contains("choice=")):
			continue
		var op := str(cmd.get("op", ""))
		if op == "halt":
			break
		var args: Array = cmd.get("args", [])
		if read_only and op == "info" and not args.is_empty():
			pages.append({"speaker": fallback_speaker, "text": str(args[0])})
			continue
		if op != "say" or args.size() < 3 or str(args[2]).is_valid_int():
			continue
		var actor := Portraits.original_actor(int(args[1]))
		var speaker := fallback_speaker if actor.is_empty() else Portraits.original_speaker(actor)
		var text := str(args[2]).trim_prefix("(%s：)" % speaker)
		if read_only:
			text = text.trim_prefix("(").trim_suffix(")").replace("|", "\n")
		pages.append({"speaker": speaker, "portrait": actor, "text": text})
	return pages


func on_interact(room_id: String, interaction: Dictionary) -> Dictionary:
	var data: Dictionary = interaction.get("data", interaction)
	var npc := DataDB.original_npc(str(data.get("id", "")))
	if not DataDB.npc_active(room_id, npc):
		return {}
	return npc


func service_options(npc_id: String) -> Array:
	var npc := DataDB.original_npc(npc_id)
	if npc.has("free_payment_event") and _has_event(int(npc["free_payment_event"])):
		return [{"label": "打开", "action": "script", "choice": -1}]
	if npc.has("dialogue_after_event") and _has_event(int(npc["dialogue_after_event"])):
		return []
	return npc.get("options", [])


func is_inspection(npc: Dictionary) -> bool:
	# The two scenery sprite IDs are also used by shops and light columns.
	return int(npc.get("art", -1)) in [30, 42] and npc.get("service") in ["task", "gift"]


func inspection_prompt(npc: Dictionary) -> String:
	var prompt := str(npc.get("prompt", "")).strip_edges()
	if not prompt.is_empty() or not is_inspection(npc):
		return prompt
	# Before a decision, only read the initial discovery, never the chosen branch.
	var options: Array = npc.get("options", [])
	if options.size() == 1 and int(options[0].get("choice", -1)) >= 0 and npc.has("hide_if_event"):
		for cmd in npc.get("commands", []):
			if not _guards(cmd.get("guards", []), {"choice": -1}):
				continue
			var args: Array = cmd.get("args", [])
			if cmd.get("op") == "info" and not args.is_empty() and str(args[0]).begins_with("发现"):
				return str(args[0]) + "，是否开启？"
			break
		return "是否开启机关？"
	return ""


func finish_passive_npc(npc_id: String) -> Dictionary:
	var npc := DataDB.original_npc(npc_id)
	if not npc.get("finish_on_dialogue", false) or not DataDB.npc_active(GameState.current_room, npc):
		return {}
	return _resolve(int(npc["scene"]), str(npc["source_ref"]), npc["commands"], {})


func commit_npc(npc_id: String, option_index: int) -> Dictionary:
	var npc := DataDB.original_npc(npc_id)
	var scene := int(npc.get("scene", 0))
	if not DataDB.npc_active(GameState.current_room, npc):
		return _failure("这位角色已离开。")
	var options := service_options(npc_id)
	if option_index < 0 or option_index >= options.size():
		return _failure("选项已失效，请重新对话。")
	var once_flag := "npc-used:" + npc_id
	var needs_event := int(npc.get("requires_event", 0))
	if needs_event > 0 and not _has_event(needs_event):
		return _failure("请先解决附近的威胁。")
	var option: Dictionary = options[option_index]
	var action := str(option.get("action", "script"))
	if action == "decline":
		return {"ok": true, "declined": true}
	var cost := int(option.get("cost", 0))
	if GameState.gold < cost:
		return _failure("金币不足，需要 %d G。" % cost)
	if str(npc.get("service", "")) == "save" or action == "save":
		if not GameState.save_game():
			return _failure("保存失败，请重试。")
		return {"ok": true, "completed_service": "save"}
	if action == "heal":
		GameState.gold -= cost
		GameState.rest_party()
		GameState.save_game()
		return {"ok": true, "completed_service": "heal", "rested": true}
	if action == "teleport":
		var destination := _destination(int(option.get("scene", 0)), [])
		if destination.is_empty():
			return _failure("传送地点不可用。")
		GameState.gold -= cost
		GameState.state_changed.emit()
		return destination.merged({"ok": true})
	var context := {
		"choice": int(option.get("choice", -1)),
		"inspection_choice": is_inspection(npc) and int(option.get("choice", -1)) >= 0,
		"inspection": is_inspection(npc) and int(option.get("choice", -1)) < 0,
		"defer_save": npc.has("rescue"),
		"nested_choice": npc_id in ["npc-s103-00", "npc-s046-03"],
		"pay": 1 if bool(npc.get("free_payment", false)) else -1,
		"npc_id": npc_id, "once": once_flag if bool(npc.get("once", false)) else "",
	}
	return _resolve(scene, str(npc.get("source_ref", "")), npc.get("commands", []), context)


func resolve_unlock(room_id: String, trigger: int) -> void:
	var scene := DataDB.active_scene_for_room(room_id)
	for state in _mission_changes(scene, "", {}, trigger):
		_apply_mission(state)


func resolve_victory(room_id: String, interaction: Dictionary) -> Dictionary:
	var scene := int(interaction.get("source_scene", DataDB.active_scene_for_room(room_id)))
	var key := str(BATTLE_SOURCES.get(str(interaction.get("flag", "")), ""))
	if key.is_empty() and interaction.has("source_ref"):
		key = "%d:%s" % [scene, str(interaction["source_ref"])]
	if key.is_empty() and scene in [114, 115]:
		key = "%d:hotspot:1" % scene
	if key.is_empty():
		return {}
	var source_scene := int(key.get_slice(":", 0))
	var ref := key.substr(key.find(":") + 1)
	var scripts: Dictionary = DataDB.original_services.get("victory_scripts", {})
	if not scripts.has(key):
		return {}
	var result := _resolve(source_scene, ref, scripts[key], {"result": 1, "victory": true, "defer_save": true})
	if result.get("ok", false):
		var item_id := "cross" if source_scene == 4 else "candle-flame" if source_scene == 38 else ""
		if not item_id.is_empty() and not GameState.has_item(item_id):
			GameState.apply_loot({"items": {item_id: 1}})
		if interaction.has("npc_id"):
			var npc := DataDB.original_npc(interaction["npc_id"])
			result["arrival_dialogue"] = [{"speaker": npc["label"], "text": npc["lines"][1]}]
		if source_scene == 55:
			result.merge(_destination(107, []), true)
	return result


func _mission_changes(scene: int, source_ref: String, context: Dictionary, unlock_trigger: int = -1) -> Array:
	var result: Array = []
	for record in DataDB.missions_by_scene.get(scene, []):
		var command: Dictionary = record.command
		if unlock_trigger >= 0:
			if not command.get("sets_events", []).any(func(id): return int(id) == unlock_trigger):
				continue
		elif source_ref != str(command.get("source_ref", "")):
			continue
		if _guards(command.get("guards", []), context):
			result.append({
				"id": str(record.id), "state": int(command["state"]),
				"index": int(command["command_index"]),
			})
	return result


func _apply_mission(change: Dictionary) -> bool:
	var mission_id := str(change["id"])
	if int(change["state"]) == 1:
		return GameState.start_mission(mission_id)
	return GameState.complete_mission(mission_id)


func _has_event(event_id: int) -> bool:
	return bool(GameState.flags.get("original-event-%d" % event_id, false))


func _guards(raw_guards: Array, context: Dictionary) -> bool:
	var guard_choice_count := 0
	for raw_guard in raw_guards:
		for raw_term in str(raw_guard).split("&"):
			var term := raw_term.strip_edges()
			var negated := term.begins_with("!")
			if negated:
				term = term.substr(1)
			var satisfied := false
			if term.begins_with("event["):
				var id := Rules.event_id(term)
				if id < 0:
					return false
				satisfied = _has_event(id)
			elif term.begins_with("item["):
				var parts := term.trim_prefix("item[").trim_suffix("]").split(",")
				if not term.ends_with("]") or parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int() or int(parts[1]) <= 0:
					return false
				var target := DataDB.original_item_target(int(parts[0]))
				if target.is_empty():
					return false
				satisfied = _owned(target) >= int(parts[1])
			elif term.begins_with("money<"):
				var price := term.trim_prefix("money<")
				if not price.is_valid_int():
					return false
				satisfied = GameState.gold < int(price)
			elif term.contains("="):
				var name := term.get_slice("=", 0)
				if term.count("=") != 1 or not term.get_slice("=", 1).is_valid_int():
					return false
				var actual := int(context.get(name, -1))
				if name == "choice":
					if bool(context.get("nested_choice", false)) and guard_choice_count == 0:
						actual = 0
					guard_choice_count += 1
				satisfied = actual == int(term.get_slice("=", 1))
			else:
				return false
			if satisfied == negated:
				return false
	return true


func _resolve(scene: int, source_ref: String, commands: Array, context: Dictionary) -> Dictionary:
	# Original guards observe pre-transaction state. All validation precedes
	# deductions and all mission states precede published event flags.
	var mission_changes := _mission_changes(scene, source_ref, context)
	var items: Array = []
	var learned: Array = []
	var triggers: Array[int] = []
	var recruit := ""
	var heal := false
	var currency := 0
	var destination := {}
	var dialogue: Array[String] = []
	var pages: Array[Dictionary] = []
	var inspection_hint := ""
	var focus := Vector2i(-1, -1)
	var requirement_deltas := {}
	var ignored_victory_items: Array[int] = [37, 38]
	for raw in commands:
		var cmd: Dictionary = raw
		if not _guards(cmd.get("guards", []), context):
			continue
		var args: Array = cmd.get("args", [])
		match str(cmd.get("op", "")):
			"halt":
				break
			"pcenter":
				focus = Vector2i(int(args[0]), int(args[1]))
			"scenter":
				focus = Vector2i(-1, -1)
			"say":
				if args.size() >= 3 and not str(args[2]).is_valid_int():
					# The second argument identifies the portrait, even for an
					# off-screen speaker (-1). Do not use the world sprite id.
					var actor := Portraits.original_actor(int(args[1]))
					var speaker := Portraits.original_speaker(actor)
					# The escorted librarian is the only non-hero in room 25's entry script.
					if actor.is_empty() and scene == 25 and source_ref == "entry" and int(args[0]) == 1:
						speaker = "小精灵"
					elif actor.is_empty() and scene == 29 and source_ref == "hotspot:1":
						speaker = "冰魔"
					elif actor.is_empty() and scene == 55 and source_ref == "hotspot:1":
						speaker = "死神"
					var text := str(args[2]).trim_prefix("(%s：)" % speaker)
					pages.append({"speaker": speaker, "portrait": actor, "text": text, "focus": focus})
					dialogue.append(text)
			"info":
				if args.is_empty():
					continue
				var selected_notice := bool(context.get("inspection_choice", false)) and Array(cmd.get("guards", [])).any(
					func(guard): return str(guard).contains("choice=")
				)
				if selected_notice or str(args[0]).contains("获得") or str(args[0]).begins_with("找到"):
					var notice := str(args[0]).replace("(", "").replace(")", "")
					dialogue.append(notice)
					if not pages.is_empty() and pages.back().get("speaker") == "":
						pages.back()["text"] += "\n" + notice
					else:
						pages.append({"speaker": "", "text": notice})
				elif context.get("inspection", false) and inspection_hint.is_empty():
					inspection_hint = str(args[0]).trim_prefix("(").trim_suffix(")")
			"item":
				if args.size() != 2:
					return _failure("道具配置无效。")
				var original_id := int(args[0])
				if context.get("victory", false) and ignored_victory_items.has(original_id):
					continue
				var target := DataDB.original_item_target(original_id)
				if target.is_empty():
					return _failure("找不到原版道具 %d。" % original_id)
				var count := int(args[1])
				var target_id := str(target["target_id"])
				var owned := int(requirement_deltas[target_id]) if requirement_deltas.has(target_id) else _owned(target)
				var remaining := owned + count
				if remaining < 0:
					return _failure("所需材料不足。")
				requirement_deltas[target_id] = remaining
				items.append({"target": target, "count": count, "original": original_id})
			"money":
				if args.size() > 0:
					currency += int(args[0])
			"trigger":
				if args.size() > 0:
					triggers.append(int(args[0]))
			"magic":
				if args.size() < 3 or int(args[0]) != 1:
					continue
				var hero := str(HEROES.get(int(args[1]), ""))
				var skill := DataDB.original_skill_id(int(args[2]))
				if hero.is_empty() or skill.is_empty():
					return _failure("技能配置无效。")
				if not GameState.party.has(hero) and hero != recruit:
					return _failure("学习该技能的角色不在队伍中。")
				if GameState.party.has(hero) and GameState.has_service_skill(hero, skill):
					if source_ref == "entry":
						continue # Legacy skill ownership must not block the rest of a story event.
					return _failure("该技能已经学会，或已有更高阶。")
				learned.append({"hero": hero, "skill": skill})
				if source_ref == "entry":
					pages.append({"speaker": "", "text": "%s学会了%s。" % [
						DataDB.characters[hero]["name"], DataDB.skills[skill]["name"]]})
			"aplayer":
				if args.size() > 0:
					recruit = str(HEROES.get(int(args[0]), ""))
			"state":
				if args.size() > 1 and int(args[0]) == -1 and int(args[1]) == -1:
					heal = true
			"scene":
				if args.size() > 0:
					destination = _destination(int(args[0]), args)
					if destination.is_empty():
						return _failure("传送地点不可用。")
	if GameState.gold + currency < 0:
		return _failure("金币不足，需要 %d G。" % -currency)
	if scene in [22, 23, 45, 46, 103] and not source_ref.is_empty() and source_ref != "entry":
		var npc := DataDB.original_npc(str(context.get("npc_id", "")))
		if str(npc.get("service", "")) in ["magic", "enhance", "synthesis", "exchange"]:
			if items.is_empty() and learned.is_empty():
				return _failure(dialogue[-1] if not dialogue.is_empty() else "所需材料不足。")
	if not recruit.is_empty() and GameState.party.has(recruit):
		return _failure("这位同伴已经在队伍中。")
	var commit := not items.is_empty() or not learned.is_empty() or not triggers.is_empty() 			or heal or currency != 0 or not recruit.is_empty() or not destination.is_empty()
	if not commit:
		if context.get("inspection", false):
			if not pages.is_empty():
				return {"ok": false, "message": "\n".join(dialogue), "pages": pages}
			if not inspection_hint.is_empty():
				return _failure(inspection_hint)
		return _failure(dialogue[-1] if not dialogue.is_empty() else "没有可以进行的操作。")
	Rules.apply_script(GameState, triggers, str(context.get("once", "")), items, currency)
	if not recruit.is_empty():
		var hire_without_gear := recruit == "asura" and scene == 104 and source_ref == "sprite:3"
		GameState.recruit_hero(recruit, -1, not hire_without_gear)
	for skill in learned:
		GameState.grant_service_skill(str(skill["hero"]), str(skill["skill"]))
		if DataDB.skills.has(str(skill["skill"])):
			dialogue.append("已学会：" + str(DataDB.skills[str(skill["skill"])].get("name", skill["skill"])))
	if heal:
		GameState.rest_party()
	for change in mission_changes:
		_apply_mission(change)
	if scene == 46 and source_ref == "sprite:2":
		GameState.flags["finalSwordSynth" if int(context.get("choice", -1)) == 0 else "finalStaffSynth"] = true
		if _has_event(98):
			GameState.flags["finalWeaponSynth"] = true
	GameState.state_changed.emit()
	# A rescue transfers the party after the last line. Persist only on arrival
	# so closing the game mid-conversation cannot strand a committed rescue.
	if not context.get("defer_save", false):
		GameState.save_game()
	if dialogue.is_empty() and not inspection_hint.is_empty():
		dialogue.append(inspection_hint)
	var result := {"ok": true, "message": "\n".join(dialogue), "pages": pages, "rested": heal}
	result.merge(destination)
	return result


func _destination(scene: int, args: Array) -> Dictionary:
	var destination_room := DataDB.room_for_original_scene(scene)
	if destination_room.is_empty():
		return {}
	var result := {"destination_room": destination_room, "destination_scene": scene}
	if args.size() >= 4:
		result["destination_tile"] = Vector2i(int(args[1]), int(args[2]))
		result["destination_direction"] = ["up", "right", "down", "left"][clampi(int(args[3]), 0, 3)]
	return result


func _owned(target: Dictionary) -> int:
	var id := str(target["target_id"])
	if str(target["kind"]) != "equipment":
		return GameState.item_count(id)
	var count := int(GameState.equipment_bag.get(id, 0))
	for hero in GameState.party.values():
		for wearing in hero.get("equipment", {}).values():
			if str(wearing) == id:
				count += 1
	return count


func _failure(message: String) -> Dictionary:
	return {"ok": false, "message": message}
