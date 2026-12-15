class_name EnemyBase
extends CharacterBody3D

const PaletteKit := preload("res://game/characters/EnemyPaletteKit.gd")
const EnemyDefinition := preload("res://game/enemies/EnemyDef.gd")
const Mech := preload("res://game/characters/MechVisual.gd")
const Hit := preload("res://game/combat/HitData.gd")
const Strike := preload("res://game/combat/Hitbox.gd")
const Receiver := preload("res://game/combat/Hurtbox.gd")
const Events := preload("res://game/autoload/GameEvents.gd")
const FX := preload("res://game/vfx/CombatVFX.gd")
const Palette := preload("res://game/characters/FactionMaterials.gd")
const INTENTS := ["block", "dodge_back", "heavy_punish", "guard_break", "keep_distance", "rush"]
const COUNTERS := ["block", "dodge_back", "heavy_punish"]
enum State { IDLE, CHASE, ATTACK, BLOCK, DODGE, RETREAT, STAGGER, REBOOTING }

@export var enemy_type: String = "drone"
@export var max_hp: float = 30.0
@export var speed := 6.0
@export var damage := 6.0
@export var windup := 0.30
@export var reach := 1.8
@export var size_factor := 0.85
@export var faction := "drone"
@export var model: PackedScene = preload("res://game/characters/assets/models/Leela.gltf")
@export_range(0, 1) var adaptivity: float = 0.25
var enemy_def: EnemyDefinition = null
var eid: int = 0
var hp: float
var state := State.IDLE
var intent := ""
var debug_tag := false
var player: Node3D
var animator: Mech
var elapsed := 0.0
var cooldown := 0.0
var remaining := 0.0
var impulse := Vector3.ZERO
var heading := Vector3.ZERO
var counter_streak := 0
var pending := ""
var reaction := 0.0
var recovery := 0.0
var flash := 0.0
var striking := false:
	set(value):
		if value and not striking and is_node_ready():
			var origin := global_position + Vector3.UP * size_factor
			Events.cue(get_tree(), "swing_heavy" if heavy else "swing_light", origin, 0.9 if heavy else 0.55)
			var fx := FX.get_for_scene(get_tree())
			if fx:
				fx.play_swing_arc(origin, -global_basis.z, 1, heavy)
		striking = value
var heavy := false
var strike_damage := 0.0
var strike_delay := 0.0
var _repath := 0.0
var _sidestep := 0.0
var _mesh: MeshInstance3D
var _pulse := StandardMaterial3D.new()
var _last_tag := ""

@onready var agent: NavigationAgent3D = $NavigationAgent3D
@onready var hitbox: Strike = $Hitbox
@onready var hurtbox: Receiver = $Hurtbox
@onready var tag: Label3D = $Tag


## Configure before add_child so _ready builds the correct rig and colliders.
func apply_enemy_def(def: EnemyDefinition, params: Dictionary = {}) -> void:
	if not def:
		return
	enemy_def = def
	if not is_node_ready() and not ready.is_connected(_install_palette):
		ready.connect(_install_palette, CONNECT_ONE_SHOT)
	enemy_type = def.id
	max_hp = def.max_hp * maxf(0.0, float(params.get("hp_mult", 1.0)))
	hp = max_hp
	adaptivity = clampf(float(params.get("adaptivity", def.default_adaptivity)), 0.0, 1.0)
	speed = def.move_speed
	damage = def.attack_damage
	windup = def.telegraph_time
	reach = float(def.extra_params.get("reach", reach))
	size_factor = def.visual_scale
	faction = def.faction_id
	if def.cached_model:
		model = def.cached_model
	if "duel_mode" in self:
		set("duel_mode", params.get("duel_mode", def.extra_params.get("duel_mode", false)))


