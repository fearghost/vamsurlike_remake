class_name Spawner
extends Node2D

signal all_waves_cleared

# Continuous spawning — the interval shrinks over time so more enemies appear as the stage progresses.
const BASE_INTERVAL := 3.0     # seconds between enemy spawns at stage start
const MIN_INTERVAL := 0.7      # fastest possible interval (floor)
const RAMP_EVERY := 15.0       # every N seconds of elapsed time, the interval shrinks one step
const RAMP_FACTOR := 0.88      # multiply by this each ramp step
const BOSS_LEVEL := 49         # boss appears when the player reaches this level

# Level thresholds for stronger enemy types (player-level gate).
const CHARGE_MIN_LEVEL := 5    # charger — fast rush attacker
const KNIGHT_MIN_LEVEL := 10   # shieldbearer — slow, high defense, heavy hits
const MAGE_MIN_LEVEL := 20     # hexweaver — ranged magic damage

# Encirclement surge — every time the player reaches a multiple of SURGE_INTERVAL levels
# (10/20/30/40) a large wave spawns all at once from off-screen in a ring around the
# viewport and closes in on the player. The last surge is at level 40, right before the
# boss at BOSS_LEVEL. Surge-only rules: no chargers, very few projectile enemies
# (ranged/mage), and knights only in the final tier-4 (level 40) wave. Normal continuous
# spawning above is untouched by any of this.
const SURGE_INTERVAL := 10       # surges fire at levels 10, 20, 30, 40
const SURGE_LAST_LEVEL := 40     # no surges beyond this level
const SURGE_EDGE_MARGIN := 90.0  # px beyond the visible rect where surge enemies appear
const SURGE_MAP_INSET := 24.0    # keep spawns inside map bounds so enemy physics never clamps them back on-screen

var is_waving_active: bool = false
var _elapsed: float = 0.0
var _boss_spawned: bool = false
var spawn_timer: Timer
var _next_surge_level: int = 0   # 0 = not initialized yet; set lazily from the current player level
var _spawn_count: int = 0        # total enemies instantiated by this spawner (normal + surge + boss)


func _ready() -> void:
	spawn_timer = Timer.new()
	spawn_timer.wait_time = BASE_INTERVAL
	spawn_timer.autostart = false
	spawn_timer.one_shot = true
	spawn_timer.timeout.connect(_on_spawn_timer_timeout)
	add_child(spawn_timer)


func _process(delta: float) -> void:
	if UltimateSkill.active:
		return   # 초필살기 이펙트 도중 — 새 스폰 전면 정지 (no spawns while the ultimate plays)
	_check_encirclement_surge()
	if is_waving_active and not _boss_spawned:
		_elapsed += delta


# Kept for compatibility with combat_demo.gd (start_wave(0)) — the stage now runs
# continuous spawning instead of discrete waves, so any index is ignored.
func start_wave(_wave_index: int = 0) -> void:
	start()


func start() -> void:
	is_waving_active = true
	_elapsed = 0.0
	_boss_spawned = false
	_next_surge_level = 0
	# First enemy appears immediately so the stage starts with pressure.
	request_next_spawn()
	if not _boss_spawned:
		spawn_timer.wait_time = current_interval()
		spawn_timer.start()


func stop_timers() -> void:
	# Stop the spawn timer without disabling continuous spawning — used by tests to make
	# a manual request deterministic (the caller drives request_next_spawn directly).
	if spawn_timer != null:
		spawn_timer.stop()


func current_interval() -> float:
	var steps := int(floor(_elapsed / RAMP_EVERY))
	return maxf(MIN_INTERVAL, BASE_INTERVAL * pow(RAMP_FACTOR, steps))


## Total enemies this spawner has instantiated (normal + surge + boss). Smoke tests use
## it to prove that no spawns happen while the ultimate effect freezes the battlefield.
func get_spawn_count() -> int:
	return _spawn_count


## True while an ultimate skill effect is holding all new spawns (see UltimateSkill.active).
func is_spawning_paused() -> bool:
	return UltimateSkill.active


