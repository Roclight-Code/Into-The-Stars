extends Node3D

const SCREEN_SHADER := preload("res://logs_display/screen_crt.gdshader")

# The idle look of the light is whatever you set on the BackLight node itself.
@export_group("Screen glow")
@export var emission_idle := 1.0

@export_group("Alert (unread message)")
@export var alert_light_energy := 4.0
@export var alert_light_color := Color(1.0, 0.6, 0.2)
@export var emission_alert := 2.5

@export_group("Screen shape")
## How far the middle of the glass bulges out toward the player (metres). 0 = flat.
@export var bulge_depth := 0.04
## How much lights reflect off the glass. 0 = none (a bright backlight can't wash out the picture).
## Raise it a little (0.05 to 0.15) for a subtle shine.
@export_range(0.0, 1.0, 0.01) var glass_shine := 0.0
## Mesh detail of the screen. Higher = smoother curve.
@export var screen_subdivisions := Vector2i(32, 24)

@export_group("Degauss (screensaver to logs)")
## How long the wobble lasts, if the enter sound can't be measured.
@export var degauss_time := 1.1
## Use the length of the skin's "Console Enter Sound" as the degauss time, so picture and sound end together.
@export var match_sound_length := true
## Seconds after the player interacts before the screensaver gives way to the logs screen.
## The degauss starts at that moment, so the screensaver itself never warps. 0 = straight away.
@export var degauss_swap_time := 0.0

@export_group("Degauss look")
## Crumple = wrinkles flex in place. Waves (original) = the first version, with waves traveling across the picture.
## For the original look also set Degauss Shrink to 0. Wrinkle settings only affect Crumple.
@export_enum("Crumple", "Waves (original)") var degauss_style := 0
## How hard the whole picture crumples. 1 = default, 0 = no warp at all.
@export_range(0.0, 3.0, 0.05) var degauss_strength := 1.0
## The picture starts this much smaller and grows back, leaving black room to bend into.
@export_range(0.0, 0.3, 0.01) var degauss_shrink := 0.10
## Size of the big and the small wrinkles (how far they push the picture).
@export_range(0.0, 0.4, 0.01) var wrinkle_big_amount := 0.14
@export_range(0.0, 0.2, 0.01) var wrinkle_fine_amount := 0.06
## How many big and small wrinkles fit across the screen.
@export_range(1.0, 10.0, 0.5) var wrinkle_big_count := 3.0
@export_range(3.0, 20.0, 0.5) var wrinkle_fine_count := 8.0
## How fast the wrinkles flex back and forth. Lower = slower, heavier wobble.
@export_range(1.0, 60.0, 1.0) var flex_speed_big := 23.0
@export_range(1.0, 80.0, 1.0) var flex_speed_fine := 37.0
## Strength of the rainbow patches, and of the colored fringes along the wrinkles.
@export_range(0.0, 1.5, 0.05) var rainbow_strength := 1.0
@export_range(0.0, 3.0, 0.05) var color_fringe := 1.0

@export_range(0.0, 0.5, 0.01) var alert_pitch_variation := 0.05

@export_group("Hacked")
## The HackSensor in the scene (it watches the enemy's distance to the rover).
@export var hack_sensor: HackSensor
## If on, the player can't even walk up to the terminal while it is hacked.
@export var block_enter_while_hacked := false
@export var flash_palette: Array[Color] = [
	Color(1.0, 0.0, 0.0), Color(0.0, 0.4, 1.0), Color(1.0, 0.0, 1.0),
	Color(1.0, 1.0, 0.0), Color(0.0, 1.0, 1.0),
]
## Seconds a flash color stays: slow at low hack intensity, fast at full intensity.
## These defaults keep it to roughly 3 color changes per second at most; lower them for a faster, harsher look.
@export var flash_hold_slow := 1.0
@export var flash_hold_fast := 0.7
## Backlight brightness at full hack intensity.
@export var hack_light_energy := 5.0
## Poor connection: seconds between dropouts (long at low intensity, short at full) and how long each lasts.
@export var dropout_gap_slow := 4.0
@export var dropout_gap_fast := 0.6
@export var dropout_length := Vector2(0.08, 0.45)
@export var dropout_color := Color(0.0, 0.1, 0.9)

