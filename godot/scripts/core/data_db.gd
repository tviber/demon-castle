extends Node

var data: Dictionary = {}
var rooms_walk: Dictionary = {}
var _room_by_scene: Dictionary[int, String] = {}
var original_chests: Dictionary = {}
var characters: Dictionary = {}
var character_order: Array = []
var equipment: Dictionary = {}
var items: Dictionary = {}
var skills: Dictionary = {}
var enemies: Dictionary = {}
var encounters: Dictionary = {}
var battle_backgrounds: Dictionary = {}
var areas: Dictionary = {}
var story: Dictionary = {}
var original_services: Dictionary = {}
var missions: Dictionary = {}
var character_animations: Dictionary = {}
var enemy_animations: Dictionary = {}


# ResourceLoader only retains resources while in use. Keep recent room and
# formation art alive across scene changes, charging full sheets (not regions).
const ART_BUDGET := 88 * 1024 * 1024
var _recent_art: Dictionary[String, Texture2D] = {}
var _art_bytes := 0
var _final_maze_geometry_cache: Dictionary = {}
var _final_maze_geometry: Dictionary = {}
var _scene_play_rules: Dictionary = {}
var _time_maze_fight_rules: Dictionary = {}


func _notification(what: int) -> void:
	if what == NOTIFICATION_OS_MEMORY_WARNING:
		_recent_art.clear()
		_art_bytes = 0


func _texture_bytes(texture: Texture2D) -> int:
	if texture is AtlasTexture:
		texture = texture.atlas
	return texture.get_width() * texture.get_height() * 4


func scene_art(path: String) -> Texture2D:
	var texture: Texture2D = _recent_art.get(path)
	if texture != null:
		_recent_art.erase(path)
	else:
		if path.is_empty() or not ResourceLoader.exists(path):
			return null
		texture = load(path) as Texture2D
		if texture == null:
			return null
		var bytes := _texture_bytes(texture)
		if bytes > ART_BUDGET:
			return texture
		_art_bytes += bytes
		while _art_bytes > ART_BUDGET:
			var oldest: String = _recent_art.keys()[0]
			_art_bytes -= _texture_bytes(_recent_art[oldest])
			_recent_art.erase(oldest)
	_recent_art[path] = texture
	return texture


func final_maze_patches(scene: int) -> Array:
	if scene < 60 or scene >= 91:
		return []
	if _final_maze_geometry.is_empty():
		_final_maze_geometry = _load_json("res://data/final_maze_geometry.json")
	var patterns: Dictionary = _final_maze_geometry.get("patterns", {})
	var scenes: Dictionary = _final_maze_geometry.get("scenes", {})
	var patches: Array = []
	for edge in scenes.get(str(scene), []):
		patches.append_array(patterns.get(edge, []))
	return patches


var _items_by_source := {}
var _skills_by_source := {}
var _enemy_paths := {}
var missions_by_scene := {}


func _index_catalog() -> void:
	for kind in ["item", "equipment"]:
		var definitions := items if kind == "item" else equipment
		for target in definitions:
			var source := int(definitions[target].get("originalItemId", 0))
			if source > 0 and not _items_by_source.has(source):
				_items_by_source[source] = {"target_id": target, "kind": kind, "confidence": "exact"}
	for id in skills:
		var source := int(skills[id].get("originalSkillId", -1))
		if source >= 0 and not _skills_by_source.has(source):
			_skills_by_source[source] = id
	for mission_data in missions.values():
		for command in mission_data.get("completes", []):
			var scene := int(command.get("scene", -1))
			if not missions_by_scene.has(scene):
				missions_by_scene[scene] = []
			missions_by_scene[scene].append({"id": mission_data.id, "command": command})
	for records in missions_by_scene.values():
		records.sort_custom(func(a, b): return int(a.command.command_index) < int(b.command.command_index))


static func is_key_item(definition: Dictionary) -> bool:
	return int(definition.get("originalItemId", -1)) in [18, 20, 21, 22, 37, 38, 39]


