class_name HackSensor
extends Node
## Measures how close an enemy is to the tracked node (the rover) and turns that into a
## 0..1 "hack intensity". Anything that can be hacked (the data terminal now, the lidar
## later) listens to this instead of doing its own distance checks.

signal intensity_changed(value: float)
signal hack_started
signal hack_ended

## Node whose distance to enemies matters (the rover).
@export var tracked: Node3D
@export var enemy_group := "enemy"
## Intensity starts rising at this distance. 0 = use NoiseBus's CLOSE range (matches the sonar rings).
@export var start_distance := 0.0
## Intensity reaches 1 at this distance. 0 = use NoiseBus's VERY_CLOSE range.
@export var full_distance := 0.0
## How fast intensity builds up / dies down (units per second, full range is 1.0).
@export var rise_speed := 1.5
@export var fall_speed := 0.5
## Hacked state begins above the first value and ends below the second, so it doesn't flicker at the edge.
@export_range(0.0, 1.0) var hacked_above := 0.25
@export_range(0.0, 1.0) var recovered_below := 0.1

@export_group("Debug")
## Forces at least this much intensity, so you can test without moving the watcher.
@export_range(0.0, 1.0) var debug_intensity := 0.0

var intensity := 0.0
var hacked := false


func _ready() -> void:
	if start_distance <= 0.0:
		start_distance = NoiseBus.RANGES[NoiseBus.Level.CLOSE]
	if full_distance <= 0.0:
		full_distance = NoiseBus.RANGES[NoiseBus.Level.VERY_CLOSE]


func _process(delta: float) -> void:
	var target := maxf(_target_intensity(), debug_intensity)
	var speed := rise_speed if target > intensity else fall_speed
	var new_value := move_toward(intensity, target, speed * delta)
	if new_value != intensity:
		intensity = new_value
		intensity_changed.emit(intensity)

	if not hacked and intensity >= hacked_above:
		hacked = true
		hack_started.emit()
	elif hacked and intensity <= recovered_below:
		hacked = false
		hack_ended.emit()


func _target_intensity() -> float:
	if tracked == null:
		return 0.0
	var nearest := INF
	for e in get_tree().get_nodes_in_group(enemy_group):
		if e is Node3D:
			nearest = minf(nearest, (e as Node3D).global_position.distance_to(tracked.global_position))
	if nearest == INF:
		return 0.0
	return clampf(inverse_lerp(start_distance, full_distance, nearest), 0.0, 1.0)
