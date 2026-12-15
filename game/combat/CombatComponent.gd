class_name CombatComponent
extends Node

const Powers := preload("res://game/autoload/PowerMode.gd")
var powers: Powers
var _swing_damage := 0.0
var _burst_radius := 0.0
var _guard_duration := 1.0
var _stagger_scale := 1.0

const Hit := preload("res://game/combat/HitData.gd")
const Strike := preload("res://game/combat/Hitbox.gd")
const Receiver := preload("res://game/combat/Hurtbox.gd")
const Stats := preload("res://game/autoload/PlayerState.gd")
const FX := preload("res://game/vfx/CombatVFX.gd")
const Events := preload("res://game/autoload/GameEvents.gd")

class SurgeHitbox extends Strike:
	var volume := CylinderShape3D.new()

	func _on_area_entered(area: Area3D) -> void:
		# Swarms are resolved per pixel when the wave is released.
		if area.get_parent().is_in_group("pixel_swarms"):
			return
		# Large hurtboxes may overlap the rim while their centers are beyond it.
		var offset := area.global_position - global_position
		offset.y = 0.0
		if offset.length_squared() <= volume.radius * volume.radius:
			super(area)

enum Action { IDLE, LIGHT, HEAVY, DODGE, BLOCK, SPECIAL }
signal combat_action_performed(action_id: int)
signal block_changed(active: bool)
signal damaged(hit: Hit)
signal landed(hit: Hit)
signal defeated
signal perfect_dodge_triggered(attacker: Node)

const PERFECT_WINDOW := 0.28
const PERFECT_COOLDOWN_MS := 1200
@export_range(0.1, 2.0, 0.01) var perfect_dodge_duration := 0.5
var last_perfect_dodge_ms := -PERFECT_COOLDOWN_MS
# The global clock has one owner during a perfect dodge. Hit-stop callbacks
# can finish normally, but cannot change the clock during this interval.
static var _slow_owner := 0
var _slow_until_ms := 0
signal surge_released(radius: float)
signal feedback(at: Vector3, amount: float, kind: String)
const REBOOT_TIME := 3.0
var reboot_left := 0.0
var protection := 0.0
var _base: Array[float] = []

## Zero selects the role default. Any positive override is respected.
@export var max_hp := 0.0
@export var light_damage := 10.0
@export var heavy_damage := 25.0
@export var light_duration := 0.45
@export var heavy_duration := 0.85
@export var light_windup := 0.12
@export var heavy_windup := 0.35
@export var dodge_duration := 0.35
@export var dodge_cooldown := 0.8
@export var max_stamina := 100.0
@export var stamina_regen := 22.0
@export var block_drain := 12.0
@export var block_cost := 20.0
@export var block_absorption := 0.7
@export var light_force := 2.5
@export var heavy_force := 12.0
@export var special_cost := 50.0:
	get:
		return powers.special_cost(special_cost) if powers else special_cost
@export var special_cooldown := 3.0
@export var special_damage := 40.0
@export var special_radius := 4.5
@export var special_force := 18.0
const CHARGE := 0.18
const SURGE_IFRAMES := 0.40
var special_remaining := 0.0
var surge: SurgeHitbox
@export var hitbox: Strike
@export var hurtbox: Receiver

var hp: float
var stamina: float
var combo_step := 0
var cooldown := 0.0
var action := Action.IDLE
var impulse := Vector3.ZERO
var motion := Vector3.ZERO
var elapsed := 0.0
var stun := 0.0
var freeze_left := 0.0
var interrupt_immunity := 0.0
const INTERRUPT_STUN := 1.0
const INTERRUPT_GRACE := 2.5
var _direction := Vector3.FORWARD
var _queued := false
var _opened := false
var _block_held := false
var _idle_time := 0.0
var _idle_sent := false
static var _freezes := 0
var _local_freezes := 0


func _ready() -> void:
	set_process(false)
	if max_hp <= 0.0:
		max_hp = 200.0 if get_parent().is_in_group("player") else 100.0
	hp = max_hp
	stamina = max_stamina
	hurtbox.hit_received.connect(_receive)
	hitbox.contact.connect(_contact)


func freeze_frame(seconds: float) -> void:
	if hp <= 0 or reboot_left > 0 or hurtbox.is_invincible:
		return
	freeze_left = maxf(freeze_left, seconds)
	_block_held = false
	_interrupt(stun)


