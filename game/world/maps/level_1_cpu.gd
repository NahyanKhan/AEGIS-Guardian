extends Node3D

signal level_completed(level_id: String, success: bool)

const ID := "level_1_cpu"
const DATA := "res://game/missions/data/level_1_cpu.json"
const LAYOUT := preload("res://game/world/maps/core_layout.gd")
const HELP := "WASD   Move       F   Switch route       SPACE   Clear nearby"
@onready var layout: LAYOUT = $Layout
@onready var factory := get_node("/root/EnemyFactory")
@onready var loader := get_node("/root/LevelLoader")
var mission: Dictionary
var wave := 0
var overload := 0
var _state := "ready"
var _routes := ["P","P","P","P"]
var _live := {}
var _near := -1
var _avatar: CharacterBody3D
var _camera: Camera3D
var _tactical := false
var _south_wall: Array[MeshInstance3D] = []
var _heading := Label.new()
var _meter := Label.new()
var _hint := Label.new()
var _result := CenterContainer.new()
var _title := Label.new()
var _retry := Button.new()
var _return := Button.new()


func _ready() -> void:
	mission = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	$proof_camera.look_at(to_global(Vector3(4,1,-14)))
	_detail_landmarks()
	for i in 4:
		layout.pads[i].body_entered.connect(_contact.bind(i,true))
		layout.pads[i].body_exited.connect(_contact.bind(i,false))
	var events := get_node_or_null("/root/GameEvents")
	if events and events.has_signal("player_hp_changed"):
		events.connect("player_hp_changed", _hp_changed)
	_build_ui()
	_preview.call_deferred()


func _preview() -> void:
	if not is_inside_tree() or get_tree().get_first_node_in_group("player"):
		return
	_avatar = layout.avatar($spawn_player.position)
	_camera = Camera3D.new()
	_camera.name = "PreviewCamera"
	add_child(_camera)
	_set_view(false)
	_camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _detail_landmarks() -> void:
	# Keep the kit's collision shapes intact. Only the south wall's visual
	# crosses the follow camera's sightline near the entry.
	for piece in layout.get_children():
		if piece.scene_file_path == layout.wall_tile.resource_path and piece.position.z > 27:
			_south_wall.append(piece.get_node("Surface"))
		elif piece.scene_file_path == layout.pillar_tile.resource_path:
			for i in 3:
				layout.block(piece, Vector3(0,5.1+i*0.25,0), Vector3(2.5,0.15,2.5), layout.dark)
			layout.block(piece, Vector3(0,5.72,0), Vector3(2.1,0.09,2.1), layout.blue)
		elif piece is Label3D and piece.text == "CORE  /  01":
			# Tilt the sign toward both viewpoints and keep the letters clear of the lintel.
			var panel := layout.block(self, Vector3(0,8.55,-24.55), Vector3(12,2.6,0.55), layout.dark)
			panel.rotation.x = -0.4
			piece.transform = panel.transform.translated_local(Vector3(0,0,0.32))
			piece.font_size = 46
			layout.block(panel, Vector3(0,-1.17,0.29), Vector3(11.6,0.09,0.08), layout.blue)
	for pad in layout.pads:
		for side in [-1,1]:
			layout.block(pad, Vector3(side*2.85,0.48,0), Vector3(0.38,0.86,4.5), layout.dark)
			layout.block(pad, Vector3(side*2.85,0.95,0), Vector3(0.29,0.09,4.3), layout.blue)


func _set_view(tactical: bool) -> void:
	_tactical = tactical
	if tactical:
		_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		_camera.size = 65.0
		_camera.position = Vector3(0,76,47)
		_camera.look_at(global_position)
	else:
		_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		_camera.fov = 60.0
		_camera.global_position = _avatar.global_position + Vector3(0,7,11.5)
		_camera.look_at(_avatar.global_position + Vector3(0,1.4,-5))
	for surface in _south_wall:
		surface.visible = tactical
	_update_ui()


