@tool
class_name SkyComet
extends Node3D
## A comet that slowly crosses the sky along a great circle.
## Rotation X / Y = where it STARTS (X up/down, Y left (+) / right (-)).
## Rotation Z = which way it travels (0 = straight up, +90 = toward the left, -90 = toward the right).
## It only moves while the game runs.

const TAIL_SHADER := preload("res://test_moon/comet_tail.gdshader")

@export var degrees_per_second := 2.0
@export var distance := 2200.0:
	set(value):
		distance = value
		_update()
@export var head_radius := 14.0:
	set(value):
		head_radius = value
		_update()
@export var tail_length := 450.0:
	set(value):
		tail_length = value
		_update()
@export var head_color := Color(0.9, 0.97, 1.0):
	set(value):
		head_color = value
		_update()
@export var tail_color := Color(0.6, 0.85, 1.0):
	set(value):
		tail_color = value
		_update()

var _head: MeshInstance3D
var _tail: MeshInstance3D
var _head_mesh := SphereMesh.new()
var _tail_mesh := CylinderMesh.new()
var _head_mat := StandardMaterial3D.new()
var _tail_mat := ShaderMaterial.new()


func _ready() -> void:
	_head_mesh.radial_segments = 12
	_head_mesh.rings = 6
	_head_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tail_mesh.bottom_radius = 0.0
	_tail_mesh.radial_segments = 12
	_tail_mesh.rings = 1
	_tail_mesh.cap_top = false
	_tail_mesh.cap_bottom = false
	_tail_mat.shader = TAIL_SHADER

	_head = MeshInstance3D.new()
	_head.mesh = _head_mesh
	_head.material_override = _head_mat
	add_child(_head, false, Node.INTERNAL_MODE_FRONT)
	_tail = MeshInstance3D.new()
	_tail.mesh = _tail_mesh
	_tail.material_override = _tail_mat
	add_child(_tail, false, Node.INTERNAL_MODE_FRONT)
	_update()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	rotate_object_local(Vector3.RIGHT, deg_to_rad(degrees_per_second) * delta)


func _update() -> void:
	if _head == null:
		return
	_head_mesh.radius = head_radius
	_head_mesh.height = head_radius * 2.0
	_tail_mesh.top_radius = head_radius * 1.6
	_tail_mesh.height = tail_length
	_head.position = Vector3(0.0, 0.0, -distance)
	_tail.position = Vector3(0.0, -tail_length * 0.5, -distance)   # head at the top of the cone, tail trails below it
	_head_mat.albedo_color = head_color
	_tail_mat.set_shader_parameter("tail_color", tail_color)
	_tail_mat.set_shader_parameter("tail_length", tail_length)
