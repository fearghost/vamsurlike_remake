extends CanvasLayer

## Character selection screen — picks one of three fighters before combat starts.
## Each card shows a live quarter-view preview (same drawing path as the in-game body).
## Kit styling (framed cards, bloom, vignette, buttons) is applied in _apply_theme().

const UiTheme := preload("res://scripts/ui/ui_theme.gd")

@onready var preview_female: Node2D = $PreviewFemale
@onready var preview_male: Node2D = $PreviewMale
@onready var preview_racid: Node2D = $PreviewRacid
@onready var female_button: Button = $FemaleSelectButton
@onready var male_button: Button = $MaleSelectButton
@onready var racid_button: Button = $RacidSelectButton
@onready var back_button: Button = $BackButton


func _ready() -> void:
	_build_preview(preview_female, "female_knight")
	_build_preview(preview_male, "male_knight")
	_build_preview(preview_racid, "racid")
	female_button.pressed.connect(func(): _on_select("female_knight"))
	male_button.pressed.connect(func(): _on_select("male_knight"))
	racid_button.pressed.connect(func(): _on_select("racid"))
	back_button.pressed.connect(_on_back_pressed)
	_apply_theme()


func _build_preview(node: Node2D, character_id: String) -> void:
	if node == null or not is_instance_valid(node):
		push_error("[CharacterSelect] preview node missing for %s" % character_id)
		return
	# Iolin gets a dedicated original vector illustration (larger bust portrait) instead of the tiny live body preview.
	if character_id == "female_knight":
		var ill_script := load("res://scripts/ui/iolin_illustration.gd") as Script
		if ill_script == null:
			push_error("[CharacterSelect] failed to load iolin_illustration.gd — no preview for %s" % character_id)
			return
		var ill := Node2D.new()
		ill.set_script(ill_script)
		ill.name = "IolinIllustration"
		node.add_child(ill)
		return
	# Styner / Racid: user-supplied splash-art portraits with the same framed-card
	# treatment as Iolin's replace the tiny live body preview.
	if character_id == "male_knight" or character_id == "racid":
		var portrait_script := load("res://scripts/ui/character_portrait.gd") as Script
		if portrait_script == null:
			push_error("[CharacterSelect] failed to load character_portrait.gd — no preview for %s" % character_id)
			return
		var portrait_file := ""
		match character_id:
			"male_knight":
				portrait_file = "res://assets/sprites/styner_portrait.png"
			"racid":
				portrait_file = "res://assets/sprites/racid_portrait.png"
		node.scale = Vector2.ONE  # scene scale 4.5 sized the tiny body; portraits draw at final px size
		var portrait := Node2D.new()
		portrait.set_script(portrait_script)
		portrait.name = "CharacterPortrait"
		portrait.texture_path = portrait_file
		node.add_child(portrait)
		return
	var body_script := load("res://scripts/player/character_body.gd") as Script
	if body_script == null:
		push_error("[CharacterSelect] failed to load character_body.gd — no preview for %s" % character_id)
		return
	var data = load("res://data/characters/%s.tres" % character_id) as CharacterData
	if data == null:
		push_error("[CharacterSelect] character '%s' missing — preview will fall back to female knight" % character_id)
	var body: Variant  # explicit Variant — dynamic dispatch to the attached CharacterBody script
	body = Node2D.new()
	body.set_script(body_script)
	body.name = "CharacterBody"
	body.setup(data)
	node.add_child(body)


func _on_select(character_id: String) -> void:
	print("[CharacterSelect] selected %s" % character_id)
	var gm := get_node_or_null("/root/GameManager")
	if gm != null and gm.has_method("set_selected_character"):
		gm.set_selected_character(character_id)
	var scene := load("res://scenes/game/combat_demo.tscn") as PackedScene
	if scene == null:
		push_error("[CharacterSelect] FAILED to load combat scene")
		return
	get_tree().change_scene_to_packed(scene)


func _on_back_pressed() -> void:
	var scene := load("res://scenes/ui/main_menu.tscn") as PackedScene
	if scene == null:
		push_error("[CharacterSelect] FAILED to load main menu scene")
		return
	get_tree().change_scene_to_packed(scene)


func _apply_theme() -> void:
	var bg := $Background as ColorRect
	bg.color = UiTheme.BG_DEEP
	# Same night-cathedral backdrop, dimmed so the knight columns stay readable.
	var backdrop := UiTheme.make_backdrop(UiTheme.BG_MAIN_MENU, 0.5)
	add_child(backdrop)
	move_child(backdrop, 1)
	# Cool steel bloom + edge vignette behind the knight columns.
	var glow := UiTheme.make_radial_overlay(UiTheme.STEEL_GLOW, Color(0, 0, 0, 0), Vector2(0.5, 0.45), 0.55)
	add_child(glow)
	move_child(glow, 2)
	var vignette := UiTheme.make_radial_overlay(Color(0, 0, 0, 0), Color(0, 0, 0, 0.5), Vector2(0.5, 0.5), 0.72)
	add_child(vignette)
	move_child(vignette, 3)
	UiTheme.style_title($TitleLabel, UiTheme.GOLD, 46)
	# Ornate framed cards behind each knight column (preview + name + select button).
	_add_card(Rect2(60.0, 150.0, 320.0, 455.0), preview_female)
	_add_card(Rect2(480.0, 150.0, 320.0, 455.0), preview_male)
	_add_card(Rect2(900.0, 150.0, 320.0, 455.0), preview_racid)
	for name_label in [$NameFemale, $NameMale, $NameRacid]:
		var lbl := name_label as Label
		lbl.add_theme_color_override("font_color", UiTheme.TEXT)
		lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		lbl.add_theme_constant_override("outline_size", 4)
	UiTheme.style_button_ornate(female_button, UiTheme.BUTTON_FRAME, 22)
	UiTheme.style_button_ornate(male_button, UiTheme.BUTTON_FRAME, 22)
	UiTheme.style_button_ornate(racid_button, UiTheme.BUTTON_FRAME, 22)
	UiTheme.style_button_ornate(back_button, UiTheme.BUTTON_FRAME, 18)


## Inserts the ornate card frame into the tree right behind `behind` so it
## renders underneath the preview/name/button of that column.
func _add_card(rect: Rect2, behind: Node) -> void:
	var card := UiTheme.make_card_art(rect)
	add_child(card)
	move_child(card, behind.get_index())
