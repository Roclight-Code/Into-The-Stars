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

signal failed  ## ran out of time

@export var allow_cancel := true      # the scope sets this false: Esc zooms out instead
@export var time_limit := 0.0         # seconds; 0 = no limit (the scene sets 30)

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
@export var enable_phase := true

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

@export var handle_mouse_mode := true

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

var accepts_input := true             # the scope turns this off while you're not at it
var _time_left := 0.0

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
	if not enable_phase:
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
	if handle_mouse_mode:
		_prev_mouse_mode = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	started.emit()
	_time_left = time_limit


func finish(success: bool, timed_out := false) -> void:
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
	if handle_mouse_mode:
		Input.mouse_mode = _prev_mouse_mode
	elif timed_out:
		failed.emit()
	else:
		closed.emit()


func _rows() -> int:
	return 3 if enable_phase else 2

func _process(delta: float) -> void:
	if _payoff_time >= 0.0:
		_run_payoff(delta)
		return

	if time_limit > 0.0:
		_time_left -= delta
		if _time_left <= 0.0:
			finish(false, true)
			return

	var dir := Input.get_axis("ui_left", "ui_right") if accepts_input else 0.0

	if dir != 0.0:
		values[selected] = _fit(selected, values[selected] + dir * adjust_speed * delta)
	var adjusting := dir != 0.0 or _dragging

	for i in _rows():
		if adjusting and i == selected:
			continue
		var e := -_err(i)  # signed distance to the target
		if absf(e) <= lock_tolerance:
			values[i] = targets[i]
		elif absf(e) < snap_range:
			var step := snap_speed * delta
			values[i] = _fit(i, values[i] + clampf(e, -step, step))

	var total := 0.0
	var all_aligned := true
	for i in _rows():
		var d := absf(_err(i))
		total += 1.0 - smoothstep(0.0, sync_falloff, d)
		if d > lock_tolerance:
			all_aligned = false
	sync = total / _rows()

	if audio:
		var p_err := _err(2) if enable_phase else 0.0
		audio.apply(_err(0), _err(1), p_err, sync)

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
	elif event.is_action_pressed("ui_cancel") and allow_cancel:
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
	var track := _track_rect(selected)
	values[selected] = clampf((x - track.position.x) / track.size.x, 0.0, 1.0)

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
		if absf(_err(i)) > lock_tolerance:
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
	# scope graticule: 10 x 8 divisions with a brighter center cross
	for gx in 11:
		var x := wr.position.x + wr.size.x * gx / 10.0
		draw_line(Vector2(x, wr.position.y), Vector2(x, wr.end.y), Color(border_color, 0.12), 1.0)
	for gy in 9:
		var y := wr.position.y + wr.size.y * gy / 8.0
		draw_line(Vector2(wr.position.x, y), Vector2(wr.end.x, y), Color(border_color, 0.12), 1.0)
	draw_line(Vector2(wr.position.x, wr.get_center().y), Vector2(wr.end.x, wr.get_center().y), Color(border_color, 0.3), 1.0)
	draw_line(Vector2(wr.get_center().x, wr.position.y), Vector2(wr.get_center().x, wr.end.y), Color(border_color, 0.3), 1.0)
	var col := good_color if _all_aligned_now() else wave_color
	if _payoff_time >= 0.0:
		col = good_color.lerp(locked_color, clampf(_payoff_time / payoff_delay, 0.0, 1.0))
	draw_polyline(_wave_points(wr, targets[0], targets[1], targets[2]), ghost_color, 2.0)
	var pts := _wave_points(wr, values[0], values[1], values[2])
	draw_polyline(pts, Color(col, 0.15), 9.0)
	draw_polyline(pts, Color(col, 0.35), 5.0)
	draw_polyline(pts, col, 2.0)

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
		
	if time_limit > 0.0:
		var frac := clampf(_time_left / time_limit, 0.0, 1.0)
		var tb := Rect2(p.position.x + PAD, p.end.y - PAD + 6.0, PANEL_W - PAD * 2.0, 4.0)
		draw_rect(tb, Color(1, 1, 1, 0.08))
		draw_rect(Rect2(tb.position, Vector2(tb.size.x * frac, tb.size.y)),
			locked_color if frac < 0.25 else border_color)


func _draw_slider(i: int, font: Font) -> void:
	var aligned := absf(_err(i)) <= lock_tolerance
	var col := good_color if aligned else (select_color if i == selected else wave_color)
	var r := _row_rect(i)
	var track := _track_rect(i)
	draw_string(font, Vector2(r.position.x, track.position.y + 10.0), NAMES[i],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col)
	draw_rect(track, Color(1, 1, 1, 0.1))
	var hx := track.position.x + values[i] * track.size.x
	draw_rect(Rect2(hx - 4.0, track.position.y - 4.0, 8.0, track.size.y + 8.0), col)


## Smooth sine. AMPLITUDE = height, FREQUENCY = how many waves, PHASE = left/right shift.
func _wave_points(rect: Rect2, a: float, f: float, p: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var amp := lerpf(0.12, 0.46, a) * rect.size.y
	var wavelength := lerpf(160.0, 40.0, f)  # more frequency = shorter wavelength
	var shift := p if enable_phase else 0.0
	var cy := rect.get_center().y
	var x := 0.0
	while x <= rect.size.x:
		var y := sin((x / wavelength + shift) * TAU) * amp
		pts.append(Vector2(rect.position.x + x, cy - y))
		x += 3.0
	return pts

## Signed distance from the target. Phase wraps, so the shortest way around counts.
func _err(i: int) -> float:
	var d := values[i] - targets[i]
	if i == 2:
		d = wrapf(d + 0.5, 0.0, 1.0) - 0.5
	return d


func _fit(i: int, v: float) -> float:
	return wrapf(v, 0.0, 1.0) if i == 2 else clampf(v, 0.0, 1.0)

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
