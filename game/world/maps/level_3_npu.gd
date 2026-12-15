extends Node3D

signal level_completed(level_id: String, success: bool)

signal secret_reveal_accepted()

const ID := "level_3_npu"
const DATA := "res://game/missions/data/level_3_npu.json"
const LAYOUT := preload("res://game/world/maps/vault_layout.gd")
const QUESTION := "Are you brave enough?"
const INTRO := "You thought it ended here? What do you think makes me different from other PCs? SECRET LEVEL UNLOCKED."
const RATES := {"cpu":12.0, "gpu":16.0, "npu":1.0}

@onready var progress := get_node("/root/Progress")
@onready var power := get_node_or_null("/root/PowerMode")
@onready var layout: LAYOUT = $Layout
@onready var loader := get_node("/root/LevelLoader")
@onready var factory := get_node("/root/EnemyFactory")
@onready var events := get_node_or_null("/root/GameEvents")

var mission: Dictionary
var wave := 0
var privacy_score: float = 100.0
var vault_energy: float = 100.0
var orbs_saved_count := 0
var _state := "ready"
var _live := {}
var _preview_mode := "npu"
var _heartbeat := 0.0
var _pulse: Tween
var _pulse_frame := -1
var _carriers := {}
var _busy := 0.0
var _asking := false
var _reveal := ColorRect.new()
var _answer := LineEdit.new()
var _flash := ColorRect.new()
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
	$proof_camera.look_at(to_global(Vector3(0,4,0)))
	var link := get_node_or_null("/root/AILink")
	if link and link.has_signal("intent_dispatched"):
		link.connect("intent_dispatched",_intent)
	if events and events.has_signal("player_hp_changed"):
		events.connect("player_hp_changed",_hp_changed)
	for i in 4:
		layout.portals[i].body_entered.connect(_portal_entered.bind(i))
	_build_ui()
	_build_prompt()
	_preview.call_deferred()
	_find_hud.call_deferred()
	get_tree().node_added.connect(_added)
	if loader.is_loading:
		loader.map_loaded.connect(_offer_secret,CONNECT_ONE_SHOT)
	else:
		_offer_secret.call_deferred(ID)


func _offer_secret(id: String) -> void:
	if id == ID and not progress.secret_unlocked and not _asking:
		play_secret_reveal()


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
		if hud.has_signal("typed_prompt_submitted"):
			hud.connect("typed_prompt_submitted",_submitted)
		_update_ui()
		if _asking:
			_prompt()


func _release_hud() -> void:
	if _combat_hud.has_signal("typed_prompt_submitted"):
		_combat_hud.disconnect("typed_prompt_submitted",_submitted)
	_combat_hud = null
	if is_inside_tree():
		_update_ui()
		if _asking:
			_prompt()


func _exit_tree() -> void:
	if is_instance_valid(_combat_hud) and _combat_hud.is_inside_tree():
		_combat_hud.hide_meter("PRIVACY")
		_combat_hud.hide_meter("ENERGY")
		if _asking and _combat_hud.has_method("cancel_typed_prompt"):
			_combat_hud.cancel_typed_prompt()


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


func _intent(_eid: int, _intent_name: String, _probabilities: Array) -> void:
	# A batch emits one signal per enemy. Animate it once.
	if _pulse_frame != Engine.get_process_frames():
		_pulse_frame = Engine.get_process_frames()
		pulse_neurons()


func pulse_neurons(strength: float = 1.6) -> void:
	if _pulse:
		_pulse.kill()
	var peak := clampf(strength,LAYOUT.IDLE,2.0)
	layout.kit.set_pulse_intensity(self,peak)
	layout._set_energy(peak)
	_pulse = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_pulse.tween_method(layout._set_energy,peak,LAYOUT.IDLE,0.85)
	_heartbeat = 0.0


func get_privacy_score() -> float:
	return privacy_score


func report_orb_stolen(orb_index: int = 0) -> void:
	if orb_index < 0 or orb_index >= 4 or _state in ["won","failed"]:
		return
	privacy_score = maxf(0.0,privacy_score-25.0)
	layout.orbs[orb_index].hide()
	layout.alert(orb_index)
	_update_meter()
	if events and events.has_signal("orb_stolen"):
		events.emit_signal("orb_stolen")
	if privacy_score <= 0:
		trigger_fail("Local data exfiltrated")


func report_orb_saved(orb_index: int = 0) -> void:
	if orb_index < 0 or orb_index >= 4:
		return
	_restore(orb_index)
	orbs_saved_count += 1
	_update_meter()
	if events and events.has_signal("orb_saved"):
		events.emit_signal("orb_saved")


func _restore(i: int) -> void:
	layout.orbs[i].position = layout.sockets[i].position
	layout.orbs[i].show()


func get_energy_drain_rate(mode: String) -> float:
	return RATES.get(mode.to_lower(),1.0)


