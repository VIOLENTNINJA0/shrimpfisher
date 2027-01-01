extends Control

@export var ocean: Ocean
@export var raft: Raft
@export var live_water: LiveWater

@onready var toggle_button: Button = $VBox/Header/ToggleButton
@onready var content: Control = $VBox/Content
@onready var height_slider: HSlider = $VBox/Content/HeightRow/Slider
@onready var height_val_label: Label = $VBox/Content/HeightRow/ValLabel
@onready var chop_slider: HSlider = $VBox/Content/ChopRow/Slider
@onready var chop_val_label: Label = $VBox/Content/ChopRow/ValLabel
@onready var wind_slider: HSlider = $VBox/Content/WindRow/Slider
@onready var wind_val_label: Label = $VBox/Content/WindRow/ValLabel
@onready var load_slider: HSlider = $VBox/Content/LoadRow/Slider
@onready var load_val_label: Label = $VBox/Content/LoadRow/ValLabel
@onready var speed_slider: HSlider = $VBox/Content/SpeedRow/Slider
@onready var speed_val_label: Label = $VBox/Content/SpeedRow/ValLabel
@onready var show_probes_toggle: CheckButton = $VBox/Content/ProbesRow/CheckButton
@onready var live_water_toggle: CheckButton = $VBox/Content/LiveWaterRow/CheckButton
@onready var wake_slider: HSlider = $VBox/Content/WakeRow/Slider
@onready var wake_val_label: Label = $VBox/Content/WakeRow/ValLabel

func _ready() -> void:
	if not ocean:
		ocean = get_node_or_null("../../Ocean") as Ocean
	if not raft:
		raft = get_node_or_null("../../Box") as Raft
	if not live_water:
		live_water = get_node_or_null("../../LiveWater") as LiveWater

	toggle_button.pressed.connect(_on_toggle_pressed)
	height_slider.value_changed.connect(_on_height_changed)
	chop_slider.value_changed.connect(_on_chop_changed)
	wind_slider.value_changed.connect(_on_wind_changed)
	load_slider.value_changed.connect(_on_load_changed)
	speed_slider.value_changed.connect(_on_speed_changed)
	show_probes_toggle.toggled.connect(_on_show_probes_toggled)
	live_water_toggle.toggled.connect(_on_live_water_toggled)
	wake_slider.value_changed.connect(_on_wake_changed)

	if ocean:
		height_slider.value = ocean.wave_height
		chop_slider.value = ocean.choppiness
		wind_slider.value = ocean.wind_direction_deg

	if raft:
		load_slider.value = raft.extra_load
		speed_slider.value = raft.top_speed
		show_probes_toggle.button_pressed = raft.show_probes

	if live_water:
		live_water_toggle.button_pressed = live_water.enabled
		wake_slider.value = live_water.wake_strength

	_update_labels()

func _on_toggle_pressed() -> void:
	content.visible = not content.visible
	toggle_button.text = "▼ Wave Lab" if not content.visible else "▲ Wave Lab"

func _on_height_changed(val: float) -> void:
	if ocean:
		ocean.wave_height = val
	_update_labels()

func _on_chop_changed(val: float) -> void:
	if ocean:
		ocean.choppiness = val
	_update_labels()

func _on_wind_changed(val: float) -> void:
	if ocean:
		ocean.wind_direction_deg = val
	_update_labels()

func _on_load_changed(val: float) -> void:
	if raft:
		raft.extra_load = val
	_update_labels()

func _on_speed_changed(val: float) -> void:
	if raft:
		raft.top_speed = val
	_update_labels()

func _on_show_probes_toggled(pressed: bool) -> void:
	if raft:
		raft.show_probes = pressed

func _on_live_water_toggled(pressed: bool) -> void:
	if live_water:
		live_water.enabled = pressed

func _on_wake_changed(val: float) -> void:
	if live_water:
		live_water.wake_strength = val
	_update_labels()

func _update_labels() -> void:
	height_val_label.text = "%.2f m" % height_slider.value
	chop_val_label.text = "%.2f" % chop_slider.value
	wind_val_label.text = "%d°" % int(wind_slider.value)
	load_val_label.text = "%d kg" % int(load_slider.value)
	speed_val_label.text = "%d m/s" % int(speed_slider.value)
	wake_val_label.text = "%.2f" % wake_slider.value
