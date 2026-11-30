extends Control
## Everything that appears on the terminal screen while it is hacked:
## a video layer (or fake static) and corrupted messages popping up around the screen.
## Add this as a child of LogsDisplay, between HBox and Scanlines, so the scanlines draw on top.
## LogsDisplay calls set_hacked() and set_intensity(); nothing here talks to the 3D world.

const VIDEO_SHADER := preload("res://logs_display/video_overlay.gdshader")
const EYE_SHADER := preload("res://logs_display/eye_overlay.gdshader")

@export_group("Video")
## Ogg Theora (.ogv) file from the art team. Leave empty to get fake static instead.
@export var video: VideoStream
## Muted by default. The video's own sound is not 3D, it just plays in the player's ears.
@export var video_volume_db := -80.0
@export_range(0.0, 1.0) var video_max_strength := 0.6
@export var video_tint := Color(0.4, 1.0, 0.6)

@export_group("Eye")
## Video of an eye (Ogg Theora, .ogv). Leave empty for no eye. Make it loop cleanly: end on the pose it starts on.
@export var eye_video: VideoStream
@export var eye_video_volume_db := -80.0
## The eye fades in as the hack gets stronger: invisible below the first value, full strength above it plus 0.25.
@export_range(0.0, 1.0) var eye_min_intensity := 0.4
@export_range(0.0, 1.0) var eye_max_strength := 0.9
## Width-to-height of the video file (16:9 = 1.78, square = 1.0), so it isn't stretched.
@export var eye_aspect := 1.778
## 1 = as large as fits the screen. Smaller shrinks it around the middle of the screen.
@export_range(0.1, 2.0, 0.05) var eye_scale := 0.9
## Moves the eye away from the middle of the screen, in pixels.
@export var eye_offset := Vector2.ZERO
@export var eye_tint := Color(0.7, 1.0, 0.8)
@export_range(0.0, 1.0) var eye_tint_amount := 0.5
@export_range(0.5, 2.5) var eye_contrast := 1.2
## 1 = the dark parts of the video turn see-through, so the eye floats on the screen.
@export_range(0.0, 1.0) var eye_dark_key := 0.5
## How far in from the edge the eye starts fading into black.
@export_range(0.01, 1.0) var eye_edge_softness := 0.35

@export_group("Messages")
@export var messages: PackedStringArray = [
	"I SEE YOU", "SIGNAL LOST", "IT IS HERE", "DO NOT LOOK AWAY",
	"CONNECTION COMPROMISED", "WE ARE WATCHING", "NO ONE IS COMING",
]
## Leave empty to use the console's theme font (the art team's font works here too).
@export var font: Font
@export var font_size_range := Vector2i(28, 72)
@export var text_color := Color(0.5, 1.0, 0.7)
## Letters that corrupted characters get swapped for. Pick glyphs your font has (no square brackets).
@export var glyph_pool := "#@%&$?!/\\|<>^~*+=0123456789ABCDEF"
## Share of letters that are swapped: starts at the first value, reaches the second at full hack.
@export var scramble_range := Vector2(0.05, 0.5)
@export var scramble_interval := 0.12
@export var max_messages := 6
## Seconds a message stays on screen / waits before the next one (random between the two numbers).
@export var message_hold := Vector2(0.6, 2.0)
@export var message_gap := Vector2(0.2, 1.0)

@export_group("Glitch bars")
## Thin bright bars that blink across the screen. They give the screen shader something to tear.
@export var bars_max := 6
@export var bar_color := Color(0.4, 1.0, 0.6, 0.35)
@export var bar_life := Vector2(0.15, 0.6)

var _hacked := false
var _intensity := 0.0
var _video_node: Control
var _video_material: ShaderMaterial
var _eye_holder: AspectRatioContainer
var _eye_player: VideoStreamPlayer
var _eye_material: ShaderMaterial
var _slots: Array[Dictionary] = []   # {label, base, life, age, scramble_t}
var _spawn_timer := 0.0
var _effect := CorruptEffect.new()
var _bars: Array[Dictionary] = []    # {rect, life, age}
var _bar_timer := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_build_video_layer()
	_build_eye_layer()
	_build_text_slots()
	_build_bars()


func _build_video_layer() -> void:
	_video_material = ShaderMaterial.new()
	_video_material.shader = VIDEO_SHADER
	_video_material.set_shader_parameter("tint", video_tint)
	_video_material.set_shader_parameter("strength", 0.0)

	if video != null:
		var player := VideoStreamPlayer.new()
		player.stream = video
		player.expand = true
		player.loop = true
		player.volume_db = video_volume_db
		_video_node = player
	else:
		_video_node = ColorRect.new()
		_video_material.set_shader_parameter("procedural", 1.0)

	_video_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_video_node.material = _video_material
	add_child(_video_node)
	_video_node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _build_eye_layer() -> void:
	if eye_video == null:
		return
	# The container keeps the video's proportions; the player inside fills it.
	_eye_holder = AspectRatioContainer.new()
	_eye_holder.ratio = eye_aspect
	_eye_holder.stretch_mode = AspectRatioContainer.STRETCH_FIT
	_eye_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_eye_holder)
	_eye_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_eye_holder.pivot_offset = get_viewport_rect().size * 0.5
	_eye_holder.scale = Vector2.ONE * eye_scale
	_eye_holder.position += eye_offset

	_eye_material = ShaderMaterial.new()
	_eye_material.shader = EYE_SHADER
	_eye_material.set_shader_parameter("strength", 0.0)
	_eye_material.set_shader_parameter("tint", eye_tint)
	_eye_material.set_shader_parameter("tint_amount", eye_tint_amount)
	_eye_material.set_shader_parameter("contrast", eye_contrast)
	_eye_material.set_shader_parameter("dark_key", eye_dark_key)
	_eye_material.set_shader_parameter("edge_softness", eye_edge_softness)

	_eye_player = VideoStreamPlayer.new()
	_eye_player.stream = eye_video
	_eye_player.expand = true
	_eye_player.loop = true
	_eye_player.volume_db = eye_video_volume_db
	_eye_player.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_eye_player.material = _eye_material
	_eye_holder.add_child(_eye_player)


