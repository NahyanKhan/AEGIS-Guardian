extends Node3D

const LOG_PATH := "user://day0_fps_log.csv"
const CENTER := Vector3(0, 2, 0)

var camera := Camera3D.new()
var agents: Array[MeshInstance3D] = []
var hud := Label.new()
var log_file: FileAccess
var started_us: int
var last_frame_us: int
var window_us: int
var frames := 0
var window_frames := 0
var average := 0.0
var minimum := INF


func _ready() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("080e21")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("728ec7")
	environment.glow_enabled = true
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -32, 0)
	sun.shadow_enabled = true
	add_child(sun)
	_build_city()
	_build_agents()
	add_child(camera)
	camera.current = true
	_animate(0.0)

	var overlay := CanvasLayer.new()
	add_child(overlay)
	overlay.add_child(hud)
	hud.position = Vector2(32, 28)
	hud.add_theme_font_size_override("font_size", 24)
	hud.add_theme_color_override("font_color", Color("bcfff8"))
	hud.add_theme_constant_override("outline_size", 6)
	if DisplayServer.get_name() != "headless":
		log_file = FileAccess.open(LOG_PATH, FileAccess.WRITE)
		if log_file:
			log_file.store_csv_line(["timestamp", "machine", "elapsed_s", "live_fps", "avg_1s_fps", "min_fps"])
		else:
			push_error("Could not open FPS log: %s" % FileAccess.get_open_error())
	started_us = Time.get_ticks_usec()
	last_frame_us = started_us
	window_us = started_us


func _material(color: Color, glow := false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	if glow:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 3.0
	return material


func _place(mesh: Mesh, material: Material, pos: Vector3) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = pos
	add_child(instance)
	return instance


func _build_city() -> void:
	var ground := PlaneMesh.new()
	ground.size = Vector2(110, 110)
	_place(ground, _material(Color("172139")), Vector3.ZERO)
	var box := BoxMesh.new()
	var wall := _material(Color("273551"))
	var strips := [_material(Color("15cde5"), true), _material(Color("855aff"), true)]
	for i in 40:
		var angle := TAU * (i % 20) / 20.0
		var radius := 18.0 if i < 20 else 26.0
		var height := 2.0 + float((i * 7) % 9) * (0.45 if i < 20 else 1.1)
		var base := Vector3(cos(angle), 0, sin(angle)) * radius
		var block := _place(box, wall, base + Vector3.UP * height * 0.5)
		block.scale = Vector3(3.6, height, 3.6)
		var trim := _place(box, strips[i % 2], base + Vector3.UP * height)
		trim.scale = Vector3(3.65, 0.12, 3.65)
		trim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_agents() -> void:
	var capsule := CapsuleMesh.new()
	capsule.radial_segments = 12
	capsule.rings = 4
	var enemy := _material(Color("ff355e"), true)
	var civilian := _material(Color("25f3d8"), true)
	var ally := _material(Color("ffd362"), true)
	for i in 15:
		var material := enemy if i < 8 else civilian
		if i == 14:
			material = ally
		agents.append(_place(capsule, material, Vector3.UP))


func _animate(seconds: float) -> void:
	for i in agents.size():
		var radius := 11.0 if i < 8 else 6.5
		var angle := seconds * (0.32 if i < 8 else -0.45) + TAU * i / (8.0 if i < 8 else 6.0)
		if i == 14:
			radius = 2.5
		agents[i].position = Vector3(cos(angle) * radius, 1.0, sin(angle) * radius)
	var orbit := seconds * 0.14
	camera.position = Vector3(24 * cos(orbit), 19, 24 * sin(orbit))
	camera.look_at(CENTER)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var elapsed := (now - started_us) / 1e6
	_animate(elapsed)
	if Engine.get_process_frames() == 0 or now <= last_frame_us:
		last_frame_us = now
		return
	var live := 1e6 / (now - last_frame_us)
	last_frame_us = now
	minimum = minf(minimum, live)
	frames += 1
	window_frames += 1
	var span := (now - window_us) / 1e6
	if span >= 1.0:
		average = window_frames / span
		if log_file:
			log_file.store_csv_line([
				Time.get_datetime_string_from_system(true) + "Z", OS.get_environment("COMPUTERNAME"),
				"%.3f" % elapsed, "%.2f" % live, "%.2f" % average, "%.2f" % minimum,
			])
			log_file.flush()
		window_frames = 0
		window_us = now
	var avg_text := "%.1f" % average if average > 0 else "—"
	hud.text = "DAY 0    /    %.1f s\nFPS  %.1f    1s AVG  %s    MIN  %.1f\nEsc  ·  End test" % [
		elapsed, live, avg_text, minimum,
	]


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		var elapsed := (Time.get_ticks_usec() - started_us) / 1e6
		if frames > 0 and elapsed > 0:
			print("Day 0: %.2f s, %d frames, %.2f average FPS, %.2f minimum FPS" % [
				elapsed, frames, frames / elapsed, minimum,
			])
		else:
			print("Day 0: no completed frames.")
		if log_file:
			log_file.close()
			print("FPS log: ", LOG_PATH)
		get_tree().quit()
