extends Node3D
# PROTOTYPE foam + freeze repair tool. Child of Player/Head/Camera3D.
# T = equip   LMB = foam   RMB = freeze   hold Q = aim at your own visor
# G = spawn a test leak where you're looking   C = clear foam and test leaks

@export_group("Foam")
@export var foam_range := 3.0
@export var blob_size := 0.09          # radius in meters
@export var blob_interval := 0.06      # seconds between blobs
@export var blob_spread := 0.07
@export var soft_lifetime := 8.0       # unfrozen foam shrivels after this long
@export var max_blobs := 300

@export_group("Freeze")
@export var freeze_time := 0.8         # seconds of spray to harden
@export var freeze_angle := 16.0       # half-angle of the cold spray, degrees

@export_group("Test leak")
@export var blobs_to_plug := 6

@export_group("Visor patch")
@export var visor_fill_time := 1.2
@export var visor_patch_radius := 0.11    # fraction of screen height
@export var frozen_patch_opacity := 0.85  # how much the scar blocks your view

const SOFT := Color(0.95, 0.9, 0.68)
const HARD := Color(0.68, 0.84, 0.95)

var equipped := false
var _player: CharacterBody3D
var _camera: Camera3D
var _helmet: Node
var _model := Node3D.new()
var _foam_fx: CPUParticles3D
var _cold_fx: CPUParticles3D
var _blobs: Array[Dictionary] = []
var _leaks: Array[Dictionary] = []
var _patches: Array[Dictionary] = []
var _visor := Control.new()
var _hint := Label.new()
var _wait := 0.0

func _ready() -> void:
	transform = Transform3D.IDENTITY
	_camera = get_parent() as Camera3D
	_player = _camera.get_parent().get_parent() as CharacterBody3D
	_helmet = _camera.get_node("HelmetOverlay")
	_build_model()

	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)
	_visor.set_anchors_preset(Control.PRESET_FULL_RECT)
	_visor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_visor.draw.connect(_draw_visor)
	layer.add_child(_visor)
	_hint.text = "LMB foam | RMB freeze | hold Q visor | G test leak | C clear"
	_hint.position = Vector2(16, 16)
	_hint.visible = false
	layer.add_child(_hint)

# ---- Temporary model ----
func _build_model() -> void:
	_model.position = Vector3(0.2, -0.17, -0.45)
	_model.visible = false
	add_child(_model)
	_part(Vector3(0.07, 0.08, 0.18), Vector3.ZERO, Color(0.35, 0.37, 0.4))       # body
	_part(Vector3(0.035, 0.09, 0.04), Vector3(0, -0.075, 0.05), Color(0.12, 0.12, 0.12))  # grip
	_part(Vector3(0.06, 0.06, 0.1), Vector3(0, 0.065, 0.02), Color(0.9, 0.55, 0.1))       # canister
	_part(Vector3(0.03, 0.03, 0.1), Vector3(0, 0.005, -0.13), Color(0.7, 0.72, 0.75))     # nozzle
	_foam_fx = _spray(SOFT, 0.012, 4.0, 5.0)
	_cold_fx = _spray(Color(0.8, 0.93, 1.0, 0.7), 0.008, 5.0, freeze_angle)

func _part(size: Vector3, at: Vector3, color: Color) -> void:
	var m := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	m.mesh = box
	m.position = at
	m.material_override = _material(color)
	_model.add_child(m)

func _material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true          # so it reads in dark rooms
	mat.emission = Color(color, 1.0) * 0.12
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat

