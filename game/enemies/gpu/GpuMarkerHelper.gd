extends Node

const Actor := preload("res://game/enemies/EnemyBase.gd")
const Parts := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
const FX := preload("res://game/vfx/CombatVFX.gd")
const CYAN := Color("00e5ff")
const PINK := Color("ff249e")
const VIOLET := Color("7c5cff")
const HOLD := 6.5
const PILLAR_RADIUS := 2.15
var _index := {"arc_pillar": [], "district": []}
var hud: CanvasLayer


func _ready() -> void:
	var scene := get_tree().current_scene
	if scene:
		for node in scene.find_children("*", "", true, false):
			_track(node)
	for kind: String in _index:
		for node in get_tree().get_nodes_in_group(kind):
			_track(node)
	get_tree().node_added.connect(_track)
	get_tree().node_removed.connect(_forget)


func _track(node: Node) -> void:
	if node is CanvasLayer and node.has_method("show_meter") and node.has_method("toast"):
		hud = node
	if node is Node3D:
		for kind: String in _index:
			if node.is_in_group(kind) or String(node.name).begins_with(kind + "_"):
				if node not in _index[kind]:
					_index[kind].append(node)


func _forget(node: Node) -> void:
	if node == hud:
		hud = null
	if node is Node3D:
		for kind: String in _index:
			_index[kind].erase(node)


func _markers(kind: String) -> Array[Node3D]:
	var nodes: Array[Node3D] = []
	for marker in _index.get(kind, []):
		if is_instance_valid(marker) and marker.is_inside_tree() and not marker.is_queued_for_deletion():
			nodes.append(marker)
	return nodes


func get_arc_pillars() -> Array[Node3D]:
	return _markers("arc_pillar")


func get_districts() -> Array[Node3D]:
	return _markers("district")


func get_nearest_marker(pos: Vector3, kind: String) -> Node3D:
	var nearest: Node3D = null
	var best := INF
	for marker in _markers(kind):
		var distance := pos.distance_squared_to(marker.global_position)
		if distance < best:
			best = distance
			nearest = marker
	return nearest


static func inside(marker: Node3D, pos: Vector3) -> bool:
	var gap := marker.global_position - pos
	return absf(gap.y) < 3 and Vector2(gap.x, gap.z).length() <= float(marker.get_meta("radius", PILLAR_RADIUS))


# VB1 may use numeric marker indices or stable node names.
static func notify_marker(marker: Node3D, event: StringName, active: bool) -> void:
	var bus := marker.get_node_or_null("/root/GameEvents")
	if not bus or not bus.has_signal(event):
		return
	for info in bus.get_signal_list():
		if info.name != event:
			continue
		var args: Array = [event]
		for arg in info.args:
			match arg.type:
				TYPE_INT: args.append(String(marker.name).get_slice("_", String(marker.name).count("_")).to_int())
				TYPE_BOOL: args.append(active)
				TYPE_OBJECT: args.append(marker)
				TYPE_VECTOR3: args.append(marker.global_position)
				TYPE_FLOAT: args.append(HOLD if active else 0.0)
				_: args.append(String(marker.name))
		bus.callv("emit_signal", args)
		return


# Procedural enemies have no humanoid rig or animation player to reboot.
static func reboot(unit: Actor) -> void:
	unit.remove_from_group("enemies")
	unit.set_physics_process(false)
	unit.get_node("Hurtbox").set_deferred("monitorable", false)
	unit.get_node("Body").set_deferred("disabled", true)
	unit.get_node("Hitbox").close()
	unit.get_node("Tag").text = "REBOOTING"
	var tree := unit.get_tree()
	var fx := FX.get_for_scene(tree)
	if fx:
		fx.play_reboot_burst(unit.global_position, CYAN)
	var bus := unit.get_node_or_null("/root/GameEvents")
	if bus:
		bus.enemy_defeated.emit(str(unit.eid), unit.enemy_type)
	tree.create_timer(0.65, false).timeout.connect(unit.queue_free)


# Six edges on each half of a spinning, open bipyramid.
static func cage(parent: Node3D, radius: float, height: float, mat: Material) -> void:
	for i in 6:
		var a := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 6) * radius
		var b := Vector3.RIGHT.rotated(Vector3.UP, (i + 1) * TAU / 6) * radius
		for end: Vector3 in [b, Vector3.UP * height, Vector3.DOWN * height]:
			var beam := Parts.plate(parent, (a + end) * 0.5, Vector3(0.024, 0.024, a.distance_to(end)), mat)
			beam.quaternion = Quaternion(Vector3.BACK, (end - a).normalized())


static func pulse(origin: Node3D, radius: float, tint: Color) -> void:
	var fx := FX.get_for_scene(origin.get_tree())
	if fx:
		fx.play_wave(origin.global_position + Vector3.UP * 0.18, tint, radius, 0.38)
