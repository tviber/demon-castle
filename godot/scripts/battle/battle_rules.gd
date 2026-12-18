extends RefCounted

const STATUS_NAMES := {
	"burn": "灼烧",
	"weaken": "虚弱",
	"might": "战意",
	"focus": "魔力",
	"shield": "护盾",
	"iron_wall": "铁壁",
	"crystal_wall": "水晶墙",
	"haste": "加速",
	"chill": "霜缓",
	"sunder": "破防",
}

const ELEMENT_NAMES := {
	"physical": "物理",
	"ice": "冰霜",
	"fire": "火焰",
	"holy": "神圣",
	"dark": "暗影",
	"arcane": "奥术",
	"lightning": "雷电",
	"neutral": "无属性",
	"all": "全属性",
}


static func display_statuses(unit: Dictionary) -> Dictionary:
	var legacy: Dictionary = unit.get("statuses", {})
	var slots: Dictionary = unit.get("source_status_slots", {})
	if slots.is_empty():
		return legacy
	var visible := legacy.duplicate()
	for effect: Dictionary in slots.values():
		visible[effect.id] = maxi(int(visible.get(effect.id, 0)), int(effect.turns))
	return visible


static func status_value(unit: Dictionary, status_id: String) -> int:
	return int(display_statuses(unit).get(status_id, 0))


static func _legacy_status_value(unit: Dictionary, status_id: String) -> int:
	var statuses: Dictionary = unit.get("statuses", {})
	return int(statuses.get(status_id, 0))


static func apply_source_status(unit: Dictionary, source: Dictionary) -> void:
	var slots: Dictionary = unit.get("source_status_slots", {})
	for stat: String in source.modifiers:
		# A source effect replaces the slot for this stat only.
		slots[stat] = {"id": source.id, "value": int(source.modifiers[stat]), "turns": int(source.turns)}
	unit["source_status_slots"] = slots


static func tick_source_status(unit: Dictionary) -> void:
	var slots: Dictionary = unit.get("source_status_slots", {})
	for stat: String in slots.keys():
		var effect: Dictionary = slots[stat]
		effect.turns -= 1
		if effect.turns <= 0:
			slots.erase(stat)


static func _source_effect(unit: Dictionary, stat: String) -> Dictionary:
	var slots: Dictionary = unit.get("source_status_slots", {})
	return slots.get(stat, {})


static func effective_atk(unit: Dictionary) -> float:
	var value := int(unit.get("atk", 0))
	var source := _source_effect(unit, "atk")
	if not source.is_empty():
		return float(value * (100 + int(source.value)) / 100)
	# 魂 raises physical attack only (original effect [6,2,30,3]).
	if _legacy_status_value(unit, "might") > 0:
		value = value * 130 / 100
	if _legacy_status_value(unit, "weaken") > 0:
		value = value * 80 / 100
	return float(value)


static func effective_mag(unit: Dictionary) -> float:
	var value := int(unit.get("mag", 0))
	var source := _source_effect(unit, "mag")
	if not source.is_empty():
		return float(value * (100 + int(source.value)) / 100)
	# 狂暴 / 热血 raise magic only (original effect [7,2,30,3]).
	if _legacy_status_value(unit, "focus") > 0:
		value = value * 130 / 100
	if _legacy_status_value(unit, "weaken") > 0:
		value = value * 80 / 100
	return float(value)


static func effective_def(unit: Dictionary) -> float:
	var value := int(unit.get("def", 0))
	var source := _source_effect(unit, "def")
	if not source.is_empty():
		return float(value * (100 + int(source.value)) / 100)
	if _legacy_status_value(unit, "shield") > 0:
		value = value * 145 / 100
	if _legacy_status_value(unit, "iron_wall") > 0:
		value = value * 128 / 100
	if _legacy_status_value(unit, "sunder") > 0:
		value = value * 85 / 100
	return float(value)


static func effective_mdef(unit: Dictionary) -> float:
	var value := int(unit.get("mdef", unit.get("def", 0)))
	var source := _source_effect(unit, "mdef")
	if not source.is_empty():
		return float(value * (100 + int(source.value)) / 100)
	if _legacy_status_value(unit, "shield") > 0:
		value = value * 145 / 100
	if _legacy_status_value(unit, "crystal_wall") > 0:
		value = value * 128 / 100
	if _legacy_status_value(unit, "sunder") > 0:
		value = value * 85 / 100
	return float(value)


