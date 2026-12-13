class_name CombatVFX
extends Node3D

const Events := preload("res://game/autoload/GameEvents.gd")
const Hit := preload("res://game/combat/HitData.gd")
const CYAN := Color("00c7fd")
const GOLD := Color("ffaf34")
enum Kind { SPARK, BREAK, ARC, ECHO, REBOOT, WAVE }
const CAPACITY := [12, 6, 6, 8, 8, 8]
const PIECES := [6, 22, 18, 6, 36, 36]
static var _current: WeakRef

# One draw per active effect. Geometry and timers belong to the scene, never to the attacker.
class Slot extends MultiMeshInstance3D:
	var kind: int
	var material := StandardMaterial3D.new()
	var age := 0.0
	var duration := 0.0
	var radius := 1.0
	var origin := Vector3.ZERO
	var frame := Basis.IDENTITY
	var sweep := 0.0

var _pools := []
var _cursor := PackedInt32Array()


static func get_for_scene(tree: SceneTree) -> CombatVFX:
	if not tree or not is_instance_valid(tree.current_scene):
		return null
	var scene := tree.current_scene
	if scene.is_queued_for_deletion() or not scene.is_inside_tree():
		return null
	var pool := _current.get_ref() as CombatVFX if _current else null
	if pool and pool.get_parent() == scene and not pool.is_queued_for_deletion():
		return pool
	# This script may run before a fresh checkout has an editor class cache.
	pool = load("res://game/vfx/CombatVFX.gd").new()
	pool.name = "CombatVFX"
	pool.top_level = true
	scene.add_child(pool)
	_current = weakref(pool)
	return pool


func _exit_tree() -> void:
	if _current and _current.get_ref() == self:
		_current = null


func _ready() -> void:
	var box := BoxMesh.new()
	_cursor.resize(CAPACITY.size())
	for kind in CAPACITY.size():
		var slots: Array[Slot] = []
		for i in CAPACITY[kind]:
			var slot := Slot.new()
			slot.kind = kind
			slot.hide()
			slot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.use_colors = true
			batch.mesh = box
			batch.instance_count = PIECES[kind]
			slot.multimesh = batch
			var mat := slot.material
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			mat.vertex_color_use_as_albedo = true
			mat.emission_enabled = true
			mat.emission_energy_multiplier = 0.6
			slot.material_override = mat
			_build(slot)
			slots.append(slot)
			add_child(slot)
		_pools.append(slots)
	set_process(false)


func _piece(slot: Slot, i: int, pos: Vector3, dims: Vector3, rotation: Basis, tint := Color.WHITE) -> void:
	slot.multimesh.set_instance_transform(i, Transform3D(rotation * Basis.from_scale(dims), pos))
	slot.multimesh.set_instance_color(i, tint)


func _build(slot: Slot) -> void:
	for i in slot.multimesh.instance_count:
		var angle := TAU * i / 6
		match slot.kind:
			Kind.SPARK, Kind.BREAK:
				if i < 6:
					var axis := Vector3(cos(angle), sin(angle), sin(angle*2 + 0.6)).normalized()
					_piece(slot, i, axis*(0.43+0.07*(i%3)), Vector3(0.047,0.047,0.36), Basis.looking_at(axis))
				else:
					_ring_segment(slot, i, i-6, 16, 0.73, 0.0, CYAN if i%3 == 0 else GOLD)
			Kind.ARC:
				var t := float(i%9)/8.0
				var turn := Basis(Vector3.UP, lerpf(-1.17,1.17,t))
				var width := sin(PI*t)*0.095 + 0.014
				var inner := i >= 9
				_piece(slot, i, turn * Vector3(0,0,-1.0 if inner else -1.14),
					Vector3(0.32,0.024,width * (0.4 if inner else 1.0)), turn, CYAN if inner else Color.WHITE)
			Kind.ECHO:
				var side := 1 if i%2 else -1
				_piece(slot, i, Vector3(side*0.22,1.35-0.32*floori(i/2.0),0),
					Vector3(0.52,0.09,0.06), Basis(Vector3.BACK,side*0.49))
			Kind.REBOOT:
				_ring_segment(slot, i, i%12, 12, 0.77, floori(i/12.0)*0.45)
			Kind.WAVE:
				_ring_segment(slot, i, i, 36, 1.02, 0.0)


func _ring_segment(slot: Slot, i: int, index: int, count: int, fraction: float, y: float, tint := Color.WHITE) -> void:
	var turn := Basis(Vector3.UP, TAU * index / count + y)
	_piece(slot, i, turn * Vector3(0,y,-1), Vector3(TAU/count*fraction,0.042,0.055), turn, tint)


