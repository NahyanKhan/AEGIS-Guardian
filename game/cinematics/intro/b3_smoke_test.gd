extends SceneTree

const TEMP := "user://b3_test_progress.json"
const SCENE := "res://game/cinematics/intro/IntroSequence.tscn"
const STARTS := ["(Street ambience)", "I wish", "This is", "Uncle, I want", "Wait.",
	"People threw", "Giving it", "Welcome, student.", "Do you consent to play?", "Human detected."]
var failed := false
var events: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, description: String) -> void:
	if not ok:
		failed = true
		push_error("B3: " + description)


func _clean() -> void:
	for path in [TEMP, TEMP + ".tmp"]:
		if FileAccess.file_exists(path):
			_check(DirAccess.remove_absolute(path) == OK, "Remove temp save")


func _spawn() -> Node:
	var intro: Node = load(SCENE).instantiate()
	root.add_child(intro)
	intro.intro_finished.connect(func(): events.append("finished"))
	intro.cinematic_finished.connect(func(): events.append("alias"))
	return intro


func _exercise(progress: Node) -> bool:
	var intro := _spawn()
	var env: Environment = intro.get_node("WorldEnvironment").environment
	_check(env.tonemap_mode == Environment.TONE_MAPPER_FILMIC and env.glow_bloom == 0, "Filmic")
	_check(intro.find_children("*", "DirectionalLight3D", true, false).size() == 1, "Sun")
	_check(intro.find_children("*", "OmniLight3D", true, false).size() <= 4, "Light budget")
	var peak := 0
	for shot in range(1, 11):
		_check(intro.get_current_shot() == shot, "Shot %d" % shot)
		_check(intro.subtitle.text.begins_with(STARTS[shot-1]), "Subtitle %d" % shot)
		for t in [.25,.52,.58,.90]:
			intro._pose(t)
			_check(not intro.subtitle.text.is_empty(), "Subtitle card")
			if shot == 6 and t > .5:
				_check(intro.stage.lid.rotation.x < -1.5 and intro.stage.vents.visible, "Case opened")
			if shot == 8 and t > .8:
				_check(intro.stage.byte.is_visible_in_tree(), "BYTE")
			if shot == 10:
				_check(intro.stage.robot.visible == (t >= .57), "Robot reveal")
			var faces := 0
			for item in intro.find_children("*", "MeshInstance3D", true, false):
				if item.is_visible_in_tree() and item.mesh:
					faces += item.mesh.get_faces().size() / 3
			peak = maxi(peak, faces)
		if shot == 9:
			_check(intro.consent is LineEdit and intro.consent.is_visible_in_tree(), "Terminal")
			intro.advance_shot()
			intro._process(100.0)
			_check(not intro.submit_consent("") and not intro.submit_consent("No"), "Reject non-consent")
			_check(intro.get_current_shot() == 9 and not progress.intro_watched, "Wait for consent")
			_check(intro.submit_consent("Yes. I'll do my best."), "Consent")
		else:
			intro.advance_shot()
	print("Peak visible mesh triangles=", peak)
	_check(peak < 150000, "Geometry budget")
	_check(events == ["finished", "alias"], "Completion signals")
	_check(progress.intro_watched and progress.load_progress(TEMP) and progress.intro_watched, "Save")
	await process_frame
	_check(not is_instance_valid(intro), "Sequence cleanup")
	progress.reset_progress()
	events.clear()
	var skipped := _spawn()
	skipped.skip_intro()
	skipped.skip_intro()
	_check(progress.intro_watched and events == ["finished", "alias"], "Skip once")
	await process_frame
	return not is_instance_valid(skipped)


func _run() -> void:
	_clean()
	if failed:
		quit(1)
		return
	var progress := root.get_node("Progress")
	progress._autosave_path = TEMP
	progress.reset_progress()
	_check(root.get_node("LevelLoader").map_registry.intro == SCENE, "Intro registry")
	var complete: Variant = await _exercise(progress)
	_check(complete == true, "Intro loop")
	await create_timer(.95).timeout
	_clean()
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	print("Orphans=", orphans)
	_check(orphans == 0, "Orphan nodes")
	print("B3_SMOKE_TEST: ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)
