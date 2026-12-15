extends Node3D

signal map_loaded(map_id: String)
signal map_unloading(map_id: String)
signal load_progress_changed(map_id: String, ratio: float)
## Quick Play has no hub: a level's "return to hub" lands back on the main menu.
signal quick_play_exit_requested(from_map_id: String)

const SCREEN = preload("res://game/menus/LoadingScreen.gd")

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
	"intro": "res://game/cinematics/intro/IntroSequence.tscn",
}
var is_loading := false
var current_map_node: Node
var _screen: SCREEN
var _warmups: Dictionary = {}
var _container: Node


func has_map(map_id: String) -> bool:
	return map_registry.has(map_id) and ResourceLoader.exists(map_registry[map_id], "PackedScene")


func register_warmup_resources(map_id: String, resource_paths: Array[String]) -> void:
	_warmups[map_id] = resource_paths.duplicate()


func get_current_map_node() -> Node:
	return current_map_node if is_instance_valid(current_map_node) else null


func _release_map() -> void:
	if not current_map_id.is_empty():
		map_unloading.emit(current_map_id)
	current_map_id = ""
	if is_instance_valid(current_map_node):
		if current_map_node.get_parent():
			current_map_node.get_parent().remove_child(current_map_node)
		current_map_node.queue_free()
		current_map_node = null
		await get_tree().process_frame
		await get_tree().process_frame
	current_map_node = null


func unload_current_map() -> void:
	if is_loading:
		return
	is_loading = true
	await _release_map()
	is_loading = false


func _report(id: String, status: String, ratio: float) -> void:
	_screen.advance(status, ratio)
	load_progress_changed.emit(id, ratio)


func _fail(message: String) -> void:
	_screen.finish()
	is_loading = false
	push_error("LevelLoader: " + message)


func go_to(map_id: String, host_parent: Node = null) -> void:
	if is_loading:
		push_warning("LevelLoader is busy. Ignoring " + map_id)
		return
	var progress := get_node_or_null("/root/Progress")
	if map_id == "hub" and progress and progress.get("quick_play_mode") == true:
		quick_play_exit_requested.emit(current_map_id)
		return
	if not has_map(map_id):
		push_error("LevelLoader: unknown or missing scene for " + map_id)
		return
	if host_parent != null and (not is_instance_valid(host_parent) or not host_parent.is_inside_tree()):
		push_error("LevelLoader: invalid map host")
		return
	is_loading = true
	var path: String = map_registry[map_id]
	var use_default := host_parent == null
	if not _screen:
		_screen = SCREEN.new()
		add_child(_screen)
	_screen.begin(map_id)
	_report(map_id, "Unloading previous sector...", 0.0)
	await get_tree().process_frame
	await _release_map()
	_report(map_id, "Streaming map...", 0.05)
	var scene := await _stream(path, map_id) as PackedScene
	if not scene or not scene.can_instantiate():
		_fail("Could not load " + path)
		return
	if use_default:
		if not is_instance_valid(_container):
			_container = Node.new()
			_container.name = "LevelContainer"
			get_tree().root.add_child(_container)
		host_parent = _container
	if not is_instance_valid(host_parent) or not host_parent.is_inside_tree() or host_parent.is_queued_for_deletion():
		_fail("Map host disappeared during transfer")
		return
	current_map_node = scene.instantiate()
	if not current_map_node:
		_fail("Could not instantiate " + path)
		return
	current_map_node.set_meta("managed", true)
	host_parent.add_child(current_map_node)
	_report(map_id, "Warming shaders...", 0.8)
	await _warm(map_id)
	await _warm_enemies(map_id)
	_report(map_id, "Ready", 1.0)
	await _screen.complete_bar()
	if not is_instance_valid(current_map_node) or not current_map_node.is_inside_tree():
		_fail("Map left the tree during warm-up")
		return
	_screen.finish()
	current_map_id = map_id
	is_loading = false
	map_loaded.emit(map_id)


func _warm_enemies(map_id: String) -> void:
	if map_id in ["hub", "intro", "opening_cinematic"]:
		return
	var factory := get_node_or_null("/root/EnemyFactory")
	if not factory or not factory.has_method("get_warmup_entries") or not factory.has_method("run_map_warmup"):
		return
	var entries: Variant = factory.call("get_warmup_entries", map_id)
	# CombatWarmupRegistry wraps the roster in a dictionary, even for unknown IDs.
	# Its level aliases use level1_cpu rather than the loader's level_1_cpu.
	if entries is Dictionary:
		if entries.get("enemy_types", []).is_empty() and map_id.begins_with("level_"):
			map_id = "level" + map_id.trim_prefix("level_")
			entries = factory.call("get_warmup_entries", map_id)
		entries = entries.get("enemy_types", [])
	if entries is Array and not entries.is_empty():
		await factory.call("run_map_warmup", self, map_id)


func _stream(path: String, map_id: String = "") -> Resource:
	var hint := "" if map_id.is_empty() else "PackedScene"
	if ResourceLoader.load_threaded_request(path, hint) != OK:
		return null
	var progress := []
	while true:
		var status := ResourceLoader.load_threaded_get_status(path, progress)
		match status:
			ResourceLoader.THREAD_LOAD_LOADED, ResourceLoader.THREAD_LOAD_FAILED:
				# Balance each accepted request, including failed background jobs.
				return ResourceLoader.load_threaded_get(path)
			ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				if not map_id.is_empty() and not progress.is_empty():
					_report(map_id, "Streaming map...", 0.05 + 0.75 * float(progress[0]))
				await get_tree().process_frame
			_:
				return null
	return null


func _two_frames() -> void:
	for i in 2:
		if DisplayServer.get_name() == "headless":
			await get_tree().process_frame
		else:
			await RenderingServer.frame_post_draw


func _warm(id: String) -> void:
	var paths: Array = []
	paths.append_array(_warmups.get(id, []))
	if current_map_node.has_method("get_warmup_resources"):
		var extra: Variant = current_map_node.call("get_warmup_resources")
		if extra is Array:
			paths.append_array(extra)
	var unique: Array[String] = []
	for path in paths:
		if path is String and not unique.has(path) and not map_registry.values().has(path):
			unique.append(path)
	if unique.is_empty():
		await _two_frames()
		return

	# A separate, actively rendered world prevents preview cameras and physics
	# from affecting gameplay. Hidden meshes would be culled before drawing.
	var preview := SubViewport.new()
	preview.size = Vector2i(64, 64)
	preview.own_world_3d = true
	preview.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(preview)
	var camera := Camera3D.new()
	camera.position.z = 3.0
	preview.add_child(camera)
	for i in unique.size():
		_report(id, "Warming shaders...", 0.8 + 0.19 * i / unique.size())
		var resource := await _stream(unique[i])
		var sample: Node
		if resource is Material:
			var mesh := MeshInstance3D.new()
			mesh.mesh = BoxMesh.new()
			mesh.material_override = resource
			sample = mesh
		elif resource is PackedScene and resource.can_instantiate():
			sample = resource.instantiate()
		if not sample:
			push_warning("Skipping warm-up resource " + unique[i])
			continue
		sample.process_mode = Node.PROCESS_MODE_DISABLED
		preview.add_child(sample)
		camera.make_current()
		await _two_frames()
		if is_instance_valid(sample):
			sample.free()
	preview.free()
