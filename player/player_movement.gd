extends CharacterBody3D

@export var speed := 5.0
@export var jump_velocity := 4.5
@export var mouse_sensitivity := 0.003

@export_group("Sitting")
@export var sit_yaw_limit := 70.0
@export var sit_pitch_min := -50.0
@export var sit_pitch_max := 40.0
@export var sit_transition_time := 0.35

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

@onready var head: Node3D = $Head
@onready var ray: RayCast3D = $Head/Camera3D/InteractRay
@onready var prompt: Label = $HUD/PromptLabel
@onready var reticle: ColorRect = $HUD/Reticle
@onready var body_collision: CollisionShape3D = $CollisionShape3D
@onready var camera: Camera3D = $Head/Camera3D
@onready var helmet = $Head/Camera3D/HelmetOverlay

var current_target: Node = null
var held_target: Node = null
var sitting := false
var current_seat: Node3D = null
var _transitioning := false

var controls_locked := false

@export_group("Stumble")
@export var stumble_shove_speed := 3.5   # m/s push at strength 1
@export var shove_decay := 14.0          # how fast the push dies off
@export var stumble_control_loss := 0.3  # seconds steering is weakened (scaled by strength)
@export var stumble_camera_degrees := Vector3(7.0, 3.0, 6.0)  # pitch, yaw, roll kick
@export var stumble_stiffness := 110.0   # higher = snappier recovery
@export var stumble_damping := 8.5       # lower = more wobble
@export var stumble_shake_degrees := 1.2 # fast tremor on top of the kick
@export var stumble_shake_time := 0.6

var _shove := Vector3.ZERO
var _kick := Vector3.ZERO      # camera rotation offset in degrees (pitch, yaw, roll)
var _kick_vel := Vector3.ZERO
var _shake := 0.0
var _control_loss := 0.0

@export_group("Fling")
@export var fling_speed := 9.0           # m/s at strength 1
@export var fling_decay := 12.0          # lower = flies further (9 m/s at 12 stops in about 3.4 m)
@export var fling_control_loss := 0.8    # seconds steering is mostly gone
@export var impact_min_speed := 4.0      # slower wall hits do nothing
@export var impact_max_speed := 10.0     # this fast = full severity
@export var impact_crack_max := 0.6      # crack severity at full speed
@export var impact_camera_degrees := Vector3(8.0, 4.0, 12.0)   # extra pitch, yaw, roll snap at full impact speed
@export var head_travel := 0.07        # meters the head moves toward the wall at full impact
@export var head_stiffness := 150.0
@export var head_damping := 11.0

var _flinging := false
var _shove_decay_now := 14.0

var _head_off := Vector3.ZERO
var _head_vel := Vector3.ZERO
var _head_applied := Vector3.ZERO

var hidden := false

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	ray.add_exception(self)

