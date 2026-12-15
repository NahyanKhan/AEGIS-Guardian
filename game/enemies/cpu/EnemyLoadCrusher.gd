extends "res://game/enemies/EnemyBase.gd"

const Lanes := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
@onready var lanes := Lanes.new()
var _zone: MeshInstance3D


func _ready() -> void:
	super()
	add_child(lanes)
	# Layered pauldrons with inset vents and matching piston cuffs.
	var shell := Lanes.Plating.new(self)
	var head := shell.socket("Head")
	shell.fit(head, Vector3(0, 0.08, -0.035), Vector3(0.39, 0.21, 0.38), shell.blue)
	shell.fit(head, Vector3(0, 0.035, -0.245), Vector3(0.34, 0.14, 0.075), shell.seam)
	shell.fit(head, Vector3(0, 0.035, -0.285), Vector3(0.16, 0.085, 0.04), shell.cyan, 0, "hex")
	var chest := shell.socket("Chest")
	shell.fit(chest, Vector3(0, 0.1, -0.26), Vector3(0.62, 0.53, 0.28), shell.blue)
	shell.fit(chest, Vector3(0, 0.1, -0.405), Vector3(0.43, 0.33, 0.06), shell.seam)
	for i in 3:
		shell.fit(chest, Vector3(0, 0.01 + i * 0.09, -0.44), Vector3(0.2 + i * 0.055, 0.045, 0.025), shell.cyan)
	for side: int in [-1, 1]:
		var arm := shell.socket("UpperArm", side)
		shell.fit(arm, Vector3(side * 0.17, -0.04, 0), Vector3(0.55, 0.52, 0.69), shell.navy, -side * 12)
		shell.fit(arm, Vector3(side * 0.16, 0.1, 0), Vector3(0.6, 0.33, 0.73), shell.silver, -side * 12)
		shell.fit(arm, Vector3(side * 0.17, -0.035, -0.36), Vector3(0.4, 0.16, 0.06), shell.blue, -side * 12)
		shell.fit(arm, Vector3(side * 0.17, -0.035, -0.397), Vector3(0.23, 0.044, 0.025), shell.cyan, -side * 12)
		var ankle := shell.socket("LowerLeg", side)
		shell.fit(ankle, Vector3(0, -0.19, -0.15), Vector3(0.25, 0.41, 0.26), shell.navy)
		shell.fit(shell.socket("Foot", side), Vector3(0, 0.055, -0.035), Vector3(0.32, 0.18, 0.39), shell.blue)
		var knee := shell.socket("MidLeg", side)
		shell.fit(knee, Vector3(0, 0, 0), Vector3(0.31, 0.31, 0.31), shell.blue, 0, "hex")
		shell.fit(knee, Vector3(0, 0, -0.155), Vector3(0.21, 0.11, 0.036), shell.silver)
		var fist := shell.socket("LowerArm", side)
		shell.fit(fist, Vector3(side * 0.095, -0.16, -0.11), Vector3(0.43, 0.45, 0.51), shell.blue, side * 16)
		shell.fit(fist, Vector3(side * 0.095, -0.14, -0.37), Vector3(0.29, 0.14, 0.075), shell.silver, side * 16)
	_zone = Lanes.ring(self, reach, Lanes.BLUE)
	_zone.hide()
	var slam := CylinderShape3D.new()
	slam.radius = reach
	slam.height = 1.6
	$Hitbox/Shape.shape = slam
	$Hitbox/Shape.position = Vector3.UP * 0.8


func switch_lane() -> void:
	lanes.redirect("p")


func in_performance_lane() -> bool:
	return lanes.get_lane_type_at(global_position) == "p"


func _execute() -> void:
	pending = "rush"
	super()


# Both regular chase and AILink intents pass through this hook.
func _pursue(dist: float, toward: Vector3) -> void:
	if not lanes.steer(self, get_physics_process_delta_time()):
		super(dist, toward)


func _attack(_power: bool) -> void:
	super(true)


func _receive(hit: Hit) -> void:
	if hit.evaded or hp <= 0:
		return
	var overloaded := in_performance_lane()
	var params := enemy_def.extra_params if enemy_def else {}
	hit.damage *= float(params.get("overload", 2.0)) if overloaded else float(params.get("armour", 0.65))
	if not overloaded:
		Events.cue(get_tree(), "block_clank", global_position)
	super(hit)


func _update_visuals() -> void:
	super()
	var overloaded := in_performance_lane()
	tag.text = _last_tag + ("  P-LANE 2x" if overloaded else "  ARMOURED")
	tag.modulate = Lanes.BLUE if overloaded else Color.WHITE
	_zone.visible = state == State.ATTACK
	if _zone.visible:
		_zone.scale = Vector3.ONE * clampf(elapsed / strike_delay, 0.1, 1.0)


func _reboot() -> void:
	if in_performance_lane():
		get_tree().call_group("bottleneck_hosts", "crusher_cleared")
	_zone.hide()
	super()
