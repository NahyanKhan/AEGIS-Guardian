extends Node

# One small marker index per fighter. Never traverse the map in the physics loop.
const Unit := preload("res://game/enemies/EnemyBase.gd")
const BLUE := Color("00c7fd")
const ICE := Color("e5f6ff")
const GOLD := Color("ffb638")
const STEEL := Color("294465")
const KINDS := ["p", "e", "switch"]
var _markers := {"p": [], "e": [], "switch": []}
var _destination := ""
var _route_left := 0.0
var _holding := false


func _ready() -> void:
	var tree := get_tree()
	var scene := tree.current_scene
	if scene:
		for node in scene.find_children("*", "Node3D", true, false):
			_index(node)
	for kind: String in KINDS:
		for node in tree.get_nodes_in_group("lane_" + kind):
			_index(node)
	tree.node_added.connect(_index)
	tree.node_removed.connect(_forget)
	var bus := get_node_or_null("/root/GameEvents")
	if bus and bus.has_signal("lane_switched"):
		var count := switch_args(bus).size()
		var callback := _switch if count == 0 else _switch.unbind(count)
		bus.connect("lane_switched", callback)


static func switch_args(bus: Node) -> Array:
	for info in bus.get_signal_list():
		if info.name == &"lane_switched":
			return info.args
	return []


func _switch() -> void:
	if get_parent().has_method("switch_lane"):
		get_parent().call("switch_lane")


func _forget(node: Node) -> void:
	if node is Node3D:
		for kind: String in KINDS:
			_markers[kind].erase(node)


func _index(node: Node) -> void:
	if not node is Node3D:
		return
	for kind: String in KINDS:
		var group := "lane_" + kind
		if node.is_in_group(group) or String(node.name).begins_with(group + "_"):
			if node not in _markers[kind]:
				_markers[kind].append(node)


func get_all_markers(kind: String) -> Array[Node3D]:
	var result: Array[Node3D] = []
	for marker in _markers.get(kind.trim_prefix("lane_"), []):
		if is_instance_valid(marker) and marker.is_inside_tree() and not marker.is_queued_for_deletion():
			result.append(marker)
	return result


func get_nearest_marker(world_pos: Vector3, kind: String) -> Node3D:
	var nearest: Node3D = null
	var best := INF
	for marker in get_all_markers(kind):
		var d := world_pos.distance_squared_to(marker.global_position)
		if d < best:
			best = d
			nearest = marker
	return nearest


func get_lane_type_at(world_pos: Vector3, lane_half_width: float = 3.2) -> String:
	var best := INF
	var lane := ""
	for kind: String in ["p", "e"]:
		for marker in get_all_markers(kind):
			var local_pos := marker.to_local(world_pos)
			var depth := float(marker.get_meta("half_length", 0.0))
			var width := minf(lane_half_width, float(marker.get_meta("half_width", lane_half_width)))
			var distance := Vector2(local_pos.x, local_pos.z).length()
			if depth > 0.0:
				if absf(local_pos.z) > depth:
					continue
				distance = absf(local_pos.x)
			if distance <= width and distance < best:
				best = distance
				lane = kind
	return lane


func redirect(kind: String) -> void:
	_destination = kind
	_route_left = 8.0
	_holding = false


func steer(unit: Unit, delta: float) -> bool:
	if _route_left <= 0.0:
		return false
	_route_left -= delta
	var goal := get_nearest_marker(unit.global_position, _destination)
	if not goal:
		_route_left = 0.0
		return false
	var point := goal.global_position
	# Aim for the closest point on a strip, not a distant midpoint.
	if goal.has_meta("half_length"):
		var depth := maxf(0.0, float(goal.get_meta("half_length")) - 0.5)
		point = goal.to_global(Vector3(0, 0, clampf(goal.to_local(unit.global_position).z, -depth, depth)))
	# Stay inside the strip long enough to punish the overload, even when
	# the lighter task has farther to travel. A nearby player can still be hit.
	var gap := point - unit.global_position
	gap.y = 0
	if gap.length_squared() < 0.45 and get_lane_type_at(unit.global_position) == _destination:
		if not _holding:
			_holding = true
			_route_left = 3.5
		var toward := unit.player.global_position - unit.global_position
		unit._face(toward)
		if toward.length() <= unit.reach and unit.cooldown <= 0.0:
			unit._attack(true)
		return true
	unit._face(gap)
	unit.heading = unit._path(point) * unit.speed
	return true


