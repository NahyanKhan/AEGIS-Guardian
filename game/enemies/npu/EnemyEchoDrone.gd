extends "res://game/enemies/EnemyBase.gd"

const Vault := preload("res://game/enemies/npu/NpuMarkerHelper.gd")
var link: Vault.Link
var echo := "light"
var _second := false
var _ring: MeshInstance3D
var _rig: Node3D
var _base_y := 0.0
var _clock := 0.0


func _ready() -> void:
	super()
	link = Vault.get_link(self)
	_rig = animator.get_parent()
	_base_y = _rig.position.y + 0.16
	Vault.finish_rig(_rig)
	var suit := Vault.Parts.Plating.new(self)
	var red := Vault.Parts.material(Vault.RED)
	var violet := Vault.Parts.material(Vault.VIOLET)
	var chest := suit.socket("Chest")
	for side: int in [-1, 1]:
		var fin := Vector3(side * 0.37, 0.15, 0.12)
		suit.fit(chest, fin, Vector3(0.23,0.52,0.24), suit.navy, -side * 33, "blade")
		suit.fit(chest, fin + Vector3.FORWARD * 0.125, Vector3(0.1,0.41,0.045), violet, -side * 33, "blade")
	suit.fit(chest, Vector3(0,0,-0.23), Vector3(0.25,0.25,0.13), red, 45)
	_ring = Vault.Parts.ring(self, 2.8, Vault.RED)
	_ring.hide()
	tag.position.y += 0.26
	_read_move()


func neural_intent() -> String:
	return Vault.MOVES[echo]


func _read_move() -> void:
	if not is_instance_valid(link):
		link = Vault.get_link(self)
	if link:
		echo = link.get_last_player_action()
		link.announce_intent(eid, neural_intent())


func _pursue(dist: float, toward: Vector3) -> void:
	_face(toward)
	if cooldown <= 0:
		_read_move()
		if echo in ["block", "dodge"] and dist < 6:
			if counter_streak < 3:
				counter_streak += 1
				_enter(State.BLOCK if echo == "block" else State.DODGE, 0.78 if echo == "block" else 0.26)
				cooldown = 1.3
				return
			echo = "light"
		if dist <= (2.8 if echo == "special" else reach):
			counter_streak = 0
			_second = false
			_attack(echo in ["heavy","special"])
			return
	if dist > reach * 0.85:
		heading = _path(player.global_position) * speed


func _attack(power: bool) -> void:
	super(power)
	var shape: Shape3D
	var center := Vector3(0,0.85,-1)
	if power:
		var circle := CylinderShape3D.new()
		circle.radius = 2.8 if echo == "special" else 2.0
		circle.height = 1.8
		shape = circle
		center.z = 0
		strike_delay = 0.58
	else:
		var slash := BoxShape3D.new()
		slash.size = Vector3(1.6,1.6,2.2)
		shape = slash
	$Hitbox/Shape.set_deferred("shape", shape)
	$Hitbox/Shape.set_deferred("position", center)
	if link:
		link.announce_intent(eid, neural_intent())


func _advance_attack() -> void:
	if not striking and elapsed >= strike_delay and echo == "special":
		var fx := FX.get_for_scene(get_tree())
		if fx:
			fx.play_wave(global_position, Vault.VIOLET, 2.8, 0.3)
	super()


func _finish_attack() -> void:
	super()
	if echo == "light" and not _second:
		_second = true
		_attack(false)


func _update_visuals() -> void:
	super()
	_ring.visible = state == State.ATTACK and heavy and not striking
	if _ring.visible:
		_ring.scale = Vector3.ONE * (1.0 if echo == "special" else 2.0 / 2.8)
	tag.text = "» ECHO: %s   %d HP" % ["SURGE" if echo == "special" else echo.to_upper(), ceili(hp)]


func _physics_process(delta: float) -> void:
	if hp <= 0:
		return
	_clock += delta
	_rig.position.y = _base_y + sin(_clock * 4.0) * 0.07
	super(delta)


func _reboot() -> void:
	_ring.hide()
	super()