func locked() -> bool:
	return freeze_left > 0 or reboot_left > 0 or hp <= 0.0 or stun > 0.0 or action in [Action.LIGHT, Action.HEAVY, Action.DODGE, Action.SPECIAL]


func apply_upgrades(stats: Stats) -> void:
	if _base.is_empty():
		_base.assign([light_damage, heavy_damage, special_damage, dodge_cooldown, stamina_regen])
	max_hp = stats.max_hp
	hp = stats.hp
	light_damage = _base[0] * stats.get_damage_multiplier()
	heavy_damage = _base[1] * stats.get_damage_multiplier()
	special_cost = stats.get_special_cost()
	special_damage = _base[2] + stats.get_special_bonus_damage()
	dodge_cooldown = maxf(0.44, _base[3] - stats.get_dodge_cooldown_reduction())
	stamina_regen = _base[4] * stats.get_total_stamina_regen_multiplier()
	_guard_duration = stats.get_guard_duration()
	_stagger_scale = stats.get_stagger_multiplier()


func aim_at(direction: Vector3) -> void:
	if action in [Action.LIGHT, Action.HEAVY]:
		_direction = direction


func _begin(next: Action, direction: Vector3) -> void:
	_direction = direction.normalized()
	action = next
	elapsed = 0.0
	_opened = false
	_queued = false
	_idle_time = 0.0
	_idle_sent = false
	if next == Action.DODGE:
		Events.cue(get_tree(), "dodge_whoosh", hurtbox.global_position, 0.75)
	combat_action_performed.emit(next)


func setup_surge(body: CharacterBody3D) -> void:
	surge = SurgeHitbox.new()
	surge.name = "SurgeHitbox"
	surge.team = "player"
	surge.monitoring = false
	surge.monitorable = false
	surge.volume.radius = special_radius
	surge.volume.height = 2.1
	var shape := CollisionShape3D.new()
	shape.shape = surge.volume
	shape.position.y = 1.05
	surge.add_child(shape)
	body.add_child(surge)
	surge.contact.connect(_outgoing.bind(surge))
	hitbox.contact.connect(_outgoing.bind(hitbox))


func _outgoing(hit: Hit, source: Strike) -> void:
	if hit.evaded or source._hit_targets.is_empty():
		return
	# Hitbox appends the recipient immediately before resolving each contact.
	var target := source._hit_targets.back() as Node3D
	if not is_instance_valid(target):
		return
	var base := heavy_damage if hit.heavy else light_damage
	var kind := "normal"
	if hit.guard_broken:
		kind = "break"
	elif hit.blocked:
		kind = "blocked"
	elif source == surge or hit.damage > base:
		kind = "critical"
	feedback.emit(target.global_position + Vector3.UP * 1.9, hit.damage, kind)


const Dust := preload("res://game/enemies/dust/DustMarkerHelper.gd")
const AIR_RANGE := 6.5
const AIR_ANGLE := deg_to_rad(55.0)
var air_remaining := 0.0
var _dust: Dust


func _in_blast(origin: Vector3, forward: Vector3, point: Vector3) -> bool:
	var offset := point - origin
	offset.y = 0.0
	if offset.length_squared() > AIR_RANGE * AIR_RANGE or absf(point.y - origin.y) > 2.5:
		return false
	if offset.is_zero_approx():
		return true
	if offset.normalized().dot(forward) + 0.00001 < cos(AIR_ANGLE):
		return false
	var start := origin + Vector3.UP
	var ray := PhysicsRayQueryParameters3D.create(start, start + offset, 1)
	var body := get_parent() as Node3D
	return body.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func air_blast(direction: Vector3) -> bool:
	direction.y = 0.0
	if locked() or air_remaining > 0.0 or stamina < 12.0 or direction.is_zero_approx():
		return false
	var body := get_parent() as Node3D
	var origin := body.global_position
	var forward := direction.normalized()
	stamina -= 12.0
	air_remaining = 1.8
	if not _dust:
		_dust = Dust.new()
		add_child(_dust)
	Dust.wind(body, origin, forward, AIR_RANGE, AIR_ANGLE)
	var hud := Dust.hud(get_tree())
	if hud and "banner" in hud and hud.banner.text.begins_with("DUST CLOUD"):
		hud.toast("AIR CLEAR", 0.45)
	for pile in _dust.get_active_dust_piles():
		if is_instance_valid(pile) and _in_blast(origin, forward, pile.global_position):
			_dust.clear_pile(pile)
	for target in get_tree().get_nodes_in_group("enemies"):
		if not target is Node3D or target.is_queued_for_deletion():
			continue
		var receiver := target.get_node_or_null("Hurtbox") as Receiver
		if not receiver or receiver.is_invincible or not _in_blast(origin, forward, target.global_position):
			continue
		var away: Vector3 = target.global_position - origin
		away.y = 0.0
		var hit := Hit.new()
		hit.attacker = body
		hit.damage = 8.0
		hit.direction = forward if away.is_zero_approx() else away.normalized()
		hit.knockback = 11.0
		if target.has_method("on_air_blast"):
			target.call("on_air_blast", origin, forward, 1.0)
		if is_instance_valid(receiver) and not receiver.is_invincible:
			receiver.receive(hit)
			if not hit.evaded:
				feedback.emit(origin + away + Vector3.UP, hit.damage, "blocked" if hit.blocked else "normal")
	return true