func _process(delta: float) -> void:
	if not _camera:
		return
	var player := get_tree().get_first_node_in_group("player")
	if player:
		var external := player.find_children("*","Camera3D",true,false)
		if not external.is_empty():
			if _camera.current:
				external[0].make_current()
			_camera.queue_free()
			_camera = null
			_avatar.queue_free()
			_avatar = null
			for surface in _south_wall:
				surface.show()
			_update_ui()
			return
	if not _tactical and _camera.current:
		var target := _avatar.global_position + Vector3(0,7,11.5)
		_camera.global_position = _camera.global_position.lerp(target, 1.0-exp(-12.0*delta))
		_camera.look_at(_avatar.global_position + Vector3(0,1.4,-5))


func get_warmup_resources() -> Array:
	var resources: Array = []
	resources.append_array(layout.kit.get_warmup_materials())
	resources.append(layout.kit.WARMUP_SCENE)
	return resources


func get_level_state() -> String:
	return _state


func get_lane_state(lane_id: String) -> Dictionary:
	if not layout.lanes.has(lane_id):
		return {}
	var lane: Dictionary = layout.lanes[lane_id]
	var route: String = _routes[lane.pair]
	return {"id":lane_id, "type":lane.type, "pair":lane.pair, "route":route, "active":route == lane.type}


# World-space query. The return value is the selected outgoing lane in this bank.
func get_active_lane_for_position(pos: Vector3) -> String:
	var local := to_local(pos)
	if absf(local.x) > 28 or absf(local.z) > 24:
		return ""
	var pair := clampi(floori((local.x+28.0)/14.0),0,3)
	return _destination(pair, int(local.x > layout.lanes["lane_p_%d" % pair].x))


func _destination(pair: int, branch: int) -> String:
	if _routes[pair] == "P":
		return "lane_p_%d" % pair
	return "lane_e_%d" % (pair*2+branch)


func toggle_lane_switch(index: int) -> void:
	if index < 0 or index >= 4 or _state in ["failed","won"]:
		return
	_routes[index] = "E" if _routes[index] == "P" else "P"
	layout.route(index,_routes[index])
	_update_ui()
	if has_node("/root/GameEvents"):
		var events := get_node("/root/GameEvents")
		if events.has_signal("lane_switched"):
			events.emit_signal("lane_switched", _destination(index,0))


func _contact(body: Node3D, index: int, entered: bool) -> void:
	if body != _avatar and not body.is_in_group("player"):
		return
	if entered:
		_near = index
	elif _near == index:
		_near = -1
	_update_ui()


func _hp_changed(hp: float, _maximum: float) -> void:
	if hp <= 0 and _state == "active":
		trigger_fail("Player offline")


func start_level() -> void:
	if _state == "active":
		return
	var retrying := _state != "ready"
	_result.hide()
	_state = "active"
	wave = 0
	overload = 0
	if retrying and _avatar:
		_avatar.position = $spawn_player.position
		_avatar.velocity = Vector3.ZERO
		_near = -1
	if retrying:
		for i in 4:
			_routes[i] = "P"
			layout.route(i,"P")
	_next_wave()


func _next_wave() -> void:
	if _state != "active" or not _live.is_empty() or not is_inside_tree():
		return
	if wave == mission.waves.size():
		trigger_win()
		return
	var entries: Array = mission.waves[wave]
	var needed := 0
	for entry in entries:
		needed += int(entry.count)
	if needed <= 0 or factory.active_count() + needed > 8:
		trigger_fail("Enemy capacity exceeded")
		return
	wave += 1
	var light := 0
	var heavy := 0
	for entry in entries:
		for i in int(entry.count):
			var zone: String = entry.spawn_zone
			var pair := 1
			var branch := 0
			var spawn: Marker3D = $boss_spawn
			if zone == "lane_e":
				pair = light % 4
				branch = int(light >= 4)
				spawn = layout.lanes["lane_e_%d" % (pair*2+branch)].marker
				light += 1
			elif zone == "lane_p":
				pair = 3-heavy
				spawn = layout.lanes["lane_p_%d" % pair].marker
				heavy += 1
			var unit: CharacterBody3D = factory.spawn(entry.archetype, to_local(spawn.global_position),
				{"lane_id":String(spawn.name), "wave":wave})
			if not unit:
				trigger_fail("Enemy unavailable")
				return
			add_child(unit)
			_live[unit.get_instance_id()] = unit
			unit.tree_exited.connect(_exited.bind(unit.get_instance_id()), CONNECT_ONE_SHOT)
			if unit.get_meta("is_v3_stub",false):
				unit.set_meta("pair",pair)
				unit.set_meta("branch",branch)
				unit.set_meta("entry_z",unit.position.z)
				unit.set_meta("in_optimal_lane",false)
				if entry.archetype == "boss_bottleneck":
					unit.set("hp", 90.0)
					unit.set("max_hp",90.0)
				_tag(unit,false)
	_update_ui()