func _unhandled_input(event: InputEvent) -> void:
	# DEBUG: F4 = test stumble, Shift+F4 = clear cracks (remove once something real triggers it)
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F4:
		if event.shift_pressed:
			helmet.clear_cracks()
		else:
			stumble()
		return

	# DEBUG: F5 = crack at a point ahead and to the right (tests hit placement)
	#if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F5:
		#var test_point: Vector3 = camera.global_position - camera.global_basis.z + camera.global_basis.x * 0.5
		#helmet.add_crack_at_world(test_point, 0.5)
		#return

	# DEBUG: F5 / F6 / F7 = fling forward / left / right (stand 1-3 m from a wall)
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_F5: fling(-global_transform.basis.z)
			KEY_F6: fling(-global_transform.basis.x)
			KEY_F7: fling(global_transform.basis.x)

	# Locked (e.g. zoomed in on the crank): ignore look, stand up, and mouse capture
	if controls_locked:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var dx: float = event.relative.x * mouse_sensitivity
		var dy: float = event.relative.y * mouse_sensitivity
		if _transitioning:
			pass
		elif sitting:
			var yaw := deg_to_rad(_seat_value("look_yaw_limit", sit_yaw_limit))
			var pmin := deg_to_rad(_seat_value("look_pitch_min", sit_pitch_min))
			var pmax := deg_to_rad(_seat_value("look_pitch_max", sit_pitch_max))
			head.rotation.y = clampf(head.rotation.y - dx, -yaw, yaw)
			head.rotation.x = clampf(head.rotation.x - dy, pmin, pmax)
		else:
			rotate_y(-dx)
			head.rotate_x(-dy)
			head.rotation.x = clamp(head.rotation.x, deg_to_rad(-89), deg_to_rad(89))

	if event.is_action_pressed("stand_up") and sitting:
		stand_up()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta: float) -> void:
	# Locked: no movement, no interact raycast, hide the prompt and reticle
	if controls_locked:
		prompt.text = ""
		reticle.visible = false
		_shove = Vector3.ZERO
		return
	reticle.visible = true

	if not sitting and not _transitioning:
		if not is_on_floor():
			velocity.y -= gravity * delta

		if Input.is_action_just_pressed("ui_accept") and is_on_floor():
			velocity.y = jump_velocity

		var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var direction := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()

		# stumbling weakens steering for a moment
		_control_loss = maxf(_control_loss - delta, 0.0)
		var control := 1.0 - 0.7 * clampf(_control_loss / maxf(stumble_control_loss, 0.01), 0.0, 1.0)

		if direction:
			velocity.x = direction.x * speed * control
			velocity.z = direction.z * speed * control
		else:
			velocity.x = move_toward(velocity.x, 0, speed)
			velocity.z = move_toward(velocity.z, 0, speed)

		# the shove rides on top of normal movement and fades out
		velocity.x += _shove.x
		velocity.z += _shove.z
		_shove = _shove.move_toward(Vector3.ZERO, _shove_decay_now * delta)

		var pre_vel := velocity
		move_and_slide()
		if _flinging:
			_check_fling_impact(pre_vel)
			if _shove.length() < 1.0:
				_flinging = false
	else:
		_shove = Vector3.ZERO

	if not _transitioning:
		#if ray.is_colliding():
			#var c := ray.get_collider()
			#print("Ray hit: ", c.name, " | has interact: ", c.has_method("interact"))
		_update_target()
		_handle_interact_input()

func _update_target() -> void:
	# While E is held on something, stay locked on it even if we look away
	if held_target:
		return
	var hit: Node = null
	if ray.is_colliding():
		var collider := ray.get_collider()
		# While seated, ignore the seat itself so it doesn't prompt "Sit"
		if collider and collider.has_method("interact") and not (sitting and collider == current_seat):
			hit = collider

	if hit != current_target:
		if current_target and is_instance_valid(current_target) and current_target.has_method("release"):
			current_target.release(self)
		current_target = hit

	if current_target:
		prompt.text = "[E] " + current_target.get_prompt()
		reticle.color = Color(1, 1, 0)
	else:
		prompt.text = ""
		reticle.color = Color(1, 1, 1)

func _handle_interact_input() -> void:
	# Something is held: it only lets go when E is released, wherever we're looking
	if held_target:
		if not is_instance_valid(held_target):
			held_target = null
		elif not Input.is_action_pressed("interact"):
			if held_target.has_method("release"):
				held_target.release(self)
			held_target = null
		elif held_target.has_method("hold"):
			held_target.hold(self)
		return

	if current_target == null:
		return

	if Input.is_action_just_pressed("interact"):
		current_target.interact(self)
		# Only things with hold() get locked on; seats and one-shot interactables don't
		if current_target.has_method("hold"):
			held_target = current_target

