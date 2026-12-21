class_name PlayerController
extends CharacterBody2D


## Player controller that reads input from VirtualJoystick and drives movement.
## Builds its own quarter-view body (shadow + flattened circle + highlight) when no child Body exists — flat boxes read as top-down, this reads as viewed from above at an angle.
## Also owns the dash skill (혼): a short instant burst in the facing direction with an aura of light wrapping the body — visible ONLY for the duration of the dash and off afterwards. The dash is triggered by a separate button when its cooldown is ready, not automatically.


@export var move_speed: float = 200.0

var current_direction: Vector2 = Vector2.ZERO
var facing := Vector2.RIGHT   # last non-zero input direction (skills fire forward from here)
var body_ref: Variant   # script-attached Body node — rebuilt when the horizontal movement direction flips
var body_facing := 1     # sticky facing the Body was built for (-1 left / +1 right)
var is_attacking: bool = false
var player_stats: Node  # reference to PlayerStats node
var auto_attack: AutoAttack  # reference to AutoAttack component

# --- Afterimage trail (dash ghosts) ---
const GHOST_SPAWN_INTERVAL := 0.035   # seconds between afterimages during the dash
const GHOST_MAX := 24                 # hard cap — oldest is dropped when exceeded
const GHOST_FADE_TIME := 0.45         # seconds to fully fade out once the move ends

# --- Dash state machine (혼) ---
const DASH_BASE_COOLDOWN := 8.0    # seconds between dash casts at level 1
const DASH_DURATION := 0.22        # burst duration in seconds — instant-feeling, not a sustained glide
var _dashing := false
var _dash_dir := Vector2.RIGHT
var _dash_distance := 640.0
var _dash_time_left := 0.0
var _dash_hits: Array = []         # enemies already hit this dash (one hit per enemy per cast)
var _dash_cooldown_left := 0.0
var _dash_queued := false   # a tap during cooldown — fires automatically when the skill is ready again
var _aura: Node2D = null
# Afterimage trail — translucent copies of the body left at each position during the dash.
# They persist while moving and fade away once the move ends, giving a fast-move streak feel.
var _dash_ghosts: Array[Node2D] = []   # typed so indexing infers Node2D (no Variant warnings)
var _ghost_timer := 0.0

# --- 초필살기 (ultimate skill) state ---------------------------------------------
# Unlocked automatically at level 10 and every 10 levels after; fired from the HUD's
# 초필 button (same pattern as 혼/dash). While an UltimateSkill effect plays it freezes
# the battlefield (spawner + enemies + this controller) until the sequence lands its
# area damage, then the game resumes. Cooldown scales with skill-cooldown reduction.
var character_id := "female_knight"   # mirrors GameManager.selected_character (set in _ready)
var _ultimate_cooldown_left := 0.0
const ULTIMATE_BASE_COOLDOWN := 12.0


func _ready() -> void:
	add_to_group("player")

	# Collision setup: player lives on layer 1 and detects only obstacles
	# (layer 4) — trees/rocks block movement. Enemies must NOT physically
	# block the player (a chasing enemy pushes it and boxes it in), so they
	# stay out of the mask; contact damage is distance-based on the enemy
	# side (see EnemyAI._check_contact_damage), not collision-driven.
	collision_layer = 1
	collision_mask = MapConfig.OBSTACLE_MASK

	# Capture the selected character once so the 초필 button + ultimate sequence know
	# which character's 오의 to fire (GameManager is the source of truth).
	var gm := get_node_or_null("/root/GameManager")
	if gm != null and "selected_character" in gm:
		character_id = str(gm.get("selected_character"))

	# Build the quarter-view body from the selected character (white/black armor,
	# held sword) if no child Body exists — flat boxes read as top-down.
	var built_body: Variant = null
	if find_child("Body") == null:
		var char_id := character_id   # captured from GameManager at the top of _ready
		var body_script := load("res://scripts/player/character_body.gd") as Script
		if body_script == null:
			push_error("[PlayerController] failed to load character_body.gd — no Body built")
		else:
			var data = load("res://data/characters/%s.tres" % char_id) as CharacterData
			if data == null:
				push_error("[PlayerController] character '%s' missing — falling back to female knight" % char_id)
				data = load("res://data/characters/female_knight.tres") as CharacterData
			var body: Variant  # explicit Variant — dynamic dispatch to the attached CharacterBody script
			body = Node2D.new()
			body.set_script(body_script)
			body.name = "Body"
			body.setup(data)
			add_child(body)
			built_body = body

	# Capture the reference directly. Re-searching via find_child() immediately after
	# add_child() during _ready() can return null — a child added while its parent is
	# still entering the tree gets deferred readiness, so it isn't in the children list yet.
	body_ref = built_body if built_body != null else find_child("Body")  # Variant — dynamic dispatch to the CharacterBody script
	# Sticky facing starts at right; rebuild() switches it when movement flips.
	body_facing = 1

	# Add collision shape for Area2D projectile detection
	var collision := CollisionShape2D.new()
	var shape := CircleShape2D.new()
	shape.radius = 18.0
	collision.shape = shape
	add_child(collision)

	# Create a default PlayerStats node if none is assigned
	if player_stats == null:
		player_stats = $PlayerStats if has_node("PlayerStats") else null

	# Create default AutoAttack if none is assigned
	if auto_attack == null:
		auto_attack = $AutoAttack if has_node("AutoAttack") else null


