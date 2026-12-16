extends RefCounted
# No scene tree, global save, rendering or timers. Use one in-memory fixture
# for the save, catalog and mission ports so every mutation is observable.
const Rules = preload("res://scripts/exploration/world_rules.gd")

var current_room := "origin"
var current_original_scene := 1
var player_tile := Vector2i.ZERO
var player_direction := "right"
var steps_taken := 0
var flags := {}
var inventory := {}
var gold := 0
var destination := {"id": "target", "width": 1, "height": 1, "solid": ["0"], "source_scenes": [7, 8]}


func active_scene_for_room(_id): return current_original_scene
func original_hotspot_dialogue(_scene, _tile, _before): return []
func room(id, scene := -1):
	if id != "target":
		return {}
	return destination if scene in [-1, 8] else {}
func meets_requirement(_requirement): return {"ok": true}
func item_count(id): return inventory.get(id, 0)
func chest_opened(marker): return flags.get(marker.chest.id, false)


func enter_room(id, tile, _advance, scene):
	current_room = id
	current_original_scene = scene
	player_tile = tile


func apply_loot(loot):
	gold += loot.gold
	return []


func run(check: Callable) -> void:
	var rules := Rules.new(self, self, self)
	var chest := {"id": "loot", "loot": {"gold": 7}, "requiresFlag": "original-event-83"}
	var portal := {"tile": [2, 0], "spawn_tile": [1, 0], "room": "target", "arrival_tile": [0, 0],
		"target_scene": 8, "unlock": {"flag": "door", "consumeItems": ["key"]}}
	var origin := {"id": "origin", "width": 3, "height": 2, "solid": ["000", "111"],
		"tile_switch": {"flag": "original-event-83", "opens": [1, 0], "closes": [0, 1],
			"patches": [[1, 0, 3], [1, 1, 4], [0, 1, 5]]},
		"exits": [portal], "interactables": [{"type": "chest", "tile": [0, 1], "chest": chest}]}
	var wide := {"exits": [{"tile": [0, 0], "tiles": [[0, 0], [0, 1]]}],
		"interactables": [{"type": "chest", "tile": [2, 1], "tiles": [[2, 2]], "chest": chest}],
		"id": "wide", "width": 3, "height": 3, "solid": ["000", "000", "000"]}
	rules.bind_room(wide, Vector2i.RIGHT, "down")
	check.call(rules.reserved_tiles().size() == 4 and rules.is_exit_tile(Vector2i.DOWN)
		and rules.interaction_at(wide, Vector2i(2, 2)).type == "chest", "secondary tiles lost")
	for guard in ["event[x]", "!event[-3]", "event[4", "!event[2]&"]:
		check.call(not rules.portal_guards_match([guard]), "malformed guard " + guard)
	check.call(not rules.terrain_walkable({"width": 1, "height": 1, "solid": ["x"]}, Vector2i.ZERO),
		"malformed terrain was passable")
	player_tile = Vector2i.ZERO
	player_direction = "right"
	var original := origin.duplicate(true)
	rules.bind_room(origin, player_tile, player_direction)
	check.call(rules.step("right").kind == "blocked" and rules.patches().is_empty(), "closed gate")
	check.call(rules.step("down").kind == "locked" and flags.is_empty(), "locked chest")
	Rules.apply_script(self, [83], "", [], 0)
	var restored: Dictionary = JSON.parse_string(JSON.stringify(flags))
	check.call(Rules.projection(origin, restored).patches == rules.patches() and rules.patches().size() == 3,
		"restored projection")
	check.call(rules.step("down").kind == "reward" and rules.claim(chest).kind == "missing"
		and gold == 7 and steps_taken == 0, "solid-cell reward must not move or duplicate")
	var first := rules.step("right")
	check.call(rules.step("left").kind == "busy" and player_tile == Vector2i.ZERO and steps_taken == 0,
		"reservation committed early")
	rules.bind_room(origin, Vector2i.ZERO, "right")
	var next := rules.step("right")
	check.call(rules.finish(first.ticket).kind == "stale" and rules.moving(), "old animation committed after load")
	check.call(rules.finish(next.ticket).kind == "landed" and player_tile == Vector2i.RIGHT
		and rules.finish(next.ticket).kind == "stale" and steps_taken == 1, "commit exactly once")
	check.call(rules.step("right").kind == "locked", "opened without a key")
	inventory.key = 1
	var before := flags.duplicate()
	var two_keys := {"flag": "door", "consumeItems": ["key", "key"]}
	check.call(rules.check_lock(two_keys).kind == "locked" and flags == before and inventory.key == 1,
		"duplicate cost bypassed")
	for invalid in [Vector2i(-1, -1), Vector2i.RIGHT, Vector2i.DOWN]:
		var bad := portal.duplicate(true)
		bad.arrival_tile = [invalid.x, invalid.y]
		check.call(rules.check_portal(bad).kind == "locked" and flags == before and inventory.key == 1,
			"invalid arrival spent a key or advanced an event")
	destination.solid = ["1"]
	check.call(rules.step("right").kind == "locked" and inventory.key == 1, "invalid landing spent a key")
	destination.solid = ["0"]
	check.call(rules.step("right").kind == "opened" and inventory.is_empty() and steps_taken == 1,
		"first unlock must stop short")
	var crossing := rules.step("right")
	var travel := rules.finish(crossing.ticket)
	check.call(travel.kind == "travel" and current_room == "origin" and steps_taken == 2, "premature travel")
	rules.enter(room(travel.room), travel.tile, travel.direction, true, travel.scene)
	check.call(current_room == "target" and current_original_scene == 8 and player_tile == Vector2i.ZERO
		and origin == original, "wrong scene variant or mutated definition")
