extends RefCounted

const SPEAKING_NPCS := {
	12: "angel", 15: "magic-elder", 16: "dark-angel",
}
const FAIRIES := {17: "fairy-blue", 18: "fairy-green", 19: "fairy-orange", 20: "fairy-red"}


static func npc_actor(npc: Dictionary) -> String:
	var art := int(npc.get("visual_art", npc.get("art", -1)))
	if MissionDirector.HEROES.has(art):
		return MissionDirector.HEROES[art]
	if art == 20 and npc.get("service") == "magic":
		return "fairy-violet"
	return FAIRIES.get(art, SPEAKING_NPCS.get(art, ""))


static func load_portrait(id: String) -> Texture2D:
	# Fairy speaker IDs remain useful to scripts; their dialogue is text-only.
	if id.is_empty() or id.begins_with("fairy-"):
		return null
	for path in [
		"res://assets/characters/%s/portrait.png" % id,
		"res://assets/characters/npc/%s-portrait.png" % id,
		"res://assets/enemies/%s.tres" % id,
		"res://assets/enemies/%s.png" % id,
	]:
		if ResourceLoader.exists(path):
			return load(path)
	return null
