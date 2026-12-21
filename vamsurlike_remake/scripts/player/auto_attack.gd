class_name AutoAttack
extends Node


## Automatic attack system that fires projectiles at the nearest enemy.
## Uses PoolManager for projectile pooling and object lifecycle management.
## `extra_shots` adds additional shots spread evenly across a full circle
## (360°) starting from the aim direction — each pick of the "Extra Projectile"
## skill increases it by one. Orbiting flame shields are managed here as well: each
## pick of the "Flame Shield" skill adds one shield that circles the player.
## All shields share activation time and lifetime so they appear/vanish together.
## Also manages two passive skills with their own independent cooldown timers
## (not tied to the basic attack cadence): the ring shot (비) — a piercing ring
## that flies forward until the screen edge — and the flurry (연) — a burst of
## consecutive sword swings in front of the player. Both read their level from
## PlayerStats at fire time, so they scale with base attack AND skill level.

@export var attack_interval: float = 1.0
@export var attack_range: float = 300.0
@export var attack_damage: int = 10
@export var extra_shots: int = 0   # additional shots beyond the base one (360° spread)

var timer: Timer
var nearest_enemy: Node2D
var is_attacking: bool = false

var orbit_count: int = 0
var _orbiters: Array[Node] = []

# Passive skill timers (independent of the basic attack cadence).
const RING_BASE_COOLDOWN := 2.5   # seconds between ring shots at level 1
const FLURRY_BASE_COOLDOWN := 3.5 # seconds between flurry bursts at level 1
var _ring_timer: Timer = null
var _flurry_timer: Timer = null
# Flurry burst state (swings fired over ~0.45s).
var _flurry_active := false
var _flurry_swings_left := 0
var _flurry_tick := 0.0
var _flurry_swing_index := 0   # which of the 5 swings this is (for alternating trail side)


func _ready() -> void:
	timer = Timer.new()
	timer.wait_time = attack_interval
	timer.one_shot = true
	timer.autostart = false
	add_child(timer)
	timer.timeout.connect(_on_attack_timer_timeout)

	# Ring shot (비) and flurry (연) each run their own cooldown timer, independent
	# of the basic attack cadence — they are skills, not part of the base attack.
	_ring_timer = Timer.new()
	_ring_timer.one_shot = true
	_ring_timer.autostart = false
	_ring_timer.timeout.connect(_on_ring_timer_timeout)
	add_child(_ring_timer)
	_flurry_timer = Timer.new()
	_flurry_timer.one_shot = true
	_flurry_timer.autostart = false
	_flurry_timer.timeout.connect(_on_flurry_timer_timeout)
	add_child(_flurry_timer)


func start_attack() -> void:
	is_attacking = true
	timer.wait_time = _effective_interval()
	timer.start()
	_ring_timer.wait_time = RING_BASE_COOLDOWN * _skill_cooldown_multiplier()
	_ring_timer.start()
	_flurry_timer.wait_time = FLURRY_BASE_COOLDOWN * _skill_cooldown_multiplier()
	_flurry_timer.start()


func stop_attack() -> void:
	is_attacking = false
	timer.stop()
	if _ring_timer != null:
		_ring_timer.stop()
	if _flurry_timer != null:
		_flurry_timer.stop()


func _process(delta: float) -> void:
	if not is_inside_tree():
		return
	if is_attacking:
		find_nearest_enemy()
	# Flurry burst runs on its own cadence (one swing every ~0.09s), independent of timers.
	if _flurry_active:
		_flurry_tick -= delta
		if _flurry_tick <= 0.0:
			_do_flurry_swing()
			_flurry_tick = 0.09


# --- Skill helpers -----------------------------------------------------------

func _player() -> Node:
	return get_parent()


func _stats() -> PlayerStats:
	var p := _player()
	if p == null or not is_instance_valid(p):
		return null
	return p.get_node_or_null("PlayerStats") as PlayerStats


func _skill_cooldown_multiplier() -> float:
	var stats := _stats()
	if stats == null:
		return 1.0
	return stats.skill_cooldown_multiplier()


func _effective_interval() -> float:
	var stats := _stats()
	if stats == null:
		return attack_interval
	return attack_interval * stats.attack_interval_multiplier()


## The direction the player is facing — current move input, else last stored
## facing (kept by PlayerController), else right. Skills fire forward from here;
## they are NOT aimed at any enemy.
func _facing_direction() -> Vector2:
	var p := _player()
	if p != null and is_instance_valid(p):
		if "current_direction" in p:
			var dir = p.current_direction as Vector2
			if dir.length() > 0.001:
				return dir.normalized()
		if "facing" in p:
			var f = p.facing as Vector2
			if f.length() > 0.001:
				return f.normalized()
	return Vector2.RIGHT


