class_name RadioAudio
extends Node
## Distorts whatever is routed through the "Radio" bus based on how far off the tuning is.
## Creates the bus (pitch shift -> low-pass -> distortion) at runtime if it doesn't exist,
## so no editor setup is needed.

## Optional: the enemy/voice player to route through the radio while the puzzle is open.
## Its original bus is restored afterwards. Leave empty to route things yourself.
@export var signal_player: AudioStreamPlayer
@export var bus_name := "Radio"

@export_group("Distortion")
## How far (in octaves) a fully wrong LENGTH bends the pitch.
@export var max_pitch_octaves := 1.0
## Lowest low-pass cutoff when HEIGHT is far too low (muffled / "deep").
@export var min_cutoff_hz := 600.0
## Loudness of the static hiss at zero sync (0..1).
@export var max_static := 0.35
## SPACING error makes the signal cut in and out at this rate (Hz).
@export var stutter_rate := 7.0
@export var max_stutter_db := 20.0

const OPEN_CUTOFF := 20500.0

var _bus_idx := -1
var _pitch: AudioEffectPitchShift
var _lowpass: AudioEffectLowPassFilter
var _distortion: AudioEffectDistortion

var _static_player: AudioStreamPlayer
var _static_playback: AudioStreamGeneratorPlayback
var _static_amount := 0.0
var _stutter_depth := 0.0
var _t := 0.0
var _original_bus: StringName = &"Master"


func _ready() -> void:
	_setup_bus()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.1
	_static_player = AudioStreamPlayer.new()
	_static_player.stream = gen
	_static_player.bus = &"Master"
	add_child(_static_player)
	set_process(false)


func set_active(on: bool) -> void:
	set_process(on)
	if on:
		if signal_player:
			_original_bus = signal_player.bus
			signal_player.bus = bus_name
		_static_player.play()
		_static_playback = _static_player.get_stream_playback() as AudioStreamGeneratorPlayback
	else:
		_static_player.stop()
		_static_playback = null
		_reset_effects()
		if signal_player:
			signal_player.bus = _original_bus


## Errors are signed (player value - target value), -1..1. sync is 0 (way off) .. 1 (perfect).
func apply(height_err: float, length_err: float, spacing_err: float, sync: float) -> void:
	# LENGTH = wavelength. Longer wavelength = lower frequency = lower pitch.
	# (If you'd rather have HEIGHT drive pitch, swap which error feeds this line.)
	_pitch.pitch_scale = clampf(pow(2.0, -length_err * max_pitch_octaves), 0.5, 2.0)

	# HEIGHT = amplitude. Too short -> thin/muffled; too tall -> clipped/overdriven.
	if height_err < 0.0:
		var t := clampf(-height_err / 0.5, 0.0, 1.0)
		_lowpass.cutoff_hz = min_cutoff_hz * pow(OPEN_CUTOFF / min_cutoff_hz, 1.0 - t)
		_distortion.drive = 0.0
	else:
		_lowpass.cutoff_hz = OPEN_CUTOFF
		_distortion.drive = clampf(height_err / 0.5, 0.0, 1.0) * 0.8

	# SPACING = gaps between bursts -> the signal stutters.
	_stutter_depth = clampf(absf(spacing_err) / 0.5, 0.0, 1.0)

	# Static fades out as everything syncs up.
	_static_amount = (1.0 - sync) * max_static


func _process(delta: float) -> void:
	_t += delta
	var gate_db := 0.0
	if _stutter_depth > 0.01 and sin(_t * TAU * stutter_rate) < 0.0:
		gate_db = -max_stutter_db * _stutter_depth
	AudioServer.set_bus_volume_db(_bus_idx, gate_db)

	if _static_playback:
		var n := _static_playback.get_frames_available()
		for i in n:
			var s := randf_range(-1.0, 1.0) * _static_amount
			_static_playback.push_frame(Vector2(s, s))


func _reset_effects() -> void:
	_pitch.pitch_scale = 1.0
	_lowpass.cutoff_hz = OPEN_CUTOFF
	_distortion.drive = 0.0
	_static_amount = 0.0
	_stutter_depth = 0.0
	AudioServer.set_bus_volume_db(_bus_idx, 0.0)


func _setup_bus() -> void:
	_bus_idx = AudioServer.get_bus_index(bus_name)
	if _bus_idx == -1:
		AudioServer.add_bus()
		_bus_idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(_bus_idx, bus_name)
		AudioServer.set_bus_send(_bus_idx, &"Master")
		AudioServer.add_bus_effect(_bus_idx, AudioEffectPitchShift.new())
		AudioServer.add_bus_effect(_bus_idx, AudioEffectLowPassFilter.new())
		var dist := AudioEffectDistortion.new()
		dist.mode = AudioEffectDistortion.MODE_OVERDRIVE
		AudioServer.add_bus_effect(_bus_idx, dist)
	for i in AudioServer.get_bus_effect_count(_bus_idx):
		var fx := AudioServer.get_bus_effect(_bus_idx, i)
		if fx is AudioEffectPitchShift:
			_pitch = fx as AudioEffectPitchShift
		elif fx is AudioEffectLowPassFilter:
			_lowpass = fx as AudioEffectLowPassFilter
		elif fx is AudioEffectDistortion:
			_distortion = fx as AudioEffectDistortion
