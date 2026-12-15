extends Node

const Warmup := preload("res://game/combat/CombatWarmupRegistry.gd")
const MAX_ACTIVE_ENEMIES := 8
const Enemy := preload("res://game/enemies/EnemyBase.gd")
const Boss := preload("res://game/enemies/BossBase.gd")
const EnemyDefinition := preload("res://game/enemies/EnemyDef.gd")
const DEF_DIR := "res://game/enemies/defs/"
# Explicit dependencies keep the shipped roster in dependency-only exports.
const BUILTIN_DEFS := [
	preload("res://game/enemies/defs/bloat_slime.tres"),
	preload("res://game/enemies/defs/tray_hoarder.tres"),
	preload("res://game/enemies/defs/boss_hydra.tres"),
	preload("res://game/enemies/defs/drain_wraith.tres"),
	preload("res://game/enemies/defs/brightness_beast.tres"),
	preload("res://game/enemies/defs/boss_vampire.tres"),
	preload("res://game/enemies/defs/dust_bunny.tres"),
	preload("res://game/enemies/defs/lint_golem.tres"),
	preload("res://game/enemies/defs/boss_clog.tres"),
	preload("res://game/enemies/defs/heat_imp.tres"),
	preload("res://game/enemies/defs/vent_blocker.tres"),
	preload("res://game/enemies/defs/boss_thermal.tres"),
	preload("res://game/enemies/defs/villain_blaze.tres"),
	preload("res://game/enemies/defs/villain_venom.tres"),
	preload("res://game/enemies/defs/villain_ghost.tres"),
	preload("res://game/enemies/defs/boss_cloud_core.tres"),
	preload("res://game/enemies/defs/echo_drone.tres"),
	preload("res://game/enemies/defs/pattern_warden.tres"),
	preload("res://game/enemies/defs/cloud_leech.tres"),
	preload("res://game/enemies/defs/boss_mirror.tres"),
	preload("res://game/enemies/defs/pixel_swarm.tres"),
	preload("res://game/enemies/defs/polygon_brute.tres"),
	preload("res://game/enemies/defs/shader_wisp.tres"),
	preload("res://game/enemies/defs/boss_frame_dropper.tres"),
	preload("res://game/enemies/defs/thread_mite.tres"),
	preload("res://game/enemies/defs/load_crusher.tres"),
	preload("res://game/enemies/defs/interrupt_imp.tres"),
	preload("res://game/enemies/defs/boss_bottleneck.tres"),
	preload("res://game/enemies/defs/drone.tres"),
	preload("res://game/enemies/defs/vanguard.tres"),
	preload("res://game/enemies/defs/titan_grunt.tres"),
	preload("res://game/enemies/defs/saboteur.tres"),
	preload("res://game/enemies/defs/boss_titan.tres"),
	preload("res://game/enemies/defs/boss_orchard.tres"),
	preload("res://game/enemies/defs/boss_overmind.tres"),
	preload("res://game/enemies/defs/ally_legacy.tres"),
]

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
var _defs: Dictionary[String, EnemyDefinition] = {}


func _init() -> void:
	for def: EnemyDefinition in BUILTIN_DEFS:
		_register(def)
	# Discover additional definitions once using their logical resource paths.
	var directory := DirAccess.open(DEF_DIR)
	if not directory:
		return
	for file in directory.get_files():
		var path := DEF_DIR + file.trim_suffix(".remap")
		if path.ends_with(".tres") and ResourceLoader.exists(path):
			var def := ResourceLoader.load(path) as EnemyDefinition
			if def and not _defs.has(def.id):
				_register(def)


func _register(def: EnemyDefinition) -> void:
	if def.id.is_empty():
		return
	if not def.model_path.is_empty() and ResourceLoader.exists(def.model_path):
		def.cached_model = ResourceLoader.load(def.model_path) as PackedScene
	_defs[def.id] = def


func get_def(type: String) -> EnemyDefinition:
	return _defs.get(type)


func has_def(type: String) -> bool:
	return _defs.has(type)


func list_registered_types() -> Array[String]:
	var ids: Array[String] = _defs.keys()
	ids.sort()
	return ids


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


# A portal escape or wave clear can free the target between player ticks.
func _release_lock(body: Enemy) -> void:
	for actor in body.get_tree().get_nodes_in_group("player"):
		if actor.has_method("_set_target") and actor.get("locked_target") == body:
			actor.call("_set_target", null)


func spawn(type: String, pos: Vector3, params: Dictionary = {}) -> CharacterBody3D:
	var def := get_def(type)
	var preview := type in V3_ENEMY_TYPES and (not def or not def.scene)
	if not preview and (not def or not def.scene):
		push_warning("Unknown enemy type '%s'. Using drone." % type)
		type = "drone"
		def = get_def(type)

	var ally := not preview and def.role == "ally"
	# Map previews can lay out the whole roster. Keep the v2 combat cap intact.
	if not preview and not ally and active_count() >= MAX_ACTIVE_ENEMIES:
		push_warning("Active enemy cap reached (8). Spawn skipped.")
		return null
	var eid: int = _next_eid
	_next_eid += 1
	var body: Enemy
	if preview:
		var capsule := PreviewEnemy.new()
		capsule.build(type, _preview_colors(type))
		body = capsule
		body.enemy_type = type
		body.adaptivity = clampf(float(params.get("adaptivity", 0.25)), 0.0, 1.0)
		body.hp = body.max_hp
	else:
		var instance := def.scene.instantiate()
		if not instance is Enemy:
			if instance:
				instance.free()
			push_error("Expected an EnemyBase scene for '%s'." % type)
			return null
		body = instance
		body.apply_enemy_def(def, params)
		body.set_meta("enemy_def", def)
		if ally and body.is_in_group("enemies"):
			body.remove_from_group("enemies")
		elif not ally and not body.is_in_group("enemies"):
			body.add_to_group("enemies")
	body.eid = eid
	if body is Boss:
		body.factory = self
	elif "startup_factory" in body:
		body.startup_factory = self
	if not ally:
		body.tree_exiting.connect(_release_lock.bind(body))
	_issued.append(weakref(body))
	body.name = "%s_%d" % [type, eid]
	body.position = pos
	body.collision_layer = 2 if ally else 4
	body.collision_mask = 5 if ally else 7
	body.set_meta("eid", eid)
	body.set_meta("enemy_type", type)
	body.set_meta("adaptivity", body.adaptivity)
	body.set_meta("params", params.duplicate(true))
	return body


func get_warmup_entries(map_id: String = "all") -> Dictionary:
	return Warmup.get_warmup_entries(map_id)


## Await from the loading screen while host is in the scene tree.
func run_map_warmup(host: Node3D, map_id: String = "all") -> Dictionary:
	return await Warmup.run_warmup(host, map_id)
