extends Node3D

const STYLE := preload("res://game/world/shaders/ToonStyle.gd")
const INK := "192338"
const PAPER := "ffeac0"
const GOLD := "ffb339"
const RUST := "bf5235"
const TEAL := "208b86"
const BLUE := "0071c5"
const CYAN := "55eaff"
var street: Node3D
var shop: Node3D
var room: Node3D
var arjun: Node3D
var ravi: Node3D
var cab: Node3D
var lid: Node3D
var vents: Node3D
var dust: Node3D
var screen: Node3D
var glitch: Node3D
var byte: Node3D
var pixels: Node3D
var robot: Node3D
var _palette := "cpu"
var _materials := {}
var _box := BoxMesh.new()
var _ball := SphereMesh.new()


func _ready() -> void:
	_ball.radial_segments = 12
	_ball.rings = 6
	street = group(self, "MarketRoad")
	shop = group(self, "ScrapShop")
	room = group(self, "Bedroom")
	arjun = person(self, "Arjun", GOLD)
	_street()
	_shop()
	_palette = "npu"
	_room()


func group(parent: Node3D, title: String, at := Vector3.ZERO) -> Node3D:
	var node := Node3D.new()
	node.name = title
	parent.add_child(node)
	node.position = at
	return node


func prop(parent: Node3D, pos: Vector3, dimensions: Vector3, color: String, mesh: Mesh = null, outline := false, glow := false) -> MeshInstance3D:
	var key := _palette + color + str(outline) + str(glow)
	if not _materials.has(key):
		var mat := STYLE.make_toon_material(Color(color), _palette, glow)
		if outline:
			mat.next_pass = STYLE.make_outline_material(0.009)
		_materials[key] = mat
	var item := MeshInstance3D.new()
	item.mesh = mesh if mesh else _box
	item.material_override = _materials[key]
	item.position = pos
	item.scale = dimensions
	if glow or dimensions.length() < 0.18:
		item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(item)
	return item


func sign_text(parent: Node3D, at: Vector3, words: String, size: float, color := PAPER) -> void:
	var label := Label3D.new()
	label.text = words
	label.position = at
	label.font_size = 80
	label.pixel_size = size / 80.0
	label.modulate = Color(color)
	label.outline_size = 3
	parent.add_child(label)


func person(parent: Node3D, title: String, shirt: String, elder := false) -> Node3D:
	var actor := group(parent, title)
	var skin := "b76c45" if elder else "ce8050"
	var hair := "d4cec2" if elder else "261e2b"
	var head := group(actor, "Head", Vector3(0, 1.62, 0))
	prop(head, Vector3.ZERO, Vector3(.55,.62,.5), skin, _ball, true)
	prop(head, Vector3(0,.16,-.04), Vector3(.6,.39,.54), hair, _ball, true)
	prop(head, Vector3(0,-.055,.245), Vector3(.083,.094,.087), skin, _ball)
	prop(head, Vector3(0,-.145,.208), Vector3(.115,.019,.026), INK)
	for side in [-1,1]:
		prop(head, Vector3(side*.264,0,0), Vector3(.095,.155,.11), skin, _ball)
		prop(head, Vector3(side*.108,.011,.222), Vector3(.041,.064,.03), INK, _ball)
		prop(head, Vector3(side*.109,.07,.215), Vector3(.106,.022,.028), INK).rotation.z = side*.11
		if elder:
			var lens := TorusMesh.new()
			lens.inner_radius = .076
			lens.outer_radius = .09
			lens.rings = 16
			lens.ring_segments = 6
			prop(head, Vector3(side*.11,-.044,.26), Vector3.ONE, INK, lens).rotation.x = PI/2
			prop(head, Vector3(side*.057,-.101,.239), Vector3(.15,.062,.077), hair, _ball).rotation.z = -side*.24
		else:
			prop(head, Vector3(side*.137,.17,.13), Vector3(.30,.22,.21), hair, _ball).rotation.z = side*.3
		var leg := group(actor, "Leg%d" % side, Vector3(.136*side,.82,0))
		prop(leg, Vector3(0,-.36,0), Vector3(.2,.71,.23), "30415c", null, true)
		prop(leg, Vector3(0,-.73,.05), Vector3(.225,.158,.35), INK, null, true)
		var arm := group(actor, "Arm%d" % side, Vector3(.302*side,1.26,0))
		prop(arm, Vector3(0,-.11,0), Vector3(.167,.32,.25), shirt, null, true)
		prop(arm, Vector3(0,-.39,.012), Vector3(.138,.33,.16), skin)
		prop(arm, Vector3(0,-.55,.02), Vector3(.17,.2,.18), skin, _ball)
	prop(actor, Vector3(0,1.045,0), Vector3(.52,.62,.365), shirt, null, true)
	prop(actor, Vector3(0,1.375,0), Vector3(.19,.15,.19), skin)
	if elder:
		prop(head, Vector3(0,-.035,.266), Vector3(.07,.014,.015), INK)
		prop(actor, Vector3(0,1,.19), Vector3(.42,.53,.05), "684033")
		prop(actor, Vector3(.1,1.09,.225), Vector3(.125,.13,.02), RUST)
	else:
		prop(actor, Vector3(0,1.16,-.24), Vector3(.5,.62,.28), TEAL, null, true)
		for side in [-1,1]:
			prop(actor, Vector3(side*.175,1.17,.194), Vector3(.065,.37,.03), INK)
	return actor


