extends Node3D

signal level_completed(level_id: String, success: bool)

const ID := "level_2_gpu"
const DATA := "res://game/missions/data/level_2_gpu.json"
const LAYOUT := preload("res://game/world/maps/forge_layout.gd")
const METER := "FRAME RATE STABILITY"
const THRESHOLD := 35.0
const RADIUS := 12.0

@onready var layout: LAYOUT = $Layout
@onready var loader := get_node("/root/LevelLoader")
@onready var factory := get_node("/root/EnemyFactory")
@onready var events := get_node_or_null("/root/GameEvents")

var mission: Dictionary
var wave := 0
var frame_meter: float = 75.0
var _state := "ready"
var _live := {}
var _rendered := [false,false,false,false]
var _held := [false,false,false,false]
var _reveals: Array[Tween] = [null,null,null,null]
var _pulse_time := 0.0
var _avatar: CharacterBody3D
var _camera: Camera3D
var _tactical := false
var _combat_hud: Node
var _heading := Label.new()
var _counts := Label.new()
var _meter := Label.new()
var _bar := ProgressBar.new()
var _hint := Label.new()
var _result := CenterContainer.new()
var _title := Label.new()
var _retry := Button.new()
var _return := Button.new()


func _ready() -> void:
	mission = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	$proof_camera.look_at(to_global(Vector3(4,2,-5)))
	for i in 4:
		layout.pillars[i].body_entered.connect(_contact.bind(i,true))
		layout.pillars[i].body_exited.connect(_contact.bind(i,false))
	if events and events.has_signal("player_hp_changed"):
		events.connect("player_hp_changed",_hp_changed)
	_build_ui()
	for i in 4:
		revert_district_to_wireframe(i)
	_preview.call_deferred()
	_find_hud.call_deferred()
	get_tree().node_added.connect(_added)


func _added(node: Node) -> void:
	if node.name == "CombatHUD":
		_find_hud.call_deferred()


func _find_hud() -> void:
	if not is_inside_tree():
		return
	var hud := get_tree().root.find_child("CombatHUD",true,false)
	if hud and hud != _combat_hud and hud.has_method("show_meter") and hud.has_method("hide_meter"):
		_combat_hud = hud
		_combat_hud.tree_exiting.connect(_release_hud,CONNECT_ONE_SHOT)
		_update_ui()


func _release_hud() -> void:
	_combat_hud = null
	if is_inside_tree():
		_update_ui()


func _exit_tree() -> void:
	if is_instance_valid(_combat_hud) and _combat_hud.is_inside_tree():
		_combat_hud.hide_meter(METER)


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
	for surface in layout.south_wall:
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
			for surface in layout.south_wall:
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


func is_district_rendered(district_index: int) -> bool:
	return district_index >= 0 and district_index < 4 and _rendered[district_index]


func render_district(district_index: int) -> void:
	var i := district_index
	if i < 0 or i >= 4 or _rendered[i]:
		return
	_rendered[i] = true
	var district := layout.districts[i]
	var badge := district.get_node("Status") as Label3D
	badge.text = "D%d   [RENDERED]" % i
	badge.modulate = LAYOUT.CYAN
	if DisplayServer.get_name() == "headless":
		layout.kit.set_wireframe_mix(district,0.0)
	else:
		_reveals[i] = create_tween().set_trans(Tween.TRANS_SINE)
		_reveals[i].tween_method(func(value: float): layout.kit.set_wireframe_mix(district,value),1.0,0.0,0.85)
	_update_ui()
	if events and events.has_signal("district_rendered"):
		events.emit_signal("district_rendered","district_%d" % i)


func revert_district_to_wireframe(district_index: int) -> void:
	var i := district_index
	if i < 0 or i >= 4:
		return
	if _reveals[i]:
		_reveals[i].kill()
		_reveals[i] = null
	_rendered[i] = false
	var district := layout.districts[i]
	layout.kit.set_wireframe_mix(district,1.0)
	var badge := district.get_node("Status") as Label3D
	badge.text = "D%d   [WIREFRAME]" % i
	badge.modulate = Color.WHITE
	_update_ui()


