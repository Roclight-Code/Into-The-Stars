extends CanvasLayer

signal scare_finished

## Fraction of the screen where the sprite's center sits. (0.5, 0.5) = dead center.
@export var anchor_pos := Vector2(0.5, 0.5)
@export var sprite_scale := 1.0

@onready var sprite: AnimatedSprite2D = $Sprite

func _ready() -> void:
	visible = false
	sprite.animation_finished.connect(_on_animation_finished)
	get_viewport().size_changed.connect(_reposition)
	_reposition()

func _reposition() -> void:
	sprite.scale = Vector2.ONE * sprite_scale
	sprite.position = get_viewport().get_visible_rect().size * anchor_pos

## Play any animation from the Sprite Frames by name, e.g. play_scare("lunge")
func play_scare(anim_name: StringName) -> void:
	if not sprite.sprite_frames.has_animation(anim_name):
		push_warning("Overlay has no animation named '%s'" % anim_name)
		return
	visible = true
	sprite.play(anim_name)

func _on_animation_finished() -> void:
	visible = false
	scare_finished.emit()
