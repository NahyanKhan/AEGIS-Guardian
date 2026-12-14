extends Node3D

const GOLD := Color("ffe329")
const CYAN := Color("15f5df")
const ZONES := ["N", "NE", "SE", "S", "SW", "NW"]

var _box := BoxMesh.new()
var _dark := _material(Color("21232d"))
var _steel := _material(Color("494c55"))
var _gold := _material(GOLD, 2.1)
var _cyan := _material(CYAN, 1.8)
var _manager: Node
var _hud: Label
var _hud_clock := 0.0
var _points: Array[Node3D] = []


func _ready() -> void:
	_build_ground()
	_build_skyline()
	for i in 8:
		var angle := (i + 0.5) * TAU / 8
		var pos := Vector3(0, 0, -15).rotated(Vector3.UP, angle)
		var pillar := _solid(self, "Cover%d" % (i + 1), pos, Vector3(4, 3.2, 2), _dark)
		pillar.rotation.y = angle
		_block(pillar, Vector3(0, 3.2, 0), Vector3(4.1, 0.16, 2.1), _steel)
		_block(pillar, Vector3(0, 3.29, 0.86), Vector3(3.9, 0.06, 0.2), _gold)
		for x in [-1.7, 1.7]:
			_block(pillar, Vector3(x, 1.9, 1.01), Vector3(0.18, 2.8, 0.08), _gold)
		_block(pillar, Vector3(0, 0.55, 0), Vector3(4.06, 0.4, 2.06), _steel)
	_build_target($RelayCore, true)
	_build_target($PowerNodeA, false)
	_build_target($PowerNodeB, false)
	for zone in ZONES:
		var marker: Node3D = get_node("Spawn_" + zone)
		_points.append(marker)
		_ring(self, marker.position - Vector3.UP * 0.96, 2.4, 0.11, _gold)
	_manager = get_node_or_null("/root/MissionManager")
	var player := get_node_or_null("Player")
	if player:
		var camera := player.get_node_or_null("CameraPivot/SpringArm3D/Camera3D") as Camera3D
		if camera:
			camera.make_current()
	elif not get_tree().get_first_node_in_group("player"):
		_setup_overview()


