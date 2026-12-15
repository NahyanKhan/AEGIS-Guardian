extends Control

signal selected(id: int)
signal campaign_selected()

const DATA = preload("res://game/missions/mission_data.gd")
const GOLD := Color("f5e618")
const INK := Color("0a0c0f")
const PAPER := Color("f3f4f0")
const MUTED := Color("b1b7bf")
const PANEL := Color("191d23")
var _requests: Array[HTTPRequest] = []
var _audio_button: Button
var _face := SystemFont.new()


func _ready() -> void:
	_face.font_names = PackedStringArray(["Arial Black", "Arial"])
	_label("AEGIS", 138, 155, 152, PAPER, true)
	_label("G U A R D I A N    P R O T O C O L", 149, 347, 28, GOLD, true)
	var play := _button("PLAY: UNLOCK PROTOCOL (v3)", 146, 516, 736, 118, campaign_selected.emit)
	play.name = "PlayCampaign"
	var classic := _button("Classic Arena (v2)", 146, 652, 736, 90, _classic.bind(true))
	classic.name = "ClassicArena"
	var reset := _button("Reset v3 Progress", 146, 760, 736, 76, _confirm_reset)
	reset.name = "ResetProgress"
	var back := _button("‹  Back", 146, 423, 200, 68, _classic.bind(false))
	back.name = "Back"
	for id in range(1, 4):
		var mission: Dictionary = DATA.MISSIONS[id]
		var y := 516 + (id - 1) * 136
		var button := _button("", 146, y, 736, 118, selected.emit.bind(id))
		button.name = "Mission%d" % id
		button.accessibility_name = mission.title
		var number := _label("%02d" % id, 22, 29, 38, GOLD, true, button)
		var heading := _label(mission.title, 110, 15, 29, PAPER, true, button)
		var brief := _label(mission.briefing, 110, 62, 19, MUTED, false, button)
		var arrow := _label("›", 682, 17, 48, GOLD, false, button)
		var update := func():
			var active := button.has_focus() or button.is_hovered()
			for label in [number, heading, brief, arrow]:
				label.modulate = INK if active else Color.WHITE
		for event in [button.focus_entered, button.focus_exited, button.mouse_entered, button.mouse_exited]:
			event.connect(update)
	_classic(false)
	_audio_button = _button("", 146, 963, 236, 65, _toggle_audio)
	_audio_text()
	_button("Quit", 402, 963, 154, 65, get_tree().quit)
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://contract/config.json"))
	_badge("Predictor", config.predictor_port, 149)
	_badge("Narrator", config.narrator_port, 485)
	var timer := Timer.new()
	timer.wait_time = 3.0
	timer.timeout.connect(_poll)
	add_child(timer)
	timer.start()
	_poll()


func _classic(enabled: bool) -> void:
	$PlayCampaign.visible = not enabled
	$ClassicArena.visible = not enabled
	$ResetProgress.visible = not enabled and (Progress.unlocked.values().has(true) or Progress.sides_done.values().has(true) or Progress.secret_unlocked)
	$Back.visible = enabled
	for id in range(1, 4):
		get_node("Mission%d" % id).visible = enabled
	if enabled:
		$Mission1.grab_focus()
	else:
		$PlayCampaign.grab_focus()


func _confirm_reset() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Reset v3 Progress"
	dialog.dialog_text = "Erase all campaign unlocks and replay the opening briefing?"
	dialog.ok_button_text = "Reset"
	add_child(dialog)
	dialog.confirmed.connect(func():
		Progress.reset_progress(true)
		_classic(false)
	)
	dialog.visibility_changed.connect(func():
		if not dialog.visible:
			dialog.queue_free()
	)
	dialog.popup_centered()


func _label(text: String, x: float, y: float, pixels: int, tint: Color, bold := false, parent: Node = self) -> Label:
	var label := Label.new()
	label.text = text
	label.position = Vector2(x, y)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if bold:
		label.add_theme_font_override("font", _face)
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label


