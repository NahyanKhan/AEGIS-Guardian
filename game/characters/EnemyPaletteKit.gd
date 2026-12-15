class_name EnemyPaletteKit
extends Node

const Definition := preload("res://game/enemies/EnemyDef.gd")
# Each row is shell, luminous accent, secondary trim. The two linked
# villains use a two - tone finish, with their own shell repeated as trim.
const PALETTES := {
	"dust": [Color("8c8984"), Color("5eead4"), Color("c4a47c")],
	"startup": [Color("14b8a6"), Color("a3e635"), Color("f59e0b")],
	"battery": [Color("2e1f47"), Color("facc15"), Color("e11d48")],
	"ghost": [Color("f4f7fa"), Color("7df9ff"), Color("a8b5c4")],
	"cpu": [Color("e8f4ff"), Color("00c7fd"), Color("1b2a3a")],
	"gpu": [Color("2a2e38"), Color("00e5ff"), Color("e040fb")],
	"npu": [Color("1a1026"), Color("ff2a6d"), Color("9d4edd")],
	"blaze": [Color("4a4e54"), Color("ff6b1a"), Color("4a4e54")],
	"venom": [Color("141816"), Color("2ecc40"), Color("141816")],
	"cloud": [Color("12131a"), Color("d92662"), Color("7b2cbf")],
	"thermal": [Color("26282e"), Color("ff5500"), Color("ffb703")]
}

static var _materials := {}
static var _meshes := {}
var _shell: StandardMaterial3D
var _lit: StandardMaterial3D
var _trim: StandardMaterial3D
var _level: String
var _skeleton: Skeleton3D
var _mounts := {}
var _unit: Node3D
var _live: Array[Material] = []


static func _finish(color: Color, luminous := false) -> StandardMaterial3D:
	var key := color.to_html(false) + ("+" if luminous else "-")
	if not _materials.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.emission_enabled = luminous
		mat.emission = color
		mat.emission_energy_multiplier = 1.35
		mat.metallic = 0.08 if luminous else 0.28
		mat.roughness = 0.55
		_materials[key] = mat
	return _materials[key]


static func get_cached_materials() -> Array[Material]:
	for level: String in PALETTES:
		var colors: Array = PALETTES[level]
		_finish(colors[0])
		_finish(colors[1], true)
		_finish(colors[2], level in ["gpu", "npu", "cloud", "thermal", "startup"])
	_voxel_material()
	var result: Array[Material] = []
	result.assign(_materials.values())
	return result


static func _voxel_material() -> StandardMaterial3D:
	if not _materials.has("voxels"):
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_materials.voxels = mat
	return _materials.voxels


static func _shape(kind: String) -> Mesh:
	if not _meshes.has(kind):
		match kind:
			"fin": _meshes[kind] = PrismMesh.new()
			"hex":
				var drum := CylinderMesh.new()
				drum.radial_segments = 6
				drum.rings = 0
				drum.height = 1.0
				_meshes[kind] = drum
			"ring":
				var hoop := TorusMesh.new()
				hoop.rings = 9
				hoop.ring_segments = 4
				hoop.outer_radius = 0.5
				hoop.inner_radius = 0.425
				_meshes[kind] = hoop
			"voxel":
				var pixel := BoxMesh.new()
				pixel.size = Vector3(0.16, 0.235, 0.16)
				pixel.material = _voxel_material()
				_meshes[kind] = pixel
			_: _meshes[kind] = BoxMesh.new()
	return _meshes[kind]


static func voxel_mesh() -> Mesh:
	return _shape("voxel")