# Wait for the subclass to finish building animated sockets and mutable effects.
func _install_palette() -> void:
	var tags := enemy_def.visual_tags
	if tags.size() < 2 or not PaletteKit.PALETTES.has(tags[0]) or has_node("EnemyPaletteKit"):
		return
	var kit := PaletteKit.new()
	kit.name = "EnemyPaletteKit"
	add_child(kit)
	kit.build(self, enemy_def)


func _ready() -> void:
	if has_signal("boss_phase_changed"):
		connect("boss_phase_changed", _phase_cue)
	hp = max_hp
	hurtbox.hit_received.connect(_receive)
	var rig := model.instantiate() as Node3D
	add_child(rig)
	_mesh = rig.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var bounds := _mesh.mesh.get_aabb()
	var height := size_factor * 1.8
	# Native GLTF models face +Z and have different source units.
	rig.rotation.y = PI
	rig.scale = Vector3.ONE * height / bounds.size.y
	rig.position.y = -bounds.position.y * rig.scale.y
	animator = Mech.new()
	animator.faction_id = faction
	rig.add_child(animator)
	var shape := CapsuleShape3D.new()
	shape.radius = size_factor * 0.43
	shape.height = height
	for part: CollisionShape3D in [$Body, $Hurtbox/Shape]:
		part.shape = shape
		part.position.y = height / 2.0
	tag.position.y = height + 0.34
	_pulse.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_pulse.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_pulse.emission_enabled = true
	_pulse.emission_energy_multiplier = 2.0


func _phase_cue(_boss_id: String, _phase: int) -> void:
	Events.cue(get_tree(), "boss_phase", global_position)


func get_state_name() -> String:
	return State.keys()[state].to_lower()


func get_ai_state_snapshot(player_pos: Vector3) -> Dictionary:
	var dist := global_position.distance_to(player_pos)
	return {"eid": eid, "type": enemy_type, "dist": 0 if dist < 2.0 else (1 if dist <= 6.0 else 2),
		"hp": roundi(hp), "state": get_state_name()}


func apply_ai_intent(request: String, _probs: Array = []) -> void:
	if request not in INTENTS or state == State.REBOOTING or request == pending:
		return
	pending = request
	reaction = 0.2


func _execute() -> void:
	var next := pending
	pending = ""
	if next in COUNTERS and counter_streak >= 3:
		next = "rush"
		recovery = 0.85
	counter_streak = counter_streak + 1 if next in COUNTERS else 0
	intent = next
	match next:
		"block": _enter(State.BLOCK, 0.85)
		"dodge_back": _enter(State.DODGE, 0.34)
		"keep_distance": _enter(State.RETREAT, 1.15)
		_: _enter(State.CHASE, 1.6)


func _enter(next: State, duration := 0.0) -> void:
	if state == State.REBOOTING:
		return
	if state == State.ATTACK:
		hitbox.close()
		striking = false
	if state == State.BLOCK:
		animator.set_blocking(false)
	state = next
	elapsed = 0.0
	remaining = duration
	hurtbox.is_blocking = state == State.BLOCK
	hurtbox.is_invincible = state in [State.DODGE, State.REBOOTING]
	match state:
		State.BLOCK: animator.set_blocking(true)
		State.ATTACK:
			if is_in_group("enemies"):
				Events.cue(get_tree(), "enemy_telegraph", global_position, 0.75)
		State.DODGE:
			animator.play_dodge()
			Events.cue(get_tree(), "dodge_whoosh", global_position, 0.6)
			var fx := FX.get_for_scene(get_tree())
			if fx:
				fx.play_dodge_afterimage(global_position, global_basis)
		State.STAGGER: animator.play_hit()
		State.REBOOTING:
			animator.play_reboot()
			Events.cue(get_tree(), "unit_reboot", global_position)
			var fx := FX.get_for_scene(get_tree())
			if fx:
				var colors: Array = Palette.PALETTES.get(faction, Palette.PALETTES.drone)
				fx.play_reboot_burst(global_position, Color(colors[1]))