func _build_text_slots() -> void:
	for i in max_messages:
		var label := RichTextLabel.new()
		label.bbcode_enabled = true
		label.fit_content = true
		label.scroll_active = false
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.install_effect(_effect)
		label.visible = false
		label.add_theme_color_override("default_color", text_color)
		if font != null:
			label.add_theme_font_override("normal_font", font)
		add_child(label)
		_slots.append({"label": label, "base": "", "life": 0.0, "age": 0.0, "scramble_t": 0.0})


func _build_bars() -> void:
	for i in bars_max:
		var rect := ColorRect.new()
		rect.color = bar_color
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.visible = false
		add_child(rect)
		_bars.append({"rect": rect, "life": 0.0, "age": 0.0})


func set_hacked(on: bool) -> void:
	_hacked = on
	visible = on
	if on:
		_spawn_timer = 0.0
		if _video_node is VideoStreamPlayer:
			(_video_node as VideoStreamPlayer).play()
		if _eye_player:
			_eye_player.play()
	else:
		if _video_node is VideoStreamPlayer:
			(_video_node as VideoStreamPlayer).stop()
		if _eye_player:
			_eye_player.stop()
		for s in _slots:
			s["life"] = 0.0
			(s["label"] as RichTextLabel).visible = false
		for b in _bars:
			b["life"] = 0.0
			(b["rect"] as ColorRect).visible = false


func set_intensity(v: float) -> void:
	_intensity = v
	_video_material.set_shader_parameter("strength", v * video_max_strength)
	if _eye_material:
		var fade := smoothstep(eye_min_intensity, eye_min_intensity + 0.25, v)
		_eye_material.set_shader_parameter("strength", fade * eye_max_strength)


func _update_bars(delta: float) -> void:
	var allowed := ceili(bars_max * _intensity)
	var active := 0
	for b in _bars:
		if b["life"] > 0.0:
			active += 1
	_bar_timer -= delta
	if _bar_timer <= 0.0 and active < allowed:
		_bar_timer = randf_range(0.1, 0.5) / maxf(_intensity, 0.2)
		for b in _bars:
			if b["life"] > 0.0:
				continue
			var area := get_viewport_rect().size
			var rect: ColorRect = b["rect"]
			rect.size = Vector2(randf_range(0.2, 1.0) * area.x, randf_range(2.0, 14.0))
			rect.position = Vector2(randf() * (area.x - rect.size.x), randf() * area.y)
			rect.modulate.a = 0.0
			rect.visible = true
			b["life"] = randf_range(bar_life.x, bar_life.y)
			b["age"] = 0.0
			break
	for b in _bars:
		if b["life"] <= 0.0:
			continue
		b["life"] -= delta
		b["age"] += delta
		var rect: ColorRect = b["rect"]
		if b["life"] <= 0.0:
			rect.visible = false
			continue
		rect.modulate.a = clampf(minf(b["age"] / 0.06, b["life"] / 0.1), 0.0, 1.0)


func _process(delta: float) -> void:
	if not _hacked:
		return
	_update_bars(delta)
	if messages.is_empty():
		return

	# More messages at once as the hack gets stronger.
	var allowed := ceili(max_messages * _intensity)
	var active := 0
	for s in _slots:
		if s["life"] > 0.0:
			active += 1

	_spawn_timer -= delta
	if _spawn_timer <= 0.0 and active < allowed:
		_spawn_message()
		_spawn_timer = randf_range(message_gap.x, message_gap.y) / maxf(_intensity, 0.2)

	for s in _slots:
		if s["life"] <= 0.0:
			continue
		s["life"] -= delta
		s["age"] += delta
		var label: RichTextLabel = s["label"]
		if s["life"] <= 0.0:
			label.visible = false
			continue
		# Smooth fade in and out (no hard blinking).
		label.modulate.a = clampf(minf(s["age"] / 0.2, s["life"] / 0.3), 0.0, 1.0)
		s["scramble_t"] -= delta
		if s["scramble_t"] <= 0.0:
			s["scramble_t"] = scramble_interval
			_set_text(label, s["base"])


func _spawn_message() -> void:
	for s in _slots:
		if s["life"] > 0.0:
			continue
		var label: RichTextLabel = s["label"]
		s["base"] = messages[randi() % messages.size()]
		s["life"] = randf_range(message_hold.x, message_hold.y)
		s["age"] = 0.0
		s["scramble_t"] = 0.0
		label.add_theme_font_size_override("normal_font_size", randi_range(font_size_range.x, font_size_range.y))
		_set_text(label, s["base"])
		label.modulate.a = 0.0
		label.visible = true
		var area := get_viewport_rect().size
		label.position = Vector2(randf() * area.x * 0.8, randf() * area.y * 0.9)
		return


func _set_text(label: RichTextLabel, base: String) -> void:
	var amount := lerpf(scramble_range.x, scramble_range.y, _intensity)
	var out := ""
	for ch in base:
		if ch != " " and not glyph_pool.is_empty() and randf() < amount:
			out += glyph_pool[randi() % glyph_pool.length()]
		else:
			out += ch
	label.text = "[corrupt amount=4]%s[/corrupt]" % out
