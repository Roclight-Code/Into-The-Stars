func is_pursuing() -> bool:
	return state == State.CHASE

func check_hide_spot(spot) -> void:
	state = State.CHECK_HIDE
	# walk to spot.get_node("CheckPoint").global_position, then:
	# spot.monster_open(self)

func hide_spot_abandoned(_spot) -> void:
	state = State.CHASE      # you stepped out, it's chasing again

if player.hidden:
	return false   # can't see the player
