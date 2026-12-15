extends Node3D

signal level_completed(level_id: String, success: bool)
signal fake_ending()

const ID := "level_4_final"
const DATA := "res://game/missions/data/level_4_final.json"
const LAYOUT := preload("res://game/world/maps/socket_layout.gd")
const METER := "CLOUD CABLES SEVERED"
const REBOOT := "ALL CLOUD CABLES SEVERED — RIVALS REBOOTING FREE! CLOUD CORE EXPOSED!"
const MODES := ["cpu","gpu","npu"]
const CARD := [
	"Intel AI PC unlocked. You are worthy.",
	"Intel Core Ultra 5 · 7 · 9, AI PC",
	"Played on: Core Ultra 5 125H",
	"Work goes to the right core",
	"The GPU draws in parallel",
	"The NPU keeps AI private and efficient on the device"
]

@onready var layout: LAYOUT = $Layout
@onready var loader := get_node("/root/LevelLoader")
@onready var factory := get_node("/root/EnemyFactory")
@onready var events := get_node_or_null("/root/GameEvents")
@onready var power := get_node_or_null("/root/PowerMode")
var mission: Dictionary
var wave := 0
var _state := "ready"
var _cut := [false,false,false,false]
var _near := -1
var _rivals: Array[CharacterBody3D] = []
var _boss: CharacterBody3D
var _avatar: CharacterBody3D
var _camera: Camera3D
var _tactical := false
var _mode := "cpu"
var _overdrive := false
var _combat_hud: Node
var _heading := Label.new()
var _meter := Label.new()
var _modes := Label.new()
var _hint := Label.new()
var _notice := Label.new()
var _toast_time := 0.0
var _result := CenterContainer.new()
var _retry := Button.new()
var _return := Button.new()
var _failure := Label.new()
var _card := VBoxContainer.new()


func _ready() -> void:
	mission = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	$proof_camera.look_at(to_global(Vector3(0,-3.5,-2)))
	for i in 4:
		layout.anchors[i].body_entered.connect(_contact.bind(i,true))
		layout.anchors[i].body_exited.connect(_contact.bind(i,false))
	if events and events.has_signal("cable_cut"):
		events.connect("cable_cut",_received_cut)
	if events and events.has_signal("player_hp_changed"):
		events.connect("player_hp_changed",_hp_changed)
	if power and power.has_signal("mode_changed"):
		power.connect("mode_changed",_mode_changed)
	_build_ui()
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
		hud.tree_exiting.connect(_release_hud,CONNECT_ONE_SHOT)
		_update_ui()


func _release_hud() -> void:
	_combat_hud = null
	if is_inside_tree():
		_update_ui()


func _exit_tree() -> void:
	_state = "ready"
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
	for i in 4:
		var badge := layout.anchors[i].get_node("Badge") as Label3D
		badge.pixel_size = 0.026 if tactical else (0.014 if i < 2 else 0.021)
		badge.position.z = 4.0 if tactical else 0.8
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
			_update_ui()
			return
	if _state != "won" and not _tactical and _camera.current:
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


func _contact(body: Node3D, i: int, entered: bool) -> void:
	if body != _avatar and not body.is_in_group("player"):
		return
	if entered:
		_near = i
	elif _near == i:
		_near = -1
	_update_ui()


func _hp_changed(hp: float, maximum: float) -> void:
	_overdrive = maximum > 0 and hp < maximum*0.25
	if hp <= 0:
		trigger_fail()
	_update_ui()


func _mode_changed(mode: String) -> void:
	if mode in MODES:
		_mode = mode
		_update_ui()


func get_cut_cable_count() -> int:
	return _cut.count(true)


func are_all_cables_cut() -> bool:
	return get_cut_cable_count() == 4


func _received_cut(id: Variant) -> void:
	var index := str(id).trim_prefix("cable_anchor_")
	if index.is_valid_int():
		_sever(index.to_int(),false)


func cut_cable(cable_id: int) -> bool:
	return _sever(cable_id,true)


func _sever(i: int, broadcast: bool) -> bool:
	if _state != "active" or wave != 1 or i < 0 or i >= 4 or _cut[i]:
		return false
	_cut[i] = true
	layout.set_cut(i,true)
	if broadcast and events and events.has_signal("cable_cut"):
		events.emit_signal("cable_cut",i)
	if are_all_cables_cut():
		play_villains_reboot_free()
	_update_ui()
	return true


func start_level() -> void:
	if _state == "active":
		return
	if _state != "ready":
		_clear_cast()
		if _avatar:
			_avatar.position = $spawn_player.position
			_avatar.velocity = Vector3.ZERO
			_near = -1
			_set_view(_tactical)
		_overdrive = false
	_result.hide()
	_notice.hide()
	_toast_time = 0
	_state = "active"
	_cut.fill(false)
	for i in 4:
		layout.set_cut(i,false)
	_spawn_wave(1)