func _spray(color: Color, size: float, speed: float, angle: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var s := SphereMesh.new()
	s.radius = size
	s.height = size * 2.0
	s.radial_segments = 6
	s.rings = 3
	s.material = _material(color)
	p.mesh = s
	p.amount = 60
	p.lifetime = 0.35
	p.emitting = false
	p.local_coords = false
	p.direction = Vector3.FORWARD
	p.spread = angle
	p.initial_velocity_min = speed * 0.7
	p.initial_velocity_max = speed
	p.gravity = Vector3.ZERO
	p.position = Vector3(0, 0.005, -0.19)
	_model.add_child(p)
	return p

# ---- Input ----
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode == KEY_T:
		equipped = not equipped
		_model.visible = equipped
		_hint.visible = equipped
	elif event.keycode == KEY_G and equipped:
		_spawn_leak()
	elif event.keycode == KEY_C and equipped:
		_clear()

func _physics_process(delta: float) -> void:
	var active: bool = equipped and not _player.controls_locked \
			and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var foaming := active and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	var freezing := active and not foaming and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	var on_visor := active and Input.is_key_pressed(KEY_Q)

	_model.rotation = _model.rotation.lerp(Vector3(0.3, 1.9, 0.0) if on_visor else Vector3.ZERO,
			1.0 - exp(-12.0 * delta))
	_foam_fx.emitting = foaming
	_cold_fx.emitting = freezing

	_wait -= delta
	if on_visor:
		_work_visor(foaming, freezing, delta)
	elif foaming and _wait <= 0.0:
		_wait = blob_interval
		_add_blob()
	elif freezing:
		_freeze_world(delta)

	_update_blobs(delta)
	_update_leaks()
	_update_patches(delta)

# ---- World foam ----
func _look_hit() -> Dictionary:
	var from := _camera.global_position
	var query := PhysicsRayQueryParameters3D.create(from, from - _camera.global_basis.z * foam_range)
	query.exclude = [_player.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)

func _add_blob() -> void:
	var hit := _look_hit()
	if hit.is_empty():
		return
	var normal: Vector3 = hit.normal
	var jitter := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * blob_spread
	jitter -= normal * jitter.dot(normal)      # keep it on the surface
	var at: Vector3 = hit.position + jitter + normal * blob_size * 0.4

	var mesh := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = blob_size * randf_range(0.7, 1.3)
	s.height = s.radius * 1.6
	s.radial_segments = 8
	s.rings = 4
	mesh.mesh = s
	mesh.material_override = _material(SOFT)
	(hit.collider as Node).add_child(mesh)     # rides along if the surface moves
	mesh.global_position = at
	_blobs.append({"node": mesh, "cold": 0.0, "age": 0.0, "phase": randf() * TAU})
	if _blobs.size() > max_blobs:
		_remove_blob(0)

func _freeze_world(delta: float) -> void:
	var from := _camera.global_position
	var forward := -_camera.global_basis.z
	var limit := cos(deg_to_rad(freeze_angle))
	for b in _blobs:
		if not is_instance_valid(b.node):
			continue
		var to: Vector3 = b.node.global_position - from
		if to.length() < foam_range and to.normalized().dot(forward) > limit:
			b.cold = minf(b.cold + delta / freeze_time, 1.0)

func _update_blobs(delta: float) -> void:
	for i in range(_blobs.size() - 1, -1, -1):
		var b := _blobs[i]
		if not is_instance_valid(b.node):
			_blobs.remove_at(i)
			continue
		var mat: StandardMaterial3D = b.node.material_override
		mat.albedo_color = SOFT.lerp(HARD, b.cold)
		mat.emission = mat.albedo_color * 0.12
		mat.roughness = lerpf(1.0, 0.15, b.cold)
		if b.cold >= 1.0:
			b.node.scale = Vector3.ONE
			continue
		b.age += delta
		var grow := minf(b.age * 6.0, 1.0)
		var wobble: float = sin(b.age * 9.0 + b.phase) * 0.12 * (1.0 - b.cold)
		var dying := clampf(soft_lifetime - b.age, 0.0, 1.0)
		b.node.scale = Vector3(1.0 + wobble, 1.0 - wobble, 1.0 + wobble) * maxf(grow * dying, 0.01)
		if dying <= 0.0:
			_remove_blob(i)

func _remove_blob(i: int) -> void:
	if is_instance_valid(_blobs[i].node):
		_blobs[i].node.queue_free()
	_blobs.remove_at(i)

# ---- Test leak ----
func _spawn_leak() -> void:
	var hit := _look_hit()
	if hit.is_empty():
		return
	var steam := _spray(Color(0.9, 0.9, 0.92, 0.5), 0.025, 2.2, 14.0)
	_model.remove_child(steam)
	(hit.collider as Node).add_child(steam)
	steam.global_position = hit.position + hit.normal * 0.02
	steam.direction = steam.global_basis.inverse() * (hit.normal as Vector3)
	steam.emitting = true
	_leaks.append({"node": steam})

func _update_leaks() -> void:
	for i in range(_leaks.size() - 1, -1, -1):
		var steam = _leaks[i].node
		if not is_instance_valid(steam):
			_leaks.remove_at(i)
			continue
		var cover := 0.0          # frozen blob = 1, soft blob = 0.5
		for b in _blobs:
			if is_instance_valid(b.node) and b.node.global_position.distance_to(steam.global_position) < 0.22:
				cover += 1.0 if b.cold >= 1.0 else 0.5
		var flow := 1.0 - clampf(cover / blobs_to_plug, 0.0, 1.0)
		steam.emitting = flow > 0.0
		steam.initial_velocity_max = 2.2 * maxf(flow, 0.25)
		steam.initial_velocity_min = steam.initial_velocity_max * 0.7

# ---- Visor ----
func _work_visor(foaming: bool, freezing: bool, delta: float) -> void:
	if foaming:
		var uv := _target_crack()
		var patch := {}
		for p in _patches:
			if p.uv.distance_to(uv) < 0.1:
				patch = p
		if patch.is_empty():
			var dots: Array[Vector3] = []          # offset x, offset y, size
			for n in 16:
				var o := Vector2.from_angle(randf() * TAU) * sqrt(randf())
				dots.append(Vector3(o.x, o.y, randf_range(0.3, 0.55)))
			patch = {"uv": uv, "amount": 0.0, "cold": 0.0, "age": 0.0, "dots": dots}
			_patches.append(patch)
		if patch.cold < 1.0:
			patch.amount = minf(patch.amount + delta / visor_fill_time, 1.0)
			patch.age = 0.0
	elif freezing:
		for p in _patches:
			if p.cold < 1.0:
				p.cold = minf(p.cold + delta / freeze_time, 1.0)
				if p.cold >= 1.0 and p.amount >= 0.8:
					_seal(p.uv)

# Worst unsealed crack (scuffs don't leak, so they're skipped). Center if there are none.
func _target_crack() -> Vector2:
	var stress: int = _helmet.get_script().get_script_constant_map()["Crack"]["STRESS"]
	var sealed: Dictionary = _helmet.get("sealed_cracks") if "sealed_cracks" in _helmet else {}
	var best := Vector3(0.5, 0.5, -1.0)
	for i in _helmet._cracks.size():
		var c: Vector3 = _helmet._cracks[i]
		if _helmet._types[i] != stress and c.z > sealed.get(Vector2(c.x, c.y), -1.0) and c.z > best.z:
			best = c
	return Vector2(best.x, best.y)

func _seal(uv: Vector2) -> void:
	if not "sealed_cracks" in _helmet:
		push_warning("Add the sealed_cracks edit to helmet_overlay.gd to stop leaks.")
		return
	for c in _helmet._cracks:
		var at := Vector2(c.x, c.y)
		if at.distance_to(uv) < 0.18:
			_helmet.sealed_cracks[at] = c.z

func _update_patches(delta: float) -> void:
	if _helmet._cracks.is_empty() and "sealed_cracks" in _helmet:
		_helmet.sealed_cracks.clear()
	for i in range(_patches.size() - 1, -1, -1):
		var p := _patches[i]
		if p.cold >= 1.0 and p.amount >= 0.8:
			continue                          # hardened: stays as a scar
		p.age += delta
		if p.age > soft_lifetime:
			p.amount -= delta
			if p.amount <= 0.0:
				_patches.remove_at(i)
	_visor.queue_redraw()

func _draw_visor() -> void:
	var size := _visor.size
	var r := size.y * visor_patch_radius
	for p in _patches:
		var color := SOFT.lerp(HARD, p.cold)
		color.a = lerpf(0.97, frozen_patch_opacity, p.cold)
		var shown := int(ceilf(p.amount * p.dots.size()))
		for n in shown:
			var d: Vector3 = p.dots[n]
			var at: Vector2 = p.uv * size + Vector2(d.x, d.y) * r
			_visor.draw_circle(at, d.z * r, color)
			_visor.draw_circle(at - Vector2.ONE * d.z * r * 0.25, d.z * r * 0.4, color.lightened(0.25))

func _clear() -> void:
	while not _blobs.is_empty():
		_remove_blob(0)
	for l in _leaks:
		if is_instance_valid(l.node):
			l.node.queue_free()
	_leaks.clear()
	_patches.clear()
	if "sealed_cracks" in _helmet:
		_helmet.sealed_cracks.clear()