func _contact(body: Node3D, i: int, entered: bool) -> void:
	if body == _avatar or body.is_in_group("player"):
		set_pillar_held(i,entered)


func get_held_pillar_count() -> int:
	return _held.count(true)


func set_pillar_held(index: int, held: bool) -> void:
	if index < 0 or index >= 4 or _held[index] == held:
		return
	_held[index] = held
	layout.activate(index,held)
	_update_ui()
	if events and events.has_signal("pillar_held"):
		events.emit_signal("pillar_held","arc_pillar_%d" % index,held)


func _hp_changed(hp: float, _maximum: float) -> void:
	if hp <= 0 and _state == "active":
		trigger_fail("Player offline")


func start_level() -> void:
	if _state == "active":
		return
	if _state != "ready":
		for i in 4:
			revert_district_to_wireframe(i)
			set_pillar_held(i,false)
		if _avatar:
			_avatar.position = $spawn_player.position
			_avatar.velocity = Vector3.ZERO
	_result.hide()
	_state = "active"
	frame_meter = 75.0
	_pulse_time = 0.0
	wave = 0
	_next_wave()


func _next_wave() -> void:
	if not is_inside_tree() or _state != "active" or not _live.is_empty():
		return
	if wave > 0:
		render_district(wave-1)
	if wave == mission.waves.size():
		trigger_win()
		return
	var entries: Array = mission.waves[wave]
	var needed := 0
	for entry in entries:
		needed += int(entry.count)
	if needed <= 0 or factory.active_count()+needed > 8:
		trigger_fail("Enemy capacity exceeded")
		return
	wave += 1
	var slot := 0
	for entry in entries:
		for i in int(entry.count):
			var marker: Marker3D = $boss_spawn if entry.spawn_zone == "boss_spawn" else layout.districts[wave-1].get_node(entry.spawn_zone)
			var pos := to_local(marker.global_position)
			if entry.spawn_zone != "boss_spawn":
				# Approach from separate bearings so the swarm tags stay legible.
				var centre: Vector3 = layout.pillars[wave-1].position
				pos = centre + (pos-centre).rotated(Vector3.UP,slot*PI/2)
				slot += 1
			var unit: CharacterBody3D = factory.spawn(entry.archetype,pos,{"wave":wave,"district":wave-1})
			if not unit:
				trigger_fail("Enemy unavailable")
				return
			add_child(unit)
			var key := unit.get_instance_id()
			_live[key] = unit
			unit.tree_exited.connect(_exited.bind(key),CONNECT_ONE_SHOT)
			if unit.get_meta("is_v3_stub",false):
				var tag := unit.get_node("Tag") as Label3D
				tag.text = String(entry.archetype).replace("_"," ").to_upper()
				tag.pixel_size = 0.014
				if entry.archetype == "boss_frame_dropper":
					unit.set("max_hp",90.0)
					unit.set("hp",90.0)
	_update_ui()


func _exited(key: int) -> void:
	if not _live.erase(key) or _state != "active" or not is_inside_tree():
		return
	if _live.is_empty():
		_next_wave.call_deferred()
	else:
		_update_ui()


func _physics_process(delta: float) -> void:
	if loader.is_loading or _state in ["won","failed"]:
		return
	if _avatar:
		var motion := Input.get_vector("move_left","move_right","move_forward","move_back")
		_avatar.velocity = Vector3(motion.x*13,-3,motion.y*13)
		_avatar.move_and_slide()
	if _state != "active":
		return
	var count := get_held_pillar_count()
	var rate := 0.0
	if count > 0:
		rate = 8.0 if count == 1 else 24.0
	elif wave == 4:
		rate = -4.0
	frame_meter = clampf(frame_meter + delta*rate,0.0,100.0)
	_update_meter()
	if frame_meter <= 0.0:
		trigger_fail()
		return
	# VA1 capsules have no movement or damage loop. Draw them into the
	# current bank's field while leaving real enemy controllers untouched.
	for unit in _live.values():
		if unit.get_meta("is_v3_stub",false):
			var goal: Vector3 = layout.pillars[wave-1].position
			goal.y = unit.position.y
			if unit.position.distance_to(goal) > 6.3:
				unit.position = unit.position.move_toward(goal,delta*3.0)
	_pulse_time += delta
	if count > 0 and _pulse_time >= 1.0:
		_pulse_time = 0.0
		for i in 4:
			if _held[i]:
				layout.burst(i,RADIUS)
				_damage(layout.pillars[i].position,RADIUS,10.0)


