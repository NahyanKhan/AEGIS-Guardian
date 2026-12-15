extends SceneTree

const TEMP := "user://vb10_test_progress.json"
const DATA := "res://game/missions/data/side_thermal.json"
const TYPES := ["heat_imp", "vent_blocker", "boss_thermal"]
var failed := false
var loader: Node
var progress: Node
var factory: Node
var arena: Node
var completions: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, description: String) -> bool:
	if not condition:
		failed = true
		push_error("VB10: " + description)
	return condition


func _schema() -> bool:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	if not _check(data is Dictionary, "Mission JSON"):
		return false
	var expected := {
		"id":"side_thermal", "title":"Side Mission: Thermal Meltdown",
		"map":"res://game/world/maps/side_thermal.tscn", "kind":"side",
		"unlocks":"", "requires":["cpu"], "proof":"", "palette":"thermal",
		"reward_chip":"thermal_guard",
		"side_tip":"Keep laptop vents unobstructed and fans clean so hybrid cores sustain peak performance without thermal throttling."
	}
	for field in expected:
		_check(data.get(field) == expected[field], field)
	_check(loader.map_registry.get("side_thermal") == expected.map, "Map registry")
	if not _check(data.get("waves") is Array and data.waves.size() == 2, "Two waves"):
		return false
	for entries in data.waves:
		var count := 0
		for entry in entries:
			_check(entry.archetype in TYPES and entry.count > 0 and not entry.spawn_zone.is_empty(), "Thermal roster")
			count += int(entry.count)
		_check(count >= 4 and count <= 6, "Wave size")
	return not failed


func _roster() -> void:
	var expected := {}
	for entry in arena.mission.waves[arena.wave - 1]:
		expected[entry.archetype] = int(entry.count)
	var actual := {}
	for unit in factory.get_active_enemies():
		_check(unit.get_meta("is_v3_stub", false) and unit.get_parent() == arena, "Factory stub")
		var kind: String = unit.get_meta("enemy_type")
		actual[kind] = actual.get(kind, 0) + 1
	_check(actual == expected and factory.active_count() <= 8, "Wave %d roster" % arena.wave)
	var triangles := 0
	for item in arena.find_children("*", "MeshInstance3D", true, false):
		if item.mesh:
			triangles += item.mesh.get_faces().size() / 3
	print("Wave ", arena.wave, " ", actual, " Mesh triangles=", triangles)
	_check(triangles < 150000, "Geometry budget")


func _frames() -> void:
	for i in 4:
		await process_frame


