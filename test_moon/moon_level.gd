extends Node3D
## Standalone moon test level.
##
## Nothing in the existing game is modified. This scene only REUSES:
##   player/player.tscn, node.gd (PSX material swap), ui/psx_layer.gd, shaders/psx_post.gdshader
## Everything else (terrain, sky, planets, rings, comets) is built here at runtime.
## Run this scene directly (F6 with moon_test.tscn open).

const SKY_SHADER := preload("res://test_moon/moon_sky.gdshader")
const PLANET_SHADER := preload("res://test_moon/planet.gdshader")
const RING_SHADER := preload("res://test_moon/planet_ring.gdshader")
const COMET_TAIL_SHADER := preload("res://test_moon/comet_tail.gdshader")

const RING_INNER := 1.35
const RING_OUTER := 2.3
const COMET_DISTANCE := 2200.0

@export_group("Terrain")
@export var terrain_size := 400.0
@export_range(40, 300) var grid_cells := 160
@export var hill_height := 4.0
@export var noise_seed := 1337
@export var crater_count := 70
@export var crater_radius_range := Vector2(6.0, 45.0)
## Raised crater-wall ridge around the edge so you can't walk off the world. 0 = none.
@export var edge_wall_height := 28.0
## Meters of ground per repeat of the dust texture.
@export var uv_tile_size := 6.0

@export_group("Sky")
## Keep this at or below ~3000 so the planets stay inside the camera's far plane (4000).
@export var sky_distance := 3000.0
@export var dust_ring_count := 4000
@export var dust_ring_tilt := 28.0
@export var dust_ring_yaw := 65.0
@export var comet_count := 3
@export var comet_speed := 1.0
@export var comet_head_radius := 14.0
@export var comet_tail_length := 450.0

@export_group("Player")
## Off by default so the player moves exactly like in the real game.
@export var low_gravity := false
@export var moon_gravity := 1.62
@export var moon_jump_velocity := 2.4

# One entry per planet. Angles are degrees: az 0 = straight ahead (-Z), +90 = right.
# "width" is the apparent size in the sky in degrees.
var _planet_defs := [
	{"az": 30.0, "el": 22.0, "width": 24.0, "ca": Color(0.86, 0.68, 0.45), "cb": Color(0.55, 0.36, 0.25),
		"atmo": Color(1.0, 0.75, 0.5), "bands": 14.0, "ring": true, "tilt": 22.0, "shine": true, "seed": 3.0},
	{"az": -55.0, "el": 14.0, "width": 7.0, "ca": Color(0.2, 0.45, 0.7), "cb": Color(0.25, 0.6, 0.45),
		"atmo": Color(0.4, 0.7, 1.0), "bands": 3.0, "ring": false, "tilt": 0.0, "shine": false, "seed": 8.0},
	{"az": 205.0, "el": 38.0, "width": 3.5, "ca": Color(0.55, 0.52, 0.5), "cb": Color(0.35, 0.33, 0.32),
		"atmo": Color(0.6, 0.6, 0.6), "bands": 6.0, "ring": false, "tilt": 0.0, "shine": false, "seed": 15.0},
]

var _noise := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()
var _craters: Array[Vector3] = []   # x, z (stored in .y), radius (stored in .z)
var _comets: Array[Dictionary] = []
var _sky_rig: Node3D
var _sun: DirectionalLight3D

@onready var player: Node3D = $Player


func _ready() -> void:
	_rng.seed = noise_seed
	_setup_noise_and_craters()
	_build_environment()
	_build_terrain()
	_build_sky_rig()
	_apply_psx_to_level()
	_spawn_player()


func _process(delta: float) -> void:
	# Keep the sky rig centered on the player so planets never get closer or parallax.
	if _sky_rig and player:
		_sky_rig.global_position = player.global_position
	for c in _comets:
		var dir: Vector3 = c["dir"].rotated(c["axis"], c["speed"] * comet_speed * delta)
		c["dir"] = dir
		var vel: Vector3 = c["axis"].cross(dir).normalized()
		var x := vel.cross(dir).normalized()
		var z := x.cross(vel)
		c["node"].transform = Transform3D(Basis(x, vel, z), dir * COMET_DISTANCE)


func _physics_process(_delta: float) -> void:
	if player.global_position.y < -80.0:
		player.set("velocity", Vector3.ZERO)
		_spawn_player()


# ---------------------------------------------------------------- environment

func _ring_basis() -> Basis:
	return Basis(Vector3.UP, deg_to_rad(dust_ring_yaw)) * Basis(Vector3.FORWARD, deg_to_rad(dust_ring_tilt))


func _build_environment() -> void:
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = SKY_SHADER
	sky_mat.set_shader_parameter("band_normal", _ring_basis() * Vector3.UP)
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.05, 0.06, 0.10)
	env.ambient_light_energy = 1.0
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	add_child(we)

	_sun = DirectionalLight3D.new()
	_sun.name = "Sun"
	_sun.rotation_degrees = Vector3(-35.0, 40.0, 0.0)
	_sun.light_color = Color(1.0, 0.96, 0.88)
	_sun.light_energy = 1.3
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 120.0
	add_child(_sun)


