extends Node3D

# The standalone arena can use a scene-local PlayerState. Only serialized values cross reloads.
static var _reload_save := {}

const Lanes := preload("res://game/enemies/cpu/LaneMarkerHelper.gd")
var _cpu_lanes: Node3D
const PLAYER := preload("res://Player.tscn")
const Animator := preload("res://game/characters/CharacterAnimator.gd")
const Materials := preload("res://game/characters/FactionMaterials.gd")
var animator: Animator
const Controller := preload("res://game/player/PlayerController.gd")
const Hit := preload("res://game/combat/HitData.gd")
const Factory := preload("res://game/autoload/EnemyFactory.gd")
const Events := preload("res://game/autoload/GameEvents.gd")
const Enemy := preload("res://game/enemies/EnemyBase.gd")
const Boss := preload("res://game/enemies/BossBase.gd")
const Legacy := preload("res://game/allies/AllyLegacy.gd")
var boss: Boss
var ally: Legacy
var _sync_banner := 0.0
const Saboteur := preload("res://game/enemies/EnemySaboteur.gd")
const TYPES := ["drone", "vanguard", "titan_grunt", "saboteur"]
const ORDERS := ["rush", "block", "dodge_back", "heavy_punish", "guard_break", "keep_distance"]
var factory: Factory
var _order := -1
var _tags := false
var _dummies_enabled := true
var _duel_mode := true
var _notice := ""
var _last_hit := "—"

@onready var world: StaticBody3D = $World
@onready var readout: Label = $Debug/Readout

var player: Controller
var _saved_unlocks: Array[String] = []
var _saved_mode := "none"
var _saved_final := false
var _showdown: Node3D
const FinalMarkers := preload("res://game/enemies/final/FinalMarkerHelper.gd")
const PRIME_SECONDS := 4.0
var _prime_left := 0.0
@onready var _power_hint: Label = $CombatHUD/Layout/Hint
var input_mode := "Keyboard/Mouse"


func _ready() -> void:
	_build_harbor()
	factory = get_node_or_null("/root/EnemyFactory") as Factory
	if not factory:
		factory = Factory.new()
		add_child(factory)
	if not has_node("/root/GameEvents"):
		var bus := Events.new()
		add_child(bus)
		bus.add_to_group("arena_event_bus")
	player = PLAYER.instantiate() as Controller
	player.arena_controls = true
	add_child(player)
	_saved_unlocks = player.powers.debug_unlocked_modes.duplicate()
	_saved_mode = player.powers.current
	_saved_final = player.powers.is_final_level_context
	player.powers.allow_overdrive_in_test = true
	player.tree_exiting.connect(_leave_power_test)
	player.global_transform = $Markers/spawn_player.global_transform
	if not _reload_save.is_empty():
		player.stats.from_dict(_reload_save)
		_reload_save = {}
		player.stats.reset_for_mission()
	$UpgradeOverlay.reload_requested.connect(_reload_arena, CONNECT_DEFERRED)
	$CombatHUD.bind_player(player)
	$CombatHUD.typed_prompt_submitted.connect(_hud_answer)
	_power_hint.offset_left = -680.0
	get_viewport().size_changed.connect(_resize_debug)
	_resize_debug()
	animator = player.character_animator
	player.combat.damaged.connect(_report.bind(true))
	player.combat.landed.connect(_report.bind(false))


func _resize_debug() -> void:
	var factor: float = $CombatHUD/Layout.scale.x
	$Debug.scale = Vector2.ONE * factor
	$Debug/Encounter.position.x = get_viewport().get_visible_rect().size.x / factor - 500.0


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


func _spawn_enemy(kind: String) -> void:
	var index := factory.active_count()
	if index >= Factory.MAX_ACTIVE_ENEMIES:
		_notice = "Wave full"
		return
	var markers := get_tree().get_nodes_in_group("spawn_enemy_harbor")
	var marker := markers[index % markers.size()] as Node3D
	var offset: Vector3 = Vector3.RIGHT * [0.0, 2.5, -2.5][floori(float(index) / markers.size())]
	var enemy := factory.spawn(kind, $Wave.to_local(marker.global_position + offset)) as Enemy
	if enemy:
		enemy.debug_tag = _tags
		$Wave.add_child(enemy)
		if enemy is Saboteur:
			enemy.duel_mode = _duel_mode
			enemy.charge_planted.connect(_on_charge)


func _on_charge(_saboteur: CharacterBody3D, pos: Vector3) -> void:
	_notice = "Charge planted at %.0f, %.0f" % [pos.x, pos.z]


func _clear_wave() -> void:
	player.powers.clear_mode_disable()
	for enemy in $Wave.get_children():
		enemy.queue_free()
	_order = -1
	_notice = ""


func _spawn_boss(kind: String) -> void:
	if is_instance_valid(boss):
		boss.queue_free()
	if factory.active_count() >= Factory.MAX_ACTIVE_ENEMIES:
		_notice = "Wave full — press 7 to clear"
		return
	_notice = ""
	var point: Vector3 = $Markers/boss_arena_titan.global_position
	if point.distance_to(player.global_position) < 5.0:
		point += Vector3.FORWARD * 8.0
	boss = factory.spawn(kind, $Wave.to_local(point)) as Boss
	if boss:
		boss.debug_tag = _tags
		$Wave.add_child(boss)


func _toggle_legacy() -> void:
	if is_instance_valid(ally):
		ally.queue_free()
		ally = null
		return
	var point := player.global_position + player.global_basis.x * 2.0
	var map := get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) > 0:
		point = NavigationServer3D.map_get_closest_point(map, point)
	ally = factory.spawn("ally_legacy", to_local(point)) as Legacy
	ally.set_follow_target(player)
	ally.guardian_sync.connect(_on_sync)
	add_child(ally)


func _on_sync() -> void:
	_sync_banner = 2.8


func _toggle_dummies() -> void:
	_dummies_enabled = not _dummies_enabled
	for dummy: CharacterBody3D in [$Sandbag, $SparringGuard]:
		dummy.visible = _dummies_enabled
		# DISABLE_MODE_REMOVE also removes the inherited hit and hurt areas.
		dummy.process_mode = Node.PROCESS_MODE_INHERIT if _dummies_enabled else Node.PROCESS_MODE_DISABLED


func _reload_arena() -> void:
	if not is_inside_tree() or not is_instance_valid(player):
		return
	_reload_save = player.stats.to_dict()
	var result := get_tree().reload_current_scene()
	if result != OK:
		_reload_save = {}
		push_error(error_string(result))


func _leave_power_test() -> void:
	if is_instance_valid(player.stats):
		player.stats.chip_preview = -1
	var powers := player.powers
	if is_instance_valid(powers) and powers.get_parent() != player:
		powers.allow_overdrive_in_test = false
		powers.debug_unlocked_modes = _saved_unlocks
		powers.reset_fight_state()
		powers.set_mode(_saved_mode)
		powers.set_final_level_context(_saved_final)


func _prime_overdrive() -> void:
	player.powers.reset_fight_state()
	player.stats.set_hp(player.stats.max_hp * 0.2)
	player.combat.hp = player.stats.hp
	player.stats.add_energy(player.stats.max_energy)
	_prime_left = PRIME_SECONDS
	# Give the tester time to press V even in the middle of a wave.
	player.combat.protection = maxf(player.combat.protection, PRIME_SECONDS)
	player.combat.hurtbox.is_invincible = true
	$CombatHUD.show_toast("OVERDRIVE READY   [V]")


