extends Node

func crack(impact_uv: Vector2, amount: float = 0.3) -> void:
	var mat := $Screen.material_override as ShaderMaterial   # your monitor's mesh
	if mat.get_shader_parameter("bg_damage") <= 0.001:
		mat.set_shader_parameter("bg_impact", impact_uv)       # first hit decides the location
	var to := minf(mat.get_shader_parameter("bg_damage") + amount, 1.0)
	create_tween().tween_property(mat, "shader_parameter/bg_damage", to, 0.15)
