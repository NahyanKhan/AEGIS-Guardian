extends CharacterBody3D

const Powers := preload("res://game/autoload/PowerMode.gd")
var powers: Powers
var arena_controls := false
var _unlocks: Array[String] = []
var _poll_progress := 0.0

const Animator := preload("res://game/characters/CharacterAnimator.gd")
const Armor := preload("res://game/characters/ArmorAttachments.gd")
const CYAN := Color("00c7fd")
const FX := preload("res://game/vfx/CombatVFX.gd")
const Combat := preload("res://game/combat/CombatComponent.gd")
const Hit := preload("res://game/combat/HitData.gd")
const State := preload("res://game/autoload/PlayerState.gd")
const Link := preload("res://game/autoload/AILink.gd")
const Rig := preload("res://game/player/CameraRig.gd")
const Enemy := preload("res://game/enemies/EnemyBase.gd")
const Boss := preload("res://game/enemies/BossBase.gd")
var locked_target: Enemy
var _dodge_forward := Vector3.ZERO
var _regen_delay := 0.0
var _kit: UpgradeKit

@export var move_speed: float = 7.5
@export var sprint_multiplier: float = 1.5
@export var acceleration: float = 40.0
@export var deceleration: float = 45.0
@export var gravity: float = 24.0
@export var jump_speed: float = 7.5
@export var turn_speed: float = 14.0
@export var light_energy := 8.0
@export var heavy_energy := 15.0

var movement_locked: bool = false
var _jump_requested := false
var controls_inverted: bool = false
var speed_multiplier: float = 1.0
var stats: State
var ai_link: Link
var _combat_quiet := 0.0
var _walking := Vector2.ZERO

@onready var visual: Node3D = $VisualRoot
@onready var character_animator: Animator = $VisualRoot/CharacterAnimator
@onready var combat: Combat = $CombatComponent
@onready var pivot: Rig = $CameraPivot


func _strength(action: StringName, fallback: Key) -> float:
	if InputMap.has_action(action):
		return Input.get_action_strength(action)
	return float(Input.is_physical_key_pressed(fallback))


func get_move_input_vector() -> Vector2:
	if movement_locked:
		return Vector2.ZERO
	var back := &"move_backward" if InputMap.has_action(&"move_backward") else &"move_back"
	var axes := Vector2(
		_strength(&"move_right", KEY_D) - _strength(&"move_left", KEY_A),
		_strength(back, KEY_S) - _strength(&"move_forward", KEY_W)
	).limit_length()
	# Avoid adding the same stick twice if it is also bound in InputMap.
	for device in Input.get_connected_joypads():
		var stick := Vector2(Input.get_joy_axis(device, JOY_AXIS_LEFT_X),
				Input.get_joy_axis(device, JOY_AXIS_LEFT_Y))
		var strength := clampf((stick.length() - 0.15) / 0.85, 0.0, 1.0)
		if strength > axes.length():
			axes = stick.normalized() * strength
	return -axes if controls_inverted else axes


func get_facing_direction() -> Vector3:
	return -visual.global_basis.z.normalized()