func _try_overdrive() -> void:
	var powers := player.powers
	if powers.overdrive_active:
		$CombatHUD.show_toast("Overdrive already active")
		return
	if _prime_left > 0.0:
		# Only the arena shortcut restores eligibility after NPU drain or LEGACY healing.
		_prime_left = 0.0
		player.stats.add_energy(player.stats.max_energy)
		if player.stats.hp >= player.stats.max_hp * Controller.Powers.Config.CRITICAL_HP:
			player.stats.set_hp(player.stats.max_hp * 0.2)
			player.combat.hp = player.stats.hp
	if powers.trigger_overdrive():
		$CombatHUD.show_toast("NPU OVERDRIVE   •   CPU + GPU + NPU")
	elif powers.overdrive_used_this_fight:
		$CombatHUD.show_toast("Overdrive used   [F3] Reset")
	else:
		$CombatHUD.show_toast("Need HP below 25% and full energy   [F3] Prime")


func _power_test(key: Key) -> void:
	var powers := player.powers
	match key:
		KEY_F2:
			if powers.debug_unlocked_modes.is_empty():
				powers.debug_unlocked_modes.assign(["cpu", "gpu", "npu"])
			else:
				powers.debug_unlocked_modes.clear()
			player.refresh_unlocks()
		KEY_F3: _prime_overdrive()
		KEY_Y:
			if is_instance_valid(_cpu_lanes):
				_switch_cpu_lanes()
			else:
				_prime_overdrive()
		KEY_F4: _toggle_cpu_lanes()
		KEY_F7, KEY_I: _cpu_squad()
		KEY_F8, KEY_COMMA: _cpu_boss()
		KEY_V: _try_overdrive()
		KEY_Z: player.toggle_mode("cpu")
		KEY_X: player.toggle_mode("gpu")
		KEY_C: player.toggle_mode("npu")


func _toggle_cpu_lanes() -> void:
	if is_instance_valid(_cpu_lanes):
		remove_child(_cpu_lanes)
		_cpu_lanes.queue_free()
		_cpu_lanes = null
		return
	_cpu_lanes = Node3D.new()
	_cpu_lanes.name = "CPUTracks"
	add_child(_cpu_lanes)
	for i in 4:
		var performance := i < 2
		var kind := "lane_p" if performance else "lane_e"
		var id := i % 2 + 1
		var marker := Marker3D.new()
		marker.name = kind + "_" + str(id)
		marker.add_to_group(kind)
		var width := 4.8 if performance else 2.8
		marker.set_meta("half_width", width * 0.5)
		marker.set_meta("half_length", 11.0)
		marker.position = Vector3((-1 if id == 1 else 1) * (4 if performance else 12), 0, 1)
		_cpu_lanes.add_child(marker)
		var edge := Lanes.material(Color("317cff") if performance else Lanes.BLUE)
		var surface := Lanes.material(Color("122e64") if performance else Color("054454"), false)
		Lanes.plate(marker, Vector3.UP * 0.012, Vector3(width, 0.016, 22), surface)
		for side: int in [-1, 1]:
			Lanes.plate(marker, Vector3(side * (width / 2 - 0.06), 0.028, 0), Vector3(0.1, 0.012, 22), edge)
		for z in [-8, 0, 8]:
			var label := Lanes.caption(marker, Vector3(0, 0.05, z), ("P  //  2x" if performance else "E  /  CLEAR"))
			label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
			label.rotation_degrees.x = -90
			label.pixel_size = 0.013
	var pad := Marker3D.new()
	pad.name = "lane_switch_1"
	pad.add_to_group("lane_switch")
	pad.position = Vector3(0, 0, 8)
	_cpu_lanes.add_child(pad)
	Lanes.ring(pad, 1.4, Lanes.ICE)
	Lanes.caption(pad, Vector3.UP * 0.25, "[Y]  ROUTE  P / E")


func _switch_cpu_lanes() -> void:
	var bus := get_node_or_null("/root/GameEvents")
	if bus and bus.has_signal("lane_switched"):
		# VB1 may expose a pad ID or a marker reference.
		var args: Array = [&"lane_switched"]
		for arg in Lanes.switch_args(bus):
			match arg.type:
				TYPE_INT: args.append(1)
				TYPE_BOOL: args.append(true)
				TYPE_OBJECT: args.append(_cpu_lanes.get_node("lane_switch_1"))
				TYPE_VECTOR3: args.append(_cpu_lanes.get_node("lane_switch_1").global_position)
				_: args.append("lane_switch_1")
		bus.callv("emit_signal", args)
	else:
		for unit in factory.get_active_enemies():
			if unit.has_method("switch_lane"):
				unit.call("switch_lane")
	_notice = "Routing Crusher to P / Mite to E"
	if not is_instance_valid(boss) or boss.phase != 3:
		$CombatHUD.show_toast(_notice)


func _cpu_squad() -> void:
	if factory.active_count() + 4 > Factory.MAX_ACTIVE_ENEMIES:
		$CombatHUD.show_toast("Need 4 slots  /  [7] Clear wave")
		return
	for kind: String in ["thread_mite", "thread_mite", "load_crusher", "interrupt_imp"]:
		_spawn_enemy(kind)


func _cpu_boss() -> void:
	if not is_instance_valid(_cpu_lanes):
		_toggle_cpu_lanes()
	_spawn_boss("boss_bottleneck")
	if is_instance_valid(boss) and not boss.is_queued_for_deletion():
		$CombatHUD.show_toast("THE BOTTLENECK   /   Strike the jams")
	else:
		$CombatHUD.show_toast("Wave full  /  [7] Clear wave")


const GPU := preload("res://game/enemies/gpu/GpuMarkerHelper.gd")
var _gpu_rig: Node3D


class ArcPillar extends Marker3D:
	var hold_left := 0.0
	var cooldown := 0.0
	var label: Label3D
	var halo: MeshInstance3D

	func _ready() -> void:
		GPU.Parts.ring(self, GPU.PILLAR_RADIUS, GPU.CYAN)
		halo = GPU.Parts.ring(self, 1.88, GPU.CYAN)
		halo.hide()
		var light := GPU.Parts.material(GPU.CYAN)
		for side: int in [-1, 1]:
			GPU.Parts.plate(self, Vector3(side * 0.21,0.85,-2), Vector3(0.12,1.7,0.12), light)
		label = GPU.Parts.caption(self, Vector3(0,2.15,-2), "")

	func _physics_process(delta: float) -> void:
		var body := get_tree().get_first_node_in_group("player") as Node3D
		var occupied := body != null and GPU.inside(self, body.global_position)
		var prior := hold_left > 0
		hold_left = GPU.HOLD if occupied else maxf(0, hold_left - delta)
		set_meta("hold_left", hold_left)
		halo.visible = hold_left > 0
		if prior != halo.visible:
			GPU.notify_marker(self, &"pillar_held", halo.visible)
		label.text = "ARC 0%s   /   " % String(name).right(1)
		label.text += "ACTIVE  %.1fs" % hold_left if halo.visible else "STEP IN"
		cooldown -= delta
		if halo.visible and cooldown <= 0.000001:
			cooldown = 1.2
			get_tree().call_group("pixel_swarms", "apply_aoe_burst", global_position, 7.0, 40.0)
			GPU.pulse(self, 7.0, GPU.CYAN)


class DistrictPad extends Marker3D:
	var surface: MeshInstance3D
	var label: Label3D
	var grid := GPU.Parts.material(GPU.CYAN)

	func _ready() -> void:
		surface = GPU.Parts.plate(self, Vector3(0,0.04,0), Vector3(4,0.02,4), GPU.Parts.material(Color("074a71"), false))
		for i in range(-2, 3):
			GPU.Parts.plate(self, Vector3(i,0.06,0), Vector3(0.04,0.01,4), grid)
			GPU.Parts.plate(self, Vector3(0,0.06,i), Vector3(4,0.01,0.04), grid)
		label = GPU.Parts.caption(self, Vector3(0,0.52,1.8), "")
		set_rendered(true)

	func set_rendered(value: bool) -> void:
		set_meta("rendered", value)
		surface.visible = value
		grid.albedo_color = GPU.CYAN if value else Color.LIGHT_GRAY
		grid.emission_enabled = value
		label.text = "DISTRICT 0%s  /  " % String(name).right(1)
		label.text += "RENDERED" if value else "WIREFRAME"


