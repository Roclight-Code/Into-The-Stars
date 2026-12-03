class_name RadioTuning
extends Control
## Radio tuning minigame. Three sections (AMPLITUDE, FREQUENCY, PHASE): match your wave to
## the faint target wave. Looks come from the Style resource (see radio_style.gd), so the art
## team can restyle everything without touching code. Hides itself until start().
##
## Controls: Up/Down select a section, Left/Right adjust it (or click/drag a slider).
## Uses the built-in ui_* actions, so no InputMap changes are required.

signal started
signal solved
signal closed  ## backed out without solving
signal failed  ## ran out of time
signal payoff_started  ## waves overlapped: clear audio, color shift begins
signal payoff_hit      ## feedback + scream fire here; hook enemy flinch/retreat to this

## All the looks: colors, fonts, layout, which parts show. Empty = built-in defaults.
@export var style: RadioStyle

@export_group("Rules")
@export var allow_cancel := true  ## the scope sets this false: Esc zooms out instead
@export var time_limit := 0.0     ## seconds; 0 = no limit (the scope sets this)
## Turn off to drop the third section (phase) entirely: it's pinned to its target
## and ignored by sync + audio.
@export var enable_phase := true
## False when something else (the scope) owns the mouse cursor.
@export var handle_mouse_mode := true

@export_group("Payoff")
@export var feedback_player: AudioStreamPlayer  ## the radio feedback squeal
@export var scream_player: AudioStreamPlayer    ## the monster's pained scream
## Time between the waves overlapping and the feedback/scream hitting.
@export var payoff_delay := 2.0
## How long the feedback/scream phase lasts before the puzzle closes.
@export var payoff_duration := 1.5
## Sync used for the "clear-ish" audio while waiting (1.0 = perfectly clean, no static).
@export_range(0.0, 1.0) var locked_sync := 0.9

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

@export_group("Audio")
@export var audio: RadioAudio

var active := false
var values: Array[float] = [0.5, 0.5, 0.5]
var targets: Array[float] = [0.5, 0.5, 0.5]
var selected := 0
var sync := 0.0
var accepts_input := true  # the scope turns this off while the player isn't at it

var _hold := 0.0
var _dragging := false
var _prev_mouse_mode := Input.MOUSE_MODE_VISIBLE
var _payoff_time := -1.0  # < 0 means not in the payoff phase
var _time_left := 0.0


func _ready() -> void:
	if style == null:
		style = RadioStyle.new()
	var voice := get_node_or_null("../WatcherVoice") as AudioStreamPlayer
	if voice:
		started.connect(voice.play)
		solved.connect(voice.stop)
		closed.connect(voice.stop)
		failed.connect(voice.stop)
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
	_time_left = time_limit
	if handle_mouse_mode:
		_prev_mouse_mode = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	active = true
	show()
	set_process(true)
	if audio:
		audio.set_active(true)
	started.emit()


func finish(success: bool, timed_out := false) -> void:
	if not active:
		return
	active = false
	_dragging = false
	hide()
	set_process(false)
	if handle_mouse_mode:
		Input.mouse_mode = _prev_mouse_mode
	if audio:
		audio.set_active(false)
	if success:
		solved.emit()
	elif timed_out:
		failed.emit()
	else:
		closed.emit()


## Current value of a section (0..1). For physical knobs/sliders to read.
func get_value(i: int) -> float:
	return values[i]


## Set a section directly (0..1), e.g. from a physical knob. Phase wraps, the rest clamp.
func set_value(i: int, v: float) -> void:
	values[i] = _fit(i, v)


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

	# Assist: lines itself up when close enough (never fights the row you're adjusting).
	for i in _rows():
		if adjusting and i == selected:
			continue
		var e := -_err(i)  # signed distance to the target
		if absf(e) <= lock_tolerance:
			values[i] = targets[i]
		elif absf(e) < snap_range:
			var step := snap_speed * delta
			values[i] = _fit(i, values[i] + clampf(e, -step, step))

	# Sync: 1 = perfect, 0 = way off. Average across active sections.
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
	if not active or _payoff_time >= 0.0 or not style.show_sliders:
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


