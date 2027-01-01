extends Control

@export var ocean: Ocean

@onready var toggle_button: Button = $VBox/Header/ToggleButton
@onready var content: Control = $VBox/Content
@onready var height_slider: HSlider = $VBox/Content/HeightRow/Slider
@onready var height_val_label: Label = $VBox/Content/HeightRow/ValLabel
@onready var chop_slider: HSlider = $VBox/Content/ChopRow/Slider
@onready var chop_val_label: Label = $VBox/Content/ChopRow/ValLabel
@onready var wind_slider: HSlider = $VBox/Content/WindRow/Slider
@onready var wind_val_label: Label = $VBox/Content/WindRow/ValLabel

func _ready() -> void:
	if not ocean:
		ocean = get_node_or_null("../../Ocean") as Ocean

	toggle_button.pressed.connect(_on_toggle_pressed)
	height_slider.value_changed.connect(_on_height_changed)
	chop_slider.value_changed.connect(_on_chop_changed)
	wind_slider.value_changed.connect(_on_wind_changed)

	if ocean:
		height_slider.value = ocean.wave_height
		chop_slider.value = ocean.choppiness
		wind_slider.value = ocean.wind_direction_deg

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

func _update_labels() -> void:
	height_val_label.text = "%.2f m" % height_slider.value
	chop_val_label.text = "%.2f" % chop_slider.value
	wind_val_label.text = "%d°" % int(wind_slider.value)
