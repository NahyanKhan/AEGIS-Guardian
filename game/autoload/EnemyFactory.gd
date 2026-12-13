extends Node

const MAX_ACTIVE_ENEMIES := 8
const Enemy := preload("res://game/enemies/EnemyBase.gd")
const Boss := preload("res://game/enemies/BossBase.gd")
const SCENES := {
	"drone": preload("res://game/enemies/EnemyDrone.tscn"),
	"vanguard": preload("res://game/enemies/EnemyVanguard.tscn"),
	"titan_grunt": preload("res://game/enemies/EnemyTitanGrunt.tscn"),
	"saboteur": preload("res://game/enemies/EnemySaboteur.tscn"),
	"boss_titan": preload("res://game/enemies/BossTitan.tscn"),
	"boss_orchard": preload("res://game/enemies/BossOrchard.tscn"),
	"boss_overmind": preload("res://game/enemies/BossOvermind.tscn"),
	"ally_legacy": preload("res://game/allies/AllyLegacy.tscn"),
}

var _next_eid: int = 1
var _issued: Array[WeakRef] = []


func active_count() -> int:
	# Count issued bodies before the caller adds them to the scene as well.
	var count := 0
	for i in range(_issued.size() - 1, -1, -1):
		var body := _issued[i].get_ref() as CharacterBody3D
		if not body or body.is_queued_for_deletion() or not body.is_in_group("enemies"):
			_issued.remove_at(i)
		elif not body.is_inside_tree() or not is_inside_tree():
			count += 1
	if is_inside_tree():
		for enemy in get_tree().get_nodes_in_group("enemies"):
			if not enemy.is_queued_for_deletion():
				count += 1
	return count


func spawn(type: String, pos: Vector3, params: Dictionary = {}) -> CharacterBody3D:
	if not SCENES.has(type):
		push_warning("Unknown enemy type '%s'. Using drone." % type)
		type = "drone"

	var ally: bool = type == "ally_legacy"
	if not ally and active_count() >= MAX_ACTIVE_ENEMIES:
		push_warning("Active enemy cap reached (8). Spawn skipped.")
		return null
	var eid: int = _next_eid
	_next_eid += 1
	var adaptation := clampf(float(params.get("adaptivity", 0.25)), 0.0, 1.0)
	var body := (SCENES[type] as PackedScene).instantiate() as Enemy
	body.eid = eid
	body.enemy_type = type
	body.adaptivity = adaptation
	body.hp = body.max_hp
	if body is Boss:
		body.factory = self
	if not ally:
		_issued.append(weakref(body))
	body.name = "%s_%d" % [type, eid]
	body.position = pos
	body.collision_layer = 2 if ally else 4
	body.collision_mask = 5 if ally else 7
	body.set_meta("eid", eid)
	body.set_meta("enemy_type", type)
	body.set_meta("adaptivity", adaptation)
	body.set_meta("params", params.duplicate(true))
	return body
