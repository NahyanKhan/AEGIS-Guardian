extends SceneTree

const TEMP := "user://vb4_test_progress.json"
var failed := false
var progress: Node
var loader: Node


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, description: String) -> void:
	if not condition:
		failed = true
		push_error("VB4: " + description)


func _load_hub() -> Node:
	await loader.go_to("hub")
	var hub: Node = loader.get_current_map_node()
	_check(hub != null and loader.current_map_id == "hub", "Hub load")
	return hub


func _chips(hub: Node, completed: int) -> void:
	for i in 3:
		var id: String = ["cpu", "gpu", "npu"][i]
		var pad: Dictionary = hub.stations[id]
		var fog: float = pad.fog.get_shader_parameter("fog_amount")
		var pulse: float = pad.fog.get_shader_parameter("pulse_amount")
		_check(pad.label.text == (id.to_upper() if i < completed else "???"), id + " label")
		_check(is_zero_approx(fog) if i < completed else fog > 0.9, id + " fog")
		_check((pulse > 0.9) == (i == completed), id + " beacon")
		_check(pad.open == (i <= completed), id + " access")
		_check(hub.pill.text.contains(id.to_upper()) == (i < completed), id + " HUD")
	for port in hub.PORTS:
		_check(hub.stations[port].open == (completed > 0), port + " gate")
	_check(hub.stations.final.open == (completed == 3), "Centre gate")


func _exercise() -> void:
	var hub := await _load_hub()
	if not hub:
		return
	_chips(hub, 0)
	_check(hub.status.text == "I/O ready for Level 1", "Initial status")
	_check(hub.get_node("BoardRoot/spawn_player").is_in_group("spawn_player"), "Spawn marker")
	_check(hub.stations.size() == 8 and hub.avatar != null, "Pads and avatar")
	var nav := hub.get_world_3d().navigation_map as RID
	await physics_frame
	await physics_frame
	var route := NavigationServer3D.map_get_path(nav, Vector3(0,0,10), Vector3(-14,0,1), true)
	_check(route.size() >= 2, "Walkable navigation")
	progress.unlock("cpu")
	await hub._reveal.finished
	_chips(hub, 1)
	_check(progress.save_progress(TEMP), "CPU save")
	hub = await _load_hub()
	if not hub:
		return
	_chips(hub, 1)
	hub.avatar.position = Vector3(-16.5,0.05,15.6)
	for i in 5:
		await physics_frame
	_check(hub.nearby == "thermal", "Walk-on trigger")
	if not loader.has_map("side_thermal"):
		var event := InputEventAction.new()
		event.action = "interact"
		event.pressed = true
		hub._unhandled_input(event)
		_check(hub.prompt.text == "Port offline (Tier 2)", "Missing port fallback")
	progress.unlock("gpu")
	await hub._reveal.finished
	_chips(hub, 2)
	_check(not progress.secret_unlocked and hub.stations.npu.open, "NPU access after GPU")
	progress.unlock("npu")
	await hub._reveal.finished
	progress.mark_side_done("thermal")
	_check(progress.save_progress(TEMP), "Full save")
	progress.reset_progress()
	_check(progress.load_progress(TEMP), "Full reload")
	hub = await _load_hub()
	if not hub:
		return
	_chips(hub, 3)
	_check(hub.stations.thermal.done and hub.stations.thermal.state.text.contains("COMPLETE"), "Thermal badge")
	await hub.play_board_flip_ending()
	_check(is_equal_approx(absf(hub.board.rotation.x), PI), "Board rotation")
	_check(hub.card.visible and hub.card.modulate.a > 0.99, "Ending card visibility")
	var lines := []
	for label in hub.card.find_children("*", "Label", true, false):
		lines.append(label.text)
	for expected in ["Intel AI PC unlocked. You are worthy.", "Intel Core Ultra 5 · 7 · 9, AI PC", "Played on: Core Ultra 5 125H"]:
		_check(lines.has(expected), "Missing " + expected)


func _run() -> void:
	progress = root.get_node("Progress")
	loader = root.get_node("LevelLoader")
	if FileAccess.file_exists(TEMP) or FileAccess.file_exists(TEMP + ".tmp"):
		push_error("VB4: temporary save already exists, refusing to overwrite")
		quit(1)
		return
	var original: Dictionary = progress.to_dict()
	var original_path: String = progress._autosave_path
	progress._autosave_path = TEMP
	progress.reset_progress()
	Engine.time_scale = 5.0
	await _exercise()
	Engine.time_scale = 1.0
	await loader.unload_current_map()
	progress._autosave_path = original_path
	progress.from_dict(original)
	if FileAccess.file_exists(TEMP):
		_check(DirAccess.remove_absolute(TEMP) == OK, "Temporary save cleanup")
	await process_frame
	await process_frame
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_check(orphans == 0, "Orphan nodes remain")
	print("Orphans=", orphans)
	print("VB4_SMOKE_TEST: FAIL" if failed else "VB4_SMOKE_TEST: PASS")
	quit(1 if failed else 0)
