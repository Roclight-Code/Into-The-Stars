extends CanvasLayer

@onready var _frame: Control = $FrameShake

# --- Visor wear (shows up in the Inspector on the HelmetOverlay node) ---
# Names match the shader uniforms so one helper can push them all.

@export_group("Scratches")
@export_range(0.0, 1.0, 0.01) var scratch_amount := 0.0:
	set(v):
		scratch_amount = clampf(v, 0.0, 1.0)
		_push(&"scratch_amount")
@export_range(0.0, 1.0, 0.01) var scratch_opacity := 0.6:
	set(v):
		scratch_opacity = v
		_push(&"scratch_opacity")
@export_range(0.25, 4.0, 0.05) var scratch_scale := 1.0:
	set(v):
		scratch_scale = v
		_push(&"scratch_scale")
@export var glint_pos := Vector2(0.5, 0.3):   # screen UV of the light scratches flare toward
	set(v):
		glint_pos = v
		_push(&"glint_pos")

@export_group("Oil")
@export_range(0.0, 1.0, 0.01) var oil_amount := 0.0:
	set(v):
		oil_amount = clampf(v, 0.0, 1.0)
		_push(&"oil_amount")
@export_range(0.0, 1.0, 0.01) var oil_opacity := 0.15:
	set(v):
		oil_opacity = v
		_push(&"oil_opacity")
@export_range(0.0, 6.0, 0.1) var oil_blur := 2.5:
	set(v):
		oil_blur = v
		_push(&"oil_blur")
@export_range(0.0, 0.1, 0.001) var oil_distortion := 0.02:
	set(v):
		oil_distortion = v
		_push(&"oil_distortion")

@export_group("Dirt")
@export_range(0.0, 1.0, 0.01) var dirt_amount := 0.0:
	set(v):
		dirt_amount = clampf(v, 0.0, 1.0)
		_push(&"dirt_amount")
@export_range(0.0, 1.0, 0.01) var dirt_opacity := 0.5:
	set(v):
		dirt_opacity = v
		_push(&"dirt_opacity")

@export_group("Pattern")
@export var wear_seed := 1.0:   # change for a different random layout of scratches/smears
	set(v):
		wear_seed = v
		_push(&"wear_seed")

const _SYNCED: Array[StringName] = [
	&"scratch_amount", &"scratch_opacity", &"scratch_scale", &"glint_pos",
	&"oil_amount", &"oil_opacity", &"oil_blur", &"oil_distortion",
	&"dirt_amount", &"dirt_opacity", &"wear_seed",
]

const BAR_PARAMS: Array[StringName] = [&"frame_color", &"frame_top", &"frame_side", &"frame_bottom",
		&"corner_radius", &"edge_softness", &"frame_slam", &"cheek_center", &"cheek_radius",
		&"cheek_boost", &"cheek_rest", &"shake_offset", &"shake_roll"]

# ---- Stumble jolt + cracks ----
@export_group("Stumble")
@export var jolt_offset := 0.04          # peak visor slide at strength 1 (fraction of screen height)
@export var jolt_roll_degrees := 3.0
@export var jolt_stiffness := 85.0       # lower than the camera spring, so the visor lags and sloshes
@export var jolt_damping := 6.0
@export var crack_textures: Array[Texture2D] = []   # your broken-glass photos; reused if fewer than 4
@export var frame_oversize := 1.05   # frame is drawn this much bigger than the screen so its edges stay hidden
@export var frame_oversize_x := 1.10   # extra width so the frame can slide sideways without showing its end
@export var slam_depth := 0.12        # how far the helmet edge shows at full slam (screen heights)
@export var slam_stiffness := 90.0
@export var slam_damping := 16.0      # higher = holds, then slides back; lower = bounces
@export var cheek_pad_enabled := true
@export_range(0.0, 1.0, 0.01) var crack_opacity := 0.85:
	set(v):
		crack_opacity = v
		_push(&"crack_opacity")

@export_group("Impact effects")
@export var chroma_pulse := true
@export_range(0.0, 0.05, 0.001) var chroma_pulse_peak := 0.012       # strength
@export_range(0.05, 12.0, 0.01, "suffix:s") var chroma_pulse_time := 0.35   # duration
@export var ghost_pulse := true
@export_range(0.0, 1.0, 0.01) var ghost_peak := 0.6                  # strength (how visible the echo is)
@export_range(0.0, 0.05, 0.001) var ghost_distance := 0.015          # how far the echo sits from the image
@export_range(0.05, 12.0, 0.01, "suffix:s") var ghost_time := 0.5     # duration

var _edge_mat: ShaderMaterial
var _chroma_base := 0.0
var _chroma_t := 0.0
var _ghost_t := 0.0
var _ghost_dir := 1.0

