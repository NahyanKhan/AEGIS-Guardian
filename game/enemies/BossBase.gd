class_name BossBase
extends "res://game/enemies/EnemyBase.gd"

signal boss_phase_changed(boss_id: String, new_phase: int)
signal boss_hp_changed(boss_id: String, hp: float, max_hp: float)

const Combat := preload("res://game/combat/CombatComponent.gd")
const Armor := preload("res://game/characters/ArmorAttachments.gd")
@export var special_interval := 8.0
var special_wait := 1.0
var armor := Armor.new()
const BURST_TIME := 0.7
const BURST_RADIUS := 5.0
const DASH_TIME := 0.24

@export var thresholds := PackedFloat32Array([0.6, 0.3])
@export var accent := Color.WHITE
var phase := 1
var transition := 0.0
var move_name := ""
var factory: Node
var _radius := 0.0
var _dash_distance := 0.0
@onready var _ring := MeshInstance3D.new()
@onready var _beam := MeshInstance3D.new()
var _circle := CylinderShape3D.new()
var _sweep := BoxShape3D.new()


func apply_enemy_def(def: EnemyDefinition, params: Dictionary = {}) -> void:
	super(def, params)
	if not def:
		return
	thresholds = def.boss_phase_thresholds.duplicate()
	special_interval = float(def.extra_params.get("special_interval", special_interval))
	accent = def.extra_params.get("telegraph_color", def.accent_color)


func _ready() -> void:
	super()
	armor.style = faction
	animator.get_parent().add_child(armor)
	_circle.height = 1.8
	_sweep.size = Vector3(2.6, 1.8, 2.4)
	var torus := TorusMesh.new()
	torus.outer_radius = 1.0
	torus.inner_radius = 0.96
	torus.rings = 48
	torus.ring_segments = 6
	_ring.mesh = torus
	_ring.position.y = 0.065
	_beam.mesh = BoxMesh.new()
	var neon := StandardMaterial3D.new()
	neon.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	neon.albedo_color = accent
	neon.emission_enabled = true
	neon.emission = accent
	neon.emission_energy_multiplier = 2.0
	for indicator: MeshInstance3D in [_ring, _beam]:
		indicator.material_override = neon
		indicator.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		indicator.visible = false
		add_child(indicator)
	boss_hp_changed.emit(enemy_type, hp, max_hp)


func _receive(hit: Hit) -> void:
	if transition > 0.0 or state == State.REBOOTING or hit.evaded:
		return
	super(hit)
	boss_hp_changed.emit(enemy_type, hp, max_hp)
	if hp <= 0.0:
		return
	while phase <= thresholds.size() and hp <= max_hp * thresholds[phase - 1] + 0.0001:
		phase += 1
		_enter(State.IDLE)
		transition = BURST_TIME
		hurtbox.is_invincible = true
		impulse = Vector3.ZERO
		intent = ""
		cooldown = 0.0
		speed *= 1.1
		boss_phase_changed.emit(enemy_type, phase)


func _physics_process(delta: float) -> void:
	special_wait = maxf(0.0, special_wait - delta)
	if transition <= 0.0:
		super(delta)
		return
	transition = maxf(0.0, transition - delta)
	animator.set_locomotion(0.0)
	_update_visuals()
	if transition <= 0.000001:
		transition = 0.0
		# Push without a damage contact, energy gain or hit-stop.
		for body: Node3D in get_tree().get_nodes_in_group("player") + get_tree().get_nodes_in_group("allies"):
			var away := body.global_position - global_position
			away.y = 0.0
			if away.length() > BURST_RADIUS:
				continue
			var combat := body.get_node_or_null("CombatComponent") as Combat
			if combat and not combat.hurtbox.is_invincible:
				combat.impulse = away.normalized() * 10.0
			elif body.has_method("push_away"):
				body.push_away(away.normalized() * 10.0)
		_enter(State.CHASE)
		_phase_ready()