func walk(actor: Node3D, phase: float, amount: float) -> void:
	for side in [-1,1]:
		var angle: float = sin(phase) * amount * side
		actor.get_node("Leg%d" % side).rotation.x = angle
		actor.get_node("Arm%d" % side).rotation.x = -angle


func _rickshaw(x: float, z: float) -> Node3D:
	var auto := group(street, "Auto", Vector3(x,0,z))
	prop(auto, Vector3(0,.68,0), Vector3(2.6,.79,1.44), TEAL, null, true)
	prop(auto, Vector3(.96,1.21,0), Vector3(.66,.65,1.39), GOLD)
	prop(auto, Vector3(0,1.98,0), Vector3(2.6,.26,1.56), GOLD, null, true)
	prop(auto, Vector3(-1.1,1.41,0), Vector3(.28,.96,1.4), INK)
	for end in [-1,1]:
		prop(auto, Vector3(end*1.14,1.43,0), Vector3(.12,.94,1.39), INK)
		prop(auto, Vector3(-.81,.35,end*.69), Vector3(.72,.72,.3), INK, _ball)
		prop(auto, Vector3(-.81,.35,end*.82), Vector3(.3,.3,.08), PAPER, _ball)
	prop(auto, Vector3(1.18,.35,0), Vector3(.74,.74,.38), INK, _ball)
	prop(auto, Vector3(1.31,.85,0), Vector3(.12,.28,.28), PAPER, _ball)
	return auto


func _street() -> void:
	# Re-dress NeonCityArena's repeated tower bays and dashed lane edges without its gameplay.
	prop(street, Vector3(0,-.13,0), Vector3(84,.25,48), "73535a")
	prop(street, Vector3(0,.025,0), Vector3(70,.06,4), "cb9061")
	for i in range(-4,5):
		var x := i * 8.0
		var h := 7.0 + float(((i+4)*7)%14)
		prop(street, Vector3(x,h/2,-14), Vector3(7.4,h,6), [RUST,"cc875b","96515b"][posmod(i,3)])
		for j in 4:
			prop(street, Vector3(x,2+j*1.55,-10.97), Vector3(6.2,.85,.12), INK)
			for k in 3:
				prop(street, Vector3(x+2*k-2,2+j*1.55,-10.88), Vector3(1.35,.59,.05), "edac69")
		prop(street, Vector3(x,.005,4.4), Vector3(4,.02,.12), PAPER)
	cab = _rickshaw(-8,3.2)
	_rickshaw(4,-3.3).rotation.y = PI
	var ad := group(street, "Billboard", Vector3(-5,5,-5))
	for side in [-1,1]:
		prop(ad, Vector3(side*2,-2.5,0), Vector3(.19,5,.2), INK)
	prop(ad, Vector3.ZERO, Vector3(8.6,3.45,.3), PAPER, null, true)
	prop(ad, Vector3(0,0,.17), Vector3(8.35,3.2,.08), "183451")
	sign_text(ad, Vector3(0,.55,.23), "Ultimate AI Laptop", .69)
	sign_text(ad, Vector3(0,-.62,.23), "₹1,99,999", 1.02, GOLD)
	var stall := group(street, "Chai", Vector3(1.6,0,-3.7))
	prop(stall, Vector3(0,.66,0), Vector3(3,1.3,1.2), TEAL)
	for side in [-1,1]:
		prop(stall, Vector3(1.44*side,1.55,0), Vector3(.09,3.1,.11), INK)
	for i in 10:
		prop(stall, Vector3(-1.53+.34*i,3,0), Vector3(.34,.25,2), RUST if i%2 else PAPER).rotation.x = .14
	prop(stall, Vector3(0,2.52,.7), Vector3(2,.53,.05), TEAL)
	sign_text(stall, Vector3(0,2.52,.74), "C H A I", .34)
	for i in 5:
		prop(stall, Vector3(-.9+i*.36,1.47,0), Vector3(.24,.35,.25), PAPER)
	for i in 3:
		var extra := person(street, "Walker%d" % i, [TEAL,RUST,PAPER][i])
		extra.position = Vector3(0,.06,-1.3)
		extra.rotation.y = -PI/2


