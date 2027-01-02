@tool
extends MeshInstance3D

@export_group("Layout")
@export_range(1, 40) var columns := 6:      # holes in the long rows
	set(v):
		columns = v
		_rebuild()
@export_range(1, 41, 2) var rows := 3:      # kept odd: long, short, long
	set(v):
		rows = v | 1
		_rebuild()

@export_group("Hole shape (metres)")
@export_range(0.02, 0.5, 0.005) var hole_width := 0.15:
	set(v):
		hole_width = v
		_rebuild()
@export_range(0.02, 0.5, 0.005) var hole_height := 0.08:   # lower = more squished
	set(v):
		hole_height = v
		_rebuild()

@export_group("Spacing (metres)")
@export_range(0.005, 0.2, 0.005) var gap_x := 0.03:
	set(v):
		gap_x = v
		_rebuild()
@export_range(0.005, 0.2, 0.005) var gap_y := 0.03:
	set(v):
		gap_y = v
		_rebuild()
@export_range(0.005, 0.2, 0.005) var depth := 0.04:
	set(v):
		depth = v
		_rebuild()
@export_range(0.0, 0.3, 0.005) var frame := 0.05:
	set(v):
		frame = v
		_rebuild()

var _st: SurfaceTool

func _ready() -> void:
	_rebuild()

func _rebuild() -> void:
	if not is_node_ready():
		return
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var w := hole_width + gap_x      # size of one cell
	var h := hole_height + gap_y
	var half_x := columns * w / 2.0
	var half_z := (rows - 1) * 0.375 * h + h / 2.0

	for r in rows:
		var short := r % 2 == 1
		var count := columns - 1 if short else columns
		var z := (r - (rows - 1) / 2.0) * 0.75 * h
		for c in count:
			var center := Vector2((c - (count - 1) / 2.0) * w, z)
			_hole(center, w, h)
			# fill the zigzag along the first and last rows
			for side in [-1.0, 1.0]:
				if (side < 0 and r == 0) or (side > 0 and r == rows - 1):
					var tip := center + Vector2(0, side * h / 2.0)
					for s in [-1.0, 1.0]:
						_slab([tip, tip + Vector2(s * w / 2.0, 0),
								center + Vector2(s * w / 2.0, side * h / 4.0)])
		if short:      # fill the ends of the short rows
			for s in [-1.0, 1.0]:
				var edge: float = s * half_x
				var inner: float = s * (half_x - w / 2.0)
				_slab([Vector2(edge, z - h / 2.0), Vector2(inner, z - h / 4.0),
						Vector2(inner, z + h / 4.0), Vector2(edge, z + h / 2.0)])

	# outer frame
	var ox := half_x + frame
	var oz := half_z + frame
	_rect(-ox, -oz, ox, -half_z)
	_rect(-ox, half_z, ox, oz)
	_rect(-ox, -half_z, -half_x, half_z)
	_rect(half_x, -half_z, ox, half_z)
	_wall(Vector2(-ox, -oz), Vector2(ox, -oz), Vector3.FORWARD)
	_wall(Vector2(-ox, oz), Vector2(ox, oz), Vector3.BACK)
	_wall(Vector2(-ox, -oz), Vector2(-ox, oz), Vector3.LEFT)
	_wall(Vector2(ox, -oz), Vector2(ox, oz), Vector3.RIGHT)

	mesh = _st.commit()
	_fit_hatch(ox, oz)

func _hex(center: Vector2, w: float, h: float) -> Array:
	return [
		center + Vector2(0, -h / 2), center + Vector2(w / 2, -h / 4),
		center + Vector2(w / 2, h / 4), center + Vector2(0, h / 2),
		center + Vector2(-w / 2, h / 4), center + Vector2(-w / 2, -h / 4)]

func _hole(center: Vector2, w: float, h: float) -> void:
	var outer := _hex(center, w, h)
	var inner := _hex(center, hole_width, hole_height)
	for i in 6:
		var j := (i + 1) % 6
		_slab([outer[i], outer[j], inner[j], inner[i]])
		var edge: Vector2 = inner[j] - inner[i]
		var n := edge.orthogonal().normalized()
		if n.dot(center - inner[i]) < 0:
			n = -n
		_wall(inner[i], inner[j], Vector3(n.x, 0, n.y))

func _rect(x0: float, z0: float, x1: float, z1: float) -> void:
	_slab([Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)])

# a flat shape, drawn on both the top and the underside
func _slab(points: Array) -> void:
	for y in [0.0, -depth]:
		var n := Vector3.UP if y == 0.0 else Vector3.DOWN
		for i in range(1, points.size() - 1):
			var a: Vector2 = points[0]
			var b: Vector2 = points[i]
			var c: Vector2 = points[i + 1]
			_tri(Vector3(a.x, y, a.y), Vector3(b.x, y, b.y), Vector3(c.x, y, c.y), n)

func _wall(a: Vector2, b: Vector2, n: Vector3) -> void:
	var a0 := Vector3(a.x, 0, a.y)
	var b0 := Vector3(b.x, 0, b.y)
	var down := Vector3(0, -depth, 0)
	_tri(a0, b0, b0 + down, n)
	_tri(a0, b0 + down, a0 + down, n)

func _tri(a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
	# Godot treats clockwise triangles as the front
	if (b - a).cross(c - a).dot(n) > 0:
		var t := b
		b = c
		c = t
	for v in [a, b, c]:
		_st.set_normal(n)
		_st.set_uv(Vector2(v.x, v.z) if absf(n.y) > 0.5 else Vector2(v.x + v.z, v.y))
		_st.add_vertex(v)

# resizes and moves the hide spot's nodes to match the panel
func _fit_hatch(half_x: float, half_z: float) -> void:
	var pivot := get_parent() as Node3D
	if pivot == null or pivot.name != "HatchPivot":
		return
	var spot := pivot.get_parent()
	pivot.position.z = half_z
	position.z = -half_z
	var box := spot.get_node("CollisionShape3D").shape as BoxShape3D
	box.size = Vector3(half_x * 2.0, 0.05, half_z * 2.0)
	spot.get_node("StandPoint").position.z = -(half_z + 0.4)
	spot.get_node("CheckPoint").position.z = -(half_z + 0.7)
