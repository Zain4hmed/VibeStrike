extends Node3D

const ROOT := "res://assets/audio/undead/"
static var clips := {}
var voice := AudioStreamPlayer3D.new()
var feet := AudioStreamPlayer3D.new()
var impact := AudioStreamPlayer3D.new()
var growl_timer := randf_range(0.25, 2.4)
var step_timer := randf_range(0.0, 0.25)
var tone := randf_range(0.84, 1.09)

func _ready() -> void:
	_setup(voice, 1.54, 24, -10)
	_setup(feet, 0.12, 15, -13)
	_setup(impact, 1.25, 10, -9)

func _setup(source: AudioStreamPlayer3D, height: float, distance: float, level: float) -> void:
	add_child(source)
	source.position.y = height
	source.unit_size = 3.5
	source.max_distance = distance
	source.volume_db = level
	source.max_db = level
	source.panning_strength = 1.35

func _play(source: AudioStreamPlayer3D, clip: String, pitch: float) -> void:
	if not clips.has(clip):
		clips[clip] = load(ROOT + clip + ".ogg")
	source.stream = clips[clip]
	source.pitch_scale = pitch * randf_range(0.95, 1.05)
	source.play()

func vocal(clip: String) -> void:
	_play(voice, clip, tone)
	growl_timer = randf_range(3.5, 7.5)

func strike(bite: bool) -> void:
	_play(impact, "snap" if bite else "slash", tone)

func chase(delta: float, running: bool, pace: float) -> void:
	growl_timer -= delta
	if growl_timer <= 0 and not voice.playing:
		vocal("growl%d" % randi_range(1, 3))
	step_timer -= delta
	if step_timer <= 0:
		_play(feet, "step%d" % randi_range(1, 3), 1.04 if running else 0.9)
		step_timer = (0.5 if running else 0.8333) / pace
