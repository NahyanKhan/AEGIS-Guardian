extends Node

signal mission_started(mission_id: int, mission_info: Dictionary)
signal wave_started(wave_index: int, total_waves: int, enemy_count: int)
signal wave_cleared
signal objective_updated(objective_text: String, progress_pct: float)
signal mission_completed(mission_id: int, stats: Dictionary)
signal mission_failed(mission_id: int, reason: String)

enum State { IDLE, BRIEFING, ACTIVE, WAVE_CLEAR, VICTORY, DEFEAT }
const DATA = preload("res://game/missions/mission_data.gd")

var state := State.IDLE
var _mission: Dictionary = {}
var _points: Array[Node3D] = []
var _targets: Array[Node3D] = []
var _hp: Array[float] = []
var _enemies: Dictionary = {}
var _wave := 0
var _serial := 0
var _defeated := 0
var _total := 0
var _remaining := 0.0
var _delay := 0.0
var _text := ""
var _factory_wave := false


func _ready() -> void:
	var events := get_node_or_null("/root/GameEvents")
	if events and events.has_signal("enemy_defeated"):
		events.connect("enemy_defeated", _on_enemy_defeated)


func _forward(event: String, args: Array) -> void:
	var events := get_node_or_null("/root/GameEvents")
	if events and events.has_signal(event):
		events.callv("emit_signal", [event] + args)


func _radio(event: String) -> void:
	var link := get_node_or_null("/root/AILink")
	if not link or not link.has_method("send"):
		return
	var player := get_node_or_null("/root/PlayerState")
	var hp_pct := 100.0
	if player and "hp" in player and "max_hp" in player and player.max_hp > 0:
		hp_pct = clampf(100.0 * player.hp / player.max_hp, 0.0, 100.0)
	link.call("send", {
		"type": "narrate", "event_type": event, "mission_id": _mission.id,
		"player_hp_pct": hp_pct, "active_enemies": _enemies.size(),
		"predicted_threat": _mission.objective_type, "context": _text,
	})


func start(mission_id: int) -> void:
	var points: Array[Node3D] = []
	for marker in get_tree().get_nodes_in_group("mission_spawns"):
		if marker is Node3D:
			points.append(marker)
	start_mission(mission_id, points, get_tree().get_first_node_in_group("mission_core"))


func start_mission(mission_id: int, spawn_points: Array[Node3D], objective_node: Node3D = null) -> void:
	if not DATA.MISSIONS.has(mission_id):
		return
	abort_mission()
	if has_node("/root/PlayerState") and get_node("/root/PlayerState").has_method("reset_for_mission"):
		get_node("/root/PlayerState").call("reset_for_mission", true)
	if has_node("/root/AILink") and get_node("/root/AILink").has_method("reset_session"):
		get_node("/root/AILink").call("reset_session", mission_id)
	_mission = DATA.MISSIONS[mission_id]
	_points.assign(spawn_points)
	if objective_node and objective_node.name == &"RelayCore" and objective_node.get_parent():
		for sibling in objective_node.get_parent().get_children():
			if sibling.name in [&"RelayCore", &"PowerNodeA", &"PowerNodeB"] and "objective_hp" in sibling:
				sibling.objective_hp = 100.0
	_targets = [objective_node]
	if _mission.objective_type == "protect_nodes":
		_targets.clear()
		var arena := get_tree().current_scene
		if objective_node and objective_node.name == &"RelayCore":
			arena = objective_node.get_parent()
		elif objective_node and objective_node.has_node("PowerNodeA"):
			arena = objective_node
		for key in ["PowerNodeA", "PowerNodeB"]:
			_targets.append(arena.get_node_or_null(key) if arena else null)
	for target in _targets:
		_hp.append(100.0)
		if is_instance_valid(target) and "objective_hp" in target:
			target.objective_hp = 100.0
	for wave in _mission.waves:
		for group in wave:
			_total += group.count
	_remaining = _mission.time_limit_s
	state = State.BRIEFING
	_delay = 1.5
	mission_started.emit(mission_id, _mission.duplicate(true))
	_forward("mission_started", [mission_id])
	_update_text(_mission.briefing)
	_radio(_mission.narrator_intro_event)


func _process(delta: float) -> void:
	if state == State.BRIEFING or state == State.WAVE_CLEAR:
		_delay -= delta
		if _delay <= 0.0:
			_begin_wave()
	elif state == State.ACTIVE:
		if _factory_wave and has_node("/root/EnemyFactory"):
			var factory := get_node("/root/EnemyFactory")
			if factory.has_method("get_active_enemies") and factory.call("get_active_enemies").is_empty():
				# Rebooted units may have switched sides. Leave their lifetime to the factory.
				_defeated += _enemies.size()
				_enemies.clear()
				_finish_wave()
				return
		var previous := ceili(_remaining)
		_remaining = maxf(0.0, _remaining - delta)
		if ceili(_remaining) != previous:
			_forward("timer_updated", [_remaining])
		if _remaining <= 0.0:
			_fail("Time expired")


func _spawn_position(zone: String, offset: float) -> Vector3:
	var point: Node3D
	for marker in _points:
		if is_instance_valid(marker) and marker.name == "Spawn_" + zone:
			point = marker
			break
	if not point and not _points.is_empty():
		point = _points[_enemies.size() % _points.size()]
	if is_instance_valid(point):
		return point.global_position + point.global_basis.x * offset
	return Vector3(0, 1, -24).rotated(Vector3.UP, _enemies.size() * TAU / 8.0)


