extends "res://game/enemies/BossBase.gd"

const GPU := preload("res://game/enemies/gpu/GpuMarkerHelper.gd")
const METER := "FRAME RATE (FPS)"
const TARGET := 45.0
@onready var markers := GPU.new()
var frame_meter := 30.0
var exposed_left := 0.0
var active_pillars := 0
var _holds := {}
var _stutter_wait := 0.0
var _warning := 0.0
var _freeze_duration := 0.5
var _exposure := 8.0
var _frozen: Combat
var _screen: CanvasLayer
var tiles: Array[ColorRect] = []
var _sweep_time := 0.0
var _core: StandardMaterial3D


func _ready() -> void:
	# Use the plain base rig so the inherited Overmind crown and rotors
	# don't overlap Frame Dropper's bone-mounted prism armor.
	var finish := faction
	faction = "drone"
	super()
	faction = finish
	animator.faction_id = finish
	Palette.apply_faction(animator.get_parent(), finish)
	add_child(markers)
	if enemy_def:
		_freeze_duration = enemy_def.extra_params.freeze_seconds
		_exposure = enemy_def.extra_params.exposed_seconds
	_stutter_wait = special_interval - windup
	player = get_tree().get_first_node_in_group("player") as Node3D
	var suit := GPU.Parts.Plating.new(self)
	_core = GPU.Parts.material(GPU.PINK)
	var shell := Palette._material("451b7d", false)
	var head := suit.socket("Head")
	suit.fit(head, Vector3(0,0.18,-0.06), Vector3(0.78,0.44,0.75), shell, 0, "hex")
	suit.fit(head, Vector3(0,0.12,-0.43), Vector3(0.64,0.2,0.12), suit.seam)
	for side: int in [-1, 1]:
		suit.fit(head, Vector3(side * 0.15,0.12,-0.49), Vector3(0.28,0.065,0.05), suit.cyan, side * 16)
		suit.fit(head, Vector3(side * 0.32,0.35,0), Vector3(0.17,0.48,0.35), _core, -side * 20, "blade")
	var chest := suit.socket("Chest")
	suit.fit(chest, Vector3(0, 0.01, -0.56), Vector3(1.29,0.96,0.42), shell, 0, "hex")
	suit.fit(chest, Vector3(0, 0.01, -0.78), Vector3(0.61,0.61,0.16), suit.seam, 45)
	suit.fit(chest, Vector3(0, 0.01, -0.88), Vector3(0.42,0.42,0.08), _core, 45)
	for side: int in [-1, 1]:
		var arm := suit.socket("UpperArm", side)
		suit.fit(arm, Vector3(side * 0.18,0.08,0), Vector3(0.85,0.76,0.98), shell, -side * 20, "hex")
		suit.fit(arm, Vector3(side * 0.19,0.12,-0.5), Vector3(0.57,0.19,0.08), suit.cyan, -side * 20)
		var leg := suit.socket("LowerLeg", side)
		suit.fit(leg, Vector3(0,-0.29,0.06), Vector3(0.42,0.64,0.45), shell)
		suit.fit(leg, Vector3(0,-0.27,-0.18), Vector3(0.19,0.48,0.09), _core, 0, "blade")
	tag.position.y = 3.8
	boss_phase_changed.connect(_phase_changed)


func _phase_changed(_id: String, _number: int) -> void:
	_warning = 0
	_clear_screen()
	_release_player()


func _phase_ready() -> void:
	if phase == 2:
		_create_screen(false)
	elif phase == 3:
		_update_meter(0.0)


func _rect(parent: Node, bounds: Rect2, tint: Color) -> ColorRect:
	var panel := ColorRect.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.color = tint
	parent.add_child(panel)
	panel.anchor_left = bounds.position.x
	panel.anchor_top = bounds.position.y
	panel.anchor_right = bounds.end.x
	panel.anchor_bottom = bounds.end.y
	return panel


func _create_screen(stutter: bool) -> void:
	_clear_screen()
	_screen = CanvasLayer.new()
	_screen.name = "Stutter" if stutter else "TileSweep"
	_screen.layer = 1
	add_child(_screen)
	if stutter:
		_rect(_screen, Rect2(0,0,1,1), Color(0.71,0.74,0.8,0.23))
		for i in 20:
			_rect(_screen, Rect2(0,i * 0.05,1,0.005), Color(0.02,0.04,0.08,0.24))
	else:
		_sweep_time = 0
		for i in 4:
			var tile := _rect(_screen, Rect2((i % 2) * 0.5, floorf(i * 0.5) * 0.5, 0.5, 0.5), Color(0.04,0.01,0.13,0.29))
			_rect(tile, Rect2(0,0,1,0.003), Color(GPU.CYAN,0.54))
			_rect(tile, Rect2(0,0,0.002,1), Color(GPU.PINK,0.54))
			tiles.append(tile)


