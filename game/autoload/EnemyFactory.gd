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

const V3_ENEMY_TYPES: Array[String] = [
	"thread_mite", "load_crusher", "interrupt_imp", "boss_bottleneck",
	"pixel_swarm", "polygon_brute", "shader_wisp", "boss_frame_dropper",
	"echo_drone", "pattern_warden", "cloud_leech", "boss_mirror",
	"villain_blaze", "villain_venom", "villain_ghost", "boss_cloud_core",
	"heat_imp", "vent_blocker", "boss_thermal",
	"dust_bunny", "lint_golem", "boss_clog",
	"bloat_slime", "tray_hoarder", "boss_hydra",
	"drain_wraith", "brightness_beast", "boss_vampire"
]


# Keep the concrete EnemyBase type required by AILink, targeting and factory cleanup.
# Only the body collider participates in physics. The inherited combat sockets stay inert.
class PreviewEnemy extends Enemy:
	func _ready() -> void:
		set_physics_process(false)

	func apply_ai_intent(_intent: String, _probs: Array = []) -> void:
		pass

	func get_ai_state_snapshot(player_pos: Vector3) -> Dictionary:
		if is_inside_tree():
			return super(player_pos)
		var distance := position.distance_to(player_pos)
		return {"eid": eid, "type": enemy_type, "dist": 0 if distance < 2.0 else (1 if distance <= 6.0 else 2),
			"hp": roundi(hp), "state": get_state_name()}

	func _attach(node: Node, id: String) -> void:
		node.name = id
		add_child(node)

	func build(id: String, colors: Array) -> void:
		set_meta("is_v3_stub", true)
		add_to_group("enemies")
		size_factor = 1.4 if id.begins_with("boss_") else (1.25 if id.begins_with("villain_") else 1.0)
		var shape := CapsuleShape3D.new()
		shape.height = 1.8 * size_factor
		shape.radius = 0.43 * size_factor
		var body := CollisionShape3D.new()
		body.shape = shape
		body.position.y = shape.height * 0.5
		_attach(body, "Body")

		var capsule := CapsuleMesh.new()
		capsule.height = shape.height
		capsule.radius = shape.radius
		capsule.radial_segments = 16
		capsule.rings = 4
		var shell := MeshInstance3D.new()
		shell.mesh = capsule
		shell.position = body.position
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(colors[0])
		mat.emission_enabled = true
		mat.emission = Color(colors[1])
		mat.emission_energy_multiplier = 0.15
		shell.material_override = mat
		shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_attach(shell, "Capsule")

		var band := CylinderMesh.new()
		band.top_radius = shape.radius * 1.02
		band.bottom_radius = band.top_radius
		band.height = 0.14 * size_factor
		band.radial_segments = 16
		band.cap_top = false
		band.cap_bottom = false
		var stripe := MeshInstance3D.new()
		stripe.mesh = band
		stripe.position.y = shape.height * 0.65
		var trim := StandardMaterial3D.new()
		trim.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		trim.albedo_color = Color(colors[1])
		stripe.material_override = trim
		stripe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_attach(stripe, "Band")

		var label := Label3D.new()
		label.text = id
		label.position.y = shape.height + 0.34
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.shaded = false
		label.font_size = 40
		label.pixel_size = 0.007
		label.outline_size = 10
		label.outline_modulate = Color("061321")
		_attach(label, "Tag")
		_attach(NavigationAgent3D.new(), "NavigationAgent3D")
		_attach(Strike.new(), "Hitbox")
		_attach(Receiver.new(), "Hurtbox")
		for area: Area3D in [get_node("Hitbox"), get_node("Hurtbox")]:
			area.monitorable = false
			area.monitoring = false


func _preview_colors(id: String) -> Array:
	match id:
		"thread_mite", "load_crusher", "interrupt_imp", "boss_bottleneck": return ["2269ce", "49edff"]
		"pixel_swarm", "polygon_brute", "shader_wisp", "boss_frame_dropper": return ["c52aab", "2ff7ff"]
		"echo_drone", "pattern_warden", "cloud_leech", "boss_mirror": return ["da2745", "ae60ff"]
		"villain_blaze": return ["ff7525", "596574"]
		"villain_venom": return ["4bce50", "08170e"]
		"villain_ghost": return ["f1f6ff", "97a4b7"]
		"boss_cloud_core": return ["381465", "ae77ff"]
		"heat_imp", "vent_blocker", "boss_thermal": return ["e24819", "ffda6a"]
		"dust_bunny", "lint_golem", "boss_clog": return ["98745b", "ffe6bf"]
		"bloat_slime", "tray_hoarder", "boss_hydra": return ["3e448f", "b3cbff"]
		_: return ["098273", "ffe052"]


var _next_eid: int = 1
var _issued: Array[WeakRef] = []


func _prune() -> void:
	for i in range(_issued.size() - 1, -1, -1):
		var body := _issued[i].get_ref() as Enemy
		if not body or body.is_queued_for_deletion() or (body.is_node_ready() and not body.is_inside_tree()):
			_issued.remove_at(i)


func get_active_enemies() -> Array[Node]:
	_prune()
	var active: Array[Node] = []
	if not is_inside_tree():
		return active
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(enemy) and enemy is Enemy and not enemy.is_queued_for_deletion() \
				and enemy.hp > 0 and enemy.state != Enemy.State.REBOOTING:
			active.append(enemy)
	return active


func clear_all_spawned() -> void:
	for ref in _issued:
		var body := ref.get_ref() as Enemy
		if body and not body.is_queued_for_deletion():
			body.queue_free()
	_issued.clear()


func active_count() -> int:
	var count := get_active_enemies().size()
	# Reserve slots between spawn() and the caller's add_child().
	for ref in _issued:
		var body := ref.get_ref() as Enemy
		if body and body.is_in_group("enemies") and (not body.is_inside_tree() or not is_inside_tree()):
			count += 1
	return count


func spawn(type: String, pos: Vector3, params: Dictionary = {}) -> CharacterBody3D:
	var preview := type in V3_ENEMY_TYPES
	if not preview and not SCENES.has(type):
		push_warning("Unknown enemy type '%s'. Using drone." % type)
		type = "drone"

	var ally: bool = type == "ally_legacy"
	# Map previews can lay out the whole roster. Keep the v2 combat cap intact.
	if not preview and not ally and active_count() >= MAX_ACTIVE_ENEMIES:
		push_warning("Active enemy cap reached (8). Spawn skipped.")
		return null
	var eid: int = _next_eid
	_next_eid += 1
	var adaptation := clampf(float(params.get("adaptivity", 0.25)), 0.0, 1.0)
	var body: Enemy
	if preview:
		var capsule := PreviewEnemy.new()
		capsule.build(type, _preview_colors(type))
		body = capsule
	else:
		body = (SCENES[type] as PackedScene).instantiate() as Enemy
	body.eid = eid
	body.enemy_type = type
	body.adaptivity = adaptation
	body.hp = body.max_hp
	if body is Boss:
		body.factory = self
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
