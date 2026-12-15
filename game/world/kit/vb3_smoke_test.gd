extends SceneTree

const KIT := preload("res://game/world/kit/TileKit.gd")
const PIECES := ["Floor", "Wall", "LaneP", "LaneE", "Pillar", "Trace"]
const SIZES := [
	Vector3(4, 0.2, 4), Vector3(4, 3.2, 0.5), Vector3(4, 0.16, 4),
	Vector3(2, 0.14, 4), Vector3(2, 5, 2), Vector3(0.4, 0.02, 4),
]
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, description: String) -> void:
	if not condition:
		failed = true
		push_error("VB3: " + description)


func _piece(parent: Node, i: int) -> void:
	var key: String = PIECES[i]
	var scene := load("res://game/world/kit/Tile%s.tscn" % key) as PackedScene
	_check(scene != null, key + " scene")
	if not scene:
		return
	var tile := scene.instantiate()
	parent.add_child(tile)
	var surface := tile.get_node_or_null("Surface") as MeshInstance3D
	_check(surface != null and surface.mesh is BoxMesh, key + " mesh")
	if not surface or not surface.mesh is BoxMesh:
		return
	_check(surface.mesh.size.is_equal_approx(SIZES[i]), key + " dimensions")
	_check(is_equal_approx(surface.position.y, [-0.1, 1.6, -0.06, -0.05, 2.5, 0.03][i]), key + " height")
	var mat := surface.material_override as ShaderMaterial
	_check(mat != null and mat.shader == KIT.TOON and KIT.get_palette_id(mat) == 0, key + " toon shader")
	if mat:
		_check(mat.get_shader_parameter("pattern_mode") == [0,0,1,1,2,3][i], key + " pattern")
		_check(is_equal_approx(mat.get_shader_parameter("trace_scroll_speed"), [0.0,0.0,1.2,2.0,0.0,0.0][i]), key + " speed")
	if key == "Trace":
		_check(not tile is CollisionObject3D and tile.find_children("*", "CollisionObject3D").is_empty(), "Trace collision")
		return
	var body := tile as StaticBody3D
	var shape := tile.get_node_or_null("Collision") as CollisionShape3D
	_check(body != null and body.collision_layer == 1 and body.collision_mask == 1, key + " v2 bits")
	_check(shape != null and shape.shape is BoxShape3D and shape.shape.size.is_equal_approx(SIZES[i])
		and shape.position == surface.position, key + " collision alignment")


func _run() -> void:
	_check(KIT.snap_to_grid(Vector3(-3.9, 0.12, 6.3)) == Vector3(-4, 0, 8), "Default grid")
	_check(KIT.snap_to_grid(Vector3(-1.7, 0, 5.8), 2.0) == Vector3(-2, 0, 6), "Half grid")
	var group := Node3D.new()
	root.add_child(group)
	for i in PIECES.size():
		_piece(group, i)
	var sibling := load("res://game/world/kit/TileFloor.tscn") as PackedScene
	if sibling == null or failed:
		group.free()
		quit(1)
		return
	var control := sibling.instantiate()
	root.add_child(control)
	var meshes := group.find_children("*", "MeshInstance3D", true, false)
	_check(meshes.size() == 6, "Expected six surfaces")
	for palette in 6:
		KIT.apply_palette(group, palette)
		for mesh in meshes:
			_check(KIT.get_palette_id(mesh.material_override) == palette, "Palette %d" % palette)
	_check(KIT.get_palette_id(control.get_node("Surface").material_override) == 0, "Instance isolation")
	KIT.set_wireframe_mix(group, 0.75)
	KIT.set_pulse_intensity(group, 1.5)
	for mesh in meshes:
		var mat: ShaderMaterial = mesh.material_override
		_check(mat.get_shader_parameter("wireframe_mix") == 0.75, "Wireframe")
		_check(mat.get_shader_parameter("pulse_intensity") == 1.5, "Pulse")
	var combinations := {}
	var warmups := KIT.get_warmup_materials()
	for mat in warmups:
		if KIT.get_palette_id(mat) >= 0:
			combinations[Vector2i(KIT.get_palette_id(mat), mat.get_shader_parameter("pattern_mode"))] = true
	_check(combinations.size() == 24, "Warm-up coverage")
	var warm := load(KIT.WARMUP_SCENE) as PackedScene
	_check(warm != null, "Warm-up scene")
	if warm:
		var preview := warm.instantiate()
		root.add_child(preview)
		_check(preview.get_child_count() == warmups.size(), "Warm-up mesh count")
		preview.free()
	group.free()
	control.free()
	await process_frame
	await process_frame
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	print("Pieces=%d  Variants=%d  Orphans=%d" % [meshes.size(), combinations.size(), orphans])
	_check(orphans == 0, "Orphan nodes remain")
	print("VB3_SMOKE_TEST: FAIL" if failed else "VB3_SMOKE_TEST: PASS")
	quit(1 if failed else 0)
