class_name TileKit
extends RefCounted

const GRID_SIZE: float = 4.0
const HALF_GRID: float = 2.0
enum Palette { HUB = 0, CPU = 1, GPU = 2, NPU = 3, FINAL = 4, THERMAL = 5 }

const CIRCUIT := preload("res://game/world/kit/circuit_tile.gdshader")
# VB2 accepts paths. Return [TileKit.WARMUP_SCENE] from a map's get_warmup_resources().
const WARMUP_SCENE := "res://game/world/kit/TileWarmup.tscn"


static func snap_to_grid(pos: Vector3, step: float = GRID_SIZE) -> Vector3:
	return pos.snapped(Vector3.ONE * step) if step > 0.0 else pos


static func create_material(palette_id: int, pattern_mode: int = 0, scroll_speed: float = 0.0) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = CIRCUIT
	mat.resource_local_to_scene = true
	mat.set_shader_parameter(&"palette_id", clampi(palette_id, 0, 5))
	mat.set_shader_parameter(&"pattern_mode", clampi(pattern_mode, 0, 3))
	mat.set_shader_parameter(&"trace_scroll_speed", clampf(scroll_speed, -4.0, 4.0))
	return mat


static func _set_parameter(root: Node, key: StringName, value: Variant) -> void:
	if root is MeshInstance3D and root.mesh:
		for index in root.mesh.get_surface_count():
			var mat := root.get_active_material(index) as ShaderMaterial
			if mat and mat.shader == CIRCUIT:
				mat.set_shader_parameter(key, value)
	for child in root.get_children():
		_set_parameter(child, key, value)


static func apply_palette(root: Node, palette_id: int) -> void:
	_set_parameter(root, &"palette_id", clampi(palette_id, 0, 5))


static func set_wireframe_mix(root: Node, value: float) -> void:
	_set_parameter(root, &"wireframe_mix", clampf(value, 0.0, 1.0))


static func set_pulse_intensity(root: Node, value: float) -> void:
	_set_parameter(root, &"pulse_intensity", clampf(value, 0.0, 2.0))


static func get_warmup_materials() -> Array[Material]:
	var materials: Array[Material] = []
	for palette in Palette.values():
		for pattern in 4:
			materials.append(create_material(palette, pattern, 1.2 if pattern == 1 else 0.0))
	return materials