@export_group("Other")
@export var fade_time := 0.4

@export_group("Debug")
@export var debug_unlock_key := false   # when on, pressing L unlocks the test logs

@onready var screen: MeshInstance3D = $Screen
@onready var viewport: SubViewport = $SubViewport
@onready var logs_display = $SubViewport/LogsDisplay
@onready var backlight: OmniLight3D = $BackLight
@onready var focus_point: Marker3D = find_child("FocusPoint", true, false)
@onready var alert_speaker: AudioStreamPlayer3D = get_node_or_null("AlertSpeaker")

var screen_material: ShaderMaterial
var _idle_energy: float
var _idle_color: Color
var alert_on := false
var tween: Tween

var active := false   # true once the camera has arrived and clicks are forwarded
var _busy := false
var _player
var _cam: Camera3D
var _saved_cam_transform: Transform3D

var _psx_focus := 0.0
var _psx_tween: Tween

# Hacked state
var hacked := false
var hack_intensity := 0.0
var _flash_timer := 0.0
var _flash_color := Color.WHITE
var _dropout_timer := 0.0   # counts down to the next dropout
var _dropout_left := 0.0    # time left in the current dropout (0 = signal is fine)

var _degauss_tween: Tween

func _ready() -> void:
	var quad := screen.mesh as QuadMesh
	quad.subdivide_width = screen_subdivisions.x
	quad.subdivide_depth = screen_subdivisions.y

	screen_material = ShaderMaterial.new()
	screen_material.shader = SCREEN_SHADER
	screen_material.set_shader_parameter("screen_tex", viewport.get_texture())
	screen_material.set_shader_parameter("quad_half_size", quad.size * 0.5)
	screen_material.set_shader_parameter("bulge_depth", bulge_depth)
	screen_material.set_shader_parameter("glass_shine", glass_shine)
	screen_material.set_shader_parameter("emission_energy", emission_idle)
	screen_material.set_shader_parameter("dropout_color", dropout_color)
	screen.material_override = screen_material

	_idle_energy = backlight.light_energy
	_idle_color = backlight.light_color
	if focus_point == null:
		push_error("LogsMonitor: no FocusPoint (Marker3D) found under this monitor")

	logs_display.unread_changed.connect(_on_unread_changed)
	_on_unread_changed(logs_display.get_unread_total())
	logs_display.use_speaker($Speaker)
	if logs_display.screensaver != null and alert_speaker != null:
		logs_display.screensaver.sound_requested.connect(_on_alert_sound)
	if hack_sensor:
		hack_sensor.intensity_changed.connect(_on_hack_intensity_changed)
		hack_sensor.hack_started.connect(_on_hack_started)
		hack_sensor.hack_ended.connect(_on_hack_ended)

func _on_unread_changed(total: int) -> void:
	set_alert(total > 0)

func set_alert(on: bool) -> void:
	if on == alert_on:
		return
	alert_on = on
	if hacked:
		return   # the hack owns the light right now; the right look is restored when it ends
	_tween_to_alert_state()

func _tween_to_alert_state() -> void:
	if tween:
		tween.kill()
	tween = create_tween().set_parallel(true)
	tween.tween_property(backlight, "light_energy", alert_light_energy if alert_on else _idle_energy, fade_time)
	tween.tween_property(backlight, "light_color", alert_light_color if alert_on else _idle_color, fade_time)
	tween.tween_property(screen_material, "shader_parameter/emission_energy", emission_alert if alert_on else emission_idle, fade_time)

# --- Hacked state ---

func _on_hack_intensity_changed(v: float) -> void:
	hack_intensity = v
	screen_material.set_shader_parameter("glitch", v)
	logs_display.set_hack_intensity(v)

func _on_hack_started() -> void:
	hacked = true
	logs_display.set_hack_state(true)
	if tween:
		tween.kill()   # stop any alert fade, the hack drives the light now
	_flash_timer = 0.0
	_dropout_left = 0.0
	_dropout_timer = _next_dropout_gap()

