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

var is_waving_active: bool = false
var _elapsed: float = 0.0
var _boss_spawned: bool = false
var spawn_timer: Timer


func _ready() -> void:
	spawn_timer = Timer.new()
	spawn_timer.wait_time = BASE_INTERVAL
	spawn_timer.autostart = false
	spawn_timer.one_shot = true
	spawn_timer.timeout.connect(_on_spawn_timer_timeout)
	add_child(spawn_timer)


func _process(delta: float) -> void:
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


# Picks the next enemy to spawn. Level gates decide which stronger types are available;
# at BOSS_LEVEL (or higher) the boss is spawned instead and normal spawning stops.
func request_next_spawn() -> void:
	if not is_waving_active or _boss_spawned:
		return
	var level := _player_level()
	if level >= BOSS_LEVEL:
		_spawn_boss(level)
		return
	_spawn_one(level)


func _on_spawn_timer_timeout() -> void:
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
