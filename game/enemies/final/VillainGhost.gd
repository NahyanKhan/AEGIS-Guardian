extends "res://game/enemies/EnemyBase.gd"

const Link := preload("res://game/enemies/final/FinalMarkerHelper.gd")
const Combat := preload("res://game/combat/CombatComponent.gd")
const ICE := Color("7df9ff")
const SILVER := Color("a8b5c4")
const RANGE := 6.0
enum Move { STRIKE, BLINK, PULSE }

var cable: Link
var exposed_left := 0.0
var _move := Move.STRIKE
var _blink_wait := 1.6
var _pulse_wait := 3.2
var _destination: Vector3
var _arrival: MeshInstance3D
var _pulse_ring: MeshInstance3D
var _edge: MeshInstance3D


func _ready() -> void:
	super()
	cable = Link.new()
	cable.attach(self, 3, Color("f4f7fa"), ICE)
	$Body.shape.radius = 0.54
	_arrival = Link.Parts.ring(self, 0.92, SILVER)
	_arrival.top_level = true
	_edge = Link.Parts.ring(self, RANGE, SILVER)
	_pulse_ring = Link.Parts.ring(self, RANGE, ICE)
	tag.pixel_size = 0.0058
	_update_visuals()


func _physics_process(delta: float) -> void:
	if state == State.REBOOTING:
		return
	exposed_left = maxf(0.0,exposed_left-delta)
	_blink_wait -= delta
	_pulse_wait -= delta
	super(delta)


func _pursue(dist: float, toward: Vector3) -> void:
	if cooldown <= 0 and exposed_left <= 0 and intent == "" and Link.sees(self,player.global_position):
		if _pulse_wait <= 0 and dist <= RANGE-0.5:
			_prepare(Move.PULSE)
			return
		if _blink_wait <= 0 and dist < 12.0 and _find_flank():
			_prepare(Move.BLINK)
			return
	super(dist,toward)


# Commit to the indicated position. Recheck it at arrival in case a unit
# stepped into the ring or a door closed during the warning.
func _clear_landing(at: Vector3) -> bool:
	var check := PhysicsShapeQueryParameters3D.new()
	check.shape = $Body.shape
	check.transform = Transform3D(Basis.IDENTITY, at + $Body.position + Vector3.UP*0.04)
	check.collision_mask = 7
	check.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(check,1).is_empty() and Link.sees(self,at)


func _find_flank() -> bool:
	var forward := -player.global_basis.z
	if player.has_method("get_facing_direction"):
		forward = player.get_facing_direction()
	for side: float in [0.0, PI/2, -PI/2]:
		var at := player.global_position - forward.rotated(Vector3.UP,side)*1.8
		var ray := PhysicsRayQueryParameters3D.create(at+Vector3.UP,at+Vector3.DOWN*2,1)
		var floor_hit := get_world_3d().direct_space_state.intersect_ray(ray)
		if floor_hit and floor_hit.normal.y > 0.8 and _clear_landing(floor_hit.position):
			_destination = floor_hit.position
			return true
	return false


func _prepare(move: Move) -> void:
	_enter(State.ATTACK)
	_move = move
	strike_delay = 0.45 if move == Move.BLINK else 0.65
	if move == Move.BLINK:
		_blink_wait = 5.0
		_arrival.global_position = _destination + Vector3.UP*0.06
	else:
		_pulse_wait = 14.0


func _enter(next: State, duration := 0.0) -> void:
	super(next,duration)
	_move = Move.STRIKE


func _advance_attack() -> void:
	if _move == Move.STRIKE:
		super()
		return
	if elapsed + 0.000001 < strike_delay:
		return
	if _move == Move.BLINK:
		if _clear_landing(_destination):
			var fx := FX.get_for_scene(get_tree())
			if fx:
				fx.play_dodge_afterimage(global_position,global_basis)
			global_position = _destination
			_face(player.global_position-global_position)
	else:
		_disrupt()
	_finish_attack()
	cooldown = 0.28


func _disrupt() -> void:
	var fx := FX.get_for_scene(get_tree())
	if fx:
		fx.play_wave(global_position,ICE,RANGE,0.32)
	if not is_instance_valid(player) or global_position.distance_to(player.global_position) > RANGE or not Link.sees(self,player.global_position):
		return
	var combat := player.get_node_or_null("CombatComponent") as Combat
	if not combat or combat.hp <= 0:
		return
	if combat.hurtbox.is_invincible:
		if combat.action == Combat.Action.DODGE:
			# Route the evasion through the existing Neural Sense timing check.
			var contact := Hit.new()
			contact.attacker = self
			combat.hurtbox.receive(contact)
			exposed_left = 3.5
			Link.notify(get_tree(),"DISRUPT DODGED — GHOST LINK EXPOSED!")
		return
	var modes := Link.powers(get_tree())
	if modes and not modes.overdrive_active:
		modes.disable_modes(10.0)
		Link.notify(get_tree(),"GHOST LINK DISRUPTED POWER MODES (10s)!")


func _receive(hit: Hit) -> void:
	if state == State.REBOOTING or hit.evaded:
		return
	var factor := cable.damage_factor(enemy_def.weak_to_mode if enemy_def else "npu")
	hit.damage *= maxf(1.5,factor) if exposed_left > 0.0 else factor
	super(hit)


func _on_hit(hit: Hit, rear: bool) -> void:
	if hp < max_hp*0.3 or (hp < max_hp*0.5 and rear and (hit.heavy or hit.guard_break)):
		_reboot()
	elif hit.heavy or hit.guard_broken:
		super(hit,rear)


func _update_visuals() -> void:
	super()
	_arrival.visible = _move == Move.BLINK
	_edge.visible = _move == Move.PULSE
	_pulse_ring.visible = _edge.visible
	tag.modulate = ICE
	tag.text = "GHOST LINK   %d HP\n[▲ NPU WEAK]" % ceili(hp)
	if _edge.visible:
		_pulse_ring.scale = Vector3.ONE * clampf(elapsed/strike_delay,0.02,1.0)
		_glow(ICE,0.42+0.27*sin(elapsed*32))
		tag.text = "[⚡ DISRUPT PULSE — DODGE!]"
	elif _arrival.visible:
		_glow(SILVER,0.58)
		tag.text = "◇ PHASE BLINK"
	elif exposed_left > 0.0:
		tag.text = "◇ EXPOSED   %.1fs   [▲ NPU WEAK]" % exposed_left
	elif _pulse_wait < 1.2:
		tag.text += "  [⚡ MODE DISRUPT]"


func _reboot() -> void:
	hp = 0.0
	for ring in [_edge,_pulse_ring,_arrival]:
		ring.hide()
	cable.sever_cable("GHOST LINK")
	super()
	tag.text = "[CABLE SEVERED] REBOOTING FREE"


func _exit_tree() -> void:
	if is_instance_valid(_mesh):
		_mesh.material_overlay = null
