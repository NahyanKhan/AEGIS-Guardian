extends Node3D

const Parts := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
const Powers := preload("res://game/autoload/PowerMode.gd")
const Unit := preload("res://game/enemies/EnemyBase.gd")
const FX := preload("res://game/vfx/CombatVFX.gd")
const BADGES := {"cpu": "[■ CPU WEAK]", "gpu": "[◆ GPU WEAK]", "npu": "[▲ NPU WEAK]"}

var socket: Node3D
var anchor: Node3D
var beam: MeshInstance3D
var _bridge: MeshInstance3D
var _drop: MeshInstance3D
var cable_id: String
var fallback: Vector3
var severed := false
var _slot: int
var _retry := 0.0


static func powers(tree: SceneTree) -> Powers:
	var service := tree.root.get_node_or_null("PowerMode") as Powers
	if service:
		return service
	var pilot := tree.get_first_node_in_group("player")
	return pilot.get("powers") as Powers if pilot and "powers" in pilot else null


static func notify(tree: SceneTree, message: String) -> void:
	if tree.current_scene:
		var hud := tree.current_scene.find_child("CombatHUD", true, false)
		if hud and hud.has_method("toast"):
			hud.call("toast", message, 2.3)


static func span(part: MeshInstance3D, start: Vector3, end: Vector3, width: float) -> void:
	var offset := end - start
	part.visible = offset.length_squared() > 0.0001
	if part.visible:
		var axis := Basis(Quaternion(Vector3.UP, offset.normalized()))
		part.global_transform = Transform3D(axis.scaled_local(Vector3(width, offset.length(), width)), start + offset * 0.5)


# Only world geometry occludes attacks. Characters and their areas do not.
static func clear_path(unit: Node3D, start: Vector3, end: Vector3) -> bool:
	if start.is_equal_approx(end):
		return true
	var query := PhysicsRayQueryParameters3D.create(start, end, 1)
	query.hit_from_inside = true
	return unit.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


static func sees(unit: Node3D, point: Vector3) -> bool:
	return clear_path(unit, unit.global_position + Vector3.UP, point + Vector3.UP)


# Keep the shared Hitbox's deduplication and hit data, but check cover at contact.
static func guard_contacts(unit: Unit) -> void:
	var box := unit.hitbox
	box.area_entered.disconnect(box._on_area_entered)
	box.area_entered.connect(_contact.bind(unit))


static func _contact(area: Area3D, unit: Unit) -> void:
	if not area is Unit.Receiver or area.team == unit.hitbox.team:
		return
	var center := area.global_position + Vector3.UP
	if clear_path(unit, unit.global_position + Vector3.UP, center) and clear_path(
			unit, unit.hitbox.global_position + Vector3.UP, center):
		unit.hitbox._on_area_entered(area)


func attach(unit: Unit, slot: int, shell: Color, neon: Color) -> void:
	if unit.enemy_def:
		shell = unit.enemy_def.primary_color
		neon = unit.enemy_def.accent_color
	guard_contacts(unit)
	# Match the armoured torso all the way to the deck, including during a dodge.
	var hull := CylinderShape3D.new()
	hull.height = unit.size_factor * 1.8
	hull.radius = 0.68 if slot == 1 else 0.86
	unit.get_node("Body").shape = hull
	_slot = slot
	cable_id = str(unit.get_meta("params", {}).get("cable_id", "cable_anchor_%d" % slot))
	fallback = unit.global_position + Vector3.UP * 8.0
	unit.add_child(self)
	add_to_group("cloud_cables")
	var metal := Parts.material(shell, false)
	var light := Parts.material(neon)
	var edge := Parts.material(shell.lightened(0.18), false)
	var trim := Parts.material(neon.darkened(0.24), false)
	for mesh: MeshInstance3D in unit.animator.get_parent().find_children("*", "MeshInstance3D", true, false):
		for i in mesh.mesh.get_surface_count():
			var old := mesh.get_active_material(i) as StandardMaterial3D
			var surface := mesh.mesh.surface_get_material(i)
			var finish := edge if surface and surface.resource_name == "LightGrey" else metal
			mesh.set_surface_override_material(i, light if old and old.emission_enabled else finish)

	# Mount in the animated skeleton's rest axes, with all dimensions in metres.
	var suit := Parts.Plating.new(unit)
	var chest := suit.socket("Chest")
	socket = Node3D.new()
	socket.name = "CableSocket"
	chest.add_child(socket)
	socket.position = Vector3(0, 0.1, 0.29 * unit.size_factor)
	suit.fit(socket, Vector3(0,0,-0.08), Vector3(0.42,0.46,0.28), metal, 0, "hex")
	suit.fit(socket, Vector3.ZERO, Vector3(0.25,0.25,0.17), light, 45)
	for side in [-1, 1]:
		var shoulder := suit.socket("UpperArm", side)
		var arm := suit.socket("LowerArm", side)
		if slot == 1:
			suit.fit(shoulder, Vector3(side*0.12,0.06,0), Vector3(0.41,0.26,0.46), trim, 28*side, "blade")
			suit.fit(arm, Vector3(side*0.1,-0.14,0), Vector3(0.14,0.52,0.26), trim, 0, "blade")
			suit.fit(arm, Vector3(side*0.15,-0.14,-0.1), Vector3(0.07,0.46,0.09), light, 0, "blade")
			suit.fit(chest, Vector3(side*0.13,0,-0.26), Vector3(0.31,0.06,0.1), light, 32*side)
		else:
			suit.fit(shoulder, Vector3(side*0.16,0,0), Vector3(0.55,0.44,0.62), trim, 0, "hex")
			suit.fit(arm, Vector3(side*0.1,-0.15,0), Vector3(0.48,0.54,0.54), metal, 0, "hex")
			for i in 3:
				suit.fit(arm, Vector3(side*0.1,-0.04-i*0.11,0), Vector3(0.51,0.04,0.57), light, 0, "hex")
	beam = Parts.plate(self, Vector3.ZERO, Vector3.ONE, light)
	_bridge = Parts.plate(self, Vector3.ZERO, Vector3.ONE, light)
	_drop = Parts.plate(self, Vector3.ZERO, Vector3.ONE, light)
	for segment in [beam, _bridge, _drop]:
		segment.top_level = true
		segment.hide()
	anchor = _resolve()
	get_tree().call_group("cloud_cores", "refresh_shield")


