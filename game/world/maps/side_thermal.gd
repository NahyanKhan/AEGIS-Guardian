extends Node3D

signal level_completed(level_id: String, success: bool)

const ID := "side_thermal"
const DATA := "res://game/missions/data/side_thermal.json"
const METER := "CORE TEMPERATURE"
const RATES := [4.5, 2.0, 0.5, -6.0]
const LAYOUT := preload("res://game/world/maps/thermal_layout.gd")
@onready var layout: LAYOUT = $Layout
@onready var loader := get_node("/root/LevelLoader")
@onready var factory := get_node("/root/EnemyFactory")
@onready var mission: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
@onready var fans: Array[Area3D] = [$fan_node_0, $fan_node_1, $fan_node_2]
var heat_meter := 55.0
var wave := 0
var _state := "ready"
var _running := [false, false, false]
var _live := {}
var _avatar: CharacterBody3D
var _camera: Camera3D
var _tactical := false
var _hud: Node
var _stats := Label.new()
var _bar := ProgressBar.new()
var _hint := Label.new()
var _result := CenterContainer.new()
var _title := Label.new()
var _detail := Label.new()
var _retry := Button.new()
var _return := Button.new()


func _ready() -> void:
	for i in fans.size():
		layout.set_fan(fans[i], i, false)
	_build_ui()
	get_tree().node_added.connect(_added)
	_find_hud.call_deferred()
	_preview.call_deferred()
	var events := get_node_or_null("/root/GameEvents")
	if events and events.has_signal("player_hp_changed"):
		events.connect("player_hp_changed", _hp_changed)


func _hp_changed(hp: float, _maximum: float) -> void:
	if hp <= 0:
		trigger_fail("Player offline")


func _added(node: Node) -> void:
	if node is Camera3D and node != _camera:
		_check_player.call_deferred()
	if node.name == "CombatHUD":
		_find_hud.call_deferred()


func _find_hud() -> void:
	if not is_inside_tree():
		return
	var hud := get_tree().root.find_child("CombatHUD", true, false)
	if hud and hud != _hud and hud.has_method("show_meter") and hud.has_method("hide_meter"):
		_hud = hud
		_hud.tree_exiting.connect(_release_hud, CONNECT_ONE_SHOT)
		_stats.get_parent().get_parent().position.y = 280
		_update_ui()


func _release_hud() -> void:
	_hud = null
	_stats.get_parent().get_parent().position.y = 32
	_update_ui()


func _exit_tree() -> void:
	if is_instance_valid(_hud) and _hud.is_inside_tree():
		_hud.hide_meter(METER)


func get_warmup_resources() -> Array:
	var resources: Array = []
	resources.append_array(layout.kit.get_warmup_materials())
	resources.append(layout.kit.WARMUP_SCENE)
	return resources


func get_level_state() -> String:
	return _state


func get_restarted_fan_count() -> int:
	return _running.count(true)


func are_all_fans_running() -> bool:
	return not _running.has(false)


func restart_fan(index: int) -> bool:
	if _state != "active" or index < 0 or index >= fans.size() or _running[index]:
		return false
	_running[index] = true
	layout.set_fan(fans[index], index, true)
	var events := get_node_or_null("/root/GameEvents")
	if events and events.has_signal("fan_restarted"):
		events.emit_signal("fan_restarted", index)
	var audio := get_node_or_null("/root/AudioManager")
	if audio:
		audio.play("unit_reboot")
	_update_ui()
	if _live.is_empty() and wave == mission.waves.size():
		trigger_win()
	return true


func start_level() -> void:
	if _state == "active":
		return
	if _state != "ready" and _avatar:
		_avatar.position = $spawn_player.position
		_avatar.velocity = Vector3.ZERO
	_result.hide()
	_state = "active"
	heat_meter = 55.0
	wave = 0
	_running.fill(false)
	for i in fans.size():
		layout.set_fan(fans[i], i, false)
	_next_wave()


