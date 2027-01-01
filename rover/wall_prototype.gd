extends Node3D

enum Style { STEPPED, ALTERNATING }

@export var style := Style.STEPPED
@export var source: Node3D        # an InteriorShell wall to copy movement from
@export var preview := false      # bounce without driving
@export var length := 8.0

const FIXED := Color(0.35, 0.35, 0.37)
const SLIDING := Color(0.55, 0.45, 0.3)

var _plates: Array[MeshInstance3D] = []
var _rest: Array[Vector3] = []
var _factors: Array[float] = []
var _source_rest := 0.0
var _time := 0.0

func _ready() -> void:
	if source:
		_source_rest = source.position.y
	# x, y, height, movement, tilt
	if style == Style.STEPPED:
		_add(0.00, 0.25, 0.8, 0.0, 0.0)
		_add(0.07, 0.90, 0.7, 0.6, 0.0)
		_add(0.14, 1.50, 0.7, 1.0, 0.0)
		_add(0.45, 2.10, 0.8, 0.4, -35.0)
	else:
		_add(0.00, 0.85, 0.7, 0.0, 0.0)
		_add(0.00, 1.90, 0.6, 0.0, 0.0)
		_add(0.09, 0.25, 0.8, -1.0, 0.0)
		_add(0.09, 1.40, 0.7, 1.0, 0.0)
		_add(0.32, 2.38, 0.8, -0.6, -35.0)
	_add(0.38, 0.50, 1.3, 1.0, 0.0)    # inner panel

func _add(x: float, y: float, height: float, factor: float, tilt: float) -> void:
	var box := BoxMesh.new()
	box.size = Vector3(0.08, height, length)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = FIXED if factor == 0.0 else SLIDING
	box.material = mat
	var plate := MeshInstance3D.new()
	plate.mesh = box
	plate.position = Vector3(x, y, 0)
	plate.rotation_degrees.z = tilt
	add_child(plate)
	_plates.append(plate)
	_rest.append(plate.position)
	_factors.append(factor)

func _physics_process(delta: float) -> void:
	_time += delta
	var offset := 0.0
	if preview:
		offset = sin(_time * 7.0) * 0.05
	elif source:
		offset = source.position.y - _source_rest
	for i in _plates.size():
		_plates[i].position = _rest[i] + _plates[i].basis.y * offset * _factors[i]
