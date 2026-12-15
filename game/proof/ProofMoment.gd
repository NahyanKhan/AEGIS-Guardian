extends CanvasLayer

signal proof_finished(proof_id: String, result: Dictionary)

const REGISTRY := preload("res://game/proof/ProofRegistry.gd")
const URL := "http://127.0.0.1:9001/proof?kind="
const TITLES := {
	"cpu_burst":"CPU UNLOCKED — LIVE HYBRID PROOF",
	"gpu_info":"GPU UNLOCKED — ARC, LIVE",
	"npu_switch":"NPU UNLOCKED — THE NPU, LIVE",
}
const BLUE := Color("61adff")
const CYAN := Color("46edff")
const VIOLET := Color("c699ff")
const WHITE := Color("ebf4ff")
const MUTED := Color("a8bdd9")
const AMBER := Color("ffcc70")

var _kind := ""
var _last := {}
var _request: HTTPRequest
var _previous: Camera3D
var _shot: Camera3D
var _motion: Tween
var _scale := 0.75
var _mouse: Input.MouseMode
var _focus: Control
var _panel := PanelContainer.new()
var _frame_box := CenterContainer.new()
var _stack := VBoxContainer.new()
var _button := Button.new()
var _fps: Label
var _demo := false


func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	var shade := ColorRect.new()
	shade.color = Color("03081a77")
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("081329fa")
	style.set_corner_radius_all(18)
	style.border_color = Color("295485")
	style.set_border_width_all(2)
	style.set_content_margin_all(38)
	style.shadow_size = 18
	style.shadow_color = Color("01051299")
	_panel.add_theme_stylebox_override("panel",style)
	_panel.custom_minimum_size.x = 820
	add_child(_frame_box)
	_frame_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_frame_box.add_child(_panel)
	_stack.add_theme_constant_override("separation",20)
	_panel.add_child(_stack)
	_button.text = "Continue [Enter / Space]"
	_button.custom_minimum_size.y = 60
	_button.add_theme_font_size_override("font_size",23)
	for state in ["normal","hover","pressed","focus"]:
		var skin := StyleBoxFlat.new()
		skin.bg_color = Color("095cb8") if state == "normal" else Color("1074da")
		skin.set_corner_radius_all(9)
		if state == "focus":
			skin.draw_center = false
			skin.border_color = CYAN
			skin.set_border_width_all(2)
		_button.add_theme_stylebox_override(state,skin)
	_button.pressed.connect(skip_proof)
	_stack.add_child(_button)
	_demo = get_tree().current_scene == self
	if _demo:
		proof_finished.connect(_advance_demo)
		play_proof.call_deferred("cpu_burst")


func _advance_demo(id: String, _result: Dictionary) -> void:
	var index := REGISTRY.PROOF_IDS.find(id)+1
	if index == REGISTRY.PROOF_IDS.size():
		get_tree().quit()
	else:
		play_proof.call_deferred(REGISTRY.PROOF_IDS[index])


func build_offline_snapshot(proof_id: String) -> Dictionary:
	var viewport := get_viewport()
	return {
		"kind":proof_id, "live":false, "badge":"[OFFLINE SNAPSHOT]",
		"summary":"Local Godot readings only. Service measurement unavailable.",
		"cpu_model":OS.get_processor_name(), "logical_cores":OS.get_processor_count(),
		"gpu_adapter":RenderingServer.get_video_adapter_name(),
		"fps":Engine.get_frames_per_second(),
		"render_scale":viewport.scaling_3d_scale if viewport else null,
	}


func get_last_result() -> Dictionary:
	return _last.duplicate(true)