func _next_wave() -> void:
	if not is_inside_tree() or _state != "active" or not _live.is_empty():
		return
	if wave == mission.waves.size():
		trigger_win()
		return
	var entries: Array = mission.waves[wave]
	var needed := 0
	for entry in entries:
		needed += int(entry.count)
	if needed < 1 or factory.active_count() + needed > 8:
		trigger_fail("Enemy capacity exceeded")
		return
	wave += 1
	for entry in entries:
		var origin: Node3D = get_node(entry.spawn_zone)
		for i in int(entry.count):
			var pos := origin.position
			if origin is Area3D:
				pos += Vector3((i - (entry.count - 1) / 2.0) * 3.2, 0.08, -6.0)
			var unit: CharacterBody3D = factory.spawn(entry.archetype, pos, {"wave":wave})
			if not unit:
				trigger_fail("Enemy unavailable")
				return
			add_child(unit)
			if unit.get_meta("is_v3_stub", false):
				var tag := unit.get_node("Tag") as Label3D
				tag.text = String(entry.archetype).replace("_", " ").to_upper()
				tag.pixel_size = 0.014
			var key := unit.get_instance_id()
			_live[key] = unit
			unit.tree_exited.connect(_exited.bind(key), CONNECT_ONE_SHOT)
	_update_ui()


func _exited(key: int) -> void:
	if _live.erase(key) and _live.is_empty() and _state == "active" and is_inside_tree():
		_next_wave.call_deferred()


func clear_current_wave_for_test() -> void:
	if _state == "active":
		for unit in _live.values():
			unit.queue_free()


func trigger_win() -> void:
	if _state != "active" or not are_all_fans_running():
		return
	# Progress autosaves and emits side_mission_completed for the VB12 radio.
	get_node("/root/Progress").mark_side_done("thermal")
	_finish(true, "Cooling restored")


func trigger_fail(reason: String = "Thermal throttle shutdown") -> void:
	if _state == "active":
		_finish(false, reason)


func _finish(success: bool, message: String) -> void:
	_state = "won" if success else "failed"
	for unit in _live.values():
		unit.queue_free()
	_live.clear()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_title.text = message
	_detail.text = mission.side_tip if success else "Restart the fans before the heat meter fills."
	_retry.visible = not success
	_result.show()
	_update_ui()
	if success:
		_return.grab_focus()
	else:
		_retry.grab_focus()
	level_completed.emit(ID, success)


func _hub() -> void:
	if loader.is_loading:
		return
	if get_tree().current_scene == self and loader.get_current_map_node() != self:
		queue_free()
	loader.go_to("hub")


func _preview() -> void:
	if not is_inside_tree() or _external_camera():
		return
	_avatar = layout.avatar($spawn_player.position)
	_avatar.name = "ThermalAvatar"
	_camera = Camera3D.new()
	_camera.name = "PreviewCamera"
	add_child(_camera)
	_set_view(false)
	_camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _external_camera() -> Camera3D:
	var player := get_tree().get_first_node_in_group("player")
	if not player:
		player = find_child("Player", true, false)
	if player:
		var cameras := player.find_children("*", "Camera3D", true, false)
		if not cameras.is_empty():
			return cameras[0]
	return null


func _set_view(tactical: bool) -> void:
	_tactical = tactical
	for surface in layout.south:
		surface.visible = tactical
	if tactical:
		_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		_camera.size = 58
		_camera.position = Vector3(0, 75, 29)
		_camera.look_at(global_position)
	else:
		_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		_camera.fov = 60
		_camera.global_position = _avatar.global_position + Vector3(0, 7, 11.5)
		_camera.look_at(_avatar.global_position + Vector3(0, 1.4, -5))


func _process(delta: float) -> void:
	for i in fans.size():
		if _running[i]:
			fans[i].get_node("Rotor").rotate_y(delta * 4.0)
	if _camera and not _tactical and _camera.current:
		var target := _avatar.global_position + Vector3(0, 7, 11.5)
		_camera.global_position = _camera.global_position.lerp(target, 1.0 - exp(-12.0 * delta))
		_camera.look_at(_avatar.global_position + Vector3(0, 1.4, -5))


func _check_player() -> void:
	if not _camera or not is_inside_tree():
		return
	var external := _external_camera()
	if external:
		external.make_current()
		_camera.queue_free()
		_avatar.queue_free()
		_camera = null
		_avatar = null
		for surface in layout.south:
			surface.show()


