extends RefCounted
# Headless exploration commands. The injected state is the only save model.
# One in-flight reservation, never serialized; monotonically increasing tickets
# prevent an interrupted animation from completing a later step to the same cell.
var state
var db
var missions
var room: Dictionary
var _ticket := 0
var _pending := {}
var _exits := {}
var _interactions := {}


func _index_tiles(records: Array) -> Dictionary:
	var index := {}
	for record in records:
		if not record is Dictionary:
			continue
		var coords: Array = [record.get("tile", [])]
		if record.get("tiles") is Array:
			coords.append_array(record.tiles)
		var seen := {}
		for pair in coords:
			var tile := tile_from_array(pair, Vector2i(-1, -1))
			if tile.x < 0 or tile.y < 0 or seen.has(tile):
				continue
			seen[tile] = true
			if not index.has(tile):
				index[tile] = []
			index[tile].append(record)
	return index


func is_exit_tile(tile: Vector2i) -> bool:
	return _exits.has(tile)


func reserved_tiles() -> Dictionary:
	var result := {}
	for tile in _exits:
		result[tile] = true
	for tile in _interactions:
		result[tile] = true
	if boss_event_active():
		for coords in boss_event_tiles():
			result[tile_from_array(coords, Vector2i(-1, -1))] = true
	return result


func _init(save, catalog, director) -> void:
	state = save
	db = catalog
	missions = director


func bind_room(snapshot: Dictionary, tile: Vector2i, direction: String) -> void:
	cancel()
	room = snapshot
	_exits = _index_tiles(room.get("exits", []))
	_interactions = _index_tiles(room.get("interactables", []))
	state.player_tile = resolve_arrival_tile(snapshot, tile, "")
	state.player_direction = normalize_direction(direction)


func moving() -> bool:
	return not _pending.is_empty()


func cancel() -> void:
	_pending = {}


func enter(snapshot: Dictionary, tile: Vector2i, direction: String, advance: bool, scene: int) -> void:
	cancel()
	var landing := resolve_arrival_tile(snapshot, tile, state.current_room)
	state.player_direction = normalize_direction(direction)
	state.enter_room(snapshot.id, landing, advance, scene)


func step(direction: String) -> Dictionary:
	if moving():
		return {"kind": "busy"}
	direction = normalize_direction(direction)
	state.player_direction = direction
	var target: Vector2i = state.player_tile + direction_vector(direction)
	var warning := _hotspot(target, true)
	if not warning.is_empty():
		return warning
	# Shelves and counters are solid: resolve interactions before collision.
	var hit := interaction_at(room, target, false, true)
	if hit.get("type") == "occupied":
		return {"kind": "blocked"}
	if not hit.is_empty():
		return _operate(hit)
	if not terrain_walkable(room, target):
		return {"kind": "blocked"}
	var portal := chosen_exit_at(target, direction)
	if not portal.is_empty():
		var result := check_portal(portal)
		if result.kind != "travel":
			return result
	for lock in room.get("walk_locks", []):
		if exit_matches_tile(lock, target):
			var result := check_lock(lock)
			if not result.is_empty():
				return result
	_ticket += 1
	_pending = {"ticket": _ticket, "from": state.player_tile, "room": state.current_room,
		"scene": state.current_original_scene, "to": target, "direction": direction}
	return {"kind": "move", "ticket": _ticket, "to": target}


func finish(ticket: int) -> Dictionary:
	if not moving() or _pending.ticket != ticket:
		return {"kind": "stale"}
	var move := _pending
	cancel()
	if move.from != state.player_tile or move.room != state.current_room or move.scene != state.current_original_scene:
		return {"kind": "stale"}
	state.player_tile = move.to
	state.player_direction = move.direction
	state.steps_taken += 1
	var warning := _hotspot(move.to, false)
	if not warning.is_empty():
		return warning
	var portal := chosen_exit_at(move.to, move.direction)
	if not portal.is_empty():
		return check_portal(portal)
	var hit: Dictionary = interaction_at(room, move.to, true)
	return _operate(hit) if not hit.is_empty() else {"kind": "landed"}


func _hotspot(tile: Vector2i, before: bool) -> Dictionary:
	var scene: int = db.active_scene_for_room(state.current_room)
	if scene == 54 and not before and tile == Vector2i(4, 6):
		return {} if state.flags.get("original-event-70", false) else {"kind": "cutscene", "id": "william-sighting"}
	var pages: Array = missions.original_hotspot_dialogue(scene, tile, before)
	return {} if pages.is_empty() else {"kind": "dialogue", "pages": pages}


