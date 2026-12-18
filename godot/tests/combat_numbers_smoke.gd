extends Node

const BATTLE := preload("res://scenes/battle.tscn")
const RULES := preload("res://scripts/battle/battle_rules.gd")
const MENU := preload("res://scripts/exploration/party_menu.gd")

var errors: Array[String] = []


func _ready() -> void:
	_rules()
	await _equipment_and_scene()
	await _skill_hit_rules()
	await _enemy_mp_limit()
	for message in errors:
		push_error("COMBAT_NUMBERS_FAIL: " + message)
	if errors.is_empty():
		print("COMBAT_NUMBERS_OK")
	get_tree().quit(0 if errors.is_empty() else 1)


func _rules() -> void:
	# Independent source-count oracle compares every draw with integer
	# roll > stat12, then roll < stat11, including the roll-zero miss.
	for row in [[0, 0], [89, 5], [100, -1], [100, 99]]:
		var hit_rng := RULES.new_rng(812)
		var oracle := RULES.new_rng(812)
		var actual := [0, 0, 0]
		for i in 2000:
			var roll := oracle.randi_range(0, 99)
			var hit := RULES.calculate_attack_damage({"atk": 100, "crit": row[0]}, {"def": 10, "dodge": row[1]}, hit_rng)
			var missed: bool = roll <= row[1]
			var critical: bool = not missed and oracle.randi_range(0, 99) < row[0]
			actual[0 if missed else (1 if critical else 2)] += 1
			if hit.get("missed", false) != missed or hit.critical != critical or hit.amount != (0 if missed else (324 if critical else 108)):
				_check(false, "plain strike does not match source draw/order: %s" % [row])
				break
		_check(oracle.state == hit_rng.state, "miss must not consume a critical draw")
		if row == [0, 0]:
			_check(actual[0] > 0 and actual[1] == 0, "base 0 dodge misses at roll zero only, 0 critical never procs")
		if row == [100, 99]:
			_check(actual == [2000, 0, 0], "100% miss boundary")
		if row == [100, -1]:
			_check(actual == [0, 2000, 0], "100% critical boundary")

	var a := {"kind": "enemy", "atk": 111, "crit": 100, "mag": 101}
	var d := {"def": 10, "dodge": -1, "mdef": 13, "resistances": {"fire": 110, "ice": -20, "lightning": 10}}
	var rng := RULES.new_rng(599)
	_check(RULES.calculate_attack_damage(a, d, rng).amount == 242, "enemy heavy strike is integer-truncated 2×")
	a.attack_elements = ["ice", "lightning"]
	_check(RULES.calculate_attack_damage(a, d, rng).amount == 266, "weapon elements independently modify the same damage")
	var before := rng.state
	_check(RULES.calculate_skill_damage(a, d, 0.9, true, rng, "ice").amount == 108, "spell damage uses original arithmetic and signed weakness")
	_check(RULES.calculate_skill_damage(a, d, 0.9, true, rng, "fire").amount == -9, "110% fire resistance absorbs damage")
	_check(RULES.calculate_skill_damage({"mag": 0}, d, 0.9, true, rng).amount == 1, "low spell damage floors to one")
	_check(before == rng.state, "spells never roll hit/critical/floor")
	var focused := {"crit": 5, "mag": 101}
	RULES.apply_source_status(focused, _original_move(146).source_status)
	_check(RULES.critical_chance(focused) == 100 and RULES.effective_mag(focused) == 131,
		"original Focus skills add 99 to heavy strikes and 30% MAG")
	RULES.tick_source_status(focused)
	RULES.tick_source_status(focused)
	_check(RULES.critical_chance(focused) == 100, "Focus lasts through its first two round boundaries")
	RULES.tick_source_status(focused)
	_check(RULES.critical_chance(focused) == 5, "Focus expires at the third round boundary")
	RULES.apply_source_status(focused, _original_move(146).source_status)
	RULES.apply_source_status(focused, _original_move(128).source_status)
	RULES.tick_source_status(focused)
	RULES.tick_source_status(focused)
	_check(RULES.effective_mag(focused) == 101 and RULES.critical_chance(focused) == 100,
		"a surviving crit slot must not resurrect its overwritten MAG slot")

	var min_rng := RULES.new_rng(41)
	var hit := RULES.calculate_attack_damage({"atk": 1}, {"def": 0, "dodge": -1}, min_rng)
	_check(hit.amount in [1, 2, 3], "low physical damage gets original 1–3 floor")
	var drops := {}
	var equipment: Array[String] = []
	RULES.collect_definition_drops({"drops": [{"item": "none", "chance": 0.0},
		{"item": "sure", "chance": 1.0}]}, drops, equipment, {"none": true, "sure": true}, {}, rng)
	_check(drops == {"sure": 1}, "source drop thresholds exclude zero and accept 100")



