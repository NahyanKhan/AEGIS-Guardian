extends SceneTree

const STYLE := preload("res://game/world/shaders/ToonStyle.gd")
const TEMP := "user://b2_test_progress.json"
const PALETTES: Array[String] = ["hub", "cpu", "gpu", "npu", "final", "thermal"]
const MAPS := {"hub": "hub", "level_1_cpu": "cpu", "level_2_gpu": "gpu"}
const TOON_UNIFORMS: Array[String] = ["albedo_color", "palette_tint", "shade_steps", "shadow_strength",
	"rim_color", "rim_strength", "desaturate", "dust_dim", "emission_color", "emission_energy"]
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> bool:
	if not ok:
		failed = true
		push_error("B2: " + what)
	else:
		print("  ok  ", what)
	return ok


func _uniforms(shader: Shader) -> Array[String]:
	var names: Array[String] = []
	for entry in shader.get_shader_uniform_list():
		names.append(entry.name)
	return names


func _shaders() -> void:
	var toon := load("res://game/world/shaders/toon.gdshader") as Shader
	var outline := load("res://game/world/shaders/toon_outline.gdshader") as Shader
	_check(toon != null and not toon.code.is_empty() and toon.get_mode() == Shader.MODE_SPATIAL, "toon.gdshader loads")
	_check(outline != null and not outline.code.is_empty() and outline.code.contains("cull_front"), "toon_outline.gdshader loads (cull_front)")
	if not toon or not outline:
		return
	var names := _uniforms(toon)
	for uniform in TOON_UNIFORMS:
		_check(names.has(uniform), "toon uniform " + uniform)
	_check(_uniforms(outline).has("outline_width") and _uniforms(outline).has("outline_color"), "outline uniforms")
	_check(toon.code.contains("void light()"), "toon has stepped light()")
	for banned in ["SCREEN_TEXTURE", "hint_screen_texture", "for (", "while ("]:
		_check(not toon.code.contains(banned), "toon avoids " + banned)
	var warm := STYLE.get_warmup_materials()
	_check(warm.size() >= 2 and warm.any(func(m): return m.shader == outline), "Warm-up has toon + outline")


func _palettes() -> void:
	for name in PALETTES:
		var pal := STYLE.get_palette(name)
		var ok := true
		for key in ["base", "detail", "line", "accent", "marker", "sky", "ambient", "sun", "tint", "rim"]:
			ok = ok and pal.get(key) is Color
		_check(ok and pal.get("desaturate") is float, "Palette " + name)
	_check(STYLE.get_palette("gpu").desaturate == 1.0, "GPU starts greyscale")
	_check(STYLE.get_palette("hub").accent == STYLE.INTEL_BLUE and STYLE.get_palette("hub").marker != STYLE.INTEL_BLUE,
		"Hub reserves Intel blue for unlocks")
	var matte := STYLE.make_toon_material(Color("C96A3B"), "cpu", false, 3.0)
	var accent := STYLE.make_toon_material(Color("FFD166"), "cpu", true)
	_check(matte.get_shader_parameter("emission_energy") < STYLE.GLOW_THRESHOLD, "Matte surfaces stay under glow threshold")
	_check(accent.get_shader_parameter("emission_energy") > STYLE.GLOW_THRESHOLD, "Accents bloom")


func _env_ok(env: Environment) -> bool:
	return env != null and env.tonemap_mode == Environment.TONE_MAPPER_FILMIC and env.glow_enabled \
		and env.glow_hdr_threshold >= 1.1 and not env.ssao_enabled and not env.ssil_enabled \
		and not env.sdfgi_enabled and not env.volumetric_fog_enabled


func _environment() -> void:
	for name in PALETTES:
		var env := Environment.new()
		STYLE.apply_filmic_environment(env, name)
		_check(_env_ok(env) and env.background_color == STYLE.get_palette(name).sky, "Filmic environment " + name)