func _clear_screen() -> void:
	tiles.clear()
	if is_instance_valid(_screen):
		_screen.hide()
		_screen.queue_free()
		_screen = null


func _release_player() -> void:
	if is_instance_valid(_frozen):
		_frozen.freeze_left = 0.0
	_frozen = null


func _stutter(delta: float) -> void:
	if _screen and (not is_instance_valid(_frozen) or _frozen.freeze_left <= 0):
		_clear_screen()
	if not is_instance_valid(player):
		return
	if _warning > 0:
		_warning -= delta
		if _warning <= 0.000001:
			_warning = 0
			_stutter_wait = special_interval - windup
			_frozen = player.get_node_or_null("CombatComponent") as Combat
			if _frozen:
				_frozen.freeze_frame(_freeze_duration)
				if _frozen.freeze_left > 0:
					_create_screen(true)
	else:
		_stutter_wait -= delta
		if _stutter_wait <= 0.000001:
			_warning = windup
			GPU.pulse(self, 5.0, GPU.PINK)
			if is_instance_valid(markers.hud):
				markers.hud.toast("STUTTER   /   DODGE", windup)


func _update_meter(delta: float) -> void:
	active_pillars = 0
	for pillar in markers.get_arc_pillars():
		var key := pillar.get_instance_id()
		var held := maxf(0.0, float(_holds.get(key, 0.0)) - delta)
		if is_instance_valid(player) and GPU.inside(pillar, player.global_position):
			held = GPU.HOLD
		held = maxf(held, float(pillar.get_meta("hold_left", 0.0)))
		_holds[key] = held
		if held > 0.000001:
			active_pillars += 1
	if exposed_left > 0:
		exposed_left = maxf(0.0, exposed_left - delta)
		if exposed_left <= 0.000001:
			exposed_left = 0.0
			frame_meter = 20.0
	elif active_pillars >= 2:
		frame_meter = minf(60, frame_meter + 20 * delta)
		if frame_meter >= TARGET:
			exposed_left = _exposure
			if is_instance_valid(markers.hud):
				markers.hud.toast("FRAME METER STABILIZED — BOSS EXPOSED!")
	else:
		frame_meter = maxf(20.0, frame_meter - 5 * delta)
	if is_instance_valid(markers.hud):
		markers.hud.show_meter(METER, frame_meter, 60.0)


func _physics_process(delta: float) -> void:
	if hp <= 0:
		return
	if transition <= 0:
		match phase:
			1: _stutter(delta)
			2:
				_sweep_time = fposmod(_sweep_time + delta, 4.0)
				for i in tiles.size():
					tiles[i].modulate.a = clampf(1.0 - (_sweep_time - 0.55 * (i + 1)) * 4.0, 0.0, 1.0)
			3: _update_meter(delta)
	super(delta)


func _attack(_power: bool) -> void:
	_windup("Prism Crush", damage, windup, true, reach)


func _signature(dist: float) -> void:
	if dist > reach:
		_windup("Raster Sweep", damage, windup, true, 0, minf(dist - 1.1, 8.0))
	else:
		_attack(true)


func _execute() -> void:
	if pending == "block":
		pending = "rush"
	super()


func _receive(hit: Hit) -> void:
	if phase == 3:
		hit.damage *= 2.0 if exposed_left > 0 else 0.25
	super(hit)


func _update_visuals() -> void:
	super()
	var status := "FRAME DROPPER   %d HP" % ceili(hp)
	if _warning > 0:
		status += "\n! STUTTER  %.1fs" % _warning
		_glow(Color.WHITE, 0.6 + 0.25 * sin(_warning * 36))
	elif phase == 3:
		status += "\nEXPOSED  2x  %.1fs" % exposed_left if exposed_left > 0 else "\nSHIELD  /  %d of 2   •   45 FPS" % active_pillars
	_core.emission = GPU.CYAN if exposed_left > 0 else GPU.PINK
	_core.albedo_color = _core.emission
	tag.text = status


func _cleanup() -> void:
	_clear_screen()
	_release_player()
	if is_instance_valid(markers.hud) and markers.hud.is_inside_tree():
		markers.hud.hide_meter(METER)


func _reboot() -> void:
	_cleanup()
	super()


func _exit_tree() -> void:
	_cleanup()