# -------------------------------------------------------------------- terrain

func _setup_noise_and_craters() -> void:
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.seed = noise_seed
	_noise.frequency = 0.012
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = 4

	var half := terrain_size * 0.5 * 0.85
	var tries := 0
	while _craters.size() < crater_count and tries < crater_count * 20:
		tries += 1
		var r := exp(_rng.randf_range(log(crater_radius_range.x), log(crater_radius_range.y)))
		var pos := Vector2(_rng.randf_range(-half, half), _rng.randf_range(-half, half))
		if pos.length() < r + 20.0:   # keep the spawn area clear
			continue
		_craters.append(Vector3(pos.x, pos.y, r))


func _height(x: float, z: float) -> float:
	var h := _noise.get_noise_2d(x, z) * hill_height
	for c in _craters:
		var dx := x - c.x
		var dz := z - c.y
		var r := c.z
		var d2 := dx * dx + dz * dz
		if d2 > r * r * 9.0:
			continue
		var t := sqrt(d2) / r
		var depth := r * 0.22
		if t < 1.0:
			h += depth * (t * t - 1.0)                                  # bowl
		h += depth * 0.25 * exp(-pow((t - 1.0) * 3.0, 2.0))             # raised rim
	var edge := maxf(absf(x), absf(z)) / (terrain_size * 0.5)
	if edge > 0.7:
		var k := (edge - 0.7) / 0.3
		h += k * k * edge_wall_height
	return h


func _build_terrain() -> void:
	var n := grid_cells
	var cell := terrain_size / float(n)
	var half := terrain_size * 0.5
	var stride := n + 1

	var heights := PackedFloat32Array()
	heights.resize(stride * stride)
	for zi in stride:
		for xi in stride:
			heights[zi * stride + xi] = _height(-half + xi * cell, -half + zi * cell)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for zi in stride:
		for xi in stride:
			var hl := heights[zi * stride + maxi(xi - 1, 0)]
			var hr := heights[zi * stride + mini(xi + 1, n)]
			var hd := heights[maxi(zi - 1, 0) * stride + xi]
			var hu := heights[mini(zi + 1, n) * stride + xi]
			var normal := Vector3(hl - hr, 2.0 * cell, hd - hu).normalized()
			var px := -half + xi * cell
			var pz := -half + zi * cell
			st.set_normal(normal)
			st.set_uv(Vector2(px, pz) / uv_tile_size)
			st.add_vertex(Vector3(px, heights[zi * stride + xi], pz))
	for zi in n:
		for xi in n:
			var i := zi * stride + xi
			st.add_index(i)
			st.add_index(i + 1)
			st.add_index(i + stride)
			st.add_index(i + 1)
			st.add_index(i + stride + 1)
			st.add_index(i + stride)
	var mesh := st.commit()

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _make_dust_texture()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mesh.surface_set_material(0, mat)

	var mi := MeshInstance3D.new()
	mi.name = "MoonTerrain"
	mi.mesh = mesh
	add_child(mi)
	mi.create_trimesh_collision()   # StaticBody3D on collision layer 1 (World), like the real levels


func _make_dust_texture() -> ImageTexture:
	var size := 128
	var tex_noise := FastNoiseLite.new()
	tex_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	tex_noise.seed = noise_seed + 1
	tex_noise.frequency = 0.05
	tex_noise.fractal_octaves = 3
	var img := tex_noise.get_seamless_image(size, size)
	img.convert(Image.FORMAT_RGB8)
	var dark := Color(0.30, 0.29, 0.28)
	var light := Color(0.62, 0.60, 0.57)
	for y in size:
		for x in size:
			var v := img.get_pixel(x, y).r
			var c := dark.lerp(light, v)
			var speck := _rng.randf()
			if speck < 0.04:
				c *= 0.6          # little dark pits
			elif speck > 0.985:
				c *= 1.25         # bright dust grains
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


# ------------------------------------------------------------------------ sky

func _sky_dir(az_deg: float, el_deg: float) -> Vector3:
	var az := deg_to_rad(az_deg)
	var el := deg_to_rad(el_deg)
	return Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el))


func _build_sky_rig() -> void:
	_sky_rig = Node3D.new()
	_sky_rig.name = "SkyRig"
	_sky_rig.add_to_group("no_psx")   # node.gd skips this whole subtree
	add_child(_sky_rig)

	var sun_dir := _sun.global_transform.basis.z   # points toward the sun
	for def in _planet_defs:
		_add_planet(def, sun_dir)
	_add_dust_ring()
	for i in comet_count:
		_add_comet()