## Movement runs in _physics_process (NOT _process): move_and_slide() must be
## called on the physics tick. In _process the step size is tied to the RENDER
## frame rate, so on a device whose FPS drops under combat load the player
## crawls/freezes and then speeds back up — the on-device "controls stop
## working, stutters, then moves again" bug.
func _physics_process(delta: float) -> void:
	if UltimateSkill.active:
		# 초필살기 이펙트 도중 — 정지 (frozen while the ultimate effect plays).
		velocity = Vector2.ZERO
	elif _dashing:
		_update_dash(delta)
	else:
		velocity = current_direction * move_speed
		move_and_slide()
	# Keep the player inside the map — no walking off into the void.
	var margin := 18.0  # player collision radius
	global_position = global_position.clamp(Vector2(margin, margin), MapConfig.MAP_SIZE - Vector2(margin, margin))
	# Directional appearance: the Body is drawn separately for left-moving vs right-moving
	# travel (head features shift toward the movement side, weapon rides on the leading edge).
	# Rebuild only when the horizontal direction flips — not every frame. Threshold avoids flapping
	# on near-vertical movement; sticky facing is kept otherwise.
	if body_ref != null and is_instance_valid(body_ref):
		var speed := velocity.length()
		if speed > 1.0:
			var nx := velocity.x / speed
			if absf(nx) > 0.35 and int(sign(nx)) != body_facing:
				body_facing = int(sign(nx))
				body_ref.rebuild(body_facing)
		if body_ref != null and is_instance_valid(body_ref) and body_ref.has_method("play_animation"):
			body_ref.play_animation("walk" if velocity.length() > 1.0 else "idle")
	if _dash_cooldown_left > 0.0:
		_dash_cooldown_left -= delta
		if _dash_cooldown_left <= 0.0 and _dash_queued:
			# Cooldown expired — fire the dash that was tapped while waiting.
			_dash_queued = false
			try_dash()
	_update_dash_ghosts(delta)
	if _ultimate_cooldown_left > 0.0:
		_ultimate_cooldown_left -= delta


func set_input_direction(direction: Vector2) -> void:
	if direction.length() > 0.001:
		current_direction = direction.normalized()
		facing = current_direction
	else:
		current_direction = Vector2.ZERO


# --- Dash (혼) -----------------------------------------------------------------

func dash_ready() -> bool:
	if _dashing or _dash_cooldown_left > 0.0:
		return false
	var stats := player_stats as PlayerStats
	return stats != null and stats.get_skill_level("dash") > 0


func dash_cooldown_left() -> float:
	return maxf(0.0, _dash_cooldown_left)


func dash_skill_level() -> int:
	var stats := player_stats as PlayerStats
	return stats.get_skill_level("dash") if stats != null else 0


## --- 초필살기 (ultimate skill) ---------------------------------------------------

