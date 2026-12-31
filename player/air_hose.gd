extends Node3D
# Prototype air hose. Add as a child of Head/Camera3D, with position and rotation at zero.
# Press H to puncture or patch it. Reuses the vapor particles from HelmetOverlay.

@export_group("Hose shape (camera space)")
@export var start_point := Vector3(0.1, -0.36, -0.28)   # at the helmet collar
@export var bend_point := Vector3(0.3, -0.21, -0.46)    # the loop you can see
@export var end_point := Vector3(0.44, -0.5, -0.24)     # runs off toward the backpack
@export var radius := 0.022
@export var color := Color(0.16, 0.16, 0.18)

@export_group("Leak")
@export_range(0.0, 1.0, 0.01) var leak_at := 0.5        # position along the hose
@export var spray_direction := Vector3(-0.5, 1.0, 0.1)
@export_range(0.0, 1.0, 0.01) var strength := 1.0
@export var wander := 2.0          # swerve, 0 = straight
@export var sputter := 1.0         # uneven flow, 0 = steady
@export var swirl := 0.35          # width of the corkscrew
@export var length_variation := 0.6
@export var debug_key := true

var leaking := false

var _helmet: Node
var _curve := Curve3D.new()
var _jets: Array[GPUParticles3D] = []
var _noise := FastNoiseLite.new()
var _basis_was := Basis.IDENTITY
var _age := 0.0

func _ready() -> void:
	transform = Transform3D.IDENTITY   # always sit exactly on the camera
	_helmet = get_parent().get_node("HelmetOverlay")
	_noise.frequency = 1.0
	_build_hose()

func _build_hose() -> void:
	var handle := (end_point - start_point) * 0.3
	_curve.add_point(start_point, Vector3.ZERO, (bend_point - start_point) * 0.5)
	_curve.add_point(bend_point, -handle, handle)
	_curve.add_point(end_point, (bend_point - end_point) * 0.5, Vector3.ZERO)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var length := _curve.get_baked_length()
	for i in 33:                      # rings along the hose
		var t := length * i / 32.0
		var at := _curve.sample_baked(t)
		var dir := (_curve.sample_baked(minf(t + 0.01, length)) - _curve.sample_baked(maxf(t - 0.01, 0.0))).normalized()
		var side := dir.cross(Vector3.UP).normalized()
		var up := side.cross(dir)
		for j in 8:                   # points around each ring
			var out := side * cos(TAU * j / 8.0) + up * sin(TAU * j / 8.0)
			st.set_normal(out)
			st.add_vertex(at + out * radius)
	for i in 32:
		for j in 8:
			var a := i * 8 + j
			var b := i * 8 + (j + 1) % 8
			for index in [a, b, a + 8, b, b + 8, a + 8]:
				st.add_index(index)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.6
	mat.emission_enabled = true
	mat.emission = color * 0.25       # so it isn't pure black in the dark

	var tube := MeshInstance3D.new()
	tube.mesh = st.commit()
	tube.material_override = mat
	add_child(tube)
	
# Same three emitters as the helmet, but keeping the longer, looser look.
func _make_jets() -> void:
	_jets = [_helmet._make_core(), _helmet._make_cloud(), _helmet._make_flecks()]
	var lives := [0.28, 0.75, 0.8]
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
	var cam := get_parent() as Camera3D
	var view := cam.global_basis.orthonormalized()
	var turn := view.inverse() * _basis_was     # makes the spray trail when you look around
	_basis_was = view
	if _jets.is_empty():
		if not leaking:
			return
		_make_jets()

	_age += delta
	var now := Time.get_ticks_msec() / 1000.0
	var burst := clampf(1.0 - _age / 0.7, 0.0, 1.0)
	var swerve := clampf(_noise.get_noise_2d(now * 1.6, 0.0) * 2.0, -1.0, 1.0)
	var spit := clampf(_noise.get_noise_2d(now * 6.0, 40.0) * 2.5, -1.0, 1.0)
	var reach := _noise.get_noise_2d(now * 0.9, 80.0) * 2.5

	var spot := _curve.sample_baked(_curve.get_baked_length() * leak_at)
	var aim := spray_direction.normalized().rotated(Vector3.BACK, swerve * wander)
	var across := aim.cross(Vector3.FORWARD).normalized()
	aim = (aim + across.rotated(aim, now * TAU * 2.0 + swerve * 2.0) * swirl).normalized()
	spot += aim * radius                        # start at the surface of the tube

	var push := (1.0 + sputter * 0.6 * spit) * clampf(1.0 + length_variation * reach, 0.35, 1.9)
	var flow := lerpf(lerpf(0.55, 1.0, strength) * (1.0 - sputter * 0.5 * maxf(-spit, 0.0)), 1.0, burst)

	for jet in _jets:
		jet.position = spot
		jet.amount_ratio = flow
		jet.speed_scale = 1.0 + burst * 0.8
		jet.emitting = leaking
		var mat := jet.process_material as ShaderMaterial
		mat.set_shader_parameter(&"aim", aim)
		mat.set_shader_parameter(&"origin", spot)
		mat.set_shader_parameter(&"push", push)
		mat.set_shader_parameter(&"turn", turn)

func _unhandled_key_input(event: InputEvent) -> void:
	if debug_key and event.pressed and not event.echo and event.keycode == KEY_H:
		if leaking:
			patch()
		else:
			puncture()
