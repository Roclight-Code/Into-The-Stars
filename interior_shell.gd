extends Node3D

@export var rover: Node3D    # the exterior Rover

@export_group("Terrain")
@export var terrain_seed := 7
@export var chatter_height := 0.006
@export var bump_height := 0.3
@export var sample_half_width := 1.0
@export var sample_half_length := 1.5

@export_group("Suspension")
@export var kick := 20.0          # how strongly bumps move the walls
@export var stiffness := 120.0
@export var damping := 9.0
@export var max_travel := 0.08    # meters
@export var camera_dip := 0.3

var _chatter := FastNoiseLite.new()
var _bumps := FastNoiseLite.new()
var _walls: Array[Node3D] = []
var _points: Array[Vector3] = []
var _rest := PackedFloat32Array()
var _last := PackedFloat32Array()
var _pos := PackedFloat32Array()
var _vel := PackedFloat32Array()

func _ready() -> void:
	_chatter.seed = terrain_seed
	_chatter.frequency = 1.5
	_bumps.seed = terrain_seed + 1
	_bumps.frequency = 0.12

	for child in get_children():
		var wall := child as Node3D
		if wall == null:
			continue
		var p := wall.position
		# which side of the exterior rover this wall "feels"
		var point := Vector3(signf(p.x) * sample_half_width, 0, 0) if absf(p.x) > absf(p.z) \
				else Vector3(0, 0, signf(p.z) * sample_half_length)
		_walls.append(wall)
		_points.append(point)
		_rest.append(p.y)
		_last.append(_height(point))
		_pos.append(0.0)
		_vel.append(0.0)

func _height(point: Vector3) -> float:
	var w := rover.global_transform * point
	return _chatter.get_noise_2d(w.x, w.z) * chatter_height \
			+ maxf(_bumps.get_noise_2d(w.x, w.z) - 0.3, 0.0) * bump_height

func _physics_process(delta: float) -> void:
	if _walls.is_empty():
		return
	var total := 0.0
	for i in _walls.size():
		var h := _height(_points[i])
		_vel[i] += (h - _last[i]) * kick    # only changes push the wall
		_last[i] = h
		_vel[i] += (-stiffness * _pos[i] - damping * _vel[i]) * delta
		_pos[i] = clampf(_pos[i] + _vel[i] * delta, -max_travel, max_travel)
		_walls[i].position.y = _rest[i] + _pos[i]
		total += _pos[i]

	# slight camera dip, from the same numbers
	var camera := get_viewport().get_camera_3d()
	if camera:
		camera.v_offset = -total / _walls.size() * camera_dip
