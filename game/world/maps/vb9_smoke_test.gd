extends SceneTree

const TEMP := "user://vb9_test_progress.json"
const ID := "level_4_final"
const ROSTERS := [{"villain_blaze":1,"villain_venom":1},{"boss_cloud_core":1}]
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
		push_error("VB9: " + message)


func _schema() -> void:
	var mission: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://game/missions/data/level_4_final.json"))
	if not mission is Dictionary:
		_check(false,"Invalid JSON")
		return
	var expected := {"id":ID,"map":loader.map_registry[ID],"kind":"main","unlocks":"final",
		"title":"Level 4: The Showdown","requires":["cpu","gpu","npu"],"proof":"",
		"palette":"final","side_tip":"","reward_chip":""}
	for field in expected:
		_check(mission.get(field) == expected[field],"Field " + field)
	_check(mission.get("waves") is Array and mission.waves.size() == 2,"Two phases")
	_check(not JSON.stringify(mission.waves).contains("villain_ghost"),"Tier 1 only")


func _markers(map: Node) -> void:
	for key in ["spawn_player","boss_spawn","proof_camera"]:
		var marker := get_first_node_in_group(key)
		_check(marker is Marker3D and marker.name == key and map.is_ancestor_of(marker),key)
	for group in ["cable_anchor"]:
		_check(get_nodes_in_group(group).size() == 4,group)
		for i in 4:
			var key := "%s_%d" % [group,i]
			var node := get_first_node_in_group(key)
			_check(node != null and node.is_in_group(group) and node.name == key and map.is_ancestor_of(node),key)
			_check(node is Area3D,key+" type")
	var region := map.get_node_or_null("NavigationRegion3D") as NavigationRegion3D
	_check(region != null and region.navigation_mesh.get_polygon_count() > 0,"Navigation")
	_check(map.get_warmup_resources().size() >= 24,"Warm-up")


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
	map.level_completed.connect(func(id,success): results.append([id,success]))
	_check(map.get_level_state() == "ready","Initial state")
	map.start_level()
	_roster(1)
	for i in 4:
		_check(map.layout.cables[i].visible,"Cable linked")
		_check(map.cut_cable(i),"Cut cable %d" % i)
		_check(not map.cut_cable(i),"Duplicate cut")
		_check(not map.layout.cables[i].visible,"Cable hidden")
		_check(map.layout.anchors[i].get_node("Badge").text.contains("[SEVERED]"),"Badge")
	_check(map.get_cut_cable_count() == 4 and map.are_all_cables_cut(),"Cables severed")
	_roster(2)
	for rival in map._rivals:
		_check(rival.is_inside_tree() and rival.get_meta("rebooted_free",false),"Rivals free")
	map.trigger_fail("test_fail")
	_check(map.get_level_state() == "failed" and not progress.is_unlocked("final"),"Failure")
	for i in 3:
		await process_frame
	map.start_level()
	_check(map.get_cut_cable_count() == 0,"Retry reset")
	_roster(1)
	map.clear_current_wave_for_test()
	_roster(2)
	map.clear_current_wave_for_test()
	for i in 4:
		await process_frame
	_check(map.get_level_state() == "won" and progress.is_unlocked("final"),"Victory")
	var lines := []
	for label in map._card.get_children():
		lines.append(label.text)
	_check(map._card.is_visible_in_tree(),"Card shown")
	for message in ["Intel AI PC unlocked. You are worthy.","Intel Core Ultra 5 · 7 · 9, AI PC","Played on: Core Ultra 5 125H",
		"Work goes to the right core","The GPU draws in parallel","The NPU keeps AI private and efficient on the device"]:
		_check(lines.has(message),message)
	progress.reset_progress()
	_check(progress.load_progress(TEMP) and progress.is_unlocked("final"),"Final persisted")
	map._return.pressed.emit()
	while loader.is_loading:
		await process_frame
	var hub: Node = loader.get_current_map_node()
	_check(loader.current_map_id == "hub" and hub.ending,"Board flip on return")
	Engine.time_scale = 5.0
	await create_timer(3.1).timeout
	Engine.time_scale = 1.0
	_check(hub.card.visible,"Board flip complete")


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
	print("VB9_SMOKE_TEST: FAIL" if failed else "VB9_SMOKE_TEST: PASS")
	quit(1 if failed else 0)
