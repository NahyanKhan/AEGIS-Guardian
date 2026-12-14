extends CanvasLayer

var _title := Label.new()
var _status := Label.new()
var _bar := ProgressBar.new()
var _target := 0.0


func _ready() -> void:
	name = "LoadingScreen"
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	var background := ColorRect.new()
	background.color = Color("080d18")
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	background.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var stack := VBoxContainer.new()
	center.add_child(stack)
	stack.custom_minimum_size.x = 660
	stack.add_theme_constant_override("separation", 18)
	var brand := Label.new()
	brand.text = "A E G I S     /     U N L O C K   P R O T O C O L"
	brand.modulate = Color("00c7fd")
	stack.add_child(brand)
	_title.add_theme_font_size_override("font_size", 48)
	stack.add_child(_title)
	_bar.show_percentage = false
	_bar.max_value = 1.0
	_bar.step = 0.001
	_bar.custom_minimum_size.y = 7
	for part in ["background", "fill"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("163454") if part == "background" else Color("00e0ff")
		_bar.add_theme_stylebox_override(part, style)
	stack.add_child(_bar)
	_status.modulate = Color("a9bfd8")
	stack.add_child(_status)
	hide()
	set_process(false)


func begin(map_id: String) -> void:
	_title.text = map_id.capitalize().replace("Cpu", "CPU").replace("Gpu", "GPU").replace("Npu", "NPU")
	_bar.value = 0
	_target = 0
	show()
	set_process(true)


func advance(status: String, ratio: float) -> void:
	_status.text = status
	_target = ratio


func _process(delta: float) -> void:
	_bar.value = move_toward(_bar.value, _target, delta * 3.5)


func complete_bar() -> void:
	if DisplayServer.get_name() != "headless":
		while _bar.value < 1.0:
			await get_tree().process_frame


func finish() -> void:
	set_process(false)
	hide()
