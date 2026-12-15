extends Control

signal intro_finished()
signal cinematic_finished()

const STYLE := preload("res://game/world/shaders/ToonStyle.gd")
const DURATIONS := [9.0, 7.0, 7.0, 10.0, 8.0, 13.0, 12.0, 11.0, 4.0, 9.0]
const SPEAKERS := ["MARKET ROAD", "ARJUN", "ARJUN", "ARJUN", "RAVI UNCLE", "RAVI UNCLE", "RAVI UNCLE", "BYTE", "BYTE", "BYTE"]
const LINES := [
	["(Street ambience)"],
	["I wish I could afford this."],
	["This is the only place I can afford anything."],
	["Uncle, I want the most powerful laptop in the world, but I can't afford it."],
	["Wait. I have something for you."],
	["People threw this away. They never knew what's inside.", "I've waited ten years for the right student."],
	["Giving it to you was the easy part.", "Unlock it, prove you're worthy, and it will show you its real power."],
	["Welcome, student. Not everyone gets their hands on me.", "Let's see what you can do."],
	["Do you consent to play?"],
	["Human detected. Converting to robot.", "This might tickle."],
]
# Camera start, end, eye line, vertical field of view.
const RAIL := [
	[Vector3(-6,3,12), Vector3(1,2.1,11), Vector3(-2,2.5,-2), 46.0],
	[Vector3(-2,2.8,7), Vector3(-5,4.8,4.4), Vector3(-5,4.54,-5), 39.0],
	[Vector3(3,2.5,6.6), Vector3(1,2.1,6), Vector3(0,1.55,0), 43.0],
	[Vector3(-3,1.8,4.4), Vector3(-2.5,1.74,3.9), Vector3(.12,1.55,0), 36.0],
	[Vector3(.65,1.83,1.5), Vector3(-.8,2.45,4.8), Vector3(.65,1.78,-1.2), 32.0],
	[Vector3(-1.4,2.8,2.6), Vector3(.45,2.56,2.45), Vector3(0,1.34,0), 36.0],
	[Vector3(1.09,1.95,1.35), Vector3(1.22,1.92,.68), Vector3(1,1.74,-1.16), 35.0],
	[Vector3(-.38,2.45,3.7), Vector3(1.25,2.04,3.24), Vector3(-.18,1.72,0), 39.0],
	[Vector3(0,2,3.7), Vector3(.18,2,3.45), Vector3(-.1,1.9,0), 38.0],
	[Vector3(1.3,2.2,5.4), Vector3(0,1.95,5.25), Vector3(-.3,1.59,.22), 42.0],
]
const ANSWER := "Yes. I'll do my best."
@onready var stage: Node3D = $Stage
@onready var rail: Camera3D = $Rail
var _beat := 0
var _elapsed := 0.0
var _finished := false
var _speaker := Label.new()
var subtitle := Label.new()
var _panel := PanelContainer.new()
var _terminal := PanelContainer.new()
var consent := LineEdit.new()
var _skip := Button.new()
var _flash := ColorRect.new()
var _progress := ProgressBar.new()


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_ui()
	_ambience()
	_begin()


func get_current_shot() -> int:
	return _beat + 1