func find_nearest_enemy() -> Node2D:
	var parent := get_parent()
	if parent == null:
		return null

	var parent_pos: Vector2 = Vector2.ZERO
	if parent is Node2D:
		parent_pos = (parent as Node2D).global_position
	var closest: Node2D = null
	var closest_dist_sq: float = attack_range * attack_range

	for child in parent.get_tree().get_nodes_in_group("enemies"):
		if child is Node2D:
			var dist_sq: float = (child as Node2D).global_position.distance_squared_to(parent_pos)
			if dist_sq < closest_dist_sq:
				closest_dist_sq = dist_sq
				closest = child

	nearest_enemy = closest
	return nearest_enemy


func fire_projectile(target_position: Vector2) -> void:
	if nearest_enemy == null:
		return
	var sm := get_node_or_null("/root/SoundManager")
	if sm != null:
		sm.play_shoot()

	var parent := get_parent() as Node2D
	if parent == null or not is_inside_tree():
		return

	var aim: float = (target_position - parent.global_position).angle()
	var total: int = 1 + extra_shots
	for i in range(total):
		var angle: float = aim + TAU * float(i) / float(total)
		_spawn_shot(Vector2(cos(angle), sin(angle)))


func _character_basic_color() -> Color:
	# The selected character's basic color (armor) — drives the shockwave tint.
	var parent := get_parent()
	if parent != null and is_instance_valid(parent):
		var body = parent.get_node_or_null("Body")
		if body != null and "character" in body and body.character != null:
			return body.character.armor_color
	return Color(0.85, 0.72, 1.00, 1)


func _spawn_shot(direction: Vector2) -> void:
	var parent := get_parent() as Node2D
	if parent == null or not is_inside_tree():
		return

	var basic_color := _character_basic_color()
	# Try to use PoolManager for projectile pooling
	var pool_manager := get_tree().get_first_node_in_group("pool_manager")
	if pool_manager != null and pool_manager.has_method("acquire"):
		var projectile: Projectile = pool_manager.acquire("projectile") as Projectile
		if projectile != null:
			# Pooled projectiles are reused — reset stale state from a
			# previous owner (an "enemy" shot would hit the player).
			projectile.source_type = "player"
			projectile.apply_source_style()
			if projectile.has_method("set_color"):
				projectile.set_color(basic_color)
			projectile.global_position = parent.global_position
			if projectile.has_method("set_velocity"):
				projectile.set_velocity(direction * 400.0)
			# Despawn once the shot has travelled past attack range — a shot fired
			# at an in-range enemy shouldn't fly on toward empty space. set_velocity
			# resets max_range, so assign it after launching.
			if "max_range" in projectile:
				projectile.max_range = attack_range
			if projectile.has_method("set_damage"):
				projectile.set_damage(attack_damage)
	else:
		# Fallback: instantiate a simple projectile if PoolManager is unavailable
		var projectile_scene := preload("res://scenes/game/projectile.tscn") as PackedScene
		if projectile_scene != null:
			var projectile: Projectile = projectile_scene.instantiate() as Projectile
			projectile.source_type = "player"
			projectile.apply_source_style()
			if projectile.has_method("set_color"):
				projectile.set_color(basic_color)
			projectile.global_position = parent.global_position
			if projectile.has_method("set_direction"):
				projectile.set_direction(direction)
			# Despawn once the shot has travelled past attack range (see pooled path).
			if "max_range" in projectile:
				projectile.max_range = attack_range
			if projectile.has_method("set_damage"):
				projectile.set_damage(attack_damage)
			get_tree().root.add_child(projectile)


func add_orbit() -> void:
	orbit_count += 1
	var index := _orbiters.size()
	_spawn_orbiter(index)
	# Re-phase every shield so they stay evenly spread across the circle, and
	# restart all of them together — shields appear and vanish at the same time.
	for i in range(_orbiters.size()):
		var o = _orbiters[i]
		if is_instance_valid(o) and o.has_method("set_phase"):
			o.set_phase(TAU * float(i) / float(max(1, _orbiters.size())))
		if is_instance_valid(o) and o.has_method("sync_activation"):
			o.sync_activation()
	refresh_flame_shields()


func sync_damage(amount: int) -> void:
	attack_damage = amount
	refresh_flame_shields()


