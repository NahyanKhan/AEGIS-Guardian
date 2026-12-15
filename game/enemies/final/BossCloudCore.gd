extends "res://game/enemies/BossBase.gd"

const Link := preload("res://game/enemies/final/FinalMarkerHelper.gd")
const Parts := Link.Parts
const CYCLE := ["cpu", "gpu", "npu"]
var shielded := false
var weakness := "npu"
var _cycle_time := 0.0
var _prompted := false
var _initialized := false
var _tower := Node3D.new()
var _racks: Array[Node3D] = []
var _heart: StandardMaterial3D
enum Move { PULSE, TETHER, FORK, RAM, STORM }
const ROTATIONS := [
	[Move.PULSE, Move.TETHER, Move.RAM, Move.FORK],
	[Move.FORK, Move.RAM, Move.PULSE, Move.TETHER, Move.FORK],
	[Move.STORM, Move.RAM, Move.FORK, Move.TETHER, Move.STORM]
]
const WARNINGS := ["◎ PULSE", "× TETHER", "⋔ SPLIT BEAM", "» CORE RUSH", "◎ STORM"]
var _move := Move.PULSE
var _index := 0
var _side := 1.0
var _lanes: Array[MeshInstance3D] = []
var _boxes: Array[CollisionShape3D] = []
var _rush := Vector3.ZERO
var _travel := 0.0
var _impact_time := 0.0
var _arcs := MultiMeshInstance3D.new()
const SECTIONS := 48
var _target := Vector3.ZERO
var _clock := 0.0


# The mobile server uses the boss damage and phase contract without a skeletal rig.
func _ready() -> void:
	armor.free()
	hp = max_hp
	if enemy_def:
		weakness = enemy_def.weak_to_mode
	hurtbox.hit_received.connect(_receive)
	boss_phase_changed.connect(_phase_cue)
	boss_phase_changed.connect(_change_phase)
	boss_hp_changed.emit(enemy_type, hp, max_hp)
	var body := CylinderShape3D.new()
	body.height = size_factor * 1.95
	body.radius = 1.13
	agent.radius = body.radius
	Link.guard_contacts(self)
	for part: CollisionShape3D in [$Body, $Hurtbox/Shape]:
		part.shape = body
		part.position.y = body.height * 0.5
	tag.position.y = body.height + 0.68
	_circle.height = 1.9
	$Hitbox/Shape.shape = _circle
	$Hitbox/Shape.position = Vector3.UP * 0.95
	_build_server()
	_ring.free()
	_build_indicators()
	_beam.mesh = BoxMesh.new()
	_beam.material_override = _heart
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_beam)
	_enter(State.IDLE)
	cooldown = 1.6
	if not has_meta("lineup"):
		add_to_group("cloud_cores")
		refresh_shield()
	_initialized = true
	_update_visuals()


func _build_indicators() -> void:
	var segments := MultiMesh.new()
	segments.transform_format = MultiMesh.TRANSFORM_3D
	segments.mesh = BoxMesh.new()
	segments.instance_count = SECTIONS
	_arcs.multimesh = segments
	_arcs.material_override = _heart
	_arcs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_arcs)
	for i in 3:
		var stripe := Parts.plate(self, Vector3.ZERO, Vector3.ONE, Parts.material(Color("ad61ff")))
		_lanes.append(stripe)
		var collider := CollisionShape3D.new()
		collider.shape = BoxShape3D.new()
		collider.disabled = true
		hitbox.add_child(collider)
		_boxes.append(collider)


func _show_radius(radius: float) -> void:
	# Omit arcs in the shadow of cover, including cover next to a tether impact.
	var batch := _arcs.multimesh
	var count := 0
	for i in SECTIONS:
		var axis := Basis(Vector3.UP, TAU * i / SECTIONS)
		var point := _target + axis.z * radius
		if not Link.sees(self, to_global(point)):
			continue
		if _move == Move.TETHER and not Link.clear_path(self, to_global(_target) + Vector3.UP, to_global(point) + Vector3.UP):
			continue
		var size := Vector3(radius * TAU / SECTIONS * 0.95, 0.04, 0.09)
		batch.set_instance_transform(count, Transform3D(axis.scaled_local(size), point + Vector3.UP * 0.07))
		count += 1
	batch.visible_instance_count = count
	_arcs.show()