func get_vault_energy() -> float:
	return vault_energy


func _mode() -> String:
	if power and power.current in RATES and not _avatar:
		return power.current
	return _preview_mode


static func is_yes_answer(answer: String) -> bool:
	return answer.strip_edges().to_lower() in ["yes","y","haan","ha","ok","okay","sure","yeah","yep"]


func play_secret_reveal() -> void:
	if _state != "ready":
		return
	_asking = true
	_flash.show()
	_flash.color.a = 0.52
	create_tween().tween_property(_flash,"color:a",0.0,0.48)
	_prompt()


func _prompt() -> void:
	if is_instance_valid(_combat_hud) and _combat_hud.has_method("typed_prompt") and _combat_hud.has_signal("typed_prompt_submitted"):
		_reveal.hide()
		if _combat_hud.has_method("toast"):
			_combat_hud.toast(INTRO,5.0)
		_combat_hud.typed_prompt(QUESTION)
	else:
		_reveal.show()
		_answer.clear()
		_answer.grab_focus()


func _submitted(question: String, answer: String) -> void:
	if _asking and question == QUESTION:
		submit_secret_answer(answer)


func submit_secret_answer(answer: String) -> bool:
	if not _asking:
		return false
	if not is_yes_answer(answer):
		_answer.placeholder_text = "Type yes when you are ready"
		_prompt()
		return false
	_asking = false
	progress.secret_unlocked = true
	if not progress.save_progress(progress._autosave_path):
		push_warning("Vault: cannot save secret unlock")
	_answer.release_focus()
	_reveal.hide()
	_flash.hide()
	if is_instance_valid(_combat_hud) and _combat_hud.has_method("cancel_typed_prompt"):
		_combat_hud.cancel_typed_prompt()
	secret_reveal_accepted.emit()
	return true


func _hp_changed(hp: float, _maximum: float) -> void:
	if hp <= 0 and _state == "active":
		trigger_fail("Player offline")


func start_level() -> void:
	if _state == "active" or _asking:
		return
	if _avatar:
		_avatar.position = $spawn_player.position
		_avatar.velocity = Vector3.ZERO
	_result.hide()
	_state = "active"
	wave = 0
	privacy_score = 100.0
	vault_energy = 100.0
	orbs_saved_count = 0
	_busy = 0.0
	_carriers.clear()
	for i in 4:
		_restore(i)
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
	if needed <= 0 or factory.active_count()+needed > 8:
		trigger_fail("Enemy capacity exceeded")
		return
	wave += 1
	var slot := 0
	var leech_slot := (wave-1)*2
	for entry in entries:
		for i in int(entry.count):
			var index := slot%4
			var pos: Vector3 = $boss_spawn.position
			if entry.spawn_zone == "exit_portal":
				index = leech_slot%4
				leech_slot += 1
				pos = layout.portals[index].position*0.88 + Vector3.UP*0.05
			elif entry.spawn_zone == "orb_spawn":
				pos = layout.sockets[index].position*0.66 + Vector3.UP*0.05
				slot += 1
			var params := {"wave":wave,"adaptivity":mission.adaptivity,"orb_index":index}
			var unit: CharacterBody3D = factory.spawn(entry.archetype,pos,params)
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
				if entry.archetype == "boss_mirror":
					unit.set("max_hp",90.0)
					unit.set("hp",90.0)
	pulse_neurons()
	_update_ui()


func _exited(key: int) -> void:
	if not _live.erase(key) or _state != "active" or not is_inside_tree():
		return
	if _carriers.has(key):
		report_orb_saved(_carriers[key])
		_carriers.erase(key)
	if _live.is_empty():
		_next_wave.call_deferred()
	else:
		_update_ui()


func _portal_entered(unit: Node3D, i: int) -> void:
	var key := unit.get_instance_id()
	if _state == "active" and _carriers.get(key,-1) == i and not unit.is_queued_for_deletion():
		_carriers.erase(key)
		report_orb_stolen(i)
		unit.queue_free()


func _leech(unit: CharacterBody3D, delta: float) -> void:
	var index: int = unit.get_meta("params").orb_index
	var key := unit.get_instance_id()
	var orb := layout.orbs[index]
	if not orb.visible:
		return
	if not _carriers.has(key):
		unit.position = unit.position.move_toward(layout.sockets[index].position,delta*1.9)
		if unit.position.distance_to(layout.sockets[index].position) < 0.4:
			_carriers[key] = index
	else:
		unit.position = unit.position.move_toward(layout.portals[index].position,delta*2.1)
		orb.position = unit.position + Vector3.UP*1.4