## True when the 오의 is unlocked (level 10+) and off cooldown.
func ultimate_ready() -> bool:
	var stats := player_stats as PlayerStats
	if stats == null or not is_inside_tree():
		return false
	return stats.ultimate_tier() >= 1 and _ultimate_cooldown_left <= 0.0 and not UltimateSkill.active


## Seconds left on the ultimate cooldown (0.0 = ready).
func ultimate_cooldown_left() -> float:
	return _ultimate_cooldown_left


## Current unlock tier (0 below level 10, grows +1 every 10 levels).
func ultimate_tier() -> int:
	var stats := player_stats as PlayerStats
	return stats.ultimate_tier() if stats != null else 0


## Fire the character's 초필살기. Returns false when locked / on cooldown / already playing.
func try_ultimate() -> bool:
	if not ultimate_ready():
		return false
	var stats := player_stats as PlayerStats
	var ult := UltimateSkill.new()
	ult.setup(character_id, global_position, stats.ultimate_radius(), stats.ultimate_damage(), self)
	add_child(ult)
	var mult := stats.skill_cooldown_multiplier()
	_ultimate_cooldown_left = ULTIMATE_BASE_COOLDOWN * mult
	return true


## Called by the HUD button when the cooldown is ready. Returns true if the dash started.
func try_dash() -> bool:
	var stats := player_stats as PlayerStats
	if not is_inside_tree() or _dashing:
		# Queue the tap so it fires once the current dash ends — rapid presses register.
		if _dashing and stats != null and stats.get_skill_level("dash") >= 1:
			_dash_queued = true
		return false
	if stats == null:
		return false
	var level := stats.get_skill_level("dash")
	if level < 1:
		return false
	if _dash_cooldown_left > 0.0:
		# Queue one dash so rapid taps still fire as soon as the skill is ready again —
		# each press registers instead of being silently swallowed by the cooldown guard.
		_dash_queued = true
		return false
	var dir := current_direction if current_direction.length() > 0.001 else facing
	if dir.length() < 0.001:
		dir = Vector2.RIGHT
	_dash_dir = dir.normalized()
	# Distance grows every level-3 step: quarter of the screen at L1, +50px per tier (halved).
	var vp := get_viewport().get_visible_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		vp = Vector2(1280, 720)
	# Distance AND speed are both half of the previous values (duration unchanged => speed halves too).
	_dash_distance = maxf(vp.x, vp.y) * 0.25 + floori(float(level) / 3.0) * 50.0
	_dash_time_left = DASH_DURATION
	_dash_hits.clear()
	_dash_queued = false   # a new dash starts now — clear any pending queue
	_dashing = true
	# The aura turns ON only for the duration of the dash — it is off afterwards.
	_show_aura(level)
	return true


func _update_dash(delta: float) -> void:
	var stats := player_stats as PlayerStats
	if stats == null or not is_instance_valid(self):
		_end_dash()
		return
	var level := stats.get_skill_level("dash")
	var speed := _dash_distance / DASH_DURATION
	velocity = _dash_dir * speed
	move_and_slide()
	# Afterimage trail — leave a translucent copy at each position while moving.
	_ghost_timer -= delta
	if _ghost_timer <= 0.0:
		_spawn_dash_ghost()
		_ghost_timer = GHOST_SPAWN_INTERVAL
	# Aura pulses gently while the dash is active.
	if _aura != null and is_instance_valid(_aura):
		var t := Time.get_ticks_msec() / 1000.0
		var base := _aura_radius(level) / 34.0
		var s := base * (1.0 + 0.08 * sin(t * 10.0))
		_aura.scale = Vector2(s, s)
	# Contact damage: enemies the dash passes through take one hit per cast.
	var aura_r := _aura_radius(level) + 18.0   # body radius on top of the light ring
	var enemies := get_tree().get_nodes_in_group("enemies")
	for enemy in enemies:
		if not is_instance_valid(enemy) or not (enemy is Node2D):
			continue
		var e := enemy as Node2D
		if e in _dash_hits:
			continue
		if e.global_position.distance_to(global_position) <= aura_r:
			if e.has_method("take_damage"):
				e.take_damage(stats.skill_damage(2.0, 12, level))
			_dash_hits.append(e)
	_dash_time_left -= delta
	if _dash_time_left <= 0.0:
		_end_dash()


