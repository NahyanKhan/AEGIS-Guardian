extends "res://game/enemies/EnemyBase.gd"

const Link := preload("res://game/enemies/final/FinalMarkerHelper.gd")
var cable: Link
var weakness := "gpu"
const RADIUS := 4.5
const TURN_RATE := 1.2
var _step := 0.0
var _blast: MeshInstance3D


func _ready() -> void:
	super()
	if enemy_def:
		weakness = enemy_def.weak_to_mode
	cable = Link.new()
	cable.attach(self, 2, Color("141816"), Color("2ecc40"))
	var area := CylinderShape3D.new()
	area.radius = RADIUS
	area.height = 1.8
	$Hitbox/Shape.shape = area
	$Hitbox/Shape.position = Vector3.UP * 0.9
	_blast = Link.Parts.ring(self, RADIUS, Color("2ecc40"))
	_update_visuals()


func _physics_process(delta: float) -> void:
	_step = delta
	super(delta)


func _face(offset: Vector3) -> void:
	if offset.length_squared() > 0.0001:
		rotation.y = rotate_toward(rotation.y, atan2(-offset.x, -offset.z), TURN_RATE * _step)


func _attack(_power: bool) -> void:
	super(true)


func _advance_attack() -> void:
	if not striking and elapsed >= strike_delay:
		var fx := FX.get_for_scene(get_tree())
		if fx:
			fx.play_wave(global_position, Color("2ecc40"), RADIUS, 0.38)
	super()


func _update_visuals() -> void:
	super()
	tag.text = "VENOM RENDER  %d HP\n%s [⚡ CABLED]" % [ceili(hp), Link.BADGES[weakness]]
	_blast.visible = state == State.ATTACK and not striking
	if _blast.visible:
		_blast.scale = Vector3.ONE * clampf(elapsed / strike_delay, 0.05, 1.0)
		_glow(Color("2ecc40"), 0.45 + 0.22 * sin(elapsed * 28.0))


func _receive(hit: Hit) -> void:
	if not hit.evaded and state != State.REBOOTING:
		hit.damage *= cable.damage_factor(weakness)
		super(hit)


func _on_hit(hit: Hit, rear: bool) -> void:
	if hp < max_hp * 0.3 or (hp < max_hp * 0.5 and rear and (hit.heavy or hit.guard_break)):
		_reboot()
		return
	if hit.heavy or hit.guard_broken:
		super(hit, rear)


func _reboot() -> void:
	hp = 0.0
	_blast.hide()
	cable.sever_cable("VENOM RENDER")
	super()
	tag.text = "[✓ CABLE CUT] REBOOTING FREE"
