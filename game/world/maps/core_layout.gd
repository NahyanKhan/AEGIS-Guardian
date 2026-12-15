extends Node3D

@export var floor_tile: PackedScene
@export var wall_tile: PackedScene
@export var lanep_tile: PackedScene
@export var lanee_tile: PackedScene
@export var pillar_tile: PackedScene
@export var trace_tile: PackedScene
@onready var kit = load("res://game/world/kit/TileKit.gd")
# Loaded at instantiation (main thread), not as a preload during the threaded map load.
var style: GDScript = load("res://game/world/shaders/ToonStyle.gd")

# v4 Core City: warm orange and brick under a sunset sky, yellow work-lights.
# E lanes and the E form read as cyan; P lanes and the P form as work-light yellow.
const BLUE := Color("5BC8E8")
const WHITE := Color("FFD166")
const AMBER := Color("F08A3C")
var lanes := {}
var pads: Array[Area3D] = []
var dark := paint(Color("5A2E24"))
var blue := paint(BLUE, 0.9)
var white := paint(WHITE, 0.7)
var gold := paint(AMBER, 0.85)


func palette_name() -> String:
	return "cpu"


## Matte toon paint. Any energy marks the surface as an accent that may glow.
func paint(tint: Color, energy := 0.0) -> ShaderMaterial:
	return style.make_toon_material(tint, palette_name(), energy > 0.0)


func block(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = mat
	mesh.position = pos
	parent.add_child(mesh)
	return mesh


func label(parent: Node3D, pos: Vector3, caption: String, points: int) -> Label3D:
	var text := Label3D.new()
	text.text = caption
	text.position = pos
	text.rotation.x = -PI / 2
	text.font_size = points
	text.pixel_size = 0.034
	text.outline_size = 8
	text.outline_modulate = Color("2A140F")
	parent.add_child(text)
	return text


func _tile(scene: PackedScene, pos: Vector3, mat: Material) -> Node3D:
	var item := scene.instantiate() as Node3D
	item.position = pos
	item.get_node("Surface").material_override = mat
	add_child(item)
	return item


## Kit surface in the CPU palette. base overrides the palette's main colour.
func _surface(mode: int, energy: float, speed := 0.0, base := Color(0, 0, 0, 0)) -> ShaderMaterial:
	var mat: ShaderMaterial = kit.create_material(kit.Palette.CPU, mode, speed)
	if base.a > 0.0:
		mat.set_shader_parameter("albedo_color", base)
	style.set_emission(mat, energy)
	return mat


func _ready() -> void:
	var pcb := _surface(0, 0.0, 0.0, Color("7A4A36"))
	var trim := _surface(0, 0.0)
	var metal := _surface(2, 0.0, 0.0, Color("8C4332"))
	var bus := _surface(3, 1.4)
	for x in range(-30,32,4):
		for z in range(-26,28,4):
			_tile(floor_tile, Vector3(x,0,z), pcb)
		for s in [-1,1]:
			_tile(wall_tile, Vector3(x,0,28*s), trim)
	for s in [-1,1]:
		for z in range(-26,28,4):
			_tile(wall_tile, Vector3(32*s,0,z), trim).rotation.y = PI/2
			_tile(trace_tile, Vector3(28*s,0,z), bus)
		for z in range(-24,25,8):
			var tower := _tile(pillar_tile, Vector3(30*s,0,z), metal)
			tower.scale.y = 1.6 if z % 16 == 0 else 1.0
			for j in 4:
				block(self, Vector3(s*(34+j*1.5),3,z), Vector3(1,8+j*1.5,4), dark)
				block(self, Vector3(s*(34+j*1.5),7.1+j*0.75,z), Vector3(1,0.2,4), blue)
		_tile(pillar_tile, Vector3(6*s,0,-26), metal).scale.y = 1.6
	block(self, Vector3(0,7.6,-26), Vector3(14,1,2.2), dark)
	block(self, Vector3(0,7,-26), Vector3(12,0.14,2.3), blue)
	label(self,Vector3(0,7.6,-24.8),"CORE  /  01",36).rotation.x = 0
	for i in 4:
		var x := -21.0 + 14.0*i
		_lane("lane_p", i, i, x)
		_lane("lane_e", i*2, i, x-4.5)
		_lane("lane_e", i*2+1, i, x+4.5)
		_pad(i, x)
	# Inset the walkable rectangle past the pillars and northern gate.
	var nav := NavigationMesh.new()
	nav.vertices = PackedVector3Array([Vector3(-28,0,-24),Vector3(28,0,-24),
		Vector3(28,0,26),Vector3(-28,0,26)])
	nav.add_polygon(PackedInt32Array([0,1,2,3]))
	$"../NavigationRegion3D".navigation_mesh = nav


func _lane(group: String, index: int, pair: int, x: float) -> void:
	var wide := group == "lane_p"
	var marker := Marker3D.new()
	marker.name = "%s_%d" % [group,index]
	marker.position = Vector3(x,0.06,-19)
	marker.add_to_group(group)
	marker.add_to_group(marker.name)
	add_child(marker)
	var mat := _surface(1, 0.0, -1.2 if wide else -2.0, Color("6B3B2B"))
	lanes[String(marker.name)] = {"pair":pair, "type":"P" if wide else "E",
		"x":x, "marker":marker, "material":mat}
	for z in range(-18,20,4):
		# Face the arrows south, in the same direction as the incoming work.
		_tile(lanep_tile if wide else lanee_tile, Vector3(x,0,z), mat).rotation.y = PI
	for z in [-21.3,21.3]:
		label(self,Vector3(x,0.08,z),"[P]" if wide else "[E]",46 if wide else 36)
	# A pair of arrowheads for wide lanes, a single head for narrow lanes.
	for j in (2 if wide else 1):
		for s in [-1,1]:
			var line := block(self,Vector3(x+s*0.28,0.09,18.5-j*0.8),Vector3(0.16,0.05,0.96),white if wide else blue)
			line.rotation.y = -s*0.78


func _pad(i: int, x: float) -> void:
	var pad := Area3D.new()
	pad.name = "lane_switch_%d" % i
	pad.add_to_group("lane_switch")
	pad.add_to_group(pad.name)
	pad.position = Vector3(x,0,9)
	pad.collision_layer = 32
	pad.collision_mask = 2
	var hit := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(6,3,5)
	hit.shape = shape
	hit.position.y = 1.4
	pad.add_child(hit)
	block(pad, Vector3(0,0.1,0), Vector3(6,0.12,4.6),white).name = "Rim"
	block(pad, Vector3(0,0.18,0), Vector3(5.7,0.1,4.3),dark)
	label(pad,Vector3(0,0.27,0),"",48).name = "Badge"
	add_child(pad)
	pads.append(pad)
	route(i,"P")


func route(pair: int, selected: String) -> void:
	var pad := pads[pair]
	pad.get_node("Rim").material_override = white if selected == "P" else blue
	pad.get_node("Badge").text = "[P]  »" if selected == "P" else "‹  [E]"
	pad.get_node("Badge").modulate = WHITE if selected == "P" else BLUE
	for lane in lanes.values():
		if lane.pair == pair:
			# The routed lane is the path forward, so only it glows.
			style.set_emission(lane.material, 1.6 if lane.type == selected else 0.0)
