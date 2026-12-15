class_name TileKit
extends RefCounted
## Modular 4 m tile kit. v4: every piece uses the shared toon shader, coloured
## from ToonStyle's per-level palette. Kit detail (PCB pads, lane arrows, fins,
## traces) is drawn as matte copper and silkscreen lines, not neon.

const GRID_SIZE: float = 4.0
const HALF_GRID: float = 2.0
enum Palette { HUB = 0, CPU = 1, GPU = 2, NPU = 3, FINAL = 4, THERMAL = 5 }

const TOON := preload("res://game/world/shaders/toon.gdshader")
const STYLE := preload("res://game/world/shaders/ToonStyle.gd")
# VB2 accepts paths. Return [TileKit.WARMUP_SCENE] from a map's get_warmup_resources().
const WARMUP_SCENE := "res://game/world/kit/TileWarmup.tscn"


static func snap_to_grid(pos: Vector3, step: float = GRID_SIZE) -> Vector3:
	return pos.snapped(Vector3.ONE * step) if step > 0.0 else pos


static func _paint(mat: ShaderMaterial, palette_id: int) -> void:
	var id := clampi(palette_id, 0, 5)
	var pal: Dictionary = STYLE.get_palette(STYLE.palette_name_for(id))
	mat.set_shader_parameter(&"albedo_color", pal.base)
	mat.set_shader_parameter(&"detail_color", pal.detail)
	mat.set_shader_parameter(&"line_color", pal.line)
	mat.set_shader_parameter(&"emission_color", pal.marker)
	mat.set_shader_parameter(&"palette_tint", pal.tint)
	mat.set_shader_parameter(&"rim_color", pal.rim)
	mat.set_shader_parameter(&"desaturate", pal.desaturate)
	mat.set_meta(&"palette_id", id)
	mat.set_meta(&"toon_palette", STYLE.palette_name_for(id))


## Lane (1) and trace (3) lines may glow via ToonStyle.set_emission(); floors,
## walls and fins stay matte.
static func create_material(palette_id: int, pattern_mode: int = 0, scroll_speed: float = 0.0) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = TOON
	mat.resource_local_to_scene = true
	mat.set_shader_parameter(&"pattern_mode", clampi(pattern_mode, 0, 3))
	mat.set_shader_parameter(&"trace_scroll_speed", clampf(scroll_speed, -4.0, 4.0))
	mat.set_shader_parameter(&"emission_energy", 0.0)
	mat.set_meta(&"toon_accent", pattern_mode == 1 or pattern_mode == 3)
	_paint(mat, palette_id)
	return mat


static func _kit_materials(root: Node, out: Array[ShaderMaterial]) -> void:
	if root is MeshInstance3D and root.mesh:
		for index in root.mesh.get_surface_count():
			var mat := root.get_active_material(index) as ShaderMaterial
			if mat and mat.shader == TOON and mat.has_meta(&"palette_id") and not out.has(mat):
				out.append(mat)
	for child in root.get_children():
		_kit_materials(child, out)


static func _set_parameter(root: Node, key: StringName, value: Variant) -> void:
	var mats: Array[ShaderMaterial] = []
	_kit_materials(root, mats)
	for mat in mats:
		mat.set_shader_parameter(key, value)


static func get_palette_id(mat: Material) -> int:
	return mat.get_meta(&"palette_id", -1) if mat else -1


static func apply_palette(root: Node, palette_id: int) -> void:
	var mats: Array[ShaderMaterial] = []
	_kit_materials(root, mats)
	for mat in mats:
		_paint(mat, palette_id)


static func set_wireframe_mix(root: Node, value: float) -> void:
	_set_parameter(root, &"wireframe_mix", clampf(value, 0.0, 1.0))


static func set_pulse_intensity(root: Node, value: float) -> void:
	_set_parameter(root, &"pulse_intensity", clampf(value, 0.0, 2.0))


## Every palette and pattern (24), plus ToonStyle's prop, accent and outline samples.
static func get_warmup_materials() -> Array[Material]:
	var materials: Array[Material] = []
	for palette in Palette.values():
		for pattern in 4:
			materials.append(create_material(palette, pattern, 1.2 if pattern == 1 else 0.0))
	for mat in STYLE.get_warmup_materials():
		materials.append(mat)
	return materials
