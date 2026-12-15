extends Node3D

signal board_flip_started()

const BOARD := preload("res://game/world/maps/hub_board.gd")
const CHIPS := ["cpu", "gpu", "npu"]
const PORTS := {"thermal":"Thermal Meltdown", "dust":"Dust Storm", "startup":"Startup Swarm", "battery":"Battery Drain"}
const TARGETS := {"cpu":"level_1_cpu", "gpu":"level_2_gpu", "npu":"level_3_npu", "final":"level_4_final"}
const ANGLE := 58.0
const HELP := "WASD  /  ARROWS     Move          F     Enter"
@onready var board: BOARD = $BoardRoot
@onready var camera: Camera3D = $HubCamera
@onready var progress := get_node("/root/Progress")
@onready var loader := get_node("/root/LevelLoader")
var stations := {}
var avatar: CharacterBody3D
var status := Label.new()
var pill := Label.new()
var prompt := Label.new()
var card := PanelContainer.new()
var nearby := ""
var ending := false
var _reveal: Tween
var _toast_time := 0.0
var _angle := ANGLE


func _ready() -> void:
	board.build()
	var positions := [Vector3(-14,0,1), Vector3(0,0,-12), Vector3(14,0,1)]
	for i in 3:
		stations[CHIPS[i]] = board.station(CHIPS[i], positions[i], "chip", "???")
	stations.final = board.station("final", Vector3.ZERO, "socket", "SOCKET")
	for i in PORTS.size():
		var id: String = PORTS.keys()[i]
		stations[id] = board.station(id, Vector3((i-1.5)*11,0,15.6), "port", PORTS[id])
	for id in stations:
		stations[id].area.body_entered.connect(_contact.bind(id, true))
		stations[id].area.body_exited.connect(_contact.bind(id, false))
	_hud()
	_sync()
	progress.component_unlocked.connect(_unlock)
	progress.side_mission_completed.connect(_side_done)
	_view(ANGLE)
	get_viewport().size_changed.connect(_resize)
	camera.make_current()
	_find_player.call_deferred()
	if not progress.pending_reveal_id.is_empty():
		_sync(progress.pending_reveal_id)
		if loader.is_loading:
			loader.map_loaded.connect(_pending_reveal, CONNECT_ONE_SHOT)
		else:
			_pending_reveal.call_deferred("hub")


func _pending_reveal(id: String) -> void:
	if id != "hub" or progress.pending_reveal_id.is_empty():
		return
	play_unlock_reveal(progress.pending_reveal_id)
	progress.pending_reveal_id = ""
	if not progress.save_progress():
		push_warning("Could not save hub reveal")


func get_warmup_resources() -> Array:
	# VB2 filters for paths. TileWarmup draws all variants, and the three
	# live pads draw the fog shader during those same two loading frames.
	var resources: Array = []
	resources.append_array(board.kit.get_warmup_materials())
	resources.append(stations.cpu.fog)
	resources.append(board.kit.WARMUP_SCENE)
	return resources


func _resize() -> void:
	_view(_angle)


func _view(degrees: float) -> void:
	_angle = degrees
	var rad := deg_to_rad(degrees)
	camera.position = Vector3(0, sin(rad), cos(rad)) * 64.0
	camera.rotation.x = -rad
	var size := get_viewport().get_visible_rect().size
	camera.size = maxf(51.0 * sin(rad), 55.0 * size.y / size.x)