func build(unit: Node3D, def: Definition) -> void:
	_unit = unit
	_level = def.visual_tags[0]
	var tier_two := _level in ["dust", "startup", "battery", "ghost"]
	_shell = _finish(PALETTES[_level][0] if tier_two else def.primary_color)
	_lit = _finish(PALETTES[_level][1] if tier_two else def.accent_color, true)
	if "_heads" in unit:
		_live.append_array(unit.get("_heads"))
	_trim = _finish(PALETTES[_level][2], _level in ["gpu", "npu", "cloud", "thermal", "startup"])
	for field in ["_core", "_shield", "_veins", "_heart", "_sun"]:
		if field in unit and unit.get(field) is StandardMaterial3D:
			_live.append(unit.get(field))
	if "voxels" in def.visual_tags:
		var batch: MultiMesh = unit.get("pixels")
		for i in batch.instance_count:
			batch.set_instance_color(i, def.accent_color if i % 3 else _trim.albedo_color)
		unit.get_node("Pixels").add_to_group("enemy_palette_parts")
		return
	if "orbits" in def.visual_tags:
		_server(unit.get("_tower"))
		return
	if "diamond" in def.visual_tags:
		_wisp(unit.get("prism"))
		return
	if "bloat_slime" in def.visual_tags:
		var body: Node3D = unit.get("_body")
		_refinish(body)
		for s: int in [-1,1]:
			_part(body,Vector3(s*0.86,0.73,0),Vector3(0.36,0.52,0.45),_trim,-s*34,"fin")
		return
	var rig: Node3D = unit.get("animator").get_parent()
	_skeleton = rig.find_children("*", "Skeleton3D", true, false)[0]
	_refinish(rig)
	var style := def.visual_tags[1]
	match _level:
		"cpu": _cpu(style)
		"gpu": _gpu(style)
		"npu": _npu(style)
		"blaze", "venom": _villain(style)
		"thermal": _thermal(style)
		"dust", "startup", "battery", "ghost": _tier_two(style)
	unit.get_node("Tag").position.y += 0.48 if def.role == "boss" else 0.27


func _paint(old: Material) -> Material:
	if old in _live or not old is StandardMaterial3D:
		return old
	var color: Color = old.albedo_color
	if _level == "startup" and color.r > color.g:
		return _trim
	if _level == "battery" and color.r > 0.8 and color.b > 0.6 and not old.emission_enabled:
		return old
	if old.emission_enabled:
		if (_level == "gpu" and color.r > color.g) or (_level == "npu" and color.b > color.r):
			return _trim
		return _lit
	if _level == "dust" and color.r > color.b + 0.1:
		return _trim
	if _level == "ghost" and (color.s > 0.2 or color.v > 0.99):
		return _trim
	if _level == "battery" and color.r > color.b*1.3:
		return _trim
	if _level == "cpu":
		return _trim if color.v < 0.37 else _shell
	if _level in ["blaze", "venom"]:
		return _lit if color.v > 0.52 and color.s > 0.55 else _shell
	if _level == "thermal" and color.r > 0.7:
		return _trim
	return _shell


func _refinish(root: Node3D) -> void:
	for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if "_orb" in _unit and part == _unit.get("_orb"):
			continue
		if not part.mesh:
			continue
		if part.material_override:
			part.material_override = _paint(part.material_override)
		else:
			for i in part.mesh.get_surface_count():
				part.set_surface_override_material(i, _paint(part.get_active_material(i)))


func _joint(bone: String, side := 0) -> Node3D:
	var key := bone
	if side:
		key += ".L" if side < 0 else ".R"
	if _mounts.has(key):
		return _mounts[key]
	var index := _skeleton.find_bone(key)
	if index < 0:
		index = _skeleton.find_bone("Hips")
	if index < 0:
		index = 0
	var joint := BoneAttachment3D.new()
	joint.name = "Kit_" + key.replace(".", "_")
	_skeleton.add_child(joint)
	joint.bone_idx = index
	var mount := Node3D.new()
	joint.add_child(mount)
	var rest := _skeleton.get_bone_global_rest(index)
	mount.basis = (_skeleton.global_basis * rest.basis).inverse() * _unit.global_basis
	_mounts[key] = mount
	return mount


func _part(parent: Node3D, at: Vector3, size: Vector3, mat: Material, roll := 0.0, kind := "box", pitch := 0.0) -> void:
	var piece := MeshInstance3D.new()
	piece.mesh = _shape(kind)
	piece.material_override = mat
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	piece.position = at
	piece.rotation_degrees = Vector3(pitch, 0, roll)
	piece.scale = size
	piece.add_to_group("enemy_palette_parts")
	piece.set_meta("armor", true)
	parent.add_child(piece)