func sit_down(seat: Node3D) -> void:
	if sitting or _transitioning:
		return
	_transitioning = true
	current_seat = seat
	velocity = Vector3.ZERO

	if seat.has_method("before_enter"):
		await seat.before_enter(self)

	body_collision.disabled = true

	var sit_point := seat.get_node_or_null("SitPoint") as Node3D
	var target: Node3D = sit_point if sit_point else seat

	head.rotation.y = 0.0
	var pitch := clampf(head.rotation.x,
			deg_to_rad(_seat_value("look_pitch_min", sit_pitch_min)),
			deg_to_rad(_seat_value("look_pitch_max", sit_pitch_max)))
	var t := _seat_value("transition_time", sit_transition_time)

	var tween := create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "global_position", target.global_position, t)
	tween.tween_property(self, "global_rotation", target.global_rotation, t)
	tween.tween_property(head, "rotation:x", pitch, t)
	await tween.finished

	sitting = true
	_transitioning = false
	if seat.has_method("after_enter"):
		seat.after_enter(self)

func stand_up() -> void:
	if not sitting or _transitioning:
		return

	if held_target:
		if is_instance_valid(held_target) and held_target.has_method("release"):
			held_target.release(self)
		held_target = null

	_transitioning = true
	var seat := current_seat

	rotate_y(head.rotation.y)
	head.rotation.y = 0.0

	if seat.has_method("before_exit"):
		await seat.before_exit(self)

	var stand_point := seat.get_node_or_null("StandPoint") as Node3D
	var target_pos: Vector3 = stand_point.global_position if stand_point \
			else seat.global_position + seat.global_transform.basis.z * 0.8

	var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "global_position", target_pos, _seat_value("transition_time", sit_transition_time))
	await tween.finished

	body_collision.disabled = false
	sitting = false
	current_seat = null
	_transitioning = false
	if seat.has_method("after_exit"):
		seat.after_exit(self)

func _process(delta: float) -> void:
	delta = minf(delta, 0.05)
	# Spring pulls the camera kick back to zero with a couple of overshoots
	_kick_vel += (-stumble_stiffness * _kick - stumble_damping * _kick_vel) * delta
	_kick += _kick_vel * delta

	# Fast tremor on top, fading out
	_shake = move_toward(_shake, 0.0, delta / maxf(stumble_shake_time, 0.01))
	var t := Time.get_ticks_msec() / 1000.0
	var tremor := Vector3(
			sin(t * 53.0) + sin(t * 31.0 + 1.7),
			sin(t * 47.0 + 0.6) + sin(t * 29.0 + 4.1),
			sin(t * 41.0 + 2.9)) * 0.5 * _shake * _shake * stumble_shake_degrees

	# While a console/radio/monitor owns the camera, leave it alone
	_head_vel += (-head_stiffness * _head_off - head_damping * _head_vel) * delta
	_head_off += _head_vel * delta
	if controls_locked:
		# a console/radio owns the camera: undo our offset and stop
		if _head_applied != Vector3.ZERO:
			camera.position -= _head_applied
			_head_applied = Vector3.ZERO
		_head_off = Vector3.ZERO
		_head_vel = Vector3.ZERO
	else:
		camera.rotation_degrees = _kick + tremor
		camera.position += _head_off - _head_applied
		_head_applied = _head_off


