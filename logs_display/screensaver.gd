extends Control
signal sound_requested(stream: AudioStream)
## Screensaver shown on the terminal whenever nobody is using it.
## Placeholder: neon text on black. When the art team delivers the animated screensaver,
## drag the video into the Video slot (Ogg Theora, .ogv) and the neon text switches off.
## Add this as a child of LogsDisplay, between HBox and HackOverlay.
## LogsDisplay shows and hides it; nothing else needs to call into it.

@export var text := "SERA"
@export var neon_color := Color(1.0, 0.2, 0.7)
## Leave empty to use the console's theme font.
@export var font: Font
@export var font_size := 150
## The text slowly wanders around by this many pixels (also keeps one spot from staying lit).
@export var drift := Vector2(30.0, 20.0)
@export var glow_layers := 3
## Outline growth per glow layer, in pixels.
@export var glow_spread := 7

enum AlertStyle { SERA_THEN_MESSAGE, CORNER_MESSAGE }

@export_group("New Logs Alert")
## SERA_THEN_MESSAGE: SERA blinks twice, gives way to the message, then returns.
## CORNER_MESSAGE: SERA stays put, a small message blinks in the top left.
@export var alert_style := AlertStyle.SERA_THEN_MESSAGE
@export var alert_text := "NEW LOGS AVAILABLE"
@export var alert_font_size := 60   ## size when the message takes SERA's place
@export var corner_font_size := 28
@export var corner_margin := Vector2(40.0, 30.0)
## Wait before the first alert after new logs arrive (or the screensaver returns).
@export var alert_first_delay := 1.0
## How long plain SERA stays on screen between alerts. Shorter = message shows up more often.
@export var alert_rest_time := 5.0
## How many slow blinks SERA does before the message. 0 = go straight to the message.
@export var sera_blinks := 2
## How many times the message flashes.
@export var message_blinks := 3
## How long each message flash stays lit, in seconds.
@export var message_hold_time := 0.45
@export_group("Alert Sounds")
@export var sound_off: AudioStream      ## SERA going dark
@export var sound_on: AudioStream       ## SERA lighting back up
@export var sound_message: AudioStream  ## each flash of the message
## Seconds per fade of SERA's slow blinks.
@export var sera_blink_time := 0.7

@export_group("Video (later)")
@export var video: VideoStream
@export var video_volume_db := -80.0

var _holder: Control
var _halos: Array[Label] = []
var _core: Label
var _video: VideoStreamPlayer
var _time := 0.0
var _dip := 1.0          # 1 = normal, dips briefly now and then like a tired neon tube
var _dip_timer := 4.0

var _msg: Label
var _msg_alpha := 0.0
var _sera_alpha := 1.0
var _alert_tween: Tween

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	var black := ColorRect.new()
	black.color = Color.BLACK
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(black)
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	if video != null:
		_build_video()
	else:
		_build_neon()

	_build_message()
	var logs := get_parent()
	if logs != null and logs.has_signal("unread_changed"):
		logs.connect("unread_changed", _sync_alert.unbind(1))
	visibility_changed.connect(_sync_alert)
	_sync_alert.call_deferred()


func _build_video() -> void:
	_video = VideoStreamPlayer.new()
	_video.stream = video
	_video.expand = true
	_video.loop = true
	_video.volume_db = video_volume_db
	_video.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_video)
	_video.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_video.play()
	# Don't decode video while the screensaver is hidden.
	visibility_changed.connect(func(): _video.paused = not is_visible_in_tree())


func _build_neon() -> void:
	_holder = Control.new()
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_holder)
	_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Soft glow: wide, faint outlines drawn first, the bright tube on top.
	for i in glow_layers:
		var layer := glow_layers - i
		var halo := _make_label()
		halo.add_theme_color_override("font_color", Color(neon_color, 0.0))
		halo.add_theme_color_override("font_outline_color", Color(neon_color, 0.12))
		halo.add_theme_constant_override("outline_size", glow_spread * layer)
		_halos.append(halo)

	_core = _make_label()
	_core.add_theme_color_override("font_color", neon_color.lerp(Color.WHITE, 0.75))
	_core.add_theme_color_override("font_outline_color", neon_color)
	_core.add_theme_constant_override("outline_size", 4)


