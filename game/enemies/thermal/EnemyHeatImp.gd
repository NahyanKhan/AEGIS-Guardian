extends "res://game/enemies/EnemyBase.gd"

const Thermal := preload("res://game/enemies/thermal/ThermalMarkerHelper.gd")
const CAP := 6
const INTERVAL := 0.45
const LIFE := 2.8
const RANGE := 1.05
var patches: Array[MeshInstance3D] = []
var _ages := PackedFloat32Array()
var _next := 0
var _clock := 0.0


func _ready() -> void:
	super()
	Thermal.forge(self)
	_ages.resize(CAP)
	var disc := CylinderMesh.new()
	disc.radial_segments = 12
	disc.rings = 0
	disc.top_radius = RANGE
	disc.bottom_radius = RANGE
	disc.height = 0.018
	var crust := Thermal.Parts.material(Color("9e2808"))
	var fire := Thermal.Parts.material(Thermal.GOLD)
	for i in CAP:
		var patch := MeshInstance3D.new()
		patch.mesh = disc
		patch.material_override = crust
		patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(patch)
		patch.top_level = true
		patch.hide()
		Thermal.Parts.ring(patch, RANGE, Thermal.HOT)
		for n in 3:
			var shard := Thermal.Parts.plate(patch, Vector3((n-1)*0.32,0.025,0), Vector3(0.11,0.02,0.68-absf(n-1)*0.28), fire)
			shard.rotation.y = 0.38
		patches.append(patch)


func _physics_process(delta: float) -> void:
	if state == State.REBOOTING:
		return
	var previous := global_position
	super(delta)
	if not is_instance_valid(player):
		return
	var moved := global_position - previous
	moved.y = 0
	if moved.length_squared() > 0.000001 and is_on_floor():
		_clock += delta
		if _clock >= INTERVAL:
			_clock -= INTERVAL
			_drop(previous)
	for i in CAP:
		if _ages[i] <= 0.0:
			continue
		_ages[i] -= delta
		var patch := patches[i]
		if _ages[i] <= 0.0:
			patch.hide()
			continue
		patch.transparency = clampf(1.0 - _ages[i]*2.5, 0.0, 1.0)
		if patch.global_position.distance_squared_to(player.global_position) <= RANGE*RANGE:
			Thermal.burn(player, self)


func _drop(at: Vector3) -> void:
	var patch := patches[_next]
	patch.global_position = at + Vector3.UP * 0.022
	patch.rotation.y = rotation.y
	patch.show()
	_ages[_next] = LIFE
	_next = (_next + 1) % CAP


func _reboot() -> void:
	for patch in patches:
		patch.hide()
		patch.queue_free()
	patches.clear()
	super()