# push_dir: world-space direction you're shoved toward (Vector3.ZERO = random shove from behind)
# strength: 1.0 = normal stumble
func stumble(push_dir: Vector3 = Vector3.ZERO, strength: float = 1.0, cracks: bool = true, hit_point: Variant = null, visor_jolt: bool = true) -> void:
	strength = clampf(strength, 0.0, 2.0)
	push_dir.y = 0.0
	if push_dir.length() < 0.01:
		push_dir = global_transform.basis * Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, -0.2))
		push_dir.y = 0.0
	push_dir = push_dir.normalized()
	var local := global_transform.basis.inverse() * push_dir   # x = right, -z = forward

	# camera kick: pitch dips when shoved forward, roll/yaw lean with the sideways push
	var w := sqrt(stumble_stiffness)
	_kick_vel += Vector3(
			local.z * stumble_camera_degrees.x,
			-local.x * stumble_camera_degrees.y,
			-local.x * stumble_camera_degrees.z) * w * strength
	_shake = 1.0

	# body shove (not while seated or using a console)
	if not sitting and not _transitioning and not controls_locked:
		_shove_decay_now = shove_decay
		_shove += push_dir * stumble_shove_speed * strength
		_control_loss = stumble_control_loss * strength

	# visor slides separately, then cracks
	if visor_jolt:
		helmet.jolt(Vector2(local.x, local.z), strength)
	if cracks:
		if hit_point is Vector3:
			helmet.add_crack_at_world(hit_point, 0.35 * strength)
		else:
			helmet.add_crack_from_push(Vector2(local.x, local.z), 0.35 * strength)

# Throw the player hard. push_dir: world-space direction they're thrown toward.
func fling(push_dir: Vector3, strength: float = 1.0) -> void:
	push_dir.y = 0.0
	if push_dir.length() < 0.01 or sitting or _transitioning or controls_locked:
		return
	push_dir = push_dir.normalized()
	stumble(push_dir, strength, false)               # camera kick + visor slide
	_shove = push_dir * fling_speed * strength       # replaces stumble's small shove
	_shove_decay_now = fling_decay
	_control_loss = fling_control_loss * strength
	_flinging = true


func _check_fling_impact(pre_vel: Vector3) -> void:
	for i in get_slide_collision_count():
		var n := get_slide_collision(i).get_normal()
		if absf(n.y) > 0.7:
			continue   # floor / ceiling
		var impact := -pre_vel.dot(n)
		if impact >= impact_min_speed:
			_flinging = false
			_register_impact(impact, n)
			return


func _register_impact(impact_speed: float, normal: Vector3) -> void:
	var t := clampf(inverse_lerp(impact_min_speed, impact_max_speed, impact_speed), 0.0, 1.0)
	var into := -normal
	into.y = 0.0
	if into.length() < 0.01:
		return
	var local := global_transform.basis.inverse() * into.normalized()
	var angle := atan2(local.x, -local.z)   # 0 = front, +90° = right, -90° = left

	var visible_hit: bool = helmet.add_crack_from_angle(angle, lerpf(0.15, impact_crack_max, t))
	if not visible_hit:
		pass   # hit behind the player: no crack, hidden-leak / hiss hook goes here
	# visible_hit == false means it hit behind the player: no crack, but this is
	# where a hidden leak / hiss can go later.

	# rebound off the wall with a stronger head snap the harder the hit
	var away := normal
	away.y = 0.0
	_shove = Vector3.ZERO
	stumble(away, 0.6 + t, false, null, false)
	# the helmet stops at the wall but the head keeps going, so the frame slides away from it
	helmet.jolt(Vector2(local.x, local.z), 0.6 + t)
	# extra head snap on impact, scaled by how hard the hit was
	var away_local := global_transform.basis.inverse() * away.normalized()
	_kick_vel += Vector3(
			away_local.z * impact_camera_degrees.x,
			-away_local.x * impact_camera_degrees.y,
			-away_local.x * impact_camera_degrees.z) * sqrt(stumble_stiffness) * t
	# head keeps going toward the wall inside the helmet, and the helmet edge swings into view
	_head_vel += (head.transform.basis.inverse() * local) * head_travel * sqrt(head_stiffness) * t * 1.5
	helmet.slam(angle, lerpf(0.4, 1.0, t))
	helmet.impact_fx(angle, lerpf(0.4, 1.0, t))

#player.stumble(push_dir, 1.0, true, collision.get_position()) <- To call player stumble

func _seat_value(prop: StringName, fallback: float) -> float:
	if current_seat and prop in current_seat:
		return current_seat.get(prop)
	return fallback