func _cpu(style: String) -> void:
	var head := _joint("Head")
	var back := _joint("Chest")
	for s: int in [-1, 1]:
		match style:
			"pins":
				_part(back, Vector3(s * 0.29, 0.11, 0.04), Vector3(0.46, 0.22, 0.65), _shell, -14 * s, "fin")
				_part(head, Vector3(s * 0.29, 0.34, 0), Vector3(0.045, 0.67, 0.055), _trim, -32 * s, "box", 22)
				_part(head, Vector3(s * 0.46, 0.6, 0.12), Vector3(0.09, 0.13, 0.09), _lit, -32 * s)
			"bunker":
				var shoulder := _joint("UpperArm", s)
				_part(shoulder, Vector3(s * 0.39, -0.04, 0), Vector3(0.72, 0.53, 0.82), _shell)
				_part(shoulder, Vector3(s * 0.39, -0.06, -0.42), Vector3(0.66, 0.19, 0.04), _trim)
				_part(shoulder, Vector3(s * 0.39, -0.06, -0.45), Vector3(0.55, 0.065, 0.03), _lit)
			"bolt":
				_part(back, Vector3(s * 0.45, 0.27, 0.19), Vector3(0.09, 0.94, 0.16), _lit, -24 * s, "fin")
			"gate":
				_part(back, Vector3(s * 1.17, 0.52, 0.35), Vector3(0.45, 2.32, 0.6), _trim)
				_part(back, Vector3(s * 1.17, 0.55, 0.03), Vector3(0.41, 2.07, 0.13), _shell)
				_part(back, Vector3(s * 1.17, 0.55, -0.05), Vector3(0.09, 1.84, 0.05), _lit)
	match style:
		"bunker":
			_part(head, Vector3(0, 0.16, -0.32), Vector3(0.59, 0.15, 0.32), _trim)
			_part(head, Vector3(0, 0.12, -0.49), Vector3(0.49, 0.05, 0.04), _lit)
		"bolt":
			_part(head, Vector3(-0.06, 0.33, 0), Vector3(0.31, 0.53, 0.22), _trim, 28, "fin")
			_part(head, Vector3(0.03, 0.62, 0), Vector3(0.23, 0.56, 0.19), _lit, -24, "fin")
		"gate":
			_part(back, Vector3(0, 1.6, 0.34), Vector3(2.64, 0.35, 0.53), _shell)
			_part(back, Vector3(0, 1.58, 0.055), Vector3(2.38, 0.1, 0.06), _lit)


func _gpu(style: String) -> void:
	if style == "crown":
		# These mounts are the destructible pieces themselves.
		var chunks: Array = _unit.get("chunks")
		for i in 2:
			var s := 2 * i - 1
			_part(chunks[i], Vector3(s * 0.18, 0.19, 0), Vector3(0.85, 0.61, 0.7), _shell, -28 * s, "fin")
			_part(chunks[i], Vector3(s * 0.18, 0.19, -0.36), Vector3(0.73, 0.48, 0.05), _lit, -28 * s, "fin")
			_part(chunks[4], Vector3(s * 0.26, 0.25, 0), Vector3(0.23, 0.5, 0.22), _trim, -28 * s, "fin")
		_part(chunks[4], Vector3(0, 0.3, 0), Vector3(0.37, 0.72, 0.28), _lit, 0, "fin")
	else:
		var back := _joint("Chest")
		for s: int in [-1, 1]:
			_part(back, Vector3(s * 1.24, 0.12, 0.5), Vector3(0.085, 2.8, 0.14), _lit)
			_part(back, Vector3(0, 0.12 + s * 1.4, 0.5), Vector3(2.56, 0.08, 0.14), _trim)
			for i in 3:
				_part(back, Vector3(s * 0.92, 0.51 * i, 0.46), Vector3(0.52, 0.59, 0.61), _shell, -18 * s, "fin")
				_part(back, Vector3(s * 0.92, 0.51 * i, 0.14), Vector3(0.39, 0.4, 0.05), _trim, -18 * s, "fin")


func _wisp(prism: Node3D) -> void:
	_refinish(prism)
	for s: int in [-1, 1]:
		for t: int in [-1, 1]:
			_part(prism, Vector3(0.44 * s, 0.55 * t, 0), Vector3(0.06, 1.45, 0.09), _lit, 39 * s * t)
	for i in 3:
		_part(prism, Vector3(0.15 + i * 0.2, -0.43 - i * 0.19, 0.12 + i * 0.17), Vector3(0.4 - i * 0.05, 0.54, 0.48), _trim, 180, "fin", 32)