# Picks the next enemy to spawn. Level gates decide which stronger types are available;
# at BOSS_LEVEL (or higher) the boss is spawned instead and normal spawning stops.
func request_next_spawn() -> void:
	if UltimateSkill.active:
		return   # 초필살기 이펙트 도중 — 새 스폰 전면 정지 (가드를 여기에 두는 이유:
		         # _on_spawn_timer_timeout()에서 early-return하면 one_shot 타이머가
		         # 재시작되지 않아 스폰 사이클이 영구 중단되기 때문)
	if not is_waving_active or _boss_spawned:
		return
	var level := _player_level()
	if level >= BOSS_LEVEL:
		_spawn_boss(level)
		return
	_spawn_one(level)


func _on_spawn_timer_timeout() -> void:
	# Note: the ultimate-freeze guard lives in request_next_spawn(), NOT here —
	# an early return in this callback would skip the reschedule below and kill
	# the one_shot spawn cycle permanently once the effect ends.
	request_next_spawn()
	if is_waving_active and not _boss_spawned:
		spawn_timer.wait_time = current_interval()
		spawn_timer.start()


func _player_level() -> int:
	var tree := get_tree()
	if tree == null:
		return 1
	for node in tree.get_nodes_in_group("player"):
		var stats := _find_stats(node)
		if stats != null and "level" in stats:
			return int(stats.level)
	return 1


func _find_stats(player: Node) -> Node:
	var direct := player.get_node_or_null("PlayerStats")
	if direct != null:
		return direct
	for child in player.get_children():
		if child is PlayerStats:
			return child
	return null


func _pick_enemy_id(level: int) -> String:
	# Weighted pool — projectile-shooting enemies (ranged/mage) are deliberately rare.
	# chase is the workhorse; charge and knight join at their level gates with moderate weight;
	# ranged stays low, mage only appears late AND lightly weighted.
	var pool := ["chase_01", "chase_01", "chase_01", "ranged_01"]
	if level >= CHARGE_MIN_LEVEL:
		pool.append("charge_01")
		pool.append("charge_01")
	if level >= KNIGHT_MIN_LEVEL:
		pool.append("knight_01")
	if level >= MAGE_MIN_LEVEL:
		pool.append("mage_01")
	return pool[randi() % pool.size()]


func _spawn_one(level: int) -> void:
	var data := _load_enemy_by_id(_pick_enemy_id(level))
	if data == null:
		return
	_instantiate(data, _get_random_spawn_position())


# ---------------------------------------------------------------------------
# Encirclement surges — mass spawns at levels 10/20/30/40 (see SURGE_* consts).
# Normal continuous spawning never goes through these functions.
# ---------------------------------------------------------------------------

## Fires one encirclement wave per crossed multiple of SURGE_INTERVAL. The next surge
## level is initialized lazily from the current player level so re-entering a stage at
## a higher level does not retroactively fire waves for levels already passed. Runs from
## _process, so a surge caused by a level-up fires as soon as the skill-selection
## overlay unpauses the tree.
func _check_encirclement_surge() -> void:
	if not is_waving_active or _boss_spawned:
		return
	var lvl := _player_level()
	if _next_surge_level == 0:
		_next_surge_level = (lvl / SURGE_INTERVAL + 1) * SURGE_INTERVAL
		return
	while lvl >= _next_surge_level and _next_surge_level <= SURGE_LAST_LEVEL:
		_spawn_encirclement_wave(_next_surge_level / SURGE_INTERVAL, _next_surge_level)
		_next_surge_level += SURGE_INTERVAL


## Spawns the whole wave in one frame: a ring of enemies just outside the visible screen
## that converges on the player through their normal chase AI.
func _spawn_encirclement_wave(tier: int, trigger_level: int) -> void:
	var ids := _surge_composition(tier)
	if ids.is_empty():
		return
	var center := _surge_center()
	var half := _surge_view_half_extents()
	for id in ids:
		_spawn_one_at(id, _offscreen_ring_position(center, half), tier)
	print("Spawner: encirclement surge at level %d (tier %d) — %d enemies" % [trigger_level, tier, ids.size()])


