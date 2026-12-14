extends "res://game/enemies/EnemyBase.gd"

const GPU := preload("res://game/enemies/gpu/GpuMarkerHelper.gd")
const LIMIT := 60
var unit_count := LIMIT
var alive_count := 0
var pixels := MultiMesh.new()
var offsets := PackedVector3Array()
var _alive := PackedByteArray()
var _drift := PackedVector3Array()
var _chip_interval := 0.9
var _clock := 0.0


func apply_enemy_def(def: EnemyDefinition, params: Dictionary = {}) -> void:
	super(def, params)
	unit_count = clampi(int(params.get("count", LIMIT)), 1, LIMIT)
	_chip_interval = float(def.extra_params.get("chip_interval", 0.9))


func _ready() -> void:
	hp = max_hp
	alive_count = unit_count
	add_to_group("pixel_swarms")
	hurtbox.hit_received.connect(_receive)
	$Body.disabled = true
	var envelope := CylinderShape3D.new()
	envelope.radius = 1.55
	envelope.height = 2.15
	$Hurtbox/Shape.shape = envelope
	tag.position.y = 2.35
	var box := BoxMesh.new()
	box.size = Vector3(0.18, 0.18, 0.18)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	box.material = mat
	pixels.transform_format = MultiMesh.TRANSFORM_3D
	pixels.use_colors = true
	pixels.mesh = box
	pixels.instance_count = unit_count
	var batch := MultiMeshInstance3D.new()
	batch.name = "Pixels"
	batch.multimesh = pixels
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(batch)
	for i in unit_count:
		var angle := i * 2.39996
		var radius := 1.5 * sqrt((i + 0.5) / unit_count)
		offsets.append(Vector3(cos(angle) * radius, 1.0 + 0.57 * sin(i * 1.72), sin(angle) * radius))
		_alive.append(1)
		_drift.append(Vector3.ZERO)
		pixels.set_instance_color(i, [GPU.CYAN, GPU.PINK, GPU.VIOLET, Color.WHITE][i % 4])
		pixels.set_instance_transform(i, Transform3D(Basis.IDENTITY, offsets[i]))
	_update_count()


func _physics_process(delta: float) -> void:
	if hp <= 0:
		return
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as Node3D
	if not player:
		return
	state = State.CHASE
	_clock += delta
	_repath -= delta
	cooldown = maxf(0, cooldown - delta)
	var gap := player.global_position - global_position
	gap.y = 0
	if gap.length() > 0.65:
		global_position += _path(player.global_position) * minf(speed * delta, gap.length() - 0.65)
	var close := false
	var contact := Vector3.ZERO
	var target := player.global_position - global_position
	target.y = 0
	# Orbit the moving group center. Sample six neighbours per unit, independent of physics.
	for i in unit_count:
		if not _alive[i]:
			continue
		var p := offsets[i]
		var angle := i * 2.39996 + _clock * (0.64 + 0.035 * (i % 5))
		var goal := Vector3(cos(angle), 0, sin(angle)) * (0.44 + 0.17 * (i % 7))
		goal += target.limit_length(0.45)
		var force := (goal - p) * 3.5
		for j in 6:
			var k := (i + 1 + j * 5) % unit_count
			if _alive[k]:
				var diff := p - offsets[k]
				force += diff * maxf(0.0, 0.24 - diff.length_squared()) * 28.0
		force.y = 0
		_drift[i] = _drift[i].lerp(force, minf(delta * 7, 1))
		p += _drift[i] * delta
		p.y = 1.0 + 0.52 * sin(i * 1.72 + _clock * 2.5) + 0.11 * sin(angle * 4)
		offsets[i] = p
		pixels.set_instance_transform(i, Transform3D(Basis(Vector3(1,1,0).normalized(), angle), p))
		if Vector2(p.x - target.x, p.z - target.z).length_squared() <= 1.21:
			close = true
			contact = p
	if close and cooldown <= 0.000001 and absf(player.global_position.y - global_position.y) < 2:
		var receiver := player.get_node_or_null("PlayerHurtbox") as Receiver
		if receiver:
			cooldown = _chip_interval
			var hit := Hit.new()
			hit.attacker = self
			hit.damage = damage
			hit.direction = (target - Vector3(contact.x, 0, contact.z)).normalized()
			receiver.receive(hit)


func _remove_pixel(index: int) -> void:
	_alive[index] = 0
	alive_count -= 1
	pixels.set_instance_transform(index, Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), offsets[index]))


func _receive(hit: Hit) -> void:
	if hit.evaded or hit.damage <= 0 or alive_count == 0:
		return
	var source := to_local(hit.attacker.global_position) if is_instance_valid(hit.attacker) and hit.attacker is Node3D else Vector3.ZERO
	source.y = 1.0
	for strike in mini(alive_count, 3 if hit.heavy else 1):
		var best := INF
		var index := -1
		for i in unit_count:
			if _alive[i]:
				var distance := source.distance_squared_to(offsets[i])
				if distance < best:
					best = distance
					index = i
		_remove_pixel(index)
	var before := hp
	_update_count()
	hit.damage = before - hp


func apply_aoe_burst(origin: Vector3, radius: float, amount: float) -> int:
	if alive_count == 0 or amount <= 0 or radius <= 0:
		return 0
	var before := alive_count
	var local := to_local(origin)
	for i in unit_count:
		var gap := offsets[i] - local
		if _alive[i] and absf(gap.y) <= 2.1 and Vector2(gap.x, gap.z).length_squared() <= radius * radius:
			_remove_pixel(i)
	if before > alive_count:
		GPU.pulse(self, 1.9, GPU.PINK)
		GPU.pulse(self, 1.45, GPU.CYAN)
		_update_count()
	return before - alive_count


func _update_count() -> void:
	hp = max_hp * float(alive_count) / unit_count
	tag.text = "PIXELS  %d / %d" % [alive_count, unit_count]
	if alive_count == 0:
		state = State.REBOOTING
		remove_from_group("pixel_swarms")
		GPU.reboot(self)
