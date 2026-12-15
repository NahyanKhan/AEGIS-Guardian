extends Node3D


signal board_flip_started()
signal workshop_requested()
signal card_album_requested()

const BOARD := preload("res://game/world/maps/hub_board.gd")
const CHIPS := ["cpu", "gpu", "npu"]
const PORTS := {"thermal":"Thermal Meltdown", "dust":"Dust Storm", "startup":"Startup Swarm", "battery":"Battery Drain"}
const TARGETS := {"cpu":"level_1_cpu", "gpu":"level_2_gpu", "npu":"level_3_npu", "final":"level_4_final"}
const ANGLE := 53.0
const HELP := "WASD  /  ARROWS     Move          F     Enter"
@onready var board: BOARD = $BoardRoot
@onready var camera: Camera3D = $HubCamera
@onready var progress := get_node("/root/Progress")
@onready var loader := get_node("/root/LevelLoader")
var stations := {}
@onready var _rig := preload("res://game/world/maps/v3_player_attach.gd").new()
var avatar: CharacterBody3D:
	get: return _rig.body
var status := Label.new()
var pill := Label.new()
var prompt := Label.new()
var card := PanelContainer.new()
var nearby := ""
var ending := false
var _reveal: Tween
var _toast_time := 0.0
var _angle := ANGLE
var terminals := {}
var _waypoint := ""
var _clock := 0.0
var _secret: Tween
var _banner := Label.new()
var _dialog := PanelContainer.new()
var _answer := LineEdit.new()
var _flash := ColorRect.new()
var _confetti := Node2D.new()
var _dimmed := false
var _card_count := -1


func _ready() -> void:
	# v4 look: Filmic tone map, warm palette, glow only above the HDR threshold.
	# Loaded here, on the main thread, never during the threaded map load.
	load("res://game/world/shaders/ToonStyle.gd").style_map(self, "hub")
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
	terminals.workshop_terminal = board.terminal("workshop_terminal", -9)
	terminals.card_album_terminal = board.terminal("card_album_terminal", 9)
	for id in terminals:
		terminals[id].body_entered.connect(_contact.bind(id, true))
		terminals[id].body_exited.connect(_contact.bind(id, false))
	_hud()
	_secret_ui()
	_sync()
	progress.component_unlocked.connect(_unlock)
	progress.side_mission_completed.connect(_side_done)
	_view(ANGLE)
	get_viewport().size_changed.connect(_resize)
	camera.make_current()
	_rig.attach($BoardRoot/spawn_player, camera)
	if avatar and avatar.has_method("refresh_unlocks"):
		avatar.refresh_unlocks()
	_patrols()
	if not progress.pending_reveal_id.is_empty():
		_sync(progress.pending_reveal_id)
	if loader.is_loading:
		loader.map_loaded.connect(_pending_reveal, CONNECT_ONE_SHOT)
	else:
		_pending_reveal.call_deferred("hub")


func _pending_reveal(id: String) -> void:
	if id != "hub" or ending:
		return
	if progress.pending_reveal_id.is_empty():
		if _secret_due():
			trigger_secret_npu_reveal()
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


func _physics_process(delta: float) -> void:
	if ending or loader.is_loading:
		return
	if _card_count != progress.collected_cards.size():
		_update_album()
	if _toast_time > 0:
		_toast_time -= delta
		if _toast_time <= 0:
			_prompt()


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
	if nearby == "workshop_terminal":
		prompt.text = "[F] UNCLE'S WORKSHOP"
		return
	if nearby == "card_album_terminal":
		prompt.text = "[F] POWER CARDS"
		return
	if nearby.is_empty():
		prompt.text = HELP
		return
	var pad: Dictionary = stations[nearby]
	if nearby in CHIPS and not pad.open:
		prompt.text = "BYTE  •  Not yet, student."
		return
	if nearby == "thermal" and pad.open:
		prompt.text = "[F] REPAIR BAY   /   Thermal Meltdown"
	else:
		prompt.text = ("[F] Enter   " if pad.open else "Locked   ") + pad.label.text


