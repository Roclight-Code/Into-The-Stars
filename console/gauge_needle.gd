extends Node3D

@export var generator: Node3D
@export var dial: MeshInstance3D          # the quad that carries the gauge face
@export var cold_angle := 60.0            # needle angle at 0 heat (swung left)
@export var hot_angle := -60.0            # needle angle at overheat (swung right)
@export var smoothing := 6.0              # higher = snappier needle

var _angle := 0.0

func _ready() -> void:
	_angle = cold_angle
	var mat := dial.get_surface_override_material(0) as ShaderMaterial
	if mat:
		mat.set_shader_parameter("sweep_deg", cold_angle - hot_angle)
		mat.set_shader_parameter("redline_start", generator.redline_start / generator.max_heat)

func _process(delta: float) -> void:
	var t := clampf(generator.heat / generator.max_heat, 0.0, 1.0)
	var target := lerpf(cold_angle, hot_angle, t)
	_angle = lerpf(_angle, target, 1.0 - exp(-smoothing * delta))
	rotation.z = deg_to_rad(_angle)