func _build_server() -> void:
	var obsidian := Parts.material(enemy_def.primary_color if enemy_def else Color("151126"), false)
	var violet := Parts.material(Color("7b2cbf"))
	_heart = Parts.material(accent)
	add_child(_tower)
	_mesh = Parts.plate(_tower, Vector3(0,1.76,0), Vector3(1.28,3.52,1.28), obsidian)
	for i in 4:
		var face := Node3D.new()
		_tower.add_child(face)
		face.rotation.y = i * PI * 0.5
		Parts.plate(face, Vector3(0,1.76,-0.65), Vector3(0.18,3.38,0.05), _heart)
		Parts.plate(face, Vector3(0,1.76,-0.69), Vector3(0.55,0.55,0.09), violet, 45)
		Parts.plate(face, Vector3(0,1.76,-0.75), Vector3(0.41,0.41,0.08), obsidian, 45)
		Parts.plate(face, Vector3(0,1.76,-0.8), Vector3(0.22,0.22,0.06), _heart, 45)
		Parts.plate(face, Vector3(0,3.54,-0.48), Vector3(0.42,0.34,0.32), obsidian)
		Parts.plate(face, Vector3(0,3.72,-0.48), Vector3(0.32,0.04,0.23), violet)
	for y in [0.65, 2.87]:
		var rack := Node3D.new()
		add_child(rack)
		rack.position.y = y
		_racks.append(rack)
		Parts.ring(rack, 1.07, accent)
		for i in 10:
			var bay := Node3D.new()
			rack.add_child(bay)
			bay.rotation.y = i * TAU / 10.0
			Parts.plate(bay, Vector3(0,0,-1), Vector3(0.54,0.88,0.25), obsidian)
			for row in 3:
				Parts.plate(bay, Vector3(0,0.24-row*0.24,-1.13), Vector3(0.4,0.044,0.02), violet if row else _heart)


func refresh_shield() -> void:
	var was := shielded
	shielded = false
	for link in get_tree().get_nodes_in_group("cloud_cables"):
		if not link.get_parent().has_meta("lineup") and not link.get_parent().is_queued_for_deletion():
			shielded = true
			break
	if was and not shielded:
		get_tree().create_timer(1.15, false).timeout.connect(_announce)
	elif not shielded and not _initialized:
		call_deferred("_announce")


func _announce() -> void:
	if is_inside_tree() and not shielded and hp > 0.0:
		Link.notify(get_tree(), "ALL CLOUD CABLES SEVERED — CORE EXPOSED!")


func _change_phase(_id: String, stage: int) -> void:
	_cycle_time = 0.0
	weakness = "cpu" if stage == 2 else "npu"
	_index = 0


func _receive(hit: Hit) -> void:
	if transition > 0.0 or state == State.REBOOTING or hit.evaded:
		return
	refresh_shield()
	var power := Link.powers(get_tree())
	if shielded:
		hit.damage *= 0.30
	elif power and power.is_mode_active(weakness):
		hit.damage *= 1.75 if phase == 3 else 1.6
	super(hit)


func _on_hit(_hit: Hit, _rear: bool) -> void:
	impulse = Vector3.ZERO


func _enter(next: State, duration := 0.0) -> void:
	hitbox.close()
	_arcs.hide()
	for stripe in _lanes:
		stripe.hide()
	_beam.hide()
	state = next
	remaining = duration
	elapsed = 0.0
	striking = false
	hurtbox.is_invincible = state == State.REBOOTING


func _physics_process(delta: float) -> void:
	if state == State.REBOOTING:
		return
	_clock += delta
	refresh_shield()
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as Node3D
	if transition > 0.0:
		transition = maxf(0.0, transition - delta)
		if transition <= 0.000001:
			transition = 0.0
			_enter(State.IDLE)
	elif player:
		if phase == 2:
			_cycle_time = fmod(_cycle_time + delta, 30.0)
			weakness = CYCLE[floori(_cycle_time / 10.0)]
		elif phase == 3 and not _prompted:
			_check_overdrive()
		if state == State.ATTACK:
			elapsed += delta
			_tick_attack(delta)
		else:
			cooldown -= delta
			var gap := player.global_position - global_position
			gap.y = 0.0
			var visible_target := Link.sees(self, player.global_position)
			if cooldown <= 0.0 and gap.length() <= reach and visible_target:
				_attack(false)
			else:
				_reposition(gap, visible_target, delta)
	_update_visuals()


func _check_overdrive() -> void:
	var power := Link.powers(get_tree())
	var stats = player.get("stats") if "stats" in player else null
	if power and stats and power.can_trigger_overdrive(stats.hp, stats.max_hp, stats.energy, stats.max_energy):
		_prompted = true
		Link.notify(get_tree(), "HP CRITICAL — ACTIVATE NPU OVERDRIVE (V)!")


func _reposition(gap: Vector3, visible_target: bool, delta: float) -> void:
	_repath -= delta
	_sidestep -= delta
	var direction := gap.normalized()
	if not visible_target:
		direction = _path(player.global_position)
	elif gap.length() < 6.5:
		direction = direction.cross(Vector3.UP) * _side
		if gap.length() < 2.3:
			direction = (direction - gap.normalized() * 0.45).normalized()
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	velocity.y = -1.0 if is_on_floor() else velocity.y - 24.0 * delta
	move_and_slide()
	if is_on_wall() and _sidestep <= 0.0:
		_side *= -1.0
		_sidestep = 0.42