func _operate(hit: Dictionary) -> Dictionary:
	if hit.type == "chest":
		var chest: Dictionary = hit.data.chest
		var result := claim(chest)
		result["chest"] = chest
		return result
	return {"kind": "interaction", "hit": hit}


func claim(chest: Dictionary) -> Dictionary:
	var flag := str(chest.get("flag", ""))
	if flag.is_empty():
		flag = str(chest.get("id", ""))
	if flag.is_empty():
		return {"kind": "missing", "message": "这里已经没有宝箱了。"}
	if state.flags.get(flag, false):
		return {"kind": "missing", "message": "这个宝箱已经打开了。"}
	var required := str(chest.get("requiresFlag", ""))
	if not required.is_empty() and not state.flags.get(required, false):
		return {"kind": "locked", "message": chest.get("lockedMessage", "这个宝箱暂时无法开启。")}
	# Mark first: apply_loot may emit a synchronous key-item signal.
	state.flags[flag] = true
	var rewards: Array = state.apply_loot(dictionary_value(chest.get("loot", {})))
	return {"kind": "reward", "message": "\n".join(rewards)}


static func active_entry_patch(snapshot: Dictionary, flags: Dictionary) -> Dictionary:
	var replay: Dictionary = snapshot.get("entry_patch", {})
	if not replay.is_empty() and int(snapshot.get("_source_scene", -1)) == int(replay.scene):
		for flag in replay.flags:
			if flags.get(flag, false):
				return replay
	return {}


# Sprite interaction and entry replay use the same source event. No mutable
# collision grid or sprite state survives a load.
static func projection(snapshot: Dictionary, flags: Dictionary) -> Dictionary:
	var gate: Dictionary = snapshot.get("tile_switch", {})
	var base: Dictionary = snapshot.get("geometry", {})
	var replay := active_entry_patch(snapshot, flags)
	if not replay.is_empty():
		base = base.duplicate()
		base["patches"] = base.get("patches", []) + replay.patches
		var entry_blocks: Array = replay.get("blocks", [])
		if not entry_blocks.is_empty():
			var blocked: Dictionary = base.get("blocked", {}).duplicate()
			for cell in entry_blocks:
				blocked[Vector2i(int(cell[0]), int(cell[1]))] = true
			base["blocked"] = blocked
	if gate.is_empty():
		return base
	var active := bool(flags.get(gate.flag, false))
	var solid: Array = gate.closes if active else gate.opens
	var blocked: Dictionary = base.get("blocked", {}).duplicate()
	blocked[Vector2i(int(solid[0]), int(solid[1]))] = true
	var patches: Array = base.get("patches", []).duplicate()
	if active:
		patches.append_array(gate.patches)
	return {"blocked": blocked, "patches": patches}


# Resolve the persistent entry mask after item consumption. Item-guarded
# masks are only steps in the lighting sequence, not saved visibility.
func has_darkness() -> bool:
	var scene := str(int(room.get("_source_scene", -1)))
	var entries: Dictionary = db.original_services.get("entry_scripts", {})
	for cmd in entries.get(scene, []):
		if cmd.get("op") == "mask" and cmd.get("args") == ["2"] and events_match(cmd.get("guards", []), state.flags):
			return true
	return false


func patches() -> Array:
	return projection(room, state.flags).get("patches", [])


func scene_scenery() -> Array:
	return active_entry_patch(room, state.flags).get("scenery", [])


func exit_matches_tile(exit_data: Dictionary, tile: Vector2i) -> bool:
	if tile.x < 0 or tile.y < 0:
		return false
	var exit_tile := tile_from_array(exit_data.get("tile", []), Vector2i(-1, -1))
	if exit_tile == tile:
		return true
	var tiles_val: Variant = exit_data.get("tiles", [])
	if tiles_val is Array:
		for raw_t in (tiles_val as Array):
			if tile_from_array(raw_t, Vector2i(-1, -1)) == tile:
				return true
	return false