func _npu(style: String) -> void:
	var head := _joint("Head")
	var back := _joint("Chest")
	for s: int in [-1, 1]:
		match style:
			"dishes":
				_part(head, Vector3(0.37 * s, 0.22, 0), Vector3(0.48, 0.14, 0.48), _shell, 0, "hex", 90)
				_part(head, Vector3(0.37 * s, 0.22, -0.09), Vector3(0.58, 0.58, 0.58), _trim, 0, "ring", 90)
				_part(head, Vector3(0.37 * s, 0.22, -0.1), Vector3(0.15, 0.08, 0.15), _lit, 0, "hex", 90)
			"tower":
				_part(back, Vector3(0.39 * s, 0.75, 0.2), Vector3(0.36, 1.18, 0.32), _trim, -25 * s, "fin")
			"siphons":
				var arm := _joint("LowerArm", s)
				_part(arm, Vector3(s * 0.12, -0.18, -0.23), Vector3(0.19, 0.67, 0.24), _trim, -15 * s, "fin", -45)
				_part(arm, Vector3(s * 0.12, -0.36, -0.51), Vector3(0.12, 0.37, 0.12), _lit, 16 * s, "fin")
				_part(back, Vector3(s * 0.32, 0.21, 0.48), Vector3(0.12, 0.57, 0.47), _trim, -24 * s)
			"visor":
				var neon := _lit if s < 0 else _trim
				_part(head, Vector3(0.34 * s, 0.53, -0.09), Vector3(0.24, 0.82, 0.23), neon, -22 * s, "fin")
				_part(head, Vector3(0.24 * s, 0.14, -0.57), Vector3(0.48, 0.09, 0.12), neon, 14 * s)
	match style:
		"tower":
			var arm := _joint("LowerArm", -1)
			_part(arm, Vector3(-0.1, -0.14, -0.48), Vector3(1.12, 0.14, 1.78), _trim, 0, "hex", 90)
			_part(arm, Vector3(-0.1, -0.14, -0.56), Vector3(0.99, 0.07, 1.61), _shell, 0, "hex", 90)
			_part(arm, Vector3(-0.1, -0.14, -0.61), Vector3(0.11, 1.21, 0.04), _lit)
		"siphons":
			_part(back, Vector3(0, -0.04, 0.48), Vector3(0.6, 0.13, 0.47), _shell)
		"visor":
			_part(head, Vector3(0, 0.24, 0.4), Vector3.ONE * 1.62, _trim, 0, "ring", 90)

func _villain(style: String) -> void:
	for s: int in [-1, 1]:
		var shoulder := _joint("UpperArm", s)
		if style == "vents":
			_part(shoulder, Vector3(s * 0.21, 0.28, 0.12), Vector3(0.49, 1.12, 0.4), _shell, -33 * s, "fin", 28)
			_part(shoulder, Vector3(s * 0.24, 0.32, -0.025), Vector3(0.23, 1.05, 0.16), _lit, -33 * s, "fin", 28)
		else:
			_part(shoulder, Vector3(s * 0.44, 0.05, 0.09), Vector3(0.94, 0.55, 0.97), _shell, 0, "hex")
			_part(shoulder, Vector3(s * 0.44, 0.34, 0.09), Vector3(0.73, 0.08, 0.73), _lit, 0, "hex")
			_part(shoulder, Vector3(s * 0.44, 0.44, 0.09), Vector3(0.56, 0.14, 0.59), _shell, 0, "hex")
			var fist := _joint("LowerArm", s)
			_part(fist, Vector3(s * 0.06, -0.35, -0.18), Vector3(0.58, 0.43, 0.56), _shell)
			_part(fist, Vector3(s * 0.06, -0.35, -0.48), Vector3(0.45, 0.08, 0.38), _lit, 0, "hex", 90)
	if style == "vents":
		_part(_joint("Head"), Vector3(0, 0.4, 0.08), Vector3(0.19, 0.69, 0.52), _lit, 0, "fin", 32)


func _server(tower: Node3D) -> void:
	for s: int in [-1, 1]:
		_part(tower, Vector3(0, 1.98, 0), Vector3.ONE * 3.43, _trim if s > 0 else _lit, 23 * s, "ring", 18)
		_part(tower, Vector3(s * 0.53, 3.82, 0), Vector3(0.15, 0.83, 0.25), _trim, -22 * s)
		_part(tower, Vector3(s * 0.22, 3.92, 0), Vector3(0.17, 1.03, 0.21), _lit, -8 * s)
	_part(tower, Vector3(0, 3.56, 0), Vector3(1.61, 0.25, 1.61), _shell)