func _exited(key: int) -> void:
	if not _live.erase(key) or _state != "active" or not is_inside_tree():
		return
	if _live.is_empty():
		_next_wave.call_deferred()
	else:
		_update_ui()


func _tag(unit: CharacterBody3D, optimal: bool) -> void:
	var tag := unit.get_node("Tag") as Label3D
	var kind: String = unit.get_meta("enemy_type")
	var wants := "P" if kind in ["load_crusher","boss_bottleneck"] else "E"
	var title := {"thread_mite":"MITE","load_crusher":"CRUSHER","interrupt_imp":"IMP","boss_bottleneck":"BOTTLENECK"}
	tag.text = ("✓ " if optimal else "") + title[kind] + " [" + wants + "]"
	tag.pixel_size = 0.023
	tag.position.y = 3.2 if kind == "boss_bottleneck" else 2.65
	tag.modulate = Color("63ffb1") if optimal else Color("ffcb76")
	unit.get_node("Band").material_override = layout.blue if optimal else layout.gold
	unit.set_meta("in_optimal_lane",optimal)


func _route_stub(unit: CharacterBody3D, delta: float) -> void:
	var pair: int = unit.get_meta("pair")
	var dest := _destination(pair,unit.get_meta("branch"))
	var lane: Dictionary = layout.lanes[dest]
	var kind: String = unit.get_meta("enemy_type")
	var heavy := kind in ["load_crusher","boss_bottleneck"]
	unit.position.x = move_toward(unit.position.x,lane.x,delta*3.5)
	# Stagger light loads where two feeders share a P lane. Keep the boss
	# behind its escort without changing the spawn markers.
	var speed := 1.55 if heavy else (2.15 if unit.get_meta("branch") == 0 else 2.95)
	unit.position.z += delta * speed
	var aligned := absf(unit.position.x - lane.x) < 0.85
	var optimal: bool = aligned and (heavy == (lane.type == "P"))
	if unit.get_meta("in_optimal_lane") != optimal:
		_tag(unit,optimal)
	if optimal:
		# VA1 capsules have inert hurtboxes. Correct routing processes their work.
		unit.set("hp",maxf(0.0,unit.get("hp") - 5.0*delta))
	if unit.get("hp") <= 0:
		unit.queue_free()
	elif unit.position.z >= 22:
		overload = mini(100,overload+35)
		unit.position.z = unit.get_meta("entry_z")
		_update_ui()
		if overload == 100:
			trigger_fail()


func _physics_process(delta: float) -> void:
	if loader.is_loading or _state in ["won","failed"]:
		return
	if _avatar:
		var motion := Input.get_vector("move_left","move_right","move_forward","move_back")
		_avatar.velocity = Vector3(motion.x*13,-3,motion.y*13)
		_avatar.move_and_slide()
	if _state == "active":
		for unit in _live.values():
			if _state != "active":
				break
			if not unit.is_queued_for_deletion() and unit.get_meta("is_v3_stub",false):
				_route_stub(unit,delta)


