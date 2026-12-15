extends SceneTree

const MAPS := ["hub", "level_1_cpu", "level_2_gpu", "level_3_npu", "level_4_final", "side_thermal"]
const PLAYER := "res://Player.tscn"
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, description: String) -> void:
	if not ok:
		failed = true
		push_error(description)


func _run() -> void:
	var loader := root.get_node("LevelLoader")
	var progress := root.get_node("Progress")
	progress.reset_progress()
	progress.secret_unlocked = true
	var previous: WeakRef
	for id in MAPS:
		await loader.go_to(id)
		if previous:
			_check(previous.get_ref() == null, "Previous Player still alive")
		var map: Node = loader.get_current_map_node()
		var players := get_nodes_in_group("player")
		if not map or players.size() != 1:
			_check(false, "Missing map or wrong Player count in " + id)
			continue
		var player: CharacterBody3D = players[0]
		previous = weakref(player)
		var marker := map.find_child("spawn_player", true, false) as Marker3D
		_check(player.scene_file_path == PLAYER, "Wrong scene in " + id)
		_check(player.global_position.is_equal_approx(marker.global_position), "Spawn in " + id)
		var cam := map.get_node("HubCamera") if id == "hub" else player.get_node("CameraPivot/SpringArm3D/Camera3D")
		_check(root.get_camera_3d() == cam, "Camera in " + id)
		if id != "hub":
			map._set_view(true)
			_check(root.get_camera_3d() != cam, "Tactical view in " + id)
			map._set_view(false)
			_check(root.get_camera_3d() == cam, "Camera restoration in " + id)
	await loader.unload_current_map()
	_check(not has_group("player"), "Owned Player after unload")

	# A caller-owned Player must survive map replacement with its state intact.
	var borrowed: CharacterBody3D = load(PLAYER).instantiate()
	borrowed.process_mode = Node.PROCESS_MODE_DISABLED
	var host := Node3D.new()
	host.position = Vector3(4, 1, -7)
	root.add_child(host)
	host.add_child(borrowed)
	for id in ["hub", "level_1_cpu"]:
		if id == "level_1_cpu":
			borrowed.remove_from_group("player")
		await loader.go_to(id)
		var map: Node = loader.get_current_map_node()
		_check(map._rig.body == borrowed and root.find_children("Player", "CharacterBody3D", true, false).size() == 1, "Duplicate in " + id)
		var marker := map.find_child("spawn_player", true, false) as Marker3D
		_check(borrowed.global_position.is_equal_approx(marker.global_position), "Reused spawn in " + id)
		_check(root.get_camera_3d().name == ("HubCamera" if id == "hub" else "Camera3D"), "Reused camera in " + id)
	await loader.unload_current_map()
	_check(is_instance_valid(borrowed) and borrowed.is_inside_tree(), "External Player lifetime")
	host.queue_free()
	await process_frame
	await process_frame
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	print("Orphans=", orphans)
	_check(orphans == 0, "Player cleanup")
	print("V3_PLAYER_SMOKE_TEST: ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)