func exit_step_direction(exit_data: Dictionary) -> String:
	# The door geometry is the source of truth: walking from the inside tile
	# onto the door tile is the direction that uses this exit.  Falls back to
	# the stored label only for malformed data.
	var exit_tile := tile_from_array(exit_data.get("tile", []), Vector2i(-1, -1))
	var inside_tile := tile_from_array(exit_data.get("spawn_tile", []), Vector2i(-1, -1))
	var delta := exit_tile - inside_tile
	if exit_tile.x >= 0 and inside_tile.x >= 0 and absi(delta.x) + absi(delta.y) == 1:
		if absi(delta.x) >= absi(delta.y):
			return "right" if delta.x > 0 else "left"
		return "down" if delta.y > 0 else "up"
	return normalize_direction(str(exit_data.get("direction", "")))


func _is_reverse_exit_step(exit_data: Dictionary, tile: Vector2i, step_direction: String) -> bool:
	if step_direction.is_empty():
		return false
	var exit_direction := exit_step_direction(exit_data)
	if normalize_direction(step_direction) != _opposite_direction(exit_direction):
		return false
	var inside_tile := tile - direction_vector(exit_direction)
	return is_tile_walkable_in(room, inside_tile)


func _opposite_direction(direction: String) -> String:
	match normalize_direction(direction):
		"up":
			return "down"
		"down":
			return "up"
		"left":
			return "right"
		_:
			return "left"


func door_is_open(unlock: Dictionary) -> bool:
	var flag := str(unlock.get("flag", ""))
	var trigger := int(unlock.get("originalTrigger", -1))
	return (
		(not flag.is_empty() and bool(state.flags.get(flag, false)))
		or (trigger >= 0 and bool(state.flags.get("original-event-%d" % trigger, false)))
	)


func check_lock(unlock: Dictionary) -> Dictionary:
	if unlock.is_empty() or door_is_open(unlock):
		return {}
	var unlock_requirement := dictionary_value(unlock.get("requires", {}))
	var unlock_result: Dictionary = state.meets_requirement(unlock_requirement)
	var costs := {}
	for raw_item_id in unlock.get("consumeItems", []):
		var item_id := str(raw_item_id)
		costs[item_id] = int(costs.get(item_id, 0)) + 1
	for item_id in costs:
		if state.item_count(str(item_id)) < int(costs[item_id]):
			unlock_result = {"ok": false, "message": "缺少必要的钥匙或物品。"}
	if not bool(unlock_result.get("ok", false)):
		return {"kind": "locked", "message": unlock.get("lockedMessage", unlock_result.get("message", "门被锁住了。"))}
	var unlock_flag := str(unlock.get("flag", ""))
	# Darkness and the broken bridge are conditions, not one-time doors.
	if unlock_flag.is_empty():
		return {}
	var trigger := int(unlock.get("originalTrigger", -1))
	var event_flag := "original-event-%d" % trigger if trigger >= 0 else ""
	# Unlock guards inspect the held key and pre-trigger event state.
	if trigger >= 0:
		missions.resolve_unlock(state.current_room, trigger)
	for item_id in costs:
		var remaining: int = state.item_count(str(item_id)) - int(costs[item_id])
		if remaining <= 0:
			state.inventory.erase(item_id)
		else:
			state.inventory[item_id] = remaining
	state.flags[unlock_flag] = true
	if not event_flag.is_empty():
		state.flags[event_flag] = true
	return {"kind": "opened", "flag": unlock_flag, "message": unlock.get("message", "门已打开。")}


func portal_guards_match(guards: Array) -> bool:
	return events_match(guards, state.flags)


static func event_id(term: String) -> int:
	if not term.begins_with("event[") or not term.ends_with("]"):
		return -1
	var number := term.substr(6, term.length() - 7)
	return int(number) if number.is_valid_int() else -1


static func events_match(guards: Array, flags: Dictionary) -> bool:
	for guard in guards:
		for raw_term in str(guard).split("&"):
			var term := raw_term.strip_edges()
			var negated := term.begins_with("!")
			if negated:
				term = term.substr(1)
			var id := event_id(term)
			if id < 0:
				return false
			var present := bool(flags.get("original-event-%d" % id, false))
			if present == negated:
				return false
	return true


func resolve_original_portal(exit_data: Dictionary) -> Dictionary:
	var active: int = db.active_scene_for_room(state.current_room)
	if active <= 0:
		active = int(room.get("primary_scene", -1))
	if bool(exit_data.get("sceneSpecific", false)) and int(exit_data.get("originalSourceScene", -1)) != active:
		return {}
	for raw_route in exit_data.get("originalRoutes", []):
		var route := dictionary_value(raw_route)
		if int(route.get("originalSourceScene", -1)) != active:
			continue
		var guards: Array = route.get("guards", [])
		if portal_guards_match(guards):
			var selected := exit_data.duplicate()
			selected.merge(route, true)
			return selected
	if bool(exit_data.get("routeRequired", false)):
		return {}
	return exit_data