func _ready() -> void:
	_warm_fx.call_deferred()
	stats = get_node_or_null("/root/PlayerState") as State
	if stats == null:
		stats = State.new()
		add_child(stats)
		stats.max_hp = combat.max_hp
		stats.hp = combat.max_hp
	else:
		combat.max_hp = stats.max_hp
		combat.hp = stats.hp
		if has_node("/root/GameEvents"):
			get_node("/root/GameEvents").player_hp_changed.connect(_sync_hp)
	stats.bind_events()
	powers = get_node_or_null("/root/PowerMode") as Powers
	if not powers:
		powers = Powers.new()
		powers.name = "PowerMode"
		add_child(powers)
	powers.stats = stats
	combat.powers = powers
	powers.mode_changed.connect(_sync_modes)
	powers.overdrive_started.connect(_sync_modes)
	powers.overdrive_ended.connect(_sync_modes)
	refresh_unlocks()
	_kit = UpgradeKit.new($VisualRoot/Armor)
	stats.progression_restored.connect(_sync_upgrades)
	stats.chips_changed.connect(_sync_upgrades)
	stats.upgrade_purchased.connect(_upgraded)
	_sync_upgrades()
	ai_link = get_node_or_null("/root/AILink") as Link
	if not ai_link:
		ai_link = Link.new()
		ai_link.name = "AILink"
		add_child(ai_link)
	combat.combat_action_performed.connect(_record_action)
	combat.setup_surge(self)
	combat.surge_released.connect(_release_surge)
	combat.combat_action_performed.connect(_animate)
	combat.block_changed.connect(character_animator.set_blocking)
	combat.perfect_dodge_triggered.connect(_perfect_dodge)
	combat.damaged.connect(_damaged)
	combat.landed.connect(_landed)
	combat.defeated.connect(_reboot)
	# Fit the imported one-shots to their actual combat windows.
	var tree: AnimationTree = $VisualRoot/AnimationTree
	var machine := tree.tree_root as AnimationNodeStateMachine
	for state: String in ["combo_1", "combo_2", "combo_3", "heavy", "dodge"]:
		var node := machine.get_node(state) as AnimationNodeAnimation
		node.use_custom_timeline = true
		node.stretch_time_scale = true
		node.timeline_length = combat.light_duration
		if state == "heavy":
			node.timeline_length = combat.heavy_duration
		elif state == "dodge":
			node.timeline_length = combat.dodge_duration
	if combat.hp <= 0.0:
		_reboot()


func refresh_unlocks() -> void:
	var unlocked := powers.available()
	var previous := _unlocks
	_unlocks = unlocked
	if powers.current != "none" and powers.current not in unlocked:
		powers.set_mode("none")
	_sync_modes()
	var bus := get_node_or_null("/root/GameEvents")
	if bus and bus.has_signal("stamp_lit"):
		for component in unlocked:
			if component not in previous:
				bus.emit_signal("stamp_lit", component)


func _sync_modes(_value: Variant = null) -> void:
	$VisualRoot/Armor.sync_back_stamps(_unlocks, powers.current, powers.overdrive_active)


func toggle_mode(mode: String) -> void:
	refresh_unlocks()
	powers.set_mode("none" if powers.current == mode else mode)


func _power_input(event: InputEvent) -> bool:
	if not event.is_pressed():
		return false
	if arena_controls and event is InputEventKey and event.keycode in [KEY_1, KEY_2, KEY_3, KEY_4]:
		return false
	for i in 4:
		var mode: String = Powers.MODES[i + 1] if i < 3 else "overdrive"
		var action := "power_overdrive" if i == 3 else "power_mode_" + mode
		var fallback: int = [KEY_1, KEY_2, KEY_3, KEY_V][i]
		if InputMap.has_action(action):
			if not event.is_action_pressed(action):
				continue
		elif arena_controls or not event is InputEventKey or event.keycode != fallback:
			continue
		if i == 3:
			powers.trigger_overdrive()
		else:
			toggle_mode(mode)
		return true
	return false


func _warm_fx() -> void:
	if is_inside_tree():
		FX.get_for_scene(get_tree())


func _exit_tree() -> void:
	locked_target = null
	if is_instance_valid(pivot):
		pivot.focus = null
	if is_instance_valid(ai_link) and ai_link.is_inside_tree():
		ai_link.reset_session()
	Engine.time_scale = 1.0
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _upgraded(_id: String, _level: int) -> void:
	_sync_upgrades()


func _sync_upgrades() -> void:
	combat.apply_upgrades(stats)
	_kit.sync(stats)
	$VisualRoot/Armor.set_reactor_installed(stats.get_upgrade_level("capacitor") > 0)


func _reboot() -> void:
	_set_target(null)
	combat.start_reboot()
	velocity = Vector3.ZERO
	_walking = Vector2.ZERO
	_jump_requested = false
	character_animator.play_reboot()


func _recover() -> void:
	combat.reset()
	combat.protection = 1.5
	combat.hurtbox.is_invincible = true
	stats.set_hp(combat.hp)
	character_animator.set_locomotion(0.0)
	# Reboot is terminal for normal animator actions. Restart its guarded playback directly.
	character_animator._play("idle")


func _set_target(enemy: Enemy) -> void:
	locked_target = enemy
	pivot.focus = null if combat.action == Combat.Action.DODGE else enemy


