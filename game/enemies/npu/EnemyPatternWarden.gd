extends "res://game/enemies/EnemyBase.gd"

const Vault := preload("res://game/enemies/npu/NpuMarkerHelper.gd")
var adapted := "light"
var _poll_left := 0.0
var _shield: StandardMaterial3D
var _parry := 0.0


func _ready() -> void:
	super()
	Vault.finish_rig(animator.get_parent())
	var suit := Vault.Parts.Plating.new(self)
	var crimson := Vault.Parts.material(Vault.RED)
	_shield = Vault.Parts.material(Vault.VIOLET)
	var arm := suit.socket("LowerArm", -1)
	suit.fit(arm, Vector3(-0.1,-0.14,-0.31), Vector3(0.91,1.23,0.3), suit.navy, 0, "hex")
	suit.fit(arm, Vector3(-0.1,-0.14,-0.47), Vector3(0.79,1.13,0.06), _shield, 0, "hex")
	suit.fit(arm, Vector3(-0.1,-0.14,-0.51), Vector3(0.67,0.97,0.05), suit.seam, 0, "hex")
	suit.fit(arm, Vector3(-0.1,-0.14,-0.55), Vector3(0.33,0.33,0.05), crimson, 45)
	for side: int in [-1, 1]:
		var shoulder := suit.socket("UpperArm", side)
		suit.fit(shoulder, Vector3(side * 0.12,0.14,0), Vector3(0.62,0.68,0.75), suit.navy, -side * 14, "hex")
		suit.fit(shoulder, Vector3(side * 0.12,0.14,-0.38), Vector3(0.42,0.14,0.06), crimson, -side * 14)
	_adapt()


func _adapt() -> void:
	_poll_left = 1.0
	var link := Vault.get_link(self)
	if link:
		adapted = link.get_dominant_action_window(10.0).action


func _physics_process(delta: float) -> void:
	_poll_left -= delta
	_parry = maxf(0, _parry - delta)
	if _poll_left <= 0.000001 and hp > 0:
		_adapt()
	super(delta)


func _update_visuals() -> void:
	super()
	_shield.emission = Color.WHITE if _parry > 0 else Vault.VIOLET
	tag.text = "■ ADAPTED: BLOCKING %s   %d HP" % [adapted.to_upper(), ceili(hp)]


func _receive(hit: Hit) -> void:
	if hit.evaded or hp <= 0:
		return
	if not Vault.from_player(hit):
		super(hit)
		return
	# Resolve the selective guard before generic block and guard-break logic.
	if state == State.BLOCK:
		_enter(State.CHASE)
	hit.blocked = Vault.strike_type(hit) == adapted
	hit.damage *= 0.15 if hit.blocked else 1.25
	super(hit)


func _on_hit(hit: Hit, rear: bool) -> void:
	if not Vault.from_player(hit):
		super(hit, rear)
	elif hit.blocked:
		_parry = 0.24
		impulse = Vector3.ZERO
		if state != State.ATTACK:
			if is_instance_valid(hit.attacker):
				_face(hit.attacker.global_position - global_position)
			_attack(true)
	else:
		_enter(State.STAGGER, 0.68)