# ---------- layout (all driven by the style's fractions) ----------

func _frac(r: Rect2) -> Rect2:
	return Rect2(r.position * size, r.size * size)


func _wave_rect() -> Rect2:
	return _frac(style.wave_rect)


func _row_rect(i: int) -> Rect2:
	var area := _frac(style.sliders_rect)
	var row_h := area.size.y / _rows()
	return Rect2(area.position + Vector2(0.0, i * row_h), Vector2(area.size.x, row_h))


func _track_rect(i: int) -> Rect2:
	var r := _row_rect(i)
	var label_w := r.size.x * style.slider_label_fraction
	var h := style.slider_track_height
	return Rect2(r.position + Vector2(label_w, (r.size.y - h) * 0.5), Vector2(r.size.x - label_w, h))


# ---------- drawing ----------

func _all_aligned_now() -> bool:
	for i in _rows():
		if absf(_err(i)) > lock_tolerance:
			return false
	return true


func _draw() -> void:
	if not active:
		return
	var s := style
	var full := Rect2(Vector2.ZERO, size)
	var font: Font = s.font if s.font else ThemeDB.fallback_font

	if s.background_texture:
		draw_texture_rect(s.background_texture, full, false)
	elif s.show_backdrop:
		draw_rect(full, s.backdrop_color)

	if s.show_panel:
		var p := _frac(s.panel_rect)
		draw_rect(p, s.panel_color)
		draw_rect(p, s.border_color, false, s.border_width)

	if s.show_title:
		draw_string(font, s.title_position * size, s.title_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, s.title_size, s.border_color)

	_draw_wave(s)

	if s.show_sliders:
		for i in _rows():
			_draw_slider(i, font)

	if s.show_meter:
		var meter := _frac(s.meter_rect)
		draw_rect(meter, s.meter_background_color)
		draw_rect(Rect2(meter.position, Vector2(meter.size.x * sync, meter.size.y)),
			s.meter_locked_color if sync > 0.95 else s.meter_color)
		draw_string(font, meter.position + Vector2(0, -6), s.meter_label,
			HORIZONTAL_ALIGNMENT_LEFT, -1, s.meter_label_size, s.border_color)

	if s.show_timer and time_limit > 0.0:
		var frac := clampf(_time_left / time_limit, 0.0, 1.0)
		var tb := _frac(s.timer_rect)
		draw_rect(tb, s.meter_background_color)
		draw_rect(Rect2(tb.position, Vector2(tb.size.x * frac, tb.size.y)),
			s.timer_low_color if frac < s.timer_low_fraction else s.timer_color)

	if s.overlay_texture:
		draw_texture_rect(s.overlay_texture, full, false)


func _draw_wave(s: RadioStyle) -> void:
	var wr := _wave_rect()
	draw_rect(wr, s.wave_background_color)

	if s.show_graticule:
		for gx in s.graticule_columns + 1:
			var x := wr.position.x + wr.size.x * gx / float(s.graticule_columns)
			draw_line(Vector2(x, wr.position.y), Vector2(x, wr.end.y), s.graticule_color, 1.0)
		for gy in s.graticule_rows + 1:
			var y := wr.position.y + wr.size.y * gy / float(s.graticule_rows)
			draw_line(Vector2(wr.position.x, y), Vector2(wr.end.x, y), s.graticule_color, 1.0)
		draw_line(Vector2(wr.position.x, wr.get_center().y), Vector2(wr.end.x, wr.get_center().y),
			s.graticule_center_color, 1.0)
		draw_line(Vector2(wr.get_center().x, wr.position.y), Vector2(wr.get_center().x, wr.end.y),
			s.graticule_center_color, 1.0)

	var col := s.good_color if _all_aligned_now() else s.wave_color
	if _payoff_time >= 0.0:
		col = s.good_color.lerp(s.locked_color, clampf(_payoff_time / payoff_delay, 0.0, 1.0))

	# faint target behind, yours on top
	draw_polyline(_wave_points(wr, targets[0], targets[1], targets[2]), s.ghost_color, s.ghost_width)
	var pts := _wave_points(wr, values[0], values[1], values[2])
	var bright := _flicker(pts.size(), 0.0) if s.scope_enabled else PackedFloat32Array()
	if s.glow_enabled:
		_draw_wave_line(pts, Color(col, s.glow_strength * 0.45), s.glow_width, bright)
		_draw_wave_line(pts, Color(col, s.glow_strength), s.glow_width * 0.55, bright)
	if s.scope_enabled:
		# the beam never lands in exactly the same place twice
		for k in s.retrace_count:
			var rp := _wave_points(wr, values[0], values[1], values[2],
					randfn(0.0, s.jitter_x), randfn(0.0, s.jitter_y))
			_draw_wave_line(rp, Color(col, s.retrace_alpha), s.line_width,
					_flicker(rp.size(), randf() * 10.0))
	_draw_wave_line(pts, col, s.line_width, bright)

