extends RefCounted

# Original say/choose argument 2 selects face/<number>.png. 0 omits art;
# 21..26 are combat HUD sprites, not alternate dialogue portraits.
const ORIGINAL_FACES := {
	1: "kong", 2: "helen", 3: "william", 4: "simpe", 5: "barbara", 6: "asura",
	11: "boss-dracula",
}


static func original_actor(face_id: int) -> String:
	return ORIGINAL_FACES.get(face_id, "")


static func original_speaker(actor: String) -> String:
	if actor == "boss-dracula":
		return "德古拉"
	return str(DataDB.characters.get(actor, {}).get("name", ""))


static func load_portrait(id: String) -> Texture2D:
	if ORIGINAL_FACES.values().has(id):
		return load("res://assets/characters/%s/portrait.png" % id)
	# Keep bespoke legacy CGI appearances; original script faces always use the whitelist.
	if id.is_empty() or id.begins_with("fairy-"):
		return null
	for path in ["res://assets/enemies/%s.tres" % id, "res://assets/enemies/%s.png" % id]:
		if ResourceLoader.exists(path):
			return load(path)
	return null