func _end_dash() -> void:
	_dashing = false
	velocity = Vector2.ZERO
	# Aura OFF — it only exists while the dash is active.
	if _aura != null and is_instance_valid(_aura):
		_aura.visible = false
	var stats := player_stats as PlayerStats
	var mult := stats.skill_cooldown_multiplier() if stats != null else 1.0
	_dash_cooldown_left = DASH_BASE_COOLDOWN * mult


# --- Afterimage trail -----------------------------------------------------------

func _spawn_dash_ghost() -> void:
	if body_ref == null or not is_instance_valid(body_ref):
		return
	var ghost := body_ref.duplicate() as Node2D
	if ghost == null:
		return
	ghost.name = "DashGhost"
	# Static translucent copy — no re-build on insert (children are copied), so _ready early-returns.
	ghost.modulate = Color(1.0, 1.0, 1.0, 0.32)
	var parent := get_parent()
	if parent == null:
		return
	parent.add_child(ghost)
	ghost.global_position = global_position
	if _dash_ghosts.size() >= GHOST_MAX:
		var oldest: Node2D = _dash_ghosts.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()
	_dash_ghosts.append(ghost)

func _update_dash_ghosts(delta: float) -> void:
	if _dashing or _dash_ghosts.is_empty():
		return   # ghosts persist while moving; they vanish only once the move ends
	var i := 0
	while i < _dash_ghosts.size():
		var g := _dash_ghosts[i]
		if not is_instance_valid(g):
			_dash_ghosts.remove_at(i)
			continue
		var a := g.modulate.a - delta / GHOST_FADE_TIME
		if a <= 0.02:
			g.queue_free()
			_dash_ghosts.remove_at(i)
		else:
			g.modulate = Color(1.0, 1.0, 1.0, a)
			i += 1


# --- Aura visual (light wrapping the body — only during the dash) --------------

func _aura_radius(level: int) -> float:
	# Base radius grows every level-3 step, like the other scaling skills.
	return 34.0 + floori(float(level) / 3.0) * 12.0


func _show_aura(level: int) -> void:
	if _aura == null or not is_instance_valid(_aura):
		_build_aura()
	if _aura != null and is_instance_valid(_aura):
		_aura.visible = true
		var base := _aura_radius(level) / 34.0
		_aura.scale = Vector2(base, base)


func _build_aura() -> void:
	if _aura != null and is_instance_valid(_aura):
		return
	var aura := Node2D.new()
	aura.name = "DashAura"
	# Soft glow — light wrapping the body, not a solid shield.
	var glow := Polygon2D.new()
	glow.polygon = _ellipse_polygon(34.0 * 1.45, 34.0 * 1.35)
	glow.color = Color(1.0, 0.92, 0.55, 0.16)
	aura.add_child(glow)
	var outer := Polygon2D.new()
	outer.polygon = _donut_polygon(34.0, 23.5, 26)
	outer.color = Color(1.0, 0.92, 0.55, 0.42)
	aura.add_child(outer)
	var core := Polygon2D.new()
	core.polygon = _donut_polygon(19.7, 13.6, 26)
	core.color = Color(1.0, 0.98, 0.82, 0.9)
	aura.add_child(core)
	add_child(aura)
	aura.visible = false
	_aura = aura


func _ellipse_polygon(rx: float, ry: float, segments: int = 24) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(segments):
		var a := TAU * float(i) / float(segments)
		pts.append(Vector2(cos(a) * rx, sin(a) * ry))
	return pts


func _donut_polygon(r_out: float, r_in: float, segments: int = 24) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(segments + 1):
		var a := TAU * float(i) / float(segments)
		pts.append(Vector2(cos(a) * r_out, sin(a) * r_out))
	for i in range(segments, -1, -1):
		var a := TAU * float(i) / float(segments)
		pts.append(Vector2(cos(a) * r_in, sin(a) * r_in))
	return pts


func start_auto_attack() -> void:
	is_attacking = true
	if auto_attack != null:
		auto_attack.start_attack()


func stop_auto_attack() -> void:
	is_attacking = false
	if auto_attack != null:
		auto_attack.stop_attack()


func _on_player_stats_died() -> void:
	stop_auto_attack()
	print("Player has died.")

