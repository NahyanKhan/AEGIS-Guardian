extends SceneTree

const TEMP := "user://vb2_test_progress.json"
const PROGRESS = preload("res://game/autoload/Progress.gd")
const MAPS := {
	"vb2_a": "res://game/world/NeonCityArena.tscn",
	"vb2_b": "res://game/world/IntelUltraArena.tscn",
}
var loader: Node
var temporary: Array[String] = []
var failed := false
var loaded := ""
var previous: WeakRef
var baseline_orphans := 0
var baseline_memory := 0
var baseline_nodes := 0
var baseline_resources := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> bool:
	if not ok:
		push_error("VB2: " + message)
		failed = true
	return ok


func _fixture(resource: Resource, suffix: String) -> String:
	var path := "user://vb2_%d_%s" % [OS.get_process_id(), suffix]
	if _check(ResourceSaver.save(resource, path) == OK, "Cannot create " + path):
		temporary.append(path)
	return path


func _prepare() -> void:
	for id in MAPS:
		var path: String = MAPS[id]
		if not ResourceLoader.exists(path):
			var node := Node3D.new()
			node.name = id
			var packed := PackedScene.new()
			_check(packed.pack(node) == OK, "Cannot pack " + id)
			node.free()
			path = _fixture(packed, id + ".tscn")
		loader.map_registry[id] = path
	var sample := MeshInstance3D.new()
	sample.mesh = BoxMesh.new()
	var scene := PackedScene.new()
	_check(scene.pack(sample) == OK, "Warm-up fixture")
	sample.free()
	var warm: Array[String] = [
		_fixture(StandardMaterial3D.new(), "material.tres"),
		_fixture(scene, "mesh.tscn"),
	]
	loader.register_warmup_resources("vb2_b", warm)
	loader.map_loaded.connect(func(id): loaded = id)
	loader.map_unloading.connect(func(_id): previous = weakref(loader.get_current_map_node()))


func _visit(id: String) -> void:
	var start := Time.get_ticks_msec()
	loaded = ""
	loader.go_to(id)
	while loader.is_loading and Time.get_ticks_msec() - start < 10000:
		await process_frame
	var elapsed := Time.get_ticks_msec() - start
	print("%s  %d ms" % [id, elapsed])
	_check(elapsed < 10000 and loaded == id and loader.current_map_id == id, "Load failed: " + id)
	_check(not previous or previous.get_ref() == null, "Previous map still alive")
	var container := root.get_node_or_null("LevelContainer")
	_check(container != null and container.get_child_count() == 1, "Expected one mounted map")


func _measure(cycle: int) -> void:
	var memory := int(Performance.get_monitor(Performance.MEMORY_STATIC))
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var resources := int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))
	if cycle == 1:
		baseline_memory = memory
		baseline_orphans = orphans
		baseline_nodes = nodes
		baseline_resources = resources
	if cycle in [1, 5, 10]:
		print("Cycle %d  MEMORY_STATIC=%d bytes  delta=%d  OBJECT_ORPHAN_NODE_COUNT=%d" %
			[cycle, memory, memory - baseline_memory, orphans])
		print("Nodes=%d  Resources=%d" % [nodes, resources])
	_check(orphans <= baseline_orphans, "Orphan count increased")
	_check(nodes <= baseline_nodes and resources <= baseline_resources, "Node or resource count increased")


func _persistence() -> void:
	var p := PROGRESS.new(TEMP)
	_check(not p.load_progress(TEMP), "Missing save accepted")
	var file := FileAccess.open(TEMP, FileAccess.WRITE)
	if not _check(file != null, "Cannot write test save"):
		p.free()
		return
	temporary.append(TEMP)
	file.store_string('{"save_version":2,"unlocked":{"cpu":true}}')
	file.close()
	p.secret_unlocked = true
	_check(not p.load_progress(TEMP) and not p.is_unlocked("cpu") and not p.secret_unlocked, "Old version reset")
	p.unlock("cpu")
	p.mark_side_done("thermal")
	p.reset_progress()
	_check(p.load_progress(TEMP) and p.is_unlocked("cpu") and p.sides_done.thermal, "Autosave")
	p.reward_chips = 7
	p.intro_watched = true
	p.secret_unlocked = true
	_check(p.save_progress(TEMP), "Explicit save")
	p.reset_progress()
	_check(p.load_progress(TEMP) and p.is_unlocked("cpu") and p.sides_done.thermal, "Reload")
	_check(p.stamps_lit.cpu and p.reward_chips == 7 and p.intro_watched and p.secret_unlocked, "Extra fields")
	file = FileAccess.open(TEMP, FileAccess.WRITE)
	if _check(file != null, "Cannot write malformed fixture"):
		file.store_string("{")
		file.close()
		_check(not p.load_progress(TEMP) and p.reward_chips == 0, "Corrupt save reset")
	p.free()


func _run() -> void:
	loader = root.get_node("LevelLoader")
	if not _check(not FileAccess.file_exists(TEMP), "Test save already exists, refusing to overwrite"):
		quit(1)
		return
	_persistence()
	_prepare()
	if not failed:
		# Seed A once, then measure ten B -> A returns (20 transitions).
		await _visit("vb2_a")
	for cycle in range(1, 11):
		if failed:
			break
		await _visit("vb2_b")
		if failed:
			break
		await _visit("vb2_a")
		await process_frame
		_measure(cycle)
	await loader.unload_current_map()
	_check(loader.get_current_map_node() == null, "Final unload")
	for id in MAPS:
		loader.map_registry.erase(id)
	var empty: Array[String] = []
	loader.register_warmup_resources("vb2_b", empty)
	for path in temporary:
		_check(DirAccess.remove_absolute(path) == OK, "Cannot remove " + path)
	print("VB2_SMOKE_TEST: FAIL" if failed else "VB2_SMOKE_TEST: PASS")
	quit(1 if failed else 0)