static func effective_spd(unit: Dictionary) -> float:
	var value := int(unit.get("spd", 0))
	if _legacy_status_value(unit, "haste") > 0:
		value = value * 128 / 100
	if _legacy_status_value(unit, "chill") > 0:
		value = value * 72 / 100
	return float(value)


# One seed per encounter. Standalone rule probes may also use a seeded global source.
static func new_rng(initial_seed: int = randi()) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = initial_seed
	return rng


# All probabilities are integer percentages from the original property
# table. Ordinary attacks roll 0..99, then compare strict > / < respectively.
static func dodge_chance(unit: Dictionary) -> int:
	return clampi(int(unit.get("dodge", 0)) + int(unit.get("dodge_bonus", 0)) + 1, 0, 100)


static func critical_chance(unit: Dictionary) -> int:
	var focus := int(_source_effect(unit, "crit").get("value", 0))
	return clampi(int(unit.get("crit", 0)) + int(unit.get("crit_bonus", 0)) + focus, 0, 100)


static func flee_chance(unit: Dictionary) -> int:
	return clampi(int(unit.get("flee", 0)) + int(unit.get("flee_bonus", 0)), 0, 100)


static func roll_percent(rng: RandomNumberGenerator, percentage: int) -> bool:
	return rng.randi_range(0, 99) < percentage


static func calculate_attack_damage(attacker: Dictionary, defender: Dictionary, rng: RandomNumberGenerator = new_rng()) -> Dictionary:
	if roll_percent(rng, dodge_chance(defender)):
		return {"amount": 0, "critical": false, "missed": true}
	return _physical_damage(attacker, defender, 1.0, rng)


static func calculate_skill_damage(attacker: Dictionary, defender: Dictionary, power: float, magic: bool, rng: RandomNumberGenerator = new_rng(), source_element := "") -> Dictionary:
	if magic:
		var resistances: Dictionary = defender.get("resistances", {})
		# m.java::a(m,ad): multiply and divide in source order. Spell hits
		# never consume the basic-attack hit, critical, or low-damage rolls.
		var scaled_mag := int(effective_mag(attacker)) * roundi(power * 100.0) * 120 / 100
		var raw := maxi(1, (scaled_mag - int(effective_mdef(defender)) * 144) / 100)
		return {"amount": raw - raw * int(resistances.get(source_element, 0)) / 100, "critical": false}

	return _physical_damage(attacker, defender, power, rng)


static func _physical_damage(attacker: Dictionary, defender: Dictionary, power: float, rng: RandomNumberGenerator) -> Dictionary:
	var resistances: Dictionary = defender.get("resistances", {})
	var critical := roll_percent(rng, critical_chance(attacker))
	# i.java passes 3 for a player's heavy strike, 2 for an enemy's.
	var multiple := (2 if attacker.get("kind", "ally") == "enemy" else 3) if critical else 1
	var offense := int(effective_atk(attacker) * power)
	var raw := (offense - int(effective_def(defender))) * 12 * multiple / 10
	if raw <= 1:
		raw = rng.randi_range(1, 3)
	# Each equipped element contributes against the same pre-resistance
	# damage, not against the result of the previous element.
	var amount := raw
	for element in attacker.get("attack_elements", []):
		amount -= raw * int(resistances.get(element, 0)) / 100
	return {"amount": amount, "critical": critical}


static func pick_enemy_move(enemy: Dictionary, moves: Array, rng: RandomNumberGenerator = new_rng()) -> Dictionary:
	var available: Array[Dictionary] = []
	for raw_move in moves:
		var move: Dictionary = raw_move
		var kind := str(move.get("kind", "physical"))
		if kind == "buff":
			var status_id := str(move.get("status", ""))
			if not status_id.is_empty() and status_value(enemy, status_id) > 0:
				continue
		elif kind == "heal":
			var ratio := float(enemy.get("hp", 0)) / float(maxi(1, int(enemy.get("max_hp", 1))))
			if ratio >= 0.55:
				continue
		available.append(move)
	if available.is_empty():
		for raw_move in moves:
			available.append(raw_move)
	var total_weight := 0.0
	for move in available:
		total_weight += maxf(0.01, float(move.get("weight", 1.0)))
	var roll := rng.randf() * total_weight
	for move in available:
		roll -= maxf(0.01, float(move.get("weight", 1.0)))
		if roll <= 0.0:
			return move
	return available[available.size() - 1]


