extends Node

const BATTLE := preload("res://scenes/battle.tscn")
const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const EquipmentText := preload("res://scripts/exploration/equipment_text.gd")
const MENU := preload("res://scripts/exploration/party_menu.gd")
const SHOP := preload("res://scripts/exploration/shop_overlay.gd")

var _failures: Array[String] = []


func _ready() -> void:
	var seen := {}
	for id in DataDB.skills:
		var source := int(DataDB.skills[id].get("originalSkillId", -1))
		if source >= 0 and not seen.has(source):
			seen[source] = true
			_check(DataDB.original_skill_id(source) == id, "wrong skill ID " + str(source))
	_check(not seen.is_empty(), "missing source skills")
	GameState.new_game()
	GameState.recruit_hero("barbara")
	var battle := BATTLE.instantiate()
	battle.setup("gate-patrol", {"pacing": 0.05})
	add_child(battle)
	battle.finished = true
	await _check_walls(battle)
	await _check_recovery(battle)
	battle.queue_free()
	await get_tree().process_frame
	_check_spell_labels()
	_check_equipment_descriptions()
	await _check_equipment_ui()
	_check_hiring()
	for message in _failures:
		push_error("ORIGINAL_SKILLS_FAIL: " + message)
	if _failures.is_empty():
		print("ORIGINAL_SKILLS_OK")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check_walls(battle: Node) -> void:
	var actor: Dictionary = battle.allies[0]
	var target: Dictionary = battle.allies[1]
	actor["mp"] = 30
	target["hp"] = 17
	target["def"] = 100
	target["mdef"] = 100
	var enemy := {"atk": 220, "mag": 220}
	var physical := _damage(enemy, target, false)
	var magical := _damage(enemy, target, true)
	await battle._perform_skill(actor, "iron-wall", target["uid"])
	_check(target["hp"] == 17 and actor["mp"] == 25, "Iron Wall healed or did not spend 5 MP")
	_check(is_equal_approx(BattleRules.effective_def(target), 128.0)
		and BattleRules.effective_def(actor) == float(actor["def"]), "Iron Wall did not give only the selected ally +28% DEF")
	_check(_damage(enemy, target, false) < physical and _damage(enemy, target, true) == magical,
		"Iron Wall did not reduce just physical damage")
	await battle._tick_turn_start(target)
	_check(_damage(enemy, target, false) < physical, "Iron Wall expired before the first target turn")

	# Source effects decrement together at the round boundary, not on the unit's turn.
	battle._tick_source_round()
	await battle._perform_skill(actor, "crystal-wall", target["uid"])
	_check(actor["mp"] == 20 and target["hp"] == 17, "Crystal Wall healed or did not spend 5 MP")
	_check(is_equal_approx(BattleRules.effective_mdef(target), 128.0)
		and _damage(enemy, target, false) < physical and _damage(enemy, target, true) < magical,
		"Two distinct wall effects cannot coexist")
	battle._tick_source_round()
	_check(_damage(enemy, target, false) == physical and _damage(enemy, target, true) < magical,
		"The older wall should expire on its second round boundary without expiring the newer one")
	battle._tick_source_round()
	_check(_damage(enemy, target, true) == magical, "Crystal Wall should expire on its second round")


	var legacy_enemy := {"def": 100, "mdef": 100, "statuses": {"shield": 2}}
	_check(is_equal_approx(BattleRules.effective_def(legacy_enemy), 145.0)
		and is_equal_approx(BattleRules.effective_mdef(legacy_enemy), 145.0),
		"Generic enemy shield was changed")


func _damage(attacker: Dictionary, target: Dictionary, magic: bool) -> int:
	seed(141)
	return int(BattleRules.calculate_damage(attacker, target.merged({"dodge": -1}, true), 1.0, magic)["amount"])


func _check_recovery(battle: Node) -> void:
	var actor: Dictionary = battle.allies[0]
	var target: Dictionary = battle.allies[1]
	var fallen: Dictionary = battle.allies[2]
	for ally in battle.allies:
		ally["max_hp"] = 300
		ally["hp"] = 1
	fallen["hp"] = 0
	actor["mag"] = 500
	actor["mp"] = 45
	await battle._perform_skill(actor, "kong-mend", target["uid"])
	_check(target["hp"] == 46 and actor["hp"] == 1 and actor["mp"] == 42,
		"Treatment must heal exactly 45 HP on one target and cost 3 MP")
	target["hp"] = 280
	await battle._perform_skill(actor, "kong-recover", target["uid"])
	_check(target["hp"] == 300 and actor["hp"] == 1 and actor["mp"] == 36,
		"Recovery failed to cap healing at max HP")
	target["hp"] = 1
	await battle._perform_skill(actor, "kong-recover", target["uid"])
	_check(target["hp"] == 91 and actor["hp"] == 1 and actor["mp"] == 30,
		"Recovery must heal exactly 90 HP on one target and cost 6 MP")
	await battle._perform_skill(actor, "holy-rain", "")
	_check(actor["hp"] == 121 and target["hp"] == 211 and fallen["hp"] == 0 and actor["mp"] == 18,
		"Holy Rain must restore 120 HP to every living ally and cost 12 MP")
	await battle._perform_skill(actor, "blessing", fallen["uid"])
	_check(fallen["hp"] == 60 and actor["mp"] == 8 and target["hp"] == 211,
		"Blessing must revive the selected ally at 20% HP and cost 10 MP")