func _button(text: String, x: float, y: float, w: float, h: float, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.position = Vector2(x, y)
	button.size = Vector2(w, h)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 23)
	for state in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = PANEL if state == "normal" else GOLD
		style.corner_radius_top_right = 14
		style.corner_radius_bottom_left = 14
		button.add_theme_stylebox_override(state, style)
	for key in ["font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(key, INK)
	button.pressed.connect(func(): AudioManager.play("ui_click"))
	button.pressed.connect(action)
	add_child(button)
	return button


func _toggle_audio() -> void:
	AudioManager.set_muted(not AudioManager.is_muted())
	_audio_text()


func _audio_text() -> void:
	_audio_button.text = "Audio  /  Off" if AudioManager.is_muted() else "Audio  /  On"


func _badge(service: String, port: int, x: int) -> void:
	var badge := _label(service + "   ·   Checking", x, 1090, 20, MUTED)
	var request := HTTPRequest.new()
	request.timeout = 1.5
	request.set_meta("url", "http://127.0.0.1:%d/health" % port)
	request.request_completed.connect(func(result, code, _headers, body):
		var health = null
		if result == HTTPRequest.RESULT_SUCCESS and code == 200:
			var parser := JSON.new()
			if parser.parse(body.get_string_from_utf8()) == OK:
				health = parser.data
		var online: bool = health is Dictionary and health.get("status") == "ok" and health.get("model_loaded", false)
		badge.text = service + "   ·   " + (str(health.get("device", "Online")) if online else "Offline")
		badge.add_theme_color_override("font_color", Color("59efdc") if online else MUTED)
	)
	add_child(request)
	_requests.append(request)


func _poll() -> void:
	for request in _requests:
		if request.get_http_client_status() == HTTPClient.STATUS_DISCONNECTED:
			request.request(request.get_meta("url"))


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), INK)
	var rng := RandomNumberGenerator.new()
	rng.seed = 125
	var sun := Vector2(1450, 484)
	for i in 16:
		draw_circle(sun, 555 - i * 12, Color(0.97, 0.83, 0.1, 0.009))
	draw_circle(sun, 347, GOLD, true, -1, true)
	for i in 13:
		draw_rect(Rect2(1098, 470 + 26 * i, 705, 2 + i), INK)
	for layer in 3:
		var x := 925.0
		while x < size.x:
			var w := rng.randf_range(32, 86) + layer * 8
			var top := rng.randf_range(450, 760) + layer * 120
			var tint: Color = [Color("343631"), Color("202327"), Color("101318")][layer]
			draw_rect(Rect2(x, top, w, size.y), tint)
			draw_rect(Rect2(x + 6, top - 16, w / 2, 17), tint)
			draw_line(Vector2(x + 9, top), Vector2(x + 9, top - rng.randf_range(25, 90)), tint, 2)
			for row in 22:
				if rng.randf() < 0.4:
					draw_rect(Rect2(x + 5, top + 9 + row * 16, w * 0.6, 2), Color(1, 0.9, 0.36, 0.47))
			x += w + 3
	# The split spire mirrors the suspended relay crystal in the plaza.
	for side in [-1, 1]:
		var base := Vector2(1450, 0)
		var points := PackedVector2Array()
		for p in [Vector2(10, 1100), Vector2(10, 583), Vector2(62, 514),
				Vector2(62, 375), Vector2(92, 266), Vector2(92, 620), Vector2(160, 742), Vector2(160, 1100)]:
			points.append(base + Vector2(side * p.x, p.y))
		draw_colored_polygon(points, INK)
		draw_polyline(points.slice(0, 5), Color("61ecdf"), 3, true)
		for i in 7:
			draw_line(Vector2(1450 + 32 * side, 628 + i * 25), Vector2(1450 + 66 * side, 579 + i * 25), GOLD, 4)
	draw_colored_polygon(PackedVector2Array([Vector2(1450, 322), Vector2(1490, 441),
		Vector2(1450, 525), Vector2(1410, 441)]), INK)
	draw_line(Vector2(1450, 371), Vector2(1450, 470), GOLD, 4)
	draw_colored_polygon(PackedVector2Array([Vector2(890, 1200), Vector2(1350, 928),
		Vector2(1550, 928), Vector2(1920, 1150), Vector2(1920, 1200)]), INK)
	for side in [-1, 1]:
		draw_line(Vector2(1450 + side * 90, 940), Vector2(1450 + side * 395, 1200), GOLD, 5, true)
	draw_line(Vector2(149, 104), Vector2(245, 104), GOLD, 8)
	draw_line(Vector2(265, 104), Vector2(880, 104), PANEL, 2)
