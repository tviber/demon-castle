extends RefCounted
## Tests using one initial save fixture, then actual gameplay input. No event flag or loot
## is granted by the test. Scene 15 sprite 1 and the scene-24/25 thresholds are from
## reference/scene-events.json, not from runtime exit/mission data.

const MAIN := preload("res://scenes/main.tscn")
const KEY_BY_STEP := {"U": KEY_UP, "D": KEY_DOWN, "L": KEY_LEFT, "R": KEY_RIGHT}
var host: Node
var main: Node
var world: Node
var rows: Array = []
var failed := false

func run(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	seed(20261214)
	GameState.new_game()
	# The story prerequisite is done; the escort, reward and door are unmodified.
	GameState.flags["original-event-96"] = true
	GameState.enter_room("catacomb-ossuary", Vector2i(6, 20), false, 15)
	var speed := Engine.time_scale
	Engine.time_scale = 2.0 if screenshots.is_empty() else 1.0
	await _boot()
	await _story(screenshots)
	main.queue_free()
	await host.get_tree().process_frame
	Engine.time_scale = speed
	return {"id": "escort-library-wood-door", "group": "feedback", "fixture": ["catacomb-ossuary", 15, 6, 20],
		"fixture_flags": ["original-event-96"], "no_wandering": true, "steps": rows, "passed": not failed}

func _story(screenshots: String) -> void:
	if not _expect("fixture", await _ready() and _where("catacomb-ossuary", 15, 6, 20)):
		return
	await _tap(KEY_E)
	if not _expect("legacy interact key is not a world action", not world._overlay_open and not world._hud.is_message_open()):
		return
	await _tap(KEY_LEFT)
	if not _expect("red fairy asks the original escort question without a portrait", world._overlay_open and
			_without_portrait(world._active_overlay.dialogue) and _contains(world._active_overlay, "安全送回去")):
		return
	await _shot(screenshots, "feedback-escort-question")
	if not await _choose("否"):
		return
	if not _expect("decline does not accept or grant key", GameState.mission_state("2") == 0 and GameState.item_count("wood-key") == 0):
		return
	await _dismiss()
	await _tap(KEY_LEFT)
	if not _expect("directional retry still offers original question", world._overlay_open and _contains(world._active_overlay, "安全送回去")):
		return
	if not await _choose("是"):
		return
	if not _expect("accept records escort but does not grant reward", GameState.mission_state("2") == 1 and
			bool(GameState.flags.get("original-event-12", false)) and GameState.item_count("wood-key") == 0):
		return
	await _dismiss()
	if not _expect("can move after accepting", await _ready()):
		return
	var red_fairy := false
	for marker in world.room.get("interactables", []):
		if str(marker.get("id", "")) == "npc-s015-01":
			red_fairy = DataDB.npc_active("catacomb-ossuary", marker)
	if not _expect("accepted fairy no longer has a blank interaction page", not red_fairy):
		return
	if not await _walk("D", "catacomb-ossuary", 15, 6, 21):
		return
	var previous_tile: Vector2 = world.to_global(world._tile_center(Vector2i(6, 20)))
	for sprite: Sprite2D in world.find_children("*", "Sprite2D", true, false):
		if sprite.is_visible_in_tree() and sprite.global_position.is_equal_approx(previous_tile):
			_expect("escort must not leave a trailing sprite", false, {"sprite": str(sprite.get_path())})
			return
	if not await _walk("U", "catacomb-ossuary", 15, 6, 20) or not await _bedroom():
		return
	if not await _walk("DDDDRRRRRURRRURRRRR", "clock-gears", 8, 1, 11):
		return
	if not await _walk("RRRUUUURRR", "clock-gears", 8, 7, 7):
		return
	await _shot(screenshots, "feedback-wood-door-locked")
	await _tap(KEY_UP)
	if not _expect("wood door stops before the arch without key", await _ready() and _where("clock-gears", 8, 7, 7) and
			not bool(GameState.flags.get("door-wood-14", false)) and GameState.item_count("wood-key") == 0):
		return
	if not await _walk("D".repeat(33), "gate-hall", 7, 6, 9):
		return
	if not await _walk("DDDDDDDRRRRRRRRRRUUUUUUUUUUUUUURU", "gallery-rest", 24, 16, 22):
		return
	if not await _walk("UUUULLLLLLLLUUUUULLL", "gallery-rest", 24, 5, 13):
		return
	var before := GameState.gold
	await _tap(KEY_UP)
	await _shot_blinds(screenshots)
	if not _expect("walk into drawn arch from below", await _wait_for_room("gallery-portrait-hall") and
			_where("gallery-portrait-hall", 25, 14, 31)):
		return
	if not _expect("delivery grants exactly one reusable key and 1000 gold", GameState.mission_state("2") == 2 and
			bool(GameState.flags.get("original-event-13", false)) and GameState.item_count("wood-key") == 1 and
			GameState.gold == before + 1000):
		return
	await _shot(screenshots, "feedback-library-delivery")
	await _dismiss()
	if not await _walk("D", "gallery-rest", 24, 5, 13):
		return
	await _tap(KEY_UP)
	if not _expect("walking in again cannot farm delivery reward", await _wait_for_room("gallery-portrait-hall") and
			GameState.item_count("wood-key") == 1 and GameState.gold == before + 1000 and not world._hud.is_message_open()):
		return
	if not await _walk("D", "gallery-rest", 24, 5, 13):
		return
	if not await _walk("DDDDDDRRRRDRRRRRRDDRD", "gate-hall", 7, 17, 2):
		return
	if not await _walk("DDDDDDDDDDDDDDLLLLLLLLUUUUUUULLLU", "clock-gears", 8, 7, 39):
		return
	if not await _walk("U".repeat(32), "clock-gears", 8, 7, 7):
		return
	await _first_open_holding_up(screenshots)
	if failed or not await _walk("U", "clock-bell", 10, 25, 12):
		return
	if not _expect("door opens with key and does not consume it", bool(GameState.flags.get("door-wood-14", false)) and GameState.item_count("wood-key") == 1):
		return
	if not _expect("escort, item and lock survive a save/load", GameState.save_game() and GameState.load_game() and
			GameState.mission_state("2") == 2 and GameState.item_count("wood-key") == 1 and bool(GameState.flags.get("door-wood-14", false)) and
			bool(GameState.flags.get("original-event-11", false))):
		return

func _boot() -> void:
	main = MAIN.instantiate()
	host.add_child(main)
	await host.get_tree().process_frame
	main._start_world()
	await host.get_tree().process_frame
	world = main.world
	world.debug_suppress_wandering = true
	world._spawn_roam_monsters()

func _walk(keys: String, room: String, scene: int, x: int, y: int) -> bool:
	var start := _location()
	for letter in keys:
		if not await _ready():
			return _expect("world input blocked in " + keys, false, {"from": start, "next_input": letter})
		await _tap(int(KEY_BY_STEP[letter]))
	return _expect("walk " + keys, await _ready() and _where(room, scene, x, y),
		{"from": start, "expected": [room, scene, x, y]})

func _choose(value: String) -> bool:
	if not world._overlay_open or not is_instance_valid(world._active_overlay):
		return _expect("missing choice " + value, false)
	for node in world._active_overlay.find_children("*", "Button", true, false):
		if node.text == value:
			node.grab_focus()
			await _tap(KEY_ENTER)
			return _expect("selected " + value + " with Enter", true)
	return _expect("missing choice " + value, false)

func _contains(node: Node, word: String) -> bool:
	if not is_instance_valid(node):
		return false
	for label in node.find_children("*", "Label", true, false):
		if str(label.text).contains(word):
			return true
	for label in node.find_children("*", "RichTextLabel", true, false):
		if str(label.text).contains(word):
			return true
	return false

func _dismiss() -> void:
	if world._overlay_open or world._hud.is_message_open():
		await _tap(KEY_ESCAPE)

func _where(room: String, scene: int, x: int, y: int) -> bool:
	return _location() == [room, scene, x, y]

func _location() -> Array:
	if not is_instance_valid(world):
		return []
	return [world.current_room_id, GameState.current_original_scene, world.player_tile.x, world.player_tile.y]

func _expect(action: String, ok: bool, extra: Dictionary = {}) -> bool:
	rows.append({"action": action, "actual": _location(), "mission": GameState.mission_state("2"),
		"key": GameState.item_count("wood-key"), "passed": ok}.merged(extra))
	failed = failed or not ok
	return ok

func _tap(code: int) -> void:
	host._key(code, true)
	Input.flush_buffered_events()
	host._key(code, false)
	Input.flush_buffered_events()
	await host.get_tree().process_frame

func _ready() -> bool:
	var deadline := Time.get_ticks_msec() + 2300
	while Time.get_ticks_msec() < deadline:
		if main.overlay_kind == "cutscene" or main.battle_scene != null:
			return false
		if world._can_accept_world_input():
			return true
		await host.get_tree().process_frame
	return false

func _wait_for_room(room: String) -> bool:
	var deadline := Time.get_ticks_msec() + 2300
	while Time.get_ticks_msec() < deadline:
		if world.current_room_id == room and not world._transitioning:
			return true
		if main.battle_scene != null or main.overlay_kind == "cutscene":
			return false
		await host.get_tree().process_frame
	return false

func _shot(path: String, name: String) -> void:
	if path.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var file := path.path_join(name + ".png")
	var image := host.get_viewport().get_texture().get_image()
	_expect("screenshot " + name, image != null and image.save_png(file) == OK, {"screenshot": file})

func run_stone_merchant(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	GameState.new_game()
	GameState.gold = 0
	GameState.flags["door-wood-9"] = true
	GameState.enter_room("orig-39", Vector2i(12, 11), false, 39)
	await _boot()
	if _expect("merchant fixture", await _ready()):
		await _tap(KEY_UP)
		await _dismiss()
		_expect("cancel takes nothing", await _ready() and GameState.item_count("divine-stone") == 0)
		await _claim_stones(2)
		await _shot(screenshots, "stone-merchant")
		await _dismiss()
		if not failed and await _walk("DLLLL" + "D".repeat(11), "orig-21", 21, 6, 6):
			if await _walk("U".repeat(11) + "RRRRU", "orig-39", 39, 12, 11):
				await _claim_stones(1)
	main.queue_free()
	await host.get_tree().process_frame
	if not failed and _expect("merchant autosaves all three stones", GameState.load_game()
			and GameState.item_count("divine-stone") == 3 and not GameState.flags.has("npc-used:npc-s039-01")):
		# An old save may already contain this obsolete once-only flag.
		GameState.flags["npc-used:npc-s039-01"] = true
		if _expect("load legacy purchase", GameState.save_game() and GameState.load_game()):
			await _boot()
			if _expect("legacy fixture", await _ready() and _where("orig-39", 39, 12, 11)):
				await _claim_stones(1)
				await _dismiss()
				if not failed and await _walk("DLLLLUUUU", "orig-39", 39, 8, 8):
					await _tap(KEY_UP)
					if await _choose("祈愿"):
						_expect("the altar still consumes exactly one stone", GameState.item_count("divine-stone") == 3)
			main.queue_free()
			await host.get_tree().process_frame
	return {"id": "stone-merchant", "group": "feedback", "fixture": ["orig-39", 39, 12, 11],
		"fixture_flags": ["door-wood-9"], "steps": rows, "passed": not failed}


func _claim_stones(count: int) -> void:
	var before := GameState.item_count("divine-stone")
	await _tap(KEY_UP)
	for i in range(count):
		if not await _choose("领取神石"):
			return
		_expect("one stone per confirmation at zero gold", GameState.item_count("divine-stone") == before + i + 1
			and GameState.gold == 0 and _contains(world._active_overlay, "获得神石"))


func run_hut(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	seed(20261214)
	GameState.new_game()
	GameState.enter_room("orig-50", Vector2i(10, 13), false, 50)
	await _boot()
	await _hut(screenshots)
	main.queue_free()
	await host.get_tree().process_frame
	return {"id": "hut-vendors", "group": "feedback", "fixture": ["orig-50", 50, 10, 13],
		"fixture_flags": [], "steps": rows, "passed": not failed}

func _hut(screenshots: String) -> void:
	if not _expect("hut fixture", await _ready() and _where("orig-50", 50, 10, 13)):
		return
	var extra_blue := false
	for marker in world.room.get("interactables", []):
		if int(marker.get("art", -1)) == 17 and DataDB.npc_active("orig-50", marker):
			extra_blue = true
	if not _expect("no extra blue fairy in scene 50", not extra_blue):
		return
	if not _expect("two orange vendor sprites are rendered", world._marker_layer.find_children("Fairy19", "Sprite2D", true, false).size() == 2):
		return
	if not await _walk("URRRUUUUR", "orig-50", 50, 14, 8):
		return
	await _shot(screenshots, "feedback-hut-vendors")
	await _tap(KEY_UP)
	if not _expect("left orange vendor opens actual potion stock", _shop_has("scene-50-potions")):
		return
	var before_gold := GameState.gold
	var before_items := GameState.inventory.duplicate()
	await _tap(KEY_ENTER)
	_expect("Enter without selecting a product does not buy anything",
		GameState.gold == before_gold and GameState.inventory == before_items)
	await _dismiss()
	if not await _walk("RRRR", "orig-50", 50, 18, 8):
		return
	await _tap(KEY_UP)
	_expect("right orange vendor opens separate equipment stock", _shop_has("scene-50-gear"))

func _shop_has(reference: String) -> bool:
	var overlay: Control = world._active_overlay
	return (is_instance_valid(overlay) and overlay.get("_shop_ref") == reference
		and is_instance_valid(overlay.get("_stock_list")) and overlay.get("_stock_list").get_child_count() > 0)

func run_hidden_reward(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	seed(20261214)
	GameState.new_game()
	# Scene 13 sprite 2: investigate a bedroom tile; no chest art, +100 gold once.
	GameState.enter_room("catacomb-stairs", Vector2i(2, 12), false, 13)
	await _boot()
	if _expect("reward fixture", await _ready() and _where("catacomb-stairs", 13, 2, 12)):
		var gold := GameState.gold
		var visible_prop := false
		for marker in world._marker_layer.get_children():
			if marker is Node2D and marker.position.is_equal_approx(world._tile_center(Vector2i(2, 11))):
				visible_prop = marker.get_child_count() > 0
		_expect("no drawn chest, glint or advance reward prompt", not visible_prop and
			world._hud.find_child("ContextPrompt", true, false) == null)
		await _shot(screenshots, "feedback-hidden-reward")
		_expect("adjacency alone does not grant reward", GameState.gold == gold)
		await _tap(KEY_UP)
		_expect("step toward hidden event grants its original reward", GameState.gold == gold + 100)
		await _dismiss()
		await _tap(KEY_UP)
		_expect("repeated approach cannot claim gold again", GameState.gold == gold + 100)
	main.queue_free()
	await host.get_tree().process_frame
	return {"id": "hidden-reward", "group": "feedback", "fixture": ["catacomb-stairs", 13, 2, 12],
		"fixture_flags": [], "steps": rows, "passed": not failed}

func _shot_blinds(path: String) -> void:
	if path.is_empty() or DisplayServer.get_name() == "headless":
		return
	var deadline := Time.get_ticks_msec() + 1700
	while Time.get_ticks_msec() < deadline:
		if is_instance_valid(world._shutter):
			var coverage: float = world._shutter.coverage
			if coverage > 0.18 and coverage < 0.82:
				await _shot(path, "feedback-room-shutter")
				return
		await host.get_tree().process_frame
	_expect("capture blinds during movement", false)

func _first_open_holding_up(screenshots: String) -> void:
	host._key(KEY_UP, true)
	Input.flush_buffered_events()
	await host.get_tree().process_frame
	_expect("successful first bump stays by the closed door and opens a named message",
		_where("clock-gears", 8, 7, 7) and await _message_contains("木门已打开"))
	_expect("unlock has spent no reusable key", GameState.item_count("wood-key") == 1)
	await _shot(screenshots, "feedback-wood-door-opening")
	await _dismiss()
	if not screenshots.is_empty() and DisplayServer.get_name() != "headless":
		await host.get_tree().create_timer(0.12).timeout
		await _shot(screenshots, "feedback-wood-door-animation")
	await host.get_tree().create_timer(0.6).timeout
	_expect("holding up through the unlock message never walks through", _where("clock-gears", 8, 7, 7))
	host._key(KEY_UP, false)
	Input.flush_buffered_events()
	await host.get_tree().process_frame

func _message_contains(content: String) -> bool:
	var deadline := Time.get_ticks_msec() + 2000
	while Time.get_ticks_msec() < deadline:
		if world._hud.is_message_open() and str(world._hud.dialogue.body.text).contains(content):
			return true
		await host.get_tree().process_frame
	return false

func run_healing_light(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	GameState.new_game()
	GameState.enter_room("orig-50", Vector2i(5, 5), false, 50)
	await _boot()
	if _expect("fixture below original light column", await _ready() and _where("orig-50", 50, 5, 5)):
		var gold := GameState.gold
		var stats := GameState.effective_hero_stats_for("kong", GameState.party["kong"])
		GameState.party["kong"]["hp"] = 1
		GameState.party["kong"]["mp"] = 0
		await host.get_tree().process_frame
		_expect("being next to the column does not heal", int(GameState.party["kong"]["hp"]) == 1)
		await _tap(KEY_UP)
		_expect("directional touch restores HP and MP without overlay or cost",
			int(GameState.party["kong"]["hp"]) == int(stats["hp"])
			and int(GameState.party["kong"]["mp"]) == int(stats["mp"]) and GameState.gold == gold
			and not world._overlay_open and not world._hud.is_message_open())
		await host.get_tree().create_timer(1.3).timeout
		_expect("light shows non-blocking recovery feedback",
			world._hud._heal_light.modulate.a == 0.0 and world._hud._toast_panel.visible
			and world._hud._toast_label.text == "全队 HP/MP 已恢复。")
		await _shot(screenshots, "feedback-light-restored")
	main.queue_free()
	await host.get_tree().process_frame
	return {"id": "healing-light", "group": "feedback", "fixture": ["orig-50", 50, 5, 5],
		"fixture_flags": [], "steps": rows, "passed": not failed}

func run_original_book(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	GameState.new_game()
	GameState.enter_room("gallery-portrait-hall", Vector2i(20, 23), false, 25)
	await _boot()
	if _expect("table-side fixture", await _ready() and _where("gallery-portrait-hall", 25, 20, 23)):
		var item := str(DataDB.original_item_target(27).get("target_id", ""))
		_expect("source sprite 42 renders one actual book on the table",
			world._marker_layer.find_children("MagicBook", "Node2D", true, false).size() == 1)
		await _shot(screenshots, "feedback-visible-fire-book")
		await _tap(KEY_LEFT)
		_expect("side approach grants source item 27 and trigger 22", not item.is_empty() and
			GameState.item_count(item) == 1 and bool(GameState.flags.get("original-event-22", false)))
		await _dismiss()
		await host.get_tree().process_frame
		_expect("picked-up book is no longer visible", world._marker_layer.find_children("MagicBook", "Node2D", true, false).is_empty())
		await _tap(KEY_LEFT)
		_expect("no repeat book reward", GameState.item_count(item) == 1)
	main.queue_free()
	await host.get_tree().process_frame
	return {"id": "original-table-book", "group": "feedback", "fixture": ["gallery-portrait-hall", 25, 20, 23],
		"fixture_flags": [], "steps": rows, "passed": not failed}

func run_original_foyer(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	GameState.new_game()
	GameState.flags["original-event-96"] = true
	GameState.enter_room("gate-hall", Vector2i(20, 9), false, 7)
	await _boot()
	if _expect("foyer fixture", await _ready() and _where("gate-hall", 7, 20, 9)):
		var removed := true
		for tile in [Vector2i(19, 11), Vector2i(23, 9)]:
			removed = removed and world._interaction_at(tile).is_empty()
			for marker in world._marker_layer.get_children():
				if marker is Node2D and marker.position.is_equal_approx(world._tile_center(tile)):
					removed = removed and marker.get_child_count() == 0
		_expect("invented foyer healing fairy and shrine are not drawn or interactive", removed)
		await _shot(screenshots, "feedback-foyer")
	main.queue_free()
	await host.get_tree().process_frame
	return {"id": "original-foyer", "group": "feedback", "fixture": ["gate-hall", 7, 20, 9],
		"fixture_flags": ["original-event-96"], "steps": rows, "passed": not failed}

func run_magic_door(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	GameState.new_game()
	GameState.enter_room("clock-bell", Vector2i(12, 9), false, 10)
	GameState.inventory["magic-key"] = 1
	await _boot()
	if _expect("magic door key fixture", await _ready() and _where("clock-bell", 10, 12, 9)):
		await _shot(screenshots, "feedback-magic-door-locked")
		await _tap(KEY_UP)
		_expect("first touch is a named magic-door message without crossing",
			_where("clock-bell", 10, 12, 9) and await _message_contains("魔法门已打开"))
		_expect("unlock is recorded with reusable magic key", GameState.item_count("magic-key") == 1
			and bool(GameState.flags.get("door-magic-7", false)))
		await _dismiss()
		if _expect("opening animation returns input", await _ready()):
			await _walk("U", "orig-49", 49, 6, 20)
	main.queue_free()
	await host.get_tree().process_frame
	return {"id": "magic-door-first-open", "group": "feedback", "fixture": ["clock-bell", 10, 12, 9],
		"fixture_flags": [], "fixture_items": {"magic-key": 1}, "steps": rows, "passed": not failed}


func _without_portrait(card: Control) -> bool:
	return card.portrait.texture == null and not card.portrait.is_visible_in_tree() and \
			card.partner.texture == null and not card.partner.is_visible_in_tree()


func _portrait(actor: String, phrase: String) -> bool:
	var hud = world._hud
	var bust := hud.dialogue.portrait as TextureRect
	return _expect("portrait " + actor + ": " + phrase, hud.is_message_open() and bust.is_visible_in_tree() and
			bust.texture == load("res://assets/characters/%s/portrait.png" % actor) and
			hud.dialogue.speaker.text == DataDB.characters[actor]["name"] and phrase in hud.dialogue.body.text and
			not "：)" in hud.dialogue.body.text and not world._can_accept_world_input())


func _guide_gift(screenshots: String) -> void:
	if not await _walk("DDDDDDLLLU", "gate-bailey", 2, 7, 15):
		return
	var before := GameState.gold
	var items := GameState.inventory.duplicate()
	await _tap(KEY_UP)
	if not _expect("blue guide opens without a portrait or automatic gift", world._overlay_open and
			not world._can_accept_world_input() and _contains(world._active_overlay, "恶魔城很大") and
			_without_portrait(world._active_overlay.dialogue) and
			GameState.gold == before and GameState.inventory == items):
		return
	await _shot(screenshots, "blue-guide")
	var back := _find_button(world._active_overlay, "返回")
	_expect("the safe footer is focused, not the gift", back != null and back.has_focus())
	await _tap(KEY_ENTER)
	if not _expect("cancel preserves the unclaimed gift", await _ready() and GameState.gold == before and GameState.inventory == items):
		return
	await _tap(KEY_UP)
	if not _expect("retry opens the blue guide", world._overlay_open):
		return
	await _click(_find_button(world._active_overlay, "领取"))
	if not _expect("gift grants 1000 gold and sets event 112", GameState.gold == before + 1000 and
			GameState.flags.get("original-event-112", false)):
		return
	for original in [6, 8, 10]:
		var id := str(DataDB.original_item_target(original)["target_id"])
		_expect("one bottle: " + id, GameState.item_count(id) == int(items.get(id, 0)) + 1)
	await _shot(screenshots, "blue-guide-reward")
	if not await _choose("继续") or not await _ready():
		return
	await _tap(KEY_UP)
	_expect("repeat shows the hut tip without another gift", world._overlay_open and
			_contains(world._active_overlay, "忆之小屋") and world._active_overlay._choices.is_empty() and
			GameState.gold == before + 1000)
	await _dismiss()
	await _walk("DRRRUUUUUU", "gate-bailey", 2, 10, 10)


func run_foyer_portraits(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	GameState.new_game()
	GameState.enter_room("gate-bailey", Vector2i(10, 10), false, 2)
	await _boot()
	await _guide_gift(screenshots)
	await _tap(KEY_UP)
	if _expect("walk from main gate into foyer", await _wait_for_room("gate-hall")):
		_portrait("kong", "先找哪里")
		var advance: Button = world._hud._message_close
		_expect("first dialogue page has a forward action", advance.text == "继续")
		await _shot(screenshots, "foyer-kong")
		await _click(advance)
		_portrait("helen", "左边长廊")
		await _tap(KEY_ENTER)
		_portrait("helen", "大门入口")
		await host.get_tree().create_timer(0.45).timeout
		_expect("guide centers original left doorway", world._camera.position == world._tile_center(Vector2i(6, 9)))
		await _shot(screenshots, "foyer-helen")
		await _tap(KEY_ENTER)
		_portrait("helen", "地图")
		await _tap(KEY_ENTER)
		_portrait("kong", "出发")
		_expect("last dialogue page still advances", advance.text == "继续")
		await _tap(KEY_ENTER)
		_expect("mission and camera return after the last line", await _ready() and GameState.mission_state("1") == 1 and
			world._hud.dialogue_focus.x < 0 and not world._hud.dialogue.portrait.visible and not world._overlay_open)
	main.queue_free()
	await host.get_tree().process_frame
	return {"id": "foyer-portraits", "group": "feedback", "fixture": ["gate-bailey", 2, 10, 10],
		"fixture_flags": [], "steps": rows, "passed": not failed}


func run_compact_party_menu(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	GameState.new_game()
	GameState.gold = 123456
	GameState.enter_room("orig-50", Vector2i(8, 6), false, 50)
	await _boot()
	var window := host.get_window()
	var previous := window.size
	for resolution: Vector2i in [Vector2i(640, 360), Vector2i(1280, 720)]:
		window.size = resolution
		await host.get_tree().process_frame
		await host.get_tree().process_frame
		for tab in ["main", "items", "equipment", "status", "formation", "missions", "system"]:
			if not await _ready():
				break
			await _tap(KEY_M)
			var menu: Control = world._active_overlay
			if not _expect("party menu opens at %s" % resolution, is_instance_valid(menu)):
				break
			var button: Button = menu._nav_buttons[tab]
			await _reveal_by_wheel(button)
			await _click(button)
			_expect("selected tab %s at %s" % [tab, resolution], menu._layer == tab)
			var bounds := Rect2(Vector2.ZERO, host.get_viewport().get_visible_rect().size)
			var exit: Button = menu._back_button
			var rect := exit.get_global_rect()
			_expect("visible footer and menu frame on %s at %s" % [tab, resolution],
				bounds.encloses(rect) and bounds.encloses(menu._frame_panel.get_global_rect())
				and exit.text == "退出")
			if tab in ["main", "status", "system"]:
				await _shot(screenshots, "menu-%s-%d" % [tab, resolution.x])
			await _click(exit)
			_expect("actual footer click resumes exploration", await _ready() and _where("orig-50", 50, 8, 6))
	window.size = previous
	main.queue_free()
	await host.get_tree().process_frame
	return {"id": "compact-party-menu", "group": "feedback", "fixture": ["orig-50", 50, 8, 6],
		"steps": rows, "passed": not failed}


func run_save_fairy(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	GameState.new_game()
	GameState.enter_room("orig-50", Vector2i(8, 6), false, 50)
	await _boot()
	if _expect("start below original save fairy", await _ready() and _where("orig-50", 50, 8, 6)):
		await _tap(KEY_UP)
		if _expect("save fairy dialog opens", world._overlay_open and _contains(world._active_overlay, "保存进度")):
			await _shot(screenshots, "save-fairy")
			var target := GameState.slot_path(GameState.current_slot)
			var before := FileAccess.get_sha256(target)
			var tmp := ProjectSettings.globalize_path(target + ".tmp")
			if _expect("simulate a blocked temp write inside isolated profile", DirAccess.make_dir_absolute(tmp) == OK):
				GameState.gold = 231
				await _click(_find_button(world._active_overlay, "保存"))
				_expect("failure leaves retry available without changing the old save", world._overlay_open
					and _contains(world._active_overlay, "保存失败")
					and FileAccess.get_sha256(target) == before)
				DirAccess.remove_absolute(tmp)
				if world._overlay_open:
					await _choose("保存")
				_expect("successful retry saves then closes and briefly confirms", await _ready()
					and world._hud._toast_label.text == "进度已保存。"
					and GameState.slot_summary(GameState.current_slot).get("gold") == 231)
	main.queue_free()
	await host.get_tree().process_frame
	for fee in [0, 150]:
		await _check_heal_service(fee)
	return {"id": "save-fairy", "group": "feedback", "fixture": ["orig-50", 50, 8, 6],
		"steps": rows, "passed": not failed}


func _check_heal_service(fee: int) -> void:
	GameState.new_game()
	GameState.gold = 400
	var room := "gate-bailey" if fee == 0 else "orig-32"
	var scene := 2 if fee == 0 else 32
	var start := Vector2i(14, 15) if fee == 0 else Vector2i(8, 8)
	GameState.enter_room(room, start, false, scene)
	GameState.party["kong"]["hp"] = 1
	GameState.party["kong"]["mp"] = 0
	await _boot()
	if _expect("start beside healing fairy (%d G)" % fee, await _ready() and _where(room, scene, start.x, start.y)):
		await _tap(KEY_UP)
		if _expect("healing service shows options", world._overlay_open):
			await _click(_find_button(world._active_overlay, "回复" if fee == 0 else "回复 · %d G" % fee))
			_expect("heal confirms once and closes (%d G)" % fee, await _ready() and GameState.gold == 400 - fee
				and GameState.party["kong"]["hp"] == GameState.effective_hero_stats("kong")["hp"]
				and GameState.party["kong"]["mp"] == GameState.effective_hero_stats("kong")["mp"])
			await host.get_tree().create_timer(1.2).timeout
			_expect("heal feedback does not block movement", await _ready()
				and world._hud._toast_label.text == "全队 HP/MP 已恢复。")
	main.queue_free()
	await host.get_tree().process_frame


func run_passive_fairy(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	GameState.new_game()
	GameState.enter_room("gallery-mirror-hall", Vector2i(15, 13), false, 23)
	await _boot()
	if _expect("start below the original alchemy-room fairy", await _ready() and _where("gallery-mirror-hall", 23, 15, 13)):
		for via_click: bool in [true, false]:
			await _tap(KEY_UP)
			var overlay: Control = world._active_overlay
			if not _expect("original text-only fairy opens", world._overlay_open and is_instance_valid(overlay) and
					_contains(overlay, "强化武器用的水晶石在地下室和塔楼等地方可以找到")):
				break
			var forward := _find_button(overlay, "继续")
			if not _expect("passive fairy has a focused forward action and no Return", forward != null
					and forward.has_focus() and _find_button(overlay, "返回") == null):
				break
			await _shot(screenshots, "passive-fairy")
			if via_click:
				await _click(forward)
			else:
				await _tap(KEY_ENTER)
			if not _expect("advancing the only page resumes movement", await _ready()
					and _where("gallery-mirror-hall", 23, 15, 13)):
				break
	main.queue_free()
	await host.get_tree().process_frame
	return {"id": "passive-fairy", "group": "feedback", "fixture": ["gallery-mirror-hall", 23, 15, 13],
		"steps": rows, "passed": not failed}


func run_basement_portraits(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	GameState.new_game()
	GameState.enter_room("clock-sanctum", Vector2i(7, 6), false, 12)
	await _boot()
	await _tap(KEY_UP)
	if _expect("enter basement through northern passage", await _wait_for_room("library-atrium")):
		_portrait("kong", "同伴的微弱气息")
		await _tap(KEY_ENTER)
		_portrait("helen", "恶魔已经发现我们")
		await _shot(screenshots, "basement-helen")
		await _tap(KEY_ENTER)
		_portrait("kong", "让它们来吧")
		await _tap(KEY_ENTER)
		_expect("basement event 30 persists", await _ready() and GameState.flags.get("original-event-30", false))
		await _walk("R", "clock-sanctum", 12, 7, 6)
		await _walk("U", "library-atrium", 27, 13, 19)
	main.queue_free()
	await host.get_tree().process_frame
	return {"id": "basement-portraits", "group": "feedback", "fixture": ["clock-sanctum", 12, 7, 6],
		"fixture_flags": [], "steps": rows, "passed": not failed}


func _rescue_roster_ok() -> bool:
	return GameState.party_heroes() == ["kong", "helen"] and GameState.active_party == ["kong", "helen"]


func _check_legacy_rescue() -> void:
	const ITEM := "weapon-simpe-axe"
	GameState.equipment_bag[ITEM] = 2
	GameState.party["kong"].merge({"hp": 7, "mp": 3, "xp": 9}, true)
	var legacy := GameState.recruit_hero("barbara", 21, false)
	legacy["equipment"] = {"weapon": ITEM}
	legacy["xp"] = 123
	GameState.flags.merge({"joined-simpe": true, "sigilFire": true, "original-event-73": true})
	var simpe := GameState.recruit_hero("simpe", 24, false)
	simpe["equipment"] = {"weapon": ITEM}
	simpe["xp"] = 456
	GameState.recruit_hero("william", 23, false)
	GameState.active_party = ["simpe", "kong", "helen", "barbara", "william"]
	var raw := GameState.export_save_json()
	_expect("title import and repeated loads restore equipment exactly once",
		GameState.import_save_json(raw, false).ok and GameState.party.has("simpe")
		and JSON.parse_string(GameState.export_saved_game_json()).party.size() == 2
		and GameState.load_game() and _rescue_roster_ok()
		and GameState.save_game() and GameState.load_game() and _rescue_roster_ok()
		and GameState.equipment_bag.get(ITEM) == 4 and GameState.skills_for_hero("kong").count("kong-mend") == 1)
	var saved: Dictionary = JSON.parse_string(GameState.export_save_json())
	var kong: Dictionary = GameState.party["kong"]
	_expect("earned progress retained", saved.get("legacy_barbara", {}).get("xp") == 123
		and saved.get("legacy_simpe", {}).get("xp") == 456 and saved.legacy_simpe.equipment.is_empty()
		and saved.get("legacy_william", {}).get("level") == 23 and not GameState.flags.has("joined-simpe")
		and GameState.flags.get("sigilFire", false) and kong.hp == 7 and kong.mp == 3 and kong.xp == 9)
	_expect("in-game import also restores the roster", GameState.import_save_json(raw).ok
		and GameState.equipment_bag.get(ITEM) == 4 and _rescue_roster_ok())
	GameState.recruit_hero("asura")
	_expect("Asura remains playable", GameState.save_game() and GameState.load_game()
		and GameState.active_party == ["kong", "helen", "asura"])
	GameState.new_game()
	var fresh: Dictionary = JSON.parse_string(GameState.export_save_json())
	_expect("archives do not leak into new games", not fresh.has("legacy_barbara")
		and not fresh.has("legacy_simpe") and not fresh.has("legacy_william"))


func run_water_rescue(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	GameState.new_game()
	GameState.enter_room("library-seal", Vector2i(7, 26), false, 31)
	GameState.flags["original-event-36"] = true
	GameState.flags["iceApostleDefeated"] = true
	await _boot()
	if _expect("post-battle cell and captive", await _ready() and not GameState.has_service_skill("kong", "kong-mend")
			and world._marker_layer.has_node("door-iron-37") and world._marker_layer.has_node("barbara")):
		await _shot(screenshots, "rescue-cell")
		await _tap(KEY_UP)
		_expect("door opens before the rescue conversation", await _message_contains("铁门已打开"))
		await _tap(KEY_ENTER)
		await host.get_tree().create_timer(0.55).timeout
		_portrait("kong", "我们来晚了")
		await _tap(KEY_ENTER)
		_portrait("barbara", "我没有事")
		await _shot(screenshots, "rescue-barbara")
		for phrase in ["威廉和辛普", "困在这里", "微弱气息", "绝不会轻易倒下", "离开吧", "忆之小屋"]:
			await _tap(KEY_ENTER)
			_expect(phrase, phrase in world._hud.dialogue.body.text)
		await _tap(KEY_ENTER)
		if _expect("finish rescue, then return to hut", await _wait_for_room("orig-50") and
				GameState.flags.get("original-event-37", false) and GameState.current_original_scene == 50):
			_expect("rescue starts both missions without recruiting the captive", _rescue_roster_ok()
				and GameState.mission_state("10") == 1 and GameState.mission_state("12") == 1)
			_portrait("kong", "好好休息")
			await _tap(KEY_ENTER)
			_portrait("barbara", "一起去")
			await _tap(KEY_ENTER)
			_portrait("helen", "身体很虚弱")
			await _shot(screenshots, "hut-lesson")
			await _dismiss()
			_expect("Barbara grants healing once and progress survives loading", await _ready() and _rescue_roster_ok() and GameState.save_game()
				and GameState.load_game() and _rescue_roster_ok() and GameState.flags.get("original-event-38", false)
				and GameState.skills_for_hero("kong").count("kong-mend") == 1)
			_check_legacy_rescue()
	main.queue_free()
	await host.get_tree().process_frame
	return {"id": "water-rescue", "group": "feedback", "fixture": ["library-seal", 31, 7, 26],
		"fixture_flags": ["original-event-36", "iceApostleDefeated"], "steps": rows, "passed": not failed}


# Read the actual rendered atlas regions, independently of WorldRules.patches().
func _map_tiles() -> Dictionary:
	var tiles := {}
	var layer: Node = world._room_sprite.get_node_or_null("SceneMazeWalls")
	if layer != null:
		for sprite: Sprite2D in layer.get_children():
			var side := int(world.tile_size)
			var source := Vector2i(sprite.region_rect.position) / side
			tiles[Vector2i(sprite.position) / side] = source.x + source.y * (sprite.texture.get_width() / side)
	return tiles


func run_map_state(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	GameState.new_game()
	GameState.enter_room("orig-50", Vector2i(4, 5), false, 106)
	await _boot()
	var before := GameState.gold
	if _expect("memory hut fixture", await _ready() and _where("orig-50", 106, 4, 5)):
		await _tap(KEY_LEFT)
		_expect("source chest pays once without moving", GameState.gold == before + 3000 and
			world._hud.is_message_open() and _where("orig-50", 106, 4, 5))
		await _dismiss()
		await _walk("LL", "orig-50", 106, 4, 5)
		_expect("open chest is solid, not a second interaction", GameState.gold == before + 3000 and
			world._interaction_at(Vector2i(3, 5)).is_empty() and
			not world._rules.is_tile_walkable_in(world.room, Vector2i(3, 5)))
		await _shot(screenshots, "open-chest")
	main.queue_free()
	await host.get_tree().process_frame
	# A v0.0.7 save could be written with the player standing inside the chest.
	GameState.player_tile = Vector2i(3, 5)
	_expect("save overlapping fixture", GameState.save_game() and GameState.load_game())
	await _boot()
	_expect("old save resolves to a safe tile without a second payout", await _ready() and
		world.player_tile != Vector2i(3, 5) and world._rules.is_tile_walkable_in(world.room, world.player_tile)
		and GameState.gold == before + 3000)
	_expect("same map in scene 104 has no phantom chest",
		world._rules.is_tile_walkable_in(DataDB.room("orig-50", 104), Vector2i(3, 5)))
	main.queue_free()
	await host.get_tree().process_frame
	for enabled in [false, true]:
		GameState.new_game()
		GameState.flags["original-event-97"] = enabled
		GameState.enter_room("clock-bell", Vector2i(38, 11), false, 10)
		_expect("reload switch fixture", GameState.save_game() and GameState.load_game())
		await _boot()
		var expected := {Vector2i(40, 11): 131, Vector2i(41, 11): 131} if enabled else {}
		_expect("switch repairs only the source stone bridge", await _ready() and
			_map_tiles() == expected)
		await _shot(screenshots, "bridge-" + str(enabled))
		if enabled:
			await _walk("R", "clock-bridge", 11, 1, 8)
			await _walk("L", "clock-bell", 10, 38, 11)
			_expect("bridge is rebuilt on return", _map_tiles() == expected)
		else:
			await _walk("R", "clock-bell", 10, 38, 11)
		main.queue_free()
		await host.get_tree().process_frame
	return {"id": "map-state", "group": "feedback", "fixture": ["orig-50", "clock-bell"],
		"steps": rows, "passed": not failed}


func run_scenery_portraits(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	var stairs := {Vector2i(6, 11): 0, Vector2i(7, 11): 0}
	for y in range(8, 11):
		stairs[Vector2i(6, y)] = 283
		stairs[Vector2i(7, y)] = 285
	for x in [6, 7]:
		for has_cross in [false, true]:
			GameState.new_game()
			GameState.enter_room("throne-hall", Vector2i(x, 14), false, 4)
			if has_cross:
				GameState.inventory["cross"] = 1
			await _boot()
			if _expect("tomb fixture, cross=%s" % has_cross, await _ready() and _where("throne-hall", 4, x, 14)):
				await _tap(KEY_UP)
				if has_cross:
					_portrait("helen", "坟墓上方出现了一道楼梯")
					await _shot(screenshots, "tomb-helen")
					await _tap(KEY_ENTER)
					_portrait("kong", "德古拉墓穴的入口")
				else:
					_expect("missing cross gives the original hint", world._hud.is_message_open() and
						world._hud.dialogue.body.text == "墓前有十字凹槽" and not world._overlay_open)
				await _tap(KEY_ENTER)
				_expect("tomb interaction redraws both stair columns only after opening",
					_map_tiles() == (stairs if has_cross else {}))
				_expect("inspection restores input and consumes only on success", await _ready() and
					GameState.item_count("cross") == 0 and GameState.flags.get("original-event-66", false) == has_cross)
				if has_cross:
					_expect("both tomb tiles stay open after automatic save", GameState.load_game() and
						GameState.item_count("cross") == 0 and GameState.flags.get("original-event-66", false) and
						world._interaction_at(Vector2i(6, 13)).is_empty() and world._interaction_at(Vector2i(7, 13)).is_empty())
			main.queue_free()
			await host.get_tree().process_frame
	for x in [4, 10]:
		GameState.new_game()
		GameState.enter_room("orig-74", Vector2i(x, 5), false, 113)
		await _boot()
		if _expect("sealed chest fixture", await _ready() and _where("orig-74", 113, x, 5)):
			var before := GameState.equipment_bag.duplicate()
			await _tap(KEY_UP)
			_portrait("kong", "必须合成最终武器")
			await _tap(KEY_ENTER)
			_expect("no equipment or event changes while sealed", await _ready() and GameState.equipment_bag == before
				and not GameState.flags.get("original-event-99", false) and not GameState.flags.get("original-event-100", false))
		main.queue_free()
		await host.get_tree().process_frame
	GameState.new_game()
	GameState.flags["original-event-56"] = true
	GameState.enter_room("orig-50", Vector2i(4, 8), false, 105)
	await _boot()
	if _expect("learning fixture", await _ready() and _where("orig-50", 105, 4, 8)):
		await _tap(KEY_LEFT)
		_expect("learning still needs confirmation", world._overlay_open and _find_button(world._active_overlay, "学习") != null)
		await _dismiss()
		_expect("cancel leaves the event untouched", await _ready() and GameState.current_room == "orig-50"
			and not GameState.flags.get("original-event-57", false))
		await _tap(KEY_LEFT)
		if await _choose("学习"):
			_expect("Simpe teaches Kong once without joining", GameState.flags.get("original-event-57", false)
				and GameState.skills_for_hero("kong").count("iron-wall") == 1 and _rescue_roster_ok()
				and GameState.load_game() and GameState.skills_for_hero("kong").count("iron-wall") == 1
				and _rescue_roster_ok())
	main.queue_free()
	await host.get_tree().process_frame
	await _prayer_guard(screenshots)
	return {"id": "scenery-portraits", "group": "feedback", "fixture": ["throne-hall", "orig-74", "orig-51", "orig-50"],
		"fixture_items": {"cross": [0, 1]}, "steps": rows, "passed": not failed}


# Directional walk and real fight startup; inject only the three outcomes.
func _prayer_guard(screenshots: String) -> void:
	GameState.new_game()
	GameState.gold = 500
	GameState.enter_room("orig-51", Vector2i(5, 8), false, 51)
	await _boot()
	await _first_prayers(screenshots)
	if not failed and await _walk("DDDDD", "orig-51", 51, 5, 13):
		await _guard_route()
	main.queue_free()
	await host.get_tree().process_frame


func _first_prayers(screenshots: String) -> void:
	await _tap(KEY_UP)
	if not _expect("walk towards first prayer altar", world._overlay_open
		and _find_button(world._active_overlay, "100 G") != null):
		return
	var prayer = world._active_overlay
	var feedback: Label = prayer._feedback
	if not _expect("no award preview before prayer", feedback.text.is_empty()):
		return
	var expected := [
		"获得：200 金币。",
		"获得：100 金币。",
		"获得：1500 金币、紫宝石 ×1、力量果实 ×1。",
	]
	var next_ids := ["scene-51-blessing-103", "scene-51-blessing-104", "scene-51-lottery-100"]
	var golds := [600, 600, 2000]
	for index in range(expected.size()):
		await _click(_find_button(prayer, "100 G"))
		var visible_prayers: Array = prayer._available_prayers()
		if not _expect("prayer %d shows reward after refreshing the next offer" % (index + 1),
			feedback.is_visible_in_tree() and feedback.text == expected[index] and GameState.gold == golds[index]
			and feedback.get_visible_line_count() == feedback.get_line_count()
			and visible_prayers.size() == 1 and visible_prayers[0].id == next_ids[index]):
			return
	await _shot(screenshots, "feedback-prayer-rewards")
	await _click(_find_button(prayer, "离开"))
	_expect("dismiss reward and still walk", await _ready())


func _guard_route() -> void:
	if not await _walk("URRR", "orig-51", 51, 8, 12):
		return
	await _tap(KEY_RIGHT)
	if not _expect("advanced prayer requires confirmation", world._overlay_open):
		return
	await _click(_find_button(world._active_overlay, "开启高级祈祷场"))
	if not _expect("advanced counter unlocked", await _ready() and GameState.flags.get("original-event-114", false)):
		return
	if not await _walk("RRRRRRRRR", "orig-51", 51, 17, 12):
		return
	for outcome in ["fled", "defeat", "victory"]:
		await _tap(KEY_RIGHT)
		if not _expect("angel guards passage: " + outcome, world._hud.is_message_open()
			and world._hud.dialogue.body.text.contains("黑暗公爵") and _where("orig-51", 51, 17, 12)):
			return
		await _tap(KEY_ENTER)
		var deadline := Time.get_ticks_msec() + 2500
		while main.battle_scene == null and Time.get_ticks_msec() < deadline:
			await host.get_tree().process_frame
		await host.get_tree().process_frame
		if not _expect("scene 126 starts fighter 70 on map 105 before 113", main.battle_scene != null
			and main.battle_scene.encounter_id == "event-demon-angel"
			and main.battle_scene._backdrop.stage_texture == DataDB.scene_art(DataDB.battle_map_background(105))
			and not GameState.flags.get("original-event-113", false)):
			return
		main._on_battle_finished({outcome: true, "encounter_id": "event-demon-angel"})
		await host.get_tree().process_frame
		if outcome == "defeat":
			_expect("defeat does not grant passage", main.overlay_kind == "game_over" and not GameState.flags.get("original-event-113", false))
			main.queue_free()
			await host.get_tree().process_frame
			if not _expect("prebattle save stays in hut", GameState.load_game()):
				return
			await _boot()
		if outcome != "victory" and not _expect("guard stays after " + outcome, await _ready()
			and not GameState.flags.get("original-event-113", false) and _where("orig-51", 51, 17, 12)):
			return
	if not _expect("victory line and room checkpoint", world._hud.is_message_open()
		and world._hud.dialogue.body.text.contains("走着瞧") and GameState.load_game()
		and GameState.current_original_scene == 51 and GameState.player_tile == Vector2i(17, 12)
		and GameState.player_direction == "right" and GameState.flags.get("original-event-113", false)):
		return
	await _tap(KEY_ENTER)
	world.refresh_room()
	if not await _walk("RRRRR", "orig-51", 51, 22, 12):
		return
	await _tap(KEY_RIGHT)
	if not _expect("ultimate prayer requires confirmation", world._overlay_open):
		return
	await _click(_find_button(world._active_overlay, "开启终极祈祷场"))
	_expect("ultimate counter unlocked", await _ready() and GameState.flags.get("original-event-115", false))
	await _walk("RRRRUUUU", "orig-51", 51, 26, 8)
	await _tap(KEY_UP)
	_expect("ultimate counter reachable", world._overlay_open and world._active_overlay._prayer_refs == ["scene-51-lottery-10000"])


func run_indigo_actions(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	GameState.new_game()
	GameState.gold = 1256
	GameState.party["helen"]["equipment"] = {"weapon": "weapon-helen-star", "armor": "armor-barbara-vestment"}
	GameState.equipment_bag["armor-kong-coat"] = 1
	GameState.flags["sigilDawn"] = true
	GameState.chapter = GameState.room_chapter("orig-50")
	GameState.visited["orig-50"] = true
	GameState.enter_room("orig-39", Vector2i(8, 8), false, 39)
	var legacy_slot := (GameState.current_slot + 1) % GameState.SLOT_COUNT
	_expect("fixture writes active and legacy journeys", GameState.save_game() and GameState.save_slot(legacy_slot))
	var active_before := FileAccess.get_file_as_string(GameState.slot_path(GameState.current_slot))
	var legacy_before := FileAccess.get_file_as_string(GameState.slot_path(legacy_slot))
	main = MAIN.instantiate()
	host.add_child(main)
	await host.get_tree().process_frame
	_expect("title does not offer slot switching", _find_button(main.active_overlay, "换档") == null)
	await _click(_find_button(main.active_overlay, "开始游戏"))
	if _expect("new game asks before overwriting the active journey", main._modal_kind == "confirm"):
		await _click(_find_button(main._modal_overlay, "取消"))
	_expect("cancel preserves active journey", FileAccess.get_file_as_string(GameState.slot_path(GameState.current_slot)) == active_before)
	GameState.gold = 0
	await _click(_find_button(main.active_overlay, "继续游戏"))
	world = main.world
	if not _expect("Continue restores the active journey", is_instance_valid(world) and GameState.gold == 1256):
		main.queue_free()
		return {"id": "indigo-actions", "group": "feedback", "steps": rows, "passed": false}
	world.debug_suppress_wandering = true
	world._spawn_roam_monsters()
	if _expect("oracle fixture accepts input", await _ready()):
		await _tap(KEY_M)
		var menu = world._active_overlay
		if _expect("M opens the party menu", is_instance_valid(menu) and menu._nav_buttons.has("items")):
			var items: Button = menu._nav_buttons["items"]
			_expect("party command rail is right of workspace", items.get_global_rect().position.x > menu._content_box.get_global_rect().position.x)
			await _shot(screenshots, "indigo-menu")
			await _click(menu._nav_buttons["equipment"])
			if _expect("click opens equipment", menu._layer == menu.LAYER_EQUIPMENT):
				await _click(_find_button(menu._content_box, "海伦"))
				_expect("equipment shows Helen's current gear and stat changes", menu._selected_id == "helen" and
					_contains(menu._content_box, "玫瑰铠甲") and _contains(menu._content_box, "防御 -3") and
					_contains(menu._content_box, "魔防 -5"))
				await _shot(screenshots, "indigo-equipment")
				await _click(_find_button(menu._content_box, "装备"))
				_expect("equipment action swaps gear and returns old piece", GameState.party["helen"]["equipment"]["armor"] == "armor-kong-coat" and
					int(GameState.equipment_bag.get("armor-barbara-vestment", 0)) == 1 and
					_contains(menu._content_box, "防御 +3") and _contains(menu._content_box, "魔防 +5"))
				await _tap(KEY_ESCAPE)
				_expect("Escape returns from equipment", menu._layer == menu.LAYER_MAIN)
			await _click(items)
			_expect("click opens inventory", menu._layer == menu.LAYER_ITEMS)
			await _tap(KEY_ESCAPE)
			if _expect("Escape returns from inventory", is_instance_valid(menu) and menu._layer == menu.LAYER_MAIN):
				_expect("party menu does not offer slot switching", _find_button(menu, "换档") == null)
				await _click(_find_button(menu, "快速保存"))
				_expect("quick save writes the active journey and shows feedback",
					GameState.slot_summary(GameState.current_slot).get("gold") == 1256 and
					_contains(menu, "游戏进度已保存。"))
				_expect("quick save preserves inactive legacy journey",
					FileAccess.get_file_as_string(GameState.slot_path(legacy_slot)) == legacy_before)
				await _shot(screenshots, "indigo-save")
				await _tap(KEY_ESCAPE)
		if _expect("party menu returns to exploration", await _ready()):
			await _tap(KEY_UP)
			var prayer = world._active_overlay
			if _expect("direction opens the original stone oracle", is_instance_valid(prayer) and prayer._prayer_refs == ["scene-39-stone-oracle"]):
				var teleport: Button = _find_button(prayer, "传送")
				if teleport != null:
					await _reveal_by_wheel(teleport)
				await _shot(screenshots, "indigo-teleport")
				await _click(teleport)
				_expect("teleport button changes room", await _wait_for_room("orig-50"))
	main.queue_free()
	await host.get_tree().process_frame
	return {"id": "indigo-actions", "group": "feedback", "fixture": ["orig-39", 39, 8, 8],
		"fixture_flags": ["sigilDawn", "visited orig-50"], "steps": rows, "passed": not failed}


func _find_button(parent: Node, caption: String) -> Button:
	for button in parent.find_children("*", "Button", true, false):
		if button.text == caption and button.is_visible_in_tree() and not button.disabled:
			return button
	return null


func _click(button: Button) -> void:
	# Headless runs do not wait for a drawn screenshot before interacting.
	await host.get_tree().process_frame
	if not _expect("visible action " + (button.text if button != null else "(missing)"), button != null):
		return
	var view := host.get_viewport().get_final_transform()
	var center := view * (button.get_global_transform_with_canvas() * (button.size * 0.5))
	var motion := InputEventMouseMotion.new()
	motion.position = center
	motion.global_position = center
	Input.parse_input_event(motion)
	Input.flush_buffered_events()
	await host.get_tree().process_frame
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = center
		event.global_position = center
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await host.get_tree().process_frame


func _reveal_by_wheel(button: Button) -> void:
	var ancestor := button.get_parent()
	while ancestor != null and not ancestor is ScrollContainer:
		ancestor = ancestor.get_parent()
	if ancestor == null:
		return
	var scroll := ancestor as ScrollContainer
	for i in range(6):
		var visible_rect := scroll.get_global_rect()
		var button_rect := button.get_global_rect()
		if visible_rect.encloses(button_rect):
			return
		var event := InputEventMouseButton.new()
		event.position = host.get_viewport().get_final_transform() * (
			scroll.get_global_transform_with_canvas() * (scroll.size * 0.5))
		event.global_position = event.position
		event.button_index = MOUSE_BUTTON_WHEEL_DOWN if button_rect.end.y > visible_rect.end.y else MOUSE_BUTTON_WHEEL_UP
		event.factor = 1.0
		for pressed in [true, false]:
			event.pressed = pressed
			Input.parse_input_event(event.duplicate())
			Input.flush_buffered_events()
		await host.get_tree().process_frame


func run_map_npcs(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	# Independent source placements. The two angels share a sheet but have
	# different idle behaviour, and the altar itself is not a third angel.
	var fixtures := [
		["orig-39", 39, 0, 12, Vector2i(7, 15), Vector2i.RIGHT, KEY_LEFT],
		["orig-39", 39, 1, 13, Vector2i(12, 10), Vector2i.DOWN, KEY_UP],
		["orig-39", 39, 3, 12, Vector2i(4, 5), Vector2i.DOWN, KEY_UP],
		["gallery-sanctum", 26, 1, 14, Vector2i(4, 7), Vector2i.DOWN, KEY_UP],
		["orig-45", 45, 0, 15, Vector2i(12, 8), Vector2i.RIGHT, KEY_LEFT],
		["orig-51", 51, 16, 16, Vector2i(18, 12), Vector2i.LEFT, KEY_RIGHT],
	]
	for f in fixtures:
		var id := "npc-s%03d-%02d" % [f[1], f[2]]
		var start: Vector2i = f[4] + f[5]
		GameState.new_game()
		GameState.enter_room(f[0], start, false, f[1])
		await _boot()
		if _expect(id + " fixture", await _ready() and _where(f[0], f[1], start.x, start.y)):
			var actor := world._marker_layer.find_child(id, true, false) as Sprite2D
			if _expect(id + " visible source sheet", actor != null and actor.is_visible_in_tree() and actor.texture != null):
				var region := actor.region_rect
				var bounds := actor.texture.get_image().get_region(Rect2i(region)).get_used_rect()
				var hd: bool = f[3] in [12, 13]
				var cell := Vector2(108, 180) if hd else Vector2(18, 30)
				var suffix := "-hd.webp" if hd else ".png"
				_expect(id + " correct sheet, facing and pixels", actor.texture.resource_path.ends_with("/%d%s" % [f[3], suffix])
					and region.size == cell and region.position.y == (0 if hd else (90 if f[3] == 16 else 60))
					and bounds.size.x >= cell.x * 0.4 and bounds.size.y >= cell.y * 0.4)
				_expect(id + " feet on interaction tile", actor.global_position + Vector2(0, cell.y * 0.5 * actor.scale.y)
					== world._tile_center(f[4]) + Vector2(0, world.tile_size * 0.5))
				_expect(id + " source idle mode", world._animated_props.any(func(p): return p.node == actor)
					== (f[1] == 39 and f[2] in [0, 1]))
			await _shot(screenshots, id)
			await _tap(f[6])
			_expect(id + " directional interaction", (world._overlay_open or world._hud.is_message_open())
				and _where(f[0], f[1], start.x, start.y))
			if id == "npc-s039-00":
				_expect("prayer guide text", _contains(world._active_overlay, "在神像前祈祷"))
				await _shot(screenshots, "prayer-guide")
		main.queue_free()
		await host.get_tree().process_frame
	return {"id": "map-npcs", "group": "feedback", "steps": rows, "passed": not failed}

# Scene 15, from the librarian's bedside and back without warping or granting flags.
func _bedroom() -> bool:
	const ROOM := "catacomb-ossuary"
	var life := GameState.item_count("life-fruit")
	var courage := GameState.item_count("courage-fruit")
	if not await _walk("DDDLLL", ROOM, 15, 4, 23):
		return false
	if not await _walk("URRRR", ROOM, 15, 8, 22):
		return false
	await _tap(KEY_UP)
	if not _expect("bed switch offers a choice", world._overlay_open and _contains(world._active_overlay, "开关")):
		return false
	await _dismiss()
	if not _expect("cancel leaves wall closed", not GameState.flags.get("original-event-11", false)):
		return false
	await _tap(KEY_UP)
	if not await _choose("开启"):
		return false
	await _dismiss()
	if not _expect("wall moved", GameState.flags.get("original-event-11", false) and
			world._room_renderer._maze_tiles.get_child_count() == 3 and not world._terrain_walkable(world.room, Vector2i(3, 25))):
		return false
	if not await _walk("DLLLLLLL" + "U".repeat(12) + "RRRRUUUUULL", ROOM, 15, 3, 6):
		return false
	await _tap(KEY_UP)
	if not _expect("life fruit", GameState.item_count("life-fruit") == life + 1):
		return false
	await _dismiss()
	if not await _walk("RRDDDRRRRRRRUUUURRRRR", ROOM, 15, 17, 5):
		return false
	await _tap(KEY_UP)
	if not _expect("lost orb clue", world._overlay_open and _contains(world._active_overlay, "魔法球")):
		return false
	await _dismiss()
	await _tap(KEY_RIGHT)
	if not _expect("courage fruit", GameState.item_count("courage-fruit") == courage + 1):
		return false
	await _dismiss()
	return await _walk("LLLLLDDDDLLLLLLLDDLLLL" + "D".repeat(12) + "RRRRRUUU", ROOM, 15, 6, 20)

func run_tower_branch(runner: Node, _screenshots: String) -> Dictionary:
	host = runner
	seed(20261214)
	GameState.new_game()
	GameState.enter_room("orig-34", Vector2i(22, 4), false, 34)
	await _boot()
	if await _walk("U", "orig-33", 33, 18, 4) and await _walk("L", "orig-33", 33, 17, 4):
		await _tap(KEY_LEFT)
		_expect("open the amber ring chest on the isolated landing", GameState.flags.get("orig-chest-33-16-4", false) and
			GameState.owns_equipment("relic-thorn"))
		await _dismiss()
		await _walk("RU", "orig-34", 34, 22, 4)
	main.queue_free()
	await host.get_tree().process_frame
	return {"id": "tower-branch", "group": "feedback", "fixture": ["orig-34", 34, 22, 4],
		"fixture_flags": [], "steps": rows, "passed": not failed}
