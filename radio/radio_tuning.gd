class_name RadioTuning
extends Control
## Radio tuning minigame. Three sections (HEIGHT, LENGTH, SPACING): match your wave to the
## faint target wave. Put this on a Control under a CanvasLayer; it hides itself until start().
##
## Controls: Up/Down select a section, Left/Right adjust it (or click/drag the slider).
## Esc backs out. Uses the built-in ui_* actions, so no InputMap changes are required.

signal started
signal solved
signal closed  ## backed out without solving

signal payoff_started  ## waves overlapped: clear audio, color shift begins
signal payoff_hit      ## feedback + scream fire here; hook enemy flinch/retreat to this

@export_group("Payoff")
@export var feedback_player: AudioStreamPlayer  ## the radio feedback squeal
@export var scream_player: AudioStreamPlayer    ## the monster's pained scream
## Time between the waves overlapping and the feedback/scream hitting.
@export var payoff_delay := 2.0
## How long the feedback/scream phase lasts before the puzzle closes.
@export var payoff_duration := 1.5
## Sync used for the "clear-ish" audio while waiting (1.0 = perfectly clean, no static).
@export_range(0.0, 1.0) var locked_sync := 0.9
@export var locked_color := Color(1.0, 0.25, 0.2)

@export var audio: RadioAudio

## Spacing is the hard one. Turn off to drop the third section entirely
## (it's pinned to its target and ignored by sync + audio).
@export var enable_spacing := true

@export_group("Forgiveness")
## Within this distance of the target (0..1 scale) the value is pulled in automatically.
@export var snap_range := 0.08
## Pull-in speed (units per second).
@export var snap_speed := 0.6
## Within this distance a section counts as aligned and locks exactly onto the target.
@export var lock_tolerance := 0.015
## How long everything must stay aligned before the puzzle is solved.
@export var hold_time := 0.5
## How far from the target each section starts, at minimum.
@export_range(0.1, 0.5) var min_start_offset := 0.25

@export_group("Feel")
## Keyboard adjust speed (units per second).
@export var adjust_speed := 0.5
## Distance at which a section stops contributing to sync (static/audio reaches max).
@export var sync_falloff := 0.35

@export_group("Colors")
@export var panel_color := Color(0.04, 0.07, 0.05, 0.95)
@export var border_color := Color(0.4, 0.9, 0.55)
@export var wave_color := Color(0.5, 0.85, 0.6)
@export var select_color := Color(1.0, 0.85, 0.3)
@export var good_color := Color(0.3, 1.0, 0.45)
@export var ghost_color := Color(0.4, 0.9, 0.55, 0.3)

const NAMES: Array[String] = ["HEIGHT", "LENGTH", "SPACING"]
const PANEL_W := 640.0
const PAD := 24.0
const SLIDER_H := 44.0
const WAVE_AREA_H := 200.0

var active := false
var values: Array[float] = [0.5, 0.5, 0.5]
var targets: Array[float] = [0.5, 0.5, 0.5]
var selected := 0
var sync := 0.0

var _hold := 0.0
var _dragging := false
var _prev_mouse_mode := Input.MOUSE_MODE_VISIBLE

var _payoff_time := -1.0  # < 0 means not in the payoff phase


func _ready() -> void:
	started.connect($"../WatcherVoice".play)
	solved.connect($"../WatcherVoice".stop)
	closed.connect($"../WatcherVoice".stop)
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	hide()
	set_process(false)


func start() -> void:
	if active:
		return
	for i in 3:
		targets[i] = randf_range(0.15, 0.85)
		var off := randf_range(min_start_offset, 0.5)
		var v := targets[i] + off * (1.0 if randf() < 0.5 else -1.0)
		if v < 0.0 or v > 1.0:
			v = targets[i] - (v - targets[i])  # reflect so it stays in range
		values[i] = clampf(v, 0.0, 1.0)
	if not enable_spacing:
		values[2] = targets[2]
	selected = 0
	_hold = 0.0
	_payoff_time = -1.0
	_dragging = false
	sync = 0.0
	_prev_mouse_mode = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	active = true
	show()
	set_process(true)
	if audio:
		audio.set_active(true)
	started.emit()


