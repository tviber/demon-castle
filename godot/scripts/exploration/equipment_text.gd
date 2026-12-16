extends RefCounted

const ELEMENT_LABELS := {"fire": "炎", "ice": "冰", "lightning": "雷", "holy": "光"}
const STAT_LABELS := {
	"hp": "生命", "mp": "魔力", "atk": "攻击", "def": "防御",
	"mag": "魔攻", "mdef": "魔防", "spd": "速度", "luck": "幸运",
}
const PERCENT_LABELS := {"crit": "暴击加成", "dodge": "闪避加成", "flee": "逃跑加成"}


static func describe(piece: Dictionary) -> String:
	var parts: PackedStringArray = []
	var bonus: Dictionary = piece.get("bonus", {})
	for key in bonus:
		var value := int(bonus[key])
		if value == 0:
			continue
		var stat := str(key)
		var percentage := stat.ends_with("_pct") or PERCENT_LABELS.has(stat)
		var label := str(PERCENT_LABELS.get(stat, STAT_LABELS.get(stat.trim_suffix("_pct"), "")))
		if stat == "hp_pct" or stat == "mp_pct":
			label += "上限"
		if not label.is_empty():
			parts.append("%s %+d%s" % [label, value, "%" if percentage else ""])
	var elements: PackedStringArray = []
	for key in piece.get("elements", []):
		if ELEMENT_LABELS.has(key):
			elements.append(ELEMENT_LABELS[key])
	var description := str(piece.get("description", "")).strip_edges()
	if not elements.is_empty():
		parts.append("/".join(elements) + "属性")
	elif description.contains("全属性"):
		parts.append("全属性")
	if int(piece.get("wielderClass", 0)) == 3:
		parts.append("阿修罗专用")
	return "  ".join(parts) if not parts.is_empty() else description
