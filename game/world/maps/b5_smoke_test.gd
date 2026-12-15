extends SceneTree

const TEMP := "user://b5_test_progress.json"
const STYLE := preload("res://game/world/shaders/ToonStyle.gd")
var failed := false
var requests: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		failed = true
		push_error("B5: " + what)


func _cleanup() -> void:
	for path in [TEMP, TEMP + ".tmp"]:
		if FileAccess.file_exists(path):
			_check(DirAccess.remove_absolute(path) == OK, "Temporary save cleanup")


func _exercise(loader: Node, progress: Node) -> bool:
	await loader.go_to("hub")
	var hub: Node = loader.get_current_map_node()
	if not hub or not hub.has_method("play_unlock_animation"):
		return false
	var env: Environment = hub.get_node("WorldEnvironment").environment
	_check(env.tonemap_mode == Environment.TONE_MAPPER_FILMIC and env.glow_enabled and is_equal_approx(env.glow_hdr_threshold, STYLE.GLOW_THRESHOLD) and is_zero_approx(env.glow_bloom), "Filmic and threshold glow")
	_check(STYLE.is_toon(hub.board.copper) and hub.board.copper.get_meta("toon_palette") == "hub", "Hub toon material")
	for part in ["Capacitors","CoolingFan","BatteryBlock","RAMBridge","Waypoint","patrol_spawn_0","patrol_spawn_1"]:
		_check(hub.board.has_node(part), part)
	var rotation: float = hub.board.fan.rotation.y
	await process_frame
	await process_frame
	_check(rotation != hub.board.fan.rotation.y, "Fan spins")
	_check(hub.avatar.scene_file_path == "res://Player.tscn" and has_group("player") and get_nodes_in_group("player").size() == 1, "Canonical player")
	var triangles := 0
	for mesh in hub.find_children("*","MeshInstance3D",true,false):
		if not mesh.is_visible_in_tree():
			continue
		var mat: Material = mesh.material_override
		if STYLE.is_toon(mat):
			_check(mat.get_shader_parameter("emission_color") != STYLE.INTEL_BLUE, "Locked hub accent")
		if mesh.mesh:
			triangles += mesh.mesh.get_faces().size() / 3
	print("Visible mesh triangles=", triangles)
	_check(triangles < 150000, "Geometry budget")
	for id in hub.CHIPS:
		var pad: Dictionary = hub.stations[id]
		_check(pad.tarp.name == "tarp_" + id and pad.tarp.visible and pad.label.text == "???", id)
	hub.workshop_requested.connect(func(): requests.append("workshop"))
	hub.card_album_requested.connect(func(): requests.append("album"))
	var action := InputEventAction.new()
	action.action = "interact"
	action.pressed = true
	for id in ["workshop_terminal","card_album_terminal"]:
		var terminal := hub.board.get_node(id) as Area3D
		_check(terminal != null, id)
		hub.avatar.global_position = terminal.global_position
		for frame in 4:
			await physics_frame
		_check(hub.nearby == id and hub.prompt.text.begins_with("[F]"), "Walk-up " + id)
		hub._unhandled_input(action)
	_check(requests == ["workshop","album"], "Terminal signals")
	progress.collect_card("thermal_guard")
	await physics_frame
	await physics_frame
	_check(hub.terminals.card_album_terminal.get_node("Count").text == "CARDS  /  1", "Live album count")
	progress.unlock("cpu")
	hub.play_unlock_animation("cpu",true)
	var cpu: Dictionary = hub.stations.cpu
	_check(not cpu.tarp.visible and cpu.label.text == "CPU" and cpu.frame.material_override == hub.board.green, "CPU stamp")
	_check(cpu.fuse.size() > 0 and hub.stations.thermal.open, "Fuse and repair bay")
	for part in cpu.fuse:
		_check(part.material_override == hub.board.green, "Lit CPU trace")
	progress.unlock("gpu")
	hub.play_unlock_animation("gpu",true)
	_check(hub._dialog.visible, "Automatic secret after GPU")
	hub.trigger_secret_npu_reveal()
	_check(hub._dialog.visible and hub._answer.is_visible_in_tree(), "Secret prompt")
	_check(not hub.submit_secret_consent("no") and not progress.secret_unlocked, "Reject no")
	_check(hub.submit_secret_consent("yes") and progress.secret_unlocked, "Accept yes")
	_check(not hub.stations.npu.tarp.visible and hub.stations.npu.label.text == "NPU" and not hub.stations.npu.done, "NPU exposed, unfinished")
	_check(not hub.stations.final.open and hub.stations.npu.frame.material_override != hub.board.green, "No early unlock")
	_check(progress.load_progress(TEMP) and progress.secret_unlocked, "Consent saved")
	progress.unlock("npu")
	hub.play_unlock_animation("npu",true)
	return hub.stations.final.open and hub.camera.current


func _run() -> void:
	_cleanup()
	if failed:
		quit(1)
		return
	var loader := root.get_node("LevelLoader")
	var progress := root.get_node("Progress")
	progress._autosave_path = TEMP
	progress.reset_progress()
	var complete: Variant = await _exercise(loader,progress)
	_check(complete == true, "Hub loop")
	await loader.unload_current_map()
	await process_frame
	_cleanup()
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	print("Orphans=", orphans)
	_check(orphans == 0, "Orphans")
	print("B5_SMOKE_TEST: ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)