func _desk(parent: Node3D) -> void:
	prop(parent, Vector3(0,-.1,0), Vector3(16,.2,14), "56353a")
	prop(parent, Vector3(0,2.5,-3.2), Vector3(16,5,.18), "533e45" if parent == shop else "262448")
	prop(parent, Vector3(0,.93,0), Vector3(4.8,.15,1.65), "a65c36", null, true)
	for side in [-1,1]:
		prop(parent, Vector3(side*2.2,.45,0), Vector3(.17,.92,1.42), INK)


func _shop() -> void:
	_desk(shop)
	ravi = person(shop, "Ravi", "7cc7bc", true)
	ravi.scale = Vector3.ONE * 1.13
	ravi.position = Vector3(1,0,-1.16)
	prop(shop, Vector3(0,1.45,-3.07), Vector3(1.9,2.9,.12), "965a3c")
	prop(shop, Vector3(0,1.38,-2.98), Vector3(1.65,2.76,.08), INK)
	sign_text(shop, Vector3(0,2.53,-2.91), "STOCK", .19)
	sign_text(shop, Vector3(0,3.47,-3), "RAVI   •   REPAIRS", .3, GOLD)
	for side in [-1,1]:
		for row in 3:
			prop(shop, Vector3(3.25*side,.25+row*1.2,-2.28), Vector3(3.8,.12,1.5), "a86c40")
			for column in 3:
				var monitor := group(shop, "CRT", Vector3(side*(2.1+1.19*column),.82+row*1.2,-2.28))
				monitor.rotation.y = -side*.13*(column+1)
				prop(monitor, Vector3.ZERO, Vector3(1.05,.94,.92), "bba078", null, true)
				prop(monitor, Vector3(0,.06,.47), Vector3(.91,.68,.12), INK)
				prop(monitor, Vector3(.36,-.36,.47), Vector3(.08,.04,.04), GOLD)
		for i in 3:
			var wire := TorusMesh.new()
			wire.rings = 24
			wire.ring_segments = 5
			var cord := prop(shop, Vector3(side*(1.48+.13*i),1.05,.25), Vector3(.39,.18,.28), INK if i%2 else RUST, wire)
			cord.rotation = Vector3(.18*i,.75*i,.13)
	for i in 3:
		var keys := group(shop, "Keyboard", Vector3(-1.68,1.07+.1*i,-.21))
		keys.rotation.y = .14*i
		prop(keys, Vector3.ZERO, Vector3(1.14,.085,.43), INK)
		for j in 4:
			prop(keys, Vector3(0,.049,j*.085-.14), Vector3(1,.026,.06), PAPER)
	prop(shop, Vector3(1.86,1.32,-.2), Vector3(.93,.64,.35), RUST, null, true)
	for i in 6:
		prop(shop, Vector3(1.7,1.18+.06*i,0), Vector3(.44,.025,.04), INK)
	prop(shop, Vector3(2.1,1.33,.01), Vector3(.19,.19,.1), GOLD, _ball)
	prop(shop, Vector3(2.1,1.96,-.3), Vector3(.02,.8,.02), PAPER).rotation.z = -.26
	prop(shop, Vector3(0,1.13,0), Vector3(1.95,.25,1.3), "61372b", null, true)
	lid = group(shop, "HingedLid", Vector3(0,1.26,-.65))
	prop(lid, Vector3(0,.11,.65), Vector3(1.95,.22,1.3), "885139", null, true)
	for side in [-1,1]:
		prop(lid, Vector3(.65*side,.23,.65), Vector3(.12,.035,1.31), "422937")
		prop(shop, Vector3(.65*side,1.19,.67), Vector3(.14,.16,.05), GOLD)
	prop(shop, Vector3(0,1.31,0), Vector3(1.63,.09,1.06), INK, null, true)
	prop(shop, Vector3(0,1.36,0), Vector3(.3,.012,.22), "859198")
	vents = group(shop, "Vents")
	for i in 14:
		prop(vents, Vector3(-.52+.08*i,1.31,.536), Vector3(.047,.048,.016), BLUE, null, false, true)
	dust = group(shop, "Dust")
	for i in 44:
		prop(dust, Vector3.ZERO, Vector3.ONE * (.009+.004*(i%4)), PAPER)


