extends "res://game/enemies/EnemyBase.gd"

const GPU := preload("res://game/enemies/gpu/GpuMarkerHelper.gd")
var chunks: Array[Node3D] = []
var shed_count := 0
var _thresholds := [0.84, 0.68, 0.52, 0.36, 0.20]
var _zone: MeshInstance3D


func _ready() -> void:
	super()
	if enemy_def:
		_thresholds = enemy_def.extra_params.thresholds
	var suit := GPU.Parts.Plating.new(self)
	var violet := Palette._material("712ec9", false)
	var pink := GPU.Parts.material(GPU.PINK)
	var chest := suit.socket("Chest")
	var core := Node3D.new()
	chest.add_child(core)
	core.position = Vector3(0, 0.14, -0.31)
	GPU.cage(core, 0.32, 0.37, suit.cyan)
	suit.fit(core, Vector3.ZERO, Vector3.ONE * 0.26, pink, 45, "hex")
	for side: int in [-1, 1]:
		var pauldron := _chunk(suit.socket("UpperArm", side), Vector3(side * 0.21, 0.02, 0))
		suit.fit(pauldron, Vector3.ZERO, Vector3(0.72, 0.74, 0.82), violet, -side * 20, "hex")
		suit.fit(pauldron, Vector3(0,0,-0.41), Vector3(0.5,0.41,0.1), suit.seam, -side * 20, "hex")
		suit.fit(pauldron, Vector3(0,0,-0.47), Vector3(0.32,0.28,0.05), pink, -side * 20, "hex")
	for side: int in [-1, 1]:
		var shield := _chunk(suit.socket("LowerArm", side), Vector3(side * 0.13, -0.16, -0.18))
		suit.fit(shield, Vector3.ZERO, Vector3(0.58, 0.7, 0.62), suit.navy, side * 17)
		suit.fit(shield, Vector3(0,0,-0.29), Vector3(0.48,0.59,0.16), violet, side * 17)
		suit.fit(shield, Vector3(0,0,-0.38), Vector3(0.14,0.45,0.05), suit.cyan, side * 17, "blade")
	var crest := _chunk(suit.socket("Head"), Vector3(0,0.14,0))
	suit.fit(crest, Vector3.ZERO, Vector3(0.42,0.25,0.46), violet)
	suit.fit(crest, Vector3(0,0.13,0), Vector3(0.19,0.34,0.31), pink, 0, "blade")
	var breast := _chunk(chest, Vector3(0,0.13,-0.55))
	for side: int in [-1, 1]:
		suit.fit(breast, Vector3(side * 0.235,0,0), Vector3(0.51,0.65,0.27), violet, -side * 18, "hex")
		suit.fit(breast, Vector3(side * 0.2,0,-0.14), Vector3(0.11,0.47,0.035), pink, -side * 18)
	_zone = GPU.Parts.ring(self, reach, GPU.PINK)
	_zone.hide()
	var slam := CylinderShape3D.new()
	slam.radius = reach
	slam.height = 1.8
	$Hitbox/Shape.shape = slam
	$Hitbox/Shape.position = Vector3.UP * 0.9


func _chunk(socket: Node3D, at: Vector3) -> Node3D:
	var part := Node3D.new()
	socket.add_child(part)
	part.position = at
	chunks.append(part)
	return part


func _shed() -> void:
	var part := chunks[shed_count]
	shed_count += 1
	var pose := part.global_transform
	part.top_level = true
	part.global_transform = pose
	var outward := (pose.origin - global_position - Vector3.UP * 1.3).normalized()
	var tumble := part.create_tween().set_parallel()
	tumble.tween_property(part, "global_position", pose.origin + outward * 1.35 + Vector3.UP * 0.4, 0.45)
	tumble.tween_property(part, "rotation", part.rotation + Vector3(2.6, 1.4, -2.2), 0.45)
	for plate: MeshInstance3D in part.get_children():
		var mat := plate.material_override.duplicate() as StandardMaterial3D
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		plate.material_override = mat
		tumble.tween_property(mat, "albedo_color:a", 0.0, 0.3).set_delay(0.15)
	tumble.chain().tween_callback(part.hide)


func _attack(_power: bool) -> void:
	super(true)


func _update_visuals() -> void:
	super()
	_zone.visible = state == State.ATTACK and not striking
	if _zone.visible:
		_zone.scale = Vector3.ONE * clampf(elapsed / strike_delay, 0.1, 1.0)
	tag.text = "POLYGON BRUTE   %d HP   /   %d plates" % [ceili(hp), chunks.size() - shed_count]


func _receive(hit: Hit) -> void:
	super(hit)
	while shed_count < _thresholds.size() and hp <= max_hp * _thresholds[shed_count] + 0.00001:
		_shed()


func _reboot() -> void:
	while shed_count < chunks.size():
		_shed()
	_zone.hide()
	super()