func _make_label() -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	if font != null:
		label.add_theme_font_override("font", font)
	_holder.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return label


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_msg.modulate.a = _msg_alpha
	if _holder == null:
		return
	_time += delta
	_holder.position = Vector2(sin(_time * 0.13) * drift.x, cos(_time * 0.09) * drift.y)

	# Slow glow breathing, plus a rare soft dip. No fast flicker on purpose.
	_dip_timer -= delta
	if _dip_timer <= 0.0:
		_dip_timer = randf_range(6.0, 12.0)
		var tw := create_tween()
		tw.tween_property(self, "_dip", 0.55, 0.25)
		tw.tween_property(self, "_dip", 1.0, 0.45)
	var breathe := 0.7 + 0.3 * sin(_time * 1.8)
	for halo in _halos:
		halo.modulate.a = breathe * _dip * _sera_alpha
	_core.modulate.a = _dip * _sera_alpha

func _corner_mode() -> bool:
	# Video mode has no SERA text to blink, so it always uses the corner message.
	return alert_style == AlertStyle.CORNER_MESSAGE or _holder == null


func _build_message() -> void:
	_msg = Label.new()
	_msg.text = alert_text
	_msg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_msg.modulate.a = 0.0
	if font != null:
		_msg.add_theme_font_override("font", font)
	_msg.add_theme_color_override("font_color", neon_color.lerp(Color.WHITE, 0.75))
	_msg.add_theme_color_override("font_outline_color", neon_color)
	_msg.add_theme_constant_override("outline_size", 3)
	add_child(_msg)
	if _corner_mode():
		_msg.add_theme_font_size_override("font_size", corner_font_size)
		_msg.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		_msg.position = corner_margin
	else:
		_msg.add_theme_font_size_override("font_size", alert_font_size)
		_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_msg.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_msg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Starts, restarts or stops the alert depending on unread logs and visibility.
func _sync_alert() -> void:
	var logs := get_parent()
	var unread := 0
	if logs != null and logs.has_method("get_unread_total"):
		unread = int(logs.call("get_unread_total"))
	_stop_alert()
	if unread > 0 and is_visible_in_tree():
		_start_alert()


func _stop_alert() -> void:
	if _alert_tween:
		_alert_tween.kill()
	_alert_tween = null
	_msg_alpha = 0.0
	_sera_alpha = 1.0

func _play_sound(stream: AudioStream) -> void:
	if stream != null:
		sound_requested.emit(stream)

func _start_alert() -> void:
	_alert_tween = create_tween()
	_alert_tween.tween_interval(alert_first_delay)
	_alert_tween.tween_callback(_play_cycle)

func _play_cycle() -> void:
	_alert_tween = create_tween()
	var t := _alert_tween
	if _corner_mode():
		t.set_loops()
		t.tween_callback(_play_sound.bind(sound_message))
		t.tween_property(self, "_msg_alpha", 1.0, 0.6)
		t.tween_property(self, "_msg_alpha", 0.15, 0.6)
		return
	for i in sera_blinks:   # SERA blinks slowly
		t.tween_callback(_play_sound.bind(sound_off))
		t.tween_property(self, "_sera_alpha", 0.0, sera_blink_time)
		t.tween_callback(_play_sound.bind(sound_on))
		t.tween_property(self, "_sera_alpha", 1.0, sera_blink_time)
	t.tween_callback(_play_sound.bind(sound_off))
	t.tween_property(self, "_sera_alpha", 0.0, sera_blink_time)
	for i in message_blinks:   # then the message flashes
		t.tween_callback(_play_sound.bind(sound_message))
		t.tween_property(self, "_msg_alpha", 1.0, 0.12)
		t.tween_interval(message_hold_time)
		t.tween_property(self, "_msg_alpha", 0.0, 0.12)
		t.tween_interval(0.3)
	t.tween_callback(_play_sound.bind(sound_on))
	t.tween_property(self, "_sera_alpha", 1.0, sera_blink_time)
	t.tween_interval(alert_rest_time)
	t.tween_callback(_play_cycle)
