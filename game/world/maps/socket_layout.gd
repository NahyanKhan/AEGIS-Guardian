extends Node3D

@export var floor_tile: PackedScene
@export var pillar_tile: PackedScene
@onready var kit = load("res://game/world/kit/TileKit.gd")

const GOLD := Color("ffcb43")
const CYAN := Color("4fdfff")
const ANCHORS := [Vector3(-15,0,11), Vector3(15,0,11), Vector3(-16,0,-11), Vector3(16,0,-11)]
var anchors: Array[Area3D] = []
var cables: Array[Node3D] = []
var flashes: Array[Tween] = [null,null,null,null]
var blue := _light(Color("007eea"))
var gold := _light(GOLD)
var ice := _light(CYAN)
var steel := StandardMaterial3D.new()
var jacket := StandardMaterial3D.new()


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


func _disc(parent: Node3D, radius: float, height: float, mat: Material, sides := 32) -> MeshInstance3D:
	var disc := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.radial_segments = sides
	mesh.rings = 0
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	disc.mesh = mesh
	disc.material_override = mat
	parent.add_child(disc)
	return disc


func _ready() -> void:
	steel.albedo_color = Color("23344e")
	steel.metallic = 0.64
	steel.roughness = 0.36
	jacket.albedo_color = Color("101729")
	var plate: ShaderMaterial = kit.create_material(kit.Palette.FINAL)
	plate.set_shader_parameter("emission_strength",0.28)
	var fins: ShaderMaterial = kit.create_material(kit.Palette.FINAL,2)
	var floor_body := StaticBody3D.new()
	floor_body.name = "Socket"
	floor_body.collision_layer = 1
	floor_body.collision_mask = 1
	add_child(floor_body)
	var hit := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 28
	shape.height = 1
	hit.shape = shape
	hit.position.y = -0.5
	floor_body.add_child(hit)
	_disc(floor_body,28,1,steel).position.y = -0.5
	_ring(self,27.25,0.38,0.06,gold)
	_ring(self,25.8,0.13,0.06,blue)
	_ring(self,10,0.38,0.08,blue)
	_ring(self,9.25,0.17,0.08,gold)
	_disc(self,8.7,0.1,jacket,8).position.y = 0.05
	for x in [-4,0,4]:
		for z in [-4,0,4]:
			_tile(self,floor_tile,Vector3(x,0.14,z),plate)
	_disc(self,4.5,0.12,plate,8).position = Vector3(0,0.06,-18)
	var vertices := PackedVector3Array()
	for i in 32:
		var angle := TAU*i/32
		var axis := Vector3(sin(angle),0,cos(angle))
		vertices.append(axis*26.8)
		var edge := CollisionShape3D.new()
		var fence := BoxShape3D.new()
		fence.size = Vector3(5.6,4,0.45)
		edge.shape = fence
		edge.position = axis*27.75 + Vector3.UP*1.9
		edge.rotation.y = angle
		floor_body.add_child(edge)
		var rim := _box(self,axis*27.75+Vector3.UP*0.24,Vector3(5.32,0.48,0.5),jacket)
		rim.rotation.y = angle
		if i%2 == 1:
			var clamp_tile := _tile(self,pillar_tile,axis*29.6,fins)
			clamp_tile.rotation.y = angle
			clamp_tile.scale.y = 0.45 if axis.z > 0.5 else 1.25
			_box(clamp_tile,Vector3(0,5.1,0),Vector3(2.35,0.18,2.35),gold)
		else:
			for offset in [-0.42,0.0,0.42]:
				var shift: Vector3 = axis.cross(Vector3.UP)*offset + Vector3.UP*0.045
				_link(self,axis*10.4+shift,axis*25.4+shift,0.08,gold if offset == 0 else blue)
	var nav := NavigationMesh.new()
	nav.vertices = vertices
	for i in range(1,31):
		nav.add_polygon(PackedInt32Array([0,i+1,i]))
	$"../NavigationRegion3D".navigation_mesh = nav
	_tower(fins)
	var trim: ShaderMaterial = kit.create_material(kit.Palette.FINAL,3)
	trim.set_shader_parameter("pulse_intensity",1.8)
	for i in 4:
		_anchor(i,trim)


