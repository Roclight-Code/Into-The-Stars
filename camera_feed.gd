extends MeshInstance3D

enum Mode { LIVE_STREAM, PHOTO, ROLLING_SCAN }

@export var camera_mount: Node3D
@export var viewport: SubViewport             # live 3D view
@export var memory_viewport: SubViewport      # holds the picture as it gets built
@export var copier: ColorRect
@export var camera: Camera3D
@export var edge_quad: MeshInstance3D
@export var mode := Mode.ROLLING_SCAN : set = set_mode
@export var edge_view := false : set = set_edge_view
@export var scan_duration := 3.0
@export var scan_rows := 24
@export var capture_on_start := true
@export var chroma_amount := 0.012

var _mat: ShaderMaterial        # monitor
var _copy_mat: ShaderMaterial   # copier
var _t := 0.0
var _scanning := false
var _head_prev := -1.0
var _finish_frames := 0
var _warmup := 0
var _ready_done := false

func _ready() -> void:
	_mat = material_override as ShaderMaterial
	_copy_mat = copier.material as ShaderMaterial
	if camera_mount == null:
		camera_mount = get_tree().get_first_node_in_group("exterior_camera_mount")

	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	memory_viewport.transparent_bg = true
	memory_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
	memory_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED

	_copy_mat.set_shader_parameter("live", viewport.get_texture())
	_copy_mat.set_shader_parameter("aspect", float(viewport.size.x) / float(viewport.size.y))
	_copy_mat.set_shader_parameter("rows", float(scan_rows))
	_mat.set_shader_parameter("feed", memory_viewport.get_texture())
	_mat.set_shader_parameter("scan_rows", scan_rows)
	_mat.set_shader_parameter("scan_progress", 0.0)
	set_edge_view(edge_view)
	_ready_done = true
	if capture_on_start:
		capture()

# Boots the screen: the laser sweeps down. What it reveals depends on the mode:
#   Live Stream  - uncovers a feed that keeps running afterwards
#   Photo        - snaps one picture instantly, then uncovers it
#   Rolling Scan - builds the picture row by row as the laser passes
func capture() -> void:
	_follow_mount()
	_t = 0.0
	_head_prev = -1.0
	_finish_frames = 0
	_warmup = 2 if mode == Mode.PHOTO else 0
	_scanning = true
	_mat.set_shader_parameter("scan_progress", 0.0)
	_copy_mat.set_shader_parameter("head_prev", -1.0)
	_copy_mat.set_shader_parameter("head", float(scan_rows) + 1.0 if mode == Mode.LIVE_STREAM else -1.0)
	memory_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE   # wipe the previous picture
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	memory_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS

func _process(delta: float) -> void:
	if _finish_frames > 0:
		_finish_frames -= 1
		if _finish_frames == 0:
			viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
			memory_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return

	if mode == Mode.LIVE_STREAM:
		_follow_mount()
		_copy_mat.set_shader_parameter("head_prev", -1.0)
		_copy_mat.set_shader_parameter("head", float(scan_rows) + 1.0)   # copy the whole frame, every frame
		if _scanning:
			_t += delta
			var p := clampf(_t / scan_duration, 0.0, 1.0)
			_mat.set_shader_parameter("scan_progress", p)
			if p >= 1.0:
				_scanning = false
		return

	if not _scanning:
		return

	_follow_mount()          # the camera is bolted to the rover, so it moves during the scan

	if _warmup > 0:
		_warmup -= 1
		return

	_t += delta
	var progress := clampf(_t / scan_duration, 0.0, 1.0)
	var head := progress * float(scan_rows)
	if progress >= 1.0 or mode == Mode.PHOTO:
		head = float(scan_rows) + 1.0     # copy everything that's left (all of it, for a photo)

	_copy_mat.set_shader_parameter("head_prev", _head_prev)
	_copy_mat.set_shader_parameter("head", head)
	_head_prev = head
	_mat.set_shader_parameter("scan_progress", progress)

	if progress >= 1.0:
		_scanning = false
		_finish_frames = 2        # render two more frames so the last rows land, then switch off

func _follow_mount() -> void:
	if camera_mount:
		camera.global_transform = camera_mount.global_transform

func set_mode(v: Mode) -> void:
	mode = v
	if _ready_done:
		capture()

func set_edge_view(v: bool) -> void:
	edge_view = v
	if edge_quad:
		edge_quad.visible = v
	if _copy_mat:
		_copy_mat.set_shader_parameter("chroma", 0.0 if v else chroma_amount)
	if _ready_done and mode != Mode.LIVE_STREAM:
		capture()    # a held picture won't change on its own, so retake it

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F10:
		capture()
