extends RefCounted

## Await run_warmup on a live Node3D after adding the loader to the tree.
## Only immutable resource references and completed keys survive a map change.
const Def := preload("res://game/enemies/EnemyDef.gd")
const Kit := preload("res://game/characters/EnemyPaletteKit.gd")
const Modes := preload("res://game/powers/PowerModeConfig.gd")
const Armor := preload("res://game/characters/ArmorAttachments.gd")
const FX := preload("res://game/vfx/CombatVFX.gd")
const Visual := preload("res://game/characters/CharacterVisual.tscn")
const Dust := preload("res://game/enemies/dust/DustMarkerHelper.gd")
const Battery := preload("res://game/enemies/battery/BatteryMarkerHelper.gd")
const Parts := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
const ROSTERS := {
	"cpu": ["thread_mite", "load_crusher", "interrupt_imp", "boss_bottleneck"],
	"gpu": ["pixel_swarm", "polygon_brute", "shader_wisp", "boss_frame_dropper"],
	"npu": ["echo_drone", "pattern_warden", "cloud_leech", "boss_mirror"],
	"final": ["villain_blaze", "villain_venom", "villain_ghost", "boss_cloud_core"],
	"thermal": ["heat_imp", "vent_blocker", "boss_thermal"],
	"dust": ["dust_bunny", "lint_golem", "boss_clog"],
	"startup": ["bloat_slime", "tray_hoarder", "boss_hydra"],
	"battery": ["drain_wraith", "brightness_beast", "boss_vampire"],
}
const ALIASES := {
	"side_dust": "dust", "dust_storm": "dust",
	"side_startup": "startup", "startup_swarm": "startup",
	"side_battery": "battery", "battery_drain": "battery",
	"level1": "cpu", "level1_cpu": "cpu", "core_complex": "cpu",
	"level2": "gpu", "level2_gpu": "gpu", "render_forge": "gpu",
	"level3": "npu", "level3_npu": "npu", "neural_vault": "npu",
	"level4": "final", "level4_final": "final", "showdown": "final",
	"side_thermal": "thermal", "thermal_meltdown": "thermal",
}
static var _done := {}
static var _busy := false
static var _effects := {}
static var _voxels: MultiMesh
static var _extras := {}


static func _canonical(id: String) -> String:
	var key := id.strip_edges().to_lower().replace("-", "_").replace(" ", "_")
	return ALIASES.get(key, key)


# Reuse the exact procedural batches, including their vertex format and blend
# mode. The detached pool never becomes the live CombatVFX scene singleton.
static func _effect_samples() -> Dictionary:
	if _effects.is_empty():
		var pool := FX.new()
		pool._ready()
		for kind: String in FX.Kind:
			var slot: FX.Slot = pool._pools[FX.Kind[kind]][0]
			_effects[kind.to_lower()] = [slot.multimesh, slot.material, 1.0]
		for radius: float in [Modes.GPU_RADIUS, 8.0]:
			_effects["surge_%dm" % int(radius)] = [_effects.wave[0], _effects.wave[1], radius]
		pool.free()
		var shield := SphereMesh.new()
		shield.radial_segments = 12
		shield.rings = 6
		_extras.shield = [shield, Armor.glass(Modes.COLORS.cpu, 0.35)]
		var disc := CylinderMesh.new()
		disc.radial_segments = 12
		disc.rings = 0
		disc.height = 0.018
		_extras.fire_patch = [disc, Armor.glass(Kit.PALETTES.thermal[2], 0.7)]
		var ring := TorusMesh.new()
		ring.rings = 40
		ring.ring_segments = 5
		_extras.lava_wave = [ring, Armor.glass(Kit.PALETTES.thermal[1], 0.8)]
		var beam := BoxMesh.new()
		beam.size = Vector3(0.1, 2, 0.1)
		_extras.cable = [beam, Armor.glass(Kit.PALETTES.cloud[1], 0.9)]
		var stand := Node3D.new()
		var pile := Dust.tuft(stand,Vector3.ZERO,Vector3.ONE,Dust.finish(Dust.SAND))
		var siphon := Battery.beam(stand)
		var warning := Parts.ring(stand,6.0,Color("7df9ff"))
		_extras.dust_pile = [pile.mesh,pile.material_override]
		_extras.siphon_beam = [siphon.mesh,siphon.material_override]
		_extras.disruptor_ring = [warning.mesh,warning.material_override]
		_extras.autostart_node = [BoxMesh.new(),Battery.finish(Color("f59e0b"),true)]
		stand.free()
	return _effects.duplicate()


