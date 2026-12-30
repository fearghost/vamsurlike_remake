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
	# Night-cathedral backdrop art (moon, castle silhouette, fog, gothic arch).
	var backdrop := UiTheme.make_backdrop(UiTheme.BG_MAIN_MENU)
	add_child(backdrop)
	move_child(backdrop, 1)
	# Warm bloom behind the title + edge vignette; inserted right after the
	# backdrop so labels/buttons stay crisp and clicks pass through freely.
	var glow := UiTheme.make_radial_overlay(UiTheme.GOLD_GLOW, Color(0, 0, 0, 0), Vector2(0.5, 0.24), 0.45)
	add_child(glow)
	move_child(glow, 2)
	var vignette := UiTheme.make_radial_overlay(Color(0, 0, 0, 0), Color(0, 0, 0, 0.55), Vector2(0.5, 0.5), 0.72)
	add_child(vignette)
	move_child(vignette, 3)
	# Ornate metallic title art replaces the plain label text (label node kept).
	$TitleLabel.text = ""
	var logo := UiTheme.make_centered_art(UiTheme.TITLE_LOGO, Vector2(640.0, 168.0), 620.0)
	logo.name = "TitleArt"
	add_child(logo)
	_build_divider()
	UiTheme.style_button_ornate(start_button, UiTheme.BUTTON_FRAME)
	UiTheme.style_button_ornate(continue_button, UiTheme.BUTTON_FRAME)
	UiTheme.style_button_ornate(exit_button, UiTheme.BUTTON_FRAME)
	# The title logo, divider and emblem are add_child()'d AFTER the buttons, so in
	# tree (paint) order they sit ON TOP of the buttons — the logo paints over
	# Start/Continue/Exit whenever the artwork reaches them. Raise the interactive
	# buttons above all decorative art so they stay visible and clickable.
	for btn in [start_button, continue_button, exit_button]:
		move_child(btn, get_child_count() - 1)


## Heraldic divider under the title: two thin gold lines flanking a sword emblem.
func _build_divider() -> void:
	var y := 268.0
	for seg_x in [476.0, 664.0]:
		var seg := ColorRect.new()
		seg.color = UiTheme.GOLD_DIM
		seg.position = Vector2(seg_x, y)
		seg.size = Vector2(140.0, 2.0)
		seg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(seg)
	var emblem := UiTheme.make_centered_art(UiTheme.EMBLEM_SWORD, Vector2(640.0, y + 2.0), 28.0)
	emblem.name = "DividerEmblem"
	add_child(emblem)