func chosen_exit_at(tile: Vector2i, step_direction: String) -> Dictionary:
	var chosen_exit: Dictionary = {}
	for raw_exit in _exits.get(tile, []):
		var candidate := resolve_original_portal(raw_exit)
		if candidate.is_empty() or _is_reverse_exit_step(candidate, tile, step_direction):
			continue
		chosen_exit = candidate
		if exit_step_direction(candidate) == normalize_direction(step_direction):
			break
	return chosen_exit


func check_portal(chosen_exit: Dictionary) -> Dictionary:
	var requirement := dictionary_value(chosen_exit.get("requires", {}))
	var result: Dictionary = state.meets_requirement(requirement)
	if not result.get("ok", false):
		return {"kind": "locked", "message": chosen_exit.get("lockedMessage", result.get("message", "道路被神圣的封印挡住了。"))}
	var target_room_id := str(chosen_exit.get("room", ""))
	var original_scene := int(chosen_exit.get(
		"originalTargetScene", chosen_exit.get("target_scene", -1)
	))
	var destination_data: Dictionary = db.room(target_room_id, original_scene)
	var arrival_tile := tile_from_array(chosen_exit.get("arrival_tile", []), Vector2i(-1, -1))
	if destination_data.is_empty() or not is_tile_walkable_in(destination_data, arrival_tile):
		return {"kind": "locked", "message": "这条道路暂时无法通行。"}
	# Validate destination before consuming a key. First unlock never moves.
	var door := check_lock(dictionary_value(chosen_exit.get("unlock", {})))
	if not door.is_empty():
		return door
	var travel_direction := str(chosen_exit.get("arrivalFacing", exit_step_direction(chosen_exit)))
	if travel_direction.is_empty():
		travel_direction = normalize_direction(str(chosen_exit.get("direction", state.player_direction)))
	var scene_matches := false
	for source_scene in destination_data.get("source_scenes", []):
		if int(source_scene) == original_scene:
			scene_matches = true
			break
	if not scene_matches:
		original_scene = int(destination_data.get("primary_scene", -1))
	return {"kind": "travel", "room": target_room_id, "tile": arrival_tile, "direction": travel_direction, "scene": original_scene}


func resolve_arrival_tile(room_data: Dictionary, requested: Vector2i, from_room: String, use_saved_tile: bool = false) -> Vector2i:
	var room_id: String = room_data["id"]
	var rescue := _recover_closed_entry_tile(room_data, requested)
	if rescue.x >= 0:
		return rescue
	if is_tile_walkable_in(room_data, requested):
		return requested
	if use_saved_tile and state.current_room == room_id and is_tile_walkable_in(room_data, state.player_tile):
		return state.player_tile
	if not from_room.is_empty() and from_room != room_id:
		var reciprocal := _reverse_exit_spawn(from_room, room_data)
		if reciprocal.x >= 0:
			return reciprocal
	return default_spawn_for_room(room_data)


# Old saves can stand on a newly closed cell or on the isolated tile
# immediately behind it. Recover locally, never shift an ordinary entry.
func _recover_closed_entry_tile(room_data: Dictionary, tile: Vector2i) -> Vector2i:
	var neighbors := [Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP]
	var changes: Array = active_entry_patch(room_data, state.flags).get("blocks", [])
	for cell in changes:
		var closed := Vector2i(int(cell[0]), int(cell[1]))
		if not terrain_cell(room_data, closed):
			continue # Already a wall in the base map.
		if tile != closed:
			if absi(tile.x - closed.x) + absi(tile.y - closed.y) != 1 or _has_walkable_neighbor(room_data, tile, neighbors):
				continue
		for direction: Vector2i in neighbors:
			var candidate := closed + direction
			if is_tile_walkable_in(room_data, candidate) and _has_walkable_neighbor(room_data, candidate, neighbors):
				return candidate
	return Vector2i(-1, -1)


func _has_walkable_neighbor(room_data: Dictionary, tile: Vector2i, neighbors: Array) -> bool:
	for direction: Vector2i in neighbors:
		if is_tile_walkable_in(room_data, tile + direction):
			return true
	return false


