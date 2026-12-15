extends "res://game/enemies/EnemyBase.gd"

const Thermal := preload("res://game/enemies/thermal/ThermalMarkerHelper.gd")
const STUMBLE := 3.5
const MIN_PUSH := 10.0
var is_blocking_fan := false
var stumble_left := 0.0
var markers := Thermal.new()
var fan: Node3D
var _search := 0.0


func _ready() -> void:
	super()
	Thermal.forge(self)
	add_child(markers)
	if not has_meta("lineup"):
		_seek()
	_update_visuals()


func _available(point: Node3D) -> bool:
	if not is_instance_valid(point) or not point.is_inside_tree() or point.is_queued_for_deletion() or point.get_meta("restarted", false):
		return false
	var claim := point.get_meta("vent_claim", 0) as int
	return claim == get_instance_id() or not is_instance_id_valid(claim)


func _release() -> void:
	if is_instance_valid(fan) and fan.get_meta("vent_claim", 0) == get_instance_id():
		fan.remove_meta("vent_claim")
	if has_meta("blocking_fan_id"):
		remove_meta("blocking_fan_id")
	is_blocking_fan = false
	fan = null


func _exit_tree() -> void:
	_release()


func _seek() -> void:
	var best := INF
	for point in markers.get_fan_towers():
		var dist := global_position.distance_squared_to(point.global_position)
		if _available(point) and dist < best and not markers.is_fan_blocked(point):
			best = dist
			fan = point
	if fan:
		fan.set_meta("vent_claim", get_instance_id())
		if best <= 0.36:
			_anchor()


func _anchor() -> void:
	is_blocking_fan = true
	set_meta("blocking_fan_id", str(fan.name))
	impulse = Vector3.ZERO


func _physics_process(delta: float) -> void:
	if state == State.REBOOTING:
		return
	stumble_left = maxf(0.0, stumble_left - delta)
	_search -= delta
	if not _available(fan):
		_release()
		if stumble_left <= 0 and _search <= 0:
			_seek()
			_search = 0.25
	elif is_blocking_fan and global_position.distance_to(fan.global_position) > 2.6:
		_release()
	if fan or stumble_left > 0:
		pending = ""
	super(delta)


func _pursue(dist: float, toward: Vector3) -> void:
	if not fan:
		super(dist, toward)
		return
	if not is_blocking_fan:
		if global_position.distance_to(fan.global_position) > 0.55:
			heading = _path(fan.global_position) * speed
			_face(heading)
			return
		_anchor()
	_face(toward)
	if dist <= reach and cooldown <= 0:
		_attack(true)


func _separate() -> Vector3:
	return Vector3.ZERO if is_blocking_fan else super()


func _on_hit(hit: Hit, rear: bool) -> void:
	if is_blocking_fan:
		if hit.heavy or hit.guard_break or hit.knockback >= MIN_PUSH:
			var away := hit.direction.slide(Vector3.UP).normalized()
			if away.is_zero_approx():
				away = global_basis.z
			_release()
			# EnemyBase removes 26 m/s each second. This travels ~5 m on open ground.
			impulse = away * 16.0
			stumble_left = STUMBLE
			_enter(State.STAGGER, STUMBLE)
			_update_visuals()
		else:
			impulse = Vector3.ZERO
	elif stumble_left <= 0.0:
		super(hit, rear)


func _update_visuals() -> void:
	super()
	var status := "[» SEEKING FAN]" if fan else "[■ SHOVE]"
	if is_blocking_fan:
		status = "[▲ BLOCKING FAN]"
	elif stumble_left > 0:
		status = "[KNOCKED OFF — RESTART FAN!] %.1fs" % stumble_left
	tag.text = "VENT BLOCKER   %d HP\n%s" % [ceili(hp), status]


func _reboot() -> void:
	_release()
	super()
