extends SceneTree

const TEMP := "user://vb7_test_progress.json"
const ID := "level_2_gpu"
const ROSTERS := [
	{"pixel_swarm":1,"polygon_brute":1},
	{"pixel_swarm":2,"shader_wisp":1},
	{"pixel_swarm":2,"polygon_brute":1,"shader_wisp":1},
	{"boss_frame_dropper":1,"pixel_swarm":1,"shader_wisp":1},
]
var loader: Node
var factory: Node
var progress: Node
var results := []
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error("VB7: " + message)


func _schema() -> void:
	var mission: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://game/missions/data/level_2_gpu.json"))
	if not mission is Dictionary:
		_check(false,"Invalid JSON")
		return
	var expected := {"id":ID,"map":loader.map_registry[ID],"kind":"main","unlocks":"gpu",
		"title":"Level 2: The Render Forge","requires":["cpu"],"proof":"gpu_info",
		"palette":"gpu","side_tip":"","reward_chip":""}
	for field in expected:
		_check(mission.get(field) == expected[field],"Field " + field)
	_check(mission.get("waves") is Array and mission.waves.size() == 4,"Four waves")


func _markers(map: Node) -> void:
	for key in ["spawn_player","boss_spawn","proof_camera"]:
		var marker := get_first_node_in_group(key)
		_check(marker is Marker3D and marker.name == key and map.is_ancestor_of(marker),key)
	for group in ["arc_pillar","district"]:
		_check(get_nodes_in_group(group).size() == 4,group)
		for i in 4:
			var key := "%s_%d" % [group,i]
			var node := get_first_node_in_group(key)
			_check(node != null and node.is_in_group(group) and node.name == key and map.is_ancestor_of(node),key)
			_check(node is Area3D if group == "arc_pillar" else node is Marker3D,key+" type")
	var region := map.get_node_or_null("NavigationRegion3D") as NavigationRegion3D
	_check(region != null and region.navigation_mesh.get_polygon_count() > 0,"Navigation")
	_check(map.get_warmup_resources().size() >= 24,"Warm-up")


func _districts(map: Node, count: int) -> void:
	for i in 4:
		var expected := i < count
		_check(map.is_district_rendered(i) == expected,"District state %d" % i)
		var district: Node = map.layout.districts[i]
		var badge := district.get_node("Status") as Label3D
		_check(badge.text.contains("[RENDERED]" if expected else "[WIREFRAME]"),"District badge")
		for mesh in district.find_children("*","MeshInstance3D",true,false):
			var material := mesh.material_override as ShaderMaterial
			_check(map.layout.kit.get_palette_id(material) == 2,"GPU palette")
			_check(material.get_shader_parameter("wireframe_mix") == (0.0 if expected else 1.0),"District material isolation")
			_check(material.get_shader_parameter("desaturate") == (0.0 if expected else 1.0),"District colour isolation")


func _roster(wave: int) -> void:
	var roster := {}
	for unit in factory.get_active_enemies():
		var kind: String = unit.get_meta("enemy_type")
		roster[kind] = roster.get(kind,0)+1
	_check(roster == ROSTERS[wave-1] and factory.active_count() <= 8,"Wave %d" % wave)
	print("Wave ",wave,"  ",roster)


func _exercise() -> void:
	await loader.go_to(ID)
	var map: Node = loader.get_current_map_node()
	if not map or not map.has_method("start_level"):
		_check(false,"Map load")
		return
	_markers(map)
	_districts(map,0)
	map.level_completed.connect(func(id,success): results.append([id,success]))
	_check(map.get_level_state() == "ready","Ready")
	map.start_level()
	_roster(1)
	_check(map.get_level_state() == "active" and map.frame_meter == 75.0,"Start")
	map.set_pillar_held(0,true)
	map.set_pillar_held(1,true)
	_check(map.get_held_pillar_count() == 2,"Two pillars")
	for i in 68:
		await physics_frame
	_check(map.frame_meter > 75.0 and map.frame_meter <= 100.0,"Charge")
	for unit in factory.get_active_enemies():
		_check(unit.hp < unit.max_hp,"Parallel burst damage")
	map.render_district(0)
	_districts(map,1)
	map.revert_district_to_wireframe(0)
	_districts(map,0)
	map.trigger_fail("frame_drop")
	_check(map.get_level_state() == "failed" and not progress.is_unlocked("gpu"),"Fail")
	for i in 3:
		await process_frame
	map.start_level()
	_check(map.get_held_pillar_count() == 0 and map.frame_meter == 75.0,"Retry reset")
	map._avatar.position = Vector3(-10,0.1,10)
	for i in 5:
		await physics_frame
	_check(map.get_held_pillar_count() == 1,"Physical entry")
	map._avatar.position = map.get_node("spawn_player").position
	for i in 5:
		await physics_frame
	_check(map.get_held_pillar_count() == 0,"Physical exit")
	for wave in range(1,5):
		_roster(wave)
		if wave == 4:
			var before: float = map.frame_meter
			for i in 12:
				await physics_frame
			_check(map.frame_meter < before,"Boss drain")
			map.set_pillar_held(3,true)
			for i in 15:
				await physics_frame
			_check(map.frame_meter > before,"Boss recovery")
		map.clear_current_wave_for_test()
		for i in 4:
			await process_frame
		_districts(map,wave)
	_check(map.get_level_state() == "won" and progress.is_unlocked("gpu"),"GPU unlock")
	progress.reset_progress()
	_check(progress.load_progress(TEMP) and progress.is_unlocked("gpu"),"GPU persisted")


func _cleanup() -> void:
	for path in [TEMP,TEMP+".tmp"]:
		if FileAccess.file_exists(path):
			_check(DirAccess.remove_absolute(path) == OK,"Temp file removal")


func _run() -> void:
	loader = root.get_node("LevelLoader")
	factory = root.get_node("EnemyFactory")
	progress = root.get_node("Progress")
	_cleanup()
	_schema()
	if failed:
		quit(1)
		return
	var original: Dictionary = progress.to_dict()
	var original_path: String = progress._autosave_path
	progress._autosave_path = TEMP
	progress.reset_progress()
	await _exercise()
	_check(results == [[ID,false],[ID,true]],"Completion signals")
	await loader.unload_current_map()
	progress._autosave_path = original_path
	progress.from_dict(original)
	_cleanup()
	await process_frame
	await process_frame
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	print("Orphans=",orphans)
	_check(orphans == 0 and factory.active_count() == 0,"Cleanup")
	print("VB7_SMOKE_TEST: FAIL" if failed else "VB7_SMOKE_TEST: PASS")
	quit(1 if failed else 0)
