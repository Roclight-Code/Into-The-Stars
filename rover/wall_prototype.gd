extends Node3D

@export var shell: Node3D       # assign InteriorShell
@export var preview := false

var _plates: Array[Node3D] = []
var _rest: Array[Vector3] = []
var _directions: Array[Vector3] = []
var _points: Array[Vector3] = []
var _last := PackedFloat32Array()
var _pos := PackedFloat32Array()
var _vel := PackedFloat32Array()
var _started := false
var _time := 0.0

func _ready() -> void:
	_collect($SlideA, 1.0)
	_collect($SlideB, -1.0)

func _collect(group: Node3D, sign_value: float) -> void:
	for child in group.get_children():
		var plate := child as Node3D
		if plate == null:
			continue
		var local := shell.to_local(plate.global_position)
		_plates.append(plate)
		_rest.append(plate.position)
		_directions.append(plate.transform.basis.y.normalized() * sign_value)
		_points.append(Vector3(
				clampf(local.x / 4.1, -1.0, 1.0) * shell.sample_half_width, 0,
				clampf(local.z / 4.5, -1.0, 1.0) * shell.sample_half_length))
		_last.append(0.0)
		_pos.append(0.0)
		_vel.append(0.0)

func _physics_process(delta: float) -> void:
	_time += delta
	var travel: float = shell.max_travel
	for i in _plates.size():
		var h: float = shell._height(_points[i])
		if not _started:
			_last[i] = h
		_vel[i] += (h - _last[i]) * shell.kick
		_last[i] = h
		_vel[i] += (-shell.stiffness * _pos[i] - shell.damping * _vel[i]) * delta
		_pos[i] = clampf(_pos[i] + _vel[i] * delta, -travel, travel)
		var offset := sin(_time * 7.0 + i) * 0.05 if preview else _pos[i]
		_plates[i].position = _rest[i] + _directions[i] * offset
	_started = true
