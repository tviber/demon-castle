extends HBoxContainer

const UIStyle = preload("res://scripts/exploration/ui_style.gd")

var amount: Label


static func costs_gold(offer: Dictionary) -> bool:
	return int(offer.get("cost", 0)) > 0


func _ready() -> void:
	name = "GoldBalance"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 5)
	add_child(UIStyle.make_icon("coins", 20, UIStyle.GOLD))
	amount = UIStyle.make_label("", 18, UIStyle.GOLD)
	add_child(amount)
	GameState.state_changed.connect(refresh)
	refresh()


func refresh() -> void:
	amount.text = "%d G" % maxi(GameState.gold, 0)