func _toggle_gpu_rig() -> void:
	if is_instance_valid(_gpu_rig):
		remove_child(_gpu_rig)
		_gpu_rig.queue_free()
		_gpu_rig = null
		return
	_gpu_rig = Node3D.new()
	_gpu_rig.name = "RenderForge"
	add_child(_gpu_rig)
	for i in 2:
		var side := 2 * i - 1
		var arc := ArcPillar.new()
		arc.name = "arc_pillar_%d" % (i + 1)
		arc.add_to_group("arc_pillar")
		arc.position = Vector3(side * 4, 0, 6)
		_gpu_rig.add_child(arc)
		var pad := DistrictPad.new()
		pad.name = "district_%d" % (i + 1)
		pad.add_to_group("district")
		pad.position = Vector3(side * 5, 0, -3)
		_gpu_rig.add_child(pad)


func _gpu_test(key: Key) -> void:
	if key == KEY_BRACKETLEFT or not is_instance_valid(_gpu_rig):
		_toggle_gpu_rig()
	if key == KEY_PERIOD:
		_spawn_boss("boss_frame_dropper")
	elif key == KEY_BRACKETRIGHT:
		if factory.active_count() + 3 > Factory.MAX_ACTIVE_ENEMIES:
			$CombatHUD.toast("Need 3 open slots   /   [7] Clear wave")
			return
		var lineup := {"pixel_swarm": Vector3(-3,0,0), "polygon_brute": Vector3(0,0,-4), "shader_wisp": Vector3(5,0,0)}
		for kind: String in lineup:
			$Wave.add_child(factory.spawn(kind, lineup[kind]))


const Vault := preload("res://game/enemies/npu/NpuMarkerHelper.gd")
var _vault: Node3D


class OrbPad extends Marker3D:
	var core: MeshInstance3D
	var label: Label3D

	func _ready() -> void:
		Vault.Parts.ring(self, 1.1, Vault.VIOLET)
		Vault.Parts.ring(self, 0.76, GPU.CYAN)
		core = Vault.orb(self, Vector3.UP * 0.78)
		label = Vault.Parts.caption(self, Vector3.UP * 1.48, "◆ DATA ORB")

	func set_orb_visible(value: bool) -> void:
		core.visible = value
		label.text = "◆ DATA ORB" if value else "◇ EMPTY"


func _toggle_vault() -> void:
	if is_instance_valid(_vault):
		remove_child(_vault)
		_vault.queue_free()
		_vault = null
		return
	_vault = Node3D.new()
	_vault.name = "NeuralVault"
	add_child(_vault)
	var red := Vault.Parts.material(Vault.RED)
	var violet := Vault.Parts.material(Vault.VIOLET)
	for i in 2:
		var side := i * 2 - 1
		var pad := OrbPad.new()
		pad.name = "orb_spawn_%d" % (i + 1)
		pad.position = Vector3(side * 4, 0, 10)
		pad.add_to_group("orb_spawn")
		_vault.add_child(pad)
		var gate := Marker3D.new()
		gate.name = "exit_portal_%d" % (i + 1)
		gate.position = Vector3(side * 4, 0, -12)
		gate.add_to_group("exit_portal")
		_vault.add_child(gate)
		for edge: int in [-1,1]:
			Vault.Parts.plate(gate, Vector3(edge * 1.13,1.5,0), Vector3(0.18,3,0.24), violet)
			Vault.Parts.plate(gate, Vector3(edge * 0.99,1.5,0), Vector3(0.07,3,0.15), red)
		Vault.Parts.plate(gate, Vector3(0,3,0), Vector3(2.44,0.15,0.24), red)
		Vault.Parts.ring(gate, 1.1, Vault.RED)
		Vault.Parts.caption(gate, Vector3.UP * 3.4, "» EXIT 0%d" % (i + 1))


func _vault_test(key: Key) -> void:
	if key == KEY_SEMICOLON:
		_toggle_vault()
	elif key == KEY_SLASH:
		_spawn_boss("boss_mirror")
	else:
		if not is_instance_valid(_vault):
			_toggle_vault()
		if factory.active_count() + 3 > Factory.MAX_ACTIVE_ENEMIES:
			$CombatHUD.toast("Need 3 open slots   /   [7] Clear wave")
			return
		var lineup := {"echo_drone": Vector3(3,0,3), "pattern_warden": Vector3(0,0,4), "cloud_leech": Vector3(-4,0,-1)}
		for kind: String in lineup:
			$Wave.add_child(factory.spawn(kind, lineup[kind]))


func _showdown_test(key: Key, with_ghost := false) -> void:
	if not with_ghost and key == KEY_MINUS and is_instance_valid(_showdown):
		remove_child(_showdown)
		_showdown.queue_free()
		_showdown = null
		player.powers.set_final_level_context(_saved_final)
		return
	if not is_instance_valid(_showdown):
		player.powers.set_final_level_context(true)
		_showdown = Node3D.new()
		_showdown.name = "Showdown"
		add_child(_showdown)
		var points := [Vector3(-16,8,-10), Vector3(16,8,-10), Vector3(0,8,21)]
		var metal := FinalMarkers.Parts.material(Color("25203d"), false)
		var neon := FinalMarkers.Parts.material(Color("ed377c"))
		for i in points.size():
			var port := Marker3D.new()
			port.name = "cable_anchor_%d" % (i + 1)
			port.position = points[i]
			port.add_to_group("cable_anchor")
			_showdown.add_child(port)
			var pylon := StaticBody3D.new()
			pylon.collision_layer = 1
			pylon.collision_mask = 0
			pylon.position.y = -4.0
			port.add_child(pylon)
			var collider := CollisionShape3D.new()
			var column := BoxShape3D.new()
			column.size = Vector3(0.6, 8.0, 0.6)
			collider.shape = column
			pylon.add_child(collider)
			FinalMarkers.Parts.plate(port, Vector3(0,-4,0), Vector3(0.56,8,0.56), metal)
			FinalMarkers.Parts.plate(port, Vector3(0,-0.2,0), Vector3(0.72,0.4,0.72), neon)
			FinalMarkers.Parts.ring(port, 0.7, Color("fb4574"))
	if with_ghost:
		var trio := key == KEY_EQUAL
		if factory.active_count() + (3 if trio else 1) > Factory.MAX_ACTIVE_ENEMIES:
			$CombatHUD.toast("WAVE FULL   /   [7] CLEAR")
			return
		if trio:
			_showdown_test(KEY_EQUAL)
		$Wave.add_child(factory.spawn("villain_ghost", $Wave.to_local(to_global(Vector3(0,0,7)))))
	elif key == KEY_BACKSLASH:
		_spawn_boss("boss_cloud_core")
	elif key == KEY_EQUAL:
		if factory.active_count() + 2 > Factory.MAX_ACTIVE_ENEMIES:
			_notice = "Need two free slots — press 7 to clear"
			return
		for kind in ["villain_blaze", "villain_venom"]:
			var point := Vector3(-4 if kind == "villain_blaze" else 4, 0, 4)
			var unit := factory.spawn(kind, $Wave.to_local(to_global(point))) as Enemy
			if unit:
				unit.debug_tag = _tags
				$Wave.add_child(unit)


const Thermal := preload("res://game/enemies/thermal/ThermalMarkerHelper.gd")
const FAN_POINTS := [Vector3(-5,0,10), Vector3(5,0,10), Vector3(0,0,-10)]
var _chamber: Node3D
var _thermal: Thermal