func _find_player() -> void:
	if not is_inside_tree() or find_child("Player", true, false) or get_tree().get_first_node_in_group("player"):
		return
	avatar = CharacterBody3D.new()
	avatar.name = "HubAvatar"
	avatar.collision_layer = 2
	avatar.collision_mask = 1
	avatar.position = $BoardRoot/spawn_player.position
	add_child(avatar)
	var hit := CollisionShape3D.new()
	hit.shape = CapsuleShape3D.new()
	hit.position.y = 1
	avatar.add_child(hit)
	var white := StandardMaterial3D.new()
	white.albedo_color = Color.WHITE
	white.emission_enabled = true
	white.emission = Color("8abaff")
	board.box(avatar, Vector3(0,0.83,0), Vector3(0.85,1.1,0.85), board.gold, 8)
	board.box(avatar, Vector3(0,1.65,0), Vector3(1.25,0.84,1.05), white)
	board.box(avatar, Vector3(0,1.73,-0.48), Vector3(1.07,0.52,0.3), board.ink)
	board.box(avatar, Vector3(0,1.75,-0.65), Vector3(0.67,0.14,0.06), board.cyan)
	for s in [-1,1]:
		board.box(avatar, Vector3(s*0.58,1,0), Vector3(0.28,0.6,0.57), white)
		board.box(avatar, Vector3(s*0.27,0.2,0), Vector3(0.38,0.4,0.6), board.ink)


func _physics_process(delta: float) -> void:
	if ending or loader.is_loading:
		return
	if _toast_time > 0:
		_toast_time -= delta
		if _toast_time <= 0:
			_prompt()
	if avatar:
		var axis := Input.get_vector("move_left","move_right","move_forward","move_back")
		axis += Input.get_vector("ui_left","ui_right","ui_up","ui_down")
		axis = axis.limit_length()
		avatar.velocity = Vector3(axis.x*9, -3, axis.y*9)
		if axis.length_squared() > 0.01:
			avatar.rotation.y = atan2(-axis.x,-axis.y)
		avatar.move_and_slide()


func _contact(body: Node3D, id: String, entered: bool) -> void:
	if body != avatar and body.name != "Player" and not body.is_in_group("player"):
		return
	if entered:
		nearby = id
	elif nearby == id:
		nearby = ""
	_toast_time = 0
	_prompt()


func _prompt() -> void:
	if nearby.is_empty():
		prompt.text = HELP
		return
	var pad: Dictionary = stations[nearby]
	prompt.text = ("F   /   Enter     " if pad.open else "Locked     ") + pad.label.text


func _unhandled_input(event: InputEvent) -> void:
	if ending or loader.is_loading or nearby.is_empty() or not event.is_action_pressed("interact"):
		return
	get_viewport().set_input_as_handled()
	if not stations[nearby].open:
		return
	var target: String = TARGETS.get(nearby, "side_" + nearby)
	if not loader.has_map(target):
		prompt.text = "Port offline (Tier 2)" if PORTS.has(nearby) else "Sector offline"
		_toast_time = 2.3
		return
	# A directly launched preview is outside LevelLoader's ownership.
	if get_tree().current_scene == self and loader.get_current_map_node() != self:
		queue_free()
	loader.go_to(target)


func _sync(revealing := "") -> void:
	var count := 0
	var badges := PackedStringArray()
	for i in 3:
		var id: String = CHIPS[i]
		var pad: Dictionary = stations[id]
		var done: bool = progress.is_unlocked(id) and revealing != id
		var available: bool = i == 0 or stations[CHIPS[i-1]].done
		pad.done = done
		pad.open = available or done
		pad.fog.set_shader_parameter("fog_amount", 0.0 if done else 1.0)
		pad.fog.set_shader_parameter("pulse_amount", 1.0 if available and not done else 0.0)
		pad.label.text = id.to_upper() if done else "???"
		pad.state.text = "✓  ONLINE" if done else ("◎  NEXT" if available else "×  LOCKED")
		pad.state.modulate = BOARD.GREEN if done else (BOARD.BLUE if available else BOARD.MUTED)
		pad.frame.material_override = board.green if done else (board.cyan if available else board.steel)
		badges.append(("✓  " + id.to_upper()) if done else ("◎  ???" if available else "×  ???"))
		if done:
			count += 1
	pill.text = "     /     ".join(badges)
	var socket: Dictionary = stations.final
	var opened := count == 3
	board.socket_open(opened, opened and not socket.open and is_node_ready())
	socket.open = opened
	socket.state.text = "◇  ENTER" if opened else "×  LOCKED"
	socket.state.modulate = BOARD.GOLD if opened else BOARD.MUTED
	socket.frame.material_override = board.cyan if opened else board.steel
	status.text = ["I/O ready for Level 1", "CPU online — I/O ready for Level 2",
		"CPU + GPU online — I/O ready for Level 3", "All engines online — Centre Socket unlocked"][count]
	for id in PORTS:
		var dock: Dictionary = stations[id]
		dock.open = stations.cpu.done
		dock.done = progress.sides_done.get(id, false)
		dock.state.text = "✓  COMPLETE" if dock.done else ("◇  OPEN" if dock.open else "×  LOCKED")
		dock.state.modulate = BOARD.GREEN if dock.done else (BOARD.BLUE if dock.open else BOARD.MUTED)
		dock.frame.material_override = board.green if dock.done else (board.cyan if dock.open else board.steel)
	_prompt()


