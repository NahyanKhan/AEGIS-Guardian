extends Node

const SPAWN_TYPES: Array[String] = [
	"drone", "vanguard", "titan_grunt", "saboteur",
	"boss_titan", "boss_orchard", "boss_overmind", "ally_legacy",
]


func spawn(type: String, pos: Vector3, params: Dictionary = {}) -> Node3D:
	if not SPAWN_TYPES.has(type):
		return null

	var body := CharacterBody3D.new()
	var visual := MeshInstance3D.new()
	visual.mesh = CapsuleMesh.new()
	body.add_child(visual)

	var collision := CollisionShape3D.new()
	collision.shape = CapsuleShape3D.new()
	body.add_child(collision)

	body.set_meta("type", type)
	body.set_meta("params", params)

	var parent: Node = get_tree().current_scene
	if parent == null:
		parent = get_tree().root
	parent.add_child(body)
	body.global_position = pos
	return body