func _begin() -> void:
	_elapsed = 0.0
	var shot := get_current_shot()
	stage.street.visible = shot <= 2
	stage.shop.visible = shot in range(3,8)
	stage.room.visible = shot >= 8
	stage.arjun.visible = shot in [1,3,4,8,10]
	stage.walk(stage.arjun, 0, 0)
	stage.arjun.rotation = Vector3.ZERO
	stage.arjun.scale = Vector3.ONE
	stage.arjun.position = Vector3(-1.55,0,1.33)
	stage.arjun.rotation.y = 1.98
	stage.ravi.position = Vector3(1,0,-1.16)
	stage.ravi.rotation.y = -.31
	stage.walk(stage.ravi, 0, 0)
	# Remove the foreground lid from the reverse close-up.
	stage.lid.visible = shot != 7
	stage.lid.rotation.x = 0.0
	stage.dust.visible = shot == 6
	stage.vents.visible = shot == 7
	stage.byte.visible = shot >= 9
	stage.byte.position = Vector3(.46,2.21,.12)
	stage.screen.rotation.x = -.13
	stage.glitch.hide()
	stage.pixels.visible = shot == 10
	stage.robot.hide()
	STYLE.style_map(self, "cpu" if shot < 8 else "npu")
	$Sun.light_energy = .8 if shot < 8 else .37
	$Glow.light_energy = 0.0 if shot < 8 else 1.2
	rail.fov = RAIL[_beat][3]
	_speaker.text = SPEAKERS[_beat]
	_panel.visible = shot != 9
	_terminal.visible = shot == 9
	if shot == 3:
		$StreetAudio.stop()
	if shot == 9:
		consent.grab_focus()
	else:
		consent.release_focus()
	var cues := {3:"ui_click", 6:"ui_upgrade", 8:"unit_reboot", 10:"special_surge"}
	if cues.has(shot):
		get_node("/root/AudioManager").play(cues[shot])
	_pose(0)


func _pose(t: float) -> void:
	var shot := get_current_shot()
	var rail_data: Array = RAIL[_beat]
	var ease_t := smoothstep(0,1,t)
	rail.position = rail_data[0].lerp(rail_data[1], ease_t)
	rail.look_at(rail_data[2])
	_progress.value = (_beat + t) * 10.0
	var cards: Array = LINES[_beat]
	subtitle.text = cards[mini(int(t * cards.size()), cards.size()-1)]
	match shot:
		1:
			stage.cab.position.x = lerpf(-7,12,smoothstep(.47,1,t))
			stage.arjun.position = Vector3(-4.5+t*5,.06,.65)
			stage.arjun.rotation.y = lerpf(1.45,3.65,smoothstep(.72,1,t))
			stage.walk(stage.arjun,t*32,.42*(1-smoothstep(.7,.9,t)))
			for i in 3:
				var walker: Node3D = stage.street.get_node("Walker%d" % i)
				walker.position.x = 3.2+i*2-t*7
				stage.walk(walker,t*40+i,.37)
		3,4:
			stage.arjun.get_node("Arm-1").rotation.x = -.6 - .27*sin(t*TAU)
			stage.ravi.get_node("Head").rotation.x = .26 + .05*sin(t*TAU)
		5:
			var leave := smoothstep(.45,.94,t)
			stage.ravi.get_node("Head").rotation.x = lerpf(.29,-.14,smoothstep(0,.31,t))
			stage.ravi.rotation.y = lerpf(-.31,-2.69,smoothstep(.32,.56,t))
			stage.ravi.position += Vector3(-1,0,-2.04)*leave
			stage.walk(stage.ravi, t*34, .42*sin(PI*leave))
		6:
			var open := smoothstep(.06,.46,t)
			stage.lid.rotation.x = -1.78*open
			stage.vents.visible = open > .14
			$Glow.light_energy = .52*open
			var drift := smoothstep(.18,.94,t)
			for i in stage.dust.get_child_count():
				var mote: Node3D = stage.dust.get_child(i)
				mote.position = Vector3(.73*sin(i*13.7)+drift*.86,1.39+drift*(.52+fmod(i*.37,1.0)),.46*cos(i*4.1))
				mote.visible = t > .17 and drift < .6 + .4*fmod(i*.37,1.0)
		7:
			stage.ravi.get_node("Head").rotation.x = .04*sin(t*PI*4)
		8:
			stage.arjun.position = Vector3(-1.23,0,1.0)
			stage.screen.rotation.x = lerpf(PI/2,-.13,smoothstep(0,.32,t))
			stage.glitch.visible = t > .29 and t < .6 and sin(t*190) > -.45
			for i in stage.glitch.get_child_count():
				stage.glitch.get_child(i).position.x = .32*sin(i*74+t*143)
			stage.byte.visible = t > .47
			stage.byte.scale = Vector3.ONE * maxf(.001,smoothstep(.47,.65,t))
		10:
			_transform_shot(t)
	if shot >= 8:
		if shot != 8:
			stage.byte.scale = Vector3.ONE
		stage.byte.position.y = 2.21 + .064*sin(_elapsed*2.8)
		stage.byte.position.x = [.47,.86,1.08][shot-8]


