extends "res://game/enemies/BossBase.gd"

const Lanes := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
@onready var lanes := Lanes.new()
var jams: Array[StaticBody3D] = []
var exposed_left := 0.0
var _core: StandardMaterial3D
var _hud: CanvasLayer
var _jam_wait := 0.0
var _summon_wait := 0.0
var _light_routed := false
var _crusher_cleared := false


func _ready() -> void:
	super()
	add_to_group("bottleneck_hosts")
	add_child(lanes)
	Palette.apply_faction(animator.get_parent(), "aegis")
	# Split gate shields travel with the forearms. The iris stays on the sternum.
	var shell := Lanes.Plating.new(self)
	_core = Lanes.material(Lanes.BLUE)
	var chest := shell.socket("Chest")
	var center := Vector3(0, 0.04, -0.52)
	shell.fit(chest, center, Vector3(1.28, 0.88, 0.42), shell.blue)
	shell.fit(chest, center + Vector3.FORWARD * 0.22, Vector3(0.84, 0.84, 0.16), shell.silver, 30, "hex")
	shell.fit(chest, center + Vector3.FORWARD * 0.31, Vector3(0.69, 0.69, 0.12), shell.seam, 30, "hex")
	shell.fit(chest, center + Vector3.FORWARD * 0.38, Vector3(0.52, 0.52, 0.1), _core, 30, "hex")
	shell.fit(chest, center + Vector3.FORWARD * 0.44, Vector3(0.14, 0.32, 0.06), shell.silver)
	var head := shell.socket("Head")
	shell.fit(head, Vector3(0, 0.26, -0.1), Vector3(0.82, 0.23, 0.71), shell.silver)
	shell.fit(head, Vector3(0, 0.092, -0.35), Vector3(0.73, 0.31, 0.28), shell.seam)
	shell.fit(head, Vector3(0, 0.105, -0.49), Vector3(0.56, 0.09, 0.04), _core)
	shell.fit(head, Vector3(0, 0.16, -0.51), Vector3(0.105, 0.2, 0.05), shell.blue)
	for side: int in [-1, 1]:
		var thigh := shell.socket("UpperLeg", side)
		shell.fit(thigh, Vector3(0, -0.32, -0.13), Vector3(0.43, 0.68, 0.52), shell.navy, side * -5)
		shell.fit(thigh, Vector3(0, -0.35, -0.38), Vector3(0.35, 0.34, 0.12), shell.blue)
		var shin := shell.socket("LowerLeg", side)
		shell.fit(shin, Vector3(0, -0.29, 0.07), Vector3(0.38, 0.67, 0.45), shell.navy)
		shell.fit(shin, Vector3(0, -0.21, -0.145), Vector3(0.35, 0.47, 0.19), shell.silver)
		shell.fit(shin, Vector3(0, -0.16, -0.245), Vector3(0.15, 0.24, 0.04), shell.blue)
		shell.fit(shin, Vector3(0, -0.17, -0.272), Vector3(0.065, 0.15, 0.028), _core)
		var boot := shell.socket("Foot", side)
		shell.fit(boot, Vector3(0, 0.105, -0.16), Vector3(0.44, 0.24, 0.7), shell.navy)
		shell.fit(boot, Vector3(0, 0.14, -0.38), Vector3(0.44, 0.19, 0.35), shell.blue)
		var arm := shell.socket("UpperArm", side)
		shell.fit(arm, Vector3(side * 0.16, 0.03, 0), Vector3(0.81, 0.72, 0.98), shell.silver, -side * 11)
		shell.fit(arm, Vector3(side * 0.18, 0.02, -0.47), Vector3(0.65, 0.4, 0.11), shell.blue, -side * 11)
		shell.fit(arm, Vector3(side * 0.18, 0.02, -0.53), Vector3(0.39, 0.065, 0.035), _core, -side * 11)
		var wrist := shell.socket("LowerArm", side)
		var pivot := Vector3(side * 0.2, -0.21, -0.41)
		shell.fit(wrist, pivot, Vector3(0.63, 1.27, 0.5), shell.navy, side * 12)
		shell.fit(wrist, pivot + Vector3.FORWARD * 0.25, Vector3(0.59, 1.13, 0.17), shell.blue, side * 12)
		shell.fit(wrist, pivot + Vector3.FORWARD * 0.34, Vector3(0.36, 0.95, 0.09), shell.seam, side * 12)
		shell.fit(wrist, pivot + Vector3.FORWARD * 0.4, Vector3(0.13, 0.73, 0.05), _core, side * 12)
		shell.fit(head, Vector3(side * 0.32, 0.27, 0.08), Vector3(0.19, 0.52, 0.29), shell.blue, -side * 12)
		shell.fit(head, Vector3(side * 0.32, 0.39, -0.075), Vector3(0.09, 0.14, 0.04), _core, -side * 12)
	tag.position.y = 3.52
	player = get_tree().get_first_node_in_group("player") as Node3D
	if get_tree().current_scene:
		for layer in get_tree().current_scene.find_children("*", "CanvasLayer", true, false):
			if layer.has_method("show_toast"):
				_hud = layer
				break
	if not has_meta("lineup"):
		_place_jams()


func _place_jams() -> void:
	var markers := lanes.get_all_markers("p") + lanes.get_all_markers("e")
	var focus := player.global_position if is_instance_valid(player) else global_position
	markers.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return a.global_position.distance_squared_to(focus) < b.global_position.distance_squared_to(focus))
	for i in (1 if phase == 1 else 4):
		var at := global_position + Vector3(5, 0, 5).rotated(Vector3.UP, PI * 0.5 * i)
		if i < markers.size():
			at = markers[i].global_position
		_build_jam(at)


