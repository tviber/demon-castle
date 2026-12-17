extends "res://tests/playtest/feedback_route.gd"

func run(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	for fixture in [
		["clock-bell", 10, 38, 11, 97, "hotspot:5:0", [[47,9], [47,10], [47,11]]],
		["gallery-portrait-hall", 25, 17, 7, 80, "hotspot:1:0", [[19,0]]],
	]:
		for opened in [false, true]:
			GameState.new_game()
			var tile := Vector2i(fixture[2], fixture[3])
			GameState.flags["original-event-%d" % fixture[4]] = opened
			GameState.enter_room(fixture[0], tile, false, fixture[1])
			await _boot()
			_expect("start", await _ready() and _where(fixture[0], fixture[1], tile.x, tile.y))
			var grid := preload("res://dev/portal_graybox.gd").new()
			world.add_child(grid)
			var ref: Dictionary = grid.reference[str(fixture[1])][fixture[5]]
			var selected: Dictionary = world._rules.chosen_exit_at(tile + Vector2i.RIGHT, "right")
			var prefix := "portal-%d-%s" % [fixture[1], "open" if opened else "locked"]
			_expect(prefix, selected.get("originalCommand") == fixture[5] and selected == grid.nearest
				and world._rules.exit_step_direction(selected) == "right" and grid._tiles({"tiles": ref.tiles}) == grid._tiles({"tiles": fixture[6]}),
				{"original": ref, "runtime": selected.get("tile")})
			await _shot(screenshots, prefix)
			await _tap(KEY_RIGHT)
			if opened:
				var ready := await _ready()
				await host.get_tree().process_frame
				var dest := Vector2i(ref.landing[0], ref.landing[1])
				_expect("arrival", ready and GameState.current_original_scene == int(ref.scene)
					and world.player_tile == dest and grid.landing == dest, {"direction": world.player_direction})
			else:
				_expect("locked", await _ready() and _where(fixture[0], fixture[1], tile.x, tile.y))
			await _shot(screenshots, prefix + "-result")
			main.queue_free()
			await host.get_tree().process_frame
	return {"id": "portal-graybox", "group": "feedback", "steps": rows, "passed": not failed}