## Surge-only composition: chasers are the bulk, projectile enemies (ranged/mage) stay
## very few, chargers never appear, and knights only in the final tier-4 (level 40) wave.
func _surge_composition(tier: int) -> Array[String]:
	var ids: Array[String] = []
	var chase_count := 10 + tier * 5                          # 15 / 20 / 25 / 30
	var ranged_count := 1                                     # projectile enemies stay "very few"
	var mage_count := 1 if tier >= 3 else 0                   # hexweaver joins from tier 3 on
	var knight_count := 4 if tier >= SURGE_LAST_LEVEL / SURGE_INTERVAL else 0  # final wave only
	for i in range(chase_count):
		ids.append("chase_01")
	for i in range(ranged_count):
		ids.append("ranged_01")
	for i in range(mage_count):
		ids.append("mage_01")
	for i in range(knight_count):
		ids.append("knight_01")
	ids.shuffle()  # randomize ring placement so types don't cluster on one side
	return ids


## Instantiates one surge enemy. tier > 1 scales its stats (see _surge_scaled);
## tier 1 keeps the cached resource untouched, exactly like normal spawning.
func _spawn_one_at(id: String, pos: Vector2, tier: int) -> void:
	var data := _load_enemy_by_id(id)
	if data == null:
		return
	if tier > 1:
		data = _surge_scaled(data, tier)
	_instantiate(data, pos)


## Duplicates the shared EnemyData and scales hp/attack/defense/speed per tier so every
## surge level is stronger than the last. The cached .tres must never be mutated in place —
## normal spawns and later surges share it.
func _surge_scaled(data: EnemyData, tier: int) -> EnemyData:
	var scaled := data.duplicate() as EnemyData
	if scaled == null:
		return data
	var t := float(tier - 1)
	scaled.hp = roundi(scaled.hp * (1.0 + 0.35 * t))           # 1.00 / 1.35 / 1.70 / 2.05
	scaled.attack = roundi(scaled.attack * (1.0 + 0.25 * t))   # 1.00 / 1.25 / 1.50 / 1.75
	scaled.defense = roundi(scaled.defense * (1.0 + 0.30 * t)) # 1.00 / 1.30 / 1.60 / 1.90
	scaled.speed *= 1.0 + 0.05 * t                             # 1.00 / 1.05 / 1.10 / 1.15
	return scaled


## World-space point shown at the screen center — the surge ring is centered here so spawns
## are guaranteed off-screen even when the camera clamps at a map edge.
func _surge_center() -> Vector2:
	var vp := get_viewport()
	if vp != null:
		var cam := vp.get_camera_2d()
		if cam != null:
			return cam.global_position
	var tree := get_tree()
	if tree != null:
		for node in tree.get_nodes_in_group("player"):
			if node is Node2D:
				return (node as Node2D).global_position
	return MapConfig.MAP_SIZE * 0.5


## Visible half-extents in world units (viewport size divided by camera zoom), with the
## design resolution as fallback for degenerate headless viewports.
func _surge_view_half_extents() -> Vector2:
	var size := Vector2(1280, 720)
	var zoom := Vector2.ONE
	var vp := get_viewport()
	if vp != null:
		var rect_size := vp.get_visible_rect().size
		if rect_size.x > 0.0 and rect_size.y > 0.0:
			size = rect_size
		var cam := vp.get_camera_2d()
		if cam != null and cam.zoom.x > 0.001 and cam.zoom.y > 0.001:
			zoom = cam.zoom
	return (size * 0.5) / zoom