func _reverse_exit_spawn(from_room_id: String, target_room: Dictionary) -> Vector2i:
	# Inside tile of the target room's door back to the room we came from.
	var exits_value: Variant = target_room.get("exits", [])
	if exits_value is Array:
		for raw_exit in (exits_value as Array):
			if not (raw_exit is Dictionary):
				continue
			var exit_data: Dictionary = raw_exit
			if str(exit_data.get("room", "")) != from_room_id:
				continue
			var spawn_tile := tile_from_array(
				exit_data.get("spawn_tile", []),
				Vector2i(-1, -1)
			)
			if is_tile_walkable_in(target_room, spawn_tile):
				return spawn_tile
	return Vector2i(-1, -1)


func default_spawn_for_room(room_data: Dictionary) -> Vector2i:
	var spawn_tile := tile_from_array(room_data.get("spawn_tile", []), Vector2i(-1, -1))
	if is_tile_walkable_in(room_data, spawn_tile):
		return spawn_tile
	var width := maxi(int(room_data.get("width", 0)), 0)
	var height := maxi(int(room_data.get("height", 0)), 0)
	for y in range(height):
		for x in range(width):
			var candidate := Vector2i(x, y)
			if is_tile_walkable_in(room_data, candidate):
				return candidate
	return Vector2i.ZERO


func is_tile_walkable_in(room_data: Dictionary, tile: Vector2i) -> bool:
	return terrain_walkable(room_data, tile) and interaction_at(room_data, tile, false, true).is_empty()


func terrain_walkable(room_data: Dictionary, tile: Vector2i) -> bool:
	if (room_data.has("geometry") or room_data.has("tile_switch") or room_data.has("entry_patch")) and projection(room_data, state.flags).get("blocked", {}).has(tile):
		return false
	return terrain_cell(room_data, tile)


static func terrain_cell(room_data: Dictionary, tile: Vector2i) -> bool:
	var width := maxi(int(room_data.get("width", 0)), 0)
	var height := maxi(int(room_data.get("height", 0)), 0)
	if tile.x < 0 or tile.y < 0 or tile.x >= width or tile.y >= height:
		return false
	var solid_value: Variant = room_data.get("solid", [])
	if not (solid_value is Array):
		return false
	var solid_rows: Array = solid_value
	if tile.y >= solid_rows.size():
		return false
	var row: Variant = solid_rows[tile.y]
	return row is String and tile.x < row.length() and row.unicode_at(tile.x) == 48

func direction_vector(direction: String) -> Vector2i:
	match normalize_direction(direction):
		"up":
			return Vector2i.UP
		"left":
			return Vector2i.LEFT
		"right":
			return Vector2i.RIGHT
		_:
			return Vector2i.DOWN


func normalize_direction(direction: String) -> String:
	match direction.to_lower():
		"north", "up", "n":
			return "up"
		"south", "down", "s":
			return "down"
		"east", "right", "e":
			return "right"
		"west", "left", "w":
			return "left"
		_:
			return "down"


func tile_from_array(value: Variant, fallback: Vector2i) -> Vector2i:
	if value is Array:
		var values: Array = value
		if values.size() >= 2:
			return Vector2i(int(values[0]), int(values[1]))
	return fallback


func dictionary_value(value: Variant) -> Dictionary:
	if value is Dictionary:
		var dictionary: Dictionary = value
		return dictionary
	return {}


# Commit an already validated source-script transaction. Script parsing and
# optional quest/party side effects remain in MissionDirector.
static func apply_script(state, triggers: Array, once: String, items: Array, currency: int) -> void:
	for trigger in triggers:
		state.flags["original-event-%d" % trigger] = true
	if not once.is_empty():
		state.flags[once] = true
	for item in items:
		_apply_item(state, item)
	state.gold += currency


