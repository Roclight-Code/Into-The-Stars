@tool
class_name SkyPlanet
extends Node3D
## A planet in the sky.
## AIM it by rotating THIS node:  Rotation X = up/down (elevation), Rotation Y = left (+) / right (-).
## SIZE it with "Apparent Width" (degrees across the sky). Leave Distance alone unless you know why.
## Keep Distance at or below ~3300 so it stays inside the camera's far plane (4000).

const PLANET_SHADER := preload("res://test_moon/planet.gdshader")
const RING_SHADER := preload("res://test_moon/planet_ring.gdshader")
const RING_INNER := 1.35
const RING_OUTER := 2.3

@export_range(0.5, 40.0, 0.1) var apparent_width := 10.0:
	set(value):
		apparent_width = value
		_update()
@export var distance := 3000.0:
	set(value):
		distance = value
		_update()

@export_group("Surface")
@export var color_a := Color(0.86, 0.68, 0.45):
	set(value):
		color_a = value
		_update()
@export var color_b := Color(0.55, 0.36, 0.25):
	set(value):
		color_b = value
		_update()
@export var atmosphere := Color(1.0, 0.75, 0.5):
	set(value):
		atmosphere = value
		_update()
@export_range(1.0, 40.0, 0.5) var bands := 14.0:
	set(value):
		bands = value
		_update()
@export_range(0.0, 1.0, 0.01) var swirl := 0.35:
	set(value):
		swirl = value
		_update()
## Changes the pattern without changing colors.
@export var seed_offset := 0.0:
	set(value):
		seed_offset = value
		_update()

@export_group("Rings")
@export var has_ring := false:
	set(value):
		has_ring = value
		_update()
@export var ring_color := Color(0.95, 0.82, 0.62):
	set(value):
		ring_color = value
		_update()
@export_range(-90.0, 90.0, 0.5) var ring_tilt := 22.0:
	set(value):
		ring_tilt = value
		_update()
@export_range(-90.0, 90.0, 0.5) var ring_roll := 12.0:
	set(value):
		ring_roll = value
		_update()

var _body: MeshInstance3D
var _ring: MeshInstance3D
var _mat := ShaderMaterial.new()
var _ring_mat := ShaderMaterial.new()


func _ready() -> void:
	_mat.shader = PLANET_SHADER
	_ring_mat.shader = RING_SHADER
	_ring_mat.set_shader_parameter("inner", RING_INNER)
	_ring_mat.set_shader_parameter("outer", RING_OUTER)

	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 48
	sphere.rings = 24
	_body = MeshInstance3D.new()
	_body.mesh = sphere
	_body.material_override = _mat
	add_child(_body, false, Node.INTERNAL_MODE_FRONT)

	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * RING_OUTER * 2.0
	_ring = MeshInstance3D.new()
	_ring.mesh = plane
	_ring.material_override = _ring_mat
	_body.add_child(_ring)   # child of the planet body, so the ring scales with it
	_update()


func _process(_delta: float) -> void:
	# Find the SkyRig above us and light the planet from the sun's direction.
	var p := get_parent()
	while p != null and not (p is SkyRig):
		p = p.get_parent()
	if p != null:
		_mat.set_shader_parameter("light_dir", (p as SkyRig).toward_sun)


func _update() -> void:
	if _body == null:
		return
	_body.position = Vector3(0.0, 0.0, -distance)
	_body.scale = Vector3.ONE * distance * tan(deg_to_rad(apparent_width) * 0.5)
	_mat.set_shader_parameter("color_a", color_a)
	_mat.set_shader_parameter("color_b", color_b)
	_mat.set_shader_parameter("atmo_color", atmosphere)
	_mat.set_shader_parameter("band_freq", bands)
	_mat.set_shader_parameter("swirl", swirl)
	_mat.set_shader_parameter("seed_offset", seed_offset)
	_ring.visible = has_ring
	_ring.rotation_degrees = Vector3(ring_tilt, 0.0, ring_roll)
	_ring_mat.set_shader_parameter("ring_color", ring_color)
	_ring_mat.set_shader_parameter("seed_offset", seed_offset)
