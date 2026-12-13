extends "res://game/enemies/BossBase.gd"

var _pulse_next := false
var _defend := false
const BARRAGE := "Overmind Prism Barrage"
const NOVA := "Singularity Nova"
var _nova_next := false
@onready var _dome := MeshInstance3D.new()
@onready var _inner := MeshInstance3D.new()
var _bolts: Array[Strike] = []


func _ready() -> void:
	super()
	var dome := SphereMesh.new()
	dome.is_hemisphere = true
	dome.radius = 1.0
	dome.height = 1.0
	dome.radial_segments = 32
	dome.rings = 8
	_dome.mesh = dome
	_dome.material_override = Armor.glass(accent,0.13)
	_dome.material_override.cull_mode = BaseMaterial3D.CULL_DISABLED
	_inner.mesh = _ring.mesh
	_inner.material_override = _ring.material_override
	_inner.position.y = 0.07
	for part: MeshInstance3D in [_dome,_inner]:
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		part.visible = false
		add_child(part)


func _signature(dist: float) -> void:
	if phase >= 2 and _nova_next and dist <= 5.5:
		_windup(NOVA, 28.0, 0.85, true, 5.5)
		_nova_next = false
	else:
		_windup(BARRAGE, 16.0, 0.55, false)
		_nova_next = true
		armor.flare(strike_delay)


func _update_visuals() -> void:
	super()
	var charging := move_name == BARRAGE and not striking
	for socket in armor.sockets:
		socket.visible = charging
		if charging:
			socket.scale = Vector3.ONE * (0.18 + elapsed / strike_delay * 0.85)
	armor.boost = move_name == NOVA and not striking
	_dome.visible = armor.boost
	_inner.visible = armor.boost
	if armor.boost:
		_dome.scale = _ring.scale
		_inner.scale = Vector3.ONE * _radius


func _advance_attack() -> void:
	if move_name == BARRAGE:
		if not striking and elapsed + 0.000001 >= strike_delay:
			striking = true
			animator.play_combo(1)
			for i in [-1,0,1]:
				_fire(i)
		elif elapsed > strike_delay + 0.2:
			_finish_attack()
		return
	if move_name == NOVA and not striking and elapsed + 0.000001 >= strike_delay:
		Armor.wave(self,global_position+Vector3.UP*0.15,accent,5.5,0.34,true)
	super()


func _fire(index: int) -> void:
	var start := global_position + Vector3.UP*1.5
	if index != 0 and armor.sockets.size() == 2:
		start = armor.sockets[0 if index < 0 else 1].global_position
	var sphere := SphereShape3D.new()
	sphere.radius = 0.27
	var bolt := _special_area(sphere,Vector3.ZERO)
	bolt.global_position = start
	var plasma := MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radial_segments = 12
	ball.rings = 6
	plasma.mesh = ball
	plasma.scale = Vector3.ONE*0.51
	plasma.material_override = _ring.material_override
	plasma.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bolt.add_child(plasma)
	bolt.contact.connect(_impact.bind(bolt))
	bolt.open(false,16.0,4.0)
	_bolts.append(bolt)
	bolt.tree_exiting.connect(_bolts.erase.bind(bolt), CONNECT_ONE_SHOT)
	# The imported rig faces +Z and is turned around by EnemyBase. Fan
	# outward from each actual muzzle instead of crossing at the player.
	var side := signf((start - global_position).dot(global_basis.x)) if index != 0 else 0.0
	var forward := (-global_basis.z).rotated(Vector3.UP, -side*0.23)
	var distance := maxf(2.0, global_position.distance_to(player.global_position))
	forward.y = (global_position.y+1.0-start.y)/distance
	var end := start + forward.normalized()*54.0
	var flight := bolt.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	flight.tween_method(_travel.bind(bolt), start, end, 3.0)
	flight.tween_callback(bolt.queue_free)


func _travel(point: Vector3, bolt: Strike) -> void:
	var ray := PhysicsRayQueryParameters3D.create(bolt.global_position,point,1)
	if get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
		bolt.global_position = point
	else:
		bolt.close()
		bolt.queue_free()


func _impact(_hit: Hit, bolt: Strike) -> void:
	bolt.close()
	bolt.queue_free()


func _reboot() -> void:
	for bolt in _bolts:
		if is_instance_valid(bolt):
			bolt.close()
			bolt.queue_free()
	super()
	_update_visuals()
	tag.text = "REBOOTING"


func apply_ai_intent(request: String, probs: Array = []) -> void:
	var previous := pending
	super(request, probs)
	if pending != previous and phase == 1:
		reaction = 0.32


func _phase_ready() -> void:
	_nova_next = true
	special_wait = minf(special_wait, 2.5)
	_pulse_next = phase == 2
	reach = 8.0 if phase == 3 else 2.3
	if phase != 3:
		return
	if not is_instance_valid(factory):
		factory = get_node_or_null("/root/EnemyFactory")
	if not is_instance_valid(factory):
		return
	# The factory owns the roster and cap. Do not preload it here (cycle).
	var parent := get_parent() as Node3D
	for side in [-1.0, 1.0]:
		if factory.active_count() >= factory.MAX_ACTIVE_ENEMIES:
			break
		var point := global_position + global_basis.x * float(side) * 2.6
		var map := agent.get_navigation_map()
		if map.is_valid() and NavigationServer3D.map_get_iteration_id(map) > 0 and not NavigationServer3D.map_get_regions(map).is_empty():
			point = NavigationServer3D.map_get_closest_point(map, point)
		var drone: CharacterBody3D = factory.spawn("drone", parent.to_local(point) if parent else point)
		if drone:
			drone.set("debug_tag", debug_tag)
			get_parent().add_child(drone)


func _attack(power: bool) -> void:
	if phase == 3:
		_dash(18.0)
	elif phase == 2 and _pulse_next:
		_pulse_next = false
		_windup("Overmind Pulse", 26.0, 0.70, true, 4.5)
	else:
		_pulse_next = true
		_windup("Tactical Strike", damage, windup, power)


func _finish_attack() -> void:
	match move_name:
		"Tactical Strike":
			_face(player.global_position - global_position)
			_windup("Tactical Finish", 20.0, 0.38, true)
			return
		"Dash-Strike":
			_windup("Overmind Pulse", 26.0, 0.70, true, 4.5)
			return
	super()
	if pending == "" and randf() < adaptivity:
		_defend = not _defend
		apply_ai_intent("block" if _defend else "dodge_back")


func _on_hit(hit: Hit, rear: bool) -> void:
	if hit.guard_broken:
		_enter(State.STAGGER, 0.75)
	elif hit.heavy and state != State.ATTACK:
		super(hit, rear)
	else:
		impulse *= 0.25