func finish(success: bool) -> void:
	if not active:
		return
	active = false
	_dragging = false
	hide()
	set_process(false)
	Input.mouse_mode = _prev_mouse_mode
	if audio:
		audio.set_active(false)
	if success:
		solved.emit()
	else:
		closed.emit()


func _rows() -> int:
	return 3 if enable_spacing else 2

func _process(delta: float) -> void:
	if _payoff_time >= 0.0:
		_run_payoff(delta)
		return
	var dir := Input.get_axis("ui_left", "ui_right")
	if dir != 0.0:
		values[selected] = clampf(values[selected] + dir * adjust_speed * delta, 0.0, 1.0)
	var adjusting := dir != 0.0 or _dragging

	# Assist: lines itself up when close enough (never fights the row you're adjusting).
	for i in _rows():
		if adjusting and i == selected:
			continue
		var err := targets[i] - values[i]
		if absf(err) <= lock_tolerance:
			values[i] = targets[i]
		elif absf(err) < snap_range:
			values[i] = move_toward(values[i], targets[i], snap_speed * delta)

	# Sync: 1 = perfect, 0 = way off. Average across active sections.
	var total := 0.0
	var all_aligned := true
	for i in _rows():
		var e := absf(values[i] - targets[i])
		total += 1.0 - smoothstep(0.0, sync_falloff, e)
		if e > lock_tolerance:
			all_aligned = false
	sync = total / _rows()

	if audio:
		var h_err := values[0] - targets[0]
		var l_err := values[1] - targets[1]
		var s_err := (values[2] - targets[2]) if enable_spacing else 0.0
		audio.apply(h_err, l_err, s_err, sync)

	if all_aligned:
		_hold += delta
		if _hold >= hold_time:
			_begin_payoff()
			return
	else:
		_hold = 0.0

	queue_redraw()

func _input(event: InputEvent) -> void:
	if not active or _payoff_time >= 0.0:
		return
	if event.is_action_pressed("ui_down"):
		selected = (selected + 1) % _rows()
	elif event.is_action_pressed("ui_up"):
		selected = (selected - 1 + _rows()) % _rows()
	elif event.is_action_pressed("ui_cancel"):
		finish(false)
	else:
		return
	get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if not active or _payoff_time >= 0.0:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			for i in _rows():
				if _row_rect(i).has_point(event.position):
					selected = i
					_dragging = true
					_set_from_mouse(event.position.x)
		else:
			_dragging = false
	elif event is InputEventMouseMotion and _dragging:
		_set_from_mouse(event.position.x)


func _set_from_mouse(x: float) -> void:
	var tr := _track_rect(selected)
	values[selected] = clampf((x - tr.position.x) / tr.size.x, 0.0, 1.0)


# ---------- layout ----------

func _panel_rect() -> Rect2:
	var h := PAD * 2.0 + 28.0 + WAVE_AREA_H + 16.0 + _rows() * SLIDER_H + 40.0
	var s := Vector2(PANEL_W, h)
	return Rect2((size - s) * 0.5, s)


func _wave_rect() -> Rect2:
	var p := _panel_rect()
	return Rect2(p.position + Vector2(PAD, PAD + 28.0), Vector2(PANEL_W - PAD * 2.0, WAVE_AREA_H))


func _row_rect(i: int) -> Rect2:
	var p := _panel_rect()
	var y := PAD + 28.0 + WAVE_AREA_H + 16.0 + i * SLIDER_H
	return Rect2(p.position + Vector2(PAD, y), Vector2(PANEL_W - PAD * 2.0, SLIDER_H - 6.0))


func _track_rect(i: int) -> Rect2:
	var r := _row_rect(i)
	return Rect2(r.position + Vector2(90.0, r.size.y * 0.5 - 5.0), Vector2(r.size.x - 90.0, 10.0))


# ---------- drawing ----------

func _all_aligned_now() -> bool:
	for i in _rows():
		if absf(values[i] - targets[i]) > lock_tolerance:
			return false
	return true


