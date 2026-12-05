extends CanvasLayer

## Where the bottom-center of the hands sits, as a fraction of the screen.
## (0.5, 1.0) = bottom-center. Nudge x to move them left/right.
@export var anchor_pos := Vector2(0.5, 1.0)
@export var hands_scale := 1.0

@onready var hands: AnimatedSprite2D = $Hands

func _ready() -> void:
	# Pin the sprite's origin to its bottom-center so it sits on the screen edge
	var tex := hands.sprite_frames.get_frame_texture("point", 0)
	hands.centered = false
	hands.offset = Vector2(-tex.get_width() / 2.0, -tex.get_height())

	hands.animation = "point"
	hands.frame = 0
	hands.animation_finished.connect(_on_point_finished)

	get_viewport().size_changed.connect(_reposition)
	_reposition()

func _reposition() -> void:
	hands.scale = Vector2.ONE * hands_scale
	hands.position = get_viewport().get_visible_rect().size * anchor_pos

func play_point() -> void:
	if hands.is_playing():
		return
	hands.play("point")

func _on_point_finished() -> void:
	hands.stop()
	hands.frame = 0

func set_hands_visible(v: bool) -> void:
	visible = v