func play_proof(proof_id: String, map_root: Node = null, timeout_sec: float = 2.0) -> void:
	if not REGISTRY.is_valid_proof(proof_id) or not is_inside_tree():
		return
	if not _kind.is_empty():
		skip_proof()
	_kind = proof_id
	_last = {}
	_scale = get_viewport().scaling_3d_scale
	_mouse = Input.mouse_mode
	_focus = get_viewport().gui_get_focus_owner()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_frame(map_root)
	show()
	_draw_card()
	if DisplayServer.get_name() == "headless":
		_resolve({})
		return
	_request = HTTPRequest.new()
	_request.timeout = clampf(timeout_sec,0.05,2.5)
	_request.max_redirects = 0
	_request.body_size_limit = 32768
	add_child(_request)
	_request.request_completed.connect(_completed,CONNECT_ONE_SHOT)
	if _request.request(URL + proof_id) != OK:
		_resolve({})


func _frame(map_root: Node) -> void:
	if not is_instance_valid(map_root) or not map_root.is_inside_tree():
		return
	var target := map_root.find_child("proof_camera",true,false) as Node3D
	if not target:
		for node in get_tree().get_nodes_in_group("proof_camera"):
			if map_root.is_ancestor_of(node) and node is Node3D:
				target = node
				break
	if not target:
		return
	_previous = get_viewport().get_camera_3d()
	_shot = Camera3D.new()
	add_child(_shot)
	_shot.fov = target.fov if target is Camera3D else 60.0
	_shot.global_transform = _previous.global_transform if _previous else target.global_transform
	_shot.make_current()
	_motion = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_motion.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_motion.tween_property(_shot,"global_transform",target.global_transform,0.72)


func _completed(status: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var json := JSON.new()
	if status == HTTPRequest.RESULT_SUCCESS and code == 200 and json.parse(body.get_string_from_utf8()) == OK and json.data is Dictionary:
		_resolve(json.data)
	else:
		_resolve({})


func _valid(data: Dictionary) -> bool:
	if data.get("kind") != _kind or data.get("live") != true or not data.get("summary") is String or data.summary.is_empty():
		return false
	match _kind:
		"cpu_burst":
			return _positive(data.get("threads_used")) and _positive(data.get("elapsed_ms")) and _positive(data.get("ops_per_sec"))
		"gpu_info":
			return data.get("device") == "GPU" and data.get("adapter") is String and not data.adapter.is_empty()
		"npu_switch":
			return data.get("active_device") == "NPU" and _positive(data.get("npu_latency_ms")) and _positive(data.get("cpu_latency_ms"))
	return false


func _positive(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value) and value > 0


func _resolve(data: Dictionary) -> void:
	_cancel()
	_last = build_offline_snapshot(_kind)
	if _valid(data):
		_last.merge(data,true)
		_last.badge = "[LIVE]"
	elif data.get("kind") == _kind and data.get("live") == false:
		_last.summary = str(data.get("summary",_last.summary))
		if data.has("active_device"):
			_last.active_device = data.active_device
	if _kind == "gpu_info" and DisplayServer.get_name() != "headless":
		get_viewport().scaling_3d_scale = 1.0
	_draw_card()


func _cancel() -> void:
	if _request:
		_request.cancel_request()
		_request.queue_free()
		_request = null


func _restore() -> void:
	_cancel()
	if _motion:
		_motion.kill()
	if _shot:
		if is_instance_valid(_previous) and _previous.is_inside_tree():
			_previous.make_current()
		_shot.queue_free()
		_shot = null
	_previous = null
	if _kind == "gpu_info":
		get_viewport().scaling_3d_scale = _scale
	Input.mouse_mode = _mouse
	if _button.is_inside_tree():
		_button.release_focus()
	if is_instance_valid(_focus) and _focus.is_inside_tree() and _focus.is_visible_in_tree():
		_focus.grab_focus()


func skip_proof() -> void:
	if _kind.is_empty():
		return
	if _last.is_empty():
		_last = build_offline_snapshot(_kind)
		_last.summary = "Skipped before the hardware reading completed."
	var id := _kind
	_restore()
	hide()
	_kind = ""
	proof_finished.emit(id,get_last_result())


func _exit_tree() -> void:
	if not _kind.is_empty():
		_restore()


func _input(event: InputEvent) -> void:
	if _kind.is_empty() or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]:
		get_viewport().set_input_as_handled()
		skip_proof()


