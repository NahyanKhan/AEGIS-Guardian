extends Node3D

const PLAYER := preload("res://Player.tscn")
const Animator := preload("res://game/characters/CharacterAnimator.gd")
const Materials := preload("res://game/characters/FactionMaterials.gd")
var animator: Animator
const Controller := preload("res://game/player/PlayerController.gd")
const Hit := preload("res://game/combat/HitData.gd")
var _last_hit := "—"

@onready var world: StaticBody3D = $World
@onready var readout: Label = $Debug/Readout

var player: Controller
var input_mode := "Keyboard/Mouse"


func _ready() -> void:
	_build_harbor()
	player = PLAYER.instantiate() as Controller
	add_child(player)
	player.global_transform = $Markers/spawn_player.global_transform
	animator = player.character_animator
	player.combat.damaged.connect(_report.bind(true))
	player.combat.landed.connect(_report.bind(false))
	animator.reboot_finished.connect(_restart_arena, CONNECT_DEFERRED | CONNECT_ONE_SHOT)


func _material(color: Color, energy: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if energy > 0.0:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = energy
	return mat


func _box(center: Vector3, size: Vector3, mat: Material, solid: bool = false) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position = center
	world.add_child(part)
	if solid:
		var shape := BoxShape3D.new()
		shape.size = size
		var collider := CollisionShape3D.new()
		collider.shape = shape
		collider.position = center
		world.add_child(collider)
	else:
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_harbor() -> void:
	var deck := _material(Color("101c30"))
	var steel := _material(Color("243955"))
	var cyan := _material(Color("00cfff"), 2.8)
	var violet := _material(Color("9661ff"), 2.4)
	_box(Vector3(0, -0.25, 0), Vector3(48, 0.5, 48), deck, true)
	_grid()
	# NavigationMesh leaves 0.5 m clearance around these walls and columns.
	for side in [-1.0, 1.0]:
		var x: float = side * 23.75
		_box(Vector3(x, 1.5, 0), Vector3(0.5, 3, 48), steel, true)
		_box(Vector3(0, 1.5, x), Vector3(47, 3, 0.5), steel, true)
		_box(Vector3(x, 3, 0), Vector3(0.54, 0.08, 48), cyan)
		_box(Vector3(0, 3, x), Vector3(47, 0.08, 0.54), violet)
		for end in [-1.0, 1.0]:
			var base := Vector3(side * 8, 0, end * 7)
			var trim := cyan if end > 0 else violet
			_box(base + Vector3.UP * 2.5, Vector3(3, 5, 3), steel, true)
			for height in [0.2, 4.5, 4.8]:
				_box(base + Vector3.UP * height, Vector3(3.04, 0.1, 3.04), trim)
			_box(base + Vector3(0, 2.5, -end * 1.51), Vector3(0.14, 3, 0.04), trim)
	# Distant dock silhouette outside the playable boundary.
	for i in range(16):
		var h := 5.0 + (i * 13 % 9)
		var x := -37.5 + i * 5.0
		_box(Vector3(x, h / 2, -32), Vector3(4, h, 5), deck)
		_box(Vector3(x, h - 0.5, -29.48), Vector3(3, 0.12, 0.05), cyan)
	var safe: Vector3 = $Markers/safe_zone.position
	_box(safe + Vector3.UP * 0.015, Vector3(5, 0.02, 5), _material(Color("0aaf72"), 0.7))


func _grid() -> void:
	var line := BoxMesh.new()
	line.size = Vector3(47, 0.004, 0.025)
	line.material = _material(Color("215173"), 0.45)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = line
	batch.instance_count = 46
	for i in range(23):
		var offset := float(i - 11) * 2.0
		batch.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(0, 0.003, offset)))
		batch.set_instance_transform(i + 23, Transform3D(
				Basis(Vector3.UP, PI / 2), Vector3(offset, 0.004, 0)))
	var grid := MultiMeshInstance3D.new()
	grid.multimesh = batch
	grid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(grid)


func _report(hit: Hit, incoming: bool) -> void:
	var result := "hit"
	if hit.evaded:
		result = "i-framed"
	elif hit.guard_broken:
		result = "guard-break"
	elif hit.blocked:
		result = "blocked"
	_last_hit = "%s  %.1f  %s" % ["Taken" if incoming else "Dealt", hit.damage, result]


func _restart_arena() -> void:
	player.stats.hp = player.stats.max_hp
	player.stats.energy = 0.0
	var result := get_tree().reload_current_scene()
	if result != OK:
		push_error("Could not reload TestArena: " + error_string(result))


func _input(event: InputEvent) -> void:
	if not is_instance_valid(player) or player.combat.hp <= 0.0:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_T: $SparringGuard.challenge(player.global_position)
			KEY_K: player.pivot.set_screen_shake_enabled(not player.pivot.screen_shake_enabled)
			KEY_9:
				var factions := Materials.PALETTES.keys()
				animator.faction_id = factions[(factions.find(animator.faction_id) + 1) % factions.size()]
				Materials.apply_faction(player.get_node("VisualRoot"), animator.faction_id)
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.15):
		input_mode = "Gamepad"
	elif event is InputEventKey or event is InputEventMouse:
		input_mode = "Keyboard/Mouse"


func _process(_delta: float) -> void:
	var c := player.combat
	var pos := player.global_position
	readout.text = "AEGIS   /   COMBAT     %d FPS   %s\nXYZ  %.1f  %.1f  %.1f    %.1f m/s" % [
		Engine.get_frames_per_second(), input_mode, pos.x, pos.y, pos.z,
		Vector2(player.velocity.x, player.velocity.z).length()]
	readout.text += "\nHP %.0f   Stamina %.0f   Energy %.0f" % [c.hp, c.stamina, player.stats.energy]
	readout.text += "\n%s   %s   Combo %d   Shake %s" % [animator.get_current_state(), animator.faction_id,
		c.combo_step, "ON" if player.pivot.screen_shake_enabled else "OFF"]
	readout.text += "\nBlock %s   Dodge %s   Cooldown %.2fs" % [
		"ON" if c.hurtbox.is_blocking else "OFF", "INVULNERABLE" if c.action == c.Action.DODGE else "OFF", c.cooldown]
	readout.text += "\nLast hit   " + _last_hit
	readout.text += "\nClick to capture | Esc release | Shift sprint | J jump"
	readout.text += "\nLMB/X light | RMB/Y heavy | Space/A dodge | Q/LB block"
	readout.text += "\nT guard swing | K shake | 9 faction"
	if c.hp <= 0.0:
		readout.text += "\nRebooting…"
