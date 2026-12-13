extends "res://game/enemies/BossBase.gd"

var _slam_next := false
const RIFT := "Seismic Rift Barrage"
var _wave_index := 0


func _signature(_dist: float) -> void:
	_wave_index = 0
	_windup(RIFT, 26.0, 0.70, true, 0.0, 10.0)
	_lane(11.0, 0.48)
	armor.flare(strike_delay)


func _advance_attack() -> void:
	if move_name != RIFT:
		super()
		return
	if _wave_index < 3 and elapsed + 0.000001 >= strike_delay + 0.21 * _wave_index:
		if _wave_index == 0:
			striking = true
			animator.play_heavy()
		_erupt(2.2 + 3.25 * _wave_index)
		_wave_index += 1
	if elapsed >= strike_delay + 0.62:
		_finish_attack()


func _erupt(distance: float) -> void:
	var point := global_position - global_basis.z * distance
	var zone := CylinderShape3D.new()
	zone.radius = 1.68
	zone.height = 1.6
	var area := _special_area(zone, Vector3(0,0.8,-distance))
	area.open(true, strike_damage, 13.0)
	var life := area.create_tween()
	life.tween_interval(0.12)
	life.tween_callback(area.close)
	life.tween_callback(area.queue_free)
	Armor.wave(self, point + Vector3.UP*0.09, accent, zone.radius, 0.34)
	for i in 5:
		var spike := MeshInstance3D.new()
		spike.mesh = PrismMesh.new()
		spike.material_override = _ring.material_override
		spike.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		spike.top_level = true
		add_child(spike)
		spike.global_position = point + Vector3.RIGHT.rotated(Vector3.UP, i*TAU/5)*0.84
		spike.rotation.z = (i-2)*0.22
		spike.scale = Vector3(0.2,0.05,0.22)
		var rise := spike.create_tween()
		rise.tween_property(spike, "scale:y", 1.9, 0.08)
		rise.tween_property(spike, "scale:y", 0.01, 0.22)
		rise.tween_callback(spike.queue_free)


func _attack(_power: bool) -> void:
	if _slam_next:
		_windup("Seismic Slam", 30.0, 0.75, true, 4.5)
	else:
		_windup("Heavy Sweep", damage, windup, true)
	_slam_next = not _slam_next


func _phase_ready() -> void:
	_slam_next = true


func _finish_attack() -> void:
	if phase == 2 and move_name == "Seismic Slam":
		_windup("Double Slam", 30.0, 0.75, true, 4.5)
	else:
		super()


func _damage_scale(rear: bool) -> float:
	if phase == 1:
		return 1.0
	return 1.5 if rear else 0.6


func _on_hit(hit: Hit, rear: bool) -> void:
	if phase == 2 and rear:
		_enter(State.STAGGER, 0.85)
	elif hit.guard_broken or (phase == 1 and hit.heavy):
		_enter(State.STAGGER, 0.4)
	else:
		impulse *= 0.1