func _toggle_chamber() -> void:
	if is_instance_valid(_chamber):
		remove_child(_chamber)
		_chamber.queue_free()
		_chamber = null
		_thermal = null
		return
	_chamber = Node3D.new()
	_chamber.name = "ThermalChamber"
	add_child(_chamber)
	_thermal = Thermal.new()
	_chamber.add_child(_thermal)
	var steel := Thermal.Parts.material(Color("4b6075"), false)
	for i in FAN_POINTS.size():
		var point := Marker3D.new()
		point.name = "fan_tower_%d" % (i + 1)
		point.position = FAN_POINTS[i]
		point.add_to_group("fan_tower")
		_chamber.add_child(point)
		point.set_meta("restarted", false)
		Thermal.Parts.ring(point, 1.65, Thermal.GOLD).name = "Rim"
		Thermal.Parts.ring(point, 0.45, Thermal.HOT)
		var rotor := Node3D.new()
		rotor.name = "Rotor"
		point.add_child(rotor)
		for blade in 8:
			var angle := TAU * blade / 8.0
			var pos := Vector3(0,0.035,0.91).rotated(Vector3.UP, angle)
			var fin := Thermal.Parts.plate(rotor, pos, Vector3(0.34,0.04,1.04), steel)
			fin.rotation.y = angle + 0.23
		Thermal.Parts.caption(point, Vector3.UP * 3.35, "FAN %d" % (i+1)).name = "Status"
	var lava := Marker3D.new()
	lava.name = "lava_zone_1"
	lava.add_to_group("lava_zone")
	lava.position = Vector3(0,0,5)
	_chamber.add_child(lava)
	Thermal.Parts.ring(lava, 2.0, Thermal.HOT)
	var glow := Thermal.Parts.material(Thermal.HOT)
	for i in range(-3,4):
		var width := 2.0 * sqrt(3.6 - i*i*0.25)
		Thermal.Parts.plate(lava, Vector3(0,0.025,i*0.5), Vector3(width,0.02,0.28), glow)
	Thermal.Parts.caption(lava, Vector3.UP * 0.42, "[▲ LAVA]")
	$CombatHUD.toast("THERMAL CHAMBER   /   [END] RESTART NEARBY FAN")


func _thermal_test(key: Key) -> void:
	if key == KEY_HOME:
		_toggle_chamber()
		return
	if not is_instance_valid(_chamber):
		_toggle_chamber()
	if key == KEY_PAGEDOWN:
		_spawn_boss("boss_thermal")
	elif key == KEY_PAGEUP:
		if factory.active_count() + 5 > Factory.MAX_ACTIVE_ENEMIES:
			$CombatHUD.toast("NEED 5 OPEN SLOTS   /   [7] CLEAR")
			return
		for point in FAN_POINTS + [Vector3(-3,0,2), Vector3(3,0,2)]:
			var kind := "vent_blocker" if point in FAN_POINTS else "heat_imp"
			var unit := factory.spawn(kind, $Wave.to_local(to_global(point))) as Enemy
			if unit:
				unit.debug_tag = _tags
				$Wave.add_child(unit)
	else:
		var fan := _thermal.get_nearest_marker(player.global_position, "fan_tower")
		if not fan or player.global_position.distance_to(fan.global_position) > 3.5:
			$CombatHUD.toast("MOVE WITHIN 3.5 M OF A FAN")
		elif fan.get_meta("restarted", false):
			$CombatHUD.toast("FAN ALREADY ONLINE")
		elif _thermal.is_fan_blocked(fan):
			$CombatHUD.toast("FAN BLOCKED   /   USE HEAVY OR ARC SURGE")
		else:
			Thermal.restart(fan)
			var rim: MeshInstance3D = fan.get_node("Rim")
			rim.material_override.albedo_color = Thermal.COOL
			rim.material_override.emission = Thermal.COOL
			$CombatHUD.toast("FAN RESTARTED   /   COOLING ONLINE")


func _physics_process(delta: float) -> void:
	_battery_tick(delta)
	_startup_tick(delta)
	if not is_instance_valid(_thermal) or not is_instance_valid(player):
		return
	for fan in _thermal.get_fan_towers():
		var label: Label3D = fan.get_node("Status")
		var status := "[END] RESTART"
		if fan.get_meta("restarted", false):
			fan.get_node("Rotor").rotate_y(delta * 4.0)
			status = "[✓ ONLINE]"
		elif _thermal.is_fan_blocked(fan):
			status = "[▲ BLOCKED]"
		label.text = "FAN %s   %s" % [str(fan.name).get_slice("_", 2), status]
	for lava in _thermal.get_lava_zones():
		if lava.global_position.distance_squared_to(player.global_position) <= 4.0:
			Thermal.burn(player, lava)


const HUD_QUESTION := "Do you consent to play?"
const SAMPLE_METERS := {"HEAT": [98,100], "MEMORY": [77,100], "FRAME RATE (FPS)": [54,60]}
var _showcase := false
var _preview_step := 0
var _preview_left := 0.0
var _sample_rows: Array[String] = []


func _toggle_showcase() -> void:
	_showcase = not _showcase
	if not _showcase:
		for key in _sample_rows:
			$CombatHUD.hide_meter(key)
		_sample_rows.clear()
		$CombatHUD.clear_power_mode_mock()
		$CombatHUD.toast("LIVE TELEMETRY RESTORED", 1.0)
		return
	for key: String in SAMPLE_METERS:
		if not $CombatHUD._meters.has(key):
			var sample: Array = SAMPLE_METERS[key]
			$CombatHUD.show_meter(key, sample[0], sample[1])
			_sample_rows.append(key)
	$CombatHUD.toast("HUD PREVIEW   /   LOCAL ENGINES ONLINE")
	_preview_step = 0
	_preview_modes()


func _preview_modes() -> void:
	var all_modes: Array[String] = ["cpu", "gpu", "npu"]
	var first: Array[String] = ["cpu"]
	_preview_left = 2.5
	match _preview_step:
		0: $CombatHUD.set_power_mode_mock(first, "cpu")
		1: $CombatHUD.set_power_mode_mock(all_modes, "gpu")
		2: $CombatHUD.set_power_mode_mock(all_modes, "npu", true)
		3:
			_preview_left = 8.0
			$CombatHUD.set_power_mode_mock(all_modes, "none", false, _preview_left)
	_preview_step = (_preview_step + 1) % 4


func _hud_answer(question: String, answer: String) -> void:
	if question == HUD_QUESTION:
		$CombatHUD.toast("ANSWER RECEIVED   /   " + answer)


func _cycle_chips(restore: bool) -> void:
	var stats := player.stats
	var preset := (maxi(0, stats.chip_preview) + 1) % 3
	stats.set_chip_preview(-1 if restore else preset)
	match stats.chip_preview:
		-1: $CombatHUD.toast("OWNED CHIPS RESTORED")
		0: $CombatHUD.toast("BASE   /   NO CHIPS")
		1: $CombatHUD.toast("COOLING FINS   /   +25% STAMINA REGEN")
		2: $CombatHUD.toast("CORE + ARC + AI BOOST   /   T3   •   COOLING FINS")


