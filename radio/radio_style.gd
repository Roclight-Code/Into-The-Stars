class_name RadioStyle
extends Resource
## Everything the art team can change about the radio screen, no code needed.
## Layout values are fractions of the screen (0 to 1), so they keep working if the
## SubViewport size changes. Duplicate radio_style_default.tres to make variants
## and assign one to the RadioTuning node's "Style" slot.

@export_group("Labels")
@export var show_title := true
@export var title_text := "TUNE SIGNAL"
@export var amplitude_label := "AMPLITUDE"
@export var frequency_label := "FREQUENCY"
@export var phase_label := "PHASE"
@export var meter_label := "SIGNAL"

@export_group("Fonts")
## Leave empty to use Godot's default font.
@export var font: Font
@export var title_size := 16
@export var label_size := 13
@export var meter_label_size := 12

@export_group("Art")
## Drawn behind everything, stretched to the whole screen (e.g. a CRT bezel or grid art).
@export var background_texture: Texture2D
## Drawn on top of everything (e.g. glass reflections, scanlines, vignette).
@export var overlay_texture: Texture2D
@export var show_backdrop := true
@export var backdrop_color := Color(0, 0, 0, 0.55)
@export var show_panel := true
@export var panel_color := Color(0.04, 0.07, 0.05, 0.95)
@export var border_color := Color(0.4, 0.9, 0.55)
@export var border_width := 2.0

@export_group("Layout (fractions of the screen)")
@export var panel_rect := Rect2(0.0833, 0.0972, 0.8333, 0.8056)
@export var title_position := Vector2(0.1146, 0.1528)
@export var wave_rect := Rect2(0.1146, 0.1875, 0.7708, 0.3472)
@export var sliders_rect := Rect2(0.1146, 0.5625, 0.7708, 0.2292)
@export var meter_rect := Rect2(0.1146, 0.8368, 0.7708, 0.0174)
@export var timer_rect := Rect2(0.1146, 0.8715, 0.7708, 0.0069)
## How much of each slider row the text label takes up on the left.
@export_range(0.05, 0.5) var slider_label_fraction := 0.15

@export_group("Parts (turn off what the art doesn't need)")
## Off = no on-screen sliders (use this with physical knobs). Keyboard still works.
@export var show_sliders := true
@export var show_meter := true
@export var show_timer := true

@export_group("Wave")
@export var wave_background_color := Color(0, 0, 0, 0.35)
@export var wave_color := Color(0.5, 0.85, 0.6)
@export var good_color := Color(0.3, 1.0, 0.45)
@export var select_color := Color(1.0, 0.85, 0.3)
@export var ghost_color := Color(0.4, 0.9, 0.55, 0.3)
## Color the wave fades to during the pause before the scream.
@export var locked_color := Color(1.0, 0.25, 0.2)
@export var line_width := 2.0
@export var ghost_width := 2.0
@export var glow_enabled := true
@export var glow_width := 9.0
@export_range(0.0, 1.0) var glow_strength := 0.35
## Wave height range as a fraction of the wave area (at lowest / highest amplitude).
@export var amplitude_range := Vector2(0.12, 0.46)
## Wavelength as a fraction of the wave area width (at lowest / highest frequency).
@export var wavelength_range := Vector2(0.27, 0.0676)
## Pixels between points on the line. Smaller = smoother, slightly more work.
@export var point_spacing := 3.0

@export_group("Graticule")
@export var show_graticule := true
@export var graticule_columns := 10
@export var graticule_rows := 8
@export var graticule_color := Color(0.4, 0.9, 0.55, 0.12)
@export var graticule_center_color := Color(0.4, 0.9, 0.55, 0.3)

@export_group("Sliders")
@export var slider_track_height := 10.0
@export var slider_track_color := Color(1, 1, 1, 0.1)
@export var slider_handle_size := Vector2(8, 18)

@export_group("Meters")
@export var meter_background_color := Color(1, 1, 1, 0.08)
@export var meter_color := Color(0.5, 0.85, 0.6)
@export var meter_locked_color := Color(0.3, 1.0, 0.45)
@export var timer_color := Color(0.4, 0.9, 0.55)
@export var timer_low_color := Color(1.0, 0.25, 0.2)
## The timer bar switches to its low color below this fraction of time left.
@export_range(0.0, 1.0) var timer_low_fraction := 0.25

@export_group("Scope Look")
@export var scope_enabled := true
## Faint extra copies of the wave that land slightly off each frame.
@export_range(0, 6) var retrace_count := 2
@export_range(0.0, 1.0) var retrace_alpha := 0.3
## Sideways wobble of the copies, in fractions of one wavelength.
@export var jitter_x := 0.012
## Up/down wobble of the copies, in pixels.
@export var jitter_y := 1.5
## How much parts of the line dim. 0 = even brightness.
@export_range(0.0, 1.0) var flicker_strength := 0.4
## How fast the dim/bright patches drift along the line.
@export var flicker_speed := 5.0

func label_for(i: int) -> String:
	match i:
		0: return amplitude_label
		1: return frequency_label
		_: return phase_label