func _unhandled_input(event: InputEvent) -> void:
	if loader.is_loading or _state in ["failed","won"]:
		return
	if _camera and _camera.current and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V:
		_set_view(not _tactical)
	elif _state == "ready" and event.is_action_pressed("ui_accept"):
		start_level()
	elif event.is_action_pressed("interact") and _near >= 0:
		toggle_lane_switch(_near)
	elif _avatar and event.is_action_pressed("dodge"):
		var nearest: Node3D
		var radius := 6.0
		for unit in _live.values():
			var distance := _avatar.position.distance_to(unit.position)
			if distance < radius and not unit.is_queued_for_deletion():
				nearest = unit
				radius = distance
		if nearest:
			nearest.queue_free()
	else:
		return
	get_viewport().set_input_as_handled()


func clear_current_wave_for_test() -> void:
	if _state == "active":
		for unit in _live.values():
			unit.queue_free()


func trigger_win() -> void:
	if _state != "active":
		return
	_finish(true,"Core online")


func trigger_fail(reason: String = "Core overloaded") -> void:
	if _state == "active":
		_finish(false,reason)


func _finish(success: bool, message: String) -> void:
	_state = "won" if success else "failed"
	for unit in _live.values():
		unit.queue_free()
	_live.clear()
	if success:
		var campaign := get_node("/root/Progress")
		if not campaign.is_unlocked("cpu"):
			campaign.pending_reveal_id = "cpu"
		campaign.unlock("cpu")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_title.text = message
	_retry.visible = not success
	_result.show()
	_hint.hide()
	_update_ui()
	if success:
		if DisplayServer.get_name() == "headless":
			_return.grab_focus()
		else:
			play_post_win_proof()
	else:
		_retry.grab_focus()
	level_completed.emit(ID,success)


func play_post_win_proof() -> void:
	preload("res://game/proof/ProofRegistry.gd").present(ID, self, _result, _return)


func _hub() -> void:
	if loader.is_loading:
		return
	if get_tree().current_scene == self and loader.get_current_map_node() != self:
		queue_free()
	loader.go_to("hub")


func _build_ui() -> void:
	var ui := Control.new()
	$HUD.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for item in [_heading,_meter,_hint]:
		ui.add_child(item)
		item.add_theme_font_size_override("font_size",26)
		item.add_theme_constant_override("outline_size",6)
	_heading.position = Vector2(38,28)
	_meter.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_meter.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE,Control.PRESET_MODE_MINSIZE,30)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE,Control.PRESET_MODE_MINSIZE,26)
	ui.add_child(_result)
	_result.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("091829")
	style.border_color = Color("379dd9")
	style.set_border_width_all(2)
	style.set_corner_radius_all(18)
	style.set_content_margin_all(40)
	panel.add_theme_stylebox_override("panel",style)
	_result.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation",20)
	panel.add_child(stack)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size",44)
	stack.add_child(_title)
	for button in [_retry,_return]:
		stack.add_child(button)
		button.custom_minimum_size = Vector2(400,60)
		button.add_theme_font_size_override("font_size",24)
	_retry.text = "Retry"
	_retry.pressed.connect(start_level)
	_return.text = "Return to Motherboard Hub"
	_return.pressed.connect(_hub)
	_result.hide()
	_update_ui()


func _update_ui() -> void:
	_heading.text = "01   /   THE CORE COMPLEX"
	if wave > 0:
		_heading.text += "     •     WAVE %d / 4" % wave
	_meter.text = "LOADS   %d      /      OVERLOAD   %d%%" % [_live.size(),overload]
	_meter.modulate = LAYOUT.AMBER if overload > 0 else LAYOUT.BLUE
	_hint.visible = _state in ["ready","active"]
	_hint.text = HELP if _avatar else "F   Switch route"
	if _state == "ready":
		_hint.text = "ENTER   Start wave     /     WASD   Move     /     F   Switch route"
	elif _near >= 0:
		_hint.text = "F    Route bank %d to [%s]" % [_near+1, "E" if _routes[_near] == "P" else "P"]
	if _camera:
		_hint.text += "       V   Follow" if _tactical else "       V   Tactical"
