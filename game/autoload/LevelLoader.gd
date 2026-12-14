extends Node

signal map_loaded(map_id: String)
signal map_unloading(map_id: String)

var current_map_id: String = ""
var map_registry: Dictionary = {
	"hub": "res://game/world/maps/hub.tscn",
	"level_1_cpu": "res://game/world/maps/level_1_cpu.tscn",
	"level_2_gpu": "res://game/world/maps/level_2_gpu.tscn",
	"level_3_npu": "res://game/world/maps/level_3_npu.tscn",
	"level_4_final": "res://game/world/maps/level_4_final.tscn",
	"side_thermal": "res://game/world/maps/side_thermal.tscn",
	"side_dust": "res://game/world/maps/side_dust.tscn",
	"side_startup": "res://game/world/maps/side_startup.tscn",
	"side_battery": "res://game/world/maps/side_battery.tscn",
	"intro": "res://game/cinematics/intro.tscn",
}
var test_mode: bool = false


func has_map(map_id: String) -> bool:
	return map_registry.has(map_id) and ResourceLoader.exists(map_registry[map_id])


func go_to(map_id: String) -> void:
	if not map_registry.has(map_id):
		print("LevelLoader: unknown map ", map_id)
		return
	print("LevelLoader stub: ", map_id, " (", "available" if has_map(map_id) else "planned", ")")
	# VB1 can simulate the lifecycle before VB2 supplies threaded scene loading.
	if not test_mode:
		return
	if not current_map_id.is_empty():
		map_unloading.emit(current_map_id)
	current_map_id = map_id
	map_loaded.emit(current_map_id)