func _phase_ready() -> void:
	pass


func _pursue(dist: float, toward: Vector3) -> void:
	if cooldown <= 0.0 and special_wait <= 0.0 and dist <= 11.0 and intent == "":
		_face(toward)
		special_wait = special_interval / (1.0 + 0.22 * (phase - 1))
		_signature(dist)
	else:
		super(dist, toward)


func _signature(_dist: float) -> void:
	_attack(true)


func _lane(length: float, width: float) -> void:
	_beam.scale = Vector3(width, 0.035, length)
	_beam.position = Vector3(0, 0.045, -length * 0.5)


func _special_area(shape: Shape3D, center: Vector3) -> Strike:
	var area := Strike.new()
	area.team = "enemy"
	area.monitorable = false
	area.monitoring = false
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = center
	area.add_child(collider)
	add_child(area)
	area.top_level = true
	area.global_transform = global_transform
	return area


func _enter(next: State, duration := 0.0) -> void:
	super(next, duration)
	_ring.visible = false
	_beam.visible = false
	if next != State.ATTACK:
		move_name = ""


func _windup(label: String, amount: float, delay: float, power: bool, radius := 0.0, dash := 0.0) -> void:
	_enter(State.ATTACK)
	move_name = label
	heavy = power
	strike_damage = amount
	if enemy_def and label in enemy_def.extra_params.get("heavy_moves", []):
		strike_damage = enemy_def.heavy_damage
	strike_delay = maxf(0.30, delay)
	striking = false
	_radius = radius
	_dash_distance = dash
	# Counter-guards can start from a Jolt contact callback.
	var shape: CollisionShape3D = $Hitbox/Shape
	if radius > 0.0:
		_circle.set_deferred("radius", radius)
		shape.set_deferred("shape", _circle)
		shape.set_deferred("position", Vector3(0, 0.9, 0))
	else:
		shape.set_deferred("shape", _sweep)
		shape.set_deferred("position", Vector3(0, 0.9, -1.25))
	if dash > 0.0:
		_beam.scale = Vector3(0.3, 0.035, dash + 2.0)
		_beam.position = Vector3(0, 0.04, -(dash + 2.0) / 2.0)


func _dash(amount: float) -> void:
	var offset := player.global_position - global_position
	offset.y = 0
	_face(offset)
	_windup("Dash-Strike", amount, 0.40, false, 0.0, clampf(offset.length() - 1.1, 0.5, 8.0))


func _advance_attack() -> void:
	if not striking and elapsed + 0.000001 >= strike_delay:
		striking = true
		if move_name == "Tactical Finish":
			animator.play_combo(2)
		elif heavy or move_name == "Counter Slash":
			animator.play_heavy()
		else:
			animator.play_combo(1)
		hitbox.open(heavy, strike_damage, 8.0 if heavy else 3.0)
	if not striking:
		return
	if _dash_distance > 0.0 and elapsed < strike_delay + DASH_TIME:
		heading = -global_basis.z * _dash_distance / DASH_TIME
	elif elapsed >= strike_delay + 0.15:
		_finish_attack()


func _finish_attack() -> void:
	super()
	cooldown = 1.05 - 0.22 * (phase - 1)


func _update_visuals() -> void:
	super()
	var charging := state == State.ATTACK and not striking
	_beam.visible = charging and _dash_distance > 0.0
	_ring.visible = transition > 0.0 or (charging and _radius > 0.0)
	if transition > 0.0:
		_ring.scale = Vector3.ONE * maxf(0.1, BURST_RADIUS * (1.0 - transition / BURST_TIME))
		_glow(accent, 0.52 + 0.28 * sin(transition * 30.0))
	elif charging:
		if _radius > 0.0:
			_ring.scale = Vector3.ONE * maxf(0.1, _radius * elapsed / strike_delay)
		_glow(accent, 0.5 + 0.24 * sin(elapsed * 32.0))
