extends Node3D

@export var mouse_sensitivity: float = 0.0025
@export var stick_sensitivity: float = 2.8

var _look := Vector2.ZERO


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed and not event.echo:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_orbit(event.screen_relative * mouse_sensitivity)


func _process(delta: float) -> void:
	var axes := Vector2.ZERO
	for device in Input.get_connected_joypads():
		var stick := Vector2(Input.get_joy_axis(device, JOY_AXIS_RIGHT_X),
				Input.get_joy_axis(device, JOY_AXIS_RIGHT_Y))
		if stick.length_squared() > axes.length_squared():
			axes = stick
	var strength := clampf((axes.length() - 0.15) / 0.85, 0.0, 1.0)
	_look = _look.lerp(axes.normalized() * strength, 1.0 - exp(-20.0 * delta))
	_orbit(_look * stick_sensitivity * delta)


func _orbit(offset: Vector2) -> void:
	rotation = Vector3(clampf(rotation.x - offset.y, deg_to_rad(-45.0), deg_to_rad(35.0)),
			wrapf(rotation.y - offset.x, -PI, PI), 0.0)


func _exit_tree() -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