func _unhandled_input(event: InputEvent) -> void:
	if ending or loader.is_loading or _busy() or nearby.is_empty() or not event.is_action_pressed("interact"):
		return
	get_viewport().set_input_as_handled()
	if nearby in terminals:
		_toast_time = 3
		if nearby == "workshop_terminal":
			prompt.text = "RAVI UNCLE   /   Workshop link on standby"
			workshop_requested.emit()
		else:
			_update_album()
			prompt.text = "POWER CARDS   /   %d collected" % progress.collected_cards.size()
			card_album_requested.emit()
		return
	if nearby == "npu" and _secret_due():
		trigger_secret_npu_reveal()
		return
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
	_waypoint = "final"
	for i in 3:
		var id: String = CHIPS[i]
		var pad: Dictionary = stations[id]
		var done: bool = progress.is_unlocked(id) and revealing != id
		var available: bool = i == 0 or stations[CHIPS[i-1]].done
		pad.done = done
		pad.label.scale = Vector3.ONE
		pad.open = available or done
		if available and not done and _waypoint == "final":
			_waypoint = id
		var exposed: bool = id == "npu" and progress.secret_unlocked
		pad.tarp.visible = not done and not exposed
		pad.tarp.transform = Transform3D.IDENTITY
		pad.door.material_override = board.green if done else board.gold
		for segment in pad.fuse:
			segment.material_override = board.green if done else board.copper
		pad.fog.set_shader_parameter("fog_amount", 0.0 if done else 1.0)
		pad.fog.set_shader_parameter("pulse_amount", 1.0 if available and not done else 0.0)
		pad.label.text = id.to_upper() if done or exposed else "???"
		pad.state.text = "✓  ONLINE" if done else ("◎  NEXT" if available else "×  LOCKED")
		# Intel blue only once a chip is unlocked; the next chip to play is copper.
		pad.state.modulate = BOARD.WHITE if done else (BOARD.GOLD if available else BOARD.MUTED)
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
	_update_album()
	for id in PORTS:
		var dock: Dictionary = stations[id]
		dock.open = stations.cpu.done
		dock.done = progress.sides_done.get(id, false)
		dock.state.text = "✓  COMPLETE" if dock.done else ("◇  OPEN" if dock.open else "×  LOCKED")
		# Side missions are not chips: a finished one settles to matte copper, never Intel blue.
		dock.state.modulate = BOARD.WHITE if dock.done else (BOARD.GOLD if dock.open else BOARD.MUTED)
		dock.frame.material_override = board.copper if dock.done else (board.cyan if dock.open else board.steel)
	_prompt()


func _side_done(_id: String) -> void:
	_sync()


func _unlock(id: String) -> void:
	if id == "final":
		play_board_flip_ending()
	else:
		play_unlock_reveal(id)


func play_unlock_reveal(component_id: String) -> void:
	play_unlock_animation(component_id)


func play_unlock_animation(chip_id: String, instant: bool = false) -> void:
	if ending or chip_id not in CHIPS or not progress.is_unlocked(chip_id):
		return
	_close_secret()
	if _reveal:
		_reveal.kill()
	if instant:
		_stamp()
		_view(ANGLE)
		_returned()
		return
	_sync(chip_id)
	var pad: Dictionary = stations[chip_id]
	_rig.lock(true)
	board.arrow.hide()
	_reveal = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_reveal.tween_method(_view, _angle, 90.0, 1.1)
	_blow_cover(_reveal, pad.tarp)
	_reveal.parallel().tween_property(pad.fog, "shader_parameter/fog_amount", 0.0, 1.0)
	_reveal.tween_callback(pad.tarp.hide)
	for segment in pad.fuse:
		_reveal.tween_callback(segment.set.bind("material_override", board.green))
		_reveal.tween_interval(.15)
	_reveal.tween_callback(_stamp)
	_reveal.tween_property(pad.label, "scale", Vector3.ONE * 1.45, .18)
	_reveal.tween_property(pad.label, "scale", Vector3.ONE, .22)
	_reveal.tween_interval(.5)
	_reveal.tween_method(_view, 90.0, ANGLE, 1.2)
	_reveal.finished.connect(_returned, CONNECT_ONE_SHOT)


func _returned() -> void:
	_rig.lock(false)
	if _secret_due():
		trigger_secret_npu_reveal()


