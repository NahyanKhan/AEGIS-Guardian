extends "res://game/enemies/EnemyBase.gd"

const GPU := preload("res://game/enemies/gpu/GpuMarkerHelper.gd")
@onready var markers := GPU.new()
@onready var prism := Node3D.new()
var district: Node3D
var corruption_left := 10.0
var _period := 10.0
var _warning: MeshInstance3D
var _clock := 0.0


func _ready() -> void:
	add_child(markers)
	add_child(prism)
	prism.position.y = 1.02
	hp = max_hp
	_period = float(enemy_def.extra_params.corruption_seconds) if enemy_def else 10.0
	corruption_left = _period
	hurtbox.hit_received.connect(_receive)
	tag.position.y = 2.14
	prism.scale = Vector3.ONE * size_factor
	var lens := GPU.Parts.material(GPU.PINK)
	var edge := GPU.Parts.material(GPU.CYAN)
	_mesh = GPU.Parts.plate(prism, Vector3.ZERO, Vector3(0.52, 0.52, 0.52), lens, 45)
	_mesh.rotation.x = PI / 4
	GPU.cage(prism, 0.69, 0.93, edge)
	for i in 4:
		var vane := Node3D.new()
		prism.add_child(vane)
		vane.rotation.y = PI * 0.5 * i
		GPU.Parts.plate(vane, Vector3(0.6, 0.04, 0), Vector3(0.17, 0.49, 0.16), lens, 22)
	_warning = GPU.Parts.ring(self, reach, GPU.PINK)
	_warning.hide()
	_pick_district()


func _available(pad: Node3D) -> bool:
	if not is_instance_valid(pad) or not pad.is_inside_tree() or pad.is_queued_for_deletion():
		return false
	if pad.has_method("is_rendered"):
		return pad.call("is_rendered")
	return pad.get_meta("rendered", true)


func _pick_district() -> void:
	district = null
	var best := INF
	for pad in markers.get_districts():
		if not _available(pad):
			continue
		var distance := global_position.distance_squared_to(pad.global_position)
		if distance < best:
			best = distance
			district = pad
	corruption_left = _period


func _corrupt() -> void:
	district.set_meta("rendered", false)
	if district.has_method("set_rendered"):
		district.call("set_rendered", false)
	GPU.notify_marker(district, &"district_rendered", false)
	GPU.pulse(district, 3.0, GPU.PINK)
	if is_instance_valid(markers.hud):
		markers.hud.toast("SHADER WISP REVERTED DISTRICT TO WIREFRAME!")
	_pick_district()


func _physics_process(delta: float) -> void:
	if hp <= 0:
		return
	_clock += delta
	prism.position.y = 1.02 + 0.15 * sin(_clock * 3.4)
	prism.rotation.y += delta * 1.9
	_mesh.rotation.z += delta * 2.8
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as Node3D
	if not is_instance_valid(district) or not _available(district):
		_pick_district()
	if is_instance_valid(district):
		corruption_left = maxf(0, corruption_left - delta)
		tag.text = "WIREFRAME %.1fs  /  %d HP" % [corruption_left, ceili(hp)]
		if corruption_left <= 0.000001:
			_corrupt()
	else:
		tag.text = "SHADER WISP   %d HP" % ceili(hp)
	if not player:
		return
	var goal := district.global_position if is_instance_valid(district) else player.global_position
	var gap := goal - global_position
	gap.y = 0
	var distance := global_position.distance_to(player.global_position)
	cooldown = maxf(0, cooldown - delta)
	if state == State.ATTACK:
		elapsed += delta
		if elapsed >= windup:
			if distance <= reach:
				var receiver := player.get_node_or_null("PlayerHurtbox") as Receiver
				if receiver:
					var hit := Hit.new()
					hit.attacker = self
					hit.damage = damage
					hit.direction = (player.global_position - global_position).normalized()
					receiver.receive(hit)
			GPU.pulse(self, reach, GPU.PINK)
			_warning.hide()
			cooldown = 2.0
			state = State.CHASE
		return
	if distance <= reach and cooldown <= 0:
		state = State.ATTACK
		elapsed = 0.0
		_warning.show()
		return
	state = State.CHASE
	_repath -= delta
	velocity = _path(goal) * speed if gap.length() > (0.5 if district else 2.3) else Vector3.ZERO
	move_and_slide()


func _on_hit(_hit: Hit, _rear: bool) -> void:
	GPU.pulse(self, 0.7, GPU.CYAN)


func _reboot() -> void:
	state = State.REBOOTING
	_warning.hide()
	prism.hide()
	GPU.pulse(self, 2.4, GPU.CYAN)
	GPU.reboot(self)