static func get_warmup_entries(map_id: String = "all") -> Dictionary:
	var key := _canonical(map_id)
	var types: Array[String] = []
	var defs: Array[Def] = []
	var scenes: Array[PackedScene] = []
	for level: String in ROSTERS:
		if key == "all" or level == key:
			types.append_array(ROSTERS[level])
	for id in types:
		var def := load("res://game/enemies/defs/%s.tres" % id) as Def
		defs.append(def)
		scenes.append(def.scene)
	var result := {"map_id": key, "enemy_types": types, "definitions": defs,
		"scenes": scenes, "materials": [], "vfx": {}, "map_effects": {}, "multimeshes": []}
	if types.is_empty():
		return result
	result.materials = Kit.get_cached_materials()
	result.vfx = _effect_samples()
	result.map_effects = {"shield": _extras.shield}
	if "heat_imp" in types:
		result.map_effects.fire_patch = _extras.fire_patch
		result.map_effects.lava_wave = _extras.lava_wave
	if "boss_cloud_core" in types:
		result.map_effects.cable = _extras.cable
		result.map_effects.disruptor_ring = _extras.disruptor_ring
	if "boss_clog" in types:
		result.map_effects.dust_pile = _extras.dust_pile
		result.map_effects.air_blast = Dust.wind
	if "boss_hydra" in types:
		result.map_effects.autostart_node = _extras.autostart_node
	if "boss_vampire" in types:
		result.map_effects.siphon_beam = _extras.siphon_beam
		result.map_effects.glare_overlay = Color(1.0,0.93,0.68,0.56)
	result.power_visual = Visual
	result.power_modes = Modes.COMPONENTS.duplicate()
	if "pixel_swarm" in types:
		if not _voxels:
			_voxels = MultiMesh.new()
			_voxels.transform_format = MultiMesh.TRANSFORM_3D
			_voxels.use_colors = true
			_voxels.mesh = Kit.voxel_mesh()
			_voxels.instance_count = 60
			for i in 60:
				var at := Vector3(i % 10, floorf(i / 10.0), 0) * 0.25
				_voxels.set_instance_transform(i, Transform3D(Basis.IDENTITY, at))
				_voxels.set_instance_color(i, Kit.PALETTES.gpu[1 + i % 2])
		result.multimeshes.append(_voxels)
	return result


static func _stage(host: Node3D) -> Node3D:
	# A real camera and matching MSAA, isolated from mission physics and HUD.
	var viewport := SubViewport.new()
	viewport.size = Vector2i(480, 320)
	viewport.own_world_3d = true
	viewport.msaa_3d = host.get_viewport().msaa_3d
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.process_mode = Node.PROCESS_MODE_DISABLED
	host.add_child(viewport)
	var root := Node3D.new()
	root.name = "CombatWarmup"
	viewport.add_child(root)
	var camera := Camera3D.new()
	camera.position = Vector3(0, 0, 32)
	root.add_child(camera)
	camera.current = true
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -25, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	return root


static func _enemy(stage: Node3D, def: Def, index: int) -> void:
	var actor := def.scene.instantiate() as Node3D
	actor.set_meta("lineup", true)
	actor.process_mode = Node.PROCESS_MODE_DISABLED
	if actor.is_in_group("enemies"):
		actor.remove_from_group("enemies")
	actor.call("apply_enemy_def", def)
	actor.position = Vector3((index % 6 - 2.5) * 8, 10 - floorf(index / 6.0) * 7, 0)
	stage.add_child(actor)
	actor.get_node("Tag").hide()
	# Include normally hidden telegraphs, cable segments and fire patches.
	for mesh: GeometryInstance3D in actor.find_children("*", "GeometryInstance3D", true, false):
		if mesh is Label3D:
			continue
		if mesh.top_level:
			mesh.top_level = false
			mesh.position = Vector3.UP
		mesh.show()
	for node in [actor] + actor.find_children("*", "", true, false):
		for group: StringName in node.get_groups():
			if not str(group).begins_with("_"):
				node.remove_from_group(group)