# Keep preview actors out of the live factory, physics world and hostile cap.
class Lineup extends CanvasLayer:
	const TITLES := ["Core Complex", "Render Forge", "Neural Vault", "Final Showdown", "Thermal Meltdown", "Dust Storm", "Startup Swarm", "Battery Drain"]
	const ROSTERS := Factory.Warmup.ROSTERS
	var page := -1
	var stage := Node3D.new()
	var actors: Node3D
	var captions: Control

	func _ready() -> void:
		layer = 80
		process_mode = Node.PROCESS_MODE_ALWAYS
		get_tree().paused = true
		var panel := SubViewportContainer.new()
		panel.stretch = true
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(panel)
		panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var studio := SubViewport.new()
		studio.own_world_3d = true
		panel.add_child(studio)
		studio.add_child(stage)
		var camera := Camera3D.new()
		camera.position.y = 1.78
		camera.keep_aspect = Camera3D.KEEP_WIDTH
		camera.fov = 68.0
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color("101c30")
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color("c1d8fc")
		env.ambient_light_energy = 0.78
		camera.environment = env
		stage.add_child(camera)
		var key := DirectionalLight3D.new()
		key.rotation_degrees = Vector3(-38, -27, 0)
		key.light_energy = 0.93
		stage.add_child(key)

	func _label(title: String, center: float, top: float, font_size: int, tint: Color) -> void:
		var label := Label.new()
		label.text = title
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", font_size)
		label.modulate = tint
		captions.add_child(label)
		label.anchor_left = center
		label.anchor_right = center
		label.anchor_top = top
		label.anchor_bottom = top
		label.offset_left = -220
		label.offset_right = 220

	func advance(source: Factory, origin: Transform3D) -> void:
		page += 1
		if page == ROSTERS.size():
			queue_free()
			return
		if actors:
			actors.free()
			captions.free()
		stage.global_transform = origin.orthonormalized()
		actors = Node3D.new()
		stage.add_child(actors)
		captions = Control.new()
		add_child(captions)
		captions.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var cyan := Color("62e6ff")
		_label("0%d  /  08     •     %s" % [page + 1, TITLES[page].to_upper()], 0.5, 0.045, 24, cyan)
		_label("10 M    /    PAUSED          [F12] Next roster          [Esc] Resume", 0.5, 0.93, 17, cyan)
		var roster: Array = ROSTERS[ROSTERS.keys()[page]]
		for i in roster.size():
			var def := source.get_def(roster[i])
			var unit := def.scene.instantiate() as Enemy
			unit.set_meta("lineup", true)
			unit.apply_enemy_def(def)
			unit.process_mode = Node.PROCESS_MODE_DISABLED
			if unit.is_in_group("enemies"):
				unit.remove_from_group("enemies")
			var center := (i + 0.5) / roster.size()
			unit.position = Vector3((center - 0.5) * 12.0, 0, -10)
			unit.rotation.y = PI
			actors.add_child(unit)
			# Sample idle once so the frozen rig never shows a bind pose.
			for mixer: AnimationTree in unit.find_children("*", "AnimationTree", true, false):
				mixer.advance(0.12)
			unit.tag.hide()
			_label(def.display_name, center, 0.8, 21, Color.WHITE)
			_label(def.role.to_upper(), center, 0.85, 15, cyan)

	func _input(event: InputEvent) -> void:
		if event is InputEventKey and event.pressed and not event.echo:
			if event.keycode == KEY_ESCAPE:
				queue_free()
			elif event.keycode == KEY_F12:
				get_parent()._cycle_lineup()
			get_viewport().set_input_as_handled()

	func _exit_tree() -> void:
		get_tree().paused = false


const Battery := preload("res://game/enemies/battery/BatteryMarkerHelper.gd")
var _battery: Battery


class ChargePad extends Marker3D:
	var dwell := 0.0
	var rim: MeshInstance3D
	var badge := Label3D.new()
	var lamp := Battery.finish(Battery.GOLD,true)

	func _ready() -> void:
		rim = Lanes.ring(self,1.45,Battery.GOLD)
		Lanes.plate(self,Vector3.UP*0.026,Vector3(1.02,0.05,1.52),Battery.finish(Color("122036")))
		Lanes.plate(self,Vector3(0,0.04,-0.83),Vector3(0.41,0.05,0.16),lamp)
		for i in 3:
			Lanes.plate(self,Vector3(0,0.06,0.44-i*0.44),Vector3(0.82,0.04,0.32),lamp)
		badge.position.y = 0.65
		badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		badge.pixel_size = 0.005
		badge.font_size = 30
		add_child(badge)
		Battery.set_charged(self,false)

	func set_charged(value: bool) -> void:
		dwell = 0.0
		var tint := Battery.CYAN if value else Battery.GOLD
		rim.material_override.albedo_color = tint
		rim.material_override.emission = tint
		lamp.albedo_color = tint
		lamp.emission = tint
		badge.modulate = tint
		badge.text = ("◇ [CHARGED] " if value else "▲ [DRAINED] ") + name.get_slice("_",2)


func _battery_owner() -> Battery:
	if is_instance_valid(boss) and boss.enemy_type == "boss_vampire" and boss.hp > 0 and not boss.is_queued_for_deletion():
		return boss.get("markers")
	return _battery


func _battery_test(key: Key) -> void:
	if key == KEY_0:
		if is_instance_valid(_battery):
			var pad := _battery.get_nearest_node(player.global_position)
			if pad and pad.global_position.distance_to(player.global_position) <= 4.0:
				_recharge(pad)
				return
		$CombatHUD.toast("MOVE WITHIN 4 M OF A CHARGE PAD",1.2)
		return
	if key == KEY_7 and is_instance_valid(_battery):
		_battery.hide_meter()
		var room := _battery.get_parent()
		remove_child(room)
		room.queue_free()
		_battery = null
		if _restore_dummies and not _dummies_enabled and not is_instance_valid(_dust_room) and not is_instance_valid(_startup_room):
			_toggle_dummies()
		return
	if not is_instance_valid(_battery):
		if not is_instance_valid(_dust_room) and not is_instance_valid(_startup_room):
			_restore_dummies = _dummies_enabled
		if _dummies_enabled:
			_toggle_dummies()
		var room := Node3D.new()
		room.name = "BatteryChamber"
		add_child(room)
		_battery = Battery.new()
		room.add_child(_battery)
		var spots := [Vector3(-2.5,0,12.1),Vector3(-5,0,5),Vector3(5,0,5)]
		for i in 3:
			var pad := ChargePad.new()
			pad.name = "charge_node_%d" % (i+1)
			pad.position = spots[i]
			pad.add_to_group("charge_node")
			room.add_child(pad)
	if key == KEY_8:
		if factory.active_count()+3 > Factory.MAX_ACTIVE_ENEMIES:
			$CombatHUD.toast("NEED 3 OPEN SLOTS   /   [7] CLEAR")
			return
		for s: int in [-1,1,0]:
			var kind := "drain_wraith" if s else "brightness_beast"
			$Wave.add_child(factory.spawn(kind,Vector3(s*2.7,0,8.6) if s else Vector3(-1.9,0,4.1)))
	elif key == KEY_9:
		_spawn_boss("boss_vampire")
	if _battery_owner() == _battery:
		_battery.display()
	else:
		_battery.hide_meter()


func _recharge(pad: ChargePad) -> void:
	_battery_owner().activate(pad)
	pad.dwell = 0.6
	if not (is_instance_valid(boss) and boss.enemy_type == "boss_vampire" and boss.get("exposed_left") == 8.0):
		$CombatHUD.toast("◇ BATTERY +25%",0.9)


func _battery_tick(delta: float) -> void:
	if not is_instance_valid(_battery):
		return
	if _battery.monitoring:
		_battery.drain(delta)
	if not is_instance_valid(player) or player.combat.hp <= 0.0:
		return
	for pad in _battery.get_parent().get_children():
		if not pad is ChargePad:
			continue
		Battery.size_badge(pad.badge)
		if player.global_position.distance_to(pad.global_position) > 1.45:
			pad.dwell = 0.0
		elif pad.dwell < 0.6:
			pad.dwell += delta
			if pad.dwell >= 0.599999:
				_recharge(pad)