## Recompute every active flame shield's damage and rotation speed from the CURRENT
## base attack + skill level. Called whenever attack changes or a pick is applied,
## so skills grow with the player (not just at creation time). Damage = ratio of
## current base attack + flat per-level bonus; rotation speeds up every 3 levels.
func refresh_flame_shields() -> void:
	var stats := _stats()
	if stats == null or not is_inside_tree():
		return
	var level := stats.get_skill_level("orbit_projectile")
	var dmg := stats.skill_damage(1.0, 4, level) if level > 0 else attack_damage
	var speed := 2.8 + floori(float(level) / 3.0) * 0.5
	for o in _orbiters:
		if not is_instance_valid(o):
			continue
		if "damage" in o:
			o.damage = dmg
		if "angular_speed" in o:
			o.angular_speed = speed


func _spawn_orbiter(index: int) -> void:
	var parent := get_parent() as Node2D
	if parent == null or not is_inside_tree():
		return
	var script := load("res://scripts/player/orbit_projectile.gd") as Script
	if script == null:
		return
	var stats := _stats()
	var level := stats.get_skill_level("orbit_projectile") if stats != null else 1
	var orbiter := Area2D.new()
	orbiter.set_script(script)
	orbiter.damage = stats.skill_damage(1.0, 4, level) if stats != null and level > 0 else attack_damage
	if "angular_speed" in orbiter:
		orbiter.angular_speed = 2.8 + floori(float(level) / 3.0) * 0.5
	orbiter.phase = TAU * float(index) / float(max(1, orbit_count))
	parent.add_child(orbiter)
	_orbiters.append(orbiter)


func _on_attack_timer_timeout() -> void:
	if not is_attacking:
		return
	if nearest_enemy != null:
		fire_projectile(nearest_enemy.global_position)
		var p := _player()
		if p != null and "body_ref" in p and p.body_ref != null and is_instance_valid(p.body_ref) and p.body_ref.has_method("play_animation"):
			p.body_ref.play_animation("attack", true)
	# ALWAYS restart with the CURRENT effective interval (the attack-speed skill
	# shortens it over time, so recompute every cycle rather than caching once).
	timer.wait_time = _effective_interval()
	timer.start()


func refresh_skill_timers() -> void:
	if not is_inside_tree():
		return
	if _ring_timer != null and is_attacking:
		_ring_timer.wait_time = RING_BASE_COOLDOWN * _skill_cooldown_multiplier()
		_ring_timer.start()
	if _flurry_timer != null and is_attacking:
		_flurry_timer.wait_time = FLURRY_BASE_COOLDOWN * _skill_cooldown_multiplier()
		_flurry_timer.start()


func _on_ring_timer_timeout() -> void:
	if not is_attacking or not is_inside_tree():
		return
	var stats := _stats()
	if stats != null and stats.get_skill_level("ring_shot") > 0:
		_fire_ring_shot(stats)
	_ring_timer.wait_time = RING_BASE_COOLDOWN * _skill_cooldown_multiplier()
	_ring_timer.start()


func _on_flurry_timer_timeout() -> void:
	if not is_attacking or not is_inside_tree():
		return
	var stats := _stats()
	if stats != null and stats.get_skill_level("flurry") > 0:
		_start_flurry_burst(stats)
	_flurry_timer.wait_time = FLURRY_BASE_COOLDOWN * _skill_cooldown_multiplier()
	_flurry_timer.start()


## 비 — ring shot: a piercing ring fired forward from the player, flying until
## the edge of the visible screen. Size and damage both grow with level; the
## damage ratio scales off the CURRENT base attack (so Attack Up grows it too).
func _fire_ring_shot(stats: PlayerStats) -> void:
	var parent := get_parent() as Node2D
	if parent == null or not is_instance_valid(parent):
		return
	var level := stats.get_skill_level("ring_shot")
	if level < 1:
		return
	var script := load("res://scripts/player/ring_projectile.gd") as Script
	if script == null:
		return
	var ring := Area2D.new()
	ring.set_script(script)
	ring.damage = stats.skill_damage(1.2, 6, level)
	ring.radius = 12.0 + 6.0 * float(level)   # size grows faster with level
	ring.source_color = _character_basic_color()
	ring.global_position = parent.global_position
	get_tree().root.add_child(ring)
	if ring.has_method("launch"):
		ring.launch(_facing_direction())


