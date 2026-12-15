extends SceneTree

const REGISTRY := preload("res://game/proof/ProofRegistry.gd")
var failed := false
var completed := []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, description: String) -> void:
	if not ok:
		failed = true
		push_error("VB11: " + description)


func _run() -> void:
	var arena := Node3D.new()
	root.add_child(arena)
	var marker := Marker3D.new()
	marker.name = "proof_camera"
	marker.add_to_group("proof_camera")
	marker.position = Vector3(2,5,7)
	arena.add_child(marker)
	var original := Camera3D.new()
	arena.add_child(original)
	original.make_current()
	root.scaling_3d_scale = 0.75
	var overlay := REGISTRY.create_proof_overlay()
	arena.add_child(overlay)
	overlay.proof_finished.connect(func(id, result): completed.append([id,result]))
	var levels := ["level_1_cpu","level_2_gpu","level_3_npu"]
	var kinds := ["cpu_burst","gpu_info","npu_switch"]
	for i in 3:
		var id: String = kinds[i]
		var mission: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
			"res://game/missions/data/%s.json" % levels[i]))
		_check(REGISTRY.get_proof_for_level(levels[i]) == id and mission.proof == id,levels[i])
		overlay.play_proof(id,arena,0.25)
		var deadline := Time.get_ticks_msec()+1200
		while overlay.get_last_result().is_empty() and Time.get_ticks_msec() < deadline:
			await process_frame
		var data: Dictionary = overlay.get_last_result()
		_check(data.get("kind") == id and not str(data.get("summary","")).is_empty(),"Result")
		_check(data.get("badge") == ("[LIVE]" if data.get("live") else "[OFFLINE SNAPSHOT]"),"Badge")
		_check(root.get_camera_3d() != original,"Proof camera")
		if DisplayServer.get_name() == "headless":
			_check(data.get("live") == false and data.has("logical_cores"),"Offline fallback")
		elif id == "gpu_info":
			_check(is_equal_approx(root.scaling_3d_scale,1.0),"Full resolution preview")
		overlay.skip_proof()
		overlay.skip_proof()
		_check(completed.size() == i+1 and completed.back() == [id,data],"Signal")
		_check(original.current and is_equal_approx(root.scaling_3d_scale,0.75),"Camera and scale restored")
		print(id," ",data.get("badge"))
		await process_frame
	arena.queue_free()
	await process_frame
	await process_frame
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_check(orphans == 0 and completed.size() == 3,"Cleanup")
	print("Orphans=",orphans)
	print("VB11_SMOKE_TEST: FAIL" if failed else "VB11_SMOKE_TEST: PASS")
	quit(1 if failed else 0)
