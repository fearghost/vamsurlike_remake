class_name PlayerHud
extends CanvasLayer


## HUD overlay showing player HP bar, stage number, level and XP progress.


@onready var hp_bar: ProgressBar = $HPBar
@onready var stage_label: Label = $StageLabel

var level_label: Label = null
var xp_bar: ProgressBar = null
var dash_button: CircularButton = null
# 초필살기 (ultimate) button — same pattern as 혼/dash: its own CircularButton, hidden
# until the player reaches level 10, then shows a cooldown countdown while recharging.
var ultimate_button: CircularButton = null


func _ready() -> void:
	# Build the XP bar + level label under the stage label (built in code so no
	# scene file needs to be kept in sync with the layout)
	level_label = Label.new()
	level_label.name = "LevelLabel"
	level_label.text = "Lv 1"
	# Stage label occupies y=60..90 (see player_hud.tscn) — keep the level
	# label below it so they don't overlap.
	level_label.position = Vector2(20, 96)
	add_child(level_label)

	xp_bar = ProgressBar.new()
	xp_bar.name = "XPBar"
	xp_bar.min_value = 0
	xp_bar.max_value = 100
	xp_bar.position = Vector2(20, 120)
	xp_bar.size = Vector2(300, 12)
	add_child(xp_bar)

	# Connect to the PlayerStats node if it exists in the tree
	var player_stats := _find_player_stats()
	if player_stats != null:
		if not player_stats.hp_changed.is_connected(update_hp):
			player_stats.hp_changed.connect(update_hp)
		if not player_stats.died.is_connected(_on_player_died):
			player_stats.died.connect(_on_player_died)
		if not player_stats.xp_changed.is_connected(update_xp):
			player_stats.xp_changed.connect(update_xp)

	# Build the dash button (혼) — a separate round control that appears only once the
	# skill is picked; it shows the cooldown countdown while waiting and turns bright when ready.
	# The touchable area matches the drawn circle exactly (see CircularButton), so taps outside
	# the visible rim are ignored. Anchored to the bottom-right corner with margins so it stays
	# inside the screen at any aspect ratio (fixed pixel position was being clipped by edge UI).
	# The joystick idle hint is bottom-LEFT, so no overlap.
	var dash_radius := 40.0
	dash_button = CircularButton.new()
	dash_button.name = "DashButton"
	dash_button.radius = dash_radius
	dash_button.set_label("혼")
	dash_button.anchor_left = 1.0
	dash_button.anchor_right = 1.0
	dash_button.anchor_top = 1.0
	dash_button.anchor_bottom = 1.0
	dash_button.offset_left = -(2 * dash_radius + 24.0)   # diameter + right margin
	dash_button.offset_right = -24.0
	dash_button.offset_top = -(2 * dash_radius + 24.0)    # diameter + bottom margin
	dash_button.offset_bottom = -24.0
	dash_button.visible = false
	add_child(dash_button)
	if not dash_button.pressed.is_connected(_on_dash_button_pressed):
		dash_button.pressed.connect(_on_dash_button_pressed)

	# 초필살기 button — sits just left of 혼 (dash), same size family, hidden until unlocked.
	var ult_radius := 40.0
	ultimate_button = CircularButton.new()
	ultimate_button.name = "UltimateButton"
	ultimate_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	ultimate_button.offset_right = -float(2 * int(dash_radius) + 24) - 14.0
	ultimate_button.offset_left = ultimate_button.offset_right - ult_radius * 2.0
	ultimate_button.offset_top = -ult_radius * 2.0 - 24.0
	ultimate_button.offset_bottom = -24.0
	ultimate_button.radius = ult_radius
	ultimate_button.fill_color = Color(1.0, 0.72, 0.25, 0.92)   # 오Range — amber, distinct from 혼's blue
	ultimate_button.set_label("초필")
	ultimate_button.visible = false   # revealed by _process once level >= 10
	add_child(ultimate_button)
	if not ultimate_button.pressed.is_connected(_on_ultimate_button_pressed):
		ultimate_button.pressed.connect(_on_ultimate_button_pressed)

	# Style both bars — dark translucent track + colored fill so they are actually visible,
	# and refresh initial values (signals only fire on change).
	_style_bar(hp_bar, Color(0.90, 0.23, 0.23))   # red HP fill
	_style_bar(xp_bar, Color(1.00, 0.78, 0.25))    # gold XP fill
	if player_stats != null:
		update_hp(player_stats.current_hp, player_stats.max_hp)
		update_xp(player_stats.xp, player_stats.xp_to_next(), player_stats.level)

	# Connect to GameManager for stage updates
	var gm := get_node_or_null("/root/GameManager")
	if gm != null:
		if gm.has_signal("state_changed"):
			gm.state_changed.connect(_on_game_state_changed)
		update_stage(gm.current_stage_id)


