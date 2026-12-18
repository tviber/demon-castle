extends "res://tests/playtest/feedback_route.gd"

const LIBRARY := "gallery-portrait-hall"
const SHELF := Vector2i(17, 7)
const PATCH_ATLAS := "res://assets/maps/fullroom/atlas.webp"


func run(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	GameState.new_game()
	GameState.enter_room(LIBRARY, SHELF, false, 25)
	GameState.start_mission("32")
	var book := str(DataDB.original_item_target(39).get("target_id", ""))
	await _boot()
	if _expect("spawn by original shelf", await _ready() and _where(LIBRARY, 25, 17, 7) and not book.is_empty()):
		await _walk("R", LIBRARY, 25, 17, 7)
		await _tap(KEY_UP)
		_expect("no book: empty shelf clue, no event or tile changes", (await _message_contains("书架上空出一格"))
			and not GameState.flags.get("original-event-80", false) and _map_tiles().is_empty())
		await _dismiss()
		await _check_screen_tiles(false)
		await _shot(screenshots, "library-shelf-closed")
		GameState.inventory[book] = 1
		await _tap(KEY_UP)
		_expect("returning the book moves the shelf before leaving the room",
			(await _message_contains("将书放回书架")) and GameState.flags.get("original-event-80", false)
			and GameState.item_count(book) == 0 and GameState.mission_state("32") == 2)
		await _dismiss()
		await _expect_passage(screenshots, "library-shelf-open")
		if await _walk("R", "gallery-sanctum", 26, 12, 14) and await _walk("D", LIBRARY, 25, 17, 7):
			await _expect_passage("", "")
	main.queue_free()
	await host.get_tree().process_frame
	# A save from before this visual fix had the event flag but no tile
	# patch data. Keep the same serialized state; neither add nor return a book.
	GameState.new_game()
	GameState.flags["original-event-80"] = true
	GameState.enter_room(LIBRARY, SHELF, false, 25)
	_expect("reload save with source flag only", GameState.save_game() and GameState.load_game()
		and GameState.item_count(book) == 0)
	await _boot()
	if _expect("old save keeps its scene and location", await _ready() and _where(LIBRARY, 25, 17, 7)):
		await _expect_passage("", "")
		await _walk("R", "gallery-sanctum", 26, 12, 14)
	main.queue_free()
	await host.get_tree().process_frame
	for saved_y in [7, 8]:
		GameState.new_game()
		GameState.flags["original-event-80"] = true
		GameState.enter_room(LIBRARY, Vector2i(21, saved_y), false, 25)
		_expect("load legacy location %d above the moved shelf" % saved_y,
			GameState.save_game() and GameState.load_game())
		await _boot()
		_expect("closed or isolated old square recovers to the adjacent east aisle",
			await _ready() and _where(LIBRARY, 25, 21, 9) and
			GameState.flags.get("original-event-80", false))
		await _walk("U", LIBRARY, 25, 21, 9)
		await _walk("D", LIBRARY, 25, 21, 10)
		main.queue_free()
		await host.get_tree().process_frame
	return {"id": "library-passage", "group": "feedback", "steps": rows, "passed": not failed}


func _expect_passage(screenshots: String, label: String) -> void:
	var expected := {
		Vector2i(19, 5): 43, Vector2i(19, 6): 37, Vector2i(19, 7): 38,
		Vector2i(20, 5): 27, Vector2i(20, 6): 34, Vector2i(20, 7): 41, Vector2i(20, 8): 45,
		Vector2i(21, 5): 28, Vector2i(21, 6): 35, Vector2i(21, 7): 42, Vector2i(21, 8): 46,
	}
	_expect("only the eleven source background cells change", _map_tiles() == expected)
	var shelf := world.get_node("RoomScenery").get_node("bookcase-right_20_6")
	_expect("changed cells suppress the previous foreground", not shelf.get_child(0).visible
		and not shelf.get_child(1).visible and not shelf.get_child(2).visible)
	var next_column := world.get_node("RoomScenery").get_node("bookcase-right_21_4")
	_expect("neighbor shelf above the mechanism remains", next_column.get_child(0).visible
		and not next_column.get_child(1).visible)
	var moved := world.get_node("RoomScenery").get_node("bookcase-right_21_6")
	_expect("the new furniture uses its new shared foot point",
		moved.position == world._tile_center(Vector2i(21, 8)) and moved.get_child_count() == 3)
	await _check_screen_tiles(true)
	await _shot(screenshots, label)


func _check_screen_tiles(open: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var image := host.get_viewport().get_texture().get_image()
	var atlas: Image = load(PATCH_ATLAS).get_image()
	var side := int(world.tile_size)
	var columns := atlas.get_width() / side
	var expected := [43, 37, 38] if open else [27, 34, 41]
	for dy in expected.size():
		var tile_index: int = expected[dy]
		var atlas_origin := Vector2i(tile_index % columns, tile_index / columns) * side
		var room_origin := Vector2i(19, 5 + dy) * side
		var correct := 0
		for sample: Vector2i in [Vector2i(13, 13), Vector2i(33, 20), Vector2i(40, 46)]:
			var pos := Vector2i(world._room_sprite.get_global_transform_with_canvas() * Vector2(room_origin + sample))
			if Rect2i(Vector2i.ZERO, image.get_size()).has_point(pos):
				var got := image.get_pixelv(pos)
				var want := atlas.get_pixelv(atlas_origin + sample)
				if absf(got.r - want.r) + absf(got.g - want.g) + absf(got.b - want.b) < 0.12:
					correct += 1
		_expect("screen displays matching atlas pixels at " + str(Vector2i(19, 5 + dy)),
			correct >= 2, {"open": open, "samples": correct})
