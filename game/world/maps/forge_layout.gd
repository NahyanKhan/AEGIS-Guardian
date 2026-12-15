extends Node3D

@export var floor_tile: PackedScene
@export var wall_tile: PackedScene
@export var pillar_tile: PackedScene
@export var trace_tile: PackedScene
@onready var kit = load("res://game/world/kit/TileKit.gd")
# Loaded at instantiation (main thread), not as a preload during the threaded map load.
var style: GDScript = load("res://game/world/shaders/ToonStyle.gd")

# v4 Pixel Studio: grey until a district renders, then vivid pink, teal and yellow.
const CYAN := Color("1CCAD8")
const AMBER := Color("FFD43B")
const DISTRICT_COLOURS := [Color("FF4D8D"), Color("1CCAD8"), Color("FFD43B"), Color("FF4D8D")]
const CENTRES := [Vector3(-12,0,10), Vector3(12,0,10), Vector3(-12,0,-10), Vector3(12,0,-10)]
var districts: Array[Node3D] = []
var pillars: Array[Area3D] = []
var south_wall: Array[MeshInstance3D] = []
var cyan := _light(CYAN)
var amber := _light(AMBER)


## Pillar beams and rings are the objective, so they glow and keep their colour.
func _light(color: Color) -> ShaderMaterial:
	return style.make_toon_material(color, "gpu", true)


## 1 = grey wireframe, 0 = fully rendered colour. Touches only this district.
func set_reveal(district: Node, value: float) -> void:
	kit.set_wireframe_mix(district, value)
	style.set_world_desaturate(district, value, true)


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
	label.outline_modulate = Color("1E1B24")
	parent.add_child(label)
	return label


func _ready() -> void:
	for i in 4:
		_district(i)
		_pillar(i)
	_navigation()


func _district(i: int) -> void:
	var district := Node3D.new()
	district.name = "District%d" % i
	districts.append(district)
	add_child(district)
	var marker := Marker3D.new()
	marker.name = "district_%d" % i
	marker.add_to_group("district")
	marker.add_to_group(marker.name)
	marker.position = CENTRES[i] * 1.5 + Vector3.UP * 0.08
	district.add_child(marker)
	var sx := signf(CENTRES[i].x)
	var sz := signf(CENTRES[i].z)
	_badge(district, Vector3(23*sx,4.0,21*sz),"Status")
	# Share surfaces only within this quadrant. Each reveal owns three uniforms.
	var floor_mat: ShaderMaterial = kit.create_material(kit.Palette.GPU)
	floor_mat.set_shader_parameter("albedo_color", Color("2E8A93"))
	var facade: ShaderMaterial = kit.create_material(kit.Palette.GPU,2)
	facade.set_shader_parameter("albedo_color", DISTRICT_COLOURS[i])
	var strip: ShaderMaterial = kit.create_material(kit.Palette.GPU,3)
	style.set_emission(strip, 1.4)
	for x in range(2,32,4):
		for z in range(2,28,4):
			_tile(district,floor_tile,Vector3(sx*x,0,sz*z),floor_mat)
		var wall := _tile(district,wall_tile,Vector3(sx*x,0,sz*28),floor_mat)
		if sz > 0:
			south_wall.append(wall.get_node("Surface"))
		else:
			var h := 5.0 + float((x*7)%11)
			_box(district,Vector3(sx*x,h/2,-32),Vector3(3.6,h,5),facade)
			_box(district,Vector3(sx*x,h+0.1,-32),Vector3(3.7,0.2,5.1),strip)
	for z in range(2,28,4):
		_tile(district,wall_tile,Vector3(sx*32,0,sz*z),floor_mat).rotation.y = PI/2
		var h := 6.0 + float((z*5+i)%12)
		_box(district,Vector3(sx*35,h/2,sz*z),Vector3(4,h,3.5),facade)
		for dx in [4,24]:
			_tile(district,trace_tile,Vector3(sx*dx,0,sz*z),strip)
	if sz < 0:
		_box(district,Vector3(sx*4,0.076,-22),Vector3(8,0.15,6),facade)
		_box(district,Vector3(sx*8.5,4,-26),Vector3(1.3,8,1.3),facade)
		_box(district,Vector3(sx*4.5,8,-26),Vector3(9,0.6,1.3),strip)
	set_reveal(district,1.0)


func _pillar(i: int) -> void:
	var zone := Area3D.new()
	zone.name = "arc_pillar_%d" % i
	zone.position = CENTRES[i]
	zone.add_to_group("arc_pillar")
	zone.add_to_group(zone.name)
	zone.collision_layer = 32
	zone.collision_mask = 2
	add_child(zone)
	pillars.append(zone)
	var hit := CollisionShape3D.new()
	var volume := CylinderShape3D.new()
	volume.radius = 4.5
	volume.height = 3
	hit.shape = volume
	hit.position.y = 1.5
	zone.add_child(hit)
	# Pillars are the objective: in colour from the start, unlike the districts.
	var column: ShaderMaterial = kit.create_material(kit.Palette.GPU,2)
	column.set_shader_parameter("desaturate", 0.0)
	_tile(zone,pillar_tile,Vector3.ZERO,column)
	_box(zone,Vector3.ZERO,Vector3.ONE,amber).name = "Beam"
	_badge(zone,Vector3(0,6.25,1.35),"Badge")
	var ring := Node3D.new()
	ring.name = "Ring"
	zone.add_child(ring)
	for j in 24:
		var angle := TAU*j/24
		var pos := Vector3(sin(angle)*4.5,0.075,cos(angle)*4.5)
		var tick := _box(ring,pos,Vector3(0.96,0.06,0.14),amber)
		tick.rotation.y = angle
		tick.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	activate(i,false)


func activate(i: int, held: bool) -> void:
	var zone := pillars[i]
	var beam := zone.get_node("Beam") as MeshInstance3D
	var height := 10.0 if held else 1.6
	beam.scale = Vector3(0.48,height,0.48) if held else Vector3(0.2,height,0.2)
	beam.position.y = 5.0 + height/2
	beam.material_override = cyan if held else amber
	var badge := zone.get_node("Badge") as Label3D
	badge.text = ("◆  [ACTIVE]  " if held else "◇  [HOLD]  ") + str(i+1)
	badge.modulate = CYAN if held else AMBER
	for tick in zone.get_node("Ring").get_children():
		tick.material_override = beam.material_override


func burst(i: int, radius: float) -> void:
	var ring := pillars[i].get_node("Ring").duplicate() as Node3D
	pillars[i].add_child(ring)
	ring.position.y = 0.24
	var tween := create_tween()
	tween.tween_property(ring,"scale",Vector3(radius/4.5,1,radius/4.5),0.5)
	tween.tween_callback(ring.queue_free)



func _navigation() -> void:
	# Grid cells leave clearance around the four solid pillar bases.
	var nav := NavigationMesh.new()
	var vertices := PackedVector3Array()
	for z in [-26,-11.6,-8.4,8.4,11.6,26]:
		for x in [-30,-13.6,-10.4,10.4,13.6,30]:
			vertices.append(Vector3(x,0,z))
	nav.vertices = vertices
	for row in 5:
		for col in 5:
			if row in [1,3] and col in [1,3]:
				continue
			var v := row*6+col
			nav.add_polygon(PackedInt32Array([v,v+1,v+7,v+6]))
	$"../NavigationRegion3D".navigation_mesh = nav
