extends CanvasLayer

signal reload_requested

const Stats := preload("res://game/autoload/PlayerState.gd")
const NAMES := ["Chassis Plating", "Plasma Overclock", "Arc Capacitor", "Kinetic Thrusters"]
const CYAN := Color("00c7fd")
const WHITE := Color("ebfaff")
const GOLD := Color("ffcb70")
var stats: Stats
var _paused := false
var _mouse := Input.MOUSE_MODE_VISIBLE
var balance: Label
var pips: Array[Label] = []
var previews: Array[Label] = []
var buttons: Array[Button] = []


func _box(color: Color, edge: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(8)
	box.border_color = edge
	box.set_border_width_all(1)
	return box


func _label(at: Vector2, text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	$Board.add_child(label)
	label.position = at
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _button(at: Vector2) -> Button:
	var button := Button.new()
	$Board.add_child(button)
	button.position = at
	button.size = Vector2(154, 44)
	button.add_theme_stylebox_override("normal", _box(Color("114864"), CYAN))
	button.add_theme_stylebox_override("hover", _box(Color("006f93"), WHITE))
	button.add_theme_stylebox_override("disabled", _box(Color("122636"), Color("284453")))
	return button


func _ready() -> void:
	hide()
	$Board.add_theme_stylebox_override("panel", _box(Color("071522"), CYAN))
	_label(Vector2(32,24), "AEGIS   /   SYSTEM UPGRADES", 24, WHITE)
	balance = _label(Vector2(590,27), "", 19, GOLD)
	for i in 4:
		var y := 86 + 102 * i
		var card := Panel.new()
		$Board.add_child(card)
		card.position = Vector2(28,y)
		card.size = Vector2(784,92)
		card.add_theme_stylebox_override("panel", _box(Color("0e2537"), Color("1a465d")))
		_label(Vector2(48,y+13), "[%d]   %s" % [i+1, NAMES[i]], 20, WHITE)
		pips.append(_label(Vector2(411,y+13), "", 18, CYAN))
		previews.append(_label(Vector2(48,y+49), "", 16, Color("adc9da")))
		var button := _button(Vector2(636,y+24))
		button.pressed.connect(_buy.bind(i))
		buttons.append(button)
	_label(Vector2(32,518), "1 – 4   Upgrade       /       P or Esc   Resume", 16, CYAN)
	var resume := _button(Vector2(636,506))
	resume.text = "RESUME"
	resume.pressed.connect(close)
	get_viewport().size_changed.connect(_resize)
	_resize()


func _resize() -> void:
	var size := get_viewport().get_visible_rect().size
	var factor := minf(size.x / 960.0, size.y / 690.0)
	$Board.scale = Vector2.ONE * factor
	$Board.position = (size - $Board.size * factor) * 0.5


func open(state: Stats) -> void:
	if visible or not is_instance_valid(state) or state.is_queued_for_deletion():
		return
	stats = state
	_paused = get_tree().paused
	_mouse = Input.mouse_mode
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	stats.data_shards_changed.connect(_refresh)
	stats.tree_exiting.connect(close)
	_refresh(stats.data_shards)
	show()


func close() -> void:
	if not visible:
		return
	hide()
	if is_instance_valid(stats) and stats.data_shards_changed.is_connected(_refresh):
		stats.data_shards_changed.disconnect(_refresh)
	if is_instance_valid(stats) and stats.tree_exiting.is_connected(close):
		stats.tree_exiting.disconnect(close)
	stats = null
	get_tree().paused = _paused
	Input.mouse_mode = _mouse


func _exit_tree() -> void:
	if visible:
		close()
		get_tree().paused = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		Engine.time_scale = 1.0


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_BACKSPACE:
			if not reload_requested.has_connections():
				return
			reload_requested.emit()
		KEY_P, KEY_ESCAPE: close()
		KEY_1, KEY_2, KEY_3, KEY_4: _buy(event.keycode - KEY_1)
		_: return
	get_viewport().set_input_as_handled()


func _buy(index: int) -> void:
	if is_instance_valid(stats) and not stats.is_queued_for_deletion():
		stats.purchase_upgrade(Stats.UPGRADES[index])


func _refresh(amount: int) -> void:
	balance.text = "%d  DATA SHARDS" % amount
	for i in 4:
		var id: String = Stats.UPGRADES[i]
		var level := stats.get_upgrade_level(id)
		var cost := stats.get_upgrade_cost(id)
		pips[i].text = "■  ".repeat(level) + "□  ".repeat(3-level)
		buttons[i].disabled = not stats.can_purchase_upgrade(id)
		buttons[i].text = "MAX LEVEL" if cost < 0 else "UPGRADE   %d" % cost
		var next := mini(3, level+1)
		match i:
			0: previews[i].text = "Max HP   %d → %d     /     +40 HP on purchase" % [stats.max_hp, stats.max_hp + 40*(next-level)]
			1: previews[i].text = "Melee damage   %d%% → %d%%" % [100+25*level, 100+25*next]
			2: previews[i].text = "Energy   %d → %d     /     Surge damage   %d → %d" % [50-8*level, 50-8*next, 40+15*level, 40+15*next]
			3: previews[i].text = "Dodge   %.2f → %.2f s     /     Regen   %d%% → %d%%" % [0.8-0.12*level, 0.8-0.12*next, 100+20*level, 100+20*next]
