extends "res://game/enemies/EnemyBase.gd"

const Dust := preload("res://game/enemies/dust/DustMarkerHelper.gd")
const Parts := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
var lint_armored := true
var exposed_left := 0.0
var _dust := Dust.new()
var _shell: Array[Node3D] = []
var _scan := 0.0


func _ready() -> void:
	super()
	add_child(_dust)
	tag.pixel_size = 0.0056
	tag.position.y += 0.2
	var suit := Parts.Plating.new(self)
	var lint := Dust.finish(Color("a18662"))
	var fibre := Dust.finish(Color("69635c"))
	var seam := Dust.finish(Dust.GOLD, true)
	for s: int in [-1, 1]:
		var socket := suit.socket("UpperArm", s)
		var pad := Node3D.new()
		socket.add_child(pad)
		_shell.append(pad)
		for i in 5:
			var at := Vector3(s*(0.36 + 0.04*sin(i)), 0.37 - i*0.14, 0)
			Dust.tuft(pad, at, Vector3(1.0,0.36,0.98), lint if i%2 else fibre, -s*0.23)
		suit.fit(pad, Vector3(s*0.41,0,-0.48), Vector3(0.12,0.51,0.06), seam, -s*14)
	var mantle := Node3D.new()
	suit.socket("Chest").add_child(mantle)
	_shell.append(mantle)
	for i in 4:
		Dust.tuft(mantle, Vector3(0,0.23-i*0.14,-0.25), Vector3(1.14-i*0.07,0.28,0.63), lint if i%2 else fibre)
	_update_visuals()


func _attack(_power: bool) -> void:
	super(true)


func _receive(hit: Hit) -> void:
	hit.damage *= 0.45 if lint_armored else 1.5
	super(hit)


func _armor(active: bool) -> void:
	lint_armored = active
	for node in _shell:
		node.visible = active
	_update_visuals()


func on_air_blast(_origin: Vector3, _dir: Vector3, _force: float) -> void:
	exposed_left = 6.0
	_armor(false)
	var fx := FX.get_for_scene(get_tree())
	if fx:
		fx.play_guard_break(global_position + Vector3.UP)


func _physics_process(delta: float) -> void:
	super(delta)
	if lint_armored or state == State.REBOOTING:
		return
	exposed_left = maxf(0.0, exposed_left - delta)
	_scan -= delta
	if exposed_left > 0.00001 or _scan > 0 or state in [State.STAGGER, State.ATTACK]:
		return
	_scan = 0.2
	var pile := _dust.get_nearest_active_pile(global_position)
	if pile and global_position.distance_to(pile.global_position) <= 2.5:
		_dust.clear_pile(pile, false)
		_armor(true)


func _update_visuals() -> void:
	super()
	tag.modulate = Dust.GOLD if lint_armored else Dust.CYAN
	var badge := "[■ LINT ARMOUR — AIR BLAST]" if lint_armored else "[◇ EXPOSED — STRIKE!]"
	tag.text = "LINT GOLEM   %d HP\n%s" % [ceili(hp), badge]
