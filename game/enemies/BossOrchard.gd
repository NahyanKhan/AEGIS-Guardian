extends "res://game/enemies/BossBase.gd"

var _guard_next := false
var _side := 1.0
const BLINK := "Phantom Blink-Slash"
var _echo := false
var _blink_time := 0.0
var _phasing := false
var _exceptions: Array[PhysicsBody3D] = []


func _signature(dist: float) -> void:
	_echo = false
	_blink(dist)


func _blink(dist: float) -> void:
	_face(player.global_position - global_position)
	_blink_time = 0.18
	_windup(BLINK, 22.0, 0.45, true, 2.95, clampf(dist + 1.25, 2.0, 12.0))
	_lane(_dash_distance, 0.14)
	# A frozen copy of the imported rig, without AI or collision nodes.
	var ghost := model.instantiate() as Node3D
	ghost.top_level = true
	add_child(ghost)
	ghost.global_transform = (animator.get_parent() as Node3D).global_transform
	var mat := Armor.glass(Color("74eaff"), 0.27)
	for part: MeshInstance3D in ghost.find_children("*","MeshInstance3D",true,false):
		part.material_override = mat
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pose := ghost.find_child("AnimationPlayer",true,false) as AnimationPlayer
	pose.play("Idle")
	pose.advance(0.1)
	pose.pause()
	var fade := ghost.create_tween()
	fade.tween_property(mat,"albedo_color:a",0.0,0.48).set_delay(strike_delay)
	fade.tween_callback(ghost.queue_free)


func _advance_attack() -> void:
	if move_name != BLINK:
		super()
		return
	var time := elapsed - strike_delay
	if time < -0.000001:
		return
	if not striking:
		striking = true
		animator.play_dodge()
		# Pass through actors, retaining world collision throughout the blink.
		_phasing = true
		for group in ["player", "allies", "enemies"]:
			for body in get_tree().get_nodes_in_group(group):
				if body is PhysicsBody3D and body != self and body not in get_collision_exceptions():
					add_collision_exception_with(body)
					_exceptions.append(body)
	if time < _blink_time:
		heading = -global_basis.z * _dash_distance / _blink_time
	elif _phasing:
		_restore_body()
		animator.play_heavy()
		hitbox.open(true, strike_damage, 8.0)
		Armor.wave(self, global_position+Vector3.UP*0.84, Color("81efff"), _radius, 0.26, true)
		Armor.wave(self, global_position+Vector3.UP*0.85, accent, _radius, 0.28)
	elif time >= _blink_time + 0.15:
		if phase == 2 and not _echo:
			_echo = true
			_blink(global_position.distance_to(player.global_position))
		else:
			_finish_attack()


func _restore_body() -> void:
	for body in _exceptions:
		if is_instance_valid(body):
			remove_collision_exception_with(body)
	_exceptions.clear()
	_phasing = false


func _enter(next: State, duration := 0.0) -> void:
	if _phasing:
		call_deferred("_restore_body")
	super(next, duration)


func _decide(dist: float, toward: Vector3, _delta: float) -> void:
	if cooldown > 0.0 and dist < reach:
		_face(toward)
		heading = toward.cross(Vector3.UP) * _side * (5.8 if phase == 2 else 3.5)
	elif _guard_next and dist <= 3.5:
		_guard_next = false
		_face(toward)
		_enter(State.BLOCK, 1.1)
	else:
		_pursue(dist, toward)


func _attack(power: bool) -> void:
	if power and global_position.distance_to(player.global_position) <= 2.5:
		_windup("Guard Break", 20.0, 0.42, true)
	else:
		_dash(damage)


func _finish_attack() -> void:
	if move_name == "Dash-Strike" and phase == 2:
		_windup("Spinning Slash", 18.0, 0.42, true, 3.1)
		return
	_guard_next = move_name != "Counter Slash"
	_side *= -1.0
	super()


func _on_hit(hit: Hit, rear: bool) -> void:
	if hit.guard_broken or hit.heavy:
		_guard_next = false
		_enter(State.STAGGER, 1.0)
	elif hit.blocked:
		_face(-hit.direction)
		_windup("Counter Slash", 18.0, 0.38, false)
	elif state != State.ATTACK:
		super(hit, rear)


func _update_visuals() -> void:
	super()
	if move_name == BLINK:
		_ring.visible = false
	if state == State.BLOCK:
		_glow(accent, 0.26)
