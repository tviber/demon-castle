extends Node
## Count GDScript draw callbacks in a real rendered idle battle fixture.
## This measures CPU-side geometry rebuilding, not hardware throughput.

const FIGHTER = preload("res://scripts/battle/battle_fighter.gd")
const FRAMES := 180
var _paints: Dictionary = {}


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("The battle draw benchmark requires a graphical display.")
		get_tree().quit(2)
		return
	var fighters: Array = []
	for id in ["kong", "helen", "barbara", "bone-knight", "gargoyle", "boss-dracula"]:
		var enemy: bool = fighters.size() >= 3
		var fighter := FIGHTER.new()
		fighter.size = Vector2(170, 245)
		fighter.position = Vector2(70 + 185 * fighters.size(), 350)
		fighter.setup({
			"uid": id, "name": id, "kind": "enemy" if enemy else "ally", "boss": id == "boss-dracula",
			"manifest": DataDB.enemy_battle_frames(id) if enemy else DataDB.character_battle_frames(id),
		})
		add_child(fighter)
		fighter.draw.connect(_count_paint.bind(id))
		var marker := fighter.get_node_or_null("GroundMarker") as CanvasItem
		if marker != null:
			marker.draw.connect(_count_paint.bind(id))
		fighters.append(fighter)
	fighters[0].set_active(true)
	for i in range(12):
		await RenderingServer.frame_post_draw
	_paints.clear()
	var start := Time.get_ticks_usec()
	for i in range(FRAMES):
		await RenderingServer.frame_post_draw
	print("BATTLE_DRAW_BENCH " + JSON.stringify({
		"frames": FRAMES, "cpu_draw_callbacks": _paints, "elapsed_ms": (Time.get_ticks_usec() - start) / 1000.0,
	}))
	get_tree().quit(0)


func _count_paint(id: String) -> void:
	_paints[id] = int(_paints.get(id, 0)) + 1