const Startup := preload("res://game/enemies/startup/StartupMarkerHelper.gd")
var _startup_room: Node3D
var _startup: Startup
var _arena_memory := false


class Terminal extends Marker3D:
	const Receiver := preload("res://game/combat/Hurtbox.gd")
	var markers: Startup
	var online := true
	var lamp := Startup.finish(Startup.AMBER, true)
	var label := Label3D.new()
	var receiver := Receiver.new()

	func _ready() -> void:
		var dark := Startup.finish(Startup.INK)
		var teal := Startup.finish(Startup.TEAL)
		Lanes.plate(self, Vector3(0,0.13,0), Vector3(1.25,0.26,1.25), dark)
		Lanes.plate(self, Vector3(0,0.63,0), Vector3(0.64,1.1,0.64), teal)
		Lanes.plate(self, Vector3(0,1.2,0), Vector3(1.21,0.22,1.21), dark)
		Lanes.plate(self, Vector3(0,1.37,0), Vector3(1.05,0.1,1.05), lamp)
		for s: int in [-1,1]:
			Lanes.plate(self, Vector3(s*0.14,1.72,0), Vector3(0.13,0.51,0.18), lamp, 36*s)
		label.position.y = 2.32
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 30
		label.pixel_size = 0.0045
		add_child(label)
		var collider := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.height = 1.9
		shape.radius = 0.64
		collider.shape = shape
		collider.position.y = 0.95
		receiver.add_child(collider)
		add_child(receiver)
		receiver.hit_received.connect(_strike)
		set_autostart_active(true)

	func _strike(hit: Hit) -> void:
		if online and is_instance_valid(hit.attacker) and hit.attacker.is_in_group("player"):
			markers.disable(self)
		else:
			hit.evaded = true

	func is_autostart_active() -> bool:
		return online

	func set_autostart_active(enabled: bool) -> void:
		online = enabled
		receiver.set_deferred("monitorable", enabled)
		lamp.albedo_color = Startup.AMBER if online else Startup.INK
		lamp.emission_enabled = online
		label.modulate = Startup.AMBER if online else Color("98adbd")
		label.text = "NODE %s\n" % name.get_slice("_", 2) + ("[▲ ON — DISABLE]" if online else "[■ OFF]")


func _startup_test(key: Key) -> void:
	if key == KEY_E:
		var nearest := _startup.get_nearest_active_node(player.global_position)
		if nearest and player.global_position.distance_to(nearest.global_position) <= 4.0:
			_startup.disable(nearest)
			if _arena_memory:
				_startup.display()
		else:
			$CombatHUD.toast("MOVE WITHIN 4 M OF AN ONLINE NODE", 1.1)
		return
	if key == KEY_4 and is_instance_valid(_startup_room):
		_arena_memory = false
		remove_child(_startup_room)
		_startup_room.queue_free()
		_startup_room = null
		_startup = null
		if _restore_dummies and not _dummies_enabled and not is_instance_valid(_dust_room) and not is_instance_valid(_battery):
			_toggle_dummies()
		return
	if not is_instance_valid(_startup_room):
		if not is_instance_valid(_dust_room) and not is_instance_valid(_battery):
			_restore_dummies = _dummies_enabled
		if _dummies_enabled:
			_toggle_dummies()
		_startup_room = Node3D.new()
		_startup_room.name = "StartupChamber"
		add_child(_startup_room)
		_startup = Startup.new()
		_startup_room.add_child(_startup)
		var spots := [Vector3(2.55,0,12.05), Vector3(-7,0,1), Vector3(7,0,1)]
		for i in 3:
			var terminal := Terminal.new()
			terminal.name = "autostart_node_%d" % (i+1)
			terminal.position = spots[i]
			terminal.markers = _startup
			terminal.add_to_group("autostart_node")
			_startup_room.add_child(terminal)
		_arena_memory = not get_tree().has_group("startup_hydras")
		if _arena_memory:
			_startup.display()
	if key == KEY_5:
		if factory.active_count() + 3 > Factory.MAX_ACTIVE_ENEMIES:
			$CombatHUD.toast("NEED 3 OPEN SLOTS   /   [7] CLEAR")
			return
		if not get_tree().has_group("startup_hydras"):
			_arena_memory = true
		for s: int in [-1, 1, 0]:
			var kind := "tray_hoarder" if s == 0 else "bloat_slime"
			$Wave.add_child(factory.spawn(kind, Vector3(s*2.2,0,7.0) if s else Vector3(-4.2,0,3.4)))
	elif key == KEY_6:
		_spawn_boss("boss_hydra")
		if is_instance_valid(boss) and boss.enemy_type == "boss_hydra":
			_arena_memory = false
			_startup.hide_meter()
	else:
		$CombatHUD.toast("STARTUP CHAMBER   /   SHIFT + E   DISABLE", 1.3)


func _startup_tick(delta: float) -> void:
	if not _arena_memory or not is_instance_valid(_startup):
		return
	if get_tree().has_group("startup_hydras"):
		_arena_memory = false
		return
	_startup.memory_pct = minf(100.0, _startup.memory_pct + _startup.get_memory_pressure()*delta)
	_startup.display()


const Dust := preload("res://game/enemies/dust/DustMarkerHelper.gd")
var _dust_room: Node3D
var _restore_dummies := false


class DustPile extends Marker3D:
	var mound := Node3D.new()
	var rim: MeshInstance3D
	var badge := Label3D.new()
	var animation: Tween

	func _ready() -> void:
		add_child(mound)
		var sand := Dust.finish(Dust.SAND)
		var grit := Dust.finish(Color("786552"))
		Dust.tuft(mound, Vector3(0,0.24,0), Vector3(1.57,0.94,1.31), sand)
		for i in 8:
			var a := TAU*i/8
			Dust.tuft(mound, Vector3(cos(a)*0.59,0.1,sin(a)*0.59), Vector3(0.83,0.54,0.73), sand if i%2 else grit)
		rim = Lanes.ring(self, 1.04, Dust.GOLD)
		badge.position.y = 0.95
		badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		badge.pixel_size = 0.006
		badge.font_size = 28
		add_child(badge)
		_display(true)

	func _display(full: bool) -> void:
		var tint := Dust.GOLD if full else Dust.CYAN
		rim.material_override.albedo_color = tint
		rim.material_override.emission = tint
		badge.modulate = tint
		badge.text = ("■ DUST " if full else "◇ CLEAR ") + name.get_slice("_", 2)
		if animation:
			animation.kill()
		animation = create_tween()
		animation.tween_property(mound, "scale:y", 1.0 if full else 0.035, 0.19)

	func clear_dust() -> void:
		_display(false)

	func regrow_dust() -> void:
		_display(true)


func _dust_test(key: Key) -> void:
	if key == KEY_1 and is_instance_valid(_dust_room):
		remove_child(_dust_room)
		_dust_room.queue_free()
		_dust_room = null
		if _restore_dummies and not _dummies_enabled and not is_instance_valid(_startup_room) and not is_instance_valid(_battery):
			_toggle_dummies()
		return
	if not is_instance_valid(_dust_room):
		if not is_instance_valid(_startup_room) and not is_instance_valid(_battery):
			_restore_dummies = _dummies_enabled
		if _dummies_enabled:
			_toggle_dummies()
		_dust_room = Node3D.new()
		_dust_room.name = "DustChamber"
		add_child(_dust_room)
		var spots := [Vector3(0,0,10), Vector3(-3,0,3), Vector3(3,0,3), Vector3(0,0,-3)]
		for i in 4:
			var pile := DustPile.new()
			pile.name = "dust_pile_%d" % (i+1)
			pile.position = spots[i]
			pile.add_to_group("dust_pile")
			_dust_room.add_child(pile)
	if key == KEY_2:
		if factory.active_count() + 3 > Factory.MAX_ACTIVE_ENEMIES:
			$CombatHUD.toast("NEED 3 OPEN SLOTS   /   [7] CLEAR")
			return
		for s: int in [-1, 1, 0]:
			var kind := "lint_golem" if s == 0 else "dust_bunny"
			var at := Vector3(s*2.4,0,5 if s else 3)
			$Wave.add_child(factory.spawn(kind, at))
	elif key == KEY_3:
		_spawn_boss("boss_clog")
	else:
		$CombatHUD.toast("DUST CHAMBER   /   %s  AIR BLAST" % Dust.input_label(), 1.4)


