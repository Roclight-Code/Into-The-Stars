extends MeshInstance3D

@export var camera_mount: Node3D
@export var viewport: SubViewport
@export var camera: Camera3D
@export var edge_quad: MeshInstance3D
@export var scan_duration := 3.0
@export var play_scan_on_start := true
@export var chroma_amount := 0.012
@export var edge_view := false : set = set_edge_view

var _mat: ShaderMaterial
var _tween: Tween

func _ready() -> void:
	_mat = material_override as ShaderMaterial
	if camera_mount == null:
		camera_mount = get_tree().get_first_node_in_group("exterior_camera_mount")
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_mat.set_shader_parameter("feed", viewport.get_texture())
	_mat.set_shader_parameter("aspect", float(viewport.size.x) / float(viewport.size.y))
	set_edge_view(edge_view)
	if play_scan_on_start:
		play_scan()

func _process(_delta: float) -> void:
	if camera_mount:
		camera.global_transform = camera_mount.global_transform

func play_scan() -> void:
	if _tween:
		_tween.kill()
	_mat.set_shader_parameter("scan_progress", 0.0)
	_tween = create_tween()
	_tween.tween_property(_mat, "shader_parameter/scan_progress", 1.0, scan_duration)

func set_edge_view(v: bool) -> void:
	edge_view = v
	if edge_quad:
		edge_quad.visible = v
	if _mat:
		_mat.set_shader_parameter("chroma", 0.0 if v else chroma_amount)

# Test keys, remove later: F3 = toggle edge view, F4 = replay scan
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F3:
			set_edge_view(not edge_view)
		elif event.keycode == KEY_F4:
			play_scan()