func _equipment_and_scene() -> void:
	GameState.new_game()
	var stats := GameState.effective_hero_stats("kong")
	_check(RULES.critical_chance(stats) == 9 and RULES.dodge_chance(stats) == 6
		and RULES.flee_chance(stats) == 50, "unmodified Kong stats")
	var ring := str(DataDB.original_item_target(88).get("target_id", ""))
	GameState.equipment_bag[ring] = 1
	_check(GameState.equip_item("kong", ring).get("ok", false), "equip original #88")
	stats = GameState.effective_hero_stats("kong")
	_check(RULES.critical_chance(stats) == 89, "original ring raises Kong to 89%")
	await _check_status_labels(["暴击率  89%", "闪避率  6%", "逃跑率  50%"])

	var battle := BATTLE.instantiate()
	battle.setup("gate-patrol", {"battle_seed": 147, "pacing": 0.05})
	add_child(battle)
	battle.finished = true
	var actor: Dictionary = battle.allies[0]
	var target: Dictionary = battle.enemies[0]
	_check(RULES.critical_chance(actor) == 89, "battle entry and status panel share its chance")
	actor.atk = 100
	target.def = 10
	target.hp = 400
	target.max_hp = 500
	target.dodge = -1
	# Choose a fixed seed whose second draw is 75..88. The old 75% cap
	# would give a normal strike in this exact ordinary attack.
	var edge_seed := -1
	for n in range(2000):
		var probe := RULES.new_rng(n)
		probe.randi_range(0, 99)
		var roll := probe.randi_range(0, 99)
		if roll >= 75 and roll < 89:
			edge_seed = n
			break
	_check(edge_seed >= 0, "found a deterministic roll between 75 and 88")
	battle._rng.seed = edge_seed
	await battle._perform_attack(actor, {"target_uid": target.uid})
	_check(target.hp == 76, "battle heavy strike succeeds above 75%")
	target.dodge = 99
	target.hp = 50
	target.mdef = 13
	target.resistances = {"fire": 110}
	actor.mag = 100
	var before: int = battle._rng.state
	await battle._resolve_damage_skill(actor, DataDB.skills["fire-star"], target.uid)
	_check(target.hp == 58 and battle._rng.state == before, "real spell bypasses 100% dodge, absorbs and never rolls")
	actor.hp = 400
	actor.max_hp = 500
	actor.max_mp = 5
	actor.mp = 5
	for ally in battle.allies:
		if ally.uid != actor.uid:
			ally.hp = 0
	target.ai = {}
	target.mp = 99
	target.max_mp = 99
	actor.def = 101
	actor.mdef = 101
	target.moves = [_original_move(136)]
	await battle._perform_enemy_turn(target)
	_check(RULES.effective_def(actor) == 82 and RULES.effective_mdef(actor) == 82, "#136 applies -18% to both defense stats")
	battle._apply_skill_status(actor, DataDB.skills["iron-wall"], 3, 1.0)
	_check(RULES.effective_def(actor) == 129 and RULES.effective_mdef(actor) == 82,
		"Iron Wall overwrites only the physical defense slot")
	await battle._tick_turn_start(actor)
	_check(RULES.effective_def(actor) == 129 and RULES.effective_mdef(actor) == 82,
		"a target turn must not decrement original effects")
	battle._tick_source_round()
	battle._tick_source_round()
	_check(RULES.effective_def(actor) == 101 and RULES.effective_mdef(actor) == 82,
		"expired replacement must not revive the older physical-defense debuff")
	battle._tick_source_round()
	_check(RULES.effective_mdef(actor) == 101, "3-round Sunder expires")
	target.moves = [_original_move(128)]
	actor.hp = 400
	await battle._perform_enemy_turn(target)
	_check(RULES.effective_atk(actor) == 80 and RULES.effective_mag(actor) == 80, "#128 weakens ATK and MAG")
	target.moves = [_original_move(143)]
	await battle._perform_enemy_turn(target)
	_check(actor.mp == 4, "original enemy MP drain floors 30% of 5 to one")
	battle.queue_free()
	await get_tree().process_frame

	var amulet := str(DataDB.original_item_target(87).get("target_id", ""))
	GameState.equipment_bag[amulet] = 1
	_check(GameState.equip_item("kong", amulet).get("ok", false), "equip original #87")
	_check(RULES.dodge_chance(GameState.effective_hero_stats("kong")) == 51, "45 flat dodge plus base 5 and inclusive roll")
	await _check_status_labels(["暴击率  9%", "闪避率  51%"])
	for item in [[77, 29, 26, 50], [78, 9, 6, 80], [80, 34, 6, 50], [150, 39, 6, 50]]:
		var accessory := str(DataDB.original_item_target(item[0]).get("target_id", ""))
		GameState.equipment_bag[accessory] = 1
		_check(GameState.equip_item("kong", accessory).get("ok", false), "equip original #" + str(item[0]))
		stats = GameState.effective_hero_stats("kong")
		_check([RULES.critical_chance(stats), RULES.dodge_chance(stats), RULES.flee_chance(stats)] == item.slice(1),
			"source stat values for equipment #" + str(item[0]))
	var asura := GameState.effective_hero_stats_for("asura", GameState.new_hero_state("asura"))
	_check(asura.mag == 280 and asura.spd == 148, "Asura equipment sums percentages then truncates")
	var cursed_mp := GameState.new_hero_state("kong", -1, false)
	cursed_mp.equipment = {"relic": DataDB.original_item_target(79).target_id}
	_check(GameState.effective_hero_stats_for("kong", cursed_mp).mp == 3, "85% reduction uses truncation instead of nearest integer")


