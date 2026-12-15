extends Node

const RATE := 22050
# Start and end frequencies, duration, noise mix, harmonic ratio.
const CUES := {
	"chip_root": [523.25, 523.25, 0.32, 0.0, 2.0],
	"chip_third": [659.25, 659.25, 0.34, 0.0, 2.0],
	"chip_fifth": [783.99, 783.99, 0.52, 0.0, 2.0],
	"swing_light": [760, 130, 0.14, 0.78, 2.0],
	"swing_heavy": [420, 52, 0.27, 0.69, 1.5],
	"hit_light": [280, 63, 0.11, 0.34, 2.1],
	"hit_heavy": [190, 36, 0.24, 0.22, 1.5],
	"hit_crit": [1240, 81, 0.2, 0.28, 3.7],
	"block_clank": [860, 770, 0.23, 0.07, 2.73],
	"guard_break": [1320, 95, 0.36, 0.48, 3.2],
	"dodge_whoosh": [160, 580, 0.21, 0.84, 2.0],
	"special_surge": [90, 1240, 0.46, 0.09, 1.5],
	"enemy_telegraph": [420, 630, 0.22, 0.02, 2.0],
	"boss_phase": [145, 48, 0.65, 0.12, 1.06],
	"legacy_heal": [523, 1046, 0.42, 0.0, 1.5],
	"unit_reboot": [220, 880, 0.33, 0.04, 2.0],
	"ui_upgrade": [660, 1320, 0.25, 0.0, 1.5],
	"ui_click": [890, 580, 0.06, 0.01, 2.0],
	"mission_start": [196, 392, 0.43, 0.0, 1.5],
	"wave_clear": [392, 587, 0.32, 0.0, 2.0],
	"objective_alert": [580, 330, 0.23, 0.04, 1.05],
	"victory": [392, 784, 0.68, 0.0, 1.5],
	"defeat": [294, 73, 0.65, 0.02, 1.2],
}

var _muted := false
var _buffers := {}
var _voices: Array[AudioStreamPlayer] = []
var _next := 0
var story_facts: Dictionary = {}
var _caption: Label
var _caption_timer: Timer


func _load_story() -> void:
	var catalog := JSON.new()
	if catalog.parse(FileAccess.get_file_as_string("res://game/audio/story_facts.json")) != OK or not catalog.data is Dictionary:
		push_error("Invalid story catalog")
		return
	story_facts = catalog.data
	var layer := CanvasLayer.new()
	layer.layer = 60
	add_child(layer)
	_caption = Label.new()
	layer.add_child(_caption)
	_caption.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_caption.offset_left = -480
	_caption.offset_right = 480
	_caption.offset_top = -210
	_caption.offset_bottom = -90
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.add_theme_font_size_override("font_size", 25)
	_caption.add_theme_constant_override("outline_size", 8)
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption.hide()
	_caption_timer = Timer.new()
	_caption_timer.one_shot = true
	_caption_timer.ignore_time_scale = true
	add_child(_caption_timer)
	_caption_timer.timeout.connect(_caption.hide)


func clear_story() -> void:
	if _caption_timer:
		_caption_timer.stop()
		_caption.hide()


func show_story(line: String, seconds: float) -> void:
	_caption.text = line
	_caption.show()
	_caption_timer.start(seconds)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_story()
	for cue in CUES:
		_buffers[cue] = _synthesize(CUES[cue])
	for i in 8:
		var voice := AudioStreamPlayer.new()
		var stream := AudioStreamGenerator.new()
		stream.mix_rate = RATE
		stream.buffer_length = 0.8
		voice.stream = stream
		add_child(voice)
		_voices.append(voice)
	if has_node("/root/GameEvents"):
		var events := get_node("/root/GameEvents")
		if events.has_signal("sfx_requested"):
			events.connect("sfx_requested", _on_sfx_requested)
		if events.has_signal("building_hp_changed"):
			events.connect("building_hp_changed", func(_id, _hp, _max_hp): play("objective_alert"))
	var manager := get_node_or_null("/root/MissionManager")
	if manager:
		manager.connect("mission_started", func(_id, _info): play("mission_start"))
		manager.connect("wave_started", func(_wave, _total, _count): play("enemy_telegraph"))
		manager.connect("wave_cleared", func(): play("wave_clear"))
		manager.connect("mission_completed", func(_id, _stats): play("victory"))
		manager.connect("mission_failed", func(_id, _reason): play("defeat"))


func _synthesize(params: Array) -> PackedVector2Array:
	var count := int(RATE * float(params[2]))
	var samples := PackedVector2Array()
	samples.resize(count)
	var phase := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = count
	for i in count:
		var t := float(i) / count
		phase += TAU * lerpf(params[0], params[1], t) / RATE
		var tone := 0.72 * sin(phase) + 0.28 * sin(phase * float(params[4]))
		var envelope := minf(1, t * 45) * pow(1 - t, 1.6)
		var sample := lerpf(tone, rng.randf_range(-1, 1), params[3]) * envelope
		samples[i] = Vector2(sample, sample)
	return samples


func _on_sfx_requested(cue_id: String, _world_pos: Vector3, intensity: float) -> void:
	play(cue_id, intensity)


func play(cue_id: String, intensity := 1.0) -> void:
	if _muted or not _buffers.has(cue_id):
		return
	var strength := clampf(intensity, 0.2, 1.5)
	var voice := _voices[_next]
	_next = (_next + 1) % _voices.size()
	voice.stop()
	voice.pitch_scale = 1.0 + (strength - 1.0) * 0.09
	voice.volume_db = -14.0 + (strength - 1.0) * 6.0
	voice.play()
	var playback := voice.get_stream_playback() as AudioStreamGeneratorPlayback
	if playback:
		playback.push_buffer(_buffers[cue_id])
	var duration := float(CUES[cue_id][2]) / voice.pitch_scale + 0.08
	await get_tree().create_timer(duration, true, false, true).timeout
	if voice.playing and voice.get_stream_playback() == playback:
		voice.stop()


func set_muted(value: bool) -> void:
	_muted = value
	if value:
		for voice in _voices:
			voice.stop()


func is_muted() -> bool:
	return _muted
