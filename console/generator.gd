extends Node3D

signal lidar_changed(is_on: bool)
signal heat_changed(value: float)
signal power_changed(is_on: bool)
signal lockout_changed(is_locked: bool)
signal lidar_forced_off

@export var max_heat := 100.0
@export var redline_start := 80.0       # heat where the redline begins (the gauge reads this)
@export var lidar_heat := 2.0           # heat per second while lidar is on
@export var drive_heat := 2.0           # heat per second while driving
@export var steer_heat := 2.0           # heat per second while steering
@export var idle_cooldown := 1.0        # heat lost per second, generator on, nothing running
@export var shutdown_cooldown := 5.0    # heat lost per second while switched off
@export var cool_threshold := 60.0      # after overheating, must cool to this before use

var heat := 0.0
var is_on := true
var locked := false
var lidar_active := false
var driving := false
var steering := false

func _process(delta: float) -> void:
	var gain := 0.0
	if is_on:
		if lidar_active:
			gain += lidar_heat
		if driving:
			gain += drive_heat
		if steering:
			gain += steer_heat

	var rate := -idle_cooldown
	if not is_on:
		rate = -shutdown_cooldown
	elif gain > 0.0:
		rate = gain

	var old := heat
	heat = clampf(heat + rate * delta, 0.0, max_heat)

	if heat >= max_heat and not locked:
		_set_locked(true)
		_force_lidar_off()
	elif locked and heat <= cool_threshold:
		_set_locked(false)

	if heat != old:
		heat_changed.emit(heat)

# --- called by other scripts ---

func can_use_rover() -> bool:        # movement, crank, etc.
	return is_on and not locked

func can_use_lidar() -> bool:
	return is_on and not locked

func set_lidar(on: bool) -> bool:    # returns whether the lidar is now on
	if on and not can_use_lidar():
		return false
	if lidar_active != on:
		lidar_active = on
		lidar_changed.emit(lidar_active)
	return lidar_active

func toggle_power() -> void:         # hook your switch to this
	is_on = not is_on
	if not is_on:
		_force_lidar_off()
	power_changed.emit(is_on)

# --- internal ---

func _set_locked(v: bool) -> void:
	locked = v
	lockout_changed.emit(locked)

func _force_lidar_off() -> void:
	if lidar_active:
		lidar_active = false
		lidar_changed.emit(false)
		lidar_forced_off.emit()
