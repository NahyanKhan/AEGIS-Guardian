extends Node

const MENU = preload("res://game/menus/MainMenu.tscn")
const PAUSE = preload("res://game/menus/PauseMenu.tscn")
const RESULT = preload("res://game/menus/MissionResult.tscn")
const LOCAL_ARENA := "res://game/world/IntelUltraArena.tscn"
const CLASSIC_ARENA := "res://game/world/NeonCityArena.tscn"
const OPENING = preload("res://game/cinematics/intro/IntroSequence.tscn")
const PLAYER_PATH := "res://Player.tscn"
const HUD_PATH := "res://game/ui/CombatHUD.tscn"
const ALLY_PATH := "res://game/allies/AllyLegacy.tscn"
const QUICK_PLAY_LEVELS: Array[String] = ["level_1_cpu", "level_2_gpu", "level_3_npu"]

var _arena: Node3D
var _layer := CanvasLayer.new()
var _screen: Control
var _mission_id := 0
var _player: Node3D
var _resume_mouse_mode := Input.MOUSE_MODE_VISIBLE


func _ready() -> void:
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	_layer.layer = 100
	add_child(_layer)
	MissionManager.mission_completed.connect(_won)
	MissionManager.mission_failed.connect(_lost)
	LevelLoader.quick_play_exit_requested.connect(_menu)
	_menu()


func _clear_screen() -> void:
	if _screen:
		_layer.remove_child(_screen)
		_screen.queue_free()
		_screen = null


func _show(scene: PackedScene) -> Control:
	_clear_screen()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_screen = scene.instantiate()
	_layer.add_child(_screen)
	return _screen


func _leave_arena() -> void:
	get_tree().paused = false
	_clear_screen()
	if _arena:
		MissionManager.abort_mission()
		_player = null
		remove_child(_arena)
		_arena.queue_free()
		_arena = null


func _menu() -> void:
	_leave_arena()
	_layer.layer = 100
	if LevelLoader.get_current_map_node():
		MissionManager.stop_campaign_story()
		await LevelLoader.unload_current_map()
	Progress.end_quick_play()
	var menu := _show(MENU)
	menu.connect("play_requested", start_campaign)
	menu.connect("quick_play_requested", start_quick_play)
	menu.connect("reset_progress_requested", _reset_progress)


func _reset_progress() -> void:
	Progress.reset_progress(true)
	if _screen and _screen.has_method("refresh"):
		_screen.call("refresh")


## Single v4 flow: the intro on first play, then the hub.
func start_campaign() -> void:
	Progress.end_quick_play()
	if Progress.intro_watched:
		_hub()
	else:
		_layer.layer = 50 # Keep the radio captions above the briefing.
		_show(OPENING).connect("cinematic_finished", _hub, CONNECT_ONE_SHOT)


## Store demo entry: one chip level straight from the menu.
func start_quick_play(level_id: String) -> void:
	if level_id not in QUICK_PLAY_LEVELS or LevelLoader.is_loading or not LevelLoader.has_map(level_id):
		push_warning("Quick Play unavailable for " + level_id)
		return
	_leave_arena()
	_layer.layer = 100
	_clear_screen()
	Progress.start_quick_play(level_id)
	var power := get_node_or_null("/root/PowerMode")
	if power and power.has_method("prepare_quick_play"):
		power.call("prepare_quick_play", level_id)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	LevelLoader.go_to(level_id)


func _hub() -> void:
	_layer.layer = 100
	get_tree().paused = false
	_clear_screen()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var current := LevelLoader.get_current_map_node()
	if LevelLoader.current_map_id == "level_4_final" and current:
		current.call("_hub")
	else:
		LevelLoader.go_to("hub")


func _start(id: int) -> void:
	_leave_arena()
	_mission_id = id
	var scene: PackedScene = load(LOCAL_ARENA if ResourceLoader.exists(LOCAL_ARENA) else CLASSIC_ARENA)
	_arena = scene.instantiate()
	_arena.process_mode = Node.PROCESS_MODE_PAUSABLE
	_arena.set_meta("managed", true)
	if ResourceLoader.exists(PLAYER_PATH):
		_player = (load(PLAYER_PATH) as PackedScene).instantiate() as Node3D
		_player.transform = _arena.get_node("PlayerSpawn").transform
		_arena.add_child(_player)
	add_child(_arena)
	if _player and ResourceLoader.exists(HUD_PATH):
		var hud := (load(HUD_PATH) as PackedScene).instantiate()
		_arena.add_child(hud)
		hud.call("bind_player", _player)
		if hud.has_method("show_toast"):
			MissionManager.radio_callout.connect(hud.show_toast)
	var points: Array[Node3D] = []
	for child in _arena.get_children():
		if child is Marker3D and child.name.begins_with("Spawn_"):
			points.append(child)
	MissionManager.start_mission(id, points, _arena.get_node("RelayCore"))
	# Mission reset clears factory-owned units, so issue the ally only afterwards.
	if _player and ResourceLoader.exists(ALLY_PATH):
		var spawn: Node3D = _arena.get_node("AllySpawn")
		var ally := EnemyFactory.spawn("ally_legacy", _arena.to_local(spawn.global_position))
		if ally:
			ally.call("set_follow_target", _player)
			_arena.add_child(ally)
	if _player:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _input(event: InputEvent) -> void:
	if LevelLoader.is_loading or not event.is_action_pressed("pause"):
		return
	if not _arena and not LevelLoader.get_current_map_node():
		return
	get_viewport().set_input_as_handled()
	if not _screen:
		_resume_mouse_mode = Input.mouse_mode
		get_tree().paused = true
		var pause := _show(PAUSE)
		pause.connect("resume", _resume)
		pause.connect("retry", _retry)
		pause.connect("menu", _menu)
		pause.connect("hub", _hub)


func _resume() -> void:
	_clear_screen()
	get_tree().paused = false
	Input.mouse_mode = _resume_mouse_mode


func _retry() -> void:
	_start(_mission_id)


func _won(id: int, stats: Dictionary) -> void:
	_result(id, true, "%d hostiles cleared     /     %d s remaining" % [stats.defeated, ceili(stats.seconds_left)])


func _lost(id: int, reason: String) -> void:
	_result(id, false, reason)


func _result(id: int, won: bool, detail: String) -> void:
	if not _arena:
		return
	_mission_id = id
	get_tree().paused = true
	var result := _show(RESULT)
	result.call("display", id, won, detail)
	result.connect("retry", _retry)
	result.connect("menu", _menu)
	result.connect("selected", _start)