func special(stats: Stats) -> bool:
	if not surge or locked() or special_remaining > 0.0 or stats.energy < special_cost:
		return false
	_burst_radius = powers.get_special_radius_override(special_radius) if powers else special_radius
	stats.add_energy(-special_cost)
	special_remaining = special_cooldown
	_block(false)
	hurtbox.is_invincible = true
	_begin(Action.SPECIAL, _direction)
	return true


func report_special() -> void:
	_idle_time = 0.0
	_idle_sent = false
	combat_action_performed.emit(Action.SPECIAL)


func _surge_tick() -> void:
	if not _opened and elapsed >= CHARGE:
		_opened = true
		surge.volume.radius = _burst_radius
		get_tree().call_group("pixel_swarms", "apply_aoe_burst", surge.global_position, _burst_radius, special_damage)
		surge.open(true, special_damage, special_force)
		Events.cue(get_tree(), "special_surge", hurtbox.global_position)
		surge_released.emit(_burst_radius)
		_hit_stop(0.075)
	if elapsed >= CHARGE + 0.1 and surge._active:
		surge.close()
	if elapsed + 0.000001 >= SURGE_IFRAMES:
		hurtbox.is_invincible = protection > 0.0
		action = Action.IDLE


func attack(heavy: bool, direction: Vector3) -> void:
	if not heavy and action == Action.LIGHT and combo_step < (powers.get_max_light_combo() if powers else 3) and elapsed >= light_duration * 0.6:
		_queued = true
		return
	if locked() or hurtbox.is_blocking:
		return
	combo_step = 0 if heavy else 1
	_swing_damage = heavy_damage if heavy else light_damage
	if heavy and powers and powers.empower_strike():
		_swing_damage *= powers.get_heavy_damage_multiplier()
	_begin(Action.HEAVY if heavy else Action.LIGHT, direction)


func steer_dodge(direction: Vector3) -> void:
	if action == Action.DODGE and not direction.is_zero_approx():
		_direction = direction.normalized()


func dodge(direction: Vector3) -> void:
	if locked() or cooldown > 0.0:
		return
	_block(false)
	cooldown = dodge_cooldown
	hurtbox.is_invincible = true
	_begin(Action.DODGE, direction)


func hold_block(held: bool) -> void:
	_block_held = held
	_block(held and not locked() and stamina > 0.0)


func _block(active: bool) -> void:
	if active == hurtbox.is_blocking:
		return
	hurtbox.is_blocking = active
	if active:
		_begin(Action.BLOCK, _direction)
	else:
		action = Action.IDLE
	block_changed.emit(active)


func _interrupt(seconds: float) -> void:
	_block(false)
	hitbox.close()
	if surge:
		surge.close()
	action = Action.IDLE
	combo_step = 0
	_queued = false
	motion = Vector3.ZERO
	stun = maxf(stun, seconds) if seconds > 0.0 else 0.0


