extends SceneTree

const TEMP := "user://vb6_test_progress.json"
const ID := "level_1_cpu"
var failed := false
var results := []
var factory: Node
var loader: Node
var progress: Node


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, reason: String) -> void:
	if not ok:
		failed = true
		push_error("VB6: " + reason)


func _schema() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://game/missions/data/level_1_cpu.json"))
	if not data is Dictionary:
		_check(false,"Invalid mission JSON")
		return
	var expected := {"id":ID, "title":"Level 1: The Core Complex", "map":loader.map_registry[ID],
		"kind":"main", "unlocks":"cpu", "proof":"cpu_burst", "palette":"cpu",
		"side_tip":"", "reward_chip":"", "requires":[]}
	for key in expected:
		_check(data.get(key) == expected[key], "Mission field " + key)
	_check(data.get("waves") is Array and data.waves.size() == 4, "Wave list")


func _markers(map: Node) -> void:
	for key in ["spawn_player","boss_spawn","proof_camera"]:
		var marker := get_first_node_in_group(key)
		_check(marker is Marker3D and marker.name == key and map.is_ancestor_of(marker), key)
	for group in ["lane_p","lane_e","lane_switch"]:
		var count := 8 if group == "lane_e" else 4
		_check(get_nodes_in_group(group).size() == count,group)
		for i in count:
			var key := "%s_%d" % [group,i]
			var node := get_first_node_in_group(key)
			_check(node != null and node.name == key and node.is_in_group(group) and map.is_ancestor_of(node),key)
			_check(node is Area3D if group == "lane_switch" else node is Marker3D,key + " type")
	var region := map.get_node_or_null("NavigationRegion3D") as NavigationRegion3D
	_check(region != null and region.navigation_mesh.get_polygon_count() > 0,"Navigation")
	_check(map.get_warmup_resources().size() >= 24,"Warm-up variants")


func _wave(map: Node, n: int) -> void:
	var roster := {}
	var enemies: Array = factory.get_active_enemies()
	for enemy in enemies:
		var kind: String = enemy.get_meta("enemy_type")
		roster[kind] = roster.get(kind,0)+1
		_check(map.is_ancestor_of(enemy),"Foreign enemy")
	var expected := [
		{"thread_mite":4,"load_crusher":1},
		{"thread_mite":3,"load_crusher":2,"interrupt_imp":1},
		{"thread_mite":3,"load_crusher":2,"interrupt_imp":2},
		{"boss_bottleneck":1,"load_crusher":1,"thread_mite":2}]
	_check(enemies.size() <= 8 and roster == expected[n-1] and map.wave == n,"Wave %d roster" % n)
	print("Wave ",n,"  ",roster)


func _exercise() -> void:
	await loader.go_to(ID)
	var map: Node = loader.get_current_map_node()
	if not map or not map.has_method("start_level"):
		_check(false,"Level load")
		return
	_markers(map)
	_check(map.get_level_state() == "ready","Ready")
	map.level_completed.connect(func(id, success): results.append([id,success]))
	map.start_level()
	_wave(map,1)
	var pad := get_first_node_in_group("lane_switch_0") as Area3D
	_check(map.get_active_lane_for_position(pad.global_position) == "lane_p_0","Default P route")
	map.toggle_lane_switch(0)
	_check(map.get_lane_state("lane_p_0").route == "E" and map.get_lane_state("lane_e_0").active,"E route")
	_check(map.get_active_lane_for_position(pad.global_position) == "lane_e_0","Position routing")
	map._avatar.global_position = pad.global_position + Vector3.UP * 0.1
	for i in 4:
		await physics_frame
	var action := InputEventAction.new()
	action.action = "interact"
	action.pressed = true
	map._unhandled_input(action)
	_check(map.get_lane_state("lane_p_0").active,"Walk-on F interaction")
	map.trigger_fail("test_overload")
	_check(map.get_level_state() == "failed" and not progress.is_unlocked("cpu"),"Fail")
	await process_frame
	await process_frame
	_check(factory.active_count() == 0,"Fail cleanup")
	map.start_level()
	# Leave the initial P routing in place and bring three mistargeted loads to the gate.
	for unit in factory.get_active_enemies():
		if unit.get_meta("enemy_type") == "thread_mite":
			unit.position.z = 22.1
	await physics_frame
	await physics_frame
	_check(map.get_level_state() == "failed" and map.overload == 100,"Congestion")
	map.start_level()
	for i in 4:
		map.toggle_lane_switch(i)
	await physics_frame
	await physics_frame
	var optimal := 0
	for unit in factory.get_active_enemies():
		if unit.get_meta("in_optimal_lane",false) and unit.hp < unit.max_hp:
			optimal += 1
	_check(optimal == 4,"Optimal route processing")
	for i in 500:
		if factory.active_count() == 1:
			break
		await physics_frame
	_check(factory.active_count() == 1,"Mites processed by E lanes")
	map.toggle_lane_switch(3)
	for i in 550:
		if map.wave == 2:
			break
		await physics_frame
	_check(map.wave == 2,"Routing-only wave completion")
	map.trigger_fail()
	await process_frame
	await process_frame
	map.start_level()
	for n in range(1,5):
		_wave(map,n)
		map.clear_current_wave_for_test()
		for i in 4:
			await process_frame
	_check(map.get_level_state() == "won" and progress.is_unlocked("cpu"),"Win")
	_check(results == [[ID,false],[ID,false],[ID,false],[ID,true]],"Completion signals")
	progress.reset_progress()
	_check(progress.load_progress(TEMP) and progress.is_unlocked("cpu"),"Saved CPU unlock")


func _run() -> void:
	factory = root.get_node("EnemyFactory")
	loader = root.get_node("LevelLoader")
	progress = root.get_node("Progress")
	_schema()
	if failed or FileAccess.file_exists(TEMP) or FileAccess.file_exists(TEMP+".tmp"):
		push_error("VB6: check schema and existing test files before running")
		quit(1)
		return
	var original: Dictionary = progress.to_dict()
	var path: String = progress._autosave_path
	progress._autosave_path = TEMP
	progress.reset_progress()
	Engine.time_scale = 5.0
	await _exercise()
	_check(results.size() == 4 and results.back() == [ID,true],"Test reached victory")
	Engine.time_scale = 1.0
	await loader.unload_current_map()
	progress._autosave_path = path
	progress.from_dict(original)
	if FileAccess.file_exists(TEMP):
		_check(DirAccess.remove_absolute(TEMP) == OK,"Temporary save cleanup")
	await process_frame
	await process_frame
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	print("Orphans=",orphans)
	_check(orphans == 0 and factory.active_count() == 0,"Final cleanup")
	print("VB6_SMOKE_TEST: FAIL" if failed else "VB6_SMOKE_TEST: PASS")
	quit(1 if failed else 0)
