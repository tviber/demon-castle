extends "res://tests/playtest/feedback_route.gd"

# Scene 25 sprite:2 (npc-s025-02). Two isolated fixtures, not an escort playthrough.
func run(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	for rescued in [false, true]:
		GameState.new_game()
		GameState.flags["original-event-13"] = rescued
		GameState.enter_room("gallery-portrait-hall", Vector2i(14, 19), false, 25)
		await _boot()
		if _expect("library fixture event[13]=%s" % rescued, await _ready() and _where("gallery-portrait-hall", 25, 14, 19)):
			await _talk(rescued, screenshots)
		main.queue_free()
		await host.get_tree().process_frame
	return {"id": "library-portrait", "group": "feedback", "fixture": ["gallery-portrait-hall", 25, 14, 19],
		"fixture_flags": {"original-event-13": [false, true]}, "steps": rows, "passed": not failed}

func _talk(rescued: bool, screenshots: String) -> void:
	var before := GameState.inventory.duplicate()
	await _tap(KEY_RIGHT)
	var panel: Node = world._active_overlay if world._overlay_open else world._hud
	var has_portrait := false
	for bust in panel.find_children("*", "TextureRect", true, false):
		if bust.is_visible_in_tree() and bust.texture == load("res://assets/characters/npc/fairy-guide-portrait.png") and bust.size.x > 0 and bust.size.y > 0:
			has_portrait = true
	var missing := "我的同伴不见了"
	var thanks := "谢谢你救了我的同伴，长桌子上有一本(魔法书)"
	_expect("visible blue fairy portrait and only the correct branch", has_portrait and not world._can_accept_world_input() and
		_contains(panel, thanks if rescued else missing) and not _contains(panel, missing if rescued else thanks))
	await _shot(screenshots, "library-thanks" if rescued else "library-missing")
	await _dismiss()
	_expect("dismiss restores input without awarding the book", await _ready() and GameState.inventory == before and
		_where("gallery-portrait-hall", 25, 14, 19))