func _transform_shot(t: float) -> void:
	var pull := smoothstep(.06,.57,t)
	stage.arjun.position = Vector3(-1.23,0,1).lerp(Vector3(0,1.52,-.36),pull)
	stage.arjun.position.y += .54*sin(PI*pull)
	stage.arjun.rotation.z = -pull*1.1
	stage.arjun.scale = Vector3.ONE * (1-.86*pull)
	stage.arjun.visible = t < .57
	_flash.color.a = .94 * (1-smoothstep(0,.065,absf(t-.57)))
	stage.robot.visible = t >= .57
	var emerge := smoothstep(.57,.87,t)
	stage.robot.scale = Vector3.ONE*(.14+.86*emerge)
	stage.robot.position = Vector3(0,1.53,-.36).lerp(Vector3(-.46,.59,1.45),emerge)
	for i in stage.pixels.get_child_count():
		var pixel: Node3D = stage.pixels.get_child(i)
		var u := fposmod(i*.618-t*2.6,1)
		var angle: float = TAU*(u*1.3 + t*2.2 + i*.38)
		var radius := (.12+u*1.08)*(1-emerge)
		pixel.position = Vector3(cos(angle)*radius,1.62+sin(angle)*radius,-.36+u*1.89)
		pixel.rotation.z = angle
		pixel.visible = t > .03 and emerge < .96


func _process(delta: float) -> void:
	if _finished or get_node("/root/LevelLoader").is_loading:
		return
	_elapsed += delta
	var t := minf(_elapsed / DURATIONS[_beat], 1)
	_pose(t)
	if t >= 1 and get_current_shot() != 9:
		advance_shot()


func _input(event: InputEvent) -> void:
	if _finished or get_node("/root/LevelLoader").is_loading:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			skip_intro()
			return
		if event.keycode not in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
			return
		if get_current_shot() == 9:
			if event.keycode != KEY_SPACE:
				get_viewport().set_input_as_handled()
				_confirm(true)
			return
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if get_current_shot() == 9 or _skip.get_global_rect().has_point(event.position):
			return
	else:
		return
	get_viewport().set_input_as_handled()
	advance_shot()


func advance_shot() -> void:
	if _finished or get_current_shot() == 9:
		return
	if get_current_shot() == 10:
		skip_intro()
	else:
		_beat += 1
		_begin()


func _confirm(use_hint := false) -> void:
	if not submit_consent(ANSWER if use_hint and consent.text.is_empty() else consent.text):
		consent.clear()
		consent.placeholder_text = "Type yes to continue or ESC to skip"
		consent.grab_focus()


func submit_consent(text: String) -> bool:
	if _finished or get_current_shot() != 9:
		return false
	var answer := text.strip_edges().to_lower()
	for mark in [".", ",", "!", "?", ";", "’", "'"]:
		answer = answer.replace(mark, " " if mark not in ["’", "'"] else "")
	var words := answer.split(" ", false)
	if words.is_empty():
		return false
	for word in words:
		if word in ["no","not","never","dont","wont","cant","nah","nope","decline"]:
			return false
	var accepted := words[0] in ["yes","y","yeah","yep","ok","okay","sure","haan","ha","absolutely","affirmative","agreed","accept","consent"]
	if words.size() > 1 and words[0] == "i":
		accepted = words[1] in ["agree","consent","accept","do","will"]
	if not accepted:
		return false
	_beat = 9
	_begin()
	return true


