extends Node3D

const KIT := preload("res://game/world/kit/TileKit.gd")
const PIECES := ["Floor", "Wall", "LaneP", "LaneE", "Pillar", "Trace"]
const HEADINGS := ["FLOOR", "WALL", "P-LANE", "E-LANE", "PILLAR", "TRACE", "WIRE"]
const THEMES := ["Hub", "Core Complex", "Render Forge", "Neural Vault", "Final Showdown", "Thermal Meltdown"]
const COLORS := ["00c7fd", "dceeff", "00f0ff", "bb78ff", "f5c400", "ff5a1f"]
const INK := Color("e5efff")
const MUTED := Color("829ab9")
var _camera := Camera3D.new()
var _overlay := CanvasLayer.new()
var _fps := Label.new()
var _elapsed := 0.0


func _ready() -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("060c16")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("c3d6f8")
	env.ambient_light_energy = 0.65
	env.glow_enabled = true
	env.glow_intensity = 0.38
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-49, 32, 0)
	sun.light_energy = 1.35
	add_child(sun)
	add_child(_camera)
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 39.5
	_camera.position = Vector3(0, 64, 48)
	_camera.look_at(Vector3.ZERO)
	_camera.make_current()
	for i in THEMES.size():
		var row := Node3D.new()
		row.name = THEMES[i].replace(" ", "")
		row.position.z = -16 + i * 8
		add_child(row)
		for j in PIECES.size():
			_place(row, PIECES[j], -16 + j * 8)
		KIT.apply_palette(row, i)
		if i == KIT.Palette.NPU:
			KIT.set_pulse_intensity(row, 0.9)
		if i == KIT.Palette.GPU:
			var wire := _place(row, "Floor", 32)
			KIT.set_wireframe_mix(wire, 1.0)
	add_child(_overlay)
	_overlay.add_child(_fps)
	_fps.add_theme_font_size_override("font_size", 21)
	_fps.modulate = Color("55e5ef")
	_fps.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	get_viewport().size_changed.connect(_layout)
	_layout()


func _place(row: Node3D, piece: String, x: float) -> Node3D:
	var scene := load("res://game/world/kit/Tile%s.tscn" % piece) as PackedScene
	var tile := scene.instantiate() as Node3D
	tile.position.x = x
	row.add_child(tile)
	return tile


func _label(parent: Control, caption: String, pos: Vector2, size_px: int, tint: Color) -> void:
	var label := Label.new()
	label.text = caption
	label.position = pos.round()
	label.add_theme_font_size_override("font_size", size_px)
	label.modulate = tint
	parent.add_child(label)


func _layout() -> void:
	var view := get_viewport().get_visible_rect().size
	_camera.size = maxf(45.0, 72.0 * view.y / view.x)
	_camera.position = Vector3(1, 64, 48.5)
	var scale_px := view.y / _camera.size
	var left := view.x * 0.5 - 34.0 * scale_px
	var top := view.y * 0.5 - 21.8 * scale_px
	var old := _overlay.get_node_or_null("Legend")
	if old:
		old.free()
	var legend := Control.new()
	legend.name = "Legend"
	_overlay.add_child(legend)
	_label(legend, "AEGIS    /    CIRCUIT KIT", Vector2(left, top), 31, INK)
	_label(legend, "VB3     •     4 M GRID", Vector2(left + 408, top + 9), 17, MUTED)
	_fps.position = Vector2(view.x - left - 190, top + 5)
	_fps.size.x = 190
	for j in HEADINGS.size():
		var x := _camera.unproject_position(Vector3(-16 + j * 8, 0, 0)).x
		_label(legend, HEADINGS[j], Vector2(x - 33, top + 2.5 * scale_px), 17, MUTED)
	for i in THEMES.size():
		var y := _camera.unproject_position(Vector3(0, 0, -16 + i * 8)).y
		var rule := ColorRect.new()
		rule.color = Color("19283c")
		rule.position = Vector2(left, y - 4.18 * scale_px)
		rule.size = Vector2(view.x - 2.0 * left, 1)
		legend.add_child(rule)
		_label(legend, "0%d   /" % i, Vector2(left, y - 26), 17, Color(COLORS[i]))
		_label(legend, THEMES[i], Vector2(left, y - 2), 23, INK)


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= 1.0:
		_elapsed = 0.0
		_fps.text = "%d FPS" % Engine.get_frames_per_second()
