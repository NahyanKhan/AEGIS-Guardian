extends Node

const COLORS: Dictionary[String, Color] = {
	"drone": Color("ffb342"),
	"vanguard": Color("ef5350"),
	"titan_grunt": Color("8796ad"),
	"saboteur": Color("bc7aff"),
	"boss_titan": Color("970e32"),
	"boss_orchard": Color("a5d636"),
	"boss_overmind": Color("ed42aa"),
	"ally_legacy": Color("2bd9dc"),
}

var _next_eid: int = 1


func spawn(type: String, pos: Vector3, params: Dictionary = {}) -> CharacterBody3D:
	if not COLORS.has(type):
		push_warning("Unknown enemy type '%s'. Using drone." % type)
		type = "drone"

	var eid: int = _next_eid
	_next_eid += 1
	var ally: bool = type == "ally_legacy"
	var body: CharacterBody3D = CharacterBody3D.new()
	body.name = "%s_%d" % [type, eid]
	body.position = pos
	body.collision_layer = 2 if ally else 4
	body.collision_mask = 5 if ally else 3
	body.add_to_group("allies" if ally else "enemies")
	body.set_meta("eid", eid)
	body.set_meta("enemy_type", type)
	body.set_meta("adaptivity", float(params.get("adaptivity", 0.25)))
	body.set_meta("params", params.duplicate(true))

	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = COLORS[type]
	var visual: MeshInstance3D = MeshInstance3D.new()
	visual.mesh = CapsuleMesh.new()
	visual.material_override = material
	body.add_child(visual)

	var collider: CollisionShape3D = CollisionShape3D.new()
	collider.shape = CapsuleShape3D.new()
	body.add_child(collider)
	return body