func _check_spell_labels() -> void:
	for row in [[96, "雷电"], [97, "雷电"], [98, "雷电"], [115, "无属性"], [116, "无属性"],
		[112, "全属性"], [113, "全属性"], [114, "全属性"], [117, "神圣"]]:
		var spell: Dictionary = DataDB.skills[DataDB.original_skill_id(row[0])]
		_check(BattleRules.ELEMENT_NAMES.get(spell["element"]) == row[1], "Skill element label mismatch: %s" % row[0])


func _check_equipment_descriptions() -> void:
	var cases := {
		41: ["全属性"], 43: ["炎属性"], 47: ["雷属性"],
		79: ["魔力上限 -85%", "魔攻 +50%"],
		82: ["防御 +15%", "魔防 +15%"],
		85: ["魔力上限 +10%", "防御 +2%", "魔防 +2%", "阿修罗专用"],
		86: ["防御 -50%", "魔防 -50%"],
		87: ["闪避加成 +45%"],
		89: ["防御 +10%", "魔防 +10%"],
	}
	for original_id in cases:
		var id: String = DataDB.original_item_target(original_id)["target_id"]
		var description := EquipmentText.describe(DataDB.equipment[id])
		for expected in cases[original_id]:
			_check(description.contains(expected), "Equipment #%s lacks %s: %s" % [original_id, expected, description])


func _check_equipment_ui() -> void:
	GameState.new_game()
	var id: String = DataDB.original_item_target(86)["target_id"]
	GameState.equipment_bag = {id: 1}
	_check(GameState.equip_item("kong", id).get("ok", false), "Could not equip original cursed ring")
	for size in [Vector2i(640, 360), Vector2i(1280, 720)]:
		get_window().size = size
		var menu := MENU.new()
		add_child(menu)
		menu.open_menu()
		menu._selected_id = "kong"
		menu._layer = menu.LAYER_EQUIPMENT
		menu._refresh()
		menu._select_equipment_category("relic")
		var shop := SHOP.new()
		add_child(shop)
		shop.visible = true
		shop._add_purchase_row({"kind": "equipment", "target_id": id, "price": 0})
		await get_tree().process_frame
		for panel in [menu._content_box, shop._stock_list]:
			var labels: Array[Node] = panel.find_children("*", "Label", true, false)
			_check(labels.any(func(label): return "防御 -50%" in label.text and "魔防 -50%" in label.text),
				"Equipment UI does not show actual defense penalties at %s" % size)
		menu.queue_free()
		shop.queue_free()
		await get_tree().process_frame


func _check_hiring() -> void:
	GameState.new_game()
	GameState.current_room = DataDB.room_for_original_scene(104)
	GameState.current_original_scene = 104
	var gold := GameState.gold
	var bag := GameState.equipment_bag.duplicate()
	var result := MissionDirector.commit_npc("npc-s104-03", 0)
	_check(result.get("ok", false) and GameState.party.has("asura"), "Early Alchemy Hut Asura hire failed")
	if not GameState.party.has("asura"):
		return
	_check(GameState.party.asura.equipment.is_empty() and GameState.equipment_bag == bag,
		"Early hire must not receive the finale's Asura gear")
	_check(GameState.skills_for_hero("asura").size() == 3 and GameState.gold == gold
		and GameState.flags.get("original-event-95", false), "Hire lost Asura's spell kit or changed the free-recruit rule")
	_check(not MissionDirector.commit_npc("npc-s104-03", 0).get("ok", false), "Asura can be hired twice")
	var exported := GameState.export_save_json()
	_check(GameState.import_save_json(exported).get("ok", false), "Hired Asura save failed to load")
	_check(GameState.party.asura.equipment.is_empty() and GameState.skills_for_hero("asura").size() == 3,
		"Reload bestowed finale equipment or lost hired Asura spells")
	GameState.new_game()
	GameState.recruit_hero("asura")
	_check(GameState.party.asura.equipment == DataDB.characters.asura.startingEquipment
		and GameState.party.asura.equipment.size() == 3, "Normal story recruitment lost Asura equipment")
	_check(GameState.recruit_hero("asura", -1, false).equipment.size() == 3, "Recruiting an existing hero stripped gear")


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