func _build_jam(at: Vector3) -> void:
	var gate := StaticBody3D.new()
	gate.name = "LaneJam"
	gate.add_to_group("cpu_jams")
	gate.top_level = true
	gate.collision_layer = 1
	gate.collision_mask = 0
	add_child(gate)
	gate.global_position = at
	jams.append(gate)
	var target := Receiver.new()
	target.team = "enemy"
	gate.add_child(target)
	target.hit_received.connect(_break_jam.bind(gate))
	var shape := BoxShape3D.new()
	shape.size = Vector3(3.0, 1.45, 0.62)
	for parent: Node3D in [gate, target]:
		var collider := CollisionShape3D.new()
		collider.shape = shape
		collider.position.y = 0.73
		parent.add_child(collider)
	var bars := Lanes.material(Lanes.BLUE)
	var dark := Lanes.material(Lanes.STEEL, false)
	for side: int in [-1, 1]:
		Lanes.plate(gate, Vector3(side * 1.33, 0.8, 0), Vector3(0.36, 1.6, 0.57), dark)
	for i in 3:
		Lanes.plate(gate, Vector3(0, 0.3 + i * 0.48, 0), Vector3(3.0, 0.12, 0.17), bars)
	Lanes.caption(gate, Vector3.UP * 1.9, "X  JAM  /  STRIKE")


func _break_jam(_hit: Hit, gate: StaticBody3D) -> void:
	if gate not in jams or hp <= 0:
		return
	jams.erase(gate)
	gate.queue_free()
	_jam_wait = 4.0
	if phase == 2:
		var shock := Hit.new()
		shock.damage = 12.0
		_receive(shock)
		if phase == 2 and hp > 0:
			_enter(State.STAGGER, 0.85)


func _clear_jams() -> void:
	for gate in jams:
		gate.queue_free()
	jams.clear()


func _phase_ready() -> void:
	_clear_jams()
	if phase == 2:
		_place_jams()
	elif phase == 3:
		_summon()


func _summon() -> void:
	_summon_wait = 12.0
	if not is_instance_valid(factory):
		factory = get_node_or_null("/root/EnemyFactory")
	if not factory:
		return
	for kind: String in ["load_crusher", "thread_mite"]:
		if factory.active_count() >= factory.MAX_ACTIVE_ENEMIES:
			break
		var side := 1 if kind == "thread_mite" else -1
		var point := global_position + global_basis.x * side * 2.45
		var unit := factory.spawn(kind, get_parent().to_local(point)) as CharacterBody3D
		if unit:
			get_parent().add_child(unit)


func mite_cleared() -> void:
	if phase == 3 and exposed_left <= 0 and transition <= 0:
		_light_routed = true
		_check_routes()


func crusher_cleared() -> void:
	if phase == 3 and exposed_left <= 0 and transition <= 0:
		_crusher_cleared = true
		_check_routes()


func _check_routes() -> void:
	if not _light_routed:
		return
	var heavy_routed := _crusher_cleared
	for unit in get_tree().get_nodes_in_group("enemies"):
		if not unit.is_queued_for_deletion() and unit.has_method("in_performance_lane") and unit.in_performance_lane():
			heavy_routed = true
			break
	if heavy_routed:
		_expose()


func switch_lane() -> void:
	if hp <= 0 or transition > 0:
		return
	if phase == 3:
		if exposed_left <= 0:
			_expose()
	elif not jams.is_empty():
		_break_jam(Hit.new(), jams.front())


func _expose() -> void:
	if hp <= 0:
		return
	_light_routed = false
	_crusher_cleared = false
	exposed_left = float(enemy_def.extra_params.exposure_seconds) if enemy_def else 8.0
	if is_instance_valid(_hud):
		_hud.call("show_toast", "BOTTLENECK CORE EXPOSED!")


func _physics_process(delta: float) -> void:
	if hp <= 0:
		return
	if transition <= 0:
		if phase == 1 and jams.is_empty():
			_jam_wait -= delta
			if _jam_wait <= 0:
				_place_jams()
		elif phase == 3:
			_summon_wait -= delta
			exposed_left = maxf(0.0, exposed_left - delta)
			if exposed_left <= 0.000001:
				exposed_left = 0.0
				if _summon_wait <= 0:
					_summon()
				_check_routes()
	super(delta)


func _attack(_power: bool) -> void:
	_windup("Gate Slam", damage, windup, true, reach)


func _signature(dist: float) -> void:
	if dist > reach:
		_windup("Gate Rush", damage, windup, true, 0.0, minf(dist - 1.0, 8.0))
	else:
		_attack(true)


func _execute() -> void:
	# The gate and core replace ordinary blocking.
	if pending == "block":
		pending = "rush"
	super()


func _receive(hit: Hit) -> void:
	if phase == 2:
		hit.damage *= 1.0 - 0.1 * jams.size()
	elif phase == 3:
		var params := enemy_def.extra_params if enemy_def else {}
		hit.damage *= float(params.get("exposed", 2.0)) if exposed_left > 0 else float(params.get("shield", 0.25))
	super(hit)


func _update_visuals() -> void:
	super()
	var status := "JAMS %d" % jams.size()
	if phase == 3:
		status = "CORE EXPOSED  2x  %.1fs" % exposed_left if exposed_left > 0 else "SHIELD  /  P + E"
	_core.emission = Lanes.GOLD if exposed_left > 0 else Lanes.BLUE
	_core.albedo_color = _core.emission
	tag.text = "THE BOTTLENECK   %d HP\n%s" % [ceili(hp), status]


func _reboot() -> void:
	_clear_jams()
	remove_from_group("bottleneck_hosts")
	super()
