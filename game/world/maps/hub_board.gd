extends Node3D

@export var floor_scene: PackedScene
@export var fog_shader: Shader
# Resolve the helper on the main thread to avoid nested worker script loads.
@onready var kit = load("res://game/world/kit/TileKit.gd")
# Loaded at instantiation (main thread), not as a preload during the threaded map load.
var style: GDScript = load("res://game/world/shaders/ToonStyle.gd")
# v4 hub: dusty green PCB, copper traces, cream silkscreen. Intel blue appears
# only on unlocked chips and the final reveal.
const WHITE := Color("F2E8CF")
const BLUE := Color("0071C5") # Intel blue
const GREEN := Color("4FA3E3") # Readable Intel-blue text for unlocked chip labels.
const GOLD := Color("E3A857")
const MUTED := Color("B9B39C")
var ink: ShaderMaterial = style.make_toon_material(Color("1E2E24"), "hub")
var steel: ShaderMaterial = style.make_toon_material(Color("5E665C"), "hub")
var copper: ShaderMaterial = style.make_toon_material(Color("C97B42"), "hub")
var track: ShaderMaterial = style.make_toon_material(Color("A8683A"), "hub")
# Glowing path marker: the next door to go through. Warm copper, never blue.
var cyan: ShaderMaterial = style.make_toon_material(Color("E3A857"), "hub", true)
# Unlocked chips. The only Intel blue on the board.
var green: ShaderMaterial = style.make_toon_material(style.INTEL_BLUE, "hub", true, 2.2)
var gold: ShaderMaterial = style.make_toon_material(Color("E3A857"), "hub", true)
var reveal: ShaderMaterial = style.make_toon_material(style.INTEL_BLUE, "hub", true, 2.4)
var plates: Array[MeshInstance3D] = []
var underside := Node3D.new()
var cream: ShaderMaterial = style.make_toon_material(WHITE, "hub")
var canvas: ShaderMaterial = style.make_toon_material(Color("AE8963"), "hub")
var fan: Node3D
var arrow: Node3D


func box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material, sides := 0) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	if sides > 0:
		var disc := CylinderMesh.new()
		disc.radial_segments = sides
		disc.rings = 0
		disc.top_radius = size.x * 0.5
		disc.bottom_radius = disc.top_radius
		disc.height = size.y
		item.mesh = disc
	else:
		var block := BoxMesh.new()
		block.size = size
		item.mesh = block
	item.position = pos
	item.material_override = mat
	if size.y < 0.15:
		item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(item)
	return item


func lettering(parent: Node3D, pos: Vector3, caption: String, points: int, tint := WHITE) -> Label3D:
	var text := Label3D.new()
	text.text = caption
	text.font_size = points
	text.pixel_size = 0.032
	text.outline_size = 5
	text.modulate = tint
	text.position = pos
	text.rotation.x = -PI / 2
	text.double_sided = false
	parent.add_child(text)
	return text


func _line(parent: Node3D, a: Vector3, b: Vector3, width: float, mat: Material) -> void:
	var bar := box(parent, (a+b)*0.5, Vector3(width, 0.025, a.distance_to(b)), mat)
	bar.rotation.y = atan2(b.x-a.x, b.z-a.z)


