extends "res://game/enemies/EnemyBase.gd"

const Startup := preload("res://game/enemies/startup/StartupMarkerHelper.gd")
const Parts := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
var startup_factory: Node
var spawn_left := 9.0
var _interval := 9.0
var _pressure := 8.0


func _ready() -> void:
	super()
	if enemy_def:
		_interval = enemy_def.extra_params.spawn_interval
		_pressure = enemy_def.extra_params.pressure
	spawn_left = _interval
	var suit := Parts.Plating.new(self)
	var dark := Startup.finish(Startup.INK)
	var teal := Startup.finish(Startup.TEAL)
	var lamp := Startup.finish(Startup.AMBER, true)
	var chest := suit.socket("Chest")
	for i in 4:
		var y := 0.36 - i*0.225
		suit.fit(chest, Vector3(0,y,-0.39), Vector3(1.11,0.205,0.47), dark)
		suit.fit(chest, Vector3(-0.09*i,y,-0.64), Vector3(0.88-0.18*i,0.09,0.04), lamp)
	for s: int in [-1,1]:
		var arm := suit.socket("UpperArm", s)
		for i in 3:
			var at := Vector3(s*(0.39+0.055*i), 0.31-0.29*i, 0)
			suit.fit(arm, at, Vector3(0.86,0.32,0.89), teal if i%2 == 0 else dark)
			suit.fit(arm, at+Vector3.FORWARD*0.45, Vector3(0.58,0.055,0.04), lamp)
		suit.fit(suit.socket("LowerArm",s), Vector3(0,-0.28,0), Vector3(0.76,0.86,0.83), dark)
	tag.pixel_size = 0.005
	tag.position.y += 0.2
	_update_visuals()


func _attack(_power: bool) -> void:
	super(true)


func get_memory_pressure() -> float:
	return _pressure if hp > 0.0 and state != State.REBOOTING and not is_queued_for_deletion() else 0.0


func _physics_process(delta: float) -> void:
	if state == State.REBOOTING:
		return
	spawn_left -= delta
	if spawn_left <= 0.00001:
		spawn_left = _interval
		Startup.spawn_slimes(self, startup_factory, 1, true)
	super(delta)


func _update_visuals() -> void:
	super()
	tag.modulate = Startup.AMBER
	tag.text = "TRAY HOARDER   %d HP\n[■ MEM HOG]   +%d%%/s" % [ceili(hp), int(_pressure)]