const MAX_CRACKS := 4   # must match crack_points[4] in the shader
const MERGE_DIST := 0.18   # how close (screen UV) counts as the same crack

var _jolt := Vector3.ZERO        # x, y = slide, z = roll (radians)
var _jolt_vel := Vector3.ZERO
var _cracks: Array[Vector3] = [] # x, y = screen UV, z = severity

var _mat: ShaderMaterial
var _tweens := {}

var _tex_offset := 0

var _slam := Vector2.ZERO             # x = left edge, y = right edge, 0..1
var _slam_vel := Vector2.ZERO

var _bars_mat: ShaderMaterial

func _ready() -> void:
	_mat = $Visor.material as ShaderMaterial
	for param in _SYNCED:
		_push(param)
	_push(&"crack_opacity")
	_push_cracks()
	_push_crack_textures()
	_setup_bars()
	_setup_edge_fx()

func _process(delta: float) -> void:
	if not _mat:
		return
	delta = minf(delta, 0.05)
	_jolt_vel += (-jolt_stiffness * _jolt - jolt_damping * _jolt_vel) * delta
	_jolt += _jolt_vel * delta
	_slam_vel += (-slam_stiffness * _slam - slam_damping * _slam_vel) * delta
	_slam += _slam_vel * delta
	var fs = _mat.get_shader_parameter(&"frame_side")
	var hidden := 0.4 if fs == null else maxf(-float(fs), 0.0)   # how far the edge sits off-screen at rest
	_mat.set_shader_parameter(&"frame_slam",
			Vector2(maxf(_slam.x, 0.0), maxf(_slam.y, 0.0)) * (hidden + slam_depth))
	var vp := get_viewport().get_visible_rect().size
	var h := vp.y
	var sx := frame_oversize_x
	var sy := frame_oversize
	var margin := Vector2(vp.x * (sx - 1.0), vp.y * (sy - 1.0)) * 0.5
	var max_roll := asin(clampf(margin.y / (vp.x * 0.5 * sx), 0.0, 1.0))
	var roll := clampf(_jolt.z, -max_roll, max_roll)
	var lift := Vector2(vp.y * 0.5 * sy, vp.x * 0.5 * sx) * absf(sin(roll))
	var slide := Vector2(_jolt.x, _jolt.y) * h
	slide.x = clampf(slide.x, -(margin.x - lift.x), margin.x - lift.x)
	slide.y = clampf(slide.y, -(margin.y - lift.y), margin.y)
	# the glass layer uses the same motion as the frame, so the two stay connected
	_mat.set_shader_parameter(&"shake_offset", slide / h)
	_mat.set_shader_parameter(&"shake_roll", roll)
	_frame.pivot_offset = _frame.size * 0.5
	_frame.scale = Vector2(sx, sy)
	_frame.position = slide
	_frame.rotation = roll
	if not cheek_pad_enabled:
		_mat.set_shader_parameter(&"cheek_boost", 0.0)
		_mat.set_shader_parameter(&"cheek_rest", -1.0)
	if _bars_mat:
		for n in BAR_PARAMS:
			var v = _mat.get_shader_parameter(n)
			if v != null:
				_bars_mat.set_shader_parameter(n, v)
	var cam := get_viewport().get_camera_3d()
	if cam:
		_update_frame_light(cam)
	if _edge_mat:
		_chroma_t = move_toward(_chroma_t, 0.0, delta / maxf(chroma_pulse_time, 0.01))
		_ghost_t = move_toward(_ghost_t, 0.0, delta / maxf(ghost_time, 0.01))
		_edge_mat.set_shader_parameter(&"edge_chroma", _chroma_base + chroma_pulse_peak * _chroma_t * _chroma_t)
		_edge_mat.set_shader_parameter(&"ghost_amount", ghost_peak * _ghost_t * _ghost_t)
		_edge_mat.set_shader_parameter(&"ghost_offset", Vector2(_ghost_dir * ghost_distance, ghost_distance * 0.3) * _ghost_t)

# dir: x = push toward the player's right, y = push backward. Zero = random.
func jolt(dir: Vector2 = Vector2.ZERO, strength: float = 1.0) -> void:
	if dir.length() < 0.01:
		dir = Vector2.from_angle(randf() * TAU)
	dir = dir.normalized()
	var w := sqrt(jolt_stiffness)
	var roll := deg_to_rad(jolt_roll_degrees)
	_jolt_vel += Vector3(
			-dir.x * jolt_offset,
			-dir.y * jolt_offset,
			-dir.x * roll + randf_range(-0.3, 0.3) * roll) * w * strength