func _damage(origin: Vector3, radius: float, amount: float) -> void:
	for unit in _live.values():
		if unit.is_queued_for_deletion() or not unit.get_meta("is_v3_stub",false):
			continue
		if unit.position.distance_to(origin) <= radius:
			var hp := maxf(0.0,unit.get("hp")-amount)
			unit.set("hp",hp)
			if hp <= 0:
				unit.queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if loader.is_loading or _state in ["failed","won"]:
		return
	if _camera and _camera.current and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V:
		_set_view(not _tactical)
	elif _state == "ready" and event.is_action_pressed("ui_accept"):
		start_level()
	elif _avatar and event.is_action_pressed("dodge"):
		_damage(_avatar.position,7.0,30.0)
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
	_finish(true,"Forge online")


func trigger_fail(reason: String = "Frame rate collapsed") -> void:
	if _state == "active":
		_finish(false,reason)


func _finish(success: bool, message: String) -> void:
	_state = "won" if success else "failed"
	for unit in _live.values():
		unit.queue_free()
	_live.clear()
	if success:
		var campaign := get_node("/root/Progress")
		if not campaign.is_unlocked("gpu"):
			campaign.pending_reveal_id = "gpu"
		campaign.unlock("gpu")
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
	var strip := ColorRect.new()
	strip.name = "Readout"
	strip.color = Color("091126ed")
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(strip)
	strip.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	strip.offset_bottom = 114
	for item in [_heading,_counts,_meter,_hint]:
		ui.add_child(item)
		item.add_theme_font_size_override("font_size",24)
		item.add_theme_constant_override("outline_size",8)
	_heading.position = Vector2(36,23)
	_heading.add_theme_font_size_override("font_size",30)
	_counts.position = Vector2(36,68)
	_counts.modulate = LAYOUT.CYAN
	_meter.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_meter.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE,Control.PRESET_MODE_MINSIZE,30)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE,Control.PRESET_MODE_MINSIZE,26)
	ui.add_child(_bar)
	_bar.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_bar.offset_left = -450
	_bar.offset_right = -30
	_bar.offset_top = 77
	_bar.offset_bottom = 93
	_bar.show_percentage = false
	for part in ["background","fill"]:
		var skin := StyleBoxFlat.new()
		skin.bg_color = Color("122038") if part == "background" else LAYOUT.CYAN
		_bar.add_theme_stylebox_override(part,skin)
	var tick := ColorRect.new()
	_bar.add_child(tick)
	tick.color = Color.WHITE
	tick.position = Vector2(420*THRESHOLD/100.0-2,-6)
	tick.size = Vector2(4,28)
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


func _update_meter() -> void:
	if is_instance_valid(_combat_hud):
		_combat_hud.show_meter(METER,frame_meter,100.0)
		return
	_bar.value = frame_meter
	_meter.text = "FRAME METER   %d / 100     |     35%s" % [roundi(frame_meter),"   ! LOW" if frame_meter <= THRESHOLD else "   LIMIT"]
	_meter.modulate = LAYOUT.AMBER if frame_meter <= THRESHOLD else Color.WHITE


func _update_ui() -> void:
	_heading.text = "02 / THE RENDER FORGE"
	if wave > 0:
		_heading.text += "      •      WAVE %d / 4" % wave
	_counts.text = "DISTRICTS RENDERED: %d/4      ARC PILLARS HELD: %d/4" % [_rendered.count(true),get_held_pillar_count()]
	_hint.visible = _state in ["active","ready"]
	_hint.text = "ENTER   Start wave" if _state == "ready" else "ARC 0%d   /   Hold to pulse" % wave
	if _camera:
		_hint.text += "       WASD   Move       SPACE   Pulse       V   " + ("Follow" if _tactical else "Tactical")
	for widget in [_heading.get_parent().get_node("Readout"),_heading,_counts,_meter,_bar]:
		widget.visible = not is_instance_valid(_combat_hud)
	_update_meter()
