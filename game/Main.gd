extends Node

const MENU = preload("res://game/menus/MainMenu.tscn")
const PAUSE = preload("res://game/menus/PauseMenu.tscn")
const RESULT = preload("res://game/menus/MissionResult.tscn")
const ARENA = preload("res://game/world/NeonCityArena.tscn")
const PLAYER_PATH := "res://Player.tscn"
const HUD_PATH := "res://game/ui/CombatHUD.tscn"
const ALLY_PATH := "res://game/allies/AllyLegacy.tscn"

var _arena: Node3D
var _layer := CanvasLayer.new()
var _screen: Control
var _mission_id := 0
var _player: Node3D


func _ready() -> void:
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	_layer.layer = 100
	add_child(_layer)
	MissionManager.mission_completed.connect(_won)
	MissionManager.mission_failed.connect(_lost)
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
	var menu := _show(MENU)
	menu.connect("selected", _start)


func _start(id: int) -> void:
	_leave_arena()
	_mission_id = id
	_arena = ARENA.instantiate()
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
	if not _arena or not event.is_action_pressed("pause"):
		return
	get_viewport().set_input_as_handled()
	if not _screen:
		get_tree().paused = true
		var pause := _show(PAUSE)
		pause.connect("resume", _resume)
		pause.connect("retry", _retry)
		pause.connect("menu", _menu)


func _resume() -> void:
	_clear_screen()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _player else Input.MOUSE_MODE_VISIBLE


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