func _blow_cover(tween: Tween, tarp: Node3D) -> void:
	tween.tween_property(tarp, "position", Vector3(5,7,-9), 1.0)
	tween.parallel().tween_property(tarp, "rotation:z", -1.5, 1.0)
	tween.parallel().tween_property(tarp, "scale", Vector3.ONE*.01, 1.0)


func _stamp() -> void:
	_sync()
	if avatar and avatar.has_method("refresh_unlocks"):
		avatar.refresh_unlocks()
	var audio := get_node_or_null("/root/AudioManager")
	if audio and audio.has_method("play") and DisplayServer.get_name() != "headless":
		var chime := create_tween()
		for cue in ["chip_root","chip_third","chip_fifth"]:
			chime.tween_callback(audio.play.bind(cue))
			chime.tween_interval(.17)


func play_board_flip_ending() -> void:
	if ending:
		return
	ending = true
	_close_secret()
	board.arrow.hide()
	_rig.lock(true)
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
	style.bg_color = Color("14251ef5")
	style.border_color = Color("9a7648")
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
	var header := PanelContainer.new()
	_panel(ui,header)
	header.position = Vector2(30,22)
	var stack := VBoxContainer.new()
	header.add_child(stack)
	_text(stack,Label.new(),"MOTHERBOARD HUB",30,BOARD.WHITE)
	_text(stack,status,"",21,BOARD.GOLD)
	var badges := PanelContainer.new()
	_panel(ui,badges)
	_text(badges,pill,"",23,BOARD.WHITE)
	badges.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT,Control.PRESET_MODE_MINSIZE,38)
	badges.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var footer := PanelContainer.new()
	_panel(ui,footer)
	_text(footer,prompt,HELP,23,BOARD.WHITE)
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM,Control.PRESET_MODE_MINSIZE,18)
	footer.grow_horizontal = Control.GROW_DIRECTION_BOTH
	footer.grow_vertical = Control.GROW_DIRECTION_BEGIN
	card.name = "EndingCard"
	_panel($HUD,card)
	var lines := VBoxContainer.new()
	card.add_child(lines)
	var messages := [
		"Intel AI PC unlocked. You are worthy.",
		"Intel Core Ultra 5 · 7 · 9, AI PC",
		"Played on: Core Ultra 5 125H",
		"CPU directs   •   GPU draws   •   NPU predicts locally"
	]
	for i in messages.size():
		var line := Label.new()
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_text(lines,line,messages[i],[43,30,23,21][i],[BOARD.WHITE,BOARD.GOLD,BOARD.MUTED,BOARD.WHITE][i])
	card.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM,Control.PRESET_MODE_MINSIZE,96)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	card.modulate.a = 0
	card.hide()


func _busy() -> bool:
	return (_reveal and _reveal.is_running()) or (_secret and _secret.is_running()) or _dialog.visible


func _process(delta: float) -> void:
	_clock += delta
	board.fan.rotate_y(delta*1.8)
	board.arrow.visible = not ending and not _busy()
	if board.arrow.visible:
		board.arrow.position = stations[_waypoint].area.position + Vector3(0,3.4+sin(_clock*3.8)*.45,-4.9)


func _patrols() -> void:
	var factory := get_node_or_null("/root/EnemyFactory")
	if DisplayServer.get_name() == "headless" or not factory or not factory.has_method("has_def"):
		return
	if not factory.has_def("glitch_patrol"):
		return
	for i in 2:
		var anchor: Marker3D = board.get_node("patrol_spawn_%d" % i)
		var unit: Node3D = factory.spawn("glitch_patrol",to_local(anchor.global_position),{"aggression":.15})
		if unit:
			add_child(unit)


func _update_album() -> void:
	_card_count = progress.collected_cards.size()
	terminals.card_album_terminal.get_node("Count").text = "CARDS  /  %d" % _card_count


func _secret_due() -> bool:
	return progress.is_unlocked("cpu") and progress.is_unlocked("gpu") and not progress.secret_unlocked and not progress.is_unlocked("npu")