func _try_perfect_dodge(hit: Hit) -> void:
	if action != Action.DODGE or elapsed >= PERFECT_WINDOW or not hurtbox.is_invincible:
		return
	if not powers or not powers.is_neural_sense_active() or get_tree().paused:
		return
	var attacker := hit.attacker
	if not is_instance_valid(attacker) or attacker == get_parent() or not attacker.is_inside_tree():
		return
	# Sparring Guard uses the enemy team without counting toward the wave cap.
	if not attacker.is_in_group("enemies"):
		var other := attacker.get_node_or_null("CombatComponent") as CombatComponent
		if not other or not other.hitbox or other.hitbox.team != "enemy":
			return
	var now := Time.get_ticks_msec()
	if _slow_owner != 0 or now - last_perfect_dodge_ms < PERFECT_COOLDOWN_MS:
		return
	last_perfect_dodge_ms = now
	_slow_until_ms = now + roundi(perfect_dodge_duration * 1000)
	_slow_owner = get_instance_id()
	Engine.time_scale = 0.30
	set_process(true)
	stamina = minf(max_stamina, stamina + 15.0)
	perfect_dodge_triggered.emit(attacker)


func perfect_dodge_active() -> bool:
	return _slow_owner == get_instance_id()


func _process(_delta: float) -> void:
	if Time.get_ticks_msec() >= _slow_until_ms:
		_end_perfect_dodge()


func _end_perfect_dodge() -> void:
	if perfect_dodge_active():
		_slow_owner = 0
		set_process(false)
		Engine.time_scale = 1.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		_end_perfect_dodge()
		if _local_freezes > 0:
			Engine.time_scale = 1.0


func _receive(hit: Hit) -> void:
	if hp <= 0.0:
		hit.evaded = true
		hit.damage = 0.0
		return
	if hit.evaded:
		_try_perfect_dodge(hit)
		damaged.emit(hit)
		return
	if hurtbox.is_blocking:
		if not hit.guard_break:
			hit.blocked = true
			hit.damage *= 1.0 - block_absorption
			stamina = maxf(0.0, stamina - block_cost)
		hit.guard_broken = hit.guard_break or stamina <= 0.0
	hp = maxf(0.0, hp - hit.damage)
	FX.impact(get_tree(), hurtbox.global_position + Vector3.UP, hit)
	var pulse := (is_instance_valid(hit.attacker)
		and hit.attacker.has_method("is_interrupt_pulse")
		and bool(hit.attacker.call("is_interrupt_pulse")))
	if pulse and hp > 0.0 and not hit.blocked:
		# Shared across every Imp. Immune pulses still damage but never refresh stagger.
		if interrupt_immunity <= 0.0:
			_interrupt(INTERRUPT_STUN * _stagger_scale)
			interrupt_immunity = INTERRUPT_STUN + INTERRUPT_GRACE
	elif not hit.blocked or hit.guard_broken or hp <= 0.0:
		_interrupt((0.7 if hit.guard_broken else 0.22) * _stagger_scale)
	impulse = hit.direction * hit.knockback * (0.2 if hit.blocked else 1.0)
	if surge:
		feedback.emit(hurtbox.global_position + Vector3.UP * 1.5, hit.damage, "taken")
	damaged.emit(hit)
	if hp <= 0.0:
		hurtbox.is_invincible = true
		_reboot_effect()
		defeated.emit()


func _reboot_effect() -> void:
	var fx := FX.get_for_scene(get_tree())
	if fx:
		fx.play_reboot_burst(hurtbox.global_position, Color("00c7fd") if surge else Color("ffaf34"))
	Events.cue(get_tree(), "unit_reboot", hurtbox.global_position)


func _contact(hit: Hit) -> void:
	landed.emit(hit)
	if not hit.evaded:
		_hit_stop(0.075 if hit.heavy else 0.045)


func _hit_stop(duration: float) -> void:
	if _slow_owner != 0 or get_tree().paused:
		return
	_freezes += 1
	_local_freezes += 1
	Engine.time_scale = 0.08
	await get_tree().create_timer(duration, true, false, true).timeout
	_local_freezes -= 1
	_freezes -= 1
	if _freezes == 0 and _slow_owner == 0:
		Engine.time_scale = 1.0


func _exit_tree() -> void:
	_end_perfect_dodge()
	freeze_left = 0.0
	stun = 0.0
	interrupt_immunity = 0.0
	_freezes -= _local_freezes
	_local_freezes = 0
	if _slow_owner == 0 and (_freezes == 0 or surge):
		Engine.time_scale = 1.0