func _valid_target(enemy: Enemy, limit: float) -> bool:
	return is_instance_valid(enemy) and enemy.is_in_group("enemies") and not enemy.is_queued_for_deletion() \
		and enemy.hp > 0 and enemy.state != Enemy.State.REBOOTING \
		and global_position.distance_squared_to(enemy.global_position) <= limit * limit


func toggle_lock() -> void:
	if _valid_target(locked_target, 22.0):
		_set_target(null)
		return
	var best: Enemy = null
	var closest := INF
	for node in get_tree().get_nodes_in_group("enemies"):
		if not node is Enemy or not _valid_target(node, 18.0):
			continue
		if best is Boss and not node is Boss:
			continue
		var distance := global_position.distance_squared_to(node.global_position)
		if distance < closest or (node is Boss and not best is Boss):
			best = node
			closest = distance
	_set_target(best)


func _track_target() -> void:
	if not _valid_target(locked_target, 22.0):
		_set_target(null)
		return
	if combat.action == Combat.Action.DODGE:
		return
	pivot.focus = locked_target
	var aim := locked_target.global_position - global_position
	aim.y = 0.0
	if not aim.is_zero_approx():
		visual.look_at(visual.global_position + aim)
		combat.aim_at(aim.normalized())


func _record_action(action_id: int) -> void:
	# CombatComponent's idle includes movement. AI tracks combat inactivity alone.
	if action_id != Combat.Action.IDLE:
		_combat_quiet = 0.0
		ai_link.record_player_action(action_id)


func _sync_hp(current: float, maximum: float) -> void:
	combat.max_hp = maximum
	combat.hp = current


func _animate(action: int) -> void:
	if action in [Combat.Action.LIGHT, Combat.Action.HEAVY]:
		$VisualRoot/Armor.flare(combat.heavy_duration if action == Combat.Action.HEAVY else combat.light_duration)
	match action:
		Combat.Action.LIGHT: character_animator.play_combo(combat.combo_step)
		Combat.Action.HEAVY: character_animator.play_heavy()
		Combat.Action.DODGE:
			character_animator.play_dodge()
			var fx := FX.get_for_scene(get_tree())
			if fx:
				fx.play_dodge_afterimage(global_position, visual.global_basis)
		Combat.Action.SPECIAL:
			character_animator.play_heavy()
			$VisualRoot/Armor.flare(Combat.SURGE_IFRAMES)
			var fx := FX.get_for_scene(get_tree())
			if fx:
				fx.play_wave(global_position + Vector3.UP * 0.1, CYAN, 1.0, Combat.CHARGE)


func _release_surge(radius: float) -> void:
	pivot.add_trauma(0.95)
	var fx := FX.get_for_scene(get_tree())
	if fx:
		fx.play_wave(global_position + Vector3.UP * 0.09, CYAN, radius, 0.33)
		var tint := Powers.Config.COLORS.gpu if radius >= Powers.Config.GPU_RADIUS else CYAN
		fx.play_wave(global_position + Vector3.UP * 0.15, tint, radius, 0.38)
		fx.play_wave(global_position + Vector3.UP * 0.65, CYAN, radius, 0.48)


func _perfect_dodge(_attacker: Node) -> void:
	stats.add_energy(10.0 * stats.get_energy_gain_multiplier())
	var fx := FX.get_for_scene(get_tree())
	if fx:
		fx.play_dodge_afterimage(global_position, visual.global_basis)
	# The generic cue helper clamps intensity to 1.0.
	var bus := get_node_or_null("/root/GameEvents")
	if not bus:
		bus = get_tree().get_first_node_in_group("arena_event_bus")
	if bus and not bus.is_queued_for_deletion() and bus.has_signal("sfx_requested"):
		bus.emit_signal("sfx_requested", "dodge_whoosh", global_position, 1.3)


func _regenerate(delta: float, in_combat: bool) -> void:
	if in_combat:
		_regen_delay = 4.0
		return
	var active_time := maxf(0.0, delta - _regen_delay)
	_regen_delay = maxf(0.0, _regen_delay - delta)
	if active_time > 0 and combat.hp > 0 and combat.hp < combat.max_hp:
		stats.set_hp(combat.hp + stats.get_hp_regen_rate() * active_time)
		combat.hp = stats.hp


