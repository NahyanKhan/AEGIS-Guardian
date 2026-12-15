extends SceneTree

const TEMP := "user://vb8_test_progress.json"
const ID := "level_3_npu"
const ROSTERS := [
	{"echo_drone":2,"cloud_leech":2},
	{"echo_drone":2,"pattern_warden":2,"cloud_leech":2},
	{"pattern_warden":2,"cloud_leech":2,"echo_drone":2},
	{"boss_mirror":1,"cloud_leech":1,"echo_drone":2},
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
		push_error("VB8: " + message)


func _schema() -> void:
	var mission: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://game/missions/data/level_3_npu.json"))
	if not mission is Dictionary:
		_check(false,"Invalid JSON")
		return
	var expected := {"id":ID,"map":loader.map_registry[ID],"kind":"main","unlocks":"npu",
		"title":"Level 3: The Neural Vault","requires":["cpu","gpu"],"proof":"npu_switch",
		"palette":"npu","adaptivity":0.9,"side_tip":"","reward_chip":""}
	for field in expected:
		_check(mission.get(field) == expected[field],"Field " + field)
	_check(mission.get("waves") is Array and mission.waves.size() == 4,"Four waves")


func _markers(map: Node) -> void:
	for key in ["spawn_player","boss_spawn","proof_camera"]:
		var marker := get_first_node_in_group(key)
		_check(marker is Marker3D and marker.name == key and map.is_ancestor_of(marker),key)
	for group in ["exit_portal","orb_spawn"]:
		_check(get_nodes_in_group(group).size() == 4,group)
		for i in 4:
			var key := "%s_%d" % [group,i]
			var node := get_first_node_in_group(key)
			_check(node != null and node.is_in_group(group) and node.name == key and map.is_ancestor_of(node),key)
			_check(node is Area3D if group == "exit_portal" else node is Marker3D,key+" type")
	var region := map.get_node_or_null("NavigationRegion3D") as NavigationRegion3D
	_check(region != null and region.navigation_mesh.get_polygon_count() > 0,"Navigation")
	_check(map.get_warmup_resources().size() >= 24,"Warm-up")


func _roster(wave: int) -> void:
	var roster := {}
	for unit in factory.get_active_enemies():
		var kind: String = unit.get_meta("enemy_type")
		_check(is_equal_approx(unit.get_meta("adaptivity"),0.9),"Adaptivity")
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
	var accepted := []
	map.secret_reveal_accepted.connect(func(): accepted.append(true))
	map.play_secret_reveal()
	_check(not map.submit_secret_answer("no") and not progress.secret_unlocked,"Reject no")
	for answer in [" YES ","y","Ha","ok","okay","sure","yeah","yep"]:
		_check(map.is_yes_answer(answer),"Answer "+answer)
	_check(map.submit_secret_answer("haan") and progress.secret_unlocked and accepted.size()==1,"Accept haan")
	_check(progress.load_progress(TEMP) and progress.secret_unlocked,"Secret saved")
	for mode in ["npu","cpu","gpu"]:
		_check(map.get_energy_drain_rate(mode) == {"npu":1.0,"cpu":12.0,"gpu":16.0}[mode],"Rate "+mode)
	map.pulse_neurons(1.5)
	_check(map.layout.surfaces[0].get_shader_parameter("pulse_intensity") == 1.5,"Pulse")
	await create_timer(1.0).timeout
	_check(is_equal_approx(map.layout.surfaces[0].get_shader_parameter("pulse_intensity"),0.35),"Pulse decay")
	root.get_node("AILink").emit_signal("intent_dispatched",1,"idle",[])
	_check(map.layout.surfaces[0].get_shader_parameter("pulse_intensity") > 1.5,"Intent pulse")
	map.start_level()
	_roster(1)
	_check(map.get_level_state() == "active" and map.get_vault_energy() == 100.0,"Start")
	map.report_orb_stolen(0)
	_check(map.get_privacy_score() == 75.0 and not map.layout.orbs[0].visible,"Theft")
	map.report_orb_saved(0)
	_check(map.orbs_saved_count == 1 and map.layout.orbs[0].visible,"Restore")
	map.trigger_fail("privacy_breach")
	_check(map.get_level_state() == "failed" and not progress.is_unlocked("npu"),"Fail")
	for i in 3:
		await process_frame
	map.start_level()
	_check(map.get_privacy_score() == 100.0 and map.orbs_saved_count == 0,"Retry")
	for wave in range(1,5):
		_roster(wave)
		map.clear_current_wave_for_test()
		for i in 4:
			await process_frame
	_check(map.get_level_state() == "won" and progress.is_unlocked("npu"),"NPU unlock")
	progress.reset_progress()
	_check(progress.load_progress(TEMP) and progress.is_unlocked("npu"),"NPU persisted")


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
	print("VB8_SMOKE_TEST: FAIL" if failed else "VB8_SMOKE_TEST: PASS")
	quit(1 if failed else 0)
