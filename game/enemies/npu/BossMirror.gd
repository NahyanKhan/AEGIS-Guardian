extends "res://game/enemies/BossBase.gd"

const Vault := preload("res://game/enemies/npu/NpuMarkerHelper.gd")
const Avatar := preload("res://game/characters/CharacterAnimator.gd")
const PHASES := ["", "MIRRORING HABITS", "COUNTERING HABITS", "PATTERN BREAK ONLY"]
@onready var markers := Vault.new()
var link: Vault.Link
var dominant := "light"
var sequence: Array[String] = []
var exposed_left := 0.0
var _cursor := 0
var _history: Array[String] = []
var _next := "rush"
var _used_dodge := -1
var _exposure := 5.0


# EnemyBase expects a native mech driver. Forward its calls to the existing
# humanoid animator, without installing a second animation tree on Robot.
class Driver extends Mech:
	var avatar: Avatar
	func _ready() -> void:
		avatar = get_node("../CharacterAnimator")
	func set_locomotion(ratio: float) -> void: avatar.set_locomotion(ratio)
	func play_combo(step: int) -> void: avatar.play_combo(step)
	func play_heavy() -> void: avatar.play_heavy()
	func play_dodge() -> void: avatar.play_dodge()
	func set_blocking(active: bool) -> void: avatar.set_blocking(active)
	func play_hit() -> void: avatar.play_hit()
	func play_reboot() -> void: avatar.play_reboot()


func _ready() -> void:
	# CharacterVisual already includes the matching player armor and rig.
	armor.free()
	var visual := model.instantiate() as Node3D
	armor = visual.get_node("Armor")
	armor.back_stamps_enabled = false
	visual.scale = Vector3.ONE * size_factor
	add_child(visual)
	animator = Driver.new()
	visual.add_child(animator)
	Vault.finish_rig(visual)
	_mesh = visual.find_children("*", "MeshInstance3D", true, false)[0]
	hp = max_hp
	hurtbox.hit_received.connect(_receive)
	boss_phase_changed.connect(_phase_cue)
	boss_phase_changed.connect(_transitioning)
	var shape := CapsuleShape3D.new()
	shape.height = 1.8 * size_factor
	shape.radius = 0.43 * size_factor
	for part: CollisionShape3D in [$Body, $Hurtbox/Shape]:
		part.shape = shape
		part.position.y = shape.height / 2
	tag.position.y = shape.height + 0.5
	_pulse.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_pulse.emission_enabled = true
	_pulse.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_circle.height = 1.8
	_sweep.size = Vector3(2.6,1.8,2.4)
	_ring.free()
	_ring = Vault.Parts.ring(self, 1.0, Vault.RED)
	_ring.hide()
	_beam.mesh = BoxMesh.new()
	_beam.material_override = Vault.Parts.material(Vault.VIOLET)
	add_child(_beam)
	_beam.hide()
	if enemy_def:
		_exposure = enemy_def.extra_params.exposure
	add_child(markers)
	boss_hp_changed.emit(enemy_type, hp, max_hp)
	if not has_meta("lineup"):
		_request()


func _request() -> void:
	link = Vault.get_link(self)
	if not link:
		_cursor = 0
		sequence.assign([dominant])
		return
	if not link.profile_received.is_connected(_learn):
		link.profile_received.connect(_learn)
	var fallback := link.request_profile(5)
	if link.is_service_online:
		_learn(fallback, false)


func _transitioning(_id: String, _phase: int) -> void:
	_request()


func _learn(profile: Dictionary, announce := true) -> void:
	if hp <= 0 or is_queued_for_deletion():
		return
	sequence.clear()
	_cursor = 0
	var rows: Array = profile.get("sequences", [])
	if not rows.is_empty():
		var moves: Variant = rows[0]
		if moves is Dictionary:
			moves = moves.get("actions", moves.get("sequence", moves.get("seq", [])))
		if moves is Array:
			for move in moves.slice(0, 3):
				if (move is int or move is float) and move >= 1 and move <= 5:
					move = link.ACTIONS[int(move)]
				if move is String and move in Vault.MOVES:
					sequence.append(move)
	var window := link.get_dominant_action_window()
	dominant = window.action
	if not sequence.is_empty() and (profile.source == "live" or not window.count):
		dominant = sequence[0]
	var habit := dominant.to_upper()
	var habits: Array = profile.get("habits", [])
	if not habits.is_empty():
		var first: Variant = habits[0]
		if first is String:
			habit = first.left(42).to_upper()
		elif first is Dictionary:
			habit = str(first.get("description", first.get("name", first.get("action", dominant)))).left(42).to_upper()
		if profile.source == "live":
			for action: String in Vault.MOVES:
				if habit.contains(action.to_upper()):
					dominant = action
					break
	if sequence.is_empty():
		sequence.append(dominant)
	_plan()
	if announce and phase == 1:
		markers.toast("THE MIRROR LEARNED YOUR HABIT: " + habit)