func _toon_materials(root: Node) -> Array[ShaderMaterial]:
	var found: Array[ShaderMaterial] = []
	for node in root.find_children("*", "GeometryInstance3D", true, false):
		var mats: Array = [node.material_override]
		if node is MeshInstance3D and node.mesh:
			for i in node.mesh.get_surface_count():
				mats.append(node.get_active_material(i))
		for mat in mats:
			if STYLE.is_toon(mat) and not found.has(mat):
				found.append(mat)
	return found


func _visible_intel_blue(root: Node) -> int:
	var count := 0
	for node in root.find_children("*", "GeometryInstance3D", true, false):
		var mat: Material = node.material_override
		if node.is_visible_in_tree() and STYLE.is_toon(mat) \
				and mat.get_shader_parameter("emission_color") == STYLE.INTEL_BLUE \
				and mat.get_shader_parameter("emission_energy") > 0.0:
			count += 1
	return count


func _maps() -> void:
	var loader: Node = root.get_node("LevelLoader")
	for map_id in MAPS:
		await loader.go_to(map_id)
		var deadline := Time.get_ticks_msec() + 15000
		while loader.is_loading and Time.get_ticks_msec() < deadline:
			await process_frame
		var map: Node = loader.get_current_map_node()
		if not _check(loader.current_map_id == map_id and is_instance_valid(map), "Load " + map_id):
			continue
		var world: WorldEnvironment = map.get_node_or_null("WorldEnvironment")
		_check(world and _env_ok(world.environment), map_id + " uses Filmic + threshold glow")
		_check(world and world.environment.background_color == STYLE.get_palette(MAPS[map_id]).sky, map_id + " palette sky")
		var mats := _toon_materials(map)
		# Layouts share materials, so this counts distinct materials, not meshes.
		_check(mats.size() >= 5, "%s toon materials active (%d)" % [map_id, mats.size()])
		var matte: ShaderMaterial = null
		var accent: ShaderMaterial = null
		for mat in mats:
			if mat.get_meta(&"toon_accent", false):
				accent = mat if accent == null else accent
			elif matte == null:
				matte = mat
		_check(matte != null and accent != null, map_id + " has matte and accent surfaces")
		if map_id == "hub":
			_check(_visible_intel_blue(map) == 0, "Hub shows no Intel blue before any unlock")
		if map_id == "level_2_gpu":
			var district: Node = map.layout.districts[0]
			var grey := _toon_materials(district)
			_check(not grey.is_empty() and grey.all(func(m): return m.get_shader_parameter("desaturate") == 1.0),
				"GPU districts start greyscale")
			map.render_district(0)
			_check(grey.all(func(m): return m.get_shader_parameter("desaturate") == 0.0), "Rendered district regains colour")
			_check(_toon_materials(map.layout.districts[1]).all(func(m): return m.get_shader_parameter("desaturate") == 1.0),
				"Other districts stay grey")
		var accent_before: Variant = accent.get_shader_parameter("desaturate") if accent else null
		STYLE.set_world_desaturate(map, 0.5)
		_check(matte != null and is_equal_approx(matte.get_shader_parameter("desaturate"), 0.5), map_id + " set_world_desaturate(0.5)")
		_check(accent == null or accent.get_shader_parameter("desaturate") == accent_before, map_id + " accents keep colour")
		STYLE.set_world_dust_dim(map, 0.3)
		_check(matte != null and is_equal_approx(matte.get_shader_parameter("dust_dim"), 0.3), map_id + " set_world_dust_dim(0.3)")
		await loader.unload_current_map()
		_check(loader.current_map_id == "" and loader.get_current_map_node() == null, "Unload " + map_id)


func _run() -> void:
	var progress: Node = root.get_node("Progress")
	var original: String = progress._autosave_path
	progress._autosave_path = TEMP
	progress.reset_progress()
	_shaders()
	_palettes()
	_environment()
	await _maps()
	progress._autosave_path = original
	await create_timer(0.3).timeout
	for frame in 4:
		await process_frame
	for path in [TEMP, TEMP + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	print("Orphans=", orphans)
	_check(orphans == 0, "Orphans")
	print("B2_SMOKE_TEST: ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)
