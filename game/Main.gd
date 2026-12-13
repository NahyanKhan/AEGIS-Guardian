extends Node

const MENU = preload("res://game/menus/MainMenu.tscn")
const PAUSE = preload("res://game/menus/PauseMenu.tscn")
const RESULT = preload("res://game/menus/MissionResult.tscn")
const ARENA = preload("res://game/world/NeonCityArena.tscn")
const PLAYER_PATH := "res://game/player/Player.tscn"

var _arena: Node3D
var _layer := CanvasLayer.new()
var _screen: Control
var _mission_id := 0
var _mouse_mode := Input.MOUSE_MODE_VISIBLE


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
		var player := (load(PLAYER_PATH) as PackedScene).instantiate() as Node3D
		player.name = "Player"
		player.transform = _arena.get_node("PlayerSpawn").transform
		_arena.add_child(player)
	add_child(_arena)
	var points: Array[Node3D] = []
	for child in _arena.get_children():
		if child is Marker3D and child.name.begins_with("Spawn_"):
			points.append(child)
	MissionManager.start_mission(id, points, _arena.get_node("RelayCore"))


func _input(event: InputEvent) -> void:
	if not _arena or not event.is_action_pressed("pause"):
		return
	get_viewport().set_input_as_handled()
	if not _screen:
		_mouse_mode = Input.mouse_mode
		get_tree().paused = true
		var pause := _show(PAUSE)
		pause.connect("resume", _resume)
		pause.connect("retry", _retry)
		pause.connect("menu", _menu)


func _resume() -> void:
	_clear_screen()
	get_tree().paused = false
	Input.mouse_mode = _mouse_mode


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