func neural_intent() -> String:
	return _next


func _plan() -> void:
	if phase == 1:
		_next = Vault.MOVES[sequence[_cursor]]
	elif phase == 2:
		_next = "guard_break" if dominant == "block" else "heavy_punish"
	else:
		_next = "rush" if exposed_left > 0 else "guard_break"
	if is_instance_valid(link):
		link.announce_intent(eid, _next)


func _physics_process(delta: float) -> void:
	if hp <= 0:
		return
	if not is_instance_valid(link) and Vault.get_link(self):
		_request()
	if exposed_left > 0:
		exposed_left = maxf(0, exposed_left - delta)
		if exposed_left <= 0.000001:
			exposed_left = 0
			_plan()
	super(delta)


func _pursue(dist: float, toward: Vector3) -> void:
	_face(toward)
	if dist > reach:
		heading = _path(player.global_position) * speed
	elif cooldown <= 0:
		if phase == 1 and _next in ["block", "dodge_back"] and counter_streak < 3:
			counter_streak += 1
			_enter(State.BLOCK if _next == "block" else State.DODGE, 0.65 if _next == "block" else 0.28)
			cooldown = 0.85
			_advance_sequence()
		else:
			counter_streak = 0
			_attack(_next in ["heavy_punish", "guard_break"])


func _attack(power: bool) -> void:
	var area := 3.0 if phase == 1 and _next == "guard_break" else 0.0
	var amount := enemy_def.heavy_damage if power and enemy_def else damage
	_windup(_next.to_upper(), amount, 0.5 if power else windup, power, area)


func _advance_sequence() -> void:
	if phase == 1:
		_cursor = (_cursor + 1) % sequence.size()
	_plan()


func _finish_attack() -> void:
	super()
	_advance_sequence()


func _receive(hit: Hit) -> void:
	if hit.evaded or transition > 0 or hp <= 0:
		return
	if Vault.from_player(hit):
		var move := Vault.strike_type(hit)
		if phase == 2 and move == dominant:
			hit.blocked = true
			hit.damage *= 0.15
		elif phase == 3:
			var perfect := false
			if is_instance_valid(hit.attacker):
				var combat := hit.attacker.get_node_or_null("CombatComponent") as Combat
				if combat and combat.last_perfect_dodge_ms > _used_dodge and Time.get_ticks_msec() - combat.last_perfect_dodge_ms <= 1800:
					_used_dodge = combat.last_perfect_dodge_ms
					perfect = true
			var previous := _history
			if is_instance_valid(hit.attacker) and is_instance_valid(link):
				var recorded := link.moves_before_contact(move)
				if not recorded.is_empty():
					previous = recorded
			if exposed_left <= 0 and (perfect or (move != dominant and move not in previous)):
				exposed_left = _exposure
				_plan()
				markers.toast("PATTERN BROKEN — MIRROR EXPOSED!")
			hit.damage *= 2.0 if exposed_left > 0 else 0.2
		_history.append(move)
		if _history.size() > 2:
			_history.pop_front()
	super(hit)


func _on_hit(hit: Hit, rear: bool) -> void:
	if phase == 2 and hit.blocked:
		impulse = Vector3.ZERO
		if state != State.ATTACK:
			_attack(true)
	elif phase != 3 or exposed_left > 0:
		super(hit, rear)


func _update_visuals() -> void:
	super()
	var status: String = PHASES[phase]
	if exposed_left > 0:
		status = "◇ EXPOSED  2x  %.1fs" % exposed_left
	elif phase == 3:
		_glow(Vault.VIOLET, 0.3)
	tag.text = "◆ %s   /   %s   %d HP" % [status, dominant.to_upper(), ceili(hp)]