func _damaged(hit: Hit) -> void:
	if hit.evaded:
		return
	_regen_delay = 4.0
	stats.set_hp(combat.hp)
	pivot.add_trauma(0.75 if not hit.blocked else 0.3)
	if not hit.blocked or hit.guard_broken:
		character_animator.play_hit()


func guardian_sync() -> void:
	if combat.hp <= 0.0:
		return
	var healed := minf(30.0, combat.max_hp - combat.hp)
	stats.set_hp(combat.hp + healed)
	combat.hp = stats.hp
	combat.feedback.emit(global_position + Vector3.UP * 1.7, healed, "heal")
	stats.add_energy(20.0 * stats.get_energy_gain_multiplier())


func _landed(hit: Hit) -> void:
	if not hit.evaded:
		stats.add_energy((heavy_energy if hit.heavy else light_energy) * stats.get_energy_gain_multiplier())
		pivot.add_trauma(0.85 if hit.heavy else 0.5)


func _matches(event: InputEvent, action: StringName, button: JoyButton, key: Key, mouse: MouseButton) -> bool:
	if InputMap.has_action(action):
		if event.is_action(action):
			return true
		# Imported keyboard bindings can carry a device ID that excludes
		# the active keyboard. Still respect the configured dodge key.
		if action == &"dodge" and event is InputEventKey:
			for binding in InputMap.action_get_events(action):
				if binding is InputEventKey:
					if binding.is_match(event):
						return true
					# Some keyboards send logical Space without a scan code.
					if event.keycode == KEY_SPACE and binding.physical_keycode == KEY_SPACE \
							and binding.get_modifiers_mask() == event.get_modifiers_mask():
						return true
		return false
	if event is InputEventJoypadButton:
		return event.button_index == button
	if event is InputEventKey:
		return key != KEY_NONE and event.keycode == key
	return event is InputEventMouseButton and mouse != MOUSE_BUTTON_NONE and event.button_index == mouse


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready():
		combat.hold_block(false)
		_jump_requested = false


func _special_input(event: InputEvent) -> bool:
	var primary := InputMap.has_action(&"special")
	var alternate := InputMap.has_action(&"attack_special")
	if primary or alternate:
		return (primary and event.is_action(&"special")) or (alternate and event.is_action(&"attack_special"))
	if event is InputEventKey:
		return event.keycode in [KEY_E, KEY_R]
	return event is InputEventJoypadButton and event.button_index == JOY_BUTTON_RIGHT_SHOULDER


func _air_input(event: InputEvent) -> bool:
	if InputMap.has_action("air_blast"):
		return event.is_action_pressed("air_blast")
	# R remains available for Arc Surge.
	return event is InputEventKey and event.keycode == KEY_CTRL


func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo() or movement_locked or combat.freeze_left > 0.0 or combat.hp <= 0.0 or combat.reboot_left > 0:
		return
	if _power_input(event):
		return
	if event.is_pressed() and _matches(event, &"lock_on", JOY_BUTTON_RIGHT_STICK, KEY_F, MOUSE_BUTTON_MIDDLE):
		toggle_lock()
		return
	if event.is_pressed() and is_instance_valid(locked_target):
		_track_target()
	if event is InputEventMouseButton and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event.is_pressed() and _air_input(event):
		if combat.air_blast(get_facing_direction()):
			character_animator.play_combo(1)
		get_viewport().set_input_as_handled()
		return
	if event.is_pressed() and _special_input(event):
		combat.special(stats)
	elif _matches(event, &"block", JOY_BUTTON_LEFT_SHOULDER, KEY_Q, MOUSE_BUTTON_NONE):
		combat.hold_block(event.is_pressed())
	elif event.is_pressed():
		if _matches(event, &"attack_light", JOY_BUTTON_X, KEY_NONE, MOUSE_BUTTON_LEFT):
			combat.attack(false, get_facing_direction())
		elif _matches(event, &"attack_heavy", JOY_BUTTON_Y, KEY_NONE, MOUSE_BUTTON_RIGHT):
			combat.attack(true, get_facing_direction())
		elif _matches(event, &"dodge", JOY_BUTTON_A, KEY_SPACE, MOUSE_BUTTON_NONE):
			_start_dodge()
		elif event is InputEventKey and event.keycode == KEY_J:
			_jump_requested = is_on_floor() and not combat.locked()


