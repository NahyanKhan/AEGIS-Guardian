extends CanvasLayer

const Controller := preload("res://game/player/PlayerController.gd")
const Boss := preload("res://game/enemies/BossBase.gd")
const Legacy := preload("res://game/allies/AllyLegacy.gd")
const CYAN := Color("00c7fd")
const MINT := Color("46f1c2")
const GOLD := Color("ffc669")
const TEXT := Color("ecfaff")
const MUTED := Color("a4bfcd")
const INK := Color("071624ed")
const ACTIONS := ["IDLE", "LIGHT COMBO", "HEAVY", "DODGE", "BLOCK", "ARC SURGE"]
const TITLES := {
	"boss_titan": ["TITAN  —  SIEGE JUGGERNAUT", Color("a0ed44")],
	"boss_orchard": ["ORCHARD  —  CYBER-VALKYRIE", Color("ff5476")],
	"boss_overmind": ["OVERMIND  —  SOVEREIGN", Color("d789ff")]
}

@onready var layout: Control = $Layout
var player: Controller
var _boss: Boss
var _ally: Legacy
var vitals: Panel
var hp: ProgressBar
var trail: ProgressBar
var stamina: ProgressBar
var energy: ProgressBar
var health_text: Label
var stamina_text: Label
var energy_text: Label
var ready_text: Label
var encounter: Panel
var title: Label
var phase: Label
var boss_hp: ProgressBar
var companion: Panel
var ally_hp: ProgressBar
var ally_state: Label
var network: Panel
var connection: Label
var prediction: Label
var toast: Panel
var banner: Label
var fade: Tween
const POOL_SIZE := 16
const LIFETIME := 0.65
var numbers: Array[Label] = []
var _ages := PackedFloat32Array()
var _origins := PackedVector3Array()
var _slot := 0
var shards: Label
var reboot_bar: ProgressBar
var countdown: Label


func _style(color: Color, radius := 3) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(radius)
	return box


func _panel(id: String, anchor: Vector2, rect: Rect2, accent: Color) -> Panel:
	var panel := Panel.new()
	panel.name = id
	layout.add_child(panel)
	panel.anchor_left = anchor.x
	panel.anchor_right = anchor.x
	panel.anchor_top = anchor.y
	panel.anchor_bottom = anchor.y
	panel.size = rect.size
	panel.position = layout.size * anchor + rect.position
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := _style(INK, 8)
	box.border_color = accent
	box.border_width_left = 4
	box.corner_radius_top_left = 1
	box.corner_radius_bottom_left = 1
	panel.add_theme_stylebox_override("panel", box)
	return panel