func _exercise() -> bool:
	await loader.go_to("side_thermal")
	arena = loader.get_current_map_node()
	if not _check(arena != null and arena.has_method("start_level"), "Map load"):
		return false
	_check(arena.get_level_state() == "ready", "Ready")
	var spawn := arena.get_node("spawn_player")
	_check(spawn is Marker3D and spawn.is_in_group("spawn_player"), "Spawn")
	var nav := arena.get_node("NavigationRegion3D") as NavigationRegion3D
	_check(nav and nav.navigation_mesh and nav.navigation_mesh.get_polygon_count() > 0, "Walkable mesh")
	_check(get_nodes_in_group("fan_node").size() == 3, "Three fans")
	for i in 3:
		var fan := arena.get_node("fan_node_%d" % i)
		_check(fan is Area3D and fan.is_in_group(fan.name) and fan.is_in_group("fan_node"), "Fan groups")
		_check(fan.get_node("Badge").text.contains("STALLED"), "Stalled badge")
	_check(arena.find_children("*", "DirectionalLight3D", true, false).size() == 1, "Sun")
	_check(arena.find_children("*", "OmniLight3D", true, false).size() <= 4, "Light budget")
	arena.start_level()
	_roster()
	arena.trigger_win()
	_check(arena.get_level_state() == "active" and not progress.sides_done.thermal, "Win guard")
	_check(not arena.restart_fan(-1) and not arena.restart_fan(3), "Invalid fan")
	for i in 4:
		var before: float = arena.heat_meter
		arena._physics_process(1.0)
		_check(is_equal_approx(arena.heat_meter, before + [4.5, 2.0, 0.5, -6.0][i]), "Heat rate %d" % i)
		if i < 3:
			_check(arena.restart_fan(i) and not arena.restart_fan(i), "Single restart")
			_check(arena.fans[i].get_node("Badge").text.contains("COOLING"), "Cooling badge")
	_check(arena.get_restarted_fan_count() == 3 and arena.are_all_fans_running(), "All running")
	var rotor: Node3D = arena.fans[0].get_node("Rotor")
	var angle := rotor.rotation.y
	var hud: Node = load("res://game/ui/CombatHUD.tscn").instantiate()
	arena.add_child(hud)
	await _frames()
	_check(not is_equal_approx(rotor.rotation.y, angle), "Rotor motion")
	_check(hud._meters.has("CORE TEMPERATURE") and not arena._bar.visible, "Mounted heat meter")
	arena.trigger_fail("overheat")
	_check(not hud._meters.has("CORE TEMPERATURE"), "Release heat meter")
	hud.queue_free()
	_check(arena.get_level_state() == "failed" and not progress.sides_done.thermal, "Fail")
	await _frames()
	arena.start_level()
	_check(arena.heat_meter == 55.0 and arena.get_restarted_fan_count() == 0, "Retry reset")
	arena.heat_meter = 99.0
	arena._physics_process(1.0)
	_check(arena.get_level_state() == "failed" and arena.heat_meter == 100.0, "Shutdown")
	await _frames()
	arena.start_level()
	arena._avatar.position = arena.fans[0].position
	for i in 4:
		await physics_frame
	var interact := InputEventAction.new()
	interact.action = "interact"
	interact.pressed = true
	root.push_input(interact)
	_check(arena.get_restarted_fan_count() == 1, "Interaction zone")
	_check(arena.restart_fan(1) and arena.restart_fan(2), "Restore cooling")
	var player := Node3D.new()
	player.add_to_group("player")
	var camera := Camera3D.new()
	player.add_child(camera)
	arena.add_child(player)
	arena.clear_current_wave_for_test()
	await _frames()
	_check(camera.current and arena._camera == null and arena._avatar == null, "Camera handoff")
	_check(arena.wave == 2 and arena.get_level_state() == "active", "Second wave")
	_roster()
	arena.clear_current_wave_for_test()
	await _frames()
	_check(arena.get_level_state() == "won" and progress.sides_done.thermal, "Victory")
	_check(completions == ["thermal"], "Single side completion")
	_check(progress.load_progress(TEMP) and progress.sides_done.thermal, "Saved completion")
	arena._return.pressed.emit()
	while loader.is_loading:
		await process_frame
	var hub: Node = loader.get_current_map_node()
	return _check(loader.current_map_id == "hub" and hub.stations.thermal.done, "Hub port complete")


func _run() -> void:
	loader = root.get_node("LevelLoader")
	progress = root.get_node("Progress")
	factory = root.get_node("EnemyFactory")
	for path in [TEMP, TEMP + ".tmp"]:
		if FileAccess.file_exists(path) and DirAccess.remove_absolute(path) != OK:
			printerr("VB10_SMOKE_TEST: FAIL (stale save)")
			quit(1)
			return
	progress._autosave_path = TEMP
	progress.reset_progress()
	progress.side_mission_completed.connect(func(id: String): completions.append(id))
	progress.unlock("cpu")
	if _schema():
		var complete: Variant = await _exercise()
		_check(complete == true, "Full loop")
	await loader.unload_current_map()
	await create_timer(0.45).timeout
	for path in [TEMP, TEMP + ".tmp"]:
		if FileAccess.file_exists(path):
			_check(DirAccess.remove_absolute(path) == OK, "Cleanup")
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	print("Orphans=", orphans)
	_check(orphans == 0 and factory.active_count() == 0, "No orphan nodes or enemies")
	print("VB10_SMOKE_TEST: ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)