func _spawn_wave(number: int) -> void:
	wave = number
	var entries: Array = mission.waves[wave-1]
	var count := 0
	for entry in entries:
		count += int(entry.count)
	if count < 1 or factory.active_count()+count > 8:
		trigger_fail("Enemy capacity exceeded")
		return
	for entry in entries:
		var spawn := get_node(entry.spawn_zone) as Marker3D
		for i in int(entry.count):
			var unit: CharacterBody3D = factory.spawn(entry.archetype,spawn.position,{"wave":wave})
			if not unit:
				trigger_fail("Enemy unavailable")
				return
			add_child(unit)
			var tag := unit.get_node_or_null("Tag") as Label3D
			if wave == 1:
				_rivals.append(unit)
				if tag:
					tag.text = "BLAZE CORE" if entry.archetype == "villain_blaze" else "VENOM RENDER"
			else:
				_boss = unit
				unit.tree_exited.connect(_boss_exited.bind(unit.get_instance_id()),CONNECT_ONE_SHOT)
				if tag:
					tag.text = "CLOUD CORE  /  EXPOSED"
			if tag:
				tag.pixel_size = 0.022
	_update_ui()


func play_villains_reboot_free() -> void:
	if not are_all_cables_cut() or _state != "active" or wave != 1:
		return
	for rival in _rivals:
		if not is_instance_valid(rival):
			continue
		# Retain the original characters as non-combatants through the ending.
		rival.remove_from_group("enemies")
		rival.set_meta("rebooted_free",true)
		rival.process_mode = Node.PROCESS_MODE_DISABLED
		rival.collision_layer = 0
		rival.collision_mask = 0
		for mesh in rival.find_children("*","MeshInstance3D",true,false):
			mesh.material_override = layout.ice if mesh.name == "Band" else layout.blue
		var tag := rival.get_node_or_null("Tag") as Label3D
		if tag:
			tag.text += "  ✓ FREE"
			tag.pixel_size = 0.015
			tag.modulate = LAYOUT.CYAN
		var reboot := create_tween()
		reboot.tween_property(rival,"position:y",0.85,0.3)
		reboot.tween_property(rival,"position:y",0.17,0.5)
	fake_ending.emit()
	_spawn_wave(2)
	if _combat_hud and _combat_hud.has_method("toast"):
		_combat_hud.toast(REBOOT,3.5)
	else:
		_notice.text = REBOOT
		_notice.show()
		_toast_time = 3.5


func _boss_exited(key: int) -> void:
	if _state == "active" and is_instance_valid(_boss) and _boss.get_instance_id() == key:
		_boss = null
		_check_victory.call_deferred()


func _check_victory() -> void:
	if is_inside_tree() and not is_instance_valid(_boss) and wave == 2:
		trigger_win()


func _clear_cast() -> void:
	for rival in _rivals:
		if is_instance_valid(rival):
			rival.queue_free()
	_rivals.clear()
	if is_instance_valid(_boss):
		_boss.queue_free()
	_boss = null


func clear_current_wave_for_test() -> void:
	if _state != "active":
		return
	if wave == 1:
		for i in 4:
			cut_cable(i)
	elif is_instance_valid(_boss):
		_boss.queue_free()


func _physics_process(delta: float) -> void:
	if _toast_time > 0:
		_toast_time -= delta
		if _toast_time <= 0:
			_notice.hide()
	if _avatar and not loader.is_loading and _state in ["active","ready"]:
		var axis := Input.get_vector("move_left","move_right","move_forward","move_back")
		_avatar.velocity = Vector3(axis.x*13,-3,axis.y*13)
		_avatar.move_and_slide()


func _unhandled_input(event: InputEvent) -> void:
	if loader.is_loading or _state in ["failed","won"]:
		return
	if _camera and _camera.current and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V:
		_set_view(not _tactical)
	elif _state == "ready" and event.is_action_pressed("ui_accept"):
		start_level()
	elif _near >= 0 and event.is_action_pressed("interact"):
		cut_cable(_near)
	elif _avatar and event.is_action_pressed("dodge"):
		if is_instance_valid(_boss) and _avatar.position.distance_to(_boss.position) <= 7:
			_boss.queue_free()
	elif _avatar and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_O:
		_overdrive = not _overdrive
		_update_ui()
	elif _avatar:
		for mode in MODES:
			if event.is_action_pressed("mode_"+mode):
				_mode_changed(mode)
				get_viewport().set_input_as_handled()
				return
		return
	else:
		return
	get_viewport().set_input_as_handled()


func trigger_win() -> void:
	if _state != "active" or not are_all_cables_cut():
		return
	_state = "won"
	if is_instance_valid(_boss):
		_boss.queue_free()
	get_node("/root/Progress").unlock("final")
	play_ending_sequence()
	level_completed.emit(ID,true)


func trigger_fail(reason: String = "Socket overwhelmed") -> void:
	if _state != "active":
		return
	_state = "failed"
	_clear_cast()
	_failure.text = reason
	_show_result(false)
	level_completed.emit(ID,false)


