extends CharacterBody3D

const Animator := preload("res://game/characters/CharacterAnimator.gd")
const Armor := preload("res://game/characters/ArmorAttachments.gd")
const CYAN := Color("00c7fd")
const Combat := preload("res://game/combat/CombatComponent.gd")
const Hit := preload("res://game/combat/HitData.gd")
const State := preload("res://game/autoload/PlayerState.gd")
const Link := preload("res://game/autoload/AILink.gd")
const Rig := preload("res://game/player/CameraRig.gd")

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
	combat.damaged.connect(_damaged)
	combat.landed.connect(_landed)
	combat.defeated.connect(character_animator.play_reboot)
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
		Combat.Action.DODGE: character_animator.play_dodge()
		Combat.Action.SPECIAL:
			character_animator.play_heavy()
			$VisualRoot/Armor.flare(Combat.SURGE_IFRAMES)
			Armor.wave(self, global_position + Vector3.UP * 0.1, CYAN, 1.0, Combat.CHARGE)


func _release_surge(radius: float) -> void:
	pivot.add_trauma(0.95)
	Armor.wave(self, global_position + Vector3.UP * 0.09, CYAN, radius, 0.33, true)
	Armor.wave(self, global_position + Vector3.UP * 0.15, CYAN, radius, 0.38)
	Armor.wave(self, global_position + Vector3.UP * 0.65, CYAN, radius, 0.48)


func _damaged(hit: Hit) -> void:
	if hit.evaded:
		return
	stats.set_hp(combat.hp)
	pivot.add_trauma(0.75 if not hit.blocked else 0.3)
	if not hit.blocked or hit.guard_broken:
		character_animator.play_hit()


func guardian_sync() -> void:
	if combat.hp <= 0.0:
		return
	stats.set_hp(combat.hp + 30.0)
	combat.hp = stats.hp
	stats.add_energy(20.0)


func _landed(hit: Hit) -> void:
	if not hit.evaded:
		stats.add_energy(heavy_energy if hit.heavy else light_energy)
		pivot.add_trauma(0.85 if hit.heavy else 0.5)


func _matches(event: InputEvent, action: StringName, button: JoyButton, key: Key, mouse: MouseButton) -> bool:
	if InputMap.has_action(action):
		return event.is_action(action)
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


func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo() or movement_locked or combat.hp <= 0.0:
		return
	if event is InputEventMouseButton and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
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
			var direction := _world_direction(get_move_input_vector())
			combat.dodge(get_facing_direction() if direction.is_zero_approx() else direction)
		elif event is InputEventKey and event.keycode == KEY_J:
			_jump_requested = is_on_floor() and not combat.locked()


func _world_direction(axes: Vector2) -> Vector3:
	var forward := -pivot.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	return forward.cross(Vector3.UP) * axes.x - forward * axes.y


func _physics_process(delta: float) -> void:
	var axes := get_move_input_vector()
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
	if combat.locked() or movement_locked:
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
	character_animator.set_locomotion(_walking.length() / maxf(base_speed, 0.001))
	if not grounded and is_on_floor():
		character_animator.land()
	if not direction.is_zero_approx():
		var local_dir := global_basis.inverse() * direction
		visual.rotation.y = lerp_angle(visual.rotation.y,
				atan2(-local_dir.x, -local_dir.z), 1.0 - exp(-turn_speed * delta))
