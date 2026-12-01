class_name SkillSelect
extends CanvasLayer


## Level-up overlay: shows up to 3 random skill choices and applies the picked one.
## The tree is paused by the caller while this is visible; buttons still fire
## while paused (standard pause-menu pattern). All UI nodes are built in code
## so no scene file needs to be kept in sync with the layout.

signal skill_chosen(skill_id: String)

# Korean names + short descriptions — long text overflows the fixed button slots.
const SKILLS := [
	{"id": "extra_projectile", "name": "추가 투사체", "desc": "기본 공격에 투사체 +1발 (360° 분산)"},
	{"id": "attack_up", "name": "공격력 증가", "desc": "기본 공격력 +5"},
	{"id": "max_hp", "name": "최대 체력 증가", "desc": "최대 체력 +25 (현재 HP도 +25)"},
	{"id": "range_up", "name": "사거리 증가", "desc": "투사체 사거리 +80px"},
	{"id": "speed_up", "name": "이동속도 증가", "desc": "이동 속도 +25"},
	{"id": "orbit_projectile", "name": "화염방패", "desc": "주위를 맴도는 화염 오브 (레벨당 +1개)"},
	{"id": "ring_shot", "name": "원형 투사체", "desc": "전방을 향해 관통하는 고리 — 크기·공격력 증가"},
	{"id": "flurry", "name": "연속 베기", "desc": "5회 연속 검 휘두르기 · 3레벨마다 방향 추가"},
	{"id": "dash", "name": "순간 돌진", "desc": "쿨타임이 차면 별도 버튼으로 돌진"},
	{"id": "cooldown_reduction", "name": "쿨타임 감소", "desc": "모든 스킬 쿨타임 -6% (최대 -50%)"},
	{"id": "attack_speed", "name": "공격속도 증가", "desc": "기본 투사체 발사 주기 단축"},
]

var _buttons: Array[Button] = []
var _choices: Array = []


func _ready() -> void:
	# The tree is paused while this overlay is visible; keep every control in
	# this subtree processing so hover/focus/press actually reach the buttons.
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.75)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := VBoxContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_theme_constant_override("separation", 16)
	add_child(center)
	var title := Label.new()
	title.text = "LEVEL UP!"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	center.add_child(title)
	for i in range(3):
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(440, 72)
		btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD
		btn.add_theme_font_size_override("font_size", 18)
		var normal := StyleBoxFlat.new()
		normal.bg_color = Color(0.16, 0.2, 0.28)
		normal.set_corner_radius_all(8)
		normal.content_margin_left = 12
		normal.content_margin_right = 12
		normal.content_margin_top = 10
		normal.content_margin_bottom = 10
		var hover := normal.duplicate() as StyleBoxFlat
		hover.bg_color = Color(0.28, 0.36, 0.5)
		btn.add_theme_stylebox_override("normal", normal)
		btn.add_theme_stylebox_override("hover", hover)
		btn.add_theme_color_override("font_color", Color(0.95, 0.95, 0.98))
		btn.pressed.connect(_on_choice_pressed.bind(i))
		center.add_child(btn)
		_buttons.append(btn)


func open() -> void:
	var stats := _find_stats()
	# Exclude skills already at max level — the player can't pick what they have.
	var pool := []
	for skill in SKILLS:
		if stats == null or stats.get_skill_level(skill["id"]) < PlayerStats.MAX_SKILL_LEVEL:
			pool.append(skill)
	pool.shuffle()
	_choices = pool.slice(0, 3)
	for i in range(3):
		if i < _choices.size():
			var skill = _choices[i]
			_buttons[i].text = "%s\n%s" % [skill["name"], skill["desc"]]
			_buttons[i].visible = true
		else:
			_buttons[i].visible = false
	if _choices.is_empty():
		# Everything is maxed — close immediately so the tree unpauses and play continues.
		for btn in _buttons:
			if is_instance_valid(btn):
				btn.visible = false
		close()
		skill_chosen.emit("")
		return
	visible = true
	if is_instance_valid(_buttons[0]):
		_buttons[0].grab_focus()


func close() -> void:
	visible = false


func _on_choice_pressed(index: int) -> void:
	if index < 0 or index >= _choices.size():
		return
	var skill = _choices[index]
	close()
	_apply_skill(skill["id"])
	skill_chosen.emit(skill["id"])


func _find_stats() -> PlayerStats:
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	if player == null or not is_instance_valid(player):
		return null
	return player.player_stats as PlayerStats


func _apply_skill(skill_id: String) -> void:
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	if player == null or not is_instance_valid(player):
		return
	var auto_attack := player.auto_attack
	var stats := player.player_stats as PlayerStats
	# Record the level for every skill uniformly (capped at 9 by add_skill_level).
	if stats != null and not skill_id.is_empty():
		stats.add_skill_level(skill_id)
	match skill_id:
		"extra_projectile":
			if auto_attack != null:
				auto_attack.extra_shots += 1
		"attack_up":
			if stats != null:
				stats.attack += 5
			if auto_attack != null and stats != null:
				auto_attack.sync_damage(stats.attack)
		"max_hp":
			if stats != null:
				stats.max_hp += 25
				stats.heal(25)   # current HP grows by the same amount (capped at new max); emits hp_changed for HUD
		"range_up":
			if auto_attack != null:
				auto_attack.attack_range += 80.0
		"speed_up":
			player.move_speed += 25.0
		"orbit_projectile":
			if auto_attack != null:
				auto_attack.add_orbit()   # rebuilds the shield visual for the new count immediately
		"ring_shot", "flurry":
			if auto_attack != null and auto_attack.has_method("refresh_skill_timers"):
				auto_attack.refresh_skill_timers()   # new level takes effect right away, not after the old timer expires
		# dash / cooldown_reduction / attack_speed are passive — read dynamically at fire time; nothing to apply beyond the level record.
