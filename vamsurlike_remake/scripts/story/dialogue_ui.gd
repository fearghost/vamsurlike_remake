class_name DialogueUI
extends CanvasLayer

## Displays dialogue text at the bottom 30% of the screen.
## Connected to StoryDirector.signals for show/hide lifecycle.
## Kit styling (box tint, gold accent line, speaker/text colors) in _apply_theme().

const UiTheme := preload("res://scripts/ui/ui_theme.gd")

@onready var speaker_label: Label = $SpeakerLabel
@onready var text_label: Label = $TextLabel
@onready var continue_button: Button = $ContinueButton
@onready var background: ColorRect = $Background

var is_displaying: bool = false

signal dialogue_completed


func _ready() -> void:
	hide_dialogue()
	continue_button.pressed.connect(_on_continue_button_pressed)
	_apply_theme()


func show_dialogue(speaker: String, text: String) -> void:
	speaker_label.text = speaker
	text_label.text = text
	is_displaying = true
	visible = true


func hide_dialogue() -> void:
	is_displaying = false
	visible = false


func _on_continue_button_pressed() -> void:
	hide_dialogue()
	dialogue_completed.emit()


func _apply_theme() -> void:
	background.color = Color(0.04, 0.045, 0.06, 0.88)
	# Thin gold accent line along the top edge of the dialogue box.
	var accent := ColorRect.new()
	accent.color = UiTheme.GOLD_DIM
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background.add_child(accent)
	accent.set_anchors_preset(Control.PRESET_TOP_WIDE)
	accent.offset_bottom = 3.0
	speaker_label.add_theme_color_override("font_color", UiTheme.GOLD)
	speaker_label.add_theme_font_size_override("font_size", 20)
	speaker_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	speaker_label.add_theme_constant_override("outline_size", 4)
	text_label.add_theme_color_override("font_color", UiTheme.TEXT)
	UiTheme.style_button(continue_button, 16)