# New impact site while there's room, otherwise the weakest crack gets worse.
# Existing cracks also spread a little with every impact.
func add_crack(severity: float = 0.35, at_uv: Vector2 = Vector2(-1, -1)) -> void:
	var uv := at_uv
	if uv.x < 0.0:
		uv = Vector2(randf_range(0.2, 0.8), randf_range(0.2, 0.8))

	# near an existing crack? that one takes the hit
	var target := -1
	for i in _cracks.size():
		var d := Vector2((_cracks[i].x - uv.x) * 1.78, _cracks[i].y - uv.y).length()
		if d < MERGE_DIST:
			target = i
			break

	if target >= 0:
		_animate_crack(target, _cracks[target].z + severity)
	elif _cracks.size() < MAX_CRACKS:
		_cracks.append(Vector3(uv.x, uv.y, 0.0))
		_animate_crack(_cracks.size() - 1, severity)
	else:
		# visor is full: the weakest crack gets worse
		var weakest := 0
		for i in _cracks.size():
			if _cracks[i].z < _cracks[weakest].z:
				weakest = i
		_animate_crack(weakest, _cracks[weakest].z + severity)

# angle: 0 = hit dead ahead, +90° = right, -90° = left, ±180° = behind.
# Returns false when the hit was behind the player (nothing visible to crack).
func add_crack_from_angle(angle: float, severity: float = 0.35) -> bool:
	var a := absf(angle)
	if a > deg_to_rad(135.0):
		return false
	var x := 0.5 + sin(minf(a, PI * 0.5)) * 0.42 * signf(angle)
	add_crack(severity, Vector2(x, 0.5))
	return true

func clear_cracks() -> void:
	_cracks.clear()
	_tex_offset = randi()
	_push_cracks()
	_push_crack_textures()

func _animate_crack(i: int, target: float) -> void:
	target = clampf(target, 0.0, 1.0)
	var tw := create_tween()
	tw.tween_method(func(v: float): _set_crack_severity(i, v), _cracks[i].z, target, 0.15)


func _set_crack_severity(i: int, v: float) -> void:
	if i >= _cracks.size():
		return
	var c := _cracks[i]
	c.z = v
	_cracks[i] = c
	_push_cracks()


func _push_cracks() -> void:
	if not _mat:
		return
	var arr := PackedVector3Array()
	arr.resize(MAX_CRACKS)
	for i in _cracks.size():
		arr[i] = _cracks[i]
	_mat.set_shader_parameter(&"crack_points", arr)

func set_helmet_visible(v: bool) -> void:
	visible = v


# ---- Gameplay API ----
# duration > 0 fades the change in smoothly.

func add_scratches(amount: float = 0.1, duration: float = 0.0) -> void:
	_fade(&"scratch_amount", scratch_amount + amount, duration)

func add_oil(amount: float = 0.2, duration: float = 1.5) -> void:
	_fade(&"oil_amount", oil_amount + amount, duration)

func add_dirt(amount: float = 0.2, duration: float = 1.5) -> void:
	_fade(&"dirt_amount", dirt_amount + amount, duration)

# Wipe the visor. Scratches are permanent unless you pass include_scratches.
func clean(duration: float = 1.0, include_scratches: bool = false) -> void:
	_fade(&"oil_amount", 0.0, duration)
	_fade(&"dirt_amount", 0.0, duration)
	if include_scratches:
		_fade(&"scratch_amount", 0.0, duration)

# Point the scratch glint at a light, e.g. a flashlight's screen position.
func set_glint_screen_pos(screen_uv: Vector2) -> void:
	glint_pos = screen_uv


# ---- internals ----
func _push(param: StringName) -> void:
	if _mat:
		_mat.set_shader_parameter(param, get(param))

func _fade(prop: StringName, target: float, duration: float) -> void:
	target = clampf(target, 0.0, 1.0)
	if _tweens.has(prop) and _tweens[prop] is Tween:
		(_tweens[prop] as Tween).kill()
	if duration <= 0.0:
		set(prop, target)
		return
	var tw := create_tween()
	tw.tween_property(self, String(prop), target, duration)
	_tweens[prop] = tw