var _warmup_status := "[Del] Warm combat"
var _warming := false


func _warm_combat() -> void:
	if _warming:
		return
	_warming = true
	var report := await factory.run_map_warmup(self, "all")
	_warming = false
	_warmup_status = "[Del] Warm %.1f ms  /  %d units  %d materials  %d FX" % [
		report.duration_ms, report.enemies_warmed, report.materials_warmed, report.vfx_warmed]
	$CombatHUD.show_toast(_warmup_status)


var _lineup: Lineup


func _cycle_lineup() -> void:
	if not is_instance_valid(_lineup):
		_lineup = Lineup.new()
		add_child(_lineup)
	_lineup.advance(factory, player.get_node("VisualRoot").global_transform)


func _input(event: InputEvent) -> void:
	if $CombatHUD/Prompt.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.shift_pressed and event.keycode in [KEY_MINUS, KEY_EQUAL, KEY_UNDERSCORE, KEY_PLUS]:
			get_viewport().set_input_as_handled()
			_showdown_test(KEY_MINUS if event.keycode in [KEY_MINUS, KEY_UNDERSCORE] else KEY_EQUAL, true)
			return
		if event.shift_pressed and event.keycode in [KEY_7,KEY_8,KEY_9,KEY_0]:
			get_viewport().set_input_as_handled()
			_battery_test(event.keycode)
			return
		if event.shift_pressed and (event.keycode in [KEY_4, KEY_5, KEY_6] or (event.keycode == KEY_E and is_instance_valid(_startup_room))):
			get_viewport().set_input_as_handled()
			_startup_test(event.keycode)
			return
		if event.shift_pressed and event.keycode in [KEY_1, KEY_2, KEY_3]:
			get_viewport().set_input_as_handled()
			_dust_test(event.keycode)
			return
		match event.keycode:
			KEY_DELETE:
				get_viewport().set_input_as_handled()
				_warm_combat()
				return
			KEY_F12:
				_cycle_lineup()
				get_viewport().set_input_as_handled()
				return
			KEY_F11, KEY_SCROLLLOCK:
				_cycle_chips(event.shift_pressed)
				get_viewport().set_input_as_handled()
				return
			KEY_F9, KEY_QUOTELEFT:
				_toggle_showcase()
				get_viewport().set_input_as_handled()
				return
			KEY_F10, KEY_INSERT:
				$CombatHUD.typed_prompt(HUD_QUESTION)
				get_viewport().set_input_as_handled()
				return
	if event is InputEventKey and event.keycode == KEY_BACKSPACE and event.pressed and not event.echo:
		get_viewport().set_input_as_handled()
		_reload_arena.call_deferred()
		return
	if not is_instance_valid(player) or player.combat.hp <= 0.0:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_Z, KEY_X, KEY_C, KEY_V, KEY_F2, KEY_F3, KEY_Y, KEY_F4, KEY_F7, KEY_F8, KEY_I, KEY_COMMA:
				_power_test(event.keycode)
				get_viewport().set_input_as_handled()
			KEY_BRACKETLEFT, KEY_BRACKETRIGHT, KEY_PERIOD:
				_gpu_test(event.keycode)
				get_viewport().set_input_as_handled()
			KEY_SEMICOLON, KEY_APOSTROPHE, KEY_SLASH:
				_vault_test(event.keycode)
				get_viewport().set_input_as_handled()
			KEY_HOME, KEY_PAGEUP, KEY_PAGEDOWN, KEY_END:
				_thermal_test(event.keycode)
				get_viewport().set_input_as_handled()
			KEY_MINUS, KEY_EQUAL, KEY_BACKSLASH:
				_showdown_test(event.keycode)
				get_viewport().set_input_as_handled()
			KEY_P:
				player.combat.hold_block(false)
				$UpgradeOverlay.open(player.stats)
				get_viewport().set_input_as_handled()
			KEY_O: player.stats.add_data_shards(100)
			KEY_TAB, KEY_F1: $Debug.visible = not $Debug.visible
			KEY_G: player.stats.add_energy(50.0)
			KEY_B: _spawn_boss("boss_titan")
			KEY_N: _spawn_boss("boss_orchard")
			KEY_M: _spawn_boss("boss_overmind")
			KEY_L: _toggle_legacy()
			KEY_U: player.ai_link.set_forced_fallback(not player.ai_link.forced_fallback)
			KEY_0:
				_duel_mode = not _duel_mode
				for enemy in $Wave.get_children():
					if enemy is Saboteur:
						enemy.duel_mode = _duel_mode
				_notice = ""
			KEY_1, KEY_2, KEY_3, KEY_4: _spawn_enemy(TYPES[event.keycode - KEY_1])
			KEY_5:
				_clear_wave()
				for i in Factory.MAX_ACTIVE_ENEMIES:
					_spawn_enemy(TYPES[i % TYPES.size()])
			KEY_6:
				_order = (_order + 1) % ORDERS.size()
				for enemy in $Wave.get_children():
					enemy.apply_ai_intent(ORDERS[_order])
			KEY_7: _clear_wave()
			KEY_8:
				_tags = not _tags
				for enemy in $Wave.get_children():
					enemy.debug_tag = _tags
			KEY_H: _toggle_dummies()
			KEY_T:
				if _dummies_enabled:
					$SparringGuard.challenge(player.global_position)
			KEY_K: player.pivot.set_screen_shake_enabled(not player.pivot.screen_shake_enabled)
			KEY_9:
				var factions := Materials.PALETTES.keys()
				animator.faction_id = factions[(factions.find(animator.faction_id) + 1) % factions.size()]
				Materials.apply_faction(player.get_node("VisualRoot"), animator.faction_id)
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.15):
		input_mode = "Gamepad"
	elif event is InputEventKey or event is InputEventMouse:
		input_mode = "Keyboard/Mouse"


