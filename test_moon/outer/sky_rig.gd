@tool
class_name SkyRig
extends Node3D
## Parent of everything that lives in the sky (planets, comets, dust ring).
##  - At runtime it stays centered on the player, so sky objects never get closer or shift.
##  - It tells planets where the sun is, so their lit side follows the Sun node.
##  - It lines up the hazy band in the sky shader with the dust ring's plane.

@export var follow_target: Node3D
@export var sun: DirectionalLight3D
@export var world_environment: WorldEnvironment
## Optional: the node whose flat plane the hazy band should follow (the dust ring).
@export var band_follows: Node3D

## Direction pointing toward the sun (world space). Planets read this.
var toward_sun := Vector3.UP


func _process(_delta: float) -> void:
	if not Engine.is_editor_hint() and follow_target:
		global_position = follow_target.global_position
	if sun:
		toward_sun = sun.global_transform.basis.z.normalized()
	if world_environment and world_environment.environment and band_follows:
		var sky := world_environment.environment.sky
		if sky and sky.sky_material is ShaderMaterial:
			var mat := sky.sky_material as ShaderMaterial
			var n := band_follows.global_transform.basis.y.normalized()
			var current = mat.get_shader_parameter("band_normal")
			if current == null or not (current as Vector3).is_equal_approx(n):
				mat.set_shader_parameter("band_normal", n)
