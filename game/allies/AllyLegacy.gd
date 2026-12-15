extends "res://game/enemies/EnemyBase.gd"

const Armor := preload("res://game/characters/ArmorAttachments.gd")
const Combat := preload("res://game/combat/CombatComponent.gd")
signal guardian_sync
@export var bash_interval := 8.0
@export var sync_interval := 15.0
var bash_wait := 0.0
var sync_wait := 0.0
var bashing := false
var _armor: Armor
var _normal_shape: Shape3D
var _shield := BoxShape3D.new()

var target: Node3D
var _second := false
var _reboot_left := 0.0


func apply_enemy_def(def: EnemyDefinition, params: Dictionary = {}) -> void:
	super(def, params)
	if not def:
		return
	bash_interval = float(def.extra_params.get("bash_interval", bash_interval))
	sync_interval = float(def.extra_params.get("sync_interval", sync_interval))


func _ready() -> void:
	super()
	_equip()
	_normal_shape = $Hitbox/Shape.shape
	_shield.size = Vector3(3.2,1.65,2.65)


func _equip() -> void:
	_armor = Armor.new()
	_armor.style = faction
	animator.get_parent().add_child(_armor)


func _support() -> void:
	if sync_wait > 0.0 or not is_instance_valid(player) or not player.has_method("guardian_sync"):
		return
	var combat := player.get_node_or_null("CombatComponent") as Combat
	if not combat or combat.hp <= 0.0 or combat.hp >= combat.max_hp * 0.65:
		return
	sync_wait = sync_interval
	var radius := maxf(1.0,global_position.distance_to(player.global_position))
	var fx := FX.get_for_scene(get_tree())
	if fx:
		fx.play_wave(global_position+Vector3.UP*0.1,Color("00c7fd"),radius,0.52)
		fx.play_wave(global_position+Vector3.UP*0.16,Color("ffb800"),radius,0.65)
		fx.play_wave(player.global_position+Vector3.UP*0.72,Color("00c7fd"),1.35,0.55)
	Events.cue(get_tree(), "legacy_heal", global_position)
	player.call("guardian_sync")
	guardian_sync.emit()


func _enter(next: State, duration := 0.0) -> void:
	if bashing:
		bashing = false
		$Hitbox/Shape.set_deferred("shape",_normal_shape)
	super(next,duration)


func set_follow_target(follow: Node3D) -> void:
	player = follow
	_repath = 0.0


func push_away(force: Vector3) -> void:
	if state != State.REBOOTING:
		impulse = force


func _pick_enemy() -> Node3D:
	var best := INF
	var chosen: Node3D
	for enemy: Node3D in get_tree().get_nodes_in_group("enemies"):
		if enemy.is_queued_for_deletion():
			continue
		var distance := global_position.distance_to(enemy.global_position)
		var threat := player.global_position.distance_to(enemy.global_position)
		if distance > 13.0 and threat > 9.0:
			continue
		# Prefer nearby attackers threatening the player over distant targets.
		var score := distance - (5.0 if threat <= 3.5 else 0.0)
		if score < best:
			best = score
			chosen = enemy
	return chosen


func _decide(dist: float, toward: Vector3, _delta: float) -> void:
	target = _pick_enemy()
	if target:
		var offset := target.global_position - global_position
		offset.y = 0
		_face(offset)
		if offset.length() <= 3.8 and bash_wait <= 0.0 and cooldown <= 0.0:
			_attack(true)
			bashing = true
			_second = false
			bash_wait = bash_interval
			strike_damage = enemy_def.heavy_damage if enemy_def else 20.0
			$Hitbox/Shape.set_deferred("shape",_shield)
			_armor.flare(0.5)
		elif offset.length() > reach:
			heading = _path(target.global_position) * speed
		elif cooldown <= 0.0:
			_second = false
			_attack(false)
		return
	_face(toward)
	if dist > 4.0:
		heading = _path(player.global_position) * minf(speed, (dist - 3.8) * 4.0)
	elif dist < 3.0:
		heading = -toward * minf(speed, (3.1 - dist) * 4.0)


func _advance_attack() -> void:
	if bashing:
		if elapsed >= strike_delay - 0.16 and elapsed < strike_delay + 0.08:
			heading = -global_basis.z * 9.0
		if not striking and elapsed >= strike_delay:
			striking = true
			animator.play_heavy()
			hitbox.open(true,strike_damage,12.0)
			var origin := global_position - global_basis.z * 1.3
			var fx := FX.get_for_scene(get_tree())
			if fx:
				fx.play_wave(origin+Vector3.UP*0.48,Color("00c7fd"),1.8,0.3)
				fx.play_wave(origin+Vector3.UP*0.53,Color("ffb800"),1.5,0.24)
		if elapsed >= strike_delay + 0.15:
			_finish_attack()
		return
	var starting := _second and not striking and elapsed >= strike_delay
	super()
	if starting and striking:
		animator.play_combo(2)


func _finish_attack() -> void:
	if not bashing and not _second and is_instance_valid(target) and target.is_in_group("enemies") and global_position.distance_to(target.global_position) < 2.35:
		_second = true
		_face(target.global_position - global_position)
		_attack(false)
	else:
		super()


func _reboot() -> void:
	_enter(State.REBOOTING)
	_reboot_left = 6.0
	impulse = Vector3.ZERO
	velocity = Vector3.ZERO
	target = null
	hitbox.close()
	hurtbox.set_deferred("monitorable", false)
	$Body.set_deferred("disabled", true)
	_mesh.material_overlay = null


func _physics_process(delta: float) -> void:
	sync_wait = maxf(0.0,sync_wait-delta)
	bash_wait = maxf(0.0,bash_wait-delta)
	if state != State.REBOOTING:
		super(delta)
		_support()
		return
	_reboot_left -= delta
	tag.text = "LEGACY   REBOOT   %.1f" % maxf(0.0, _reboot_left)
	if _reboot_left > 0.000001:
		return
	# A4's reboot animation is terminal. Replace just the native rig so the
	# ally, its follow target, instance ID and signal connections survive.
	var old := animator.get_parent() as Node3D
	var rig := model.instantiate() as Node3D
	rig.transform = old.transform
	old.visible = false
	old.queue_free()
	add_child(rig)
	_mesh = rig.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	animator = Mech.new()
	animator.faction_id = faction
	rig.add_child(animator)
	_equip()
	hp = max_hp * 0.6
	state = State.IDLE
	_enter(State.CHASE)
	_last_tag = ""
	flash = 0.0
	hurtbox.set_deferred("monitorable", true)
	$Body.set_deferred("disabled", false)
