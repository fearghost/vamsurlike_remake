extends CanvasLayer


## Main menu screen with Start, Continue, and Exit buttons.
## Dark-fantasy kit styling (palette, bloom, vignette, buttons, divider) is
## applied in _apply_theme() — see scripts/ui/ui_theme.gd.

const UiTheme := preload("res://scripts/ui/ui_theme.gd")

@onready var start_button: Button = $StartButton
@onready var continue_button: Button = $ContinueButton
@onready var exit_button: Button = $ExitButton


func _ready() -> void:
	start_button.pressed.connect(_on_start_pressed)
	continue_button.pressed.connect(_on_continue_pressed)
	exit_button.pressed.connect(_on_exit_pressed)

	# Disable Continue if no save exists
	_update_continue_button()
	_apply_theme()


func _on_start_pressed() -> void:
	print("[MainMenu] Start button pressed!")
	var gm := get_node_or_null("/root/GameManager")
	if gm != null:
		gm.reset_game()
		print("[MainMenu] GameManager reset done")
	var scene_path := "res://scenes/ui/character_select.tscn"
	var scene := load(scene_path)
	if scene == null:
		push_error("[MainMenu] FAILED to load scene: %s" % scene_path)
		printerr("[MainMenu] Scene load failed!")
		return
	print("[MainMenu] Character select loaded, changing...")
	var result := get_tree().change_scene_to_packed(scene)
	print("[MainMenu] change_scene result: %d" % result)


func _on_continue_pressed() -> void:
	print("[MainMenu] Continuing saved game")
	var gm := get_node_or_null("/root/GameManager")
	if gm != null:
		gm.change_state(GameManager.GameState.COMBAT)
	get_tree().change_scene_to_file("res://scenes/game/combat_demo.tscn")


func _on_exit_pressed() -> void:
	print("[MainMenu] Exiting game")
	get_tree().quit()


func _update_continue_button() -> void:
	var has_save := FileAccess.file_exists("user://save_data.json")
	continue_button.disabled = not has_save


func _apply_theme() -> void:
	var bg := $Background as ColorRect
	bg.color = UiTheme.BG_DEEP
	# Warm bloom behind the title + edge vignette; inserted right after the
	# background so labels/buttons stay crisp and clicks pass through freely.
	var glow := UiTheme.make_radial_overlay(UiTheme.GOLD_GLOW, Color(0, 0, 0, 0), Vector2(0.5, 0.26), 0.45)
	add_child(glow)
	move_child(glow, 1)
	var vignette := UiTheme.make_radial_overlay(Color(0, 0, 0, 0), Color(0, 0, 0, 0.55), Vector2(0.5, 0.5), 0.72)
	add_child(vignette)
	move_child(vignette, 2)
	UiTheme.style_title($TitleLabel, UiTheme.GOLD, 64)
	_build_divider()
	UiTheme.style_button(start_button)
	UiTheme.style_button(continue_button)
	UiTheme.style_button(exit_button)


## Heraldic divider under the title: two thin gold lines flanking a small diamond.
func _build_divider() -> void:
	var y := 252.0
	for seg_x in [480.0, 652.0]:
		var seg := ColorRect.new()
		seg.color = UiTheme.GOLD_DIM
		seg.position = Vector2(seg_x, y)
		seg.size = Vector2(148.0, 2.0)
		seg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(seg)
	var diamond := Polygon2D.new()
	diamond.polygon = PackedVector2Array([Vector2(640.0, y - 5.0), Vector2(646.0, y + 1.0), Vector2(640.0, y + 7.0), Vector2(634.0, y + 1.0)])
	diamond.color = UiTheme.GOLD
	add_child(diamond)
