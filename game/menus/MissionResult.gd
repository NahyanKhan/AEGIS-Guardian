extends "res://game/menus/MainMenu.gd"

signal retry
signal menu


func _ready() -> void:
	_face.font_names = PackedStringArray(["Arial Black", "Arial"])


func display(id: int, won: bool, detail: String) -> void:
	_label("VICTORY" if won else "DEFEAT", 660, 336, 68, GOLD, true)
	_label("%02d    /    %s" % [id, DATA.MISSIONS[id].title], 663, 454, 32, PAPER, true)
	_label(detail, 663, 514, 24, MUTED)
	var primary: Button
	if won and DATA.MISSIONS.has(id + 1):
		primary = _button("Next mission", 663, 595, 594, 76, selected.emit.bind(id + 1))
	var again := _button("Retry mission", 663, 687, 594, 76, retry.emit)
	_button("Main menu", 663, 779, 594, 76, menu.emit)
	if primary:
		primary.grab_focus()
	else:
		again.grab_focus()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("05060bd9"))
	draw_rect(Rect2(601, 286, 718, 632), INK)
	draw_rect(Rect2(601, 286, 718, 6), GOLD)
