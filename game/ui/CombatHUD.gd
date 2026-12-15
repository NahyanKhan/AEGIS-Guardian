extends CanvasLayer

signal typed_prompt_submitted(question: String, answer: String)

@onready var _answer: LineEdit = $Prompt/Center/Card/Form/Answer
var _question := ""
var _previous_mouse := Input.MOUSE_MODE_VISIBLE
var _meters := {}
var _prompt_player: Controller
var _was_locked := false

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
var _callout: Panel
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


const Enemy := preload("res://game/enemies/EnemyBase.gd")
const BADGES := {
	"block": ["[■] BLOCK", Color("64edff")],
	"dodge_back": ["[◄] EVADE", Color("ffca76")],
	"heavy_punish": ["[▲] HEAVY", Color("ff9763")],
	"guard_break": ["[✦] BREAK", Color("ff749c")],
	"keep_distance": ["[↔] ZONE", Color("c7a2ff")],
	"rush": ["[»] RUSH", Color("ff8eef")]
}
@export var neural_sense_range := 20.0
@export_range(1, 8) var max_neural_sense_targets := 8
const BADGE_CAP := 8
var _badges: Array[Label] = []
var _targets: Array[Enemy] = []
var _points := PackedVector2Array()
var _distances := PackedFloat64Array()
var _sense_pill: Label
var _tracked := 0


const Powers := preload("res://game/autoload/PowerMode.gd")
const Config := preload("res://game/powers/PowerModeConfig.gd")
const GLYPHS := ["■", "◆", "▲"]
const STATUS := ["LOCKED", "STANDBY", "ACTIVE"]
@onready var _power: Control = $Layout/PowerModes
var _slots: Array[Panel] = []
var _drive: Panel
var _drive_label: Label
var _drive_bar: ProgressBar
var _mock := false
var _unlocked: Array[String] = []
var _mode := "none"
var _ready_mock := false
var _remaining_mock := 0.0
var _combo: Label


