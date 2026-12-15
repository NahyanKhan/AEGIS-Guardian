class_name ToonStyle
extends RefCounted
## v4 look: one cel shader, one warm palette per place, Filmic tone mapping and
## glow only above the HDR threshold. Matte surfaces stay below it; only accents
## (objectives, power-ups, the path forward) are bright enough to bloom.

const TOON := preload("res://game/world/shaders/toon.gdshader")
const OUTLINE := preload("res://game/world/shaders/toon_outline.gdshader")
const GLOW_THRESHOLD := 1.15
## Default energy for accents: comfortably above GLOW_THRESHOLD.
const ACCENT_ENERGY := 1.6
## Non-accent emission is capped below the threshold so it never blooms.
const MATTE_EMISSION_CAP := 0.6
const PALETTE_NAMES: Array[String] = ["hub", "cpu", "gpu", "npu", "final", "thermal"]
const INTEL_BLUE := Color("0071C5")

# Colours marked "plan" are the v4 design values. Others are derived support
# shades (sky, ambient, sun, line work) chosen to sit with them.
const PALETTES := {
	"hub": {
		"base": Color("3B5E47"),   # plan: dusty green PCB
		"detail": Color("C97B42"), # plan: copper traces
		"line": Color("F2E8CF"),   # plan: cream silkscreen
		"accent": INTEL_BLUE,      # plan: reserved for unlocked chips only
		"marker": Color("E3A857"), # warm copper glow for doors and the path; never blue
		"sky": Color("1C2620"),
		"ambient": Color("D9CFB4"),
		"sun": Color("FFE9C9"),
		"tint": Color("FFFAF0"),
		"rim": Color("FFF2D9"),
		"desaturate": 0.0,
		"fog_density": 0.006,
	},
	"cpu": {
		"base": Color("C96A3B"),   # plan: warm orange
		"detail": Color("8C4332"), # plan: brick
		"line": Color("F3D9B1"),
		"accent": Color("FFD166"), # plan: yellow work-lights
		"marker": Color("FFD166"),
		"sky": Color("E69F6B"),    # plan: sunset sky
		"ambient": Color("F0C9A0"),
		"sun": Color("FFD9A8"),
		"tint": Color("FFF4EA"),
		"rim": Color("FFE2B8"),
		"desaturate": 0.0,
		"fog_density": 0.0035, # The bright sunset sky is the fog colour: keep it thin.
	},
	"gpu": {
		"base": Color("1CCAD8"),   # plan: teal
		"detail": Color("FF4D8D"), # plan: vivid pink
		"line": Color("FFF6DE"),
		"accent": Color("FFD43B"), # plan: yellow
		"marker": Color("FFD43B"),
		"colors": [Color("FF4D8D"), Color("1CCAD8"), Color("FFD43B")],
		"sky": Color("3A3A46"),
		"ambient": Color("E6E1F0"),
		"sun": Color("FFF1E0"),
		"tint": Color("FFFFFF"),
		"rim": Color("FFFFFF"),
		"desaturate": 1.0,         # plan: starts greyscale, colour returns as you win
		"fog_density": 0.006,
	},
	"npu": {
		"base": Color("2E2048"),   # plan: night purple
		"detail": Color("47336B"),
		"line": Color("5CE1A6"),   # plan: soft green bioluminescence
		"accent": Color("F6C945"), # plan: gold sparks
		"marker": Color("5CE1A6"),
		"sky": Color("150F24"),
		"ambient": Color("8E7FC4"),
		"sun": Color("B9B4FF"),
		"tint": Color("F4F0FF"),
		"rim": Color("A8FFD9"),
		"desaturate": 0.0,
		"fog_density": 0.012,
	},
	"final": {
		"base": Color("8C6249"),   # plan: golden-hour city dusk
		"detail": Color("4A5568"), # plan: dusk slate
		"line": Color("E8D5B7"),
		"accent": Color("A8E6FF"), # plan: lightning cyan-white
		"marker": Color("A8E6FF"),
		"sky": Color("2F3645"),    # plan: stormy sky
		"ambient": Color("C9B9A6"),
		"sun": Color("FFC98F"),
		"tint": Color("FFF6EC"),
		"rim": Color("FFE0B8"),
		"desaturate": 0.0,
		"fog_density": 0.01,
	},
	"thermal": {
		"base": Color("3A3335"),   # plan: basalt rock
		"detail": Color("26211F"),
		"line": Color("E85D2A"),   # plan: ember orange
		"accent": Color("4CC9F0"), # plan: cool cyan
		"marker": Color("4CC9F0"),
		"sky": Color("1F1716"),
		"ambient": Color("D49A80"),
		"sun": Color("FFB98A"),
		"tint": Color("FFF2EC"),
		"rim": Color("FFB47A"),
		"desaturate": 0.0,
		"fog_density": 0.01,
	},
}


static func get_palette(palette_name: String) -> Dictionary:
	return PALETTES.get(palette_name, PALETTES.hub).duplicate()


static func palette_name_for(palette_id: int) -> String:
	return PALETTE_NAMES[clampi(palette_id, 0, PALETTE_NAMES.size() - 1)]


