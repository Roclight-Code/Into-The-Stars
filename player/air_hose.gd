extends Node3D
# Prototype air hose. Child of Head/Camera3D. Press H to break it off or reconnect it.
# Reuses the vapor particles from HelmetOverlay.

@export_group("Hose shape (camera space)")
@export var start_point := Vector3(0.1, -0.25, -0.4)   # helmet end, this one breaks off
@export var bend_point := Vector3(0.25, -0.08, -0.55)
@export var end_point := Vector3(0.4, -0.3, -0.4)      # backpack end, stays attached
@export var radius := 0.022
@export var color := Color(0.9, 0.35, 0.05)

@export_group("Whip")
@export var thrust := 14.0         # how hard the escaping air kicks the loose end
@export var wildness := 1.0        # sideways thrashing, 0 = just pushes back
@export var gravity := 1.6         # moon-like
@export_range(0.0, 1.0, 0.01) var stiffness := 0.3     # higher = less floppy
@export_range(0.9, 1.0, 0.001) var damping := 0.97
@export var nearest := 0.2         # closest the hose may get to your face

@export_group("Leak")
@export var swirl := 0.35          # width of the corkscrew
@export var debug_key := true

const POINTS := 24
const SIDES := 8
const STEP := 1.0 / 120.0

var leaking := false

var _helmet: Node
var _rest := PackedVector3Array()
var _now := PackedVector3Array()
var _was := PackedVector3Array()
var _seg := 0.0
var _mesh := ArrayMesh.new()
var _jets: Array[GPUParticles3D] = []
var _noise := FastNoiseLite.new()
var _basis_was := Basis.IDENTITY
var _bank := 0.0
var _age := 0.0

func _ready() -> void:
	transform = Transform3D.IDENTITY
	_helmet = get_parent().get_node("HelmetOverlay")
	_noise.frequency = 1.0
	_basis_was = (get_parent() as Node3D).global_basis.orthonormalized()

	var curve := Curve3D.new()
	var handle := (end_point - start_point) * 0.3
	curve.add_point(start_point, Vector3.ZERO, (bend_point - start_point) * 0.5)
	curve.add_point(bend_point, -handle, handle)
	curve.add_point(end_point, (bend_point - end_point) * 0.5, Vector3.ZERO)
	_seg = curve.get_baked_length() / (POINTS - 1)
	for i in POINTS:
		_rest.append(curve.sample_baked(_seg * i))
	_now = _rest.duplicate()
	_was = _rest.duplicate()

	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.6
	mat.emission_enabled = true
	mat.emission = color * 0.25
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var tube := MeshInstance3D.new()
	tube.mesh = _mesh
	tube.material_override = mat
	add_child(tube)
	_draw_hose()

func _make_jets() -> void:
	_jets = [_helmet._make_core(), _helmet._make_cloud(), _helmet._make_flecks()]
	var lives := [0.28, 0.45, 0.6]
	var speeds := [Vector2(0.35, 0.6), Vector2(0.2, 0.4), Vector2(0.25, 0.8)]
	for i in 3:
		_jets[i].lifetime = lives[i]
		(_jets[i].process_material as ShaderMaterial).set_shader_parameter(&"speed", speeds[i])
		add_child(_jets[i])

func puncture() -> void:
	leaking = true
	_age = 0.0

func patch() -> void:
	leaking = false

func _process(delta: float) -> void:
	var view := (get_parent() as Node3D).global_basis.orthonormalized()
	var turn := view.inverse() * _basis_was
	_basis_was = view

	if leaking:
		_age += delta
		for i in POINTS - 1:       # loose hose lags behind when you look around
			_now[i] = turn * _now[i]
			_was[i] = turn * _was[i]
		_bank = minf(_bank + delta, 0.1)
		while _bank >= STEP:
			_bank -= STEP
			_simulate(view.inverse() * Vector3.DOWN)
	else:                          # reel back onto the helmet
		var k := 1.0 - exp(-8.0 * delta)
		for i in POINTS:
			_now[i] = _now[i].lerp(_rest[i], k)
			_was[i] = _now[i]
	_draw_hose()
	_update_jets(turn)

func _simulate(down: Vector3) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	var aim := (_now[0] - _now[1]).normalized()
	var kick := Vector3(_noise.get_noise_2d(t * 4.0, 0.0), _noise.get_noise_2d(t * 4.0, 20.0),
			_noise.get_noise_2d(t * 4.0, 40.0)) * 3.0
	var burst := 1.0 + 2.0 * clampf(1.0 - _age / 0.5, 0.0, 1.0)

	for i in POINTS - 1:           # the last point never moves
		var push := down * gravity
		if i < 4:
			push += (kick * wildness - aim * 0.4) * thrust * burst
		var next := _now[i] + (_now[i] - _was[i]) * damping + push * STEP * STEP
		_was[i] = _now[i]
		_now[i] = next

	for pass_index in 8:           # keep the hose the same length and not too kinked
		for i in POINTS - 1:
			_link(i, i + 1, _seg, 1.0)
		for i in POINTS - 2:
			_link(i, i + 2, _seg * 2.0, stiffness * 0.25)
		for i in POINTS - 1:
			_now[i].z = minf(_now[i].z, -nearest)

func _link(a: int, b: int, want: float, amount: float) -> void:
	var gap := _now[b] - _now[a]
	var fix := gap * (1.0 - want / maxf(gap.length(), 0.0001)) * amount
	if b == POINTS - 1:
		_now[a] += fix
	else:
		_now[a] += fix * 0.5
		_now[b] -= fix * 0.5

func _draw_hose() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var side := Vector3.RIGHT
	for i in POINTS:
		var dir := (_now[mini(i + 1, POINTS - 1)] - _now[maxi(i - 1, 0)]).normalized()
		side = (side - dir * side.dot(dir)).normalized()   # carried along, so no twisting
		var up := side.cross(dir)
		for j in SIDES:
			var out := side * cos(TAU * j / SIDES) + up * sin(TAU * j / SIDES)
			st.set_normal(out)
			st.add_vertex(_now[i] + out * radius)
	for i in POINTS - 1:
		for j in SIDES:
			var a := i * SIDES + j
			var b := i * SIDES + (j + 1) % SIDES
			for index in [a, b, a + SIDES, b, b + SIDES, a + SIDES]:
				st.add_index(index)
	_mesh.clear_surfaces()
	st.commit(_mesh)

func _update_jets(turn: Basis) -> void:
	if _jets.is_empty():
		if not leaking:
			return
		_make_jets()
	var now := Time.get_ticks_msec() / 1000.0
	var aim := (_now[0] - _now[1]).normalized()
	var across := aim.cross(Vector3.UP).normalized()
	var spray := (aim + across.rotated(aim, now * TAU * 2.0) * swirl).normalized()
	for jet in _jets:
		jet.position = _now[0]
		jet.emitting = leaking
		var mat := jet.process_material as ShaderMaterial
		mat.set_shader_parameter(&"aim", spray)
		mat.set_shader_parameter(&"origin", _now[0])
		mat.set_shader_parameter(&"push", 1.0)
		mat.set_shader_parameter(&"turn", turn)

func _unhandled_key_input(event: InputEvent) -> void:
	if debug_key and event.pressed and not event.echo and event.keycode == KEY_H:
		if leaking:
			patch()
		else:
			puncture()
