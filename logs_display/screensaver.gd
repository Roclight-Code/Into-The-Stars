extends Control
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
	if _holder == null or not is_visible_in_tree():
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
		halo.modulate.a = breathe * _dip
	_core.modulate.a = _dip