func skip_intro() -> void:
	if _finished:
		return
	_finished = true
	var progress := get_node("/root/Progress")
	progress.intro_watched = true
	if not progress.save_progress():
		push_warning("Could not save intro progress")
	var loader := get_node("/root/LevelLoader")
	var managed: bool = loader.get_current_map_node() == self
	if managed or get_parent() is CanvasLayer:
		get_node("/root/MissionManager").request_story("hub")
	intro_finished.emit()
	cinematic_finished.emit()
	if managed:
		loader.go_to("hub")
	elif is_inside_tree():
		queue_free()


func _card(panel: PanelContainer, bounds: Rect2) -> VBoxContainer:
	add_child(panel)
	panel.anchor_left = bounds.position.x
	panel.anchor_top = bounds.position.y
	panel.anchor_right = bounds.end.x
	panel.anchor_bottom = bounds.end.y
	var skin := StyleBoxFlat.new()
	skin.bg_color = Color("08182df4")
	skin.border_color = Color("51ddff")
	skin.border_width_left = 5
	skin.set_content_margin_all(21)
	panel.add_theme_stylebox_override("panel", skin)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 9)
	panel.add_child(column)
	return column


func _build_ui() -> void:
	add_child(_flash)
	_flash.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_flash.color = Color(0.65,0.96,1,0)
	_flash.mouse_filter = MOUSE_FILTER_IGNORE
	var captions := _card(_panel, Rect2(.12,.79,.76,.16))
	captions.add_child(_speaker)
	captions.add_child(subtitle)
	_speaker.add_theme_font_size_override("font_size", 23)
	_speaker.modulate = Color("ffc45a")
	subtitle.add_theme_font_size_override("font_size", 34)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var form := _card(_terminal, Rect2(.24,.59,.52,.33))
	var question := Label.new()
	question.text = "Do you consent to play?"
	question.add_theme_font_size_override("font_size", 35)
	form.add_child(question)
	form.add_child(consent)
	consent.placeholder_text = ANSWER
	consent.max_length = 128
	consent.add_theme_font_size_override("font_size", 30)
	consent.custom_minimum_size.y = 66
	var confirm := Button.new()
	form.add_child(confirm)
	confirm.text = "Confirm   [ENTER]"
	confirm.add_theme_font_size_override("font_size", 26)
	confirm.custom_minimum_size.y = 62
	confirm.pressed.connect(_confirm)
	add_child(_skip)
	_skip.set_anchors_preset(PRESET_TOP_RIGHT)
	_skip.offset_left = -238
	_skip.offset_right = -44
	_skip.offset_top = 40
	_skip.offset_bottom = 102
	_skip.text = "Skip [ESC]"
	_skip.focus_mode = FOCUS_NONE
	_skip.add_theme_font_size_override("font_size", 24)
	_skip.pressed.connect(skip_intro)
	add_child(_progress)
	_progress.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
	_progress.offset_top = -6
	_progress.show_percentage = false
	_progress.mouse_filter = MOUSE_FILTER_IGNORE
	_progress.modulate = Color("55eaff")


func _ambience() -> void:
	if get_node("/root/AudioManager").is_muted() or DisplayServer.get_name() == "headless":
		return
	# Loop a low motor hum with two short, distant horn notes.
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_8_BITS
	clip.mix_rate = 11025
	clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
	clip.loop_end = 44100
	var samples := PackedByteArray()
	samples.resize(clip.loop_end)
	for i in samples.size():
		var t := float(i) / clip.mix_rate
		var hum := sin(TAU*67*t + 3*sin(PI*t)) + .42*sin(TAU*137*t)
		var horn := maxf(0,1-absf(t-1.8)*7) + maxf(0,1-absf(t-2.1)*9)
		samples[i] = int(24*hum + 41*horn*(sin(TAU*390*t)+sin(TAU*497*t))) & 255
	clip.data = samples
	$StreetAudio.stream = clip
	$StreetAudio.play()
