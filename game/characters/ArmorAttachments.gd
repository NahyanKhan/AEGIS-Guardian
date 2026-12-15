class_name ArmorAttachments
extends Node

const Config := preload("res://game/powers/PowerModeConfig.gd")
@export var back_stamps_enabled := false
var _stamps: Dictionary[String, StandardMaterial3D] = {}
var _active_mode := "none"
var _overdrive := false
var _rail: Node3D

const Palette := preload("res://game/characters/FactionMaterials.gd")
var style := "aegis"
var skeleton: Skeleton3D
var sockets: Array[Node3D] = []
var rotors: Array[Node3D] = []
var orb: Node3D
var boost := false
var _time := 0.0
var _flare := 0.0
var _shell: StandardMaterial3D
var _trim: StandardMaterial3D
var _light: StandardMaterial3D
var _hot: StandardMaterial3D
var _gold: StandardMaterial3D


func _ready() -> void:
	var root := get_parent()
	if style == "aegis":
		root = root.get_node("Robot")
	var rigs := root.find_children("*", "Skeleton3D", true, false)
	if rigs.is_empty():
		return
	skeleton = rigs[0] as Skeleton3D
	var palette: Array = Palette.PALETTES[style]
	_shell = Palette._material(palette[0], false)
	_trim = Palette._material("7590ad", false)
	_light = Palette._material(palette[1], true)
	if style == "aegis":
		_light = _light.duplicate() as StandardMaterial3D
	_hot = _light.duplicate() as StandardMaterial3D
	_gold = Palette._material("FFB800", true)
	var head := _mount(["Head", "Neck"])
	var chest := _mount(["Chest", "Spine", "Torso"])
	if not head or not chest:
		return
	match style:
		"aegis":
			_guardian(head, chest)
			if back_stamps_enabled:
				_build_stamps(chest)
		"titan": _siege(head, chest)
		"orchard": _valkyrie(head, chest)
		"overmind": _sovereign(head, chest)
		"legacy": _companion(head, chest)


func _mount(aliases: Array) -> Node3D:
	var index := -1
	for alias: String in aliases:
		index = skeleton.find_bone(alias)
		if index >= 0:
			break
	if index < 0:
		for i in skeleton.get_bone_count():
			for alias: String in aliases:
				if str(skeleton.get_bone_name(i)).to_lower().contains(alias.to_lower()):
					index = i
					break
			if index >= 0:
				break
	if index < 0:
		return null
	var joint := BoneAttachment3D.new()
	joint.name = "Armor_" + str(aliases[0]).replace(".", "_")
	skeleton.add_child(joint)
	joint.bone_idx = index
	var mount := Node3D.new()
	# Author offsets in the imported rest space (+Z forward), independent
	# of each bone's local roll. The attachment inherits motion as usual.
	mount.basis = skeleton.get_bone_global_rest(index).basis.inverse()
	joint.add_child(mount)
	return mount


func _arm(side: int, upper := false) -> Node3D:
	var limb := "UpperArm" if upper else "LowerArm"
	return _mount([("Left" if side > 0 else "Right") + limb, limb + (".L" if side > 0 else ".R")])


func _part(root: Node3D, pos: Vector3, size: Vector3, material: Material, kind := "plate", angles := Vector3.ZERO) -> MeshInstance3D:
	if not root:
		return null
	var item := MeshInstance3D.new()
	match kind:
		"fin": item.mesh = PrismMesh.new()
		"ring":
			var ring := TorusMesh.new()
			ring.outer_radius = 0.5
			ring.inner_radius = 0.468
			ring.rings = 28
			ring.ring_segments = 5
			item.mesh = ring
		"orb":
			var sphere := SphereMesh.new()
			sphere.radial_segments = 10
			sphere.rings = 5
			item.mesh = sphere
		"hex":
			var disk := CylinderMesh.new()
			disk.radial_segments = 6
			disk.height = 1.0
			item.mesh = disk
		_: item.mesh = BoxMesh.new()
	item.set_meta("armor", true)
	item.material_override = material
	item.position = pos
	item.rotation_degrees = angles
	item.scale = size
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(item)
	return item


