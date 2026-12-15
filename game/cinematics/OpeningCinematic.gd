extends Control

signal cinematic_finished()

const BEATS := [
	["SYSTEM LOCKED", "A hybrid motherboard stands dormant. Three silicon engines wait behind the fog."],
	["THE UNLOCK PROTOCOL", "Route workloads across hybrid cores, ignite parallel graphics, and awaken private on-device AI."],
	["LOCAL FIRST", "Free the socket from cloud chains. Prove all three engines on real hardware."],
]
const ACCENTS := [Color("f5e618"), Color("00c7fd"), Color("59efdc")]
const DURATION := 3.5
var _beat := 0
var _elapsed := 0.0
var _finished := false
var _title := Label.new()
var _body := Label.new()
var _skip := Button.new()


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var deck := VBoxContainer.new()
	add_child(deck)
	deck.set_anchors_preset(Control.PRESET_FULL_RECT)
	deck.anchor_left = 0.14
	deck.anchor_right = 0.86
	deck.alignment = BoxContainer.ALIGNMENT_CENTER
	deck.add_theme_constant_override("separation", 24)
	var hint := Label.new()
	for label in [_title, _body, hint]:
		deck.add_child(label)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.add_theme_font_size_override("font_size", 78)
	_body.add_theme_font_size_override("font_size", 38)
	hint.add_theme_font_size_override("font_size", 21)
	hint.modulate = Color("a8bcd2")
	hint.text = "SPACE   /   ENTER   /   CLICK     •     ADVANCE"
	add_child(_skip)
	_skip.text = "Skip [ESC]"
	_skip.focus_mode = Control.FOCUS_NONE
	_skip.add_theme_font_size_override("font_size", 24)
	_skip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_skip.offset_left = -270
	_skip.offset_right = -60
	_skip.offset_top = 54
	_skip.offset_bottom = 120
	_skip.pressed.connect(skip)
	_show_beat()
	get_node("/root/MissionManager").request_story("hub")


func _show_beat() -> void:
	_elapsed = 0
	_title.text = BEATS[_beat][0]
	_title.modulate = ACCENTS[_beat]
	_body.text = BEATS[_beat][1]
	_body.modulate.a = 0
	create_tween().tween_property(_body, "modulate:a", 1.0, 0.22)
	queue_redraw()


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= DURATION:
		_advance()
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("070d18"))
	var step := size.x * 0.24
	for i in 3:
		var start := Vector2(size.x * 0.14 + i * step, size.y * 0.29)
		var span := Vector2(step - 12, 0)
		draw_line(start, start + span, Color("233348"), 6)
		if i <= _beat:
			draw_line(start, start + span * (1.0 if i < _beat else _elapsed / DURATION), ACCENTS[i], 6)


func _input(event: InputEvent) -> void:
	if _finished:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			skip()
			return
		if event.keycode not in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
			return
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _skip.get_global_rect().has_point(event.position):
			return
	else:
		return
	get_viewport().set_input_as_handled()
	_advance()


func _advance() -> void:
	_beat += 1
	if _beat == BEATS.size():
		skip()
	else:
		_show_beat()


func skip() -> void:
	if _finished:
		return
	_finished = true
	set_process(false)
	var progress := get_node("/root/Progress")
	progress.intro_watched = true
	if not progress.save_progress():
		push_warning("Could not save briefing progress")
	cinematic_finished.emit()
	var loader := get_node_or_null("/root/LevelLoader") if is_inside_tree() else null
	if loader and loader.get_current_map_node() == self:
		loader.go_to("hub")
	elif is_inside_tree():
		queue_free()