func _begin_wave() -> void:
	var groups: Array = _mission.waves[_wave]
	_wave += 1
	var factory := get_node_or_null("/root/EnemyFactory")
	_factory_wave = factory != null and factory.has_method("spawn")
	for group in groups:
		for i in group.count:
			if _enemies.size() >= 8:
				break
			_serial += 1
			var pos := _spawn_position(group.spawn_zone, (i - (group.count - 1) * 0.5) * 3.0)
			var target_index := 0
			if _hp.size() == 2:
				target_index = 0 if group.spawn_zone.ends_with("W") else 1
				if _hp[target_index] <= 0:
					target_index = 1 - target_index
			var params := {"enemy_id": _serial, "mission_id": _mission.id,
				"objective": _targets[target_index], "spawn_zone": group.spawn_zone}
			var enemy: Node3D
			if factory and factory.has_method("spawn"):
				enemy = factory.call("spawn", group.archetype, pos, params)
			if not enemy and (get_tree().get_first_node_in_group("player") or get_tree().root.find_child("Player", true, false)):
				_fail("Enemy spawn unavailable")
				return
			if not enemy:
				_factory_wave = false
				enemy = Marker3D.new()
				add_child(enemy)
				enemy.global_position = pos
			enemy.set_meta("mission_enemy_id", _serial)
			_enemies[str(_serial)] = enemy
	state = State.ACTIVE
	wave_started.emit(_wave, _mission.waves.size(), _enemies.size())
	_refresh_objective()
	_forward("timer_updated", [_remaining])
	if _wave > 1:
		_radio("wave_start")


func _on_enemy_defeated(enemy_id: int, _type: String) -> void:
	notify_enemy_defeated(str(enemy_id))


func notify_enemy_defeated(enemy_id: String = "") -> void:
	if state != State.ACTIVE or _enemies.is_empty():
		return
	if enemy_id.is_empty():
		enemy_id = _enemies.keys()[0]
	if not _enemies.has(enemy_id):
		for key in _enemies:
			var enemy = _enemies[key]
			if is_instance_valid(enemy) and str(enemy.get_instance_id()) == enemy_id:
				enemy_id = key
				break
	if not _enemies.has(enemy_id):
		return
	_remove_enemy(enemy_id)
	_defeated += 1
	if not _enemies.is_empty():
		_refresh_objective()
	else:
		_finish_wave()


func _finish_wave() -> void:
	if _wave < _mission.waves.size():
		state = State.WAVE_CLEAR
		_delay = 1.5
		wave_cleared.emit()
		_update_text("Wave clear. Regroup for the next wave.")
	else:
		state = State.VICTORY
		_update_text("Mission complete")
		var stats := get_active_mission_state()
		mission_completed.emit(_mission.id, stats)
		_forward("mission_completed", [_mission.id, stats])
		_radio("mission_complete")


func damage_objective(amount: float) -> void:
	for index in _hp.size():
		if _hp[index] > 0:
			damage_target(index, amount)
			return


func damage_target(index: int, amount: float) -> void:
	if state != State.ACTIVE or index < 0 or index >= _hp.size() or amount <= 0 or not is_finite(amount):
		return
	if _hp[index] <= 0:
		return
	_hp[index] = maxf(0, _hp[index] - amount)
	var target := _targets[index]
	var key := "PowerNode" + ("A" if index == 0 else "B") if _hp.size() == 2 else "RelayCore"
	if is_instance_valid(target) and "objective_hp" in target:
		target.objective_hp = _hp[index]
	_forward("building_hp_changed", [key, _hp[index], 100.0])
	if _hp.max() <= 0:
		_fail("Both Power Nodes offline" if _hp.size() == 2 else "Core offline")
	else:
		_refresh_objective()
		_radio("objective_under_attack")


func _refresh_objective() -> void:
	var label := "Plaza Core" if _mission.id == 3 else "Relay Core"
	var status := "%s  %d%%" % [label, _hp[0]]
	if _hp.size() == 2:
		status = "Power A  %d%%     Power B  %d%%" % [_hp[0], _hp[1]]
	_update_text("%s     /     Hostiles  %d" % [status, _enemies.size()])


func _update_text(text: String) -> void:
	_text = text
	objective_updated.emit(text, 100.0 * _defeated / _total)
	_forward("objective_updated", [text])


func _fail(reason: String) -> void:
	state = State.DEFEAT
	_clear_enemies()
	_update_text(reason)
	mission_failed.emit(_mission.id, reason)
	_forward("mission_failed", [_mission.id, reason])
	_radio("mission_failed")


func _remove_enemy(key: String) -> void:
	var enemy = _enemies[key]
	_enemies.erase(key)
	if is_instance_valid(enemy):
		enemy.queue_free()


func _clear_enemies() -> void:
	for key in _enemies.keys():
		_remove_enemy(key)


func abort_mission() -> void:
	state = State.IDLE
	_factory_wave = false
	if has_node("/root/EnemyFactory") and get_node("/root/EnemyFactory").has_method("clear_all_spawned"):
		get_node("/root/EnemyFactory").call("clear_all_spawned")
	_clear_enemies()
	_points.clear()
	_targets.clear()
	_hp.clear()
	_mission = {}
	_wave = 0
	_defeated = 0
	_total = 0
	_remaining = 0
	_text = ""


func get_active_mission_state() -> Dictionary:
	return {
		"state": State.keys()[state], "mission_id": _mission.get("id", 0),
		"title": _mission.get("title", ""), "wave_index": _wave,
		"total_waves": _mission.get("waves", []).size(), "active_enemies": _enemies.size(),
		"objective_text": _text, "objective_hp": _hp.max() if not _hp.is_empty() else 0.0,
		"target_hp": _hp.duplicate(), "seconds_left": _remaining, "defeated": _defeated,
		"progress_pct": 100.0 * _defeated / _total if _total else 0.0,
	}