func _face(offset: Vector3) -> void:
	if offset.length_squared() > 0.0001:
		rotation.y = atan2(-offset.x, -offset.z)


func _path(destination: Vector3) -> Vector3:
	var waypoint := destination
	var map := agent.get_navigation_map()
	if map.is_valid() and NavigationServer3D.map_get_iteration_id(map) > 0 and not NavigationServer3D.map_get_regions(map).is_empty():
		if _repath <= 0.0 or agent.target_position.distance_squared_to(destination) > 2.25:
			agent.target_position = destination
			_repath = 0.22
		var point := agent.get_next_path_position()
		if not agent.is_navigation_finished() and agent.is_target_reachable():
			waypoint = point
	var offset := waypoint - global_position
	offset.y = 0
	var direction := offset.normalized()
	# The baked map excludes moving bodies and sparring targets. Step around
	# a blocking body briefly, then resume the path to the same waypoint.
	if _sidestep > 0.0:
		return direction.cross(Vector3.UP) * (1.0 if eid % 2 else -1.0)
	return direction


func _separate() -> Vector3:
	var force := Vector3.ZERO
	for other: Node3D in get_tree().get_nodes_in_group("enemies"):
		if other == self:
			continue
		var gap := global_position - other.global_position
		gap.y = 0
		var dist := gap.length()
		if dist < 1.65:
			if dist < 0.001:
				gap = Vector3.RIGHT.rotated(Vector3.UP, eid * 2.4)
			force += gap.normalized() * (1.65 - dist) * 3.0
	return force.limit_length(3.0)


func _physics_process(delta: float) -> void:
	if state == State.REBOOTING:
		return
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as Node3D
	if not is_instance_valid(player):
		return
	var offset := player.global_position - global_position
	offset.y = 0
	var dist := offset.length()
	var toward := offset.normalized()
	elapsed += delta
	remaining = maxf(0.0, remaining - delta)
	reaction = maxf(0.0, reaction - delta)
	cooldown = maxf(0.0, cooldown - delta)
	recovery = maxf(0.0, recovery - delta)
	flash = maxf(0.0, flash - delta)
	_repath -= delta
	_sidestep = maxf(0.0, _sidestep - delta)
	heading = Vector3.ZERO
	if state in [State.BLOCK, State.DODGE, State.STAGGER, State.RETREAT] and remaining <= 0.000001:
		intent = ""
		_enter(State.CHASE)
	if state in [State.CHASE, State.IDLE] and reaction <= 0.000001 and pending != "" and recovery <= 0.0:
		_execute()
	match state:
		State.IDLE:
			if elapsed >= 0.2:
				_enter(State.CHASE)
		State.CHASE:
			if remaining <= 0.0:
				intent = ""
			if intent != "":
				_pursue(dist, toward)
			else:
				_decide(dist, toward, delta)
		State.ATTACK: _advance_attack()
		State.BLOCK: _face(toward)
		State.DODGE, State.RETREAT:
			_face(toward)
			heading = -toward * (9.0 if state == State.DODGE else speed)
		State.STAGGER: pass
	_update_visuals()
	if state in [State.CHASE, State.RETREAT]:
		heading += _separate()
	animator.set_locomotion(heading.length() / speed)
	velocity.x = heading.x + impulse.x
	velocity.z = heading.z + impulse.z
	velocity.y = -1.0 if is_on_floor() else velocity.y - 24.0 * delta
	impulse = impulse.move_toward(Vector3.ZERO, 26.0 * delta)
	move_and_slide()
	if state == State.CHASE and _sidestep <= 0.0 and heading.length() > 1.0:
		for i in get_slide_collision_count():
			var contact := get_slide_collision(i)
			if contact.get_collider() is CharacterBody3D and contact.get_normal().dot(heading.normalized()) < -0.75:
				_sidestep = 0.32
				break