## Draws a polyline, dimming each point by its brightness (1 = full). Empty = flat color.
func _draw_wave_line(pts: PackedVector2Array, col: Color, width: float,
		bright: PackedFloat32Array) -> void:
	if bright.is_empty():
		draw_polyline(pts, col, width)
		return
	var cols := PackedColorArray()
	cols.resize(pts.size())
	for i in pts.size():
		cols[i] = Color(col, col.a * bright[i])
	draw_polyline_colors(pts, cols, width)

## Per-point brightness: slow drifting patches plus a little random shimmer.
func _flicker(n: int, seed_offset: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var t: float = Time.get_ticks_msec() / 1000.0 * style.flicker_speed + seed_offset
	for i in n:
		var u := i / float(maxi(n - 1, 1))
		var v := sin(u * 23.0 + t) * 0.5 + sin(u * 51.0 - t * 1.7) * 0.3 \
				+ (randf() - 0.5) * 0.4
		out[i] = 1.0 - style.flicker_strength * (0.5 + 0.5 * clampf(v, -1.0, 1.0))
	return out

func _draw_slider(i: int, font: Font) -> void:
	var s := style
	var aligned := absf(_err(i)) <= lock_tolerance
	var col := s.good_color if aligned else (s.select_color if i == selected else s.wave_color)
	var r := _row_rect(i)
	var track := _track_rect(i)
	draw_string(font, Vector2(r.position.x, track.get_center().y + s.label_size * 0.35),
		s.label_for(i), HORIZONTAL_ALIGNMENT_LEFT, -1, s.label_size, col)
	draw_rect(track, s.slider_track_color)
	var hx := track.position.x + values[i] * track.size.x
	var hs := s.slider_handle_size
	draw_rect(Rect2(hx - hs.x * 0.5, track.get_center().y - hs.y * 0.5, hs.x, hs.y), col)


## Smooth sine. AMPLITUDE = height, FREQUENCY = how many waves, PHASE = left/right shift.
func _wave_points(rect: Rect2, a: float, f: float, p: float,
		jitter_phase := 0.0, jitter_y := 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var amp := lerpf(style.amplitude_range.x, style.amplitude_range.y, a) * rect.size.y
	# more frequency = shorter wavelength
	var wavelength := lerpf(style.wavelength_range.x, style.wavelength_range.y, f) * rect.size.x
	var shift := (p if enable_phase else 0.0) + jitter_phase
	var cy := rect.get_center().y
	var step := maxf(style.point_spacing, 1.0)
	var x := 0.0
	while x <= rect.size.x:
		var y := sin((x / wavelength + shift) * TAU) * amp
		pts.append(Vector2(rect.position.x + x, cy - y + jitter_y))
		x += step
	return pts


## Signed distance from the target. Phase wraps, so the shortest way around counts.
func _err(i: int) -> float:
	var d := values[i] - targets[i]
	if i == 2:
		d = wrapf(d + 0.5, 0.0, 1.0) - 0.5
	return d


func _fit(i: int, v: float) -> float:
	return wrapf(v, 0.0, 1.0) if i == 2 else clampf(v, 0.0, 1.0)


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
