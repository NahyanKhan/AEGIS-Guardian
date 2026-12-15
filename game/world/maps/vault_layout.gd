extends Node3D

@export var floor_tile: PackedScene
@export var wall_tile: PackedScene
@export var pillar_tile: PackedScene
@export var trace_tile: PackedScene
@onready var kit = load("res://game/world/kit/TileKit.gd")

const VIOLET := Color("ac58ff")
const RED := Color("ff225d")
const ICE := Color("55faff")
const IDLE := 0.35
var south_wall: Array[MeshInstance3D] = []
var sockets: Array[Marker3D] = []
var portals: Array[Area3D] = []
var orbs: Array[Node3D] = []
var violet := _light(VIOLET)
var red := _light(RED)
var ice := _light(ICE)
var neural := _light(VIOLET)
var synapse := _light(RED)
var surfaces: Array[ShaderMaterial] = []


func _light(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 0.45
	return mat


func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	item.mesh = mesh
	item.material_override = mat
	item.position = pos
	parent.add_child(item)
	return item


func _tile(parent: Node3D, scene: PackedScene, pos: Vector3, mat: Material) -> Node3D:
	var tile := scene.instantiate() as Node3D
	tile.position = pos
	tile.get_node("Surface").material_override = mat
	parent.add_child(tile)
	return tile


func _badge(parent: Node3D, pos: Vector3, id: String) -> Label3D:
	var label := Label3D.new()
	label.name = id
	label.position = pos
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 40
	label.pixel_size = 0.023
	label.outline_size = 12
	label.outline_modulate = Color("06091b")
	parent.add_child(label)
	return label


func _sphere(parent: Node3D, pos: Vector3, radius: float, mat: Material) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius*2
	mesh.radial_segments = 12
	mesh.rings = 6
	var core := MeshInstance3D.new()
	core.mesh = mesh
	core.material_override = mat
	core.position = pos
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(core)
	return core


func _link(parent: Node3D, a: Vector3, b: Vector3, width: float, mat: Material) -> void:
	var bar := _box(parent,(a+b)*0.5,Vector3(width,width,a.distance_to(b)),mat)
	bar.look_at(parent.to_global(b))
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _ring(parent: Node3D, radius: float, width: float, y: float, mat: Material) -> void:
	for i in 32:
		var angle := TAU*i/32
		var pos := Vector3(sin(angle)*radius,y,cos(angle)*radius)
		var piece := _box(parent,pos,Vector3(radius*0.178,0.08,width),mat)
		piece.rotation.y = angle
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _ready() -> void:
	for pattern in 4:
		surfaces.append(kit.create_material(kit.Palette.NPU,pattern))
	surfaces[0].set_shader_parameter("emission_strength",0.15)
	surfaces[3].set_shader_parameter("emission_strength",0.65)
	for x in range(-30,32,4):
		for z in range(-26,28,4):
			_tile(self,floor_tile,Vector3(x,0,z),surfaces[0])
		_tile(self,wall_tile,Vector3(x,0,-28),surfaces[0])
		var wall := _tile(self,wall_tile,Vector3(x,0,28),surfaces[0])
		south_wall.append(wall.get_node("Surface"))
	for s in [-1,1]:
		for z in range(-26,28,4):
			_tile(self,wall_tile,Vector3(32*s,0,z),surfaces[0]).rotation.y = PI/2
		for z in range(-24,25,8):
			_tile(self,pillar_tile,Vector3(34*s,0,z),surfaces[2]).scale.y = 1.8
		for z in range(6,25,4):
			_tile(self,trace_tile,Vector3(0,0,z*s),surfaces[3])
	var mirror := Node3D.new()
	mirror.name = "MirrorRing"
	add_child(mirror)
	_ring(mirror,5.8,0.5,0.09,surfaces[3])
	_ring(mirror,4.9,0.17,0.09,red)
	_ring(mirror,2.4,0.14,0.09,violet)
	for i in 4:
		_station(i,Vector3(-26 if i%2 == 0 else 26,0,21 if i < 2 else -21))
	for i in 12:
		var a := TAU*i/12
		_cluster(i,Vector3(sin(a)*26,9+2*cos(a*3),cos(a)*23))
	_set_energy(IDLE)
	var nav := NavigationMesh.new()
	nav.vertices = PackedVector3Array([Vector3(-31,0,-27),Vector3(31,0,-27),Vector3(31,0,27),Vector3(-31,0,27)])
	nav.add_polygon(PackedInt32Array([0,1,2,3]))
	$"../NavigationRegion3D".navigation_mesh = nav


func _cluster(index: int, pos: Vector3) -> void:
	var cluster := Node3D.new()
	cluster.name = "NeuronCluster%d" % index
	cluster.position = pos
	add_child(cluster)
	_sphere(cluster,Vector3.ZERO,0.72,neural)
	for j in 6:
		var a := TAU*j/6 + index*0.45
		var tip := Vector3(4*cos(a),2.5*sin(a),3*cos(a+index))
		var elbow := tip*0.53 + Vector3(0,0.65*cos(3*a),0)
		_link(cluster,Vector3.ZERO,elbow,0.085,neural)
		_link(cluster,elbow,tip,0.055,synapse)
		_sphere(cluster,tip,0.25,synapse)
		_sphere(cluster,elbow,0.19,neural)
		_link(cluster,elbow,elbow+Vector3(0.5,1,-0.7),0.05,neural)


func _set_energy(value: float) -> void:
	neural.emission_energy_multiplier = value*1.7
	synapse.emission_energy_multiplier = value
	# The tiles share these materials. Decay them once per frame without a tree walk.
	for mat in surfaces:
		mat.set_shader_parameter("pulse_intensity",value)


func _station(i: int, pos: Vector3) -> void:
	var axis := pos.normalized()
	for d in [-0.4,0.4]:
		var offset: Vector3 = axis.cross(Vector3.UP)*d + Vector3.UP*0.055
		_link(self,axis*6.2+offset,pos+offset,0.09,red if d > 0 else violet)
	var portal := Area3D.new()
	portal.name = "exit_portal_%d" % i
	portal.add_to_group("exit_portal")
	portal.add_to_group(portal.name)
	portal.position = pos
	portal.collision_layer = 32
	portal.collision_mask = 4
	add_child(portal)
	portals.append(portal)
	portal.look_at(global_position)
	var hit := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(6,6,2.5)
	hit.shape = shape
	hit.position.y = 3
	portal.add_child(hit)
	for s in [-1,1]:
		_box(portal,Vector3(s*3,3,0),Vector3(0.48,6,0.65),red)
		_box(portal,Vector3(s*3.7,2,0),Vector3(0.22,4,0.4),violet)
	_box(portal,Vector3(0,6,0),Vector3(6.5,0.44,0.65),red)
	_box(portal,Vector3(0,0.12,0),Vector3(6,0.2,1),red)
	var badge := _badge(portal,Vector3(0,7.5,0),"Badge")
	badge.no_depth_test = true
	badge.text = "↑ [CLOUD EXIT]"
	badge.modulate = Color("ff85a4")
	var marker := Marker3D.new()
	marker.name = "orb_spawn_%d" % i
	marker.position = pos*0.48
	marker.add_to_group("orb_spawn")
	marker.add_to_group(marker.name)
	add_child(marker)
	sockets.append(marker)
	_ring(marker,1.6,0.2,0.12,ice)
	var orb := Node3D.new()
	orb.name = "DataOrb%d" % i
	orb.position = marker.position
	add_child(orb)
	orbs.append(orb)
	_sphere(orb,Vector3(0,1.6,0),0.83,ice)
	_badge(orb,Vector3(0,3.3,0),"Badge").text = "◆ [DATA ORB]"


func alert(i: int) -> void:
	var badge := portals[i].get_node("Badge") as Label3D
	var tween := create_tween()
	tween.tween_property(badge,"scale",Vector3.ONE*1.45,0.12)
	tween.tween_property(badge,"scale",Vector3.ONE,0.42)


func avatar(pos: Vector3) -> CharacterBody3D:
	var body := CharacterBody3D.new()
	body.name = "ForgeAvatar"
	body.position = pos
	body.collision_layer = 2
	body.collision_mask = 1
	var hit := CollisionShape3D.new()
	hit.shape = CapsuleShape3D.new()
	hit.position.y = 1
	body.add_child(hit)
	_box(body,Vector3(0,1,0),Vector3(1.05,1.75,0.9),violet)
	_box(body,Vector3(0,2,0),Vector3(1.35,0.72,1),_light(Color.WHITE))
	_box(body,Vector3(0,1,0.48),Vector3(0.75,0.95,0.18),ice)
	add_child(body)
	return body
