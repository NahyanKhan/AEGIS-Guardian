extends "res://game/enemies/EnemyBase.gd"

var _second := false
var _side := 1.0


func _decide(dist: float, toward: Vector3, _delta: float) -> void:
	if cooldown > 0.0 and dist < 3.5:
		_face(toward)
		heading = toward.cross(Vector3.UP) * speed * _side * 0.65
	else:
		_pursue(dist, toward)


func _attack(power: bool) -> void:
	_second = false
	super(power)


func _finish_attack() -> void:
	if not _second and not heavy:
		_second = true
		_face(player.global_position - global_position)
		_attack_followup()
		return
	super()
	_side *= -1.0
	if pending == "" and randf() < adaptivity:
		apply_ai_intent("block" if _side < 0.0 else "dodge_back")


func _attack_followup() -> void:
	_enter(State.ATTACK)
	strike_damage = 10.0
	striking = false


func _on_hit(hit: Hit, rear: bool) -> void:
	if hit.heavy or hit.guard_broken:
		_enter(State.STAGGER, 1.0)
	elif cooldown > 0.0 and not hit.blocked:
		_enter(State.STAGGER, 0.55)
	else:
		super(hit, rear)
