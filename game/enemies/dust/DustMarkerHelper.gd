extends Node

const CYAN := Color("71efff")
const GOLD := Color("ffb54b")
const SAND := Color("bd9771")
const FLAG := &"dust_cleared"
var _named: Array[Node3D] = []


func _ready() -> void:
	var scene := get_tree().current_scene
	if not scene:
		scene = get_tree().root
	if scene:
		for node in scene.find_children("dust_pile_*", "Node3D", true, false):
			_track(node)
	get_tree().node_added.connect(_track)
	get_tree().node_removed.connect(_forget)


func _track(node: Node) -> void:
	if node is Node3D and node.name.begins_with("dust_pile_") and not _named.has(node):
		_named.append(node)


func _forget(node: Node) -> void:
	if node is Node3D:
		_named.erase(node)


func get_dust_piles() -> Array[Node3D]:
	var result: Array[Node3D] = []
	for node in _named + get_tree().get_nodes_in_group("dust_pile"):
		if is_instance_valid(node) and node is Node3D and node.is_inside_tree() and not node.is_queued_for_deletion() and not result.has(node):
			result.append(node)
	return result


static func active(pile: Node3D) -> bool:
	if pile.has_method("is_dust_active"):
		return pile.call("is_dust_active")
	return not pile.get_meta(FLAG, false)


func get_active_dust_piles() -> Array[Node3D]:
	var result: Array[Node3D] = []
	for pile in get_dust_piles():
		if active(pile):
			result.append(pile)
	return result


func get_nearest_active_pile(pos: Vector3) -> Node3D:
	var nearest: Node3D
	for pile in get_active_dust_piles():
		if not nearest or pos.distance_squared_to(pile.global_position) < pos.distance_squared_to(nearest.global_position):
			nearest = pile
	return nearest


func get_clog_ratio() -> float:
	var piles := get_dust_piles()
	var count := 0
	for pile in piles:
		if active(pile):
			count += 1
	return float(count) / max(1, piles.size())


func clear_pile(pile: Node3D, by_player := true) -> void:
	if not active(pile):
		return
	var id := str(pile.name)
	var at := pile.global_position
	pile.set_meta(FLAG, true)
	if pile.has_method("clear_dust"):
		pile.call("clear_dust")
	else:
		pile.hide()
	if not by_player:
		return
	var bus := get_node_or_null("/root/GameEvents")
	if not bus or not bus.has_signal("dust_cleared"):
		bus = get_tree().get_first_node_in_group("arena_event_bus")
	if not bus or not bus.has_signal("dust_cleared"):
		return
	# Accept a no-argument signal or typed marker ID, node and position payloads.
	for info in bus.get_signal_list():
		if info.name != &"dust_cleared":
			continue
		var args: Array = [&"dust_cleared"]
		for arg in info.args:
			match arg.type:
				TYPE_VECTOR3: args.append(at)
				TYPE_OBJECT: args.append(pile if is_instance_valid(pile) else null)
				TYPE_INT: args.append(id.get_slice("_", 2).to_int())
				TYPE_STRING_NAME: args.append(StringName(id))
				_: args.append(id)
		bus.callv("emit_signal", args)
		return


func regrow_one() -> void:
	for pile in get_dust_piles():
		if active(pile):
			continue
		pile.set_meta(FLAG, false)
		if pile.has_method("regrow_dust"):
			pile.call("regrow_dust")
		else:
			pile.show()
		return


static func input_label() -> String:
	if InputMap.has_action("air_blast"):
		var bindings := InputMap.action_get_events("air_blast")
		return bindings[0].as_text() if not bindings.is_empty() else "Air Blast"
	return "Ctrl"


static func hud(tree: SceneTree) -> Node:
	if tree.current_scene:
		for layer in tree.current_scene.find_children("*", "CanvasLayer", true, false):
			if layer.has_method("show_meter") and layer.has_method("toast"):
				return layer
	return null


static func finish(tint: Color, glow := false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.roughness = 0.94
	mat.emission_enabled = glow
	mat.emission = tint
	return mat


static func tuft(parent: Node3D, at: Vector3, size: Vector3, mat: Material, tilt := 0.0) -> MeshInstance3D:
	var lump := SphereMesh.new()
	lump.radial_segments = 7
	lump.rings = 3
	var part := MeshInstance3D.new()
	part.mesh = lump
	part.material_override = mat
	part.position = at
	part.scale = size
	part.rotation.z = tilt
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)
	return part


static func wind(parent: Node3D, origin: Vector3, direction: Vector3, radius: float, angle: float) -> void:
	# Curved ribbons follow the same horizontal sector as the gameplay query.
	var ribbons := ImmediateMesh.new()
	var mat := finish(CYAN, true)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	for i in 4:
		ribbons.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for j in 25:
			var turn := lerpf(-angle, angle, j / 24.0)
			var axis := Vector3(sin(turn), 0, -cos(turn))
			var edge := axis * radius * (1.0 - i * 0.18) + Vector3.UP * (0.35 + i * 0.29)
			ribbons.surface_set_color(Color(1, 1, 1, sin(PI * j / 24.0)))
			ribbons.surface_add_vertex(edge)
			ribbons.surface_add_vertex(edge + Vector3.UP * 0.16 - axis * 0.21)
		ribbons.surface_end()
	var burst := MeshInstance3D.new()
	burst.mesh = ribbons
	burst.material_override = mat
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(burst)
	burst.top_level = true
	burst.global_transform = Transform3D(Basis.looking_at(direction), origin)
	burst.scale = Vector3.ONE * 0.08
	var tween := burst.create_tween().set_parallel()
	tween.tween_property(burst, "scale", Vector3.ONE, 0.26).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.28).set_delay(0.14)
	tween.chain().tween_callback(burst.queue_free)