static func is_toon(mat: Material) -> bool:
	return mat is ShaderMaterial and (mat as ShaderMaterial).shader == TOON


static func make_toon_material(base_color: Color, palette_name: String, is_accent: bool = false, emission_strength: float = 0.0) -> ShaderMaterial:
	var pal := get_palette(palette_name)
	var mat := ShaderMaterial.new()
	mat.shader = TOON
	mat.set_shader_parameter(&"albedo_color", base_color)
	mat.set_shader_parameter(&"palette_tint", pal.tint)
	mat.set_shader_parameter(&"rim_color", pal.rim)
	if is_accent:
		mat.set_shader_parameter(&"emission_color", base_color)
		mat.set_shader_parameter(&"emission_energy", emission_strength if emission_strength > 0.0 else ACCENT_ENERGY)
	else:
		mat.set_shader_parameter(&"emission_color", base_color)
		mat.set_shader_parameter(&"emission_energy", clampf(emission_strength, 0.0, MATTE_EMISSION_CAP))
		mat.set_shader_parameter(&"desaturate", pal.desaturate)
	mat.set_meta(&"toon_palette", palette_name)
	mat.set_meta(&"toon_accent", is_accent)
	return mat


## Sets an existing toon material's glow. Accents may bloom; others stay matte.
static func set_emission(mat: ShaderMaterial, energy: float) -> void:
	if not is_toon(mat):
		return
	var accent: bool = mat.get_meta(&"toon_accent", false)
	mat.set_shader_parameter(&"emission_energy", maxf(energy, 0.0) if accent else clampf(energy, 0.0, MATTE_EMISSION_CAP))


static func apply_filmic_environment(env: Environment, palette_name: String) -> void:
	if not env:
		return
	var pal := get_palette(palette_name)
	env.background_mode = Environment.BG_COLOR
	env.background_color = pal.sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = pal.ambient
	env.ambient_light_energy = 0.4
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_hdr_threshold = GLOW_THRESHOLD
	env.glow_intensity = 0.7
	env.glow_bloom = 0.0
	env.fog_enabled = true
	env.fog_light_color = pal.sky
	env.fog_light_energy = 1.0
	env.fog_density = pal.fog_density
	env.fog_sky_affect = 0.0
	# Banned on the iGPU budget.
	env.ssao_enabled = false
	env.ssil_enabled = false
	env.sdfgi_enabled = false
	env.ssr_enabled = false
	env.volumetric_fog_enabled = false


static func apply_sun(sun: DirectionalLight3D, palette_name: String) -> void:
	if not sun:
		return
	sun.light_color = get_palette(palette_name).sun
	# Bright enough for clear bands, low enough that matte cream stays under the glow threshold.
	sun.light_energy = 0.8
	sun.shadow_enabled = true


## Applies the palette's environment and sun to a map. Finds its first
## WorldEnvironment and DirectionalLight3D among the direct children.
static func style_map(map: Node, palette_name: String) -> void:
	for child in map.get_children():
		if child is WorldEnvironment:
			if not child.environment:
				child.environment = Environment.new()
			apply_filmic_environment(child.environment, palette_name)
		elif child is DirectionalLight3D:
			apply_sun(child, palette_name)


static func _for_each_toon(root: Node, action: Callable) -> void:
	if root is GeometryInstance3D:
		var materials: Array[Material] = []
		if root.material_override:
			materials.append(root.material_override)
		if root is MeshInstance3D and root.mesh:
			for index in root.mesh.get_surface_count():
				var mat: Material = root.get_active_material(index)
				if mat and not materials.has(mat):
					materials.append(mat)
		for mat in materials:
			if is_toon(mat):
				action.call(mat)
	for child in root.get_children():
		_for_each_toon(child, action)


## Accents keep their colour by default so objectives pop out of a grey world.
static func set_world_desaturate(root: Node, amount: float, include_accents: bool = false) -> void:
	var value := clampf(amount, 0.0, 1.0)
	_for_each_toon(root, func(mat: ShaderMaterial):
		if include_accents or not mat.get_meta(&"toon_accent", false):
			mat.set_shader_parameter(&"desaturate", value))


static func set_world_dust_dim(root: Node, amount: float) -> void:
	var value := clampf(amount, 0.0, 0.6)
	_for_each_toon(root, func(mat: ShaderMaterial): mat.set_shader_parameter(&"dust_dim", value))


static func make_outline_material(width: float = 0.02, tint: Color = Color(0.07, 0.05, 0.05)) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = OUTLINE
	mat.set_shader_parameter(&"outline_width", width)
	mat.set_shader_parameter(&"outline_color", tint)
	return mat


## Both shaders compile once per pipeline; pattern and palette are plain uniforms.
static func get_warmup_materials() -> Array:
	var plain := make_toon_material(Color("C96A3B"), "cpu")
	var accent := make_toon_material(Color("FFD166"), "cpu", true)
	var kit := make_toon_material(Color("3B5E47"), "hub")
	kit.set_shader_parameter(&"pattern_mode", 0)
	var outlined := make_toon_material(Color("D9D9D9"), "hub")
	outlined.next_pass = make_outline_material()
	return [plain, accent, kit, outlined, make_outline_material()]