func _dodge_axes() -> Vector2:
	# Sample WASD directly even if a mapped action has no keyboard binding.
	var keys := Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	)
	if keys.is_zero_approx() or movement_locked:
		return get_move_input_vector()
	return -keys if controls_inverted else keys


func _start_dodge() -> void:
	if combat.locked() or combat.cooldown > 0.0:
		return
	# Keep the selected enemy, but release both facing and camera tracking for the roll.
	var tracking := _valid_target(locked_target, 22.0)
	_dodge_forward = _camera_forward() if tracking else Vector3.ZERO
	var direction := _world_direction(_dodge_axes() if tracking else get_move_input_vector())
	if tracking:
		pivot.focus = null
		if not direction.is_zero_approx():
			visual.look_at(visual.global_position + direction)
	elif direction.is_zero_approx():
		direction = get_facing_direction()
	combat.dodge(direction)


func _camera_forward() -> Vector3:
	var forward := -pivot.global_basis.z
	forward.y = 0.0
	return forward.normalized()


func _world_direction(axes: Vector2, forward := _camera_forward()) -> Vector3:
	return forward.cross(Vector3.UP) * axes.x - forward * axes.y


func _physics_process(delta: float) -> void:
	_kit.animate(delta, combat.action == Combat.Action.DODGE, combat.action == Combat.Action.SPECIAL)
	if combat.hp <= 0.0 and combat.reboot_left <= 0.0:
		_reboot()
	if combat.reboot_left > 0:
		combat.reboot_left -= delta
		if combat.reboot_left <= 0.000001:
			_recover()
		return
	if combat.freeze_left > 0.0:
		_walking = Vector2.ZERO
		_jump_requested = false
		velocity = Vector3.ZERO
		combat.tick(delta, false)
		return
	_track_target()
	var dodging := combat.action == Combat.Action.DODGE
	var axes := _dodge_axes() if dodging and not _dodge_forward.is_zero_approx() else get_move_input_vector()
	if dodging and not _dodge_forward.is_zero_approx() and not axes.is_zero_approx():
		var steering := _world_direction(axes, _dodge_forward)
		combat.steer_dodge(steering)
		visual.look_at(visual.global_position + steering)
	_poll_progress -= delta
	if _poll_progress <= 0.0:
		_poll_progress = 0.25
		if powers.available() != _unlocks:
			refresh_unlocks()
	var in_combat := get_tree().has_group("enemies") or combat.action != Combat.Action.IDLE
	powers.tick_combat(delta, in_combat)
	_regenerate(delta, in_combat)
	combat.tick(delta, not axes.is_zero_approx())
	if combat.hp <= 0.0 or combat.hurtbox.is_blocking or not get_tree().has_group("enemies"):
		_combat_quiet = 0.0
	elif _combat_quiet < 1.0:
		_combat_quiet += delta
		if _combat_quiet >= 1.0:
			ai_link.record_player_action(Combat.Action.IDLE)
	var direction := _world_direction(axes)
	var base_speed := move_speed * speed_multiplier
	var sprinting := Input.is_key_pressed(KEY_SHIFT) and not movement_locked
	var target := direction * base_speed * (sprint_multiplier if sprinting else 1.0)
	var rate := acceleration if not direction.is_zero_approx() else deceleration
	if dodging or combat.locked() or movement_locked:
		_walking = Vector2.ZERO
		direction = Vector3.ZERO
	else:
		_walking = _walking.move_toward(Vector2(target.x, target.z), rate * delta)
	velocity.x = _walking.x + combat.motion.x
	velocity.z = _walking.y + combat.motion.z
	var grounded := is_on_floor()
	if _jump_requested and grounded and not movement_locked and not combat.locked() and not combat.hurtbox.is_blocking:
		velocity.y = jump_speed
		character_animator.play_jump()
	else:
		velocity.y = 0.0 if grounded else velocity.y - gravity * delta
	_jump_requested = false
	move_and_slide()
	if dodging and combat.action != Combat.Action.DODGE:
		_dodge_forward = Vector3.ZERO
		_track_target()
	character_animator.set_locomotion(_walking.length() / maxf(base_speed, 0.001))
	if not grounded and is_on_floor():
		character_animator.land()
	if not is_instance_valid(locked_target) and not direction.is_zero_approx():
		var local_dir := global_basis.inverse() * direction
		visual.rotation.y = lerp_angle(visual.rotation.y,
				atan2(-local_dir.x, -local_dir.z), 1.0 - exp(-turn_speed * delta))


