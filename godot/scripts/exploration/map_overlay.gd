extends Node

const MapPanel = preload("res://scripts/exploration/map_panel.gd")


func open_map(host: Node, room_id: String) -> void:
	if not is_instance_valid(host) or not host._can_accept_world_input():
		return
	var panel := MapPanel.new()
	panel.room_id = room_id
	host._open_overlay(panel)
