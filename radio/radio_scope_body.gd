extends StaticBody3D
## The clickable part of the scope (collision layer 2, like ScreenBody on the logs monitor).
## Finds the RadioScope above it and tells it the player wants to use it.

@export var prompt_text := "Tune radio"


func get_prompt() -> String:
	return prompt_text


func interact(player) -> void:
	var node := get_parent()
	while node != null and not node.has_method("enter"):
		node = node.get_parent()
	if node == null:
		push_warning("RadioScopeBody '%s' is not inside a RadioScope" % get_path())
		return
	node.enter(player)
