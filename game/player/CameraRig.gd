extends Node3D

@export var mouse_sensitivity: float = 0.0025
@export var stick_sensitivity: float = 2.8
@export var screen_shake_enabled: bool = true
@onready var camera: Camera3D = $SpringArm3D/Camera3D
var _trauma := 0.0
var focus: Node3D


func set_screen_shake_enabled(enabled: bool) -> void:
	screen_shake_enabled = enabled
	if not enabled:
		_trauma = 0.0
		_shake(0.0)


func add_trauma(amount: float) -> void:
	if screen_shake_enabled:
		_trauma = minf(1.0, _trauma + amount)


func _shake(delta: float) -> void:
	_trauma = maxf(0.0, _trauma - delta * 3.8)
	var amount := _trauma * _trauma if screen_shake_enabled else 0.0
	camera.h_offset = randf_range(-0.055, 0.055) * amount
	camera.v_offset = randf_range(-0.04, 0.04) * amount
	camera.rotation.z = randf_range(-0.025, 0.025) * amount

var _look := Vector2.ZERO


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed and not event.echo:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_orbit(event.screen_relative * mouse_sensitivity)


func _process(delta: float) -> void:
	if _trauma > 0.0:
		_shake(delta)
	var axes := Vector2.ZERO
	for device in Input.get_connected_joypads():
		var stick := Vector2(Input.get_joy_axis(device, JOY_AXIS_RIGHT_X),
				Input.get_joy_axis(device, JOY_AXIS_RIGHT_Y))
		if stick.length_squared() > axes.length_squared():
			axes = stick
	var strength := clampf((axes.length() - 0.15) / 0.85, 0.0, 1.0)
	_look = _look.lerp(axes.normalized() * strength, 1.0 - exp(-20.0 * delta))
	_orbit(_look * stick_sensitivity * delta)
	if is_instance_valid(focus) and focus.is_inside_tree() and not focus.is_queued_for_deletion():
		var toward := get_parent_node_3d().global_basis.inverse() * (focus.global_position - global_position)
		rotation.y = lerp_angle(rotation.y, atan2(-toward.x, -toward.z), 1.0 - exp(-8.0 * delta))


func _orbit(offset: Vector2) -> void:
	rotation = Vector3(clampf(rotation.x - offset.y, deg_to_rad(-45.0), deg_to_rad(35.0)),
			wrapf(rotation.y - offset.x, -PI, PI), 0.0)


func _exit_tree() -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