func _draw() -> void:
	if not active:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55))
	var p := _panel_rect()
	draw_rect(p, panel_color)
	draw_rect(p, border_color, false, 2.0)
	var font := ThemeDB.fallback_font
	draw_string(font, p.position + Vector2(PAD, PAD + 8.0), "TUNE SIGNAL",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 16, border_color)

	# the one wave: faint target behind, yours on top
	var wr := _wave_rect()
	draw_rect(wr, Color(0, 0, 0, 0.35))
	var col := good_color if _all_aligned_now() else wave_color
	if _payoff_time >= 0.0:
		col = good_color.lerp(locked_color, clampf(_payoff_time / payoff_delay, 0.0, 1.0))
	draw_polyline(_wave_points(wr, targets[0], targets[1], targets[2]), ghost_color, 2.0)
	draw_polyline(_wave_points(wr, values[0], values[1], values[2]), col, 3.0)

	for i in _rows():
		_draw_slider(i, font)

	# signal strength meter
	var my := p.end.y - PAD - 14.0
	var meter := Rect2(p.position.x + PAD, my, PANEL_W - PAD * 2.0, 10.0)
	draw_rect(meter, Color(1, 1, 1, 0.08))
	draw_rect(Rect2(meter.position, Vector2(meter.size.x * sync, meter.size.y)),
		good_color if sync > 0.95 else wave_color)
	draw_string(font, meter.position + Vector2(0, -6), "SIGNAL",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, border_color)


func _draw_slider(i: int, font: Font) -> void:
	var aligned := absf(values[i] - targets[i]) <= lock_tolerance
	var col := good_color if aligned else (select_color if i == selected else wave_color)
	var r := _row_rect(i)
	var tr := _track_rect(i)
	draw_string(font, Vector2(r.position.x, tr.position.y + 10.0), NAMES[i],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col)
	draw_rect(tr, Color(1, 1, 1, 0.1))
	var hx := tr.position.x + values[i] * tr.size.x
	draw_rect(Rect2(hx - 4.0, tr.position.y - 4.0, 8.0, tr.size.y + 8.0), col)


## Smooth wave. HEIGHT = amplitude, LENGTH = wavelength, SPACING = gap between wave packets.
func _wave_points(rect: Rect2, h: float, l: float, s: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var amp := lerpf(0.12, 0.46, h) * rect.size.y
	var wavelength := lerpf(40.0, 160.0, l)
	var burst_px := wavelength * 3.0  # whole number of cycles, so it always ends at zero
	var gap_px := lerpf(0.0, 120.0, s) if enable_spacing else 0.0
	var cycle := burst_px + gap_px
	var gate_mix := clampf(gap_px / 20.0, 0.0, 1.0)  # fades the packets in as spacing grows
	var cy := rect.get_center().y
	var x := 0.0
	while x <= rect.size.x:
		var phase := fmod(x, cycle)
		var y := 0.0
		if phase <= burst_px:
			var env := lerpf(1.0, pow(sin(PI * phase / burst_px), 2.0), gate_mix)
			y = sin(phase / wavelength * TAU) * amp * env
		pts.append(Vector2(rect.position.x + x, cy - y))
		x += 3.0
	return pts

	# TEMPORARY: press R to test the puzzle
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		start()

func _begin_payoff() -> void:
	_payoff_time = 0.0
	_dragging = false
	for i in _rows():
		values[i] = targets[i]
	if audio:
		audio.apply(0.0, 0.0, 0.0, locked_sync)  # clear-ish: tiny bit of static left
	payoff_started.emit()
	queue_redraw()


func _run_payoff(delta: float) -> void:
	var before := _payoff_time
	_payoff_time += delta
	if before < payoff_delay and _payoff_time >= payoff_delay:
		if feedback_player:
			feedback_player.play()
		if scream_player:
			scream_player.play()
		if audio:
			audio.apply(0.0, 0.0, 0.0, 0.0)  # static burst under the feedback
		payoff_hit.emit()
	if _payoff_time >= payoff_delay + payoff_duration:
		_payoff_time = -1.0
		finish(true)
		return
	queue_redraw()
