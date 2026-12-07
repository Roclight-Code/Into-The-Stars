extends StaticBody3D

@export var prompt_text := "Hide"

@export_group("Monster")
@export var lose_distance := 20.0
@export var check_delay := 1.5

@export_group("Look limits (read by the player)")
@export var look_yaw_limit := 35.0
@export var look_pitch_min := -20.0
@export var look_pitch_max := 25.0
@export var transition_time := 0.6

@onready var anim: AnimationPlayer = $AnimationPlayer

var occupied := false

var _hunter: Node = null
var _player: Node = null

func get_prompt() -> String:
	return prompt_text

func interact(player) -> void:
	if occupied:
		return
	player.sit_down(self)

func before_enter(_p) -> void:
	anim.play("open")
	await anim.animation_finished

func after_enter(player) -> void:
	occupied = true
	_player = player
	player.hidden = true
	anim.play("close")

	_hunter = null
	for e in get_tree().get_nodes_in_group("enemy"):
		if e.has_method("is_pursuing") and e.is_pursuing() \
				and e.global_position.distance_to(global_position) <= lose_distance:
			_hunter = e
			e.check_hide_spot(self)
			break

func before_exit(player) -> void:
	player.hidden = false
	_cancel_hunter()
	anim.play("open")
	await anim.animation_finished

# Called by the monster once it reaches CheckPoint.
func monster_open(enemy) -> void:
	if not occupied or enemy != _hunter:
		return
	await get_tree().create_timer(check_delay).timeout
	if not occupied or enemy != _hunter:   # player might have bailed out meanwhile
		return
	anim.play("open")
	_player.hidden = false
	if _player.has_method("caught"):
		_player.caught(enemy)

func _cancel_hunter() -> void:
	if is_instance_valid(_hunter) and _hunter.has_method("hide_spot_abandoned"):
		_hunter.hide_spot_abandoned(self)
	_hunter = null

func after_exit(_p) -> void:
	occupied = false
	anim.play("close")