func _process(delta: float) -> void:
	if _showcase:
		_preview_left -= delta
		if _preview_left <= 0.0:
			_preview_modes()
	_prime_left = maxf(0.0, _prime_left - delta)
	if player.combat.hp <= 0.0:
		_prime_left = 0.0
	if player.powers.overdrive_active:
		_power_hint.text = "NPU OVERDRIVE   %.1f s" % player.powers._remaining
	elif _prime_left > 0.0:
		_power_hint.text = "[V] Activate Overdrive   %.1f s" % _prime_left
	else:
		_power_hint.text = "[F3] Prime  [V] Drive  [F9] HUD  [F10] Prompt  [F12] Lineup  [Tab] Info"
	if is_instance_valid(_dust_room):
		var air := "READY" if player.combat.air_remaining <= 0.0 else "%.1fs" % player.combat.air_remaining
		_power_hint.text = "[%s] Air Blast %s   [Shift+1] Piles   [Shift+2] Squad   [Shift+3] Clog" % [Dust.input_label(), air]
	if is_instance_valid(_startup_room):
		_power_hint.text = "[Shift+4] Nodes   [Shift+5] Squad   [Shift+6] Hydra   [Shift+E] Disable within 4 m"
	if is_instance_valid(_battery):
		_power_hint.text = "[Shift+7] Pads   [Shift+8] Squad   [Shift+9] Vampire   [Shift+0] Charge within 4 m"
	if is_instance_valid(_cpu_lanes):
		_power_hint.text = "[Y] Route   " + _power_hint.text
	if player.combat.stun > 0 and player.combat.interrupt_immunity > player.combat.INTERRUPT_GRACE:
		_power_hint.text = "INTERRUPTED  /  %.1f s" % player.combat.stun
	if is_instance_valid(boss) and boss.enemy_type in ["boss_bottleneck", "boss_frame_dropper", "boss_mirror", "boss_cloud_core", "boss_thermal", "boss_clog", "boss_hydra", "boss_vampire"] and boss.hp > 0:
		$CombatHUD.title.text = boss.enemy_def.display_name
	_sync_banner = maxf(0.0, _sync_banner - delta)
	if not $Debug.visible:
		return
	var c := player.combat
	var pos := player.global_position
	readout.text = "AEGIS   /   COMBAT     %d FPS   %s\nXYZ  %.1f  %.1f  %.1f    %.1f m/s" % [
		Engine.get_frames_per_second(), input_mode, pos.x, pos.y, pos.z,
		Vector2(player.velocity.x, player.velocity.z).length()]
	readout.text += "\nHP: %.0f / %.0f   Stamina %.0f   Energy %.0f" % [c.hp, c.max_hp, c.stamina, player.stats.energy]
	readout.text += "\n%s   %s   Combo %d   Shake %s" % [animator.get_current_state(), animator.faction_id,
		c.combo_step, "ON" if player.pivot.screen_shake_enabled else "OFF"]
	readout.text += "\nBlock %s   Dodge %s   Cooldown %.2fs" % [
		"ON" if c.hurtbox.is_blocking else "OFF", "INVULNERABLE" if c.action == c.Action.DODGE else "OFF", c.cooldown]
	readout.text += "\nLast hit   " + _last_hit
	var stats := player.stats
	readout.text += "\n[F11] Chip preset   [Shift+F11] Restore owned"
	readout.text += "\n" + ("OWNED" if stats.chip_preview < 0 else "PREVIEW %d" % stats.chip_preview)
	for id in stats.VALID_CHIPS:
		readout.text += "  %s %d" % [id.replace("_", " "), stats.get_chip_tier(id)]
	var rewards := stats.get_unlocked_reward_chips()
	readout.text += "\nRewards   " + ("NONE" if rewards.is_empty() else ", ".join(rewards).replace("_"," ").to_upper())
	readout.text += "\n" + $CombatHUD.neural_debug()
	var last := c.last_perfect_dodge_ms
	readout.text += "\nPerfect Dodge   " + ("—" if last < 0 else "%.1fs ago" % ((Time.get_ticks_msec() - last) * 0.001))
	readout.text += "\nClick to capture | Esc release | Shift sprint | J jump"
	readout.text += "\n[F/MMB] Lock-On   [P] Upgrades   [O] +100 Shards"
	readout.text += "\n[Backspace] Reload arena"
	readout.text += "\nLMB/X light | RMB/Y heavy | Space/A dodge | Q/LB block"
	readout.text += "\nT guard swing | H dummies | K shake | 9 faction"
	readout.text += "\nEnemies %d / 8   Intent %s   %s" % [
		factory.active_count(), ORDERS[_order] if _order >= 0 else "auto", _notice]
	var counts := [0, 0, 0, 0]
	for enemy in $Wave.get_children():
		if enemy.is_in_group("enemies") and not enemy.is_queued_for_deletion() and enemy.enemy_type in TYPES:
			counts[TYPES.find(enemy.enemy_type)] += 1
	readout.text += "\n1 Drone ×%d | 2 Vanguard ×%d | 3 Titan ×%d | 4 Saboteur ×%d" % counts
	readout.text += "\n5 Mixed wave | 6 Intent | 7 Clear | 8 Tags"
	readout.text += "\n0 Saboteur mode   %s" % ("DUEL" if _duel_mode else "OBJECTIVE")
	var panel: Label = $Debug/Encounter
	panel.text = "B Titan   |   N Orchard   |   M Overmind   |   L LEGACY"
	var powers := player.powers
	var drive := "USED" if powers.overdrive_used_this_fight else "OFF"
	if powers.overdrive_active:
		drive = "%.1fs" % powers._remaining
	elif powers.can_trigger_overdrive(c.hp, c.max_hp, player.stats.energy, player.stats.max_energy):
		drive = "READY"
	panel.text += "\nPower %s   Overdrive %s   Unlocked %s" % [
		powers.current.to_upper(), drive, ", ".join(powers.available()).to_upper()]
	panel.text += "\nZ CPU | X GPU | C NPU | V Overdrive\nF2 Toggle unlocks | F3 Prime Overdrive"
	panel.text += "\nF4 Lanes | F7/I Squad | F8 or [,] Boss | Y Route"
	panel.text += "\nGPU   [ Rig   |   ] Squad   |   . Frame Dropper"
	panel.text += "\nNPU   ; Vault   |   ' Squad   |   / The Mirror"
	panel.text += "\nF9 / Backquote   HUD preview   |   F10 / Insert   Prompt"
	panel.text += "\nTHERMAL   Home Rig | PgUp Squad | PgDn Boss | End Fan"
	panel.text += "\nFINAL   - Rig   |   = Duo   |   \\ Cloud Core"
	if is_instance_valid(boss) and boss.enemy_type == "boss_mirror":
		panel.text += "\nF2 unlock   G energy   C Neural Sense"
	var link := player.ai_link
	var mode := "LIVE (%.1f ms)" % link.last_rtt_ms if link.is_service_online else "FALLBACK (Local)"
	var probs := link.last_predicted_probs
	var top := "—"
	if not probs.is_empty() and probs.max() > 0.0:
		top = link.ACTIONS[probs.find(probs.max())]
	panel.text += "\nShift+- Ghost   Shift+= Trio   \\ Cloud Core"
	panel.text += "\nStartup: Shift+4 Nodes   Shift+5 Squad   Shift+6 Hydra   Shift+E Disable"
	panel.text += "\nDust: Shift+1 Piles   Shift+2 Squad   Shift+3 Clog   %s Blast" % Dust.input_label()
	panel.text += "\n%s   %.1f MiB   %d prims" % [_warmup_status,
		OS.get_static_memory_usage() / 1048576.0, get_viewport().get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)]
	panel.text += "\nAI Link: %s  |  U %s" % [mode, "Resume UDP" if link.forced_fallback else "Force local"]
	panel.text += "\nLast %s  Top %s  TX/RX %d/%d" % [
		link.recent_actions(6), top, link.packets_sent, link.packets_received]
	if is_instance_valid(boss) and not boss.is_queued_for_deletion():
		var status := boss.move_name if boss.move_name != "" else boss.get_state_name()
		if boss.transition > 0.0:
			status = "SHOCKWAVE"
		elif boss.state == Enemy.State.ATTACK and not boss.striking:
			status += "   %.2fs" % maxf(0.0,boss.strike_delay-boss.elapsed)
		panel.text += "\n%s   %d / %d HP   PHASE %d\n%s" % [
			boss.enemy_type.trim_prefix("boss_").to_upper(), ceili(boss.hp), int(boss.max_hp), boss.phase, status]
	if is_instance_valid(ally):
		panel.text += "\nLEGACY   %d / %d HP   %s" % [ceili(ally.hp), int(ally.max_hp), ally.get_state_name()]
		if ally.bashing:
			panel.text += "   Aegis Shield Bash"
	if _sync_banner > 0.0:
		panel.text += "\nLEGACY: Guardian Sync +30 HP / +20 Energy"
	if c.hp <= 0.0:
		readout.text += "\nRebooting…"
