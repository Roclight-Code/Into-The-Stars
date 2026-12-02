@tool
class_name SkyDustRing
extends Node3D
## A ring of tiny glowing specks that circles the whole sky, lying in this node's flat (X/Z) plane.
## Rotate this node to tilt the ring. The hazy band in the sky shader follows the same plane.

@export var count := 4000:
	set(value):
		count = maxi(value, 0)
		_rebuild()
@export var inner_radius := 2300.0:
	set(value):
		inner_radius = value
		_rebuild()
@export var outer_radius := 3300.0:
	set(value):
		outer_radius = value
		_rebuild()
## How far specks spread above/below the ring's plane (bigger = fatter band).
@export var thickness := 90.0:
	set(value):
		thickness = value
		_rebuild()
@export var min_size := 5.0:
	set(value):
		min_size = value
		_rebuild()
@export var max_size := 14.0:
	set(value):
		max_size = value
		_rebuild()
@export var rng_seed := 7:
	set(value):
		rng_seed = value
		_rebuild()

var _mmi: MultiMeshInstance3D


func _ready() -> void:
	_mmi = MultiMeshInstance3D.new()
	add_child(_mmi, false, Node.INTERNAL_MODE_FRONT)   # internal: not saved into your scene file
	_rebuild()


func _rebuild() -> void:
	if _mmi == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed

	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	quad.material = mat

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = quad
	mm.instance_count = count
	for i in count:
		var a := rng.randf() * TAU
		var r := rng.randf_range(inner_radius, outer_radius)
		var h := rng.randfn(0.0, thickness)
		var s := rng.randf_range(min_size, max_size)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * s), Vector3(cos(a) * r, h, sin(a) * r)))
		mm.set_instance_color(i, Color.from_hsv(rng.randf_range(0.5, 0.8), rng.randf_range(0.0, 0.4), rng.randf_range(0.5, 1.0)))
	_mmi.multimesh = mm