func _attack(_power: bool) -> void:
	if not Link.sees(self, player.global_position):
		return
	_enter(State.ATTACK)
	var pattern: Array = ROTATIONS[phase - 1]
	_move = pattern[_index % pattern.size()]
	_index += 1
	var offset := to_local(player.global_position)
	offset.y = 0
	if _move in [Move.PULSE, Move.STORM] and offset.length() > (7.8 if phase == 3 else 5.8):
		_move = Move.FORK
	Events.cue(get_tree(), "enemy_telegraph", global_position)
	strike_delay = windup - 0.12 * (phase - 1)
	_target = offset if _move == Move.TETHER else Vector3.ZERO
	hitbox.position = _target
	for collider in _boxes:
		collider.disabled = true
	$Hitbox/Shape.disabled = _move == Move.FORK
	_radius = 8.0 if _move == Move.STORM else 6.0
	_rush = offset.normalized()
	if _rush.is_zero_approx():
		_rush = Vector3.FORWARD
	if _move == Move.FORK:
		for i in 3:
			_lane_warning(i, _rush.rotated(Vector3.UP, (i - 1) * 0.42), reach, 0.94)
		return
	if _move == Move.RAM:
		_impact_time = 0.0
		strike_delay += 0.15
		_radius = 1.48
		_travel = _lane_warning(0, _rush, minf(offset.length() + 2.0, 9.0), 2.35)
	elif _move == Move.TETHER:
		_radius = 1.65
		Link.span(_beam, global_position + Vector3.UP * 2.2, to_global(_target) + Vector3.UP * 0.07, 0.055)
	_circle.radius = _radius
	_show_radius(_radius)


func _lane_warning(index: int, axis: Vector3, length: float, width: float) -> float:
	var origin := global_position + Vector3.UP
	var end := origin + global_basis * axis * length
	var query := PhysicsRayQueryParameters3D.create(origin, end, 1)
	var obstacle := get_world_3d().direct_space_state.intersect_ray(query)
	if not obstacle.is_empty():
		length = maxf(0.05, origin.distance_to(obstacle.position) - 0.05)
	var center := axis * length * 0.5
	var stripe := _lanes[index]
	stripe.transform = Transform3D(Basis.looking_at(axis), center + Vector3.UP * 0.055)
	stripe.scale = Vector3(width, 0.025, length)
	stripe.show()
	if _move == Move.FORK:
		var collider := _boxes[index]
		collider.transform = Transform3D(Basis.looking_at(axis), center + Vector3.UP * 0.95)
		collider.shape.size = Vector3(width, 1.9, length)
		collider.disabled = false
	return length


func _tick_attack(delta: float) -> void:
	if _move == Move.TETHER and not Link.sees(self, to_global(_target)):
		_recover()
		return
	if elapsed < strike_delay:
		for stripe in _lanes:
			if stripe.visible:
				stripe.transparency = 0.32 + 0.24 * sin(elapsed * 24.0)
		return
	if not striking:
		striking = true
		for stripe in _lanes:
			stripe.transparency = 0.0
			if _move == Move.RAM:
				stripe.hide()
		hitbox.open(_move == Move.RAM, damage, 7.0 if _move == Move.RAM else 4.0)
	var active_time := elapsed - strike_delay
	match _move:
		Move.RAM:
			var step := minf(_travel, delta * 14.0)
			if step > 0 and move_and_collide(global_basis * _rush * step):
				_travel = 0.0
			else:
				_travel -= step
			_show_radius(_radius)
			# Leave the impact volume open through the following Jolt contact step.
			if _travel <= 0.0:
				_impact_time += delta
				if _impact_time >= 0.15:
					_recover()
		Move.FORK, Move.TETHER:
			if active_time >= 0.21:
				_recover()
		_:
			_circle.radius = _radius * clampf(active_time / 0.52, 0.04, 1.0)
			_show_radius(_circle.radius)
			if active_time >= 0.6:
				_recover()


func _recover() -> void:
	_enter(State.IDLE)
	_side *= -1.0
	cooldown = [1.65, 1.1, 0.65][phase - 1]


func _update_visuals() -> void:
	var pulse := sin(_clock * (5 + phase * 2))
	_heart.emission_energy_multiplier = 2.2 + pulse
	_heart.albedo_color = accent.lerp(Color("7b2cbf"), 0.35 + 0.3 * pulse)
	for i in _racks.size():
		_racks[i].rotation.y = _clock * (0.34 + phase * 0.15) * (1 if i else -1)
	var badge: String = "[◇ EXPOSED] " + Link.BADGES[weakness]
	if shielded:
		badge = "[⚡ CABLED] [CABLES ACTIVE — CUT VILLAIN CABLES]"
	if state == State.ATTACK:
		badge += "\n[" + WARNINGS[_move] + "]"
	tag.text = badge


func _reboot() -> void:
	Events.cue(get_tree(), "unit_reboot", global_position)
	var fx := FX.get_for_scene(get_tree())
	if fx:
		fx.play_reboot_burst(global_position, Color("00c7fd"))
	super()
	_arcs.queue_free()
	for stripe in _lanes:
		stripe.queue_free()
	_beam.queue_free()
	for rack in _racks:
		rack.queue_free()
	# Collapse visual parts only. Keep the physics body and its labels stable.
	create_tween().tween_property(_tower, "scale", Vector3.ONE * 0.01, 1.4)