func _boundary(pos: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	var hit := CollisionShape3D.new()
	hit.shape = BoxShape3D.new()
	hit.shape.size = size
	body.add_child(hit)
	add_child(body)


func build() -> void:
	var surface: ShaderMaterial = kit.create_material(kit.Palette.HUB)
	# Keep the repeated etching quieter than the copper routes and waypoint.
	var base: Color = style.get_palette("hub").base
	surface.set_shader_parameter("line_color",base.lerp(WHITE,.34))
	surface.set_shader_parameter("detail_color",base.lerp(Color("C97B42"),.24))
	for x in range(-22, 23, 4):
		for z in range(-18, 19, 4):
			var tile := floor_scene.instantiate()
			tile.position = Vector3(x, 0, z)
			tile.get_node("Surface").material_override = surface
			add_child(tile)
	var nav := NavigationMesh.new()
	nav.vertices = PackedVector3Array([Vector3(-23,0,-19), Vector3(23,0,-19),
		Vector3(23,0,19), Vector3(-23,0,19)])
	nav.add_polygon(PackedInt32Array([0,1,2,3]))
	$NavigationRegion3D.navigation_mesh = nav
	box(self, Vector3(0,-0.45,0), Vector3(48.3,0.48,40.3), steel)
	for sign_x in [-1,1]:
		var s := float(sign_x)
		_boundary(Vector3(s*24,1,0), Vector3(0.3,3,40))
		_boundary(Vector3(0,1,s*20), Vector3(48,3,0.3))
		box(self, Vector3(s*23.8,0.07,0), Vector3(0.16,0.15,40), track)
		box(self, Vector3(0,0.07,s*19.8), Vector3(47.6,0.15,0.16), track)
		for z in [-18.5,18.5]:
			box(self, Vector3(s*22.6,0.08,z), Vector3(1.35,0.17,1.35), copper, 16)
			box(self, Vector3(s*22.6,0.18,z), Vector3(0.83,0.04,0.83), ink, 16)
		# Paired bus traces bend around the chip sockets.
		for i in 4:
			var d := 0.33 * i
			var mat := cyan if i == 0 else track
			var path := [Vector3(0,0.04,-12-d), Vector3(s*(12+d),0.04,-12-d),
				Vector3(s*(14+d),0.04,-10-d), Vector3(s*(14+d),0.04,1),
				Vector3(s*(14+d),0.04,7+d), Vector3(s*(17+d),0.04,10+d), Vector3(s*(17+d),0.04,15)]
			for j in range(1,path.size()):
				_line(self,path[j-1],path[j],0.085,mat)
			_line(self,Vector3(0,0.04,d),Vector3(s*14,0.04,d),0.1,mat)
			_line(self,Vector3(s*(5+d),0.04,7),Vector3(s*(5+d),0.04,16),0.1,mat)
			_line(self,Vector3(s*(5+d),0.04,7),Vector3(s*d,0.04,0),0.1,mat)
			_line(self,Vector3(s*(0.25+d),0.04,0),Vector3(s*(0.25+d),0.04,-12),0.1,mat)
		for i in 9:
			box(self, Vector3(s*(8+i*1.42),0.28,-17.1), Vector3(0.85,0.55,2.35), steel)
			box(self, Vector3(s*(8+i*1.42),0.58,-16.45), Vector3(0.65,0.06,0.32), copper)
		for i in 6:
			box(self, Vector3(s*21.45,0.31,-6+i*2.5), Vector3(1.1,0.62,1.1), steel, 12)
			box(self, Vector3(s*21.45,0.65,-6+i*2.5), Vector3(0.8,0.06,0.8), copper, 12)
	_landmarks()
	_backplate()


func _backplate() -> void:
	underside.name = "Underside"
	underside.rotation.x = PI
	add_child(underside)
	box(underside, Vector3(0,0.72,0), Vector3(47.5,0.1,39.5), ink)
	box(underside, Vector3(0,0.81,-6), Vector3(33,0.12,15), copper)
	box(underside, Vector3(0,0.91,-6), Vector3(32.8,0.12,14.8), ink)
	lettering(underside, Vector3(0,1,-10), "Intel AI PC unlocked", 76)
	for i in 3:
		var x := (i-1)*9.0
		box(underside, Vector3(x,1,-4), Vector3(7,0.12,5), reveal)
		box(underside, Vector3(x,1.1,-4), Vector3(6.8,0.12,4.8), ink)
		lettering(underside, Vector3(x,1.2,-4), ["CPU","GPU","NPU"][i], 52, GREEN)
		for side in [-1,1]:
			_line(underside, Vector3(x,0.83,-6), Vector3(x,0.83,19*side),0.12,track)
	underside.hide()


func station(id: String, pos: Vector3, kind: String, title: String) -> Dictionary:
	var area := Area3D.new()
	area.name = id
	area.position = pos
	area.collision_layer = 32
	area.collision_mask = 2
	add_child(area)
	var hit := CollisionShape3D.new()
	hit.shape = BoxShape3D.new()
	hit.shape.size = Vector3(7,3,6)
	hit.position.y = 1.3
	area.add_child(hit)
	var fog: ShaderMaterial
	var frame: MeshInstance3D
	var y := 0.52
	if kind == "chip":
		for i in 11:
			var d := (i-5)*0.65
			box(area, Vector3(0,0.15,d), Vector3(8.95,0.1,0.3), copper)
			box(area, Vector3(d,0.15,0), Vector3(0.3,0.1,8.95), copper)
		frame = box(area, Vector3(0,0.22,0), Vector3(8,0.32,8), steel)
		fog = ShaderMaterial.new()
		fog.shader = fog_shader
		box(area, Vector3(0,0.4,0), Vector3(7.55,0.16,7.55), fog)
	elif kind == "socket":
		frame = box(area, Vector3(0,0.19,0), Vector3(10,0.28,10), steel, 8)
		box(area, Vector3(0,0.35,0), Vector3(9.45,0.1,9.45), ink, 8)
		for s in [-1,1]:
			var plate := box(area, Vector3(s*1.48,0.48,0), Vector3(2.95,0.14,5.7), steel)
			for i in 3:
				box(plate, Vector3(-s*1.7,0.07,(i-1)*1.52+s*0.35), Vector3(0.65,0.06,0.62), steel)
			plates.append(plate)
		y = 0.68
	else:
		hit.shape.size = Vector3(9.6,3,5.6)
		frame = box(area, Vector3(0,0.16,0), Vector3(10,0.22,5.7), steel)
		box(area, Vector3(0,0.33,0), Vector3(9.75,0.16,5.45), ink)
		for i in 13:
			box(area, Vector3((i-6)*0.65,0.41,2.51), Vector3(0.39,0.12,1.5), copper)
	var label := lettering(area, Vector3(0,y,-0.72), title, 29 if kind == "port" else 42)
	var state := lettering(area, Vector3(0,y,0.71), "", 24, MUTED)
	var pad := {"area":area, "fog":fog, "frame":frame, "label":label, "state":state,
		"open":false, "done":false}
	if kind == "chip":
		_chip(pad, id)
	return pad


func socket_open(open: bool, animate: bool) -> void:
	for plate in plates:
		var target := signf(plate.position.x) * (4.7 if open else 1.48)
		plate.material_override = gold if open else steel
		if animate:
			create_tween().set_trans(Tween.TRANS_CUBIC).tween_property(plate, "position:x", target, 0.65)
		else:
			plate.position.x = target


func _group(parent: Node3D, id: String, pos := Vector3.ZERO) -> Node3D:
	var part := Node3D.new()
	part.name = id
	part.position = pos
	parent.add_child(part)
	return part


func _landmarks() -> void:
	# Keep the tall parts just beyond the walkable board and clear of the camera.
	var towers := _group(self, "Capacitors")
	for side in [-1,1]:
		for i in 5:
			var tower := _group(towers, "Cap%d_%d" % [side,i], Vector3(26*side,0,-5+i*5))
			var h := 4.3 + 2.1*(i%2)
			box(tower,Vector3(0,h/2,0),Vector3(3.8,h,3.8),ink,20)
			box(tower,Vector3(0,h+.06,0),Vector3(3.5,.14,3.5),steel,20)
			for j in 2:
				box(tower,Vector3(0,h+.15,0),Vector3(.11,.04,2.5),cream).rotation.y = j*PI/2
				box(tower,Vector3(0,h-.42-j*.38,0),Vector3(3.9,.18,3.9),copper,20)
		for z in [-9,11]:
			for x in 6:
				box(self,Vector3(side*(3+x*.85),.055,z),Vector3(.58,.025,.11),cream)
	# Vertical memory modules with exposed gold contacts and packages on both sides.
	var ram := _group(self,"RAMBridge",Vector3(0,0,-21))
	for side in [-1,1]:
		var stick := _group(ram,"Bank%d" % side,Vector3(10*side,2.15,0))
		box(stick,Vector3.ZERO,Vector3(18,4.2,.54),steel)
		box(stick,Vector3(0,2.12,0),Vector3(18,.09,.62),cream)
		for i in 8:
			var x := -7.7+2.2*i
			box(stick,Vector3(x,.32,.35),Vector3(1.75,2.4,.4),ink)
			for j in 3:
				box(stick,Vector3(x-.6+.6*j,-1.55,.32),Vector3(.42,.96,.1),copper)
	var battery := _group(self,"BatteryBlock",Vector3(26,1.8,-14))
	box(battery,Vector3.ZERO,Vector3(7,4,11),ink)
	for i in 4:
		box(battery,Vector3(0,2.05,-3.6+i*2.4),Vector3(6.5,.14,2.2),steel)
		box(battery,Vector3(-1.8+i*1.2,2.21,0),Vector3(.94,.15,1.45),gold if i<3 else ink)
	lettering(battery,Vector3(0,2.25,2.5),"BATTERY",30)
	var shell := _group(self,"CoolingFan",Vector3(-26,4,-13))
	box(shell,Vector3.ZERO,Vector3(11,.6,11),ink,32)
	box(shell,Vector3(0,.34,0),Vector3(10.6,.12,10.6),copper,32)
	box(shell,Vector3(0,.43,0),Vector3(10,.12,10),ink,32)
	fan = _group(shell,"Rotor",Vector3(0,.74,0))
	for i in 9:
		var vane := _group(fan,"Vane%d" % i)
		vane.rotation.y = TAU*i/9
		box(vane,Vector3(0,0,2.82),Vector3(1.3,.28,3.8),steel).rotation.y = .29
	box(fan,Vector3(0,.2,0),Vector3(3,.44,3),cream,20)
	box(fan,Vector3(0,.48,0),Vector3(1.9,.16,1.9),copper,16)
	arrow = _group(self,"Waypoint")
	for s in [-1,1]:
		box(arrow,Vector3(.52*s,0,0),Vector3(.42,.22,1.54),gold).rotation.y = -s*.78
	box(arrow,Vector3(0,0,-.71),Vector3(.44,.22,1.65),gold)


func _chip(pad: Dictionary, id: String) -> void:
	var area: Area3D = pad.area
	var building := _group(area, "ChipBuilding", Vector3(0,0,-2.1))
	_boundary(area.position + Vector3(0,1.1,-2.2),Vector3(7.4,2.2,3.35))
	box(building,Vector3(0,1.23,0),Vector3(7.1,1.56,3.2),ink)
	box(building,Vector3(0,2.05,0),Vector3(6.8,.16,3),steel)
	for side in [-1,1]:
		for j in 4:
			box(building,Vector3(side*(1.62+.47*j),1.28,1.61),Vector3(.25,1.37,.24),copper)
	pad.door = box(building,Vector3(0,1.21,1.63),Vector3(2.2,1.52,.13),gold)
	var tarp := _group(building,"tarp_"+id)
	pad.tarp = tarp
	# A ridged canvas roof with overhanging scallops and tie-down straps.
	box(tarp,Vector3(0,2.19,0),Vector3(7.54,.19,3.64),canvas)
	for i in 13:
		var drop := 1.54 + .18*sin(i*1.8)
		box(tarp,Vector3((i-6)*.58,2.22-drop/2,1.81),Vector3(.59,drop,.15),canvas).rotation.x = -.09
	for side in [-1,1]:
		box(tarp,Vector3(side*3.68,1.41,0),Vector3(.19,1.63,3.62),canvas)
		box(tarp,Vector3(side*2.63,2.32,0),Vector3(.2,.08,3.76),ink)
		box(tarp,Vector3(side*2.63,1.46,1.96),Vector3(.2,1.8,.12),ink)
	pad.label.position = Vector3(0,2.4,-2.1)
	pad.state.position.z = 2.19
	pad.fuse = []
	var end := Vector3.ZERO
	var along := area.position.direction_to(end)
	var distance := area.position.length() - 9.45
	for i in 12:
		var part := box(self,area.position+along*(4.52+distance*(i+.5)/12)+Vector3.UP*.12,
				Vector3(.44,.085,distance*.071),copper)
		part.rotation.y = atan2(along.x,along.z)
		pad.fuse.append(part)


func terminal(id: String, x: float) -> Area3D:
	var area := Area3D.new()
	area.name = id
	area.position = Vector3(x,0,8.6)
	area.collision_layer = 32
	area.collision_mask = 2
	add_child(area)
	var hit := CollisionShape3D.new()
	hit.shape = BoxShape3D.new()
	hit.shape.size = Vector3(6,3,5)
	hit.position.y = 1.35
	area.add_child(hit)
	_boundary(area.position + Vector3(0,1,-1.52),Vector3(4.5,2,1.6))
	box(area,Vector3(0,.13,0),Vector3(6,.24,4.5),ink)
	box(area,Vector3(0,.32,-1),Vector3(4.2,.3,1.9),gold)
	if id == "workshop_terminal":
		var panel := _group(area,"VideoCall",Vector3(0,1.7,-1.35))
		panel.rotation.x = -.73
		box(panel,Vector3.ZERO,Vector3(4.6,2.7,.24),copper)
		box(panel,Vector3(0,0,.14),Vector3(4.35,2.45,.08),ink)
		lettering(panel,Vector3(0,.27,.2),"RAVI",35).rotation.x = 0
		for i in 9:
			box(panel,Vector3((i-4)*.28,-.68,.21),Vector3(.14,.18+.34*absf(sin(i)),.04),gold)
		lettering(area,Vector3(0,.32,1),"WORKSHOP",26)
	else:
		for i in 3:
			var card := _group(area,"Card%d" % i,Vector3((i-1)*1.12,1.42,-1))
			card.rotation = Vector3(-.74,0,(1-i)*.2)
			box(card,Vector3.ZERO,Vector3(1.13,1.84,.15),cream)
			box(card,Vector3(0,0,.11),Vector3(.93,1.61,.12),copper)
			box(card,Vector3(0,0,.21),Vector3(.5,.5,.09),gold).rotation.z = PI/4
		lettering(area,Vector3(0,.32,1),"POWER CARDS",24).name = "Count"
	return area
