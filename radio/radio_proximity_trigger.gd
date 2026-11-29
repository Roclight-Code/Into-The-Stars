class_name RadioProximityTrigger
extends Node
## Opens the radio tuning puzzle when an enemy gets close to the tracked node (the rover).

@export var radio: RadioTuning
## Node whose distance to enemies matters (the rover, or the player).
@export var tracked: Node3D
@export var enemy_group := "enemy"
## Distance that triggers the puzzle. 0 = use NoiseBus's CLOSE range so it matches the sonar rings.
@export var trigger_distance := 0.0
## Breathing room after the puzzle ends before it can pop up again.
@export var cooldown_after_solve := 20.0
@export var cooldown_after_close := 8.0
@export var check_interval := 0.2

var _cooldown := 0.0
var _timer := 0.0


func _ready() -> void:
	if trigger_distance <= 0.0:
		trigger_distance = NoiseBus.RANGES[NoiseBus.Level.CLOSE]
	radio.solved.connect(func(): _cooldown = cooldown_after_solve)
	radio.closed.connect(func(): _cooldown = cooldown_after_close)
	radio.failed.connect(func(): _cooldown = cooldown_after_close)


func _process(delta: float) -> void:
	_cooldown = maxf(_cooldown - delta, 0.0)
	_timer += delta
	if _timer < check_interval:
		return
	_timer = 0.0
	if radio.active or _cooldown > 0.0 or tracked == null:
		return
	for e in get_tree().get_nodes_in_group(enemy_group):
		if e is Node3D and (e as Node3D).global_position.distance_to(tracked.global_position) <= trigger_distance:
			radio.start()
			return