func _tower(fins: Material) -> void:
	var tower := Node3D.new()
	tower.name = "CloudCoreTower"
	tower.position = Vector3(0,0,-29)
	add_child(tower)
	_box(tower,Vector3(0,10,0),Vector3(12,20,5),jacket)
	for s in [-1,1]:
		_box(tower,Vector3(6*s,8.5,0),Vector3(2.5,17,5.4),fins)
		_box(tower,Vector3(4.45*s,10,2.6),Vector3(0.2,19,0.2),blue)
	for i in 9:
		_box(tower,Vector3(0,2+i*1.45,2.6),Vector3(7.5,0.94,0.4),steel)
		_box(tower,Vector3(-2.8,2+i*1.45,2.84),Vector3(1.25,0.14,0.1),ice)
	var title := _badge(tower,Vector3(0,15.6,2.95),"Title")
	title.text = "CLOUD CORE"
	title.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	title.pixel_size = 0.03


func _anchor(i: int, trim: Material) -> void:
	var zone := Area3D.new()
	zone.name = "cable_anchor_%d" % i
	zone.position = ANCHORS[i]
	zone.add_to_group("cable_anchor")
	zone.add_to_group(zone.name)
	zone.collision_layer = 32
	zone.collision_mask = 2
	add_child(zone)
	anchors.append(zone)
	var hit := CollisionShape3D.new()
	var volume := CylinderShape3D.new()
	volume.radius = 4
	volume.height = 3
	hit.shape = volume
	hit.position.y = 1.5
	zone.add_child(hit)
	_ring(zone,3.95,0.18,0.12,ice)
	_disc(zone,1.65,0.36,steel,8).position.y = 0.18
	_disc(zone,0.92,3.4,jacket,8).position.y = 2
	var beacon := _disc(zone,1.12,0.6,ice,8)
	beacon.name = "Beacon"
	beacon.position.y = 3.65
	var badge := _badge(zone,Vector3(-signf(zone.position.x)*1.5,5.35,0.8),"Badge")
	badge.no_depth_test = true
	badge.pixel_size = 0.014 if i < 2 else 0.021
	var cable := Node3D.new()
	cable.name = "Cable%d" % i
	add_child(cable)
	cables.append(cable)
	var side := signf(zone.position.x)
	var start := Vector3(side*(2.0+i),18,-26.3)
	var end := zone.position+Vector3.UP*3.9
	var previous := start
	for j in range(1,17):
		var t := j/16.0
		var point := start.bezier_interpolate(start+Vector3(10*side,6,2),end+Vector3(3*side,11,0),end,t)
		var length := previous.distance_to(point)
		var sleeve := _box(cable,(previous+point)*0.5,Vector3(0.86,0.86,length+0.12),jacket)
		sleeve.look_at(point)
		_box(sleeve,Vector3(0,-0.44,0),Vector3(0.36,0.07,length),blue)
		_box(sleeve,Vector3(-side*0.44,0,0),Vector3(0.06,0.24,length),ice)
		_box(sleeve,Vector3(0,0,length*0.42),Vector3(1.02,1.02,0.22),trim)
		previous = point
	set_cut(i,false)


func set_cut(i: int, cut: bool) -> void:
	cables[i].visible = not cut
	var label := anchors[i].get_node("Badge") as Label3D
	label.text = "✓ [SEVERED]" if cut else "◇ [CABLE %d/4 — LINKED]" % (i+1)
	label.modulate = GOLD if cut else CYAN
	var beacon := anchors[i].get_node("Beacon") as MeshInstance3D
	if flashes[i]:
		flashes[i].kill()
	beacon.scale = Vector3.ONE
	beacon.material_override = gold if cut else ice
	if cut:
		var flash := create_tween()
		flashes[i] = flash
		flash.tween_property(beacon,"scale",Vector3(2.8,1.4,2.8),0.09)
		flash.tween_property(beacon,"scale",Vector3.ONE,0.29)


func avatar(pos: Vector3) -> CharacterBody3D:
	var body := CharacterBody3D.new()
	body.name = "SocketAvatar"
	body.position = pos
	body.collision_layer = 2
	body.collision_mask = 1
	var hit := CollisionShape3D.new()
	hit.shape = CapsuleShape3D.new()
	hit.position.y = 1
	body.add_child(hit)
	_box(body,Vector3(0,1,0),Vector3(1.05,1.75,0.9),gold)
	_box(body,Vector3(0,2,0),Vector3(1.35,0.72,1),_light(Color.WHITE))
	_box(body,Vector3(0,1,0.48),Vector3(0.75,0.95,0.18),ice)
	add_child(body)
	return body
