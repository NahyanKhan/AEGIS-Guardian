extends "res://game/enemies/EnemyBase.gd"

const Lanes := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
@onready var lanes := Lanes.new()
var _blink_wait := 1.2
var _blinking := false
var _previous: Node3D
var _warning: Node3D
var _pulse_shape := CylinderShape3D.new()
var _melee_shape: Shape3D
var _interval := 5.0


func _ready() -> void:
	super()
	add_child(lanes)
	var params := enemy_def.extra_params if enemy_def else {}
	_interval = float(params.get("blink_interval", 5.0))
	_pulse_shape.radius = float(params.get("pulse_radius", 3.2))
	_pulse_shape.height = 2.0
	_melee_shape = $Hitbox/Shape.shape
	# A forked receiver and short swept vanes grow out of the shoulder shells.
	var shell := Lanes.Plating.new(self)
	var chest := shell.socket("Chest")
	shell.fit(chest, Vector3(0, 0.01, -0.16), Vector3(0.33, 0.29, 0.19), shell.blue, 30, "hex")
	shell.fit(chest, Vector3(0, 0.01, -0.26), Vector3(0.15, 0.16, 0.035), shell.amber, 180, "blade")
	var head := shell.socket("Head")
	shell.fit(head, Vector3(0, 0.09, -0.04), Vector3(0.32, 0.14, 0.26), shell.navy)
	shell.fit(head, Vector3(0, 0.063, -0.18), Vector3(0.22, 0.043, 0.028), shell.amber)
	for side: int in [-1, 1]:
		shell.fit(head, Vector3(side * 0.135, 0.17, 0.01), Vector3(0.09, 0.3, 0.11), shell.silver, -side * 17, "blade")
		var shin := shell.socket("LowerLeg", side)
		shell.fit(shin, Vector3(0, -0.14, 0.03), Vector3(0.16, 0.32, 0.18), shell.navy)
		shell.fit(shin, Vector3(0, -0.12, -0.058), Vector3(0.075, 0.23, 0.038), shell.cyan, 0, "blade")
		shell.fit(shell.socket("Foot", side), Vector3(0, 0.04, -0.06), Vector3(0.17, 0.11, 0.3), shell.blue)
		var arm := shell.socket("UpperArm", side)
		shell.fit(arm, Vector3(side * 0.04, 0, 0), Vector3(0.34, 0.24, 0.38), shell.blue, side * 22)
		shell.fit(arm, Vector3(side * 0.13, 0.15, 0.06), Vector3(0.19, 0.53, 0.17), shell.navy, -side * 32, "blade")
		shell.fit(arm, Vector3(side * 0.14, 0.16, -0.028), Vector3(0.075, 0.39, 0.03), shell.amber, -side * 32, "blade")
		var wrist := shell.socket("LowerArm", side)
		shell.fit(wrist, Vector3(side * 0.09, -0.075, -0.07), Vector3(0.18, 0.28, 0.21), shell.silver, side * 45)
		shell.fit(wrist, Vector3(side * 0.09, -0.075, -0.18), Vector3(0.05, 0.18, 0.028), shell.amber, side * 45)
	_warning = Node3D.new()
	add_child(_warning)
	_warning.top_level = true
	Lanes.ring(_warning, _pulse_shape.radius, Lanes.GOLD)
	Lanes.caption(_warning, Vector3.UP * 0.45, "! INTERRUPT  /  DODGE")
	_warning.hide()


func _physics_process(delta: float) -> void:
	_blink_wait -= delta
	if _blink_wait <= 0 and state == State.CHASE and is_instance_valid(player):
		_prepare_blink()
	super(delta)


func _prepare_blink() -> void:
	var best := INF
	var destination := player.global_position + player.global_basis.z * 1.8
	var selected: Node3D = null
	for marker in lanes.get_all_markers("p") + lanes.get_all_markers("e"):
		if marker == _previous or marker.global_position.distance_squared_to(global_position) < 0.01:
			continue
		var point: Vector3 = marker.global_position
		var depth := float(marker.get_meta("half_length", 0.0))
		if depth > 0:
			var along: Vector3 = marker.to_local(player.global_position)
			point = marker.to_global(Vector3(0, 0, clampf(along.z, -depth, depth)))
		var d := point.distance_squared_to(player.global_position)
		if d < best:
			best = d
			selected = marker
			destination = point
	_previous = selected
	_blink_wait = _interval
	_attack(false)
	_blinking = true
	_warning.global_position = destination
	_warning.show()


func is_interrupt_pulse() -> bool:
	return _blinking and striking


func _advance_attack() -> void:
	if _blinking and not striking and elapsed >= strike_delay:
		global_position = _warning.global_position
		_warning.hide()
		$Hitbox/Shape.shape = _pulse_shape
		$Hitbox/Shape.position = Vector3.UP
	super()


func _enter(next: State, duration := 0.0) -> void:
	if _blinking:
		_blinking = false
		_warning.hide()
		$Hitbox/Shape.set_deferred("shape", _melee_shape)
		$Hitbox/Shape.set_deferred("position", Vector3(0, 0.9, -1))
	super(next, duration)


func _update_visuals() -> void:
	super()
	tag.text = _last_tag + ("  ! STUN" if _blinking else "")
	if _blinking:
		_glow(Lanes.GOLD, 0.55 + 0.3 * sin(elapsed * 38.0))