func _room() -> void:
	_desk(room)
	prop(room, Vector3(-2.2,2.6,-3), Vector3(3,2.9,.1), "151a39")
	for i in 18:
		prop(room, Vector3(-3.55+fmod(i*.79,2.65),1.39+fmod(i*1.33,2.44),-2.93), Vector3.ONE*.024, PAPER, null, false, true)
	prop(room, Vector3(-2.2,2.6,-2.89), Vector3(.09,3,.1), INK)
	for i in 5:
		prop(room, Vector3(1.75,1.08+.136*i,-.27), Vector3(.76,.12,.69), TEAL if i%2 else RUST).rotation.y = i*.12
	prop(room, Vector3(0,1.06,0), Vector3(1.65,.105,1.02), INK, null, true)
	for i in 4:
		prop(room, Vector3(0,1.12,-.34+.13*i), Vector3(1.42,.02,.09), "455c76")
	screen = group(room, "LaptopHinge", Vector3(0,1.14,-.51))
	prop(screen, Vector3(0,.51,0), Vector3(1.65,1.02,.06), INK, null, true)
	prop(screen, Vector3(0,.51,.034), Vector3(1.51,.89,.02), "063763", null, false, true)
	for i in 5:
		prop(screen, Vector3(-.42,.78-.055*i,.048), Vector3(.28+.12*(i%3),.012,.004), CYAN, null, false, true)
	glitch = group(screen, "Glitch")
	for i in 14:
		prop(glitch, Vector3(0,.13+.056*i,.05), Vector3(.25+.13*(i%6),.025,.01), CYAN if i%3 else "ee56ad", null, false, true)
	byte = group(room, "BYTE")
	prop(byte, Vector3.ZERO, Vector3.ONE*.67, "162e52", _ball, true)
	var halo := TorusMesh.new()
	halo.inner_radius = .445
	halo.outer_radius = .481
	halo.rings = 32
	halo.ring_segments = 6
	prop(byte, Vector3.ZERO, Vector3.ONE, BLUE, halo, false, true).rotation.x = PI/2
	for side in [-1,1]:
		prop(byte, Vector3(side*.115,.051,.312), Vector3(.062,.132,.056), CYAN, _ball, false, true)
		prop(byte, Vector3(side*.043,-.09,.32), Vector3(.11,.029,.025), CYAN, null, false, true).rotation.z = side*.45
	pixels = group(room, "Vortex")
	for i in 88:
		prop(pixels, Vector3.ZERO, Vector3.ONE*(.028+.014*(i%4)), CYAN if i%4 else BLUE, null, false, true)
	robot = preload("res://game/characters/CharacterVisual.tscn").instantiate()
	room.add_child(robot)
	robot.rotation.y = PI
	robot.hide()