func start_reboot() -> void:
	_end_perfect_dodge()
	freeze_left = 0.0
	interrupt_immunity = 0.0
	_interrupt(0.0)
	impulse = Vector3.ZERO
	_block_held = false
	hurtbox.is_invincible = true
	hurtbox.set_deferred("monitorable", false)
	reboot_left = REBOOT_TIME
	Engine.time_scale = 1.0


func reset() -> void:
	air_remaining = 0.0
	_end_perfect_dodge()
	freeze_left = 0.0
	reboot_left = 0.0
	protection = 0.0
	hurtbox.set_deferred("monitorable", true)
	interrupt_immunity = 0.0
	_interrupt(0.0)
	hp = max_hp
	stamina = max_stamina
	cooldown = 0.0
	special_remaining = 0.0
	impulse = Vector3.ZERO
	hurtbox.is_invincible = false
	_block_held = false


# Called by the body before move_and_slide, once per physics tick.
func tick(delta: float, moving: bool) -> void:
	air_remaining = maxf(0.0, air_remaining - delta)
	if air_remaining < 0.000001:
		air_remaining = 0.0
	motion = Vector3.ZERO
	if freeze_left > 0.0:
		freeze_left = maxf(0, freeze_left - delta)
		if freeze_left < 0.000001:
			freeze_left = 0.0
		return
	if hp <= 0.0:
		return
	if protection > 0.0:
		protection = maxf(0.0, protection - delta)
		if protection < 0.000001:
			protection = 0.0
			hurtbox.is_invincible = action == Action.DODGE or (action == Action.SPECIAL and elapsed < SURGE_IFRAMES)
	cooldown = move_toward(cooldown, 0.0, delta)
	special_remaining = move_toward(special_remaining, 0.0, delta)
	if special_remaining < 0.000001:
		special_remaining = 0.0
	interrupt_immunity = move_toward(interrupt_immunity, 0.0, delta)
	if interrupt_immunity < 0.000001:
		interrupt_immunity = 0.0
	stun = move_toward(stun, 0.0, delta)
	if stun < 0.000001:
		stun = 0.0
	elapsed += delta
	hold_block(_block_held)
	if hurtbox.is_blocking:
		stamina = maxf(0.0, stamina - block_drain * delta / _guard_duration)
		if stamina <= 0.0:
			_interrupt(0.7 * _stagger_scale)
	else:
		stamina = minf(max_stamina, stamina + stamina_regen * delta)
	if action == Action.DODGE:
		motion = _direction * 11.0
		if elapsed + 0.000001 >= dodge_duration:
			hurtbox.is_invincible = protection > 0.0
			action = Action.IDLE
	elif action == Action.SPECIAL:
		_surge_tick()
	elif action in [Action.LIGHT, Action.HEAVY]:
		_swing()
	motion += impulse
	impulse = impulse.move_toward(Vector3.ZERO, 26.0 * delta)
	if moving or _block_held:
		_idle_time = 0.0
		_idle_sent = false
	elif not _idle_sent:
		_idle_time += delta
		if _idle_time + 0.000001 >= 1.0:
			_idle_sent = true
			combat_action_performed.emit(Action.IDLE)


func _swing() -> void:
	var heavy := action == Action.HEAVY
	var windup := heavy_windup if heavy else light_windup
	var duration := heavy_duration if heavy else light_duration
	if elapsed >= windup and not _opened:
		_opened = true
		var origin := hurtbox.global_position + Vector3.UP
		var fx := FX.get_for_scene(get_tree())
		if fx:
			fx.play_swing_arc(origin, _direction, combo_step, heavy)
		Events.cue(get_tree(), "swing_heavy" if heavy else "swing_light", origin, 1.0 if heavy else 0.65)
		var force := heavy_force if heavy else light_force
		hitbox.open(heavy, _swing_damage, heavy_force if combo_step == 4 else force)
	if elapsed >= windup + 0.12:
		hitbox.close()
	elif not heavy:
		motion = _direction * 1.7
	if elapsed + 0.000001 >= duration:
		# Reserve the fourth strike only at the chain boundary. If CPU was
		# switched off or depleted, finish the ordinary three-hit combo.
		if _queued and combo_step == 3:
			_queued = powers != null and powers.empower_strike()
			if _queued:
				_swing_damage = light_damage * Powers.Config.FINISHER_MULT
		if _queued:
			combo_step += 1
			_begin(Action.LIGHT, _direction)
		else:
			combo_step = 0
			action = Action.IDLE