func _update_frame_light(cam: Camera3D) -> void:
	var mat := $FrameShake/Frame.material as ShaderMaterial
	var dir_sum := Vector3.ZERO
	var col_sum := Color(0, 0, 0, 0)
	for n in get_tree().get_nodes_in_group("frame_light"):
		var l := n as Light3D
		if l == null or not l.is_visible_in_tree():
			continue
		var to_light: Vector3
		var strength := l.light_energy
		if l is DirectionalLight3D:
			to_light = l.global_basis.z
		else:
			var offset := l.global_position - cam.global_position
			var dist := offset.length()
			var reach := 1.0
			if l is OmniLight3D:
				reach = (l as OmniLight3D).omni_range
			elif l is SpotLight3D:
				reach = (l as SpotLight3D).spot_range
			if dist >= reach:
				continue
			to_light = offset / maxf(dist, 0.001)
			strength *= pow(1.0 - dist / reach, 2.0)   # fades out toward the edge of its range
		var target := cam.global_position + to_light * 50.0
		if not (l is DirectionalLight3D):
			target = l.global_position
		var q := PhysicsRayQueryParameters3D.create(cam.global_position, target)
		var body := owner as CollisionObject3D
		if body:
			q.exclude = [body.get_rid()]     # don't let the player's own collider block the ray
		if not cam.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			continue
		var cs := cam.global_basis.inverse() * to_light
		var front := -cs.z                                  # +1 = straight ahead, 0 = beside you, -1 = behind
		strength *= smoothstep(-0.5, 0.25, front)           # fades out gradually as the light slides behind you
		cs.z = front
		dir_sum += cs * strength
		col_sum += l.light_color * strength
	if dir_sum.length() > 0.001:
		mat.set_shader_parameter("light_vec", dir_sum.normalized())
	var m := maxf(col_sum.r, maxf(col_sum.g, col_sum.b))
	if m > 1.5:
		col_sum = col_sum * (1.5 / m)
	col_sum.a = 1.0
	mat.set_shader_parameter("light_color", col_sum)

func _push_crack_textures() -> void:
	if not _mat:
		return
	var names: Array[StringName] = [&"crack_tex", &"crack_tex_1", &"crack_tex_2", &"crack_tex_3"]
	var list: Array = crack_textures
	if list.is_empty():
		# no list assigned: use the crack_tex already on the material for every slot
		var base = _mat.get_shader_parameter(&"crack_tex")
		if base == null:
			return
		list = [base]
	for i in MAX_CRACKS:
		_mat.set_shader_parameter(names[i], list[(i + _tex_offset) % list.size()])


# Crack where a point in the 3D world hit the helmet, e.g. the console corner you bumped.
func add_crack_at_world(world_pos: Vector3, severity: float = 0.35) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		add_crack(severity)
		return
	var local := cam.global_transform.affine_inverse() * world_pos   # camera space, -z = forward
	var uv: Vector2
	if local.z < -0.05:
		uv = cam.unproject_position(world_pos) / get_viewport().get_visible_rect().size
		uv = uv.clamp(Vector2(0.08, 0.08), Vector2(0.92, 0.92))
	else:
		# beside or behind the camera: put it on the edge, in that direction
		var dir := Vector2(local.x, -local.y)
		if dir.length() < 0.001:
			dir = Vector2.DOWN
		uv = Vector2(0.5, 0.5) + dir.normalized() * 0.42
	add_crack(severity, uv)

# Fallback when you only know the push direction (same x/y convention as jolt()).
func add_crack_from_push(push: Vector2, severity: float = 0.35) -> void:
	if push.y > 0.3:   # shoved backward: nothing in front to hit, so a random spot
		add_crack(severity)
		return
	add_crack(severity, Vector2(
			0.5 + push.x * 0.3 + randf_range(-0.06, 0.06),
			0.6 + randf_range(-0.06, 0.06)))

# angle: 0 = hit dead ahead, +90° = right, -90° = left. strength 0..1.
func slam(angle: float, strength: float = 1.0) -> void:
	if absf(angle) > deg_to_rad(135.0):
		return   # hit behind the player: nothing to see
	var dx := sin(angle)
	var front := maxf(cos(angle), 0.0)
	_slam = Vector2(
			clampf(maxf(-dx, 0.0) + front * 0.5, 0.0, 1.0),
			clampf(maxf(dx, 0.0) + front * 0.5, 0.0, 1.0)) * clampf(strength, 0.0, 1.0)
	_slam_vel = Vector2.ZERO

func _setup_bars() -> void:
	var rect := ColorRect.new()
	rect.name = "Bars"
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bars_mat = ShaderMaterial.new()
	_bars_mat.shader = preload("res://shaders/helmet_bars.gdshader")
	rect.material = _bars_mat
	add_child(rect)
	move_child(rect, _frame.get_index() + 1)   # right above the frame

func _setup_edge_fx() -> void:
	var rect := get_node_or_null("ColorRect")   # the full-screen edge-distortion node
	if rect and rect.material is ShaderMaterial:
		_edge_mat = rect.material
		var v = _edge_mat.get_shader_parameter(&"edge_chroma")
		_chroma_base = 0.0 if v == null else float(v)


# angle as in slam(): 0 = front, +90° = right, -90° = left. strength 0..1.
func impact_fx(angle: float, strength: float = 1.0) -> void:
	strength = clampf(strength, 0.0, 1.0)
	if chroma_pulse:
		_chroma_t = strength
	if ghost_pulse:
		_ghost_t = strength
		var dx := sin(angle)
		_ghost_dir = signf(dx) if absf(dx) > 0.2 else (1.0 if randf() > 0.5 else -1.0)