static func _apply_item(state, item: Dictionary) -> void:
	var target: Dictionary = item["target"]
	var id := str(target["target_id"])
	var count := int(item["count"])
	if str(target["kind"]) != "equipment":
		if count > 0:
			state.apply_loot({"items": {id: count}})
		else:
			var remaining := int(state.item_count(id)) + count
			if remaining > 0:
				state.inventory[id] = remaining
			else:
				state.inventory.erase(id)
		return
	if count >= 0:
		state.equipment_bag[id] = int(state.equipment_bag.get(id, 0)) + count
		return
	for ignored in range(-count):
		if int(state.equipment_bag.get(id, 0)) > 0:
			state.equipment_bag[id] = int(state.equipment_bag[id]) - 1
			continue
		var removed := false
		for hero_id in state.party:
			var hero: Dictionary = state.party[hero_id]
			var equipment: Dictionary = hero.get("equipment", {})
			for slot in equipment:
				if equipment[slot] == id:
					equipment[slot] = ""
					var stats: Dictionary = state.effective_hero_stats(str(hero_id))
					hero["hp"] = mini(int(hero.get("hp", 1)), int(stats.get("hp", 1)))
					hero["mp"] = mini(int(hero.get("mp", 0)), int(stats.get("mp", 0)))
					removed = true
					break
			if removed:
				break


func boss_event_active(room_data: Dictionary = room) -> bool:
	var event_value: Variant = room_data.get("event", {})
	if not (event_value is Dictionary):
		return false
	var event_data: Dictionary = event_value
	if event_data.is_empty() or not encounter_active(event_data):
		return false
	var event_tile := tile_from_array(room_data.get("event_tile", []), Vector2i(-1, -1))
	return event_tile.x >= 0 and event_tile.y >= 0


func boss_event_tiles(room_data: Dictionary = room) -> Array:
	return room_data.get("event", {}).get("tiles", [room_data.get("event_tile", [])])


func encounter_active(data: Dictionary) -> bool:
	return encounter_available(data, state.flags, state.visit_flags)


static func encounter_available(data: Dictionary, flags: Dictionary, visit_flags: Dictionary) -> bool:
	var visit_group := str(data.get("visit_group", ""))
	# Repeatable encounters can keep permanent first-win mission flags.
	# Only the current visit is allowed to suppress their trigger.
	if not visit_group.is_empty():
		return not bool(visit_flags.get(visit_group, false))
	var flag := str(data.get("flag", ""))
	var original_event := int(data.get("originalDoneEvent", -1))
	return not bool(flags.get(flag, false)) and (
		original_event < 0 or not bool(flags.get("original-event-%d" % original_event, false))
	)


func physical_chest(marker: Dictionary) -> bool:
	return marker.get("chest") is Dictionary and not bool(marker.chest.get("hidden", false))


func interaction_at(room_data: Dictionary, tile: Vector2i, stepped := false, include_solids := false) -> Dictionary:
	if boss_event_active(room_data):
		var event: Dictionary = room_data["event"]
		if bool(event.get("hotspot", false)) == stepped:
			for coords in boss_event_tiles(room_data):
				if tile == tile_from_array(coords, Vector2i(-1, -1)):
					return {"type": "boss", "event": event, "tile": tile}
	# Original scene 31 hotspot:2 warns when leaving the defeated Ice Apostle
	# without freeing Barbara, not immediately after the battle.
	if not stepped and tile in [Vector2i(13, 27), Vector2i(13, 28)] and db.active_scene_for_room(str(room_data.get("id", ""))) == 31:
		if state.flags.get("original-event-36", false) and not state.flags.get("original-event-37", false):
			return {"type": "prison-rescue-hint", "tile": tile}
	var bound := is_same(room_data, room)
	var candidates: Array = _interactions.get(tile, []) if bound else room_data.get("interactables", [])
	for candidate in candidates:
		if not candidate is Dictionary:
			continue
		if bool(candidate.get("hotspot", false)) != stepped or (not bound and not exit_matches_tile(candidate, tile)):
			continue
		var type_value := str(candidate.get("type", ""))
		# Consuming a pickup retires its action, not its visible footprint.
		# Hidden finds (including book aliases) leave no obstacle behind.
		if candidate.has("chest"):
			if not bound and not room_data.has("_source_scene"):
				var source := int(candidate.get("originalSourceScene", candidate.get("scene", -1)))
				if source > 0 and source != db.active_scene_for_room(str(room_data.get("id", ""))):
					continue
			if include_solids and physical_chest(candidate) and db.chest_opened(candidate):
				return {"type": "occupied"}
		match type_value:
			"npc":
				if not db.npc_active(str(room_data.get("id", "")), candidate, int(room_data.get("_source_scene", -1))):
					continue
			"chest":
				if not candidate.get("chest") is Dictionary or db.chest_opened(candidate):
					continue
			"battle":
				if not encounter_active(candidate):
					continue
		return {"type": type_value, "data": candidate, "tile": tile}
	return {}