func play_ending_sequence() -> void:
	for anchor in layout.anchors:
		anchor.get_node("Badge").hide()
	if _avatar:
		_avatar.hide()
	if _camera and _camera.current:
		_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		var shot := create_tween().set_trans(Tween.TRANS_SINE)
		shot.tween_property(_camera,"global_transform",$proof_camera.global_transform,0.85)
	_show_result(true)
	_result.modulate.a = 0
	var fade := create_tween()
	fade.tween_interval(0.85)
	fade.tween_property(_result,"modulate:a",1.0,0.45)


func _show_result(won: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_notice.hide()
	_card.visible = won
	_failure.visible = not won
	_retry.visible = not won
	_result.anchor_top = 0.41 if won else 0.0
	_result.show()
	_update_ui()
	if won:
		_return.grab_focus()
	else:
		_retry.grab_focus()


func _hub() -> void:
	if loader.is_loading:
		return
	if _state == "won":
		loader.map_loaded.connect(_flip_on_arrival.bind(loader),CONNECT_ONE_SHOT)
	if get_tree().current_scene == self and loader.get_current_map_node() != self:
		queue_free()
	loader.go_to("hub")


# Static so the callback survives the socket map being freed before the hub loads.
static func _flip_on_arrival(id: String, service: Node) -> void:
	var hub: Node = service.get_current_map_node()
	if id == "hub" and hub and hub.has_method("play_board_flip_ending"):
		hub.play_board_flip_ending()


func _build_ui() -> void:
	var ui := Control.new()
	$HUD.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for label in [_heading,_meter,_modes,_notice,_hint]:
		ui.add_child(label)
		label.add_theme_font_size_override("font_size",24)
		label.add_theme_constant_override("outline_size",8)
	_heading.text = "04 / THE SHOWDOWN — CENTRE SOCKET"
	_heading.position = Vector2(36,24)
	_heading.add_theme_font_size_override("font_size",30)
	_meter.position = Vector2(36,70)
	_meter.modulate = LAYOUT.GOLD
	_modes.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_modes.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE,Control.PRESET_MODE_MINSIZE,32)
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE,Control.PRESET_MODE_MINSIZE,125)
	_notice.modulate = LAYOUT.CYAN
	_notice.hide()
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var backing := StyleBoxFlat.new()
	backing.bg_color = Color("050f20e8")
	backing.content_margin_top = 10
	backing.content_margin_bottom = 10
	_hint.add_theme_stylebox_override("normal",backing)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE,Control.PRESET_MODE_MINSIZE,28)
	ui.add_child(_result)
	_result.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("08162af5")
	style.border_color = LAYOUT.GOLD
	style.set_border_width_all(2)
	style.set_corner_radius_all(16)
	style.set_content_margin_all(32)
	panel.add_theme_stylebox_override("panel",style)
	_result.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation",16)
	panel.add_child(stack)
	stack.add_child(_card)
	_card.add_theme_constant_override("separation",10)
	for i in CARD.size():
		var line := Label.new()
		line.text = CARD[i]
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.add_theme_font_size_override("font_size",[42,31,23,24,24,24][i])
		line.modulate = [Color.WHITE,LAYOUT.GOLD,LAYOUT.CYAN,Color.WHITE,Color.WHITE,Color.WHITE][i]
		_card.add_child(line)
	_failure.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_failure.add_theme_font_size_override("font_size",40)
	stack.add_child(_failure)
	for button in [_retry,_return]:
		stack.add_child(button)
		button.custom_minimum_size = Vector2(450,60)
		button.add_theme_font_size_override("font_size",24)
	_retry.text = "Retry"
	_retry.pressed.connect(start_level)
	_return.text = "Return to Motherboard Hub"
	_return.pressed.connect(_hub)
	_result.hide()
	_update_ui()


func _update_ui() -> void:
	var playing := _state in ["ready","active"]
	_heading.visible = playing and not _combat_hud
	_meter.visible = _heading.visible
	_modes.visible = playing
	_hint.visible = playing
	if _combat_hud:
		if playing:
			_combat_hud.show_meter(METER,float(get_cut_cable_count()),4.0)
		else:
			_combat_hud.hide_meter(METER)
	_meter.text = "CABLES SEVERED: %d/4" % get_cut_cable_count()
	var active: String = power.current if not _avatar and power and power.current in MODES else _mode
	var badges := PackedStringArray()
	for i in MODES.size():
		badges.append(("◆ " if MODES[i] == active else "") + "[%d] %s" % [i+1,MODES[i].to_upper()])
	_modes.text = "   |   ".join(badges)
	if _overdrive:
		_modes.text += "\n[NPU OVERDRIVE READY]"
	_hint.text = "ENTER   Start showdown"
	if _state == "active":
		if wave == 2:
			_hint.text = "CLOUD CORE EXPOSED" + ("     /     SPACE   Clear within 7 m" if _avatar else "")
		elif _near >= 0 and not _cut[_near]:
			_hint.text = "F   Sever cable %d" % (_near+1)
		else:
			_hint.text = "Reach a linked anchor   /   F   Sever"
	if _camera:
		_hint.text += "      WASD   Move      O   Overdrive preview      V   " + ("Follow" if _tactical else "Tactical")