func _label(parent: Control, value: String, rect: Rect2, font_size: int, tint: Color, alignment := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var label := Label.new()
	parent.add_child(label)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.position = rect.position
	label.size = rect.size
	label.text = value
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.horizontal_alignment = alignment
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	return label


func _bar(parent: Control, rect: Rect2, tint: Color, clear := false) -> ProgressBar:
	var bar := ProgressBar.new()
	parent.add_child(bar)
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.max_value = 1.0
	bar.step = 0.0
	bar.add_theme_stylebox_override("background", _style(Color.TRANSPARENT if clear else Color("243e51"), 2))
	bar.add_theme_stylebox_override("fill", _style(tint, 2))
	bar.position = rect.position
	bar.size = rect.size
	return bar


func _ready() -> void:
	var recovery := Panel.new()
	recovery.name = "Recovery"
	$Offline.add_child(recovery)
	recovery.mouse_filter = Control.MOUSE_FILTER_IGNORE
	recovery.size = Vector2(600,144)
	recovery.add_theme_stylebox_override("panel", _style(INK, 10))
	_label(recovery, "AEGIS CHASSIS OFFLINE", Rect2(0,15,600,36), 26, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	countdown = _label(recovery, "", Rect2(0,58,600,30), 18, CYAN, HORIZONTAL_ALIGNMENT_CENTER)
	reboot_bar = _bar(recovery, Rect2(46,105,508,10), CYAN)
	_ages.resize(POOL_SIZE)
	_ages.fill(LIFETIME)
	_origins.resize(POOL_SIZE)
	for i in POOL_SIZE:
		var label := _label($Numbers, "", Rect2(0,0,140,34), 22, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
		label.add_theme_constant_override("outline_size", 6)
		label.add_theme_color_override("font_outline_color", Color("02101cef"))
		label.hide()
		numbers.append(label)
	_resize()
	get_viewport().size_changed.connect(_resize)
	vitals = _panel("Vitals", Vector2.ZERO, Rect2(32,28,350,173), CYAN)
	_label(vitals, "AEGIS", Rect2(20,7,120,32), 23, TEXT)
	health_text = _label(vitals, "", Rect2(140,8,190,30), 18, MINT, HORIZONTAL_ALIGNMENT_RIGHT)
	trail = _bar(vitals, Rect2(20,44,310,13), Color("ff785f"))
	hp = _bar(vitals, Rect2(20,44,310,13), MINT, true)
	_label(vitals, "STAMINA", Rect2(20,66,90,22), 13, MUTED)
	stamina = _bar(vitals, Rect2(105,74,175,7), GOLD)
	stamina_text = _label(vitals, "", Rect2(283,66,47,22), 14, TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
	_label(vitals, "ENERGY", Rect2(20,94,90,22), 13, MUTED)
	energy = _bar(vitals, Rect2(105,101,175,9), CYAN)
	var glow := energy.get_theme_stylebox("fill") as StyleBoxFlat
	glow.shadow_color = Color(CYAN, 0.4)
	glow.shadow_size = 4
	energy_text = _label(vitals, "", Rect2(283,94,47,22), 14, TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
	ready_text = _label(vitals, "", Rect2(20,127,310,32), 15, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	ready_text.add_theme_stylebox_override("normal", _style(Color("12384d")))
	var wallet := _panel("Wallet", Vector2.ZERO, Rect2(32,209,350,32), GOLD)
	shards = _label(wallet, "", Rect2(20,0,310,32), 15, GOLD)
	encounter = _panel("Boss", Vector2(0.5,0), Rect2(-302,28,604,76), Color("566789"))
	title = _label(encounter, "", Rect2(20,9,426,30), 19, TEXT)
	phase = _label(encounter, "", Rect2(474,11,110,26), 15, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	phase.add_theme_stylebox_override("normal", _style(Color("213348")))
	boss_hp = _bar(encounter, Rect2(20,48,564,11), TEXT)
	companion = _panel("Legacy", Vector2(0,1), Rect2(32,-99,310,68), GOLD)
	_label(companion, "LEGACY", Rect2(20,8,90,28), 17, GOLD)
	ally_state = _label(companion, "", Rect2(110,8,180,28), 14, TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
	ally_hp = _bar(companion, Rect2(20,43,270,8), CYAN)
	network = _panel("Adaptation", Vector2(1,0), Rect2(-362,28,330,81), CYAN)
	connection = _label(network, "", Rect2(18,9,120,26), 15, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	connection.add_theme_stylebox_override("normal", _style(Color("153448"), 12))
	prediction = _label(network, "", Rect2(20,41,300,26), 15, TEXT)
	toast = _panel("Callout", Vector2(0.5,1), Rect2(-219,-135,438,50), CYAN)
	banner = _label(toast, "", Rect2(0,0,438,50), 18, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	toast.hide()
	_process(0.0)


func _resize() -> void:
	var viewport := get_viewport().get_visible_rect().size
	var factor := maxf(0.01, minf(viewport.x / 1600.0, viewport.y / 900.0))
	layout.scale = Vector2.ONE * factor
	layout.size = viewport / factor
	$Offline/Recovery.scale = layout.scale
	$Offline/Recovery.position = (viewport - $Offline/Recovery.size * factor) * 0.5
	for label in numbers:
		label.scale = layout.scale


func show_toast(text: String) -> void:
	if fade and fade.is_valid():
		fade.kill()
	banner.text = text
	toast.show()
	toast.modulate.a = 1.0
	fade = create_tween()
	fade.tween_property(toast, "modulate:a", 0.0, 0.4).set_delay(1.6)
	fade.tween_callback(toast.hide)


func bind_player(body: Controller) -> void:
	if is_instance_valid(player) and is_instance_valid(player.combat) and player.combat.surge_released.is_connected(_surge):
		player.combat.surge_released.disconnect(_surge)
		player.combat.feedback.disconnect(show_number)
	player = body if is_instance_valid(body) and body.is_node_ready() and body.is_inside_tree() else null
	if player:
		player.combat.surge_released.connect(_surge)
		player.combat.feedback.connect(show_number)
		trail.value = player.combat.hp / player.combat.max_hp


func _exit_tree() -> void:
	bind_player(null)
	_bind_encounter(null, null)
	if fade and fade.is_valid():
		fade.kill()


func _surge(_radius: float) -> void:
	show_toast("AEGIS ARC SURGE!")


func _phase_changed(_id: String, number: int) -> void:
	show_toast("BOSS PHASE %d" % number)


func _guardian_sync() -> void:
	show_toast("LEGACY: GUARDIAN SYNC +30 HP")


func _process(delta: float) -> void:
	if not is_instance_valid(player) or not player.is_inside_tree() or player.is_queued_for_deletion():
		bind_player(null)
		var body := get_tree().get_first_node_in_group("player") as Controller
		if body and body.is_node_ready() and not body.is_queued_for_deletion():
			bind_player(body)
	vitals.visible = is_instance_valid(player) and player.is_inside_tree() and not player.is_queued_for_deletion()
	network.visible = vitals.visible
	$Layout/Wallet.visible = vitals.visible
	$Offline.visible = vitals.visible and player.combat.reboot_left > 0
	$Reticle.visible = false
	if vitals.visible:
		_update_player(delta)
	_update_feedback(delta)
	_update_encounter()


func show_number(at: Vector3, amount: float, kind: String) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera or camera.is_position_behind(at):
		return
	var label := numbers[_slot]
	_ages[_slot] = 0.0
	_origins[_slot] = at
	_slot = (_slot + 1) % POOL_SIZE
	label.text = str(roundi(amount))
	label.modulate = Color.WHITE
	match kind:
		"break", "critical":
			label.modulate = GOLD
			label.text += " BREAK!" if kind == "break" else "!"
		"blocked": label.modulate = MUTED
		"taken":
			label.modulate = Color("ff797e")
			label.text = "-" + label.text
		"heal":
			label.modulate = MINT
			label.text = "+" + label.text + " HP"


func _update_feedback(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var target := player.locked_target if vitals.visible else null
	if camera and is_instance_valid(target) and target.is_inside_tree() and target.hp > 0:
		var chest := target.global_position + Vector3.UP * 1.3
		if not camera.is_position_behind(chest):
			$Reticle.position = camera.unproject_position(chest)
			$Reticle.scale = layout.scale * (1.0 + 0.12 * sin(Time.get_ticks_msec() * 0.007))
			$Reticle.show()
	for i in POOL_SIZE:
		if _ages[i] >= LIFETIME:
			continue
		_ages[i] += delta
		var label := numbers[i]
		if not camera or _ages[i] >= LIFETIME or camera.is_position_behind(_origins[i]):
			label.hide()
			continue
		var t := _ages[i] / LIFETIME
		label.position = camera.unproject_position(_origins[i]) - label.size * label.scale * 0.5
		label.position += Vector2((i % 3 - 1) * 23, -36.0 * t)
		label.modulate.a = clampf((1.0 - t) * 2.0, 0, 1)
		label.show()


func _update_player(delta: float) -> void:
	var combat := player.combat
	var stats := player.stats
	shards.text = "%d DATA SHARDS    /    [P] UPGRADE" % stats.data_shards
	if $Offline.visible:
		countdown.text = "SYSTEM REBOOTING...    %.1f s" % combat.reboot_left
		reboot_bar.value = 1.0 - combat.reboot_left / combat.REBOOT_TIME
	hp.value = combat.hp / combat.max_hp
	trail.value = maxf(hp.value, lerpf(trail.value, hp.value, 1.0 - exp(-4.0 * delta)))
	stamina.value = combat.stamina / combat.max_stamina
	energy.value = stats.energy / stats.max_energy
	health_text.text = "%d / %d HP" % [ceili(combat.hp), combat.max_hp]
	stamina_text.text = str(ceili(combat.stamina))
	energy_text.text = str(floori(stats.energy))
	ready_text.modulate = MUTED
	if combat.special_remaining > 0.0:
		ready_text.text = "ARC SURGE    /    %.1f s" % (ceilf(combat.special_remaining * 10.0) / 10.0)
	elif stats.energy >= combat.special_cost and combat.hp > 0:
		ready_text.text = "SPECIAL READY   [E / RB]"
		ready_text.modulate = CYAN.lerp(TEXT, 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.005))
	else:
		ready_text.text = "ARC SURGE    /    %d ENERGY" % combat.special_cost
	var link := player.ai_link
	connection.text = "AI: LIVE" if link.is_service_online else "AI: LOCAL"
	connection.modulate = MINT if link.is_service_online else GOLD
	var probs := link.last_predicted_probs
	if probs.size() == ACTIONS.size() and probs.max() > 0.0:
		prediction.text = "ADAPTING TO: %s  %d%%" % [ACTIONS[probs.find(probs.max())], roundi(probs.max() * 100)]
	else:
		prediction.text = "READING COMBAT PATTERNS…"


func _bind_encounter(boss: Boss, ally: Legacy) -> void:
	if not is_instance_valid(_boss) or _boss != boss:
		if is_instance_valid(_boss) and _boss.boss_phase_changed.is_connected(_phase_changed):
			_boss.boss_phase_changed.disconnect(_phase_changed)
		_boss = boss
		if boss:
			boss.boss_phase_changed.connect(_phase_changed)
			var info: Array = TITLES.get(boss.enemy_type, [boss.enemy_type.to_upper(), CYAN])
			title.text = info[0]
			phase.modulate = info[1]
			boss_hp.get_theme_stylebox("fill").bg_color = info[1]
	if not is_instance_valid(_ally) or _ally != ally:
		if is_instance_valid(_ally) and _ally.guardian_sync.is_connected(_guardian_sync):
			_ally.guardian_sync.disconnect(_guardian_sync)
		_ally = ally
		if ally:
			ally.guardian_sync.connect(_guardian_sync)


func _update_encounter() -> void:
	var boss: Boss
	for node in get_tree().get_nodes_in_group("enemies"):
		if node is Boss and node.hp > 0 and not node.is_queued_for_deletion():
			boss = node
			break
	var ally := get_tree().get_first_node_in_group("allies") as Legacy
	if ally and ally.is_queued_for_deletion():
		ally = null
	_bind_encounter(boss, ally)
	encounter.visible = boss != null
	if boss:
		phase.text = "PHASE %d" % boss.phase
		boss_hp.value = boss.hp / boss.max_hp
	companion.visible = ally != null
	if companion.visible:
		ally_hp.value = ally.hp / ally.max_hp
		ally_state.text = "ENGAGING" if is_instance_valid(ally.target) else "FOLLOWING"
		if ally.hp <= 0:
			ally_state.text = "REBOOTING…"
