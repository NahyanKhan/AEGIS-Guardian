extends "res://game/menus/MainMenu.gd"

signal resume
signal retry
signal menu
signal hub


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		resume.emit()


func _ready() -> void:
	_face.font_names = PackedStringArray(["Arial Black", "Arial"])
	_label("MISSION PAUSED", 688, 350, 48, GOLD, true)
	_button("Resume", 688, 477, 544, 79, resume.emit).grab_focus()
	if LevelLoader.get_current_map_node():
		_button("Return to Hub", 688, 574, 544, 79, hub.emit)
	else:
		_button("Retry mission", 688, 574, 544, 79, retry.emit)
	_audio_button = _button("", 688, 671, 544, 79, _toggle_audio)
	_audio_text()
	_button("Main Menu", 688, 768, 544, 79, menu.emit)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("05060bd9"))
	draw_rect(Rect2(622, 286, 676, 632), INK)
	draw_rect(Rect2(622, 286, 676, 6), GOLD)