func _side_done(_id: String) -> void:
	_sync()


func _unlock(id: String) -> void:
	if id == "final":
		play_board_flip_ending()
	else:
		play_unlock_reveal(id)


func play_unlock_reveal(component_id: String) -> void:
	if ending or not CHIPS.has(component_id) or not progress.is_unlocked(component_id):
		return
	if _reveal:
		_reveal.kill()
	_sync(component_id)
	_reveal = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_reveal.tween_method(_view, _angle, 90.0, 0.55)
	_reveal.tween_property(stations[component_id].fog, "shader_parameter/fog_amount", 0.0, 0.75)
	_reveal.tween_callback(_sync)
	_reveal.tween_interval(0.35)
	_reveal.tween_method(_view, 90.0, ANGLE, 0.6)


func play_board_flip_ending() -> void:
	if ending:
		return
	ending = true
	board_flip_started.emit()
	if _reveal:
		_reveal.kill()
	if avatar:
		avatar.hide()
	$HUD/Interface.hide()
	$BoardRoot/NavigationRegion3D.enabled = false
	$BoardRoot/NavigationRegion3D.top_level = true
	board.underside.show()
	var flip := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	flip.tween_method(_view, _angle, 90.0, 0.55)
	flip.tween_property(board, "rotation:x", PI, 1.8)
	flip.tween_callback(card.show)
	flip.tween_property(card, "modulate:a", 1.0, 0.45)
	await flip.finished


func _text(parent: Control, label: Label, caption: String, points: int, tint: Color) -> void:
	label.text = caption
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)


func _panel(parent: Node, panel: PanelContainer) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("0d1c30")
	style.border_color = Color("254663")
	style.set_border_width_all(1)
	style.set_corner_radius_all(22)
	style.content_margin_left = 28
	style.content_margin_right = 28
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)


func _hud() -> void:
	var ui := Control.new()
	ui.name = "Interface"
	$HUD.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var title := Label.new()
	_text(ui,title,"MOTHERBOARD HUB",34,BOARD.WHITE)
	title.position = Vector2(45,23)
	_text(ui,status,"",22,BOARD.BLUE)
	status.position = Vector2(46,70)
	var badges := PanelContainer.new()
	_panel(ui,badges)
	_text(badges,pill,"",23,BOARD.WHITE)
	badges.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT,Control.PRESET_MODE_MINSIZE,38)
	badges.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_text(ui,prompt,HELP,23,BOARD.WHITE)
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE,Control.PRESET_MODE_MINSIZE,32)
	card.name = "EndingCard"
	_panel($HUD,card)
	var lines := VBoxContainer.new()
	card.add_child(lines)
	var messages := [
		"Intel AI PC unlocked. You are worthy.",
		"Intel Core Ultra 5 · 7 · 9, AI PC",
		"Played on: Core Ultra 5 125H",
		"The CPU sends work to the right core.    •    The GPU draws in parallel.    •    The NPU keeps AI private and efficient on the device."
	]
	for i in messages.size():
		var line := Label.new()
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_text(lines,line,messages[i],[43,30,23,21][i],[BOARD.WHITE,BOARD.BLUE,BOARD.MUTED,BOARD.WHITE][i])
	card.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM,Control.PRESET_MODE_MINSIZE,96)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	card.modulate.a = 0
	card.hide()