func _secret_ui() -> void:
	var ui := $HUD/Interface
	ui.add_child(_confetti)
	_confetti.hide()
	for i in 36:
		var piece := ColorRect.new()
		piece.size = Vector2(13,24)
		piece.color = [BOARD.GOLD, BOARD.WHITE, Color("ea764c")][i%3]
		piece.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_confetti.add_child(piece)
	_text(ui,_banner,"All unlocked!",64,BOARD.WHITE)
	_banner.add_theme_constant_override("outline_size",12)
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_banner.hide()
	ui.add_child(_flash)
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash.color = Color(1,.04,.02,0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel(ui,_dialog)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",18)
	_dialog.add_child(column)
	_text(column, Label.new(), "BYTE   /   SECRET SIGNAL", 23, BOARD.GOLD)
	_text(column, Label.new(), "You thought that was everything? I have one more secret. Are you brave enough?", 27, BOARD.WHITE)
	var row := HBoxContainer.new()
	column.add_child(row)
	row.add_child(_answer)
	_answer.placeholder_text = "Type yes"
	_answer.max_length = 40
	_answer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_answer.add_theme_font_size_override("font_size",26)
	_answer.text_submitted.connect(submit_secret_consent)
	var confirm := Button.new()
	confirm.text = "Confirm"
	confirm.custom_minimum_size = Vector2(185,56)
	confirm.add_theme_font_size_override("font_size",24)
	confirm.pressed.connect(func(): submit_secret_consent(_answer.text))
	row.add_child(confirm)
	_dialog.set_anchors_and_offsets_preset(Control.PRESET_CENTER,Control.PRESET_MODE_MINSIZE)
	_dialog.anchor_top = .72
	_dialog.anchor_bottom = .72
	_dialog.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_dialog.grow_vertical = Control.GROW_DIRECTION_BOTH
	_dialog.hide()


func trigger_secret_npu_reveal() -> void:
	if ending or not _secret_due() or _dialog.visible or (_secret and _secret.is_running()):
		return
	if _reveal and _reveal.is_running():
		_reveal.kill()
		_sync()
		_view(ANGLE)
	_rig.lock(true)
	board.arrow.hide()
	if DisplayServer.get_name() == "headless":
		_blackout()
		_show_question()
		return
	_banner.show()
	_confetti.show()
	_secret = create_tween()
	_secret.tween_method(_burst,0.0,1.0,1.2)
	_secret.tween_callback(_blackout)
	_secret.tween_property(_flash,"color:a",.36,.08)
	_secret.tween_property(_flash,"color:a",0.0,.28)
	_blow_cover(_secret,stations.npu.tarp)
	_secret.tween_callback(_show_question)


func _burst(t: float) -> void:
	var centre := get_viewport().get_visible_rect().size*.5
	for i in _confetti.get_child_count():
		var piece := _confetti.get_child(i) as ColorRect
		piece.position = centre + Vector2(sin(i*13.2)*720*t,650*t*t-(420+250*sin(i*5.4))*t)
		piece.rotation = i + t*(i%5+4)


func _blackout() -> void:
	_banner.hide()
	_confetti.hide()
	_dimmed = true
	board.style.set_world_dust_dim(board,.55)
	$Key.light_energy = .12
	$WorldEnvironment.environment.ambient_light_energy = .13


func _show_question() -> void:
	stations.npu.tarp.hide()
	_dialog.show()
	_answer.grab_focus()


func _close_secret() -> void:
	if _secret:
		_secret.kill()
		_secret = null
	_banner.hide()
	_confetti.hide()
	_flash.color.a = 0
	_answer.release_focus()
	_dialog.hide()
	if _dimmed:
		board.style.set_world_dust_dim(board,0)
		board.style.style_map(self,"hub")
		_dimmed = false


func submit_secret_consent(text: String) -> bool:
	if not _dialog.visible or not _secret_due():
		return false
	if text.strip_edges().to_lower() not in ["yes","y","yeah","yep","haan","ha","ok","okay","sure"]:
		_answer.clear()
		_answer.placeholder_text = "Type yes when ready"
		_answer.grab_focus()
		return false
	progress.secret_unlocked = true
	if not progress.save_progress():
		push_warning("Could not save secret reveal")
	_close_secret()
	_sync()
	_rig.lock(false)
	return true