func _thermal(style: String) -> void:
	var back := _joint("Chest")
	for s: int in [-1, 1]:
		var shoulder := _joint("UpperArm", s)
		match style:
			"horns":
				var head := _joint("Head")
				_part(head, Vector3(s * 0.26, 0.3, 0), Vector3(0.16, 0.46, 0.17), _lit, -41 * s)
				_part(head, Vector3(s * 0.38, 0.59, 0), Vector3(0.16, 0.4, 0.16), _trim, 14 * s, "fin")
				_part(back, Vector3(s * 0.09, -0.26, 0.5), Vector3(0.21, 0.65, 0.23), _lit, -18 * s, "fin", 59)
			"louvers":
				for i in 4:
					_part(shoulder, Vector3(s * 0.41, 0.14 * i - 0.17, 0), Vector3(0.88 - 0.09 * i, 0.095, 0.73), _shell if i != 1 else _lit)
				_part(_joint("LowerLeg", s), Vector3(0, -0.25, 0), Vector3(0.65, 0.31, 0.75), _shell)
			"caldera":
				var veins: Material = _unit.get("_veins")
				for i in 3:
					var at := Vector3(s*(0.39 - 0.28 * i), 0.31, 0.01)
					var height := 1.24 - 0.23 * i
					_part(shoulder, at, Vector3(0.54, height, 0.8), _shell, -s*(42 - 17 * i), "fin")
					_part(shoulder, at + Vector3.FORWARD * 0.41, Vector3(0.16, height * 0.91, 0.06), veins, -s*(42 - 17 * i), "fin")
				_part(back, Vector3(s * 0.53, 0.62, 0.55), Vector3(0.37, 1.84, 0.44), _shell, -15 * s)
				_part(back, Vector3(s * 0.77, 1.51, 0.55), Vector3(0.31, 0.14, 0.38), veins, -15 * s)


# Rigid additions use the animated skeleton's rest axes. Mutable phase
# materials and the Golem's removable parent stay owned by the fighter.
func _tier_two(style: String) -> void:
	var chest := _joint("Chest")
	var head := _joint("Head")
	for s: int in [-1,1]:
		match style:
			"dust_bunny":
				for i in 3:
					_part(head,Vector3(s*0.22,0.06-i*0.054,-0.19),Vector3(0.46,0.023,0.04),_trim,s*(16-i*13))
				_part(head,Vector3(s*0.12,0.09,-0.23),Vector3(0.08,0.095,0.06),_lit,0,"hex")
			"lint_golem":
				var pad: Node3D = _unit.get("_shell")[0 if s < 0 else 1]
				for i in 3:
					_part(pad,Vector3(s*(0.42+i*0.17),0.48,0),Vector3(0.15,0.46-i*0.08,0.63),_trim,-s*18,"fin")
			"boss_clog":
				for i in 3:
					_part(chest,Vector3(s*1.04,0.35-i*0.34,0.16),Vector3(1.38,0.23,0.66),_trim,s*22,"fin")
					_part(chest,Vector3(s*1.37,0.5-i*0.34,-0.19),Vector3(0.45,0.055,0.06),_lit,s*22)
			"tray_hoarder":
				for i in 3:
					_part(chest,Vector3(s*0.5,0.56+i*0.16,0.36+i*0.15),Vector3(0.84,0.13,0.38),_shell)
					_part(chest,Vector3(s*0.76,0.56+i*0.16,0.16+i*0.15),Vector3(0.2,0.07,0.05),_trim)
			"boss_hydra":
				for i in 3:
					_part(_joint("LowerArm",s),Vector3(s*0.39,-0.05-i*0.28,0),Vector3(0.53,0.4,0.35),_lit,-s*48,"fin")
			"drain_wraith":
				_part(chest,Vector3(s*0.33,-0.24,0.23),Vector3(0.22,1.04,0.17),_trim,s*31,"fin",22)
				_part(head,Vector3(s*0.12,0.18,0.08),Vector3(0.12,0.46,0.18),_shell,-s*21,"fin",30)
			"brightness_beast":
				var fist := _joint("LowerArm",s)
				_part(fist,Vector3(0,-0.18,0),Vector3(0.74,0.88,0.68),_shell,0,"hex")
				_part(fist,Vector3(0,-0.18,-0.37),Vector3(0.42,0.42,0.08),_lit,45)
			"boss_vampire":
				_part(chest,Vector3(s*0.58,-0.45,0.3),Vector3(0.48,1.52,0.24),_trim,s*24,"fin",22)
				_part(chest,Vector3(s*0.88,-0.34,0.4),Vector3(0.3,1.29,0.18),_shell,s*38,"fin",26)
			"vanes":
				_part(chest,Vector3(s*0.54,0.29,0.17),Vector3(0.29,1.14,0.23),_trim,-s*46,"fin",18)
				_part(chest,Vector3(s*0.61,0.34,0.015),Vector3(0.067,0.76,0.06),_lit,-s*46,"fin",18)
				_part(head,Vector3(s*0.2,0.22,0.06),Vector3(0.095,0.57,0.16),_shell,-s*23,"fin",36)
				_part(_joint("LowerArm",s),Vector3(s*0.24,-0.29,0),Vector3(0.11,0.89,0.25),_lit,s*16,"fin")