func _on_hack_ended() -> void:
	hacked = false
	logs_display.set_hack_state(false)
	_dropout_left = 0.0
	screen_material.set_shader_parameter("flash_amount", 0.0)
	screen_material.set_shader_parameter("dropout", 0.0)
	_tween_to_alert_state()   # fade the light back to idle (or the unread-message look)

func _next_dropout_gap() -> float:
	return lerpf(dropout_gap_slow, dropout_gap_fast, hack_intensity) * randf_range(0.6, 1.4)

func _process(delta: float) -> void:
	if not hacked:
		return
	var k := hack_intensity

	# Flashing colors: a new color every so often, faster as the hack gets stronger.
	_flash_timer -= delta
	if _flash_timer <= 0.0:
		_flash_timer = lerpf(flash_hold_slow, flash_hold_fast, k) * randf_range(0.5, 1.5)
		if not flash_palette.is_empty():
			_flash_color = flash_palette.pick_random()

	# Poor connection: random short dropouts to a blue "no signal" screen.
	if _dropout_left > 0.0:
		_dropout_left -= delta
		if _dropout_left <= 0.0:
			_dropout_timer = _next_dropout_gap()
	else:
		_dropout_timer -= delta
		if _dropout_timer <= 0.0:
			_dropout_left = randf_range(dropout_length.x, dropout_length.y)
	var dropping := _dropout_left > 0.0

	# The screen and the backlight always show the same color.
	screen_material.set_shader_parameter("flash_color", _flash_color)
	screen_material.set_shader_parameter("flash_amount", k)
	screen_material.set_shader_parameter("dropout", 1.0 if dropping else 0.0)
	screen_material.set_shader_parameter("emission_energy", lerpf(emission_idle, emission_alert, k))
	backlight.light_color = dropout_color if dropping else _flash_color
	backlight.light_energy = lerpf(_idle_energy, hack_light_energy, k) * (0.4 if dropping else 1.0)

# --- Entering / leaving the terminal ---

func enter(player) -> void:
	if active or _busy:
		return
	if hacked and block_enter_while_hacked:
		return
	_busy = true
	logs_display.console_entered()   # plays the enter sound (the degauss sound goes in that slot)
	_play_degauss()
	_player = player
	_cam = player.get_node("Head/Camera3D")
	_saved_cam_transform = _cam.transform
	player.controls_locked = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_fade_psx_focus(1.0)

	var start: Transform3D = _cam.global_transform
	var end: Transform3D = focus_point.global_transform
	var t := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.tween_method(func(w): _cam.global_transform = start.interpolate_with(end, w), 0.0, 1.0, 0.4)
	await t.finished
	active = true
	_busy = false

func exit() -> void:
	if not active or _busy:
		return
	_busy = true
	logs_display.console_exited()
	active = false
	_fade_psx_focus(0.0)

	var start: Transform3D = _cam.global_transform
	var end: Transform3D = (_cam.get_parent() as Node3D).global_transform * _saved_cam_transform
	var t := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.tween_method(func(w): _cam.global_transform = start.interpolate_with(end, w), 0.0, 1.0, 0.4)
	await t.finished
	logs_display.set_in_use(false)   # nobody is using it any more: back to the screensaver
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_player.controls_locked = false
	_busy = false

func _degauss_duration() -> float:
	var skin: ConsoleSkin = logs_display.skin
	if match_sound_length and skin and skin.console_enter_sound:
		var length := skin.console_enter_sound.get_length()
		if length > 0.1:
			return clampf(length, 0.5, 3.0)
	return degauss_time

# Sends the "Degauss look" numbers to the screen shader. Runs every time a degauss starts,
# so changes (even from the Remote tab while the game runs) show up the next time you interact.
func _apply_degauss_look() -> void:
	var m := screen_material
	m.set_shader_parameter("degauss_style", float(degauss_style))
	m.set_shader_parameter("degauss_strength", degauss_strength)
	m.set_shader_parameter("degauss_shrink", degauss_shrink)
	m.set_shader_parameter("wrinkle_big_amount", wrinkle_big_amount)
	m.set_shader_parameter("wrinkle_fine_amount", wrinkle_fine_amount)
	m.set_shader_parameter("wrinkle_big_count", wrinkle_big_count)
	m.set_shader_parameter("wrinkle_fine_count", wrinkle_fine_count)
	m.set_shader_parameter("flex_speed_big", flex_speed_big)
	m.set_shader_parameter("flex_speed_fine", flex_speed_fine)
	m.set_shader_parameter("rainbow_strength", rainbow_strength)
	m.set_shader_parameter("color_fringe", color_fringe)