func _take(kind: Kind, pos: Vector3, tint: Color, lifetime: float, size: float) -> Slot:
	var slot: Slot = _pools[kind][_cursor[kind]]
	_cursor[kind] = (_cursor[kind]+1) % CAPACITY[kind]
	slot.origin = pos
	slot.age = 0.0
	slot.duration = lifetime
	slot.radius = size
	slot.material.emission = tint
	slot.material.albedo_color = tint
	slot.frame = Basis.IDENTITY
	slot.sweep = 0.0
	slot.show()
	set_process(true)
	return slot


func play_hit_spark(world_pos: Vector3, is_heavy: bool, is_blocked: bool) -> void:
	var tint := Color("94badd") if is_blocked else (GOLD if is_heavy else Color("73edff"))
	var slot := _take(Kind.SPARK, world_pos, tint, 0.21, 1.15 if is_heavy else 0.74)
	slot.frame = Basis(Vector3.UP, randf()*TAU)
	_animate(slot)


func play_guard_break(world_pos: Vector3) -> void:
	var slot := _take(Kind.BREAK, world_pos, Color.WHITE, 0.32, 1.48)
	slot.material.emission = Color.BLACK
	slot.frame = Basis(Vector3.RIGHT, 0.38)
	_animate(slot)


func play_swing_arc(origin: Vector3, forward_dir: Vector3, combo_step: int, is_heavy: bool) -> void:
	var flat := Vector3(forward_dir.x,0,forward_dir.z)
	if flat.is_zero_approx():
		return
	var slot := _take(Kind.ARC, origin, Color.WHITE, 0.23 if is_heavy else 0.16, 1.4 if is_heavy else 1.16)
	# Tint only the outer ribbon. The inner edge stays cyan on heavy strikes.
	slot.material.emission = Color.BLACK
	for i in 9:
		slot.multimesh.set_instance_color(i, GOLD if is_heavy else Color("73edff"))
	var slope := -0.46 if combo_step == 2 else (0.08 if combo_step == 3 else 0.42)
	slot.frame = Basis.looking_at(flat) * Basis(Vector3.BACK, slope)
	slot.sweep = -1.0 if combo_step == 2 else 1.0
	_animate(slot)


func play_dodge_afterimage(world_pos: Vector3, basis_rot: Basis) -> void:
	var slot := _take(Kind.ECHO, world_pos, CYAN, 0.31, 1.0)
	slot.frame = basis_rot.orthonormalized()
	_animate(slot)


func play_reboot_burst(world_pos: Vector3, faction_color: Color) -> void:
	_animate(_take(Kind.REBOOT, world_pos, faction_color, 0.78, 0.84))


func play_wave(pos: Vector3, tint: Color, radius: float, duration: float) -> void:
	_animate(_take(Kind.WAVE, pos, tint, duration, radius))


func _process(delta: float) -> void:
	var active := false
	for slots: Array in _pools:
		for slot: Slot in slots:
			if not slot.visible:
				continue
			slot.age += delta
			if slot.age >= slot.duration:
				slot.hide()
			else:
				_animate(slot)
				active = true
	set_process(active)


func _animate(slot: Slot) -> void:
	var t := slot.age / slot.duration
	var size := slot.radius * (1.0 - 0.88*(1.0-t)*(1.0-t))
	var pos := slot.origin
	var frame := slot.frame
	match slot.kind:
		Kind.ARC:
			frame *= Basis(Vector3.UP, slot.sweep*(t-0.5))
			size = slot.radius*(0.88+0.2*t)
		Kind.REBOOT:
			pos.y += 0.15+1.55*t
			frame = Basis(Vector3.UP, t*2.8)
			size = slot.radius*(1.0-0.8*t*t)
		Kind.ECHO:
			size = 1.0-0.25*t
		Kind.WAVE:
			frame *= Basis.from_scale(Vector3(1,1.0/size,1))
	slot.transform = Transform3D(frame.scaled(Vector3.ONE*size), pos)
	slot.material.albedo_color.a = (0.56 if slot.kind == Kind.ECHO else 0.95)*(1.0-t*t)


static func impact(tree: SceneTree, pos: Vector3, hit: Hit, crit := false) -> void:
	var pool := get_for_scene(tree)
	var cue := "hit_heavy" if hit.heavy else "hit_light"
	if hit.guard_broken:
		cue = "guard_break"
		if pool:
			pool.play_guard_break(pos)
	else:
		if hit.blocked:
			cue = "block_clank"
		elif crit:
			cue = "hit_crit"
		if pool:
			pool.play_hit_spark(pos, hit.heavy or crit, hit.blocked)
	Events.cue(tree, cue, pos, 1.0 if hit.heavy or crit else 0.7)
