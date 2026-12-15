extends SceneTree

var received: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var progress := root.get_node("Progress")
	progress.reset_progress() # In-memory fixture only. Ignore the player's saved campaign.
	var audio := root.get_node_or_null("AudioManager")
	var missions := root.get_node_or_null("MissionManager")
	if not audio or not missions or not audio.has_method("show_story") or not missions.has_method("request_story"):
		printerr("FAIL VB12 autoload hooks")
		quit(1)
		return
	var scene: PackedScene = load("res://game/world/maps/level_4_final.tscn")
	if not scene or not scene.can_instantiate() or not audio.story_facts.has("secret_reveal"):
		printerr("FAIL VB12 scene or catalog")
		quit(1)
		return
	var arena := scene.instantiate()
	arena.set_meta("managed", true)
	root.add_child(arena)
	missions._narrator_url = "http://127.0.0.1:1/narrate"
	missions.radio_callout.connect(func(line: String): received.append(line))
	missions._story_map("level_4_final", arena)
	arena.emit_signal("fake_ending")
	arena.emit_signal("level_completed", "level_4_final", true)
	progress.side_mission_completed.emit("dust")
	progress.component_unlocked.emit("cpu")
	arena.free()
	var expected := ["fake_ending", "true_resolution", "side_dust", "unlock_cpu"]
	var hub_scene: PackedScene = load("res://game/world/maps/hub.tscn")
	# VB13 delivers the hub intro in the briefing. The ending still plays on every flip.
	for watched in [false, true]:
		progress.intro_watched = watched
		var hub := hub_scene.instantiate()
		hub.set_meta("managed", true)
		root.add_child(hub)
		missions._story_map("hub", hub)
		hub.call("play_board_flip_ending")
		hub.free()
		if not watched:
			expected.append("hub")
		expected.append("board_flip_ending")
		if missions._story_queue != expected:
			printerr("FAIL VB12 event order: expected ", expected, ", got ", missions._story_queue)
			quit(1)
			return
	var deadline := Time.get_ticks_msec() + 3500
	while received.is_empty() and Time.get_ticks_msec() < deadline:
		await process_frame
	if received != [audio.story_facts.level_4_final.line] or not audio._caption.visible:
		printerr("FAIL VB12 offline caption")
		quit(1)
		return
	await process_frame
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	print("Orphans=", orphans)
	if orphans != 0:
		printerr("FAIL VB12 cleanup")
		quit(1)
		return
	print("PASS VB12 Godot autoloads, event order and offline caption")
	quit(0)