func _nearby() -> int:
	for i in fans.size():
		if not _running[i]:
			for body in fans[i].get_overlapping_bodies():
				if body == _avatar or body.is_in_group("player") or body.name == "Player":
					return i
	return -1


func _physics_process(delta: float) -> void:
	if loader.is_loading or _state in ["won", "failed"]:
		return
	if _avatar:
		var move := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		_avatar.velocity = Vector3(move.x * 13, -3, move.y * 13)
		_avatar.move_and_slide()
	if _state == "active":
		heat_meter = clampf(heat_meter + RATES[get_restarted_fan_count()] * delta, 0, 100)
		if heat_meter >= 100:
			trigger_fail()
		else:
			_update_ui()


func _unhandled_input(event: InputEvent) -> void:
	if loader.is_loading or _state in ["won", "failed"]:
		return
	if _camera and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V:
		_set_view(not _tactical)
	elif _state == "ready" and event is InputEventKey and event.pressed and event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		start_level()
	elif _state == "active" and event.is_action_pressed("interact"):
		restart_fan(_nearby())
	elif _avatar and event.is_action_pressed("dodge"):
		var nearest: Node3D
		var range_left := 6.0
		for unit in _live.values():
			var distance := _avatar.position.distance_to(unit.position)
			if distance < range_left and not unit.is_queued_for_deletion():
				range_left = distance
				nearest = unit
		if nearest:
			nearest.queue_free()
	else:
		return
	get_viewport().set_input_as_handled()


func _panel(parent: Node) -> VBoxContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("100f1bf5")
	style.border_color = Color("ff852e")
	style.border_width_left = 5
	style.set_content_margin_all(22)
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 12)
	panel.add_child(stack)
	return stack


func _build_ui() -> void:
	var ui := Control.new()
	$HUD.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var info := _panel(ui)
	info.get_parent().position = Vector2(32, 32)
	var heading := Label.new()
	info.add_child(heading)
	heading.text = "SIDE / THERMAL MELTDOWN"
	heading.add_theme_font_size_override("font_size", 26)
	heading.modulate = Color("ffbf79")
	info.add_child(_stats)
	_stats.add_theme_font_size_override("font_size", 23)
	info.add_child(_bar)
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(420, 12)
	ui.add_child(_hint)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_font_size_override("font_size", 25)
	_hint.add_theme_constant_override("outline_size", 8)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 36)
	ui.add_child(_result)
	_result.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var stack := _panel(_result)
	stack.custom_minimum_size.x = 730
	for line in [_title, _detail]:
		stack.add_child(line)
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title.add_theme_font_size_override("font_size", 42)
	_detail.add_theme_font_size_override("font_size", 24)
	for button in [_retry, _return]:
		stack.add_child(button)
		button.custom_minimum_size.y = 64
		button.add_theme_font_size_override("font_size", 24)
	_retry.text = "Retry"
	_retry.pressed.connect(start_level)
	_return.text = "Return to Motherboard Hub"
	_return.pressed.connect(_hub)
	_result.hide()
	_update_ui()


func _update_ui() -> void:
	var playing := _state in ["ready", "active"]
	_hint.visible = playing
	_bar.visible = not is_instance_valid(_hud)
	if is_instance_valid(_hud):
		if playing:
			_hud.show_meter(METER, heat_meter, 100.0)
		else:
			_hud.hide_meter(METER)
	_stats.text = "FANS ONLINE: %d/3     TEMP: %d%%" % [get_restarted_fan_count(), roundi(heat_meter)]
	_bar.value = heat_meter
	_bar.modulate = Color("20efff") if are_all_fans_running() else Color("ff8038")
	if _state == "ready":
		_hint.text = "ENTER   Start wave      /      WASD   Move      /      V   Tactical view"
	elif playing:
		var near := _nearby()
		var action := "F   Restart fan %d" % (near + 1) if near >= 0 else "Reach a stalled fan and press F"
		if are_all_fans_running():
			action = "Cooling online"
		_hint.text = "WAVE %d/2   •   %d LEFT     /     %s" % [wave, _live.size(), action]
		if _avatar:
			_hint.text += "     /     SPACE   Clear nearby     /     V   Camera"
