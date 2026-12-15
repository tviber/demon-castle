extends RefCounted

const FAIRY := preload("res://assets/characters/npc/fairy-guide-portrait.png")
const HUES := {"fairy-green": 0.38, "fairy-orange": 0.075, "fairy-red": 0.98, "fairy-violet": 0.77}
const SPEAKING_NPCS := {
	12: "angel", 15: "magic-elder", 16: "dark-angel",
}
const FAIRIES := {17: "fairy-blue", 18: "fairy-green", 19: "fairy-orange", 20: "fairy-red"}
const PALETTE := preload("res://assets/ui/frames/fairy-portrait-palette.gdshader")
static var _palettes: Dictionary = {}


static func npc_actor(npc: Dictionary) -> String:
	var art := int(npc.get("visual_art", npc.get("art", -1)))
	if MissionDirector.HEROES.has(art):
		return MissionDirector.HEROES[art]
	if art == 20 and npc.get("service") == "magic":
		return "fairy-violet"
	return FAIRIES.get(art, SPEAKING_NPCS.get(art, ""))


static func load_portrait(id: String) -> Texture2D:
	if id.is_empty():
		return null
	if id.begins_with("fairy-"):
		return FAIRY
	for path in [
		"res://assets/characters/%s/portrait.png" % id,
		"res://assets/characters/npc/%s-portrait.png" % id,
		"res://assets/enemies/%s.tres" % id,
		"res://assets/enemies/%s.png" % id,
	]:
		if ResourceLoader.exists(path):
			return load(path)
	return null


static func palette(id: String) -> ShaderMaterial:
	if not HUES.has(id):
		return null
	if not _palettes.has(id):
		var material := ShaderMaterial.new()
		material.shader = PALETTE
		material.set_shader_parameter("target_hue", HUES[id])
		_palettes[id] = material
	return _palettes[id]
