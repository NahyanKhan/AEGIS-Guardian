extends SceneTree

const TEMP := "user://b1_test_progress.json"
const CONTRACT := "res://contract/contract_v4.json"
const ENEMY_IDS: Array[String] = ["spam_bug", "lag_brute", "freeze_bomber", "boss_loading_lord",
	"grey_out", "blur_brute", "pixel_sniper", "boss_lagzilla", "copycat", "photo_thief",
	"guess_bot", "boss_cloud_crusher", "glitch_patrol"]
const SPLIT_NODES: Array[String] = ["ClassicArena", "PlayCampaign", "Mission1", "Mission2", "Mission3"]
const SPLIT_WORDS: Array[String] = ["option 1", "option 2", "classic", "(v2)", "(v3)"]
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> bool:
	if not ok:
		failed = true
		push_error("B1: " + what)
	else:
		print("  ok  ", what)
	return ok


func _contract() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTRACT))
	if not _check(data is Dictionary, "contract_v4.json parses"):
		return
	_check(data.get("version") == "4.0.0", "Contract version 4.0.0")
	var ids: Variant = data.get("enemy_ids")
	_check(ids is Array and ids.size() == 13, "13 enemy IDs")
	for id in ENEMY_IDS:
		_check(ids is Array and ids.has(id), "Enemy ID " + id)
	var power: Variant = data.get("power_mode_additions")
	var methods: Array = power.get("methods", []) if power is Dictionary else []
	var power_signals: Array = power.get("signals", []) if power is Dictionary else []
	_check(power is Dictionary and power.get("properties", {}).has("form")
		and power.properties.form.get("values") == ["p", "e"], "PowerMode form p/e")
	for method in ["arc_burst()", "sixth_sense()", "core_ultra_combo()"]:
		_check(methods.has(method), "PowerMode " + method)
	for sig in ["form_switched(form: String)", "burst_hits(count: int)", "perfect_dodge()", "combo_fired()"]:
		_check(power_signals.has(sig), "PowerMode signal " + sig)
	var events: Variant = data.get("game_events_additions")
	var event_signals: Array = events.get("signals", []) if events is Dictionary else []
	for sig in ["photo_stolen(id)", "photo_saved(id)", "paint_progress(pct: float)", "fan_spun(id)",
			"stars_awarded(level: String, n: int)", "scrap_earned(n: int)"]:
		_check(event_signals.has(sig), "GameEvents signal " + sig)
	_check(data.get("quick_play_presets") == ["level_1_cpu", "level_2_gpu", "level_3_npu"], "Quick Play presets")
	_check(data.get("maps") is Array and data.maps.size() == 7, "Seven v4 maps")


func _progress(progress: Node) -> void:
	progress.add_scrap(25)
	progress.set_level_stars("level_1_cpu", 3)
	progress.set_level_stars("level_1_cpu", 1) # Best score is kept.
	progress.collect_card("core_city")
	progress.collect_card("core_city") # Duplicates are ignored.
	progress.start_quick_play("level_1_cpu")
	_check(FileAccess.file_exists(TEMP), "Rewards autosave")
	var copy: Node = load("res://game/autoload/Progress.gd").new(TEMP)
	_check(copy.load_progress(TEMP), "Reload temp save")
	_check(copy.scrap == 25, "Scrap persists")
	_check(copy.level_stars.get("level_1_cpu") == 3, "Stars persist as best 3")
	_check(copy.collected_cards == ["core_city"], "Card persists once")
	_check(copy.active_paint == "default" and copy.owned_upgrades.is_empty(), "Upgrade defaults")
	_check(not copy.quick_play_mode and not copy.to_dict().has("quick_play_mode"), "Quick Play never saved")
	copy.free()
	progress.add_scrap(-100)
	_check(progress.scrap == 0, "Scrap never negative")
	progress.end_quick_play()
	_check(not progress.quick_play_mode and progress.quick_play_level == "", "End Quick Play")


func _menu() -> void:
	var menu: Control = load("res://game/menus/MainMenu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	for node_name in SPLIT_NODES:
		_check(menu.get_node_or_null(node_name) == null, "No split node " + node_name)
	var split_text := false
	for button: Button in menu.find_children("*", "Button", true, false):
		for word in SPLIT_WORDS:
			split_text = split_text or button.text.to_lower().contains(word)
	_check(not split_text, "No Option 1 / Option 2 / Classic text")
	_check(menu.get_node("Play").visible and menu.get_node("QuickPlay").visible, "PLAY and QUICK PLAY shown")
	var played := [false]
	menu.play_requested.connect(func(): played[0] = true)
	menu.get_node("Play").pressed.emit()
	_check(played[0], "play_requested emits")
	var chosen := [""]
	menu.quick_play_requested.connect(func(id: String): chosen[0] = id)
	menu.get_node("QuickPlay").pressed.emit()
	_check(menu.is_quick_play_open() and not menu.get_node("Play").visible, "Quick Play panel opens")
	_check(menu.get_node("QuickCPU").has_focus(), "Gamepad focus on first tile")
	menu.get_node("QuickGPU").pressed.emit()
	_check(chosen[0] == "level_2_gpu", "quick_play_requested(level_2_gpu) emits")
	var cancel := InputEventAction.new()
	cancel.action = "ui_cancel"
	cancel.pressed = true
	root.push_input(cancel)
	_check(not menu.is_quick_play_open() and menu.get_node("Play").visible, "Cancel closes Quick Play")
	menu.free()


func _quick_play(progress: Node) -> void:
	var loader: Node = root.get_node("LevelLoader")
	progress.start_quick_play("level_1_cpu")
	await loader.go_to("level_1_cpu")
	var deadline := Time.get_ticks_msec() + 15000
	while loader.is_loading and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(loader.current_map_id == "level_1_cpu" and is_instance_valid(loader.get_current_map_node()), "Quick Play loads level_1_cpu")
	var exits := [""]
	loader.quick_play_exit_requested.connect(func(from_id: String): exits[0] = from_id)
	await loader.go_to("hub")
	_check(exits[0] == "level_1_cpu" and loader.current_map_id == "level_1_cpu", "Quick Play hub exit goes to menu")
	await loader.unload_current_map()
	_check(loader.current_map_id == "" and loader.get_current_map_node() == null, "Unload level_1_cpu")
	progress.end_quick_play()


func _run() -> void:
	var progress: Node = root.get_node("Progress")
	if FileAccess.file_exists(TEMP) and DirAccess.remove_absolute(TEMP) != OK:
		printerr("B1_SMOKE_TEST: FAIL (stale save)")
		quit(1)
		return
	var original_path: String = progress._autosave_path
	progress._autosave_path = TEMP
	progress.reset_progress()
	_contract()
	_progress(progress)
	await _menu()
	await _quick_play(progress)
	progress.reset_progress()
	progress._autosave_path = original_path
	# Let the last UI click release its audio playback before counting.
	await create_timer(0.4).timeout
	for frame in 4:
		await process_frame
	for path in [TEMP, TEMP + ".tmp"]:
		if FileAccess.file_exists(path):
			_check(DirAccess.remove_absolute(path) == OK, "Temp cleanup")
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	print("Orphans=", orphans)
	_check(orphans == 0, "Orphans")
	print("B1_SMOKE_TEST: ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)