## A point on the perimeter of a rect expanded just beyond the visible screen. Candidates
## outside the map are re-rolled: enemy physics clamps positions into map bounds, which
## could pop an off-map spawn back onto the screen.
func _offscreen_ring_position(center: Vector2, half: Vector2) -> Vector2:
	var rw := half.x + SURGE_EDGE_MARGIN
	var rh := half.y + SURGE_EDGE_MARGIN
	var perim := 4.0 * (rw + rh)
	for _attempt in range(40):
		var t := randf() * perim
		var p := Vector2.ZERO
		if t < 2.0 * rw:
			p = Vector2(-rw + t, -rh)                          # top edge
		elif t < 2.0 * rw + 2.0 * rh:
			p = Vector2(rw, -rh + (t - 2.0 * rw))              # right edge
		elif t < 4.0 * rw + 2.0 * rh:
			p = Vector2(rw - (t - 2.0 * rw - 2.0 * rh), rh)    # bottom edge
		else:
			p = Vector2(-rw, rh - (t - 4.0 * rw - 2.0 * rh))   # left edge
		var world := center + p
		var in_x := world.x >= SURGE_MAP_INSET and world.x <= MapConfig.MAP_SIZE.x - SURGE_MAP_INSET
		var in_y := world.y >= SURGE_MAP_INSET and world.y <= MapConfig.MAP_SIZE.y - SURGE_MAP_INSET
		if in_x and in_y:
			return world
	# Rare fallback (screen pinned near a map corner): bottom-right of the expanded rect.
	var fx := clampf(center.x + rw, SURGE_MAP_INSET, MapConfig.MAP_SIZE.x - SURGE_MAP_INSET)
	var fy := clampf(center.y + rh, SURGE_MAP_INSET, MapConfig.MAP_SIZE.y - SURGE_MAP_INSET)
	return Vector2(fx, fy)


func _spawn_boss(level: int) -> void:
	var data := _load_enemy_by_id("boss_01")
	if data == null:
		printerr("Spawner: boss_01 not found — falling back to normal spawning")
		_spawn_one(level)
		return
	_boss_spawned = true
	# Normal spawns stop once the boss is on stage.
	if spawn_timer != null:
		spawn_timer.stop()
	var enemy := _instantiate(data, _get_random_spawn_position())
	if enemy == null:
		return
	# Boss death ends the stage — remaining normal enemies are cleared with it by the scene.
	enemy.died.connect(func() -> void:
		is_waving_active = false
		all_waves_cleared.emit())


func _instantiate(enemy_data: EnemyData, position: Vector2) -> Node:
	var enemy_scene := load("res://scenes/game/enemy_ai.tscn") as PackedScene
	if enemy_scene == null:
		printerr("Spawner: Failed to load enemy scene at res://scenes/game/enemy_ai.tscn")
		return null
	var enemy := enemy_scene.instantiate() as EnemyAI
	if enemy == null:
		printerr("Spawner: Failed to instantiate enemy")
		return null
	enemy.enemy_data = enemy_data
	enemy.global_position = position
	# Anchor to the Spawner's own parent (the combat scene root) instead of
	# trusting current_scene: during scene setup it can be stale or null, which
	# would drop enemies into a dying/wrong parent and make them vanish instantly.
	var container := get_parent() if get_parent() != null else get_tree().root
	container.add_child(enemy)
	_spawn_count += 1
	return enemy


func spawn_enemy(enemy_data: EnemyData, position: Vector2) -> void:
	# Public API kept for compatibility — instantiates and returns the enemy (or null on failure).
	_instantiate(enemy_data, position)


func _load_enemy_by_id(enemy_id: String) -> EnemyData:
	# Direct load by ID — DirAccess directory listing on res:// is unreliable in
	# exported (.pck) builds, which would silently return null and stop all spawns.
	var path := "res://data/enemies/%s.tres" % enemy_id
	var res := load(path) as EnemyData
	if res == null or res.enemy_id != enemy_id:
		printerr("Spawner: No EnemyData found for ID '%s' (tried %s)" % [enemy_id, path])
		return null
	return res


func _get_random_spawn_position() -> Vector2:
	# Spawn enemies at random positions around the edges of the screen
	var edge := randi() % 4
	match edge:
		0: return Vector2(randf_range(100, 300), 50)       # top-left
		1: return Vector2(randf_range(980, 1180), 50)      # top-right
		2: return Vector2(50, randf_range(100, 620))        # left
		_: return Vector2(1230, randf_range(100, 620))      # right


func is_all_waves_cleared() -> bool:
	return not is_waving_active and _boss_spawned
