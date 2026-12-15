extends "res://game/enemies/EnemyBase.gd"

const Lanes := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
@onready var lanes := Lanes.new()
var _normal_speed: float
var _clog := false


func _ready() -> void:
	super()
	add_child(lanes)
	_normal_speed = speed
	# Compact sensor hood with folded, striped carapace halves.
	var shell := Lanes.Plating.new(self)
	var head := shell.socket("Head")
	shell.fit(head, Vector3(0, 0.14, 0), Vector3(0.52, 0.22, 0.48), shell.blue)
	shell.fit(head, Vector3(0, 0.14, -0.23), Vector3(0.31, 0.055, 0.045), shell.cyan)
	for side: int in [-1, 1]:
		shell.fit(head, Vector3(side * 0.23, 0.015, 0), Vector3(0.13, 0.27, 0.37), shell.silver, -side * 12)
		shell.fit(head, Vector3(side * 0.16, 0.25, 0.08), Vector3(0.07, 0.2, 0.09), shell.navy, -side * 21, "blade")
		var hip := shell.socket("UpperLeg", side)
		shell.fit(hip, Vector3(side * 0.045, -0.045, -0.06), Vector3(0.22, 0.22, 0.29), shell.blue, side * 20)
		shell.fit(hip, Vector3(side * 0.045, -0.04, -0.205), Vector3(0.13, 0.044, 0.02), shell.cyan, side * 20)


func switch_lane() -> void:
	lanes.redirect("e")


func _physics_process(delta: float) -> void:
	if hp <= 0:
		return
	var lane := lanes.get_lane_type_at(global_position)
	if lane == "e":
		var fx := FX.get_for_scene(get_tree())
		if fx:
			fx.play_hit_spark(global_position + Vector3.UP * 0.5, false, false)
		get_tree().call_group("bottleneck_hosts", "mite_cleared")
		hp = 0
		_reboot()
		return
	_clog = lane == "p"
	var boost := float(enemy_def.extra_params.pressure) if enemy_def else 1.18
	speed = _normal_speed * boost if _clog else _normal_speed
	super(delta)


func _execute() -> void:
	# A mite must never turn a single light hit into a blocked hit.
	pending = "rush"
	super()


# Both regular chase and AILink intents pass through this hook.
func _pursue(dist: float, toward: Vector3) -> void:
	if not lanes.steer(self, get_physics_process_delta_time()):
		super(dist, toward)
		if dist > reach:
			heading += toward.cross(Vector3.UP) * sin(elapsed * 12.0 + eid) * 1.6


func _update_visuals() -> void:
	super()
	tag.text = _last_tag + ("  P-CLOG" if _clog else "")