# The existing armor sockets use rig rest coordinates (+Z forward, arms along X).
# Create a tier only on first use. A save reload can hide or reveal it without duplicating sockets.
class UpgradeKit:
	const Palette := preload("res://game/characters/FactionMaterials.gd")
	var armor: Armor
	var sockets := {}
	var tiers := {}
	var jets: Array[MeshInstance3D] = []
	var reactor: Node3D
	var steel := Palette._material("96b7cf", false)
	var navy := Palette._material("112640", false)
	var cyan := Palette._material("00c7fd", true)
	var amber := Palette._material("ff8c29", true)
	var plasma := Palette._material("946aff", true)
	var mint := Palette._material("15e882", true)

	func _init(base: Armor) -> void:
		armor = base

	func sync(state: State) -> void:
		if not armor.skeleton:
			return
		for id: String in State.UPGRADES:
			for level in range(1, 4):
				var key := id + str(level)
				var unlocked := level <= state.get_upgrade_level(id)
				if unlocked and not tiers.has(key):
					tiers[key] = []
					match id:
						"chassis": _chassis(key, level)
						"weapons": _gauntlets(key, level)
						"capacitor": _capacitor(key, level)
						"thrusters": _thrusters(key, level)
				if tiers.has(key):
					for group: Node3D in tiers[key]:
						group.visible = unlocked

	func _socket(key: String, bone: String, side := 0) -> Node3D:
		var prefix := "" if side == 0 else ("Left" if side > 0 else "Right")
		var joint := prefix + bone
		if not sockets.has(joint):
			sockets[joint] = armor._mount([joint])
		var group := Node3D.new()
		group.name = key
		sockets[joint].add_child(group)
		tiers[key].append(group)
		return group

	func _chassis(key: String, level: int) -> void:
		for s: int in [-1, 1]:
			var pad := _socket(key, "Head" if level == 3 else "Chest")
			if level < 3:
				pad.position = Vector3(s*0.94,0.22,-0.38)
			match level:
				1:
					var tilt := Vector3(0, 30, -s*12)
					armor._part(pad, Vector3(s*0.31,0.36,0), Vector3(1.26,0.39,1.31), steel, "hex", tilt)
					armor._part(pad, Vector3(s*0.32,0.57,0), Vector3(0.87,0.13,0.93), navy, "hex", tilt)
					armor._part(pad, Vector3(s*0.36,0.35,-0.57), Vector3(0.56,0.09,0.1), cyan)
				2:
					for i in 2:
						var pos := Vector3(s*(0.77+i*0.14),0.23-i*0.18,0)
						armor._part(pad, pos, Vector3(0.68,0.28,1.13-i*0.12), navy if i == 0 else steel, "plate", Vector3(0,0,-s*24))
						armor._part(pad, pos + Vector3(0,0,-0.57+i*0.06), Vector3(0.49,0.085,0.07), cyan, "plate", Vector3(0,0,-s*24))
				3:
					var angle := Vector3(-26, 0, -s*32)
					armor._part(pad, Vector3(s*0.48,1.09,-0.32), Vector3(0.41,1.14,0.56), steel, "fin", angle)
					armor._part(pad, Vector3(s*0.48,1.12,-0.58), Vector3(0.17,1.08,0.11), cyan, "fin", angle)
					armor._part(pad, Vector3(s*0.38,0.64,-0.76), Vector3(0.77,0.18,0.2), navy, "plate", Vector3(0,s*14,s*14))

	func _gauntlets(key: String, level: int) -> void:
		for s: int in [-1, 1]:
			var arm := _socket(key, "LowerArm", s)
			match level:
				1:
					for i in [-1, 1]:
						armor._part(arm, Vector3(s*(0.79+i*0.24),0,0), Vector3(0.83,0.15,0.83), amber, "hex", Vector3(0,0,90))
					armor._part(arm, Vector3(s*0.79,0,0), Vector3(0.87,0.36,0.87), navy, "hex", Vector3(0,0,90))
				2:
					for lane in [-1, 1]:
						var pos := Vector3(s*0.86,lane*0.19,-0.37)
						armor._part(arm, pos, Vector3(1.22,0.19,0.27), steel)
						armor._part(arm, pos + Vector3(0,0,-0.15), Vector3(1.04,0.08,0.06), amber)
				3:
					armor._part(arm, Vector3(s*0.74,0,-0.52), Vector3(0.65,0.17,0.65), navy, "hex", Vector3(90,0,0))
					armor._part(arm, Vector3(s*0.74,0,-0.63), Vector3(0.31,0.1,0.31), amber, "hex", Vector3(90,0,0))
					armor._part(arm, Vector3(s*0.24,0,-0.62), Vector3(0.25,1.03,0.16), amber, "fin", Vector3(0,0,s*90))

	func _capacitor(key: String, level: int) -> void:
		var pack := _socket(key, "Chest")
		pack.position = Vector3(0,0.04,-1.19)
		pack.rotation_degrees.x = -90
		match level:
			1:
				armor._part(pack, Vector3.ZERO, Vector3(1.04,0.46,1.04), navy, "hex")
				armor._part(pack, Vector3(0,0.24,0), Vector3(0.89,0.1,0.89), steel, "hex")
				armor._part(pack, Vector3(0,0.33,0), Vector3(0.66,0.22,0.66), plasma, "orb")
			2:
				reactor = pack
				armor._part(pack, Vector3(0,0.31,0), Vector3(1.25,0.64,1.25), cyan, "ring")
				for i in 3:
					var angle := TAU*i/3
					armor._part(pack, Vector3(0.6*cos(angle),0.31,0.6*sin(angle)), Vector3(0.23,0.17,0.23), plasma, "hex")
			3:
				armor._part(pack, Vector3(0,0.17,0), Vector3(1.77,0.82,1.77), plasma, "ring")
				for s: int in [-1,1]:
					armor._part(pack, Vector3(s*0.82,0.12,0), Vector3(0.26,0.28,0.7), steel, "hex")
					armor._part(pack, Vector3(s*0.82,0.29,0), Vector3(0.14,0.1,0.49), cyan)

	func _thrusters(key: String, level: int) -> void:
		for s: int in [-1, 1]:
			var pod := _socket(key, "Chest") if level == 3 else _socket(key, "LowerLeg", s)
			match level:
				1:
					pod.position = Vector3(s*0.25,-0.28,-0.46)
					armor._part(pod, Vector3.ZERO, Vector3(0.61,0.66,0.61), steel, "hex")
					armor._part(pod, Vector3(0,-0.23,0), Vector3(0.66,0.2,0.66), navy, "hex")
					armor._part(pod, Vector3(0,0,-0.31), Vector3(0.27,0.34,0.07), mint)
					jets.append(armor._part(pod, Vector3(0,-0.36,0), Vector3(0.54,0.13,0.54), mint, "hex"))
				2:
					var tilt := Vector3(-34,0,-s*46)
					armor._part(pod, Vector3(s*0.64,-0.28,-0.42), Vector3(0.43,1.24,0.46), navy, "fin", tilt)
					armor._part(pod, Vector3(s*0.68,-0.24,-0.61), Vector3(0.19,1.16,0.13), mint, "fin", tilt)
				3:
					pod.position = Vector3(s*0.97,0.08,-1.08)
					pod.rotation_degrees = Vector3(-18,0,-s*30)
					armor._part(pod, Vector3(0,0.75,0), Vector3(0.48,2.26,0.43), steel, "fin")
					armor._part(pod, Vector3(0,0.76,-0.19), Vector3(0.17,2.27,0.14), mint, "fin")
					armor._part(pod, Vector3(0,-0.22,0), Vector3(0.52,0.45,0.52), navy, "hex")
					jets.append(armor._part(pod, Vector3(0,-0.48,0), Vector3(0.41,0.13,0.41), mint, "hex"))

	func animate(delta: float, dodging: bool, surging: bool) -> void:
		if reactor and reactor.visible:
			reactor.rotate_object_local(Vector3.UP, delta * (7.5 if surging else 1.15))
		for jet in jets:
			var length := move_toward(jet.scale.y, 0.53 if dodging else 0.13, delta*4.0)
			jet.position.y -= (length-jet.scale.y)*0.5
			jet.scale.y = length