func _skill_hit_rules() -> void:
	GameState.new_game()
	var battle := BATTLE.instantiate()
	battle.setup("gate-patrol", {"battle_seed": 92, "pacing": 0.05})
	add_child(battle)
	battle.finished = true
	var ally: Dictionary = battle.allies[0]
	ally.atk = 100
	ally.crit = 0
	ally.crit_bonus = 0
	for enemy: Dictionary in battle.enemies:
		enemy.hp = 600
		enemy.max_hp = 600
		enemy.def = 10
		enemy.dodge = 99
		enemy.resistances = {}
	await battle._perform_attack(ally, {"target_uid": battle.enemies[0].uid})
	_check(battle.enemies[0].hp == 600, "100% enemy dodge still stops a player basic attack")
	await battle._resolve_damage_skill(ally, {"kind": "physical", "target": "all-enemies", "hits": 2}, "")
	for enemy: Dictionary in battle.enemies:
		_check(enemy.hp == 384, "both physical skill hits land on every 100%-dodge target")

	for actor: Dictionary in battle.allies:
		actor.hp = 600
		actor.max_hp = 600
		actor.def = 10
		actor.dodge = 99
		actor.resistances = {}
	var caster: Dictionary = battle.enemies[0]
	caster.atk = 100
	caster.crit = 0
	caster.ai = {"sequence": ["攻击"]}
	caster.moves = DataDB.enemies["orig-water-bean"].moves
	await battle._perform_enemy_turn(caster)
	_check(battle.allies.all(func(actor): return actor.hp == 600),
		"a scripted enemy basic attack still misses against 100% dodge")

	caster.ai = {"sequence": ["重剑突刺"]}
	caster.moves = DataDB.enemies["blood-knight"].moves
	await battle._perform_enemy_turn(caster)
	_check(battle.allies.any(func(actor): return actor.hp < 600),
		"the Blood Knight's physical skill bypasses dodge")
	for actor: Dictionary in battle.allies:
		actor.hp = 600
	caster.ai = {"sequence": ["大地震荡"]}
	caster.moves = DataDB.enemies["alchemy-golem"].moves
	await battle._perform_enemy_turn(caster)
	_check(battle.allies.all(func(actor): return actor.hp == 504),
		"the Alchemy Golem's physical area skill hits all allies")
	battle.queue_free()
	await get_tree().process_frame


func _enemy_mp_limit() -> void:
	GameState.new_game()
	var battle := BATTLE.instantiate()
	battle.setup("orig-water-a", {"battle_seed": 71, "pacing": 0.05})
	add_child(battle)
	battle.finished = true
	var enemy: Dictionary = battle.enemies[0]
	_check(enemy.id == "orig-water-bean" and enemy.mp == 9 and enemy.max_mp == 9,
		"water bean must start with its original maximum MP")
	enemy.ai = {"sequence": ["治疗术"]}
	for i in range(3):
		enemy.hp = 1
		await battle._perform_enemy_turn(enemy)
		_check(enemy.hp == 46 and enemy.mp == 6 - i * 3,
			"original healing must spend 3 MP each time")
	for ally in battle.allies:
		ally.dodge = -1
		ally.hp = 400
		ally.max_hp = 400
	enemy.hp = 1
	await battle._perform_enemy_turn(enemy)
	_check(enemy.hp == 1 and enemy.mp == 0 and battle.allies.any(func(a): return a.hp < 400),
		"water bean at zero MP must use a normal attack instead of a fourth heal")
	for ally in battle.allies:
		ally.hp = 400
		ally.dodge = 99
	await battle._perform_enemy_turn(enemy)
	_check(battle.allies.all(func(ally): return ally.hp == 400),
		"a skill replaced for insufficient MP remains a dodgeable normal attack")
	battle.queue_free()
	await get_tree().process_frame


func _original_move(source: int) -> Dictionary:
	for enemy: Dictionary in DataDB.enemies.values():
		for move: Dictionary in enemy.get("moves", []):
			if int(move.get("originalSkillId", -1)) == source:
				return move
	_check(false, "no enemy move for source #" + str(source))
	return {}


func _check_status_labels(expected: Array) -> void:
	var menu := MENU.new()
	add_child(menu)
	menu.open_menu()
	menu._selected_id = "kong"
	menu._layer = menu.LAYER_STATUS
	menu._refresh()
	var labels := menu._content_box.find_children("*", "Label", true, false)
	for label: String in expected:
		_check(labels.any(func(node): return node.text == label), "missing exact status label " + label)
	menu.queue_free()
	await get_tree().process_frame


func _check(condition: bool, message: String) -> void:
	if not condition:
		errors.append(message)
