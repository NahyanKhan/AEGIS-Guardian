# Reuse the CPU kit's tile placement and materials only.
extends "res://game/world/maps/core_layout.gd"

var ember := paint(Color("E85D2A"), 1.4)
var ice := paint(Color("4CC9F0"), 1.2)
var basalt := paint(Color("3A3335"))
var steel := paint(Color("5C5552"))
var south: Array[MeshInstance3D] = []


func palette_name() -> String:
	return "thermal"


func _ready() -> void:
	var pcb: ShaderMaterial = kit.create_material(kit.Palette.THERMAL)
	var metal: ShaderMaterial = kit.create_material(kit.Palette.THERMAL, 2)
	var pipe: ShaderMaterial = kit.create_material(kit.Palette.THERMAL, 3, 1.2)
	style.set_emission(pipe, 1.3) # Coolant lines glow: they lead to the fans.
	for x in range(-24, 25, 4):
		for z in range(-22, 23, 4):
			_tile(floor_tile, Vector3(x, 0, z), pcb)
		_tile(wall_tile, Vector3(x, 0, -24), metal)
		south.append(_tile(wall_tile, Vector3(x, 0, 24), metal).get_node("Surface"))
		for j in 3:
			var at := Vector3(x + j - 1, 3.5, -26)
			block(self, at, Vector3(0.52, 7, 3), basalt)
			block(self, at + Vector3(0, 1.8, 1.52), Vector3(0.18, 3, 0.06), ember)
	for side in [-1, 1]:
		for z in range(-22, 23, 4):
			_tile(wall_tile, Vector3(26 * side, 0, z), metal).rotation.y = PI / 2
			_tile(pillar_tile, Vector3(28 * side, 0, z), metal)
			for offset in [-1, 1]:
				_tile(trace_tile, Vector3(side * 15 + offset * 0.6, 0, z), pipe)
				block(self, Vector3(side * 26.8, 4, z + offset), Vector3(0.6, 8, 0.52), basalt)
				block(self, Vector3(side * 26.46, 4, z + offset), Vector3(0.08, 7, 0.18), ember)
		for x in range(2, 23, 4):
			_tile(trace_tile, Vector3(side * x, 0.012, -12), pipe).rotation.y = PI / 2
		for z in range(-22, 23, 4):
			_tile(trace_tile, Vector3(side * 0.6, 0, z), pipe)
	block(self, Vector3(0, 5, -24), Vector3(16, 2.5, 0.5), basalt)
	label(self, Vector3(0, 5, -23.7), "EXHAUST   /   BAY", 40).rotation.x = 0
	var nav := NavigationMesh.new()
	nav.vertices = PackedVector3Array([Vector3(-25,0,-23),Vector3(25,0,-23),
		Vector3(25,0,23),Vector3(-25,0,23)])
	nav.add_polygon(PackedInt32Array([0,1,2,3]))
	$"../NavigationRegion3D".navigation_mesh = nav
	for i in 3:
		_build_fan(get_node("../fan_node_%d" % i), i)


func _disc(parent: Node3D, radius: float, y: float, mat: Material) -> MeshInstance3D:
	var disc := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = radius
	cylinder.bottom_radius = radius
	cylinder.height = 0.045
	cylinder.radial_segments = 40
	cylinder.rings = 1
	disc.mesh = cylinder
	disc.position.y = y
	disc.material_override = mat
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(disc)
	return disc


func _build_fan(fan: Area3D, index: int) -> void:
	_disc(fan, 4.2, 0.06, steel)
	_disc(fan, 4.02, 0.09, ember).name = "Ring"
	_disc(fan, 3.79, 0.12, basalt)
	var rotor := Node3D.new()
	rotor.name = "Rotor"
	fan.add_child(rotor)
	for i in 9:
		var bearing := Node3D.new()
		rotor.add_child(bearing)
		bearing.rotation.y = TAU * i / 9
		var blade := block(bearing, Vector3(0, 0.2, 2), Vector3(0.83, 0.09, 2.78), steel)
		blade.rotation.y = 0.28
		block(blade, Vector3(0, 0.06, 1.2), Vector3(0.76, 0.04, 0.13), white)
	_disc(fan, 1.04, 0.29, ember).name = "Hub"
	_disc(fan, 0.87, 0.32, basalt)
	label(fan, Vector3(0, 0.36, 0), "%02d" % (index + 1), 30)
	var badge := label(fan, Vector3(0, 3.0, -3.6), "", 36)
	badge.name = "Badge"
	badge.pixel_size = 0.021
	badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	badge.rotation = Vector3.ZERO


func set_fan(fan: Area3D, index: int, running: bool) -> void:
	var accent := ice if running else ember
	fan.get_node("Ring").material_override = accent
	fan.get_node("Hub").material_override = accent
	var badge: Label3D = fan.get_node("Badge")
	badge.text = "FAN %d/3  [COOLING]" % (index + 1) if running else "[FAN %d/3 — STALLED (F)]" % (index + 1)
	badge.modulate = Color("4CC9F0") if running else Color("ffbf79")