func _decide(dist: float, toward: Vector3, _delta: float) -> void:
	_pursue(dist, toward)


func _pursue(dist: float, toward: Vector3) -> void:
	_face(toward)
	if dist <= reach and cooldown <= 0.0:
		_attack(intent in ["heavy_punish", "guard_break"])
	elif dist > reach * 0.85:
		heading = _path(player.global_position) * speed


func _attack(power: bool) -> void:
	_enter(State.ATTACK)
	heavy = power
	strike_damage = enemy_def.heavy_damage if power and enemy_def else damage
	strike_delay = maxf(0.30, windup)
	striking = false


func _advance_attack() -> void:
	if not striking and elapsed >= strike_delay:
		striking = true
		if heavy:
			animator.play_heavy()
		else:
			animator.play_combo(1)
		hitbox.open(heavy, strike_damage, 9.0 if heavy else 3.0)
	if elapsed >= strike_delay + 0.14:
		_finish_attack()


func _finish_attack() -> void:
	cooldown = 0.85
	intent = ""
	_enter(State.CHASE)


func _update_visuals() -> void:
	var text := "%s   %d HP" % [enemy_type, ceili(hp)]
	if debug_tag:
		text += "\n%s  %s" % [get_state_name(), pending if pending != "" else intent]
	if text != _last_tag:
		tag.text = text
		_last_tag = text
	_mesh.material_overlay = null
	if flash > 0.0:
		_glow(Color.WHITE, 0.65)
	elif state == State.ATTACK and not striking:
		_glow(Color("ff491e"), 0.47 + 0.24 * sin(elapsed * 35.0))


func _glow(color: Color, alpha: float) -> void:
	_pulse.albedo_color = Color(color, alpha)
	_pulse.emission = color
	_mesh.material_overlay = _pulse


func _receive(hit: Hit) -> void:
	if hit.evaded or state == State.REBOOTING:
		return
	var rear := hit.direction.dot(-global_basis.z) > 0.45
	if hurtbox.is_blocking:
		hit.guard_broken = hit.guard_break or hit.heavy
		hit.blocked = not hit.guard_broken
		if hit.blocked:
			hit.damage *= 0.3
	var multiplier := _damage_scale(rear)
	# Subclasses gate rear vulnerability by phase.
	if enemy_def and rear and multiplier > 1.0:
		multiplier = enemy_def.rear_damage_mult
	hit.damage *= multiplier
	FX.impact(get_tree(), global_position + Vector3.UP * size_factor, hit, multiplier > 1.0)
	hp = maxf(0.0, hp - hit.damage)
	flash = 0.1
	impulse = hit.direction * hit.knockback * (0.2 if hit.blocked else 1.0)
	if hp <= 0.0:
		_reboot()
	else:
		_on_hit(hit, rear)


func _damage_scale(rear: bool) -> float:
	return enemy_def.rear_damage_mult if enemy_def and rear else 1.0


func _on_hit(hit: Hit, _rear: bool) -> void:
	if hit.heavy or hit.guard_broken:
		_enter(State.STAGGER, 0.65)
	elif not hit.blocked:
		_enter(State.STAGGER, 0.22)


func _reboot() -> void:
	_enter(State.REBOOTING)
	hitbox.close()
	hurtbox.set_deferred("monitorable", false)
	$Hurtbox/Shape.set_deferred("disabled", true)
	$Hitbox/Shape.set_deferred("disabled", true)
	$Body.set_deferred("disabled", true)
	_mesh.material_overlay = null
	tag.text = "REBOOTING"
	remove_from_group("enemies")
	var events := get_node_or_null("/root/GameEvents") as Events
	if not events:
		events = get_tree().get_first_node_in_group("arena_event_bus") as Events
	if events:
		# A2's typed signal takes a String, while AI snapshots use int.
		events.enemy_defeated.emit(str(eid), enemy_type)
	await get_tree().create_timer(2.0).timeout
	queue_free()