static func glass(tint: Color, opacity: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(tint, opacity)
	mat.emission_enabled = true
	mat.emission = tint
	mat.emission_energy_multiplier = 1.9
	return mat


func _guardian(head: Node3D, chest: Node3D) -> void:
	# Resize only the rigid helmet shell, preserving the humanoid rest pose.
	var shell := skeleton.get_node_or_null("Head2/Head2") as MeshInstance3D
	if shell:
		shell.scale *= 0.68
		shell.position.y = 0.49
	_part(head, Vector3(0,0.78,0.76), Vector3(1.44,0.19,0.32), _shell, "plate", Vector3(-12,0,0))
	_part(head, Vector3(0,0.58,0.94), Vector3(1.02,0.092,0.09), _light)
	_part(head, Vector3(0,0.96,0.29), Vector3(0.24,0.29,1.06), _trim, "fin")
	_part(chest, Vector3(0,0.08,0.65), Vector3(1.36,0.76,0.32), _shell, "plate", Vector3(9,0,0))
	for i in 3:
		var width := 0.65 - i * 0.145
		_part(chest, Vector3(0,0.13,0.83+i*0.046), Vector3(width,0.07,width), [_trim,_shell,_light][i], "hex", Vector3(90,0,0))
	_part(chest, Vector3(0,0.12,-0.71), Vector3(1.15,1.03,0.42), _shell)
	for side: int in [-1,1]:
		_part(head, Vector3(side*0.68,0.58,0.76), Vector3(0.52,0.09,0.095), _light, "plate", Vector3(0,side*46,0))
		_part(head, Vector3(side*0.82,0.76,-0.16), Vector3(0.13,0.91,0.26), _trim, "fin", Vector3(-39,0,-side*11))
		_part(head, Vector3(side*0.84,0.94,-0.28), Vector3(0.051,0.42,0.09), _light, "plate", Vector3(-39,0,-side*11))
		_part(chest, Vector3(side*0.35,0.08,-0.96), Vector3(0.35,1.0,0.32), _trim, "hex")
		_part(chest, Vector3(side*0.35,-0.42,-0.96), Vector3(0.29,0.14,0.29), _light, "hex")
		_part(chest, Vector3(side*0.76,0.37,-0.98), Vector3(0.3,1.63,0.26), _shell, "fin", Vector3(-18,0,-side*30))
		_part(chest, Vector3(side*0.82,0.43,-1.12), Vector3(0.102,1.52,0.13), _light, "fin", Vector3(-18,0,-side*30))
		var shoulder := _arm(side,true)
		_part(shoulder, Vector3(side*0.22,0,0), Vector3(0.82,0.66,0.83), _shell, "hex", Vector3(0,30,-side*14))
		_part(shoulder, Vector3(side*0.24,0.27,0), Vector3(0.83,0.15,0.85), _trim, "hex", Vector3(0,30,-side*14))
		for i in 2:
			_part(shoulder, Vector3(side*0.23,0.1-i*0.13,-0.37), Vector3(0.45,0.052,0.055), _light)
		var arm := _arm(side)
		_part(arm, Vector3(side*0.78,0,0), Vector3(0.57,1.02,0.57), _shell, "hex", Vector3(0,0,90))
		for distance in [0.39,1.19]:
			_part(arm, Vector3(side*distance,0,0), Vector3(0.61,0.085,0.61), _hot, "hex", Vector3(0,0,90))


func _build_stamps(chest: Node3D) -> void:
	_rail = Node3D.new()
	_rail.name = "BackStamps"
	chest.add_child(_rail)
	set_reactor_installed(false)
	_part(_rail, Vector3.ZERO, Vector3(1.38, 0.48, 0.18), _shell)
	_part(_rail, Vector3(0, -0.205, -0.096), Vector3(1.21, 0.025, 0.02), _light)
	for i in Config.COMPONENTS.size():
		var mode := Config.COMPONENTS[i]
		var ink := StandardMaterial3D.new()
		ink.metallic = 0.65
		ink.roughness = 0.84
		ink.albedo_color = Color("202e3b")
		ink.emission = Config.COLORS[mode]
		_stamps[mode] = ink
		# Imported rig faces +Z, so positive X appears on the viewer's left.
		var at := Vector3((1 - i) * 0.43, 0, -0.105)
		var kind := "fin" if mode == "npu" else "plate"
		var tilt := Vector3(0, 0, 45) if mode == "gpu" else Vector3.ZERO
		var size := Vector3(0.23, 0.23, 0.04)
		if mode == "npu":
			size = Vector3(0.31, 0.28, 0.04)
		_part(_rail, at, size * 1.22, _trim, kind, tilt)
		var stamp := _part(_rail, at + Vector3.FORWARD * 0.016, size, ink, kind, tilt)
		stamp.name = mode.to_upper()


func set_reactor_installed(installed: bool) -> void:
	if _rail:
		_rail.position = Vector3(0, 0.51, -1.59) if installed else Vector3(0, 0.28, -1.17)


func sync_back_stamps(unlocked_modes: Array[String], active_mode: String, overdrive: bool) -> void:
	if not _rail:
		return
	_active_mode = active_mode
	_overdrive = overdrive
	for mode: String in _stamps:
		var ink := _stamps[mode]
		ink.emission_enabled = mode in unlocked_modes or overdrive
		ink.albedo_color = ink.emission if ink.emission_enabled else Color("202e3b")
		ink.emission_energy_multiplier = 1.0
	_update_trim()


func _update_trim() -> void:
	var primary: Color = Config.COLORS.get(_active_mode, Config.COLORS.none)
	var secondary: Color = Config.ACCENTS.get(_active_mode, Config.ACCENTS.none)
	if _overdrive:
		var t := fposmod(_time * 1.5, 3.0)
		var first: Color = Config.COLORS[Config.COMPONENTS[int(t)]]
		secondary = Config.COLORS[Config.COMPONENTS[(int(t) + 1) % 3]]
		primary = first.lerp(secondary, t - floorf(t))
	_light.albedo_color = primary
	_light.emission = primary
	_hot.albedo_color = secondary
	_hot.emission = secondary
	for mode: String in _stamps:
		if _overdrive or mode == _active_mode:
			_stamps[mode].emission_energy_multiplier = 2.8 + 0.8 * sin(_time * 6.0)


func _siege(head: Node3D, chest: Node3D) -> void:
	_trim = Palette._material("243135",false)
	_part(head,Vector3(0,0.68,0.57),Vector3(1.67,0.34,0.48),_trim)
	_part(head,Vector3(0,0.37,0.74),Vector3(1.27,0.13,0.1),_light)
	for s: int in [-1,1]:
		_part(head,Vector3(s*0.85,1.1,0.35),Vector3(0.41,1.55,0.54),_shell,"fin",Vector3(-15,0,-s*22))
		_part(chest,Vector3(s*0.88,1.15,-1.0),Vector3(0.79,3.63,0.87),_trim)
		_part(chest,Vector3(s*0.88,1.17,-1.47),Vector3(0.44,3.31,0.14),_hot)
		for i in 4:
			_part(chest,Vector3(s*0.88,0.18+i*0.94,-1.0),Vector3(0.97,0.16,1.14),_shell)
		_part(chest,Vector3(s*0.88,3.06,-1.0),Vector3(0.69,0.16,0.74),_hot)
		var shoulder := _arm(s,true)
		_part(shoulder,Vector3(s*0.47,0.17,0.15),Vector3(1.81,1.22,1.88),_shell,"hex",Vector3(0,30,-s*15))
		_part(shoulder,Vector3(s*0.49,0.21,1.01),Vector3(1.55,0.18,0.15),_light,"plate",Vector3(0,0,-s*15))
		var arm := _arm(s)
		_part(arm,Vector3(s*0.29,-0.55,0.32),Vector3(1.19,1.58,1.19),_trim,"hex",Vector3(-31,0,s*20))
		for i in 2:
			_part(arm,Vector3(s*0.81,-0.44,0.07+i*0.48),Vector3(0.24,1.48,0.24),_shell,"hex",Vector3(-31,0,s*20))
		_part(arm,Vector3(s*0.46,-0.93,0.57),Vector3(1.3,0.19,1.3),_light,"hex",Vector3(-31,0,s*20))


func _valkyrie(head: Node3D, chest: Node3D) -> void:
	var ice := Palette._material("62dcff",true)
	_part(head,Vector3(0,0.57,-0.91),Vector3.ONE*2.45,_light,"ring",Vector3(76,0,0))
	_part(head,Vector3(0,0.53,0.48),Vector3(0.94,0.089,0.1),ice)
	var blade := glass(Color("94edff"),0.48)
	for s: int in [-1,1]:
		var shoulder := _arm(s,true)
		_part(shoulder,Vector3(s*0.17,0.21,0),Vector3(1.02,0.54,1.22),_shell,"hex",Vector3(0,0,-s*18))
		_part(shoulder,Vector3(s*0.22,0.04,0),Vector3(1.09,0.09,1.26),ice,"hex",Vector3(0,0,-s*18))
		for i in 2:
			var angle := Vector3(-26,0,-s*(41+i*23))
			_part(chest,Vector3(s*1.46,0.95-i*0.74,-0.91),Vector3(0.72,3.64,0.3),_shell,"fin",angle)
			_part(chest,Vector3(s*1.46,0.95-i*0.74,-1.08),Vector3(0.21,3.35,0.1),ice,"fin",angle)
		var arm := _arm(s)
		_part(arm,Vector3(s*0.39,-0.34,0.3),Vector3(0.69,1.11,0.77),_trim,"hex",Vector3(-32,0,s*38))
		_part(arm,Vector3(s*0.6,-0.61,1.49),Vector3(0.23,2.96,0.72),blade,"fin",Vector3(105,0,-s*9))
		_part(arm,Vector3(s*0.59,-0.7,1.49),Vector3(0.075,2.83,0.1),_light,"fin",Vector3(105,0,-s*9))


func _sovereign(head: Node3D, chest: Node3D) -> void:
	var magenta := Palette._material("ff3bc9",true)
	_part(head,Vector3(0,0.33,0.58),Vector3(1.16,0.39,0.27),_shell)
	_part(head,Vector3(0,0.33,0.74),Vector3(0.43,0.19,0.11),magenta,"orb")
	for i in 5:
		var height := 1.1-absf(i-2)*0.18
		_part(head,Vector3((i-2)*0.34,1.12,-0.05),Vector3(0.24,height,0.32),_shell)
		_part(head,Vector3((i-2)*0.34,1.12,0.13),Vector3(0.08,height,0.08),_light)
	for i in 2:
		var pivot := Node3D.new()
		chest.add_child(pivot)
		pivot.position = Vector3(0,1.15,-1.19)
		pivot.rotation.x = deg_to_rad(72.0+i*28)
		rotors.append(pivot)
		var diameter := 3.6+i*0.93
		_part(pivot,Vector3.ZERO,Vector3.ONE*diameter,_light,"ring")
		for j in 4:
			_part(pivot,Vector3.RIGHT.rotated(Vector3.UP,j*PI/2)*diameter*0.5,Vector3(0.19,0.42,0.19),magenta,"hex")
	for s: int in [-1,1]:
		_part(chest,Vector3(s*0.5,0.02,0.7),Vector3(0.11,1.52,0.1),_light,"plate",Vector3(0,0,-s*25))
		var gun := _arm(s,true)
		if not gun:
			continue
		_part(gun,Vector3(s*0.29,0.62,0.2),Vector3(0.82,0.94,2.12),_shell,"fin")
		_part(gun,Vector3(s*0.29,0.44,0.2),Vector3(0.89,0.095,2.18),_hot)
		_part(gun,Vector3(s*0.29,0.56,1.29),Vector3(0.59,0.2,0.59),_light,"hex",Vector3(90,0,0))
		var socket := _part(gun,Vector3(s*0.29,0.58,1.61),Vector3.ONE,magenta,"orb")
		socket.visible = false
		sockets.append(socket)


func _companion(head: Node3D, chest: Node3D) -> void:
	var blue := Palette._material("0b4186",false)
	_part(head,Vector3(0,0.55,0.48),Vector3(1.08,0.15,0.16),_gold)
	_part(head,Vector3(0,0.84,0.12),Vector3(0.21,0.88,0.48),_gold,"fin")
	_part(chest,Vector3(0,0,-0.83),Vector3(1.57,1.65,0.72),blue)
	for s: int in [-1,1]:
		_part(chest,Vector3(s*1.04,0.17,-1.04),Vector3(0.64,2.79,0.39),blue,"fin",Vector3(-20,0,-s*29))
		_part(chest,Vector3(s*1.04,0.17,-1.26),Vector3(0.28,2.57,0.12),_light,"fin",Vector3(-20,0,-s*29))
		_part(_arm(s,true),Vector3(s*0.24,0.09,0),Vector3(0.97,0.5,1.12),blue,"hex")
	var left := _arm(1)
	_part(left,Vector3(0.59,-0.34,0.78),Vector3(2.0,0.12,2.0),glass(Color("22cdfd"),0.33),"hex",Vector3(90,0,0))
	_part(left,Vector3(0.59,-0.34,0.81),Vector3.ONE*1.78,_light,"ring",Vector3(90,0,0))
	_part(left,Vector3(0.59,-0.34,0.91),Vector3(0.53,0.15,0.53),_gold,"hex",Vector3(90,0,0))
	orb = Node3D.new()
	chest.add_child(orb)
	_part(orb,Vector3.ZERO,Vector3.ONE*0.37,_light,"orb")
	_part(orb,Vector3.ZERO,Vector3.ONE*0.65,_gold,"ring",Vector3(35,0,0))


func flare(duration: float) -> void:
	_flare = duration


static func wave(source: Node3D, at: Vector3, tint: Color, radius: float, duration: float, disc := false) -> void:
	var effect := MeshInstance3D.new()
	if disc:
		var disk := CylinderMesh.new()
		disk.top_radius = 1.0
		disk.bottom_radius = 1.0
		disk.height = 0.04
		disk.radial_segments = 36
		effect.mesh = disk
	else:
		var ring := TorusMesh.new()
		ring.outer_radius = 1.0
		ring.inner_radius = 0.945
		ring.rings = 40
		ring.ring_segments = 5
		effect.mesh = ring
	var mat := glass(tint, 0.4 if disc else 0.8)
	effect.material_override = mat
	effect.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	effect.top_level = true
	source.add_child(effect)
	effect.global_position = at
	effect.scale = Vector3.ONE * 0.1
	var tween := effect.create_tween().set_parallel()
	tween.tween_property(effect, "scale", Vector3(radius,1,radius), duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(mat, "albedo_color:a", 0.0, duration * 0.6).set_delay(duration * 0.4)
	tween.chain().tween_callback(effect.queue_free)


func _process(delta: float) -> void:
	_time += delta
	if _rail and (_overdrive or _active_mode != "none"):
		_update_trim()
	if _flare > 0.0:
		_flare = maxf(0.0, _flare - delta)
		_hot.emission_energy_multiplier = 2.35 if _flare == 0.0 else 3.1 + 0.4*sin(_time*29)
	for i in rotors.size():
		rotors[i].rotate_object_local(Vector3.UP, delta * (5.6 if boost else 0.82) * (1 if i == 0 else -1))
	if orb:
		orb.position = Vector3(-1.58+0.53*cos(_time*2),1.65+0.22*sin(_time*3),0.63*sin(_time*2))
