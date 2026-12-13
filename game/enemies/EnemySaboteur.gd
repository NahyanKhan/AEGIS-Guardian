extends "res://game/enemies/EnemyBase.gd"

signal charge_planted(saboteur: CharacterBody3D, target_pos: Vector3)

var target: Node3D
var planting := 0.0
var planted := false
var _search := 0.0
var duel_mode := false


func _nearest_target() -> Node3D:
	var nearest: Node3D
	var best := INF
	for node: Node3D in get_tree().root.find_children("*", "Node3D", true, false):
		for group: StringName in node.get_groups():
			if str(group).begins_with("target_building_") or str(group).begins_with("charge_point_"):
				var dist := global_position.distance_squared_to(node.global_position)
				if dist < best:
					best = dist
					nearest = node
	return nearest


func _enter(next: State, duration := 0.0) -> void:
	if next != State.CHASE:
		planting = 0.0
	super(next, duration)


func _decide(dist: float, toward: Vector3, delta: float) -> void:
	# A completed objective ends the planting task permanently. Re-engage
	# after the single withdrawal instead of retreating into a wall forever.
	if duel_mode or planted or dist < 3.5:
		planting = 0.0
		_pursue(dist, toward)
		return
	_search -= delta
	if not is_instance_valid(target) and _search <= 0.0:
		target = _nearest_target()
		_search = 1.0
		planting = 0.0
	if not is_instance_valid(target):
		_pursue(dist, toward)
		return
	var goal := target.global_position
	goal.y = global_position.y
	_face(goal - global_position)
	if global_position.distance_to(goal) > 1.15:
		planting = 0.0
		heading = _path(goal) * speed
		return
	planting += delta
	if planting + 0.000001 >= 3.0:
		planted = true
		_enter(State.RETREAT, 0.35)
		charge_planted.emit(self, target.global_position)


func _update_visuals() -> void:
	super()
	if planting > 0.0:
		_glow(Color("ffaa00"), 0.5 + 0.25 * sin(planting * 12.0))
		tag.text = "PLANTING   %.1fs   %d HP" % [3.0 - planting, ceili(hp)]
		_last_tag = ""


func _on_hit(hit: Hit, _rear: bool) -> void:
	if hit.heavy or hit.guard_broken:
		_enter(State.STAGGER, 0.4)
	elif not hit.blocked:
		_enter(State.STAGGER, 0.18)