func _ready() -> void:
	data = _load_json("res://data/game_data.json")
	rooms_walk = _load_json("res://data/rooms_walk.json").get("rooms", {})
	for room_id in rooms_walk:
		for scene in rooms_walk[room_id].get("source_scenes", []):
			_room_by_scene[int(scene)] = room_id
	characters = data.get("characters", {})
	character_order = data.get("characterOrder", [])
	equipment = data.get("equipment", {})
	items = data.get("items", {})
	skills = data.get("skills", {})
	enemies = data.get("enemies", {})
	encounters = data.get("encounters", {})
	battle_backgrounds = _load_json("res://data/battle_backgrounds.json")
	areas = data.get("areas", {})
	story = data.get("story", {})
	original_services = _load_json("res://data/original_services.json")
	if FileAccess.file_exists("res://data/missions.json"):
		missions = _load_json("res://data/missions.json").get("missions", {})
	if FileAccess.file_exists("res://data/original_chests.json"):
		original_chests = _load_json("res://data/original_chests.json")
	character_animations = _load_json("res://assets/characters/animations.json")
	enemy_animations = _load_json("res://assets/enemies/animations.json")
	_index_catalog()
	_apply_time_maze_rules()
	_apply_original_chest_interactables()
	_ensure_input_actions()


func _load_json(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Could not load JSON: " + path)
		return {}
	var parser := JSON.new()
	if parser.parse(text) != OK:
		push_error("%s:%d: %s" % [path, parser.get_error_line(), parser.get_error_message()])
		return {}
	if parser.data is Dictionary:
		return parser.data
	push_error("Invalid JSON dictionary: " + path)
	return {}


func room(room_id: String, scene := -1) -> Dictionary:
	var raw: Variant = rooms_walk.get(room_id, {})
	if not raw is Dictionary or raw.is_empty():
		return {}
	var room_data: Dictionary = raw.duplicate(true)
	if scene < 0 and room_id != GameState.current_room:
		return room_data
	var active_scene := scene if _scene_in_room(room_data, scene) else active_scene_for_room(room_id)
	room_data["_source_scene"] = active_scene
	var play_rules := scene_play_rules(active_scene)
	if play_rules.has("randomEncounter"):
		room_data["randomEncounter"] = play_rules["randomEncounter"]
		room_data["encounters"] = [] # use the source scene's table, not the map fallback
	# Arrival validation may run before the room has been drawn. Derive
	# collisions from the same source variant as the visual maze tiles.
	if active_scene >= 60 and active_scene < 91:
		if not _final_maze_geometry_cache.has(active_scene):
			var blocked := {}
			var patches := final_maze_patches(active_scene)
			for cell in patches:
				if bool(cell[3]):
					blocked[Vector2i(int(cell[0]), int(cell[1]))] = true
			_final_maze_geometry_cache[active_scene] = {"blocked": blocked, "patches": patches}
		room_data["geometry"] = _final_maze_geometry_cache[active_scene]
	var interactables: Array = []
	for value in room_data.get("interactables", []):
		if not (value is Dictionary):
			continue
		var source_scene := int(value.get(
			"originalSourceScene", value.get("source_scene", value.get("scene", -1))
		))
		if source_scene > 0 and source_scene != active_scene:
			continue
		interactables.append(value)
	room_data["interactables"] = interactables
	var event: Variant = room_data.get("event", {})
	if event is Dictionary and not (event as Dictionary).is_empty():
		var event_scene := int((event as Dictionary).get("originalSourceScene", -1))
		if event_scene > 0 and event_scene != active_scene:
			room_data["event"] = {}
	return room_data


func scene_play_rules(scene: int) -> Dictionary:
	return _scene_play_rules.get(str(scene), {})


func time_maze_fight_rules(scene: int) -> Dictionary:
	return _time_maze_fight_rules.get(str(scene), {})


func manual_save_allowed() -> bool:
	return bool(scene_play_rules(active_scene_for_room(GameState.current_room)).get("manual_save", true))


func room_display_name(room_id: String) -> String:
	var room_data: Dictionary = rooms_walk.get(room_id, {})
	var rules := scene_play_rules(active_scene_for_room(room_id))
	var original := str(rules.get("name", room_data.get("original_name", ""))).strip_edges()
	if not original.is_empty():
		return original
	return str(room_data.get("name", room_id))


func mission(mission_id: String) -> Dictionary:
	var missions_value: Variant = missions.get(mission_id, {}) if missions is Dictionary else {}
	return missions_value if missions_value is Dictionary else {}


func battle_map_asset(map_id: int) -> Dictionary:
	return battle_backgrounds.get("source", {}).get("assets", {}).get(str(map_id), {})


func battle_map_background(map_id: int) -> String:
	var path := str(battle_map_asset(map_id).get("image", "")).replace("godot/", "res://")
	return path if not path.is_empty() and ResourceLoader.exists(path) else ""


func battle_stage(encounter_id: String, area_id: String, options: Dictionary) -> Dictionary:
	var encounter: Dictionary = encounters.get(encounter_id, {})
	var room_id := str(options.get("room_id", encounter.get("room_id", GameState.current_room)))
	var scene_id := int(options.get("source_scene", -1))
	var map_id := int(options.get("battle_map_id", 0))
	var scripted := bool(options.get("boss", encounter.get("boss", false))) or options.has("party_override") or options.has("encounter")
	# Cutscenes can start fights in a different room before moving the player.
	# World encounters, in contrast, must use the active variant of the room.
	if scene_id <= 0 and not scripted:
		scene_id = active_scene_for_room(room_id)
	if map_id <= 0:
		map_id = encounter_battle_map_id(encounter_id, room_id, scene_id)
	if map_id <= 0:
		if scene_id <= 0:
			scene_id = active_scene_for_room(room_id)
		map_id = scene_battle_map_id(scene_id, scripted)
	var path := battle_map_background(map_id)
	if not path.is_empty():
		return {"path": path, "focus_y": float(battle_map_asset(map_id).get("focus_y", 0.5))}
	for candidate in [options.get("background", ""), rooms_walk.get(room_id, {}).get("background", "")]:
		if not str(candidate).is_empty() and ResourceLoader.exists(str(candidate)):
			return {"path": str(candidate), "focus_y": 0.5}
	return {"path": battle_background(area_id), "focus_y": 0.5}


func scene_battle_map_id(scene_id: int, scripted: bool) -> int:
	# Do not let an unmatched formation jump to a different room's scenery.
	# A scripted fight and walking enemies may use different stages in one room.
	var choices: Array = battle_backgrounds.get("scenes", {}).get(str(scene_id), [])
	var maps := {}
	for choice in choices:
		if (choice.kind == "fight") == scripted:
			maps[int(choice.battle_map_id)] = true
	if scripted and maps.is_empty():
		return scene_battle_map_id(scene_id, false)
	return int(maps.keys()[0]) if maps.size() == 1 else 0


func encounter_battle_map_id(encounter_id: String, room_id: String, source_scene: int = -1) -> int:
	var encounter_data: Dictionary = encounters.get(encounter_id, {})
	var explicit_map := int(encounter_data.get("battle_map_id", 0))
	if explicit_map > 0:
		return explicit_map
	var encounter_mappings: Dictionary = battle_backgrounds.get("encounters", {})
	var mapping: Dictionary = encounter_mappings.get(encounter_id, {})
	var room_mappings: Dictionary = mapping.get("rooms", {})
	if source_scene <= 0 and room_mappings.has(room_id):
		var scoped: Dictionary = room_mappings[room_id]
		return int(scoped.get("battle_map_id", 0))
	var original_ids: Array[int] = []
	for enemy_id in encounter_data.get("enemies", []):
		var enemy: Dictionary = enemies.get(str(enemy_id), {})
		var original_id := int(enemy.get("originalFighterId", 0))
		if original_id <= 0:
			return 0
		original_ids.append(original_id)
	if original_ids.is_empty():
		return 0
	var room_data: Dictionary = rooms_walk.get(room_id, {})
	var source_map := int(room_data.get("source_map", -1))
	if source_map > 0 or source_scene > 0:
		var scenes: Dictionary = battle_backgrounds.get("scenes", {})
		var exact_maps: Dictionary = {}
		var random_maps: Dictionary = {}
		var keys: Array = [str(source_scene)] if source_scene > 0 else scenes.keys()
		for scene_key in keys:
			for candidate in scenes.get(scene_key, []):
				if source_scene <= 0 and int(candidate.get("source_map", -1)) != source_map:
					continue
				var roster: Array = candidate.get("enemies", [])
				var map_id := int(candidate.get("battle_map_id", 0))
				if map_id <= 0:
					continue
				if str(candidate.get("kind", "")) == "fight":
					if roster.size() == original_ids.size() and _formation_matches(roster, original_ids):
						exact_maps[map_id] = true
				elif original_ids.size() <= 3 and _formation_matches(roster, original_ids):
					random_maps[map_id] = true
		if exact_maps.size() == 1:
			return int(exact_maps.keys()[0])
		if exact_maps.is_empty() and random_maps.size() == 1:
			return int(random_maps.keys()[0])
		if source_scene > 0 or not exact_maps.is_empty() or not random_maps.is_empty():
			return 0
	# Only a source-script match may supply the map away from a verified room.
	for evidence in mapping.get("evidence", []):
		if str(evidence.get("kind", "")) == "fight":
			return int(mapping.get("battle_map_id", 0))
	return int(mapping.get("battle_map_id", 0)) if room_data.is_empty() else 0


func _formation_matches(source_ids: Array, enemy_ids: Array[int]) -> bool:
	var remaining := source_ids.duplicate()
	for enemy_id in enemy_ids:
		var match_index := -1
		for index in range(remaining.size()):
			if int(remaining[index]) == enemy_id:
				match_index = index
				break
		if match_index < 0:
			return false
		remaining.remove_at(match_index)
	return true


func service_room(room_id: String) -> Dictionary:
	var rooms_value: Variant = original_services.get("rooms", {})
	if not (rooms_value is Dictionary):
		return {}
	var service_rooms: Dictionary = rooms_value
	var room_value: Variant = service_rooms.get(room_id, {})
	if room_value is Dictionary:
		var service_room_data: Dictionary = room_value
		return service_room_data
	return {}


func original_npc(npc_id: String) -> Dictionary:
	return original_services.get("npcs", {}).get(npc_id, {})


func original_skill_id(original_id: int) -> String:
	return _skills_by_source.get(original_id, "")


func room_for_original_scene(scene_id: int) -> String:
	return _room_by_scene.get(scene_id, "")


func _scene_in_room(room_data: Dictionary, scene_id: int) -> bool:
	for source in room_data.get("source_scenes", []):
		if int(source) == scene_id:
			return true
	return false


func active_scene_for_room(room_id: String) -> int:
	var raw_room: Variant = rooms_walk.get(room_id, {})
	var room_data: Dictionary = raw_room if raw_room is Dictionary else {}
	var source_scenes: Array = room_data.get("source_scenes", [])
	# Stored scene is valid only for the actual current room and only if
	# that source scene belongs to the room's canonical map.
	var explicit := GameState.current_original_scene
	if room_id == GameState.current_room and _scene_in_room(room_data, explicit):
		return explicit
	for raw_variant in room_data.get("shop_variants", []):
		if raw_variant is Dictionary:
			var requirement: Dictionary = raw_variant.get("requires", {})
			if bool(GameState.meets_requirement(requirement).get("ok", false)):
				return int(raw_variant.get("scene", -1))
	if room_id == "orig-50":
		if GameState.flags.get("original-event-73", false):
			return 107
		if GameState.flags.get("original-event-66", false):
			return 106
		if GameState.flags.get("original-event-55", false):
			return 105
		if GameState.flags.get("original-event-42", false) or GameState.chapter >= 3:
			return 104
	return int(room_data.get("primary_scene", source_scenes[0] if not source_scenes.is_empty() else -1))


func chest_opened(marker: Dictionary) -> bool:
	var chest: Dictionary = marker.get("chest", {})
	var flag := str(chest.get("flag", chest.get("id", "")))
	if not flag.is_empty() and GameState.flags.get(flag, false):
		return true
	if marker.get("type") != "npc":
		return false
	var npc_id := str(marker.get("id", ""))
	var event := int(original_npc(npc_id).get("hide_if_event", -1))
	return bool(GameState.flags.get("npc-used:" + npc_id, false)) or (
		event >= 0 and bool(GameState.flags.get("original-event-%d" % event, false))
	)


func npc_active(room_id: String, marker: Dictionary, scene := -1) -> bool:
	var npc := original_npc(str(marker.get("id", "")))
	if scene < 0:
		scene = active_scene_for_room(room_id)
	if npc.is_empty() or int(npc.get("scene", -1)) != scene:
		return false
	if (bool(npc.get("hidden", false)) or (marker.has("chest") and chest_opened(marker))
			or GameState.flags.get(str(npc.get("legacy_claim_flag", "")), false)):
		return false
	for key in ["show_if_event", "hide_if_event"]:
		if not npc.has(key):
			continue
		var triggered := bool(GameState.flags.get("original-event-%d" % int(npc[key]), false))
		if triggered != (key == "show_if_event"):
			return false
	if bool(npc.get("once", false)) and bool(GameState.flags.get("npc-used:" + str(npc["id"]), false)):
		return false
	return true


func shop_scene_for_room(room_id: String) -> int:
	return active_scene_for_room(room_id)


func shop_stock_for_room(room_id: String, scene_id: int = -1, shop_ref: String = "") -> Dictionary:
	if scene_id < 0:
		scene_id = shop_scene_for_room(room_id)
	var service := service_room(room_id)
	var refs: Array = service.get("shop_refs_by_scene", {}).get(str(scene_id), service.get("shop_refs", []))
	var shops: Dictionary = original_services.get("shops", {})
	if shop_ref.is_empty():
		if refs.size() != 1:
			return {}
		shop_ref = str(refs[0])
	if not refs.has(shop_ref):
		return {}
	var shop: Dictionary = shops.get(shop_ref, {})
	if shop.is_empty() or int(shop.get("source_scene", -1)) != scene_id:
		return {}
	var result := {"items": [], "equipment": [], "item_entries": [], "equipment_entries": [],
		"source": "original_services", "shop_ref": shop_ref, "original_stock_count": 0, "resolved_stock_count": 0}
	var stock: Array = shop.get("stock", [])
	result["original_stock_count"] = stock.size()
	for entry in stock:
		var resolved := original_item_target(entry.get("original_item_id", 0))
		if resolved.is_empty():
			continue
		var target_id := str(resolved.get("target_id", ""))
		var kind := str(resolved.get("kind", ""))
		var equipment_row := kind == "equipment"
		result["equipment" if equipment_row else "items"].append(target_id)
		result["equipment_entries" if equipment_row else "item_entries"].append({
			"target_id": target_id, "kind": kind, "price": maxi(int(entry.get("price", 0)), 0),
			"original_item_id": int(entry.get("original_item_id", 0)), "shop_ref": shop_ref,
			"limit": maxi(int(entry.get("limit", 0)), 0),
		})
		result["resolved_stock_count"] += 1
	return result


func shop_price_for_room(room_id: String, kind: String, target_id: String, scene_id: int = -1, shop_ref: String = "") -> int:
	var stock := shop_stock_for_room(room_id, scene_id, shop_ref)
	var key := "equipment_entries" if kind == "equipment" else "item_entries"
	for entry in stock.get(key, []):
		if str(entry.get("target_id", "")) == target_id:
			return int(entry["price"])
	return -1


func prayers_for_room(room_id: String, refs: Array = []) -> Array:
	var service_rooms := service_room(room_id)
	if service_rooms.is_empty():
		return []
	var prayer_refs_value: Variant = service_rooms.get("prayer_refs", [])
	if not (prayer_refs_value is Array):
		return []
	var prayers_value: Variant = original_services.get("prayers", {})
	if not (prayers_value is Dictionary):
		return []
	var prayers: Dictionary = prayers_value
	var result: Array = []
	for raw_prayer_id in prayer_refs_value:
		var prayer_id := str(raw_prayer_id)
		if not refs.is_empty() and prayer_id not in refs:
			continue
		var prayer_value: Variant = prayers.get(prayer_id, {})
		if not (prayer_value is Dictionary):
			continue
		var prayer: Dictionary = prayer_value.duplicate(true)
		prayer["id"] = prayer_id
		result.append(prayer)
	return result


func original_item_target(original_item_id: Variant) -> Dictionary:
	return _resolve_original_item(original_item_id)


func _apply_time_maze_rules() -> void:
	var table := _load_json("res://data/time_maze.json")
	_scene_play_rules = table.get("scenes", {})
	_time_maze_fight_rules = table.get("fights", {})
	var npcs: Dictionary = table.get("npcs", {})
	var overrides: Dictionary = table.get("repeatable_guards", {})
	var room_data: Dictionary = rooms_walk.get("orig-74", {})
	if room_data.is_empty():
		return
	var interactables: Array = room_data["interactables"]
	var events := interactables + [room_data.get("event", {})]
	for event: Dictionary in events:
		var id := str(event.get("id", ""))
		if overrides.has(id):
			event["visit_group"] = overrides[id]
	for npc: Dictionary in npcs.values():
		# Install the scripted interaction before the chest pass. That pass
		# attaches the artwork and old-save chest flag to the same marker.
		original_services["npcs"][npc["id"]] = npc
		interactables.append({
			"type": "npc", "id": npc["id"], "tile": npc["source_tile"],
			"scene": npc["scene"], "source_ref": npc["source_ref"], "service": npc["service"],
		})


func _apply_original_chest_interactables() -> void:
	# Source sprites include both visible chests and unmarked scenery finds.
	var chests_value: Variant = original_chests.get("rooms", {})
	if not (chests_value is Dictionary):
		return
	var chest_rooms: Dictionary = chests_value
	for raw_room_id in chest_rooms.keys():
		var room_id := str(raw_room_id)
		var room_value: Variant = rooms_walk.get(room_id, {})
		if not (room_value is Dictionary):
			continue
		var room_data: Dictionary = room_value
		var list_value: Variant = chest_rooms.get(raw_room_id, [])
		if not (list_value is Array):
			continue
		var chests: Array = list_value
		var interactables_value: Variant = room_data.get("interactables", [])
		var interactables: Array = []
		if interactables_value is Array:
			interactables = interactables_value
		for raw_chest in chests:
			if not (raw_chest is Dictionary):
				continue
			var chest: Dictionary = raw_chest
			var tile_value: Variant = chest.get("tile", [])
			if not (tile_value is Array) or (tile_value as Array).size() < 2:
				continue
			var tile: Array = tile_value
			# Do not stack a chest on an interactable that already occupies the
			# tile (e.g. the two final time-gate chests already have search
			# points).  Those keep their existing presentation.
			var occupied := false
			var chest_scene := int(chest.get("originalSourceScene", -1))
			for raw_other in interactables:
				if not (raw_other is Dictionary):
					continue
				var other_tile_value: Variant = raw_other.get("tile", [])
				if not (other_tile_value is Array):
					continue
				var other_tile: Array = other_tile_value
				var other_scene := int(raw_other.get(
					"originalSourceScene", raw_other.get("source_scene", raw_other.get("scene", -1))
				))
				# Scripted loot must retain its mission guards and rewards, even
				# if the placement pass moved the marker to an accessible tile.
				if other_scene == chest_scene and raw_other.get("service") in ["gift", "task"]:
					var npc := original_npc(str(raw_other.get("id", "")))
					if npc.get("source_tile", []) == tile:
						raw_other["chest"] = chest.duplicate(true)
						occupied = true
						break
				if (
					other_tile.size() >= 2
					and int(other_tile[0]) == int(tile[0])
					and int(other_tile[1]) == int(tile[1])
					and (chest_scene <= 0 or other_scene <= 0 or other_scene == chest_scene)
				):
					occupied = true
					break
			if occupied:
				continue
			interactables.append({
				"type": "chest",
				"tile": [int(tile[0]), int(tile[1])],
				"chest": chest.duplicate(true),
				"originalSourceScene": chest_scene,
				"source": "original_scene_events",
			})
		room_data["interactables"] = interactables
		rooms_walk[room_id] = room_data


func canonical_item_id(item_id: String) -> String:
	var aliases: Dictionary = data.get("itemAliases", {})
	return str(aliases.get(item_id, item_id))


func equipment_allowed(character_id: String, equipment_id: String) -> bool:
	var character: Dictionary = characters.get(character_id, {})
	var piece: Dictionary = equipment.get(equipment_id, {})
	if character.is_empty() or piece.is_empty():
		return false
	if piece.has("wielderClass"):
		var wielder_class := int(piece["wielderClass"])
		return wielder_class == 0 or wielder_class == int(character.get("wielderClass", -1))
	var allowed: Array = piece.get("allowed", [])
	return allowed.is_empty() or allowed.has(character_id)


func _resolve_original_item(original_item_id: Variant) -> Dictionary:
	var normalized_id := int(original_item_id)
	if normalized_id <= 0:
		return {}
	if _items_by_source.has(normalized_id):
		return _items_by_source[normalized_id].duplicate()

	# Legacy service data may still reference an ID without a declared original ID.
	var item_map: Dictionary = original_services.get("original_item_map", {})
	var mapping: Dictionary = item_map.get(str(normalized_id), {})
	var kind := str(mapping.get("kind", "item"))
	var target_id := str(mapping.get("target_id", ""))
	if kind == "item":
		target_id = canonical_item_id(target_id)
	if (kind == "item" and items.has(target_id)) or (kind == "equipment" and equipment.has(target_id)):
		return {"target_id": target_id, "kind": kind, "confidence": str(mapping.get("confidence", ""))}
	return {}


func battle_background(area_id: String) -> String:
	# Only used when a caller supplied no valid scene, room or backdrop.
	for room in rooms_walk.values():
		if room.area == area_id and ResourceLoader.exists(room.background):
			return room.background
	return battle_map_background(101)


func character_battle_frames(character_id: String) -> Dictionary:
	return character_animations.get(character_id, {})


func enemy_art(enemy_id: String) -> String:
	if not _enemy_paths.has(enemy_id):
		_enemy_paths[enemy_id] = _resolve_enemy_path(enemy_id)
	return _enemy_paths[enemy_id]


func _resolve_enemy_path(enemy_id: String) -> String:
	var sprite_id := str(enemies.get(enemy_id, {}).get("sprite_id", enemy_id))
	var atlas := "res://assets/enemies/%s.tres" % sprite_id
	if ResourceLoader.exists(atlas):
		return atlas
	var path := "res://assets/enemies/%s.png" % sprite_id
	if ResourceLoader.exists(path):
		return path
	return "res://assets/enemies/bone-knight.tres"


# Preserve the former 1024px portrait's minimum drawn height for the shared animation frame.
func enemy_scale(tex: Texture2D, height: float, minimum: float, maximum: float) -> float:
	var legacy_atlas: bool = tex is AtlasTexture and not bool(tex.get_meta("native_enemy_scale", false))
	var ratio := 1024.0 / tex.get_height() if legacy_atlas else 1.0
	return clampf(height / maxf(tex.get_height(), 1.0), minimum * ratio, maximum * ratio)


func enemy_battle_frames(enemy_id: String) -> Dictionary:
	var sprite_id := str(enemies.get(enemy_id, {}).get("sprite_id", enemy_id))
	return enemy_animations.get(sprite_id, {})


func _ensure_input_actions() -> void:
	_add_action("move_up", [KEY_W, KEY_UP])
	_add_action("move_down", [KEY_S, KEY_DOWN])
	_add_action("move_left", [KEY_A, KEY_LEFT])
	_add_action("move_right", [KEY_D, KEY_RIGHT])
	_add_action("interact", [KEY_E, KEY_SPACE, KEY_ENTER])
	_add_action("confirm", [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER])
	_add_action("cancel", [KEY_ESCAPE, KEY_BACKSPACE])
	_add_action("menu", [KEY_M, KEY_ESCAPE])
	_add_action("map", [KEY_1, KEY_KP_1, KEY_TAB])
	_add_action("auto_battle", [KEY_A])


func _add_action(action: StringName, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for key in keys:
		var event := InputEventKey.new()
		event.physical_keycode = key
		if not InputMap.action_has_event(action, event):
			InputMap.action_add_event(action, event)