func _physics_process(delta: float) -> void:
	if loader.is_loading or _asking or _state in ["won","failed"]:
		return
	var motion := Input.get_vector("move_left","move_right","move_forward","move_back")
	if _avatar:
		_avatar.velocity = Vector3(motion.x*13,-3,motion.y*13)
		_avatar.move_and_slide()
	if _state != "active":
		return
	_busy = maxf(0.0,_busy-delta)
	if motion.length_squared() > 0 or Input.is_action_pressed("attack_light") or Input.is_action_pressed("attack_heavy"):
		_busy = 0.8
	var mode := _mode()
	var rate := get_energy_drain_rate(mode)
	if mode == "npu" and _busy <= 0:
		rate = -2.0
	vault_energy = clampf(vault_energy-rate*delta,0,100)
	_update_meter()
	if vault_energy <= 0.0:
		trigger_fail("Vault energy depleted")
		return
	_heartbeat += delta
	if _heartbeat >= 2.0:
		pulse_neurons(1.15)
	for unit in _live.values():
		if not unit.is_queued_for_deletion() and unit.get_meta("is_v3_stub",false) and unit.get_meta("enemy_type") == "cloud_leech":
			_leech(unit,delta)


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
	if _asking or loader.is_loading or _state in ["failed","won"]:
		return
	if _camera and _camera.current and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V:
		_set_view(not _tactical)
	elif _state == "ready" and event.is_action_pressed("ui_accept"):
		start_level()
	elif _avatar and event.is_action_pressed("mode_cpu"):
		_preview_mode = "cpu"
	elif _avatar and event.is_action_pressed("mode_gpu"):
		_preview_mode = "gpu"
	elif _avatar and event.is_action_pressed("mode_npu"):
		_preview_mode = "npu"
	elif _avatar and event.is_action_pressed("dodge"):
		_busy = 0.8
		_damage(_avatar.position,7.0,30.0)
	else:
		return
	_update_meter()
	get_viewport().set_input_as_handled()


func clear_current_wave_for_test() -> void:
	if _state == "active":
		for unit in _live.values():
			unit.queue_free()


func trigger_win() -> void:
	if _state != "active":
		return
	_finish(true,"Vault secured")


func trigger_fail(reason: String = "Local data exfiltrated") -> void:
	if _state == "active":
		_finish(false,reason)


func _finish(success: bool, message: String) -> void:
	_state = "won" if success else "failed"
	for unit in _live.values():
		unit.queue_free()
	_live.clear()
	if success:
		var campaign := get_node("/root/Progress")
		if not campaign.is_unlocked("npu"):
			campaign.pending_reveal_id = "npu"
		campaign.unlock("npu")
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
	strip.color = Color("100921ef")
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
	_counts.modulate = LAYOUT.ICE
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
		skin.bg_color = Color("122038") if part == "background" else LAYOUT.ICE
		_bar.add_theme_stylebox_override(part,skin)
	ui.add_child(_result)
	_result.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("091829")
	style.border_color = Color("a751ff")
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
	var mode := _mode().to_upper()
	if is_instance_valid(_combat_hud):
		_combat_hud.show_meter("PRIVACY",privacy_score,100.0)
		_combat_hud.show_meter("ENERGY",vault_energy,100.0)
		return
	_bar.value = vault_energy
	_meter.text = "◇   ENERGY   %d%%     /     %s" % [roundi(vault_energy),mode]
	_counts.text = "◆   PRIVACY: %d%% LOCAL      /      ORBS SAVED: %d" % [roundi(privacy_score),orbs_saved_count]


func _update_ui() -> void:
	_heading.text = "03 / THE NEURAL VAULT (SECRET)"
	if wave > 0:
		_heading.text += "     •     WAVE %d / 4" % wave
	_hint.visible = _state in ["active","ready"]
	_hint.text = "ENTER   Start wave" if _state == "ready" else "Protect local data"
	if _camera:
		_hint.text += "      WASD   Move      1 / 2 / 3   CPU / GPU / NPU      SPACE   Clear      V   " + ("Follow" if _tactical else "Tactical")
	for widget in [_heading.get_parent().get_node("Readout"),_heading,_counts,_meter,_bar]:
		widget.visible = not is_instance_valid(_combat_hud)
	_update_meter()


func _build_prompt() -> void:
	$HUD.add_child(_reveal)
	_reveal.color = Color("080311df")
	_reveal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	_reveal.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation",23)
	center.add_child(stack)
	for line in [INTRO.get_slice(" SECRET",0),"SECRET LEVEL UNLOCKED.",QUESTION]:
		var text := Label.new()
		text.text = line
		text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		text.add_theme_font_size_override("font_size",56 if line.begins_with("SECRET") else 29)
		if line.begins_with("SECRET"):
			text.modulate = Color("ff5484")
		stack.add_child(text)
	_answer.placeholder_text = "Type your answer and press Enter"
	_answer.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_answer.add_theme_font_size_override("font_size",27)
	_answer.custom_minimum_size.y = 68
	stack.add_child(_answer)
	_answer.text_submitted.connect(submit_secret_answer)
	_reveal.hide()
	$HUD.add_child(_flash)
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash.color = Color("ef003e")
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.hide()