## 연 — flurry: a burst of consecutive sword swings (5 per cast) in front of the
## player, each dealing damage to enemies within range and arc. Directions grow
## every 3 levels: L<=2 front only -> L=3..5 front+back -> L>=6 three directions at 120°.
## Range is fixed (95px); per-direction half-angle grows from ~15° (L1) to ~35°
## (total ~70°, max level). The 5 swings alternate trail side left/right.
func _start_flurry_burst(stats: PlayerStats) -> void:
	_flurry_active = true
	_flurry_swings_left = 5
	_flurry_swing_index = 0
	_flurry_tick = 0.0   # first swing fires immediately


func _do_flurry_swing() -> void:
	if not is_attacking or not is_inside_tree():
		_flurry_active = false
		return
	var parent := get_parent() as Node2D
	var stats := _stats()
	if parent == null or not is_instance_valid(parent) or stats == null:
		_flurry_active = false
		return
	var level := stats.get_skill_level("flurry")
	if level < 1:
		_flurry_active = false
		return
	var facing := _facing_direction()
	var base_angle := facing.angle()
	var dirs: Array[float] = []
	if level >= 6:
		dirs = [base_angle - TAU / 3.0, base_angle, base_angle + TAU / 3.0]
	elif level >= 3:
		dirs = [base_angle, base_angle + PI]
	else:
		dirs = [base_angle]
	var swing_damage := stats.skill_damage(0.7, 4, level)
	var range := 95.0   # reduced from 130 — tighter per-direction coverage
	# Half-angle grows with level: ~15° at L1 up to ~35° (total ~70°) at max level.
	var arc := lerpf(deg_to_rad(15.0), deg_to_rad(35.0), float(level - 1) / float(PlayerStats.MAX_SKILL_LEVEL - 1))
	# Alternating trail side across the 5 swings (left/right/left...).
	var side := 1.0 if _flurry_swing_index % 2 == 0 else -1.0
	_flurry_swing_index += 1
	var enemies := get_tree().get_nodes_in_group("enemies")
	for enemy in enemies:
		if not is_instance_valid(enemy) or not enemy is Node2D:
			continue
		var to := (enemy as Node2D).global_position - parent.global_position
		if to.length() > range + 24.0:
			continue
		var ang := to.angle()
		for d in dirs:
			if abs(wrapf(ang - d, -PI, PI)) <= arc:
				if (enemy as Node2D).has_method("take_damage"):
					(enemy as Node2D).take_damage(swing_damage)
				break
	for d in dirs:
		_spawn_slash_visual(d, side, range)
	_flurry_swings_left -= 1
	if _flurry_swings_left <= 0:
		_flurry_active = false


## Thin blade-trail sliver at the player position, rotated to `angle` and offset by
## `side * 0.30 rad` so consecutive swings alternate left/right across the burst. Fades by
## simply being freed after a short lifetime — reads as one quick thin slash.
func _spawn_slash_visual(angle: float, side: float, range: float) -> void:
	var parent := get_parent() as Node2D
	if parent == null or not is_instance_valid(parent):
		return
	var visual := Node2D.new()
	visual.global_position = parent.global_position
	visual.rotation = angle + side * 0.30
	var trail := Polygon2D.new()
	trail.polygon = _blade_trail_polygon(range * 0.68, -0.55, 0.55, 9.0)
	trail.color = Color(1.0, 0.95, 0.75, 0.85)
	visual.add_child(trail)
	var glow := Polygon2D.new()
	glow.polygon = _blade_trail_polygon(range * 0.68, -0.55, 0.55, 16.0)
	glow.color = Color(1.0, 0.95, 0.75, 0.22)
	visual.add_child(glow)
	get_tree().root.add_child(visual)
	var t := Timer.new()
	t.wait_time = 0.20
	t.one_shot = true
	t.autostart = false
	visual.add_child(t)
	t.timeout.connect(func() -> void: if is_instance_valid(visual): visual.queue_free())
	t.start()


## Thin curved sliver along an arc — tapered at both tips (pointed ends), like a blade trail.
func _blade_trail_polygon(r_center: float, a0: float, a1: float, width: float, segments: int = 24) -> PackedVector2Array:
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in range(segments + 1):
		var t := float(i) / float(segments)
		var a := lerpf(a0, a1, t)
		var half_w := (width * sin(PI * t)) * 0.5   # taper to zero at both tips
		var nx := cos(a)
		var ny := sin(a)
		var cx := nx * r_center
		var cy := ny * r_center
		left.append(Vector2(cx + nx * half_w, cy + ny * half_w))
		right.append(Vector2(cx - nx * half_w, cy - ny * half_w))
	var pts := PackedVector2Array()
	pts.append_array(left)
	for i in range(right.size() - 1, -1, -1):
		pts.append(right[i])
	return pts
