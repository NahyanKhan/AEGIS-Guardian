extends "res://game/enemies/EnemyBase.gd"

const Dust := preload("res://game/enemies/dust/DustMarkerHelper.gd")
const Parts := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
var _hop := 0.0
var _rest_y: float


func _ready() -> void:
	super()
	hitbox.contact.connect(_puff)
	_rest_y = animator.get_parent().position.y
	var suit := Parts.Plating.new(self)
	var chest := suit.socket("Chest")
	var head := suit.socket("Head")
	var straw := Dust.finish(Dust.SAND)
	var fluff := Dust.finish(Color("938577"))
	for i in 9:
		var a := i * TAU / 9.0
		Dust.tuft(chest, Vector3(cos(a)*0.31, sin(a)*0.29, 0.12), Vector3(0.48,0.5,0.57), straw if i%3 == 0 else fluff, a)
	for s: int in [-1, 1]:
		Dust.tuft(head, Vector3(s*0.17,0.35,0), Vector3(0.17,0.61,0.18), straw, -s*0.38)
		Dust.tuft(head, Vector3(s*0.18,0.37,-0.08), Vector3(0.06,0.39,0.06), fluff, -s*0.38)
	tag.position.y += 0.35
	tag.pixel_size = 0.005


func _pursue(dist: float, toward: Vector3) -> void:
	super(dist, toward)
	if state == State.CHASE and dist > reach:
		heading = (heading + toward.cross(Vector3.UP) * sin(_hop + eid) * 3.7).limit_length(speed)


func _physics_process(delta: float) -> void:
	if state == State.REBOOTING:
		return
	_hop += delta * 8.0
	super(delta)
	animator.get_parent().position.y = _rest_y + (absf(sin(_hop)) * 0.22 if state == State.CHASE else 0.0)


func _puff(hit: Hit) -> void:
	if hit.evaded or hit.damage <= 0 or hitbox._hit_targets.is_empty():
		return
	if not hitbox._hit_targets.back().get_parent().is_in_group("player"):
		return
	var hud := Dust.hud(get_tree())
	if hud:
		hud.toast("DUST CLOUD — AIR BLAST (%s) TO CLEAR!" % Dust.input_label(), 1.2)


func on_air_blast(_origin: Vector3, dir: Vector3, force: float) -> void:
	if state == State.REBOOTING:
		return
	var hit := Hit.new()
	hit.damage = 30.0 * force
	hit.guard_break = true
	hit.direction = dir
	hit.knockback = 11.0
	hurtbox.receive(hit)
	var rig := animator.get_parent() as Node3D
	var tumble := create_tween().set_parallel()
	tumble.tween_property(rig, "position", rig.position + global_basis.inverse() * dir * 1.5 + Vector3.UP * 0.5, 0.32)
	tumble.tween_property(rig, "rotation:x", PI, 0.32)
	tumble.tween_property(rig, "scale", rig.scale * 0.01, 0.25).set_delay(0.15)
	var fx := FX.get_for_scene(get_tree())
	if fx:
		fx.play_wave(global_position, Dust.SAND, 1.45, 0.3)
