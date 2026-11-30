extends Control

signal unread_changed(total: int)

@export var skin: ConsoleSkin   # button images + sounds
## While the terminal is hacked, hide the normal menus and logs so only the hack is on screen.
@export var hide_ui_when_hacked := true

@onready var creatures_section: CategorySection = $HBox/Sidebar/CreaturesSection
@onready var audio_section: CategorySection = $HBox/Sidebar/AudioSection
@onready var emails_section: CategorySection = $HBox/Sidebar/EmailsSection
@onready var content_panel = $HBox/ContentPanel
@onready var hbox: Control = $HBox
@onready var hack_overlay = get_node_or_null("HackOverlay")   # optional, see hack_overlay.gd
@onready var screensaver: Control = get_node_or_null("Screensaver")   # optional, see screensaver.gd

var _in_use := false   # true once the player is at the terminal and the menus have taken over
var _hacked := false

func _fit_to_viewport() -> void:
	position = Vector2.ZERO
	size = get_viewport_rect().size

func _ready() -> void:
	_fit_to_viewport()
	get_viewport().size_changed.connect(_fit_to_viewport)
	for s in [creatures_section, audio_section, emails_section]:
		s.set_skin(skin)
	for e in LogDatabase.creatures: creatures_section.add_entry(e)
	for e in LogDatabase.audio: audio_section.add_entry(e)
	for e in LogDatabase.emails: emails_section.add_entry(e)

	for section in [creatures_section, audio_section, emails_section]:
		section.entry_selected.connect(_on_entry_selected)
		section.unread_changed.connect(_on_section_unread_changed)

	LogDatabase.log_added.connect(_on_log_added)
	_refresh_layers()

func _on_log_added(entry: LogEntry) -> void:
	if entry is CreatureLog:
		creatures_section.add_entry(entry, true)
	elif entry is AudioLog:
		audio_section.add_entry(entry, true)
	elif entry is EmailLog:
		emails_section.add_entry(entry, true)

func _on_entry_selected(entry: LogEntry) -> void:
	content_panel.show_entry(entry)

func get_unread_total() -> int:
	return creatures_section.unread.size() + audio_section.unread.size() + emails_section.unread.size()

func _on_section_unread_changed() -> void:
	unread_changed.emit(get_unread_total())

func console_entered() -> void:
	_play_sound(skin.console_enter_sound if skin else null)

func console_exited() -> void:
	_play_sound(skin.console_exit_sound if skin else null)

func _play_sound(stream: AudioStream) -> void:
	if stream == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = stream
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()

func use_speaker(speaker) -> void:
	content_panel.audio_view.use_speaker(speaker)

# --- Hacked state (called by LogsMonitor) ---

func set_hack_state(on: bool) -> void:
	_hacked = on
	_refresh_layers()
	if hack_overlay:
		hack_overlay.set_hacked(on)

func set_hack_intensity(v: float) -> void:
	if hack_overlay:
		hack_overlay.set_intensity(v)

# --- Screensaver / menus (called by LogsMonitor) ---

## true = switch from the screensaver to the data logs selection screen, false = back again.
func set_in_use(on: bool) -> void:
	_in_use = on
	_refresh_layers()

func _refresh_layers() -> void:
	# The menus are only shown while somebody is using the terminal (or always, if there is no
	# Screensaver node), and a hack blanks them out.
	var show_menus := _in_use or screensaver == null
	if hide_ui_when_hacked and _hacked:
		show_menus = false
	hbox.visible = show_menus
	if screensaver:
		screensaver.visible = not _in_use and not _hacked
