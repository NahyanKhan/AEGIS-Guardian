extends "res://game/enemies/EnemyBase.gd"

var _circle := 0.0


func _decide(dist: float, toward: Vector3, delta: float) -> void:
	if dist < 2.5 and _circle < 0.28:
		_circle += delta
		_face(toward)
		heading = toward.cross(Vector3.UP) * (3.0 if eid % 2 else -3.0)
	else:
		_pursue(dist, toward)


func _advance_attack() -> void:
	super()
	if state == State.ATTACK and striking:
		heading = -global_basis.z * 5.0


func _finish_attack() -> void:
	super()
	_circle = 0.0
	cooldown = 0.48


func _on_hit(_hit: Hit, _rear: bool) -> void:
	_enter(State.STAGGER, 0.32)