func _play_degauss() -> void:
	_apply_degauss_look()
	if _degauss_tween:
		_degauss_tween.kill()
	screen_material.set_shader_parameter("degauss", 0.0)   # the screensaver stays clean
	if degauss_swap_time > 0.0:
		await get_tree().create_timer(degauss_swap_time).timeout
	# Show the logs selection screen first, then warp it. The screensaver is never warped.
	logs_display.set_in_use(true)
	await get_tree().process_frame   # let the screen draw the logs once before the warp begins
	screen_material.set_shader_parameter("degauss", 1.0)
	var length := maxf(_degauss_duration() - degauss_swap_time, 0.3)   # ends together with the sound
	_degauss_tween = create_tween()
	_degauss_tween.tween_property(screen_material, "shader_parameter/degauss", 0.0, length)

func _fade_psx_focus(to: float) -> void:
	if _psx_tween:
		_psx_tween.kill()
	_psx_tween = create_tween()
	_psx_tween.tween_method(_set_psx_focus, _psx_focus, to, 0.4)

func _set_psx_focus(v: float) -> void:
	_psx_focus = v
	RenderingServer.global_shader_parameter_set("psx_focus", v)

func _input(event: InputEvent) -> void:
	if not active:
		return
	if event.is_action_pressed("ui_cancel"):
		exit()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouse:
		if hacked:
			# The terminal is dead: no clicks or hovering reach the screen. Esc still leaves.
			get_viewport().set_input_as_handled()
			return
		var pos = _mouse_to_viewport(event.position)
		if pos == null:
			return
		var forwarded: InputEventMouse = event.duplicate()
		forwarded.position = pos
		forwarded.global_position = pos
		viewport.push_input(forwarded)
		get_viewport().set_input_as_handled()

# Height of the bulged glass at a point on the screen. Same formula as the shader.
func _bulge_at(p: Vector2, half: Vector2) -> float:
	var n := p / half
	return bulge_depth * maxf(1.0 - n.x * n.x, 0.0) * maxf(1.0 - n.y * n.y, 0.0)

func _mouse_to_viewport(mouse: Vector2) -> Variant:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return null
	var inv := screen.global_transform.affine_inverse()
	var origin: Vector3 = inv * cam.project_ray_origin(mouse)
	var dir: Vector3 = inv.basis * cam.project_ray_normal(mouse)
	if absf(dir.z) < 0.0001:
		return null
	var t := -origin.z / dir.z
	if t < 0.0:
		return null
	var hit := origin + dir * t
	var quad_size: Vector2 = (screen.mesh as QuadMesh).size
	# The glass bulges toward the player, so re-aim at the curved surface instead of the flat plane.
	# A few passes is plenty because the curve is gentle.
	var half := quad_size * 0.5
	for i in 4:
		t = (_bulge_at(Vector2(hit.x, hit.y), half) - origin.z) / dir.z
		hit = origin + dir * t
	var uv := Vector2(hit.x / quad_size.x + 0.5, 0.5 - hit.y / quad_size.y)
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
		return null
	return uv * Vector2(viewport.size)

func _unhandled_input(event: InputEvent) -> void:
	if not debug_unlock_key:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_L:
		for path in [
			"res://logs/data/emails/generator_check.tres",
			"res://logs/data/audio/test_audio_log.tres",
			"res://logs/data/creatures/watcher.tres",
		]:
			LogDatabase.add_log(load(path))

func _on_alert_sound(stream: AudioStream) -> void:
	alert_speaker.stream = stream
	alert_speaker.pitch_scale = randf_range(1.0 - alert_pitch_variation, 1.0 + alert_pitch_variation)   # keeps repeats from sounding identical
	alert_speaker.play()
