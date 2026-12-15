extends SceneTree

const TEMP := "user://vb13_e2e_progress.json"
const LEVELS := {"cpu":"level_1_cpu", "gpu":"level_2_gpu", "npu":"level_3_npu"}
var loader: Node
var progress: Node
var main: Node
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> bool:
	if not ok:
		failed = true
		push_error("VB13: " + what)
	return ok


func _arrived(id: String) -> bool:
	var deadline := Time.get_ticks_msec() + 15000
	while loader.is_loading and Time.get_ticks_msec() < deadline:
		await process_frame
	return _check(not loader.is_loading and loader.current_map_id == id and is_instance_valid(loader.get_current_map_node()), "Arrival " + id)


func _press(code: Key) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.physical_keycode = code
	key.pressed = true
	root.push_input(key)
	var release := key.duplicate() as InputEventKey
	release.pressed = false
	root.push_input(release)


func _pause() -> bool:
	_press(KEY_ESCAPE)
	return _check(paused and is_instance_valid(main._screen) and main._screen.has_signal("hub"), "Pause menu")


func _campaign():
	_check(main._screen.get_node_or_null("ClassicArena") == null, "No classic split")
	main._screen.get_node("QuickPlay").pressed.emit()
	_check(main._screen.get_node("QuickCPU").visible, "Quick Play tiles")
	main._screen.get_node("Back").pressed.emit()
	main._screen.get_node("Play").pressed.emit()
	if not _check(main._screen.has_signal("cinematic_finished"), "Opening"):
		return
	_press(KEY_SPACE)
	_check(main._screen._beat == 1, "Advance briefing")
	_press(KEY_ESCAPE)
	if not _check(progress.intro_watched and progress.load_progress(TEMP) and progress.intro_watched, "Intro persisted"):
		return
	if not await _arrived("hub"):
		return
	for id in LEVELS:
		var hub: Node = loader.get_current_map_node()
		if not _check(hub.stations[id].open, "Open " + id):
			return
		await loader.go_to(LEVELS[id])
		if not await _arrived(LEVELS[id]):
			return
		var arena: Node = loader.get_current_map_node()
		if id == "npu":
			if not _check(arena.submit_secret_answer("yes") and progress.secret_unlocked, "Secret accepted"):
				return
		arena.start_level()
		arena.trigger_win()
		if not _check(progress.is_unlocked(id) and progress.pending_reveal_id == id, "Unlock " + id):
			return
		# Exercise the interactive path explicitly using the offline proof snapshot.
		arena.play_post_win_proof()
		var proof: Node = arena.get_children().back()
		if not _check(proof.has_method("skip_proof") and not arena._result.visible, "Proof " + id):
			return
		proof.skip_proof()
		_check(arena._result.visible and arena._return.visible, "Return button " + id)
		arena._return.pressed.emit()
		if not await _arrived("hub"):
			return
		hub = loader.get_current_map_node()
		if not _check(progress.pending_reveal_id == "" and hub._reveal != null, "Reveal " + id):
			return
		await hub._reveal.finished
		var pad: Dictionary = hub.stations[id]
		_check(pad.done and pad.label.text == id.to_upper() and is_zero_approx(pad.fog.get_shader_parameter("fog_amount")), "Visible " + id)
	if not _check(loader.get_current_map_node().stations.final.open, "Centre Socket"):
		return
	await loader.go_to("level_4_final")
	if not await _arrived("level_4_final"):
		return
	var socket: Node = loader.get_current_map_node()
	socket.start_level()
	for index in 4:
		_check(socket.cut_cable(index), "Cut cable")
	socket.trigger_win()
	if not _check(progress.is_unlocked("final"), "Final victory"):
		return
	socket._return.pressed.emit()
	if not await _arrived("hub"):
		return
	var board: Node = loader.get_current_map_node()
	await create_timer(3.1).timeout
	_check(board.ending and board.card.visible and board.card.modulate.a > 0.99, "Board flip")
	if not _pause():
		return
	main._screen.hub.emit()
	if not await _arrived("hub") or not _pause():
		return
	main._screen.menu.emit()
	while loader.is_loading:
		await process_frame
	await process_frame
	if not _check(loader.current_map_id == "" and main._screen.get_node("ResetProgress").visible, "Menu after unload"):
		return
	main._screen.get_node("Play").pressed.emit()
	if not await _arrived("hub") or not _pause():
		return false
	main._screen.menu.emit()
	while loader.is_loading:
		await process_frame
	await process_frame
	main._screen.get_node("ResetProgress").pressed.emit()
	var dialog: ConfirmationDialog = main._screen.find_children("*", "ConfirmationDialog", false, false).front()
	dialog.confirmed.emit()
	dialog.hide()
	return _check(progress.load_progress(TEMP) and not progress.intro_watched and not progress.unlocked.values().has(true), "Reset save")


func _run() -> void:
	loader = root.get_node("LevelLoader")
	progress = root.get_node("Progress")
	if FileAccess.file_exists(TEMP) and DirAccess.remove_absolute(TEMP) != OK:
		printerr("VB13_E2E_SMOKE_TEST: FAIL (stale save)")
		quit(1)
		return
	progress._autosave_path = TEMP
	progress.reset_progress()
	main = load("res://game/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var complete: Variant = await _campaign()
	_check(complete == true, "Complete campaign")
	paused = false
	await loader.unload_current_map()
	main.queue_free()
	# Let the last UI click release its AudioStreamGeneratorPlayback.
	await create_timer(0.4).timeout
	for frame in 4:
		await process_frame
	if FileAccess.file_exists(TEMP):
		_check(DirAccess.remove_absolute(TEMP) == OK, "Temp cleanup")
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	print("Orphans=", orphans)
	_check(orphans == 0, "Orphans")
	print("VB13_E2E_SMOKE_TEST: ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)
