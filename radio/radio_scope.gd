class_name RadioScope
extends Node3D
## In-world oscilloscope. The puzzle starts by itself when an enemy gets close (via the
## RadioProximityTrigger child) and runs on the scope's screen with a time limit, so the
## player has to get to the scope and tune it in. Interact to zoom in (same pattern as
## LogsMonitor); Esc zooms out without ending the puzzle.

signal solved
signal failed  ## timer ran out: hook your punishment here

## The RadioTuning control that lives inside $SubViewport.
@export var radio: RadioTuning
## The rover (or player) the proximity trigger measures enemy distance from.
@export var rover: Node3D
@export var zoom_time := 0.4
## Seconds the player has to solve the puzzle once an enemy triggers it (0 = no limit).
@export var time_limit := 30.0
## Press R to start the puzzle without an enemy (testing).
@export var debug_start_key := true

@onready var screen: MeshInstance3D = $Screen
@onready var viewport: SubViewport = $SubViewport
@onready var focus_point: Marker3D = find_child("FocusPoint", true, false)

var active := false  # true once the camera has arrived and input is forwarded
var _busy := false
var _player
var _cam: Camera3D
var _saved_cam_transform: Transform3D
var _psx_focus := 0.0
var _psx_tween: Tween


func _ready() -> void:
	if radio == null:
		radio = find_child("RadioTuning", true, false) as RadioTuning
	if radio == null:
		push_error("RadioScope: no RadioTuning found under this scope (is radio_tuning.gd on a Control?)")
		return

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.BLACK
	mat.emission_enabled = true
	mat.emission_texture = viewport.get_texture()
	screen.material_override = mat

	radio.handle_mouse_mode = false  # the scope owns the mouse while zoomed in
	radio.allow_cancel = false       # Esc zooms out; it doesn't abandon the puzzle
	radio.accepts_input = false      # only listens to the keyboard while zoomed in
	radio.time_limit = time_limit
	radio.solved.connect(_on_radio_done.bind(true))
	radio.failed.connect(_on_radio_done.bind(false))

	var trigger := find_child("RadioProximityTrigger", true, false)
	if trigger:
		trigger.radio = radio
		trigger.tracked = rover
	if focus_point == null:
		push_error("RadioScope: no FocusPoint (Marker3D) found under this scope")


func enter(player) -> void:
	if active or _busy:
		return
	_busy = true
	_player = player
	_cam = player.get_node("Head/Camera3D")
	_saved_cam_transform = _cam.transform
	player.controls_locked = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_fade_psx_focus(1.0)

	var start: Transform3D = _cam.global_transform
	var end: Transform3D = focus_point.global_transform
	var t := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.tween_method(func(w): _cam.global_transform = start.interpolate_with(end, w), 0.0, 1.0, zoom_time)
	await t.finished
	active = true
	_busy = false
	radio.accepts_input = true
	radio.start()  # no-op if it's already running because an enemy triggered it


func exit() -> void:
	if not active or _busy:
		return
	_busy = true
	active = false
	radio.accepts_input = false
	_fade_psx_focus(0.0)

	var start: Transform3D = _cam.global_transform
	var end: Transform3D = (_cam.get_parent() as Node3D).global_transform * _saved_cam_transform
	var t := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.tween_method(func(w): _cam.global_transform = start.interpolate_with(end, w), 0.0, 1.0, zoom_time)
	await t.finished
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_player.controls_locked = false
	_busy = false


func _on_radio_done(success: bool) -> void:
	if success:
		solved.emit()
	else:
		failed.emit()
	exit()


func _fade_psx_focus(to: float) -> void:
	if _psx_tween:
		_psx_tween.kill()
	_psx_tween = create_tween()
	_psx_tween.tween_method(_set_psx_focus, _psx_focus, to, zoom_time)


func _set_psx_focus(v: float) -> void:
	_psx_focus = v
	RenderingServer.global_shader_parameter_set("psx_focus", v)


func _unhandled_input(event: InputEvent) -> void:
	if debug_start_key and not active and event is InputEventKey and event.pressed \
			and not event.echo and event.keycode == KEY_R:
		radio.start()


func _input(event: InputEvent) -> void:
	if not active:
		return
	if event.is_action_pressed("ui_cancel"):
		exit()
		get_viewport().set_input_as_handled()
		return
	# Events only reach nodes inside a SubViewport if we push them in ourselves.
	if event is InputEventMouse:
		var pos = _mouse_to_viewport(event.position)
		if pos == null:
			return
		var forwarded: InputEventMouse = event.duplicate()
		forwarded.position = pos
		forwarded.global_position = pos
		viewport.push_input(forwarded)
		get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		viewport.push_input(event.duplicate())
		get_viewport().set_input_as_handled()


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
	var uv := Vector2(hit.x / quad_size.x + 0.5, 0.5 - hit.y / quad_size.y)
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
		return null
	return uv * Vector2(viewport.size)