func _material(color: Color, emission := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	if emission > 0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = emission
	return material


func _mesh(parent: Node3D, geometry: Mesh, pos: Vector3, material: Material) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.mesh = geometry
	visual.material_override = material
	visual.position = pos
	if material == _cyan or material == _gold:
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(visual)
	return visual


func _block(parent: Node3D, pos: Vector3, size: Vector3, material: Material) -> void:
	_mesh(parent, _box, pos, material).scale = size


func _solid(parent: Node3D, label: String, base: Vector3, size: Vector3, material: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = label
	body.position = base
	parent.add_child(body)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	collision.position.y = size.y / 2
	body.add_child(collision)
	_block(body, collision.position, size, material)
	return body


func _ring(parent: Node3D, pos: Vector3, radius: float, width: float, material: Material) -> MeshInstance3D:
	var ring := TorusMesh.new()
	ring.outer_radius = radius
	ring.inner_radius = radius - width
	ring.rings = 48
	ring.ring_segments = 6
	return _mesh(parent, ring, pos, material)


func _build_ground() -> void:
	var grid := ShaderMaterial.new()
	grid.shader = Shader.new()
	grid.shader.code = """
shader_type spatial;
void fragment() {
	vec2 p = (UV - 0.5) * 80.0;
	vec2 tiles = p / 4.0;
	vec2 edge = abs(fract(tiles - 0.5) - 0.5) / fwidth(tiles);
	float seam = 1.0 - smoothstep(0.2, 1.1, min(edge.x, edge.y));
	float lane = step(min(abs(p.x), abs(p.y)), 3.0);
	float plaza = 1.0 - step(10.0, length(p));
	ALBEDO = vec3(0.014, 0.016, 0.021) + vec3(0.014 * lane + 0.015 * plaza + 0.024 * seam);
	SPECULAR = 0.12;
	ROUGHNESS = 0.86;
}
"""
	_solid(self, "Ground", Vector3.DOWN, Vector3(80, 1, 80), grid)
	_ring(self, Vector3.UP * 0.04, 10, 0.12, _cyan)
	for i in 4:
		var route := Node3D.new()
		route.rotation.y = i * PI / 2
		add_child(route)
		for side in [-1, 1]:
			_block(route, Vector3(side * 3, 0.02, 18), Vector3(0.10, 0.035, 15), _steel)
			for tick in 5:
				_block(route, Vector3(side * 3, 0.05, 11 + tick * 3), Vector3(0.16, 0.04, 1.35), _gold)
		_solid(route, "Boundary", Vector3(0, 0, 39.5), Vector3(80, 2, 1), _dark)


func _build_skyline() -> void:
	var windows: Array[Transform3D] = []
	for side in 4:
		var street := Node3D.new()
		street.rotation.y = side * PI / 2
		add_child(street)
		for i in 9:
			var height := 7.0 + float((i * 7 + side * 3) % 14)
			if side == 2:
				height *= 0.25
			var base := Vector3((i - 4) * 8, 0, -37)
			var tower := _solid(street, "Tower%d" % i, base, Vector3(7.4, height, 6), _dark)
			var accent := _gold if (i + side) % 3 == 0 else _cyan
			_block(tower, Vector3(0, height, 2.9), Vector3(7.45, 0.18, 0.3), accent)
			_block(tower, Vector3(0, height, -1), Vector3(5.4, 0.5, 2.6), _steel)
			_block(tower, Vector3(-2.9, height, 0), Vector3(0.22, 0.16, 6), accent)
			_block(tower, Vector3(-2.9, height / 2, 3), Vector3(0.22, height, 0.14), accent)
			for floor_index in int(height / 1.5):
				var pos := Vector3(0.4, 1.0 + floor_index * 1.5, 3.04)
				var strip := Transform3D(Basis.from_scale(Vector3(5, 0.22, 0.08)), pos)
				windows.append(street.transform * tower.transform * strip)
	var facade := MultiMeshInstance3D.new()
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = _box
	batch.instance_count = windows.size()
	for i in windows.size():
		batch.set_instance_transform(i, windows[i])
	facade.multimesh = batch
	facade.material_override = _material(Color("9dbcc3"), 0.55)
	facade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(facade)


func _build_target(target: Node3D, central: bool) -> void:
	var accent := _gold if central else _cyan
	var size := 5.0 if central else 3.5
	_solid(target, "Plinth", Vector3.ZERO, Vector3(size, 1.4, size), _steel)
	var beacon := Node3D.new()
	beacon.name = "Beacon"
	target.add_child(beacon)
	_block(beacon, Vector3.UP * 1.42, Vector3(size, 0.12, size), accent)
	_block(target, Vector3.UP * 1.55, Vector3(size - 0.5, 0.2, size - 0.5), _dark)
	_ring(beacon, Vector3.UP * 0.08, size * 0.83, 0.22, accent)
	var crystal := CylinderMesh.new()
	crystal.radial_segments = 5
	crystal.top_radius = 0.0
	crystal.bottom_radius = 1.5
	crystal.height = 2.7
	for half in [-1, 1]:
		var facet := _mesh(beacon, crystal, Vector3.UP * (4.4 + half * 1.35), accent)
		facet.rotation.z = PI if half < 0 else 0.0
	var halo := _ring(beacon, Vector3.UP * 4.4, 2.5, 0.14, accent)
	halo.rotation.z = 0.4
	if not central:
		halo.rotation.z = -0.6


func _setup_overview() -> void:
	var camera := Camera3D.new()
	camera.position = Vector3(0, 68, 46)
	camera.fov = 54
	add_child(camera)
	camera.look_at(Vector3(0, 0, 6))
	camera.current = true
	var overlay := CanvasLayer.new()
	add_child(overlay)
	var panel := PanelContainer.new()
	panel.position = Vector2(24, 24)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("090b11ed")
	style.border_color = GOLD
	style.border_width_left = 4
	style.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", style)
	overlay.add_child(panel)
	var stack := VBoxContainer.new()
	panel.add_child(stack)
	var title := Label.new()
	title.text = "AEGIS    /    CIVIC PLAZA"
	title.add_theme_color_override("font_color", GOLD)
	title.add_theme_font_size_override("font_size", 20)
	stack.add_child(title)
	_hud = Label.new()
	_hud.add_theme_font_size_override("font_size", 17)
	stack.add_child(_hud)
	var controls := Label.new()
	var esc := "Pause" if has_meta("managed") else "Quit"
	controls.text = "1  2  3   Select mission     K   Defeat enemy     J   Damage     Esc   " + esc
	controls.add_theme_color_override("font_color", CYAN)
	stack.add_child(controls)


func _process(delta: float) -> void:
	$RelayCore/Beacon.rotate_y(delta * 0.45)
	if not _hud:
		return
	_hud_clock -= delta
	if _hud_clock > 0:
		return
	_hud_clock = 0.1
	if not _manager or not _manager.has_method("get_active_mission_state"):
		_hud.text = "MissionManager unavailable"
		return
	var info: Dictionary = _manager.call("get_active_mission_state")
	var status := "%d FPS     /     %s" % [Engine.get_frames_per_second(), info.state]
	if info.mission_id == 0:
		_hud.text = status + "\n1   Signal Breach     2   Blackout Sabotage     3   Guardian Protocol"
	else:
		_hud.text = "%s     /     %ds\n%02d   %s     •     Wave %d/%d\n%s" % [
			status, ceili(info.seconds_left), info.mission_id, info.title,
			info.wave_index, info.total_waves, info.objective_text,
		]


func _unhandled_input(event: InputEvent) -> void:
	if not _hud or not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_1, KEY_2, KEY_3:
			if not _manager or not _manager.has_method("start_mission"):
				return
			_manager.call("start_mission", event.keycode - KEY_1 + 1, _points, $RelayCore)
		KEY_K:
			if _manager and _manager.has_method("notify_enemy_defeated"):
				_manager.call("notify_enemy_defeated")
		KEY_J:
			if _manager and _manager.has_method("damage_objective"):
				_manager.call("damage_objective", 25.0)
		KEY_ESCAPE:
			if not has_meta("managed"):
				get_tree().quit()


func _exit_tree() -> void:
	if not has_meta("managed") and is_instance_valid(_manager) and _manager.has_method("abort_mission"):
		_manager.call("abort_mission")
