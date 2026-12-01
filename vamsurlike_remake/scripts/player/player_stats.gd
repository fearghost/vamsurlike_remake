class_name PlayerStats
extends Node


## Player statistics, health management, and the XP/level system.
## All damage/healing flows through this node; the HUD subscribes to its signals.

const MAX_SKILL_LEVEL := 9   # every skill is capped at level 9 (fixed)

@export var current_hp: int = 100
@export var max_hp: int = 100
@export var attack: int = 10
@export var defense: int = 5
@export var level: int = 1
var xp: int = 0

# Per-skill pick counts, keyed by skill id (see SkillSelect.SKILLS). Read at fire
# time so skills scale with the CURRENT attack value — when base attack rises
# (e.g. via Attack Up) every skill's damage grows too, on top of its own level bonus.
var skill_levels := {}

signal hp_changed(current: int, max_hp: int)
signal died
signal leveled_up(new_level: int)
signal xp_changed(current: int, needed: int, level: int)


func _ready() -> void:
	add_to_group("player_stats")

	# Clamp initial values
	current_hp = clampi(current_hp, 0, max_hp)
	hp_changed.emit(current_hp, max_hp)
	xp_changed.emit(xp, xp_to_next(), level)


func take_damage(amount: int) -> void:
	if current_hp <= 0:
		return

	var actual_damage: int = max(1, amount - defense)
	current_hp = maxi(0, current_hp - actual_damage)
	hp_changed.emit(current_hp, max_hp)

	if current_hp <= 0:
		_on_died()


func heal(amount: int) -> void:
	if current_hp >= max_hp:
		return

	current_hp = mini(max_hp, current_hp + amount)
	hp_changed.emit(current_hp, max_hp)


func xp_to_next() -> int:
	# XP required to go from `level` to `level + 1`. Scales with level so each
	# stage grants a few levels instead of one big jump.
	return 25 + (level - 1) * 25


func gain_xp(amount: int) -> void:
	if amount <= 0 or level < 1:
		return

	xp += amount
	while xp >= xp_to_next():
		xp -= xp_to_next()
		level += 1
		# Level-up fully restores current HP to max.
		heal(max_hp)
		leveled_up.emit(level)
	xp_changed.emit(xp, xp_to_next(), level)


func _on_died() -> void:
	died.emit()


# --- Skill levels -----------------------------------------------------------

func get_skill_level(skill_id: String) -> int:
	return int(skill_levels.get(skill_id, 0))


## Increments a skill's level (capped at MAX_SKILL_LEVEL) and returns the new level.
func add_skill_level(skill_id: String) -> int:
	var current := get_skill_level(skill_id)
	if current >= MAX_SKILL_LEVEL:
		return current
	current += 1
	skill_levels[skill_id] = current
	return current


## Skill damage formula (shared by every skill): a fixed ratio of the CURRENT
## base attack plus a flat bonus that grows with the skill's own level. The
## ratio auto-scales when base attack rises; the per-level bonus is additive,
## not multiplicative — so skills don't explode out of proportion.
func skill_damage(ratio: float, flat: int, skill_level: int) -> int:
	if skill_level < 1:
		return 0
	return roundi(attack * ratio + flat * skill_level)


## Cooldown-reduction skill (쿨타임 감소): each level cuts every skill cast
## cooldown by 6%, capped at -50%. Applied to ring shot / flurry timers and the dash cooldown.
func skill_cooldown_multiplier() -> float:
	var reduction: float = min(0.5, 0.06 * get_skill_level("cooldown_reduction"))
	return 1.0 - reduction


## Attack-speed skill (공격속도 증가): each level shortens the base attack interval by ~7% (multiplicative, capped naturally by MAX_SKILL_LEVEL).
func attack_interval_multiplier() -> float:
	return pow(0.93, get_skill_level("attack_speed"))