static func _common(stage: Node3D, entries: Dictionary) -> void:
	var box := BoxMesh.new()
	for i in entries.materials.size():
		var mesh := MeshInstance3D.new()
		mesh.mesh = box
		mesh.material_override = entries.materials[i]
		mesh.position = Vector3((i % 16) * 2 - 15, -14 - floorf(i/16.0)*1.8, 0)
		stage.add_child(mesh)
	var x := -24.0
	for sample: Array in entries.vfx.values():
		var batch := MultiMeshInstance3D.new()
		batch.multimesh = sample[0]
		batch.material_override = sample[1]
		batch.scale = Vector3.ONE * sample[2]
		batch.position = Vector3(x, -10, 0)
		stage.add_child(batch)
		x += 5.0
	for mode: String in ["none", "cpu", "gpu", "npu", "overdrive"]:
		var visual := Visual.instantiate() as Node3D
		# Only the trim varies here. The Mirror stages the complete animated
		# rig separately. Avoid retargeting both libraries five extra times.
		visual.get_node("CharacterAnimator").free()
		visual.position = Vector3(x, -10, 0)
		stage.add_child(visual)
		var armor := visual.get_node("Armor")
		armor.set_reactor_installed(true)
		var unlocked: Array[String] = []
		if mode != "none":
			unlocked.assign(Modes.COMPONENTS)
		armor.sync_back_stamps(unlocked, mode, mode == "overdrive")
		visual.rotation.y = PI
		x += 2.5


static func run_warmup(host: Node3D, map_id: String = "all") -> Dictionary:
	var start := Time.get_ticks_usec()
	var result := {"map_id": _canonical(map_id), "enemies_warmed": 0, "materials_warmed": 0,
		"vfx_warmed": 0, "duration_ms": 0.0, "orphans_delta": 0, "rendered_frames": 0}
	if not is_instance_valid(host) or not host.is_inside_tree():
		return result
	while _busy:
		await host.get_tree().process_frame
		if not is_instance_valid(host) or not host.is_inside_tree():
			return result
	var before := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	var entries := get_warmup_entries(map_id)
	var pending: Array[Def] = []
	for def: Def in entries.definitions:
		if not _done.has(def.id):
			pending.append(def)
	if not pending.is_empty():
		_busy = true
		var stage := _stage(host)
		var viewport := stage.get_viewport()
		if not _done.has("common"):
			_common(stage, entries)
			result.materials_warmed = entries.materials.size()
			result.vfx_warmed = entries.vfx.size()
		if not _done.has("pixel_swarm"):
			for voxels: MultiMesh in entries.multimeshes:
				var swarm := MultiMeshInstance3D.new()
				swarm.multimesh = voxels
				swarm.position = Vector3(-24, -4, 0)
				stage.add_child(swarm)
		for key: String in entries.map_effects:
			if _done.has(key):
				continue
			if key == "air_blast":
				Dust.wind(stage,Vector3(-5,0,3),Vector3.FORWARD,6.0,0.65)
				result.vfx_warmed += 1
				continue
			if key == "glare_overlay":
				var veil := ColorRect.new()
				veil.color = entries.map_effects[key]
				veil.size = Vector2(16,16)
				viewport.add_child(veil)
				result.vfx_warmed += 1
				continue
			var mesh := MeshInstance3D.new()
			mesh.mesh = entries.map_effects[key][0]
			mesh.material_override = entries.map_effects[key][1]
			mesh.position = Vector3(-18 + result.vfx_warmed * 2, -6, 1)
			stage.add_child(mesh)
			result.vfx_warmed += 1
		for i in pending.size():
			_enemy(stage, pending[i], i)
		if DisplayServer.get_name() != "headless":
			for frame in 2:
				await RenderingServer.frame_post_draw
				if not is_instance_valid(viewport) or not viewport.is_inside_tree():
					if is_instance_valid(viewport):
						viewport.queue_free()
					_busy = false
					return result
				result.rendered_frames += 1
		if result.rendered_frames:
			result.preview_primitives = viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
		viewport.free()
		for key: String in entries.map_effects:
			_done[key] = true
		for def in pending:
			_done[def.id] = true
		_done.common = true
		result.enemies_warmed = pending.size()
		_busy = false
	result.orphans_delta = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) - before)
	result.duration_ms = (Time.get_ticks_usec() - start) / 1000.0
	return result
