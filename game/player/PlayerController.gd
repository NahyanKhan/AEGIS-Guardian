extends CharacterBody3D

@export var move_speed: float = 7.5
@export var acceleration: float = 40.0
@export var deceleration: float = 45.0
@export var gravity: float = 24.0
@export var turn_speed: float = 14.0

var movement_locked: bool = false
var controls_inverted: bool = false
var speed_multiplier: float = 1.0

@onready var visual: Node3D = $VisualRoot
@onready var pivot: Node3D = $CameraPivot


func _strength(action: StringName, fallback: Key) -> float:
	if InputMap.has_action(action):
		return Input.get_action_strength(action)
	return float(Input.is_physical_key_pressed(fallback))


func get_move_input_vector() -> Vector2:
	if movement_locked:
		return Vector2.ZERO
	var back := &"move_backward" if InputMap.has_action(&"move_backward") else &"move_back"
	var axes := Vector2(
		_strength(&"move_right", KEY_D) - _strength(&"move_left", KEY_A),
		_strength(back, KEY_S) - _strength(&"move_forward", KEY_W)
	).limit_length()
	# Avoid adding the same stick twice if it is also bound in InputMap.
	for device in Input.get_connected_joypads():
		var stick := Vector2(Input.get_joy_axis(device, JOY_AXIS_LEFT_X),
				Input.get_joy_axis(device, JOY_AXIS_LEFT_Y))
		var strength := clampf((stick.length() - 0.15) / 0.85, 0.0, 1.0)
		if strength > axes.length():
			axes = stick.normalized() * strength
	return -axes if controls_inverted else axes


func get_facing_direction() -> Vector3:
	return -visual.global_basis.z.normalized()


func _physics_process(delta: float) -> void:
	var axes := get_move_input_vector()
	var forward := -pivot.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var direction := forward.cross(Vector3.UP) * axes.x - forward * axes.y
	var target := direction * move_speed * speed_multiplier
	var rate := acceleration if not direction.is_zero_approx() else deceleration
	var planar := Vector2(velocity.x, velocity.z).move_toward(
			Vector2(target.x, target.z), rate * delta)
	velocity.x = planar.x
	velocity.z = planar.y
	velocity.y = 0.0 if is_on_floor() else velocity.y - gravity * delta
	move_and_slide()
	if not direction.is_zero_approx():
		var local_dir := global_basis.inverse() * direction
		visual.rotation.y = lerp_angle(visual.rotation.y,
				atan2(-local_dir.x, -local_dir.z), 1.0 - exp(-turn_speed * delta))