func _process(_delta: float) -> void:
	if _kind == "gpu_info" and _fps:
		_fps.text = "%.0f FPS     /     3D SCALE    %.0f%% → %.0f%%" % [
			Engine.get_frames_per_second(),_scale*100,get_viewport().scaling_3d_scale*100]


func _line(caption: String, points: int, color := WHITE) -> Label:
	var label := Label.new()
	label.text = caption
	label.size.x = 740
	label.custom_minimum_size.x = 740
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size",points)
	label.add_theme_color_override("font_color",color)
	_stack.add_child(label)
	return label


func _latency(device: String, ms: float, longest: float, tint: Color) -> void:
	_line("%s     %.3f ms" % [device,ms],22,tint)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.step = 0.00001
	bar.max_value = longest
	bar.value = ms
	bar.custom_minimum_size.y = 12
	for part in ["background","fill"]:
		var skin := StyleBoxFlat.new()
		skin.bg_color = tint if part == "fill" else Color("213655")
		skin.set_corner_radius_all(5)
		bar.add_theme_stylebox_override(part,skin)
	_stack.add_child(bar)


func _draw_card() -> void:
	_fps = null
	for child in _stack.get_children():
		if child != _button:
			_stack.remove_child(child)
			child.queue_free()
	_frame_box.anchor_left = 0.5 if _shot else 0.0
	var device := _kind.get_slice("_",0).to_upper()
	var accent: Color = {"CPU":BLUE,"GPU":CYAN,"NPU":VIOLET}[device]
	var badge: String = _last.get("badge","[MEASURING]")
	_line("AEGIS     /     HARDWARE PROOF      [%s]      %s" % [device,badge],21,
		AMBER if badge == "[OFFLINE SNAPSHOT]" else accent)
	var title: String = TITLES[_kind]
	if badge == "[OFFLINE SNAPSHOT]":
		title = title.replace("LIVE HYBRID PROOF","HYBRID SNAPSHOT").replace(", LIVE","")
	_line(title,34)
	_stack.add_child(HSeparator.new())
	if _last.is_empty():
		_line("Reading local hardware…",25,MUTED)
	else:
		match _kind:
			"cpu_burst":
				_line(_last.cpu_model if _last.cpu_model else "CPU model unavailable",26,accent)
				_line("%d logical cores" % _last.logical_cores,23)
				if _last.live:
					_line("%d workers    /    %.1f ms    /    %.0f digests/s" % [
						_last.threads_used,_last.elapsed_ms,_last.ops_per_sec],24)
					_line("P-Cores + E-Cores scheduling in parallel",22,MUTED)
					_line("Worker throughput measured. Core placement unverified.",19,MUTED)
				else:
					_line("Burst timing unavailable",23,MUTED)
			"gpu_info":
				_line(_last.gpu_adapter if _last.gpu_adapter else "Video adapter unavailable",26,accent)
				_fps = _line("",26)
				if _last.live:
					_line("Local narrator    /    %s    /    port %d" % [_last.device,_last.get("narrator_port",9002)],22)
					if _positive(_last.get("rss_mb")):
						_line("Narrator process memory    %.1f MB" % _last.rss_mb,22,MUTED)
			"npu_switch":
				_line("Predictor    /    %s" % _last.get("active_device","Unavailable"),25,accent)
				if _last.live:
					var longest := maxf(_last.npu_latency_ms,_last.cpu_latency_ms)
					_latency("NPU",_last.npu_latency_ms,longest,VIOLET)
					_latency("CPU",_last.cpu_latency_ms,longest,BLUE)
					_line("PRIVACY: 100% LOCAL — ZERO CLOUD CALLS",22,CYAN)
				else:
					_line("CPU and NPU comparison unavailable",23,MUTED)
		if not _last.live:
			_line(_last.summary,21,AMBER)
			if _kind != "gpu_info":
				_line("%s   /   %.0f FPS   /   %.0f%% scale" % [
					_last.gpu_adapter if _last.gpu_adapter else "No video adapter",_last.fps,_scale*100],20,MUTED)
	_stack.move_child(_button,-1)
	_button.grab_focus()