static func empty_rewards() -> Dictionary:
	return {
		"xp": 0,
		"gold": 0,
		"items": {},
		"equipment": [],
		"levels": [],
		"applied": false,
	}


static func collect_rewards(enemies: Array[Dictionary], known_items: Dictionary, known_equipment: Dictionary, rng: RandomNumberGenerator = new_rng()) -> Dictionary:
	var xp := 0
	var gold := 0
	var items: Dictionary = {}
	var equipment: Array[String] = []
	for enemy in enemies:
		xp += int(enemy.get("xp", 0))
		gold += int(enemy.get("gold", 0))
		var definition: Dictionary = enemy.get("definition", {})
		collect_definition_drops(definition, items, equipment, known_items, known_equipment, rng)
	return {
		"xp": xp,
		"gold": gold,
		"items": items,
		"equipment": equipment,
	}


static func collect_definition_drops(
	definition: Dictionary,
	items: Dictionary,
	equipment: Array[String],
	known_items: Dictionary,
	known_equipment: Dictionary,
	rng: RandomNumberGenerator = new_rng()
) -> void:
	var raw_drops: Variant = definition.get("drops", definition.get("loot", {}))
	if raw_drops is Array:
		for raw_entry in raw_drops:
			if not (raw_entry is Dictionary):
				continue
			var entry: Dictionary = raw_entry
			var chance := clampi(roundi(float(entry.get("chance", 1.0)) * 100.0), 0, 100)
			if not roll_percent(rng, chance):
				continue
			var item_id := str(entry.get("item", entry.get("id", "")))
			var amount := maxi(0, int(entry.get("amount", 1)))
			if known_items.has(item_id) and amount > 0:
				items[item_id] = int(items.get(item_id, 0)) + amount
			elif known_equipment.has(item_id) and amount > 0:
				for _index in range(amount):
					equipment.append(item_id)
	elif raw_drops is Dictionary:
		var drops: Dictionary = raw_drops
		if drops.has("items") or drops.has("equipment"):
			var drop_items: Dictionary = drops.get("items", {})
			for item_id_variant in drop_items.keys():
				var item_id := str(item_id_variant)
				var amount := maxi(0, int(drop_items[item_id_variant]))
				if not known_items.has(item_id) or amount <= 0:
					continue
				var chance := clampf(float(drops.get("chance", 1.0)), 0.0, 1.0)
				if rng.randf() <= chance:
					items[item_id] = int(items.get(item_id, 0)) + amount
			var drop_equipment: Array = drops.get("equipment", [])
			for equipment_id_variant in drop_equipment:
				var equipment_id := str(equipment_id_variant)
				if known_equipment.has(equipment_id):
					equipment.append(equipment_id)
		else:
			for item_id_variant in drops.keys():
				var item_id := str(item_id_variant)
				var amount := maxi(0, int(drops[item_id_variant]))
				if known_items.has(item_id) and amount > 0:
					items[item_id] = int(items.get(item_id, 0)) + amount


static func enemy_color(enemy_id: String) -> String:
	match enemy_id:
		"bone-knight", "boss-bone-sentinel":
			return "#aeb7c9"
		"gargoyle":
			return "#b79a73"
		"wraith":
			return "#9d88c8"
		"mirror-knight", "boss-william":
			return "#7d9ec7"
		"ember-gargoyle", "boss-fire-apostle":
			return "#e4884f"
		"abyss-wraith":
			return "#6f79b8"
		"boss-ice-apostle":
			return "#72b7d2"
		"boss-dracula":
			return "#b95168"
		_:
			return "#c78a78"


static func element_color(element: String) -> Color:
	match element:
		"ice":
			return Color("#75c9e6")
		"fire":
			return Color("#ef8a4c")
		"holy":
			return Color("#f2cd67")
		"dark":
			return Color("#a481d0")
		"arcane", "lightning", "neutral":
			return Color("#73b9dd")
		"all":
			return Color("#f2cd67")
		_:
			return Color("#f2b35e")