func _resolve() -> Node3D:
	var candidates := get_tree().get_nodes_in_group("cable_anchor")
	for marker in candidates:
		if marker is Node3D and str(marker.name) == cable_id and not marker.is_queued_for_deletion():
			return marker
	var scene := get_tree().current_scene
	if scene:
		for node in scene.find_children("cable_anchor_*", "Node3D", true, false):
			if node not in candidates:
				candidates.append(node)
	var valid: Array[Node3D] = []
	for node in candidates:
		if node is Node3D and not node.is_queued_for_deletion():
			if str(node.name) == cable_id:
				return node
			valid.append(node)
	return valid[(_slot - 1) % valid.size()] if not valid.is_empty() else null


func _physics_process(delta: float) -> void:
	if severed or not is_instance_valid(socket):
		return
	_retry -= delta
	if _retry <= 0.0 and (not is_instance_valid(anchor) or not anchor.is_inside_tree() or str(anchor.name) != cable_id):
		anchor = _resolve()
		_retry = 0.5
	var linked := is_instance_valid(anchor) and anchor.is_inside_tree()
	var start := socket.global_position
	var end := anchor.global_position if linked else fallback
	# Lift the feed above the port before crossing the playfield. Recheck all
	# spans so even taller structures and indoor ceilings cannot cut the wire.
	var high := maxf(start.y + 1.5, end.y + 0.6)
	var exit := end + Vector3.UP * 0.04
	for lift in [0.0, 3.0, 8.0]:
		var a := Vector3(start.x, high + float(lift), start.z)
		var b := Vector3(end.x, a.y, end.z)
		if clear_path(self, start, a) and clear_path(self, a, b) and clear_path(self, b, exit):
			span(beam, start, a, 0.046)
			span(_bridge, a, b, 0.046)
			span(_drop, b, exit, 0.046)
			return
	_bridge.hide()
	_drop.hide()
	if clear_path(self, start, exit):
		span(beam, start, exit, 0.046)
	else:
		beam.hide()


func damage_factor(mode: String) -> float:
	var power := powers(get_tree())
	return 1.6 if power and power.is_mode_active(mode) else 0.85


func sever_cable(title: String) -> void:
	if severed:
		return
	severed = true
	set_physics_process(false)
	remove_from_group("cloud_cables")
	for segment in [beam, _bridge, _drop]:
		segment.hide()
		segment.queue_free()
	var fx := FX.get_for_scene(get_tree())
	if fx:
		fx.play_hit_spark(socket.global_position, false, false)
		fx.play_wave(socket.global_position, Color("00c7fd"), 1.4, 0.35)
	notify(get_tree(), title + " CABLE SEVERED — REBOOTING FREE!")
	get_tree().call_group("cloud_cores", "refresh_shield")
	var bus := get_node_or_null("/root/GameEvents")
	if not bus:
		bus = get_tree().get_first_node_in_group("arena_event_bus")
	if bus and bus.has_signal("cable_cut"):
		var value: Variant = cable_id
		for entry in bus.get_signal_list():
			if entry.name == &"cable_cut" and entry.args.size() == 1 and entry.args[0].type == TYPE_INT:
				value = cable_id.to_int() if cable_id.is_valid_int() else _slot
		bus.emit_signal("cable_cut", value)