func _add_planet(def: Dictionary, sun_dir: Vector3) -> void:
	var dir := _sky_dir(def["az"], def["el"])
	var radius := sky_distance * tan(deg_to_rad(def["width"]) * 0.5)

	var planet := MeshInstance3D.new()
	planet.name = "Planet"
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 48
	sphere.rings = 24
	planet.mesh = sphere
	var mat := ShaderMaterial.new()
	mat.shader = PLANET_SHADER
	mat.set_shader_parameter("color_a", def["ca"])
	mat.set_shader_parameter("color_b", def["cb"])
	mat.set_shader_parameter("atmo_color", def["atmo"])
	mat.set_shader_parameter("band_freq", def["bands"])
	mat.set_shader_parameter("seed_offset", def["seed"])
	mat.set_shader_parameter("light_dir", sun_dir)
	planet.material_override = mat
	planet.position = dir * sky_distance
	planet.scale = Vector3.ONE * radius
	_sky_rig.add_child(planet)

	if def["ring"]:
		var ring := MeshInstance3D.new()
		ring.name = "Ring"
		ring.mesh = _make_ring_mesh()
		var ring_mat := ShaderMaterial.new()
		ring_mat.shader = RING_SHADER
		ring_mat.set_shader_parameter("inner", RING_INNER)
		ring_mat.set_shader_parameter("outer", RING_OUTER)
		ring_mat.set_shader_parameter("ring_color", def["ca"].lightened(0.2))
		ring_mat.set_shader_parameter("seed_offset", def["seed"])
		ring.material_override = ring_mat
		ring.rotation_degrees = Vector3(def["tilt"], 0.0, 12.0)
		planet.add_child(ring)   # child of the planet, so it scales with it

	if def["shine"]:
		# Faint light from the big planet onto the ground, so shadows aren't pure black.
		var fill := DirectionalLight3D.new()
		fill.name = "PlanetShine"
		fill.light_color = def["atmo"]
		fill.light_energy = 0.12
		add_child(fill)
		fill.global_transform = Transform3D(Basis.looking_at(-dir, Vector3.UP), Vector3.ZERO)


func _make_ring_mesh(segments: int = 96) -> ArrayMesh:
	var verts := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in segments + 1:
		var a := TAU * i / segments
		var d := Vector3(cos(a), 0.0, sin(a))
		verts.append(d * RING_INNER)
		verts.append(d * RING_OUTER)
	for i in segments:
		var a := i * 2
		indices.append_array([a, a + 1, a + 2, a + 1, a + 3, a + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _add_dust_ring() -> void:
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
	mm.instance_count = dust_ring_count
	var basis := _ring_basis()
	for i in dust_ring_count:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(2300.0, 3300.0)
		var h := _rng.randfn(0.0, 90.0)
		var pos := basis * Vector3(cos(a) * r, h, sin(a) * r)
		var s := _rng.randf_range(5.0, 14.0)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * s), pos))
		mm.set_instance_color(i, Color.from_hsv(_rng.randf_range(0.5, 0.8), _rng.randf_range(0.0, 0.4), _rng.randf_range(0.5, 1.0)))

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "StardustRing"
	mmi.multimesh = mm
	_sky_rig.add_child(mmi)


func _add_comet() -> void:
	var dir := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(0.2, 0.9), _rng.randf_range(-1.0, 1.0)).normalized()
	var axis := dir.cross(Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0))).normalized()

	var comet := Node3D.new()
	comet.name = "Comet"

	var head := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 1.0
	head_mesh.height = 2.0
	head_mesh.radial_segments = 12
	head_mesh.rings = 6
	head.mesh = head_mesh
	head.scale = Vector3.ONE * comet_head_radius
	var head_mat := StandardMaterial3D.new()
	head_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	head_mat.albedo_color = Color(0.9, 0.97, 1.0)
	head.material_override = head_mat
	comet.add_child(head)

	var tail := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = comet_head_radius * 1.6
	cone.bottom_radius = 0.0
	cone.height = comet_tail_length
	cone.radial_segments = 12
	cone.rings = 1
	cone.cap_top = false
	cone.cap_bottom = false
	tail.mesh = cone
	tail.position = Vector3(0.0, -comet_tail_length * 0.5, 0.0)   # head at the node origin, tail trails behind (-Y)
	var tail_mat := ShaderMaterial.new()
	tail_mat.shader = COMET_TAIL_SHADER
	tail_mat.set_shader_parameter("tail_length", comet_tail_length)
	tail.material_override = tail_mat
	comet.add_child(tail)

	_sky_rig.add_child(comet)
	_comets.append({"node": comet, "dir": dir, "axis": axis, "speed": _rng.randf_range(0.012, 0.03)})


# ------------------------------------------------------------- reuse existing

func _apply_psx_to_level() -> void:
	# Reuses node.gd exactly as it is: it swaps StandardMaterial3D for the PSX shader
	# and skips anything in the "no_psx" group. Called by hand because the terrain
	# is built at runtime, after a node.gd instance in the scene would already have run.
	var converter: Node = preload("res://node.gd").new()
	converter.call("_convert", self)
	converter.free()


func _spawn_player() -> void:
	player.global_position = Vector3(0.0, _height(0.0, 0.0) + 1.2, 0.0)
	if low_gravity:
		player.set("gravity", moon_gravity)
		player.set("jump_velocity", moon_jump_velocity)