# CPU armor is authored in metres relative to the bind pose, with -Z forward.
# Each socket follows the animated joint, including stagger and reboot poses.
class Plating:
	const Palette := preload("res://game/characters/FactionMaterials.gd")
	static var _forms := {}
	var rig: Skeleton3D
	var unit: Unit
	var navy := Palette._material("182c4c", false)
	var blue := Palette._material("286ac2", false)
	var silver := Palette._material("d1e5f3", false)
	var seam := Palette._material("071328", false)
	var cyan := Palette._material("00c7fd", true)
	var amber := Palette._material("ff992d", true)


	func _init(body: Unit) -> void:
		unit = body
		rig = body.animator.get_parent().find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


	func socket(bone: String, side := 0) -> Node3D:
		if side != 0:
			bone += ".L" if side < 0 else ".R"
		var index := rig.find_bone(bone)
		if index < 0:
			return null
		var joint := BoneAttachment3D.new()
		joint.name = "Shell_" + bone.replace(".", "_")
		rig.add_child(joint)
		joint.bone_idx = index
		var mount := Node3D.new()
		joint.add_child(mount)
		var rest := rig.get_bone_global_rest(index)
		mount.basis = (rig.global_basis * rest.basis).inverse() * unit.global_basis
		return mount


	# A single reusable clipped profile per part style. The inset front
	# creates a bevel that catches the arena light as the limb rotates.
	static func _profile(shape: String) -> Mesh:
		if _forms.has(shape):
			return _forms[shape]
		var outline := PackedVector2Array([
			Vector2(-0.33, -0.5), Vector2(0.33, -0.5), Vector2(0.5, -0.33),
			Vector2(0.5, 0.33), Vector2(0.33, 0.5), Vector2(-0.33, 0.5),
			Vector2(-0.5, 0.33), Vector2(-0.5, -0.33)])
		if shape == "blade":
			outline = PackedVector2Array([Vector2(-0.5,-0.5), Vector2(0.5,-0.5),
				Vector2(0.36,0.12), Vector2(0,0.5), Vector2(-0.36,0.12)])
		elif shape == "hex":
			outline.clear()
			for i in 6:
				outline.append(Vector2.from_angle(TAU * i / 6.0) * 0.5)
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		surface.set_smooth_group(-1)
		for i in outline.size():
			var a := Vector3(outline[i].x, outline[i].y, 0)
			var b := Vector3(outline[(i + 1) % outline.size()].x, outline[(i + 1) % outline.size()].y, 0)
			var front := Vector3.FORWARD * 0.5
			var rear := -front
			var fa := a * 0.82 + front
			var fb := b * 0.82 + front
			var ma := a + front * 0.52
			var mb := b + front * 0.52
			var ra := a + rear
			var rb := b + rear
			for vertex: Vector3 in [front, fa, fb, fa, ma, mb, fa, mb, fb,
					ma, ra, rb, ma, rb, mb, rear, rb, ra]:
				surface.add_vertex(vertex)
		surface.generate_normals()
		surface.index()
		_forms[shape] = surface.commit()
		return _forms[shape]


	func fit(parent: Node3D, at: Vector3, size: Vector3, finish: Material, roll := 0.0, shape := "panel") -> void:
		if not parent:
			return
		var part := MeshInstance3D.new()
		part.mesh = _profile(shape)
		part.material_override = finish
		part.set_meta("armor", true)
		part.position = at
		part.rotation_degrees.z = roll
		part.scale = size
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(part)


static func material(tint: Color, glow := true) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	if glow:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.emission_enabled = true
		mat.emission = tint
		mat.emission_energy_multiplier = 1.35
	else:
		mat.metallic = 0.45
	return mat


static func plate(root: Node3D, at: Vector3, size: Vector3, mat: Material, roll := 0.0) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = BoxMesh.new()
	part.material_override = mat
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.position = at
	part.scale = size
	part.rotation_degrees.z = roll
	root.add_child(part)
	return part


static func ring(root: Node3D, radius: float, tint: Color) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.outer_radius = radius
	torus.inner_radius = radius - 0.09
	torus.rings = 36
	torus.ring_segments = 4
	part.mesh = torus
	part.material_override = material(tint)
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(part)
	part.position.y = 0.06
	return part


static func caption(root: Node3D, at: Vector3, value: String) -> Label3D:
	var label := Label3D.new()
	label.text = value
	label.position = at
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.005
	label.font_size = 32
	label.outline_size = 8
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(label)
	return label
