extends CanvasLayer

## Game over screen with Retry and Main Menu buttons.
## Kit styling (crimson bloom, heavy vignette, title, buttons) in _apply_theme().

const UiTheme := preload("res://scripts/ui/ui_theme.gd")

@onready var retry_button: Button = $RetryButton
@onready var menu_button: Button = $MenuButton


func _ready() -> void:
	retry_button.pressed.connect(_on_retry_pressed)
	menu_button.pressed.connect(_on_menu_pressed)
	_apply_theme()


func _on_retry_pressed() -> void:
	print("[GameOver] Retry - restarting stage")
	get_tree().change_scene_to_file("res://scenes/game/combat_demo.tscn")


func _on_menu_pressed() -> void:
	print("[GameOver] Returning to main menu")
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


func _apply_theme() -> void:
	var bg := $Background as ColorRect
	bg.color = UiTheme.BG_DEEP
	# Crimson bloom behind the title + heavy vignette for a somber finish.
	var glow := UiTheme.make_radial_overlay(UiTheme.CRIMSON_GLOW, Color(0, 0, 0, 0), Vector2(0.5, 0.30), 0.45)
	add_child(glow)
	move_child(glow, 1)
	var vignette := UiTheme.make_radial_overlay(Color(0, 0, 0, 0), Color(0, 0, 0, 0.6), Vector2(0.5, 0.5), 0.70)
	add_child(vignette)
	move_child(vignette, 2)
	UiTheme.style_title($TitleLabel, UiTheme.CRIMSON, 64)
	UiTheme.style_button(retry_button)
	UiTheme.style_button(menu_button)