func _on_game_state_changed(new_state: int) -> void:
	var gm := get_node_or_null("/root/GameManager")
	if gm != null and new_state == 2:  # COMBAT
		update_stage(gm.current_stage_id)


func _process(_delta: float) -> void:
	var controller := get_tree().get_first_node_in_group("player") as PlayerController
	var has_controller := controller != null and is_instance_valid(controller)

	# 혼 (dash) button — appears once the skill is picked; shows cooldown countdown while waiting.
	if dash_button != null and is_instance_valid(dash_button):
		if not has_controller or controller.dash_skill_level() < 1:
			dash_button.visible = false
		else:
			dash_button.visible = true
			if controller.dash_ready():
				dash_button.set_label("혼")
				dash_button.set_ready(true)
			else:
				dash_button.set_label("%.1f초" % controller.dash_cooldown_left())
				dash_button.set_ready(false)

	# 초필 (ultimate) button — revealed once unlocked (level 10+); shows cooldown countdown while recharging.
	if ultimate_button != null and is_instance_valid(ultimate_button):
		if not has_controller or controller.ultimate_tier() < 1:
			ultimate_button.visible = false
		else:
			ultimate_button.visible = true
			if controller.ultimate_ready():
				ultimate_button.set_label("초필")
				ultimate_button.set_ready(true)
			else:
				ultimate_button.set_label("%.1f초" % controller.ultimate_cooldown_left())
				ultimate_button.set_ready(false)


func _on_dash_button_pressed() -> void:
	var controller := get_tree().get_first_node_in_group("player") as PlayerController
	if controller != null and is_instance_valid(controller):
		controller.try_dash()


func _on_ultimate_button_pressed() -> void:
	var controller := get_tree().get_first_node_in_group("player") as PlayerController
	if controller != null and is_instance_valid(controller):
		controller.try_ultimate()


func _find_player_stats() -> Node:
	var tree := get_tree()
	if tree == null:
		return null

	for node in tree.get_root().get_children():
		if node is Node and node.has_signal("hp_changed"):
			return node

	# Fallback: search all nodes in the scene tree
	for node in tree.get_nodes_in_group("player_stats"):
		if node is Node and node.has_signal("hp_changed"):
			return node

	return null


func update_hp(current: int, max_hp_value: int) -> void:
	if hp_bar != null:
		hp_bar.max_value = max_hp_value
		hp_bar.value = current


func update_xp(current: int, needed: int, level: int) -> void:
	if xp_bar != null:
		xp_bar.max_value = max(1, needed)
		xp_bar.value = current
	if level_label != null:
		level_label.text = "Lv %d" % level


func update_stage(stage_id: int) -> void:
	if stage_label != null:
		stage_label.text = "Stage: %d" % stage_id


func _on_player_died() -> void:
	print("Player has died — HUD updating for death state.")
	if hp_bar != null:
		hp_bar.value = 0

func _style_bar(bar: ProgressBar, fill_color: Color) -> void:
	if bar == null or not is_instance_valid(bar):
		return
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.12, 0.10, 0.16, 0.85)   # dark translucent track
	bg.set_corner_radius_all(5)
	bar.add_theme_stylebox_override("background", bg)
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("fill", fill)