func _build_power() -> void:
	for i in Config.COMPONENTS.size():
		var slot := Panel.new()
		slot.name = Config.COMPONENTS[i].to_upper()
		_power.add_child(slot)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.position.x = i * 119
		slot.size = Vector2(112, 62)
		var skin := _style(INK, 7)
		slot.add_theme_stylebox_override("panel", skin)
		_label(slot, "[%s] %d %s" % [GLYPHS[i], i+1, slot.name], Rect2(3,5,106,24), 15, TEXT, HORIZONTAL_ALIGNMENT_CENTER).name = "Mode"
		_label(slot, "", Rect2(9,32,94,22), 12, TEXT, HORIZONTAL_ALIGNMENT_CENTER).name = "State"
		_slots.append(slot)
	_drive = _panel("Overdrive", Vector2(0,1), Rect2(32,-147,350,46), GOLD)
	_drive_label = _label(_drive, "", Rect2(6,4,338,26), 15, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	_drive_bar = _bar(_drive, Rect2(16,33,318,5), GOLD)
	_drive_bar.max_value = Config.OVERDRIVE_SECONDS
	_drive.hide()


func set_power_mode_mock(unlocked: Array[String], active_mode: String, overdrive_ready: bool = false, overdrive_remaining: float = 0.0) -> void:
	_mock = true
	_unlocked.assign(unlocked)
	_mode = active_mode
	_ready_mock = overdrive_ready
	_remaining_mock = clampf(overdrive_remaining, 0.0, Config.OVERDRIVE_SECONDS)
	if is_node_ready():
		_update_power(0.0)


func clear_power_mode_mock() -> void:
	_mock = false
	if is_node_ready():
		_update_power(0.0)


func _slot_state(i: int, state: int, disrupted := 0.0) -> void:
	var slot := _slots[i]
	var badge: Label = slot.get_node("State")
	var caption: String = "[DISRUPTED %.1fs]" % disrupted if disrupted > 0.0 else STATUS[state]
	if badge.text == caption:
		return
	var tint: Color = Config.COLORS[Config.COMPONENTS[i]]
	var skin := slot.get_theme_stylebox("panel") as StyleBoxFlat
	skin.border_color = Color("456073") if state == 0 else tint
	skin.set_border_width_all(2 if state == 2 else 1)
	skin.bg_color = INK.lerp(tint, 0.27) if state == 2 else INK
	slot.get_node("Mode").modulate = MUTED if state == 0 else TEXT
	badge.text = caption
	badge.add_theme_font_size_override("font_size", 9 if disrupted > 0.0 else 12)
	badge.add_theme_color_override("font_color", Color("ffcb68") if disrupted > 0.0 else Color("071624") if state == 2 else MUTED if state == 0 else TEXT)
	badge.add_theme_stylebox_override("normal", _style(tint.lightened(0.38) if state == 2 else Color("13293d"), 4))


func _update_power(delta: float) -> void:
	var source := player.powers if vitals.visible else get_node_or_null("/root/PowerMode") as Powers
	_power.visible = _mock or is_instance_valid(source)
	if not _power.visible:
		_drive.hide()
		return
	# Read the same countdown as gameplay so rebinds, pauses and late joins stay in sync.
	var unlocked := _unlocked
	var mode := _mode
	var ready_now := _ready_mock
	var left := 0.0
	if _mock:
		_remaining_mock = maxf(0.0, _remaining_mock - delta)
		left = _remaining_mock
	else:
		unlocked = source.available()
		mode = source.current
		left = source._remaining if source.overdrive_active else 0.0
		var stats := source.stats
		ready_now = is_instance_valid(stats) and source.can_trigger_overdrive(stats.hp, stats.max_hp, stats.energy, stats.max_energy)
	var lock := source.get_mode_disable_remaining() if is_instance_valid(source) else 0.0
	for i in _slots.size():
		var id := Config.COMPONENTS[i]
		_slot_state(i, 0 if lock > 0.0 else 2 if left > 0.0 else 0 if id not in unlocked else 2 if mode == id else 1, lock)
	_drive.visible = ready_now or left > 0.0
	if _drive.visible:
		_drive_label.text = "[⚡] OVERDRIVE: %.1fs" % (ceilf(left*10)/10) if left > 0 else "[⚡] NPU OVERDRIVE READY"
		_drive_label.modulate = TEXT if left > 0 else GOLD.lerp(TEXT, 0.5 + 0.5*sin(Time.get_ticks_msec()*0.006))
		_drive_bar.value = left if left > 0 else Config.OVERDRIVE_SECONDS


func _build_sense() -> void:
	_sense_pill = _label(layout, "[▲] NEURAL SENSE ACTIVE", Rect2(0,0,370,32), 14, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	_sense_pill.name = "NeuralPill"
	_sense_pill.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_sense_pill.position = Vector2(layout.size.x - 402,119)
	_sense_pill.add_theme_stylebox_override("normal", _style(Color("10334a"), 12))
	_sense_pill.hide()
	_targets.resize(BADGE_CAP)
	_points.resize(BADGE_CAP)
	_distances.resize(BADGE_CAP)
	var skin := _style(INK, 7)
	skin.border_color = Color("6288a4")
	skin.set_border_width_all(1)
	for i in BADGE_CAP:
		var badge := _label($NeuralSense, "", Rect2(0,0,108,28), 15, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
		badge.add_theme_stylebox_override("normal", skin)
		badge.hide()
		_badges.append(badge)


func _sense_intent(enemy: Enemy) -> String:
	var prediction := player.ai_link.get_enemy_predicted_intent(enemy.eid)
	if not prediction.is_empty():
		return prediction.intent
	if enemy.pending in BADGES:
		return enemy.pending
	if enemy.intent in BADGES:
		return enemy.intent
	match enemy.state:
		Enemy.State.BLOCK: return "block"
		Enemy.State.DODGE: return "dodge_back"
		Enemy.State.RETREAT: return "keep_distance"
		Enemy.State.ATTACK: return "heavy_punish" if enemy.heavy else "rush"
	var response := player.ai_link.get_top_predicted_intent()
	return response if response in BADGES else "rush"


func _update_sense(camera: Camera3D) -> void:
	var active := vitals.visible and player.combat.hp > 0 and is_instance_valid(player.powers) and player.powers.is_neural_sense_active()
	$DodgeTint.visible = vitals.visible and player.combat.perfect_dodge_active()
	if not active and not _sense_pill.visible:
		return
	_sense_pill.visible = active
	var previous := _tracked
	_tracked = 0
	if active and camera:
		var limit := mini(clampi(max_neural_sense_targets, 1, BADGE_CAP), player.powers.get_neural_sense_max_targets())
		var screen := get_viewport().get_visible_rect()
		for node in get_tree().get_nodes_in_group("enemies"):
			if not node is Enemy or node.is_queued_for_deletion() or not node.is_node_ready():
				continue
			var enemy := node as Enemy
			if enemy.hp <= 0 or enemy.state == Enemy.State.REBOOTING or not enemy.is_visible_in_tree():
				continue
			var dist := player.global_position.distance_squared_to(enemy.global_position)
			if dist > neural_sense_range * neural_sense_range:
				continue
			var at := enemy.tag.global_position + Vector3.UP * 0.22
			if camera.is_position_behind(at):
				continue
			var point := camera.unproject_position(at)
			if not screen.has_point(point):
				continue
			# Insert into a fixed nearest-first list, dropping the farthest.
			var slot := _tracked
			while slot > 0 and dist < _distances[slot - 1]:
				if slot < limit:
					_targets[slot] = _targets[slot - 1]
					_points[slot] = _points[slot - 1]
					_distances[slot] = _distances[slot - 1]
				slot -= 1
			if slot < limit:
				_targets[slot] = enemy
				_points[slot] = point
				_distances[slot] = dist
				_tracked = mini(_tracked + 1, limit)
		for i in _tracked:
			var badge := _badges[i]
			var info: Array = BADGES[_sense_intent(_targets[i])]
			if badge.text != info[0]:
				badge.text = info[0]
				badge.add_theme_color_override("font_color", info[1])
			badge.scale = layout.scale
			var size_px := badge.size * badge.scale
			var pos := _points[i] - size_px * Vector2(0.5, 1.0)
			for j in range(i - 1, -1, -1):
				var other := _badges[j].position
				if absf(pos.x - other.x) < size_px.x and absf(pos.y - other.y) < size_px.y:
					pos.y = other.y - size_px.y - 2
			badge.position = pos.clamp(Vector2.ZERO, screen.size - size_px).round()
			badge.show()
	for i in range(_tracked, previous):
		_badges[i].hide()
		_targets[i] = null


func neural_debug() -> String:
	var text := "Neural Sense OFF"
	if _sense_pill.visible:
		text = "Neural Sense ON   /   %d tracked" % _tracked
		for i in _tracked:
			if is_instance_valid(_targets[i]):
				text += ("\n" if i % 3 == 0 else "   ") + "%d %s" % [_targets[i].eid, _badges[i].text]
	return text


func _perfect_dodge(_attacker: Node) -> void:
	show_toast("NEURAL PERFECT DODGE!")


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
	var card := _style(INK, 12)
	card.set_content_margin_all(28)
	card.set_border_width_all(2)
	card.border_width_top = 4
	var heading: Label = $Prompt/Center/Card/Form/Question
	var bold := FontVariation.new()
	bold.base_font = heading.get_theme_font("font")
	bold.variation_embolden = 0.65
	heading.add_theme_font_override("font", bold)
	for key in ["normal", "focus"]:
		var field := _style(Color("102637"), 6)
		field.set_content_margin_all(10)
		field.border_color = CYAN if key == "focus" else Color("466779")
		field.set_border_width_all(2)
		_answer.add_theme_stylebox_override(key, field)
	_answer.add_theme_color_override("font_placeholder_color", MUTED)
	card.border_color = CYAN
	$Prompt/Center/Card.add_theme_stylebox_override("panel", card)
	var submit: Button = $Prompt/Center/Card/Form/Submit
	submit.add_theme_stylebox_override("normal", _style(Color("086184"), 6))
	submit.add_theme_stylebox_override("hover", _style(Color("087da6"), 6))
	submit.pressed.connect(_submit_prompt)
	_answer.text_submitted.connect(func(_text: String): _submit_prompt())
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
	shards = _label(wallet, "", Rect2(14,0,232,32), 14, GOLD)
	_combo = _label(wallet, "", Rect2(246,0,94,32), 13, TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
	encounter = _panel("Boss", Vector2(0.5,0), Rect2(-302,28,604,76), Color("566789"))
	title = _label(encounter, "", Rect2(20,9,426,30), 19, TEXT)
	phase = _label(encounter, "", Rect2(474,11,110,26), 15, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	phase.add_theme_stylebox_override("normal", _style(Color("213348")))
	boss_hp = _bar(encounter, Rect2(20,48,564,11), TEXT)
	companion = _panel("Legacy", Vector2(0,1), Rect2(32,-225,310,68), GOLD)
	_label(companion, "LEGACY", Rect2(20,8,90,28), 17, GOLD)
	ally_state = _label(companion, "", Rect2(110,8,180,28), 14, TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
	ally_hp = _bar(companion, Rect2(20,43,270,8), CYAN)
	network = _panel("Adaptation", Vector2(1,0), Rect2(-402,28,370,81), CYAN)
	connection = _label(network, "", Rect2(18,9,120,26), 15, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	connection.add_theme_stylebox_override("normal", _style(Color("153448"), 12))
	_label(network, "ADAPTATION  /  LINK", Rect2(152,9,198,26), 14, MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	prediction = _label(network, "", Rect2(20,41,330,26), 15, TEXT)
	_build_power()
	_build_sense()
	_callout = _panel("Callout", Vector2(0.5,0), Rect2(-302,116,604,62), CYAN)
	var pill := _style(Color("061625f5"), 22)
	pill.border_color = CYAN
	pill.set_border_width_all(2)
	_callout.add_theme_stylebox_override("panel", pill)
	banner = _label(_callout, "", Rect2(16,3,572,56), 17, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	banner.max_lines_visible = 2
	banner.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_callout.hide()
	_process(0.0)


func _resize() -> void:
	var viewport := get_viewport().get_visible_rect().size
	var factor := maxf(0.01, minf(viewport.x / 1600.0, viewport.y / 900.0))
	layout.scale = Vector2.ONE * factor
	layout.size = viewport / factor
	$Prompt/Center.size = layout.size
	$Prompt/Center.scale = layout.scale
	$Offline/Recovery.scale = layout.scale
	$Offline/Recovery.position = (viewport - $Offline/Recovery.size * factor) * 0.5
	for label in numbers:
		label.scale = layout.scale


func _meter_style(name_upper: String) -> Array:
	if "HEAT" in name_upper or "TEMP" in name_upper:
		return ["▲", Color("ff9169")]
	if "MEMORY" in name_upper or "RAM" == name_upper or " RAM" in name_upper:
		return ["■", CYAN]
	if "FRAME" in name_upper or "FPS" in name_upper:
		return ["◆", Color("b39aff")]
	if "BATTERY" in name_upper or "POWER" in name_upper:
		return ["⚡", GOLD]
	return ["●", MINT]


func show_meter(meter_name: String, value: float, max_value: float) -> void:
	var row := _meters.get(meter_name) as Panel
	if not row:
		var upper := meter_name.to_upper()
		var info := _meter_style(upper)
		var tint: Color = info[1]
		row = Panel.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.custom_minimum_size = Vector2(370, 66)
		var skin := _style(INK, 7)
		skin.border_width_left = 4
		skin.border_color = tint
		row.add_theme_stylebox_override("panel", skin)
		$Layout/Meters.add_child(row)
		_meters[meter_name] = row
		var badge := _label(row, "[%s]" % info[0], Rect2(14,10,36,25), 15, tint, HORIZONTAL_ALIGNMENT_CENTER)
		badge.add_theme_stylebox_override("normal", _style(Color("173145"), 5))
		var caption := _label(row, upper, Rect2(58,10,150,25), 15, TEXT)
		caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		caption.clip_text = true
		var readout := _label(row, "", Rect2(210,10,144,25), 14, TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
		readout.name = "Value"
		readout.clip_text = true
		_bar(row, Rect2(16,44,338,9), tint).name = "Gauge"
	var limit := maxf(0.0, max_value) if is_finite(max_value) else 0.0
	var amount := clampf(value, 0.0, limit) if is_finite(value) else 0.0
	var gauge: ProgressBar = row.get_node("Gauge")
	var readout: Label = row.get_node("Value")
	if gauge.max_value == limit and gauge.value == amount and not readout.text.is_empty():
		return
	gauge.max_value = limit
	gauge.value = amount
	var percent := roundi(100.0 * amount / limit) if limit > 0 else 0
	readout.text = "%s / %s (%d%%)" % [String.num(amount, 2).trim_suffix(".0"), String.num(limit, 2).trim_suffix(".0"), percent]


func hide_meter(meter_name: String) -> void:
	var row := _meters.get(meter_name) as Panel
	if row:
		_meters.erase(meter_name)
		row.hide()
		row.queue_free()


func typed_prompt(question: String) -> void:
	if not $Prompt.visible:
		_previous_mouse = Input.mouse_mode
		if is_instance_valid(player):
			_prompt_player = player
			_was_locked = player.movement_locked
			player.movement_locked = true
			player.combat.hold_block(false)
	_question = question
	$Prompt/Center/Card/Form/Question.text = question
	_answer.clear()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	$Prompt.show()
	_answer.grab_focus()


func _submit_prompt() -> void:
	if not $Prompt.visible:
		return
	var question := _question
	var answer := _answer.text.strip_edges()
	cancel_typed_prompt()
	typed_prompt_submitted.emit(question, answer)


func cancel_typed_prompt() -> void:
	if not $Prompt.visible:
		return
	$Prompt.hide()
	_answer.release_focus()
	_answer.clear()
	_question = ""
	if is_instance_valid(_prompt_player):
		_prompt_player.movement_locked = _was_locked
	_prompt_player = null
	Input.mouse_mode = _previous_mouse


func _input(event: InputEvent) -> void:
	if $Prompt.visible and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		cancel_typed_prompt()


func show_toast(text: String) -> void:
	toast(text, 1.6)


func toast(text: String, seconds: float = 3.0) -> void:
	if fade and fade.is_valid():
		fade.kill()
	banner.text = text
	_callout.show()
	_callout.modulate.a = 1.0
	fade = create_tween()
	fade.tween_property(_callout, "modulate:a", 0.0, 0.4).set_delay(maxf(0.0, seconds))
	fade.tween_callback(_callout.hide)


func bind_player(body: Controller) -> void:
	if is_instance_valid(player) and is_instance_valid(player.combat) and player.combat.surge_released.is_connected(_surge):
		player.combat.surge_released.disconnect(_surge)
		player.combat.feedback.disconnect(show_number)
		player.combat.perfect_dodge_triggered.disconnect(_perfect_dodge)
	player = body if is_instance_valid(body) and body.is_node_ready() and body.is_inside_tree() else null
	if player:
		player.combat.surge_released.connect(_surge)
		player.combat.feedback.connect(show_number)
		player.combat.perfect_dodge_triggered.connect(_perfect_dodge)
		trail.value = player.combat.hp / player.combat.max_hp


func _exit_tree() -> void:
	cancel_typed_prompt()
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
	_update_power(delta)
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
	_update_sense(camera)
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
	shards.text = "◆ %d SHARDS   /   [P] UPGRADE" % stats.data_shards
	_combo.text = "COMBO  ×%d" % combat.combo_step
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
