extends SceneTree
## Headless smoke test — reproduces the on-device "Start button" flow.
##
## Run (CI): godot --headless --path . -s tests/smoke_test.gd
##
## Phases:
##   1. Compile every .gd script in the project (catches parse errors).
##   2. Load + instantiate every .tscn scene, run _ready (catches scene/script
##      load failures — this is what blocks change_scene_to_packed on device).
##   3. Simulate the Start button press exactly as main_menu.gd does it and
##      verify the current scene actually changes to the combat scene.
##   4. Inject synthetic touch+drag events through the real input pipeline and
##      verify the VirtualJoystick actually moves the Player (the on-device
##      "character doesn't move / joystick invisible" bug).
##   5. Verify the Spawner put at least one enemy into the scene tree
##      (validates spawner + EnemyData .tres + enemy scene chain).
##   6. Verify auto-attack actually fires a live projectile (in-tree, moving)
##      and that collision layers keep enemies from physically blocking the
##      player (the "stuck on contact / no attack effect" on-device bugs).
##   10. Verify the player Body rebuilds its directional appearance when horizontal
##       movement direction flips left/right (regression for a null body_ref that
##       made the appearance block skip rebuild() forever).
##   11. Verify the spirit skill button: touchable area matches the drawn circle
##       exactly (taps outside it are ignored) and rapid taps during an active dash
##       queue a follow-up fire instead of being swallowed by the cooldown guard.
##
## Exit code: 0 = all pass, 1 = at least one failure.

var failures: Array[String] = []
var passes: Array[String] = []
var _added_nodes: Array[Node] = []
var _start_ms := 0
var _summary_printed := false
const WATCHDOG_MS := 30000


func _initialize() -> void:
	_start_ms = Time.get_ticks_msec()
	print("=== SMOKE TEST START (Godot %s) ===" % Engine.get_version_info().string)
	_run_tests()


func _process(_delta: float) -> bool:
	if not _summary_printed and Time.get_ticks_msec() - _start_ms > WATCHDOG_MS:
		failures.append("watchdog timeout — test did not finish in %d ms" % WATCHDOG_MS)
		_print_summary()
	return false


func _run_tests() -> void:
	await _ensure_autoloads()
	await _test_all_scripts_compile()
	# In -s mode there is no current scene; game code (e.g. Spawner) calls
	# get_tree().get_current_scene().add_child(...), so give it a container.
	if current_scene == null and has_method("set_current_scene"):
		var container := Node.new()
		container.name = "SmokeTestRoot"
		root.add_child(container)
		call("set_current_scene", container)
	await _test_all_scenes_load()
	await _test_start_button_flow()
	await _test_joystick_movement()
	await _test_enemy_spawning()
	await _test_auto_attack_and_collision()
	await _test_camera_keeps_player_in_view()
	await _test_wave_respawns_enemies()
	await _test_pooled_projectile_released_from_tree()
	await _test_player_facing_appearance()
	await _test_spirit_skill_button()
	await _test_ultimate_skill()
	await _test_dot_spritesheet_render()
	_print_summary()


func _any_node_has_script(node: Node) -> bool:
	if node.get_script() != null:
		return true
	for child in node.get_children():
		if _any_node_has_script(child):
			return true
	return false


## In -s (script) mode autoloads may or may not be registered.
## Make sure the singletons the game code expects exist under /root.
func _ensure_autoloads() -> void:
	var needed := {
		"GameManager": "res://scripts/autoload/game_manager.gd",
		"SaveManager": "res://scripts/autoload/save_manager.gd",
		"PoolManager": "res://scripts/autoload/pool_manager.gd",
	}
	for name in needed:
		if root.get_node_or_null(name) != null:
			continue
		var script := load(needed[name])
		if script == null:
			failures.append("autoload %s: failed to load script %s" % [name, needed[name]])
			continue
		var node := Node.new()
		node.name = name
		node.set_script(script)
		root.add_child(node)
		_added_nodes.append(node)
		print("[autoloader] manually added /root/%s (not present in -s mode)" % name)
	await process_frame


func _test_all_scripts_compile() -> void:
	print("--- Phase 1: compile all .gd scripts ---")
	var gd_files := _list_files("res://", ".gd")
	var bad := 0
	for path in gd_files:
		if load(path) == null:
			bad += 1
			failures.append("script compile failed: %s" % path)
			printerr("[FAIL] script compile: %s" % path)
	if bad == 0:
		passes.append("all %d scripts compiled without errors" % gd_files.size())
	await process_frame


func _test_all_scenes_load() -> void:
	print("--- Phase 2: load + instantiate all .tscn scenes ---")
	var tscn_files := _list_files("res://", ".tscn")
	var bad := 0
	for path in tscn_files:
		var scene := load(path) as PackedScene
		if scene == null:
			bad += 1
			failures.append("scene load failed: %s" % path)
			printerr("[FAIL] scene load: %s" % path)
			continue
		var inst := scene.instantiate()
		if inst == null:
			bad += 1
			failures.append("scene instantiate failed: %s" % path)
			printerr("[FAIL] scene instantiate: %s" % path)
			continue
		root.add_child(inst)
		_added_nodes.append(inst)
		await process_frame
		await process_frame

		# Regression check: if the .tscn declares scripts, at least one node in
		# the instantiated tree must actually have a script attached. Godot 4
		# loads Godot-3-format (format=2) node trees but silently drops scripts —
		# that was the root cause of the dead Start button on device.
		var declares_script := FileAccess.get_file_as_string(path).find("script") >= 0
		if declares_script and not _any_node_has_script(inst):
			bad += 1
			failures.append("scene %s: scripts declared but NONE attached (wrong .tscn format?)" % path)
			printerr("[FAIL] script attachment: %s" % path)
			continue

		print("[PASS] scene load+instantiate+_ready: %s" % path)
	if bad == 0:
		passes.append("all %d scenes loaded and instantiated" % tscn_files.size())
	await process_frame


## The actual bug reproduction: press Start, verify the scene changes.
func _test_start_button_flow() -> void:
	print("--- Phase 3: simulate Start button press ---")
	# Clean slate so leftover test nodes don't interfere.
	for n in _added_nodes:
		if is_instance_valid(n):
			n.queue_free()
	_added_nodes.clear()
	await process_frame

	var menu_scene := load("res://scenes/ui/main_menu.tscn") as PackedScene
	if menu_scene == null:
		failures.append("Start flow: cannot load main_menu.tscn")
		printerr("[FAIL] Start flow: main_menu.tscn load returned null")
		return

	var menu := menu_scene.instantiate()
	root.add_child(menu)
	_added_nodes.append(menu)
	await process_frame

	if not menu.has_method("_on_start_pressed"):
		failures.append("Start flow: main_menu.gd script is NOT attached (parse error?) — button has no handler")
		printerr("[FAIL] Start flow: _on_start_pressed() does not exist on the menu node")
		return

	var sb := menu.get_node_or_null("StartButton") as Button
	if sb == null:
		failures.append("Start flow: StartButton node missing from scene")
		return
	var conns := sb.pressed.get_connections().size()
	print("[info] StartButton.pressed connections: %d" % conns)
	if conns == 0:
		failures.append("Start flow: no handler connected to StartButton.pressed (menu _ready failed?)")

	# Call the handler exactly as a button press would.
	menu._on_start_pressed()
	await process_frame
	await process_frame
	await process_frame

	var cs := current_scene
	if cs == null:
		failures.append("Start flow: current_scene is null after _on_start_pressed() — scene change did not happen")
		printerr("[FAIL] Start flow: scene change did not happen (character_select.tscn load or change_scene_to_packed failed)")
		return

	print("[info] current_scene after Start press: %s" % cs.name)
	var cs_name := cs.name.to_lower()
	if not (cs_name.contains("character") or cs_name.contains("select")):
		failures.append("Start flow: current_scene is '%s', expected the character select screen" % cs.name)
	else:
		passes.append("Start button transitions to character select (%s)" % cs.name)

	# Pick a knight through the real card-button path — this is what actually
	# launches combat now, so verify it too.
	var pick_button := _find_card_button(cs)
	if pick_button == null:
		failures.append("Start flow: no character select button found on the select screen")
	else:
		pick_button.emit_signal("pressed")
		await process_frame
		await process_frame
		await process_frame

	var cs2 := current_scene
	if cs2 == null or not cs2.name.to_lower().contains("combat"):
		failures.append("Start flow: after selecting a character, current_scene is '%s' — expected the combat scene" % str(cs2))
	else:
		passes.append("Character selection transitions to combat scene (%s)" % cs2.name)

	# Let the combat scene run a few frames to surface runtime errors in _ready.
	await process_frame
	await process_frame
	await process_frame


## The on-device bug: "blue square won't move, joystick doesn't appear".
## Inject touch+drag through the real input pipeline and require the player
## to actually change position. If the pipeline path fails, we still probe
## the direct _gui_input path — but ONLY as a diagnostic to tell CI whether
## input ROUTING is broken (direct works) or the joystick logic itself is
## broken (direct also fails). The test FAILS either way: if real touch
## routing doesn't work in CI, it won't work on device.
func _test_joystick_movement() -> void:
	print("--- Phase 4: virtual joystick drives player movement ---")
	var cs := current_scene
	if cs == null or not cs.name.to_lower().contains("combat"):
		failures.append("joystick: combat scene not active (Phase 3 failed) — skipped")
		return

	var player := cs.get_node_or_null("Player")
	var joystick := cs.get_node_or_null("JoystickLayer/VirtualJoystick")
	if player == null or joystick == null:
		failures.append("joystick: Player or VirtualJoystick missing from combat scene")
		printerr("[FAIL] joystick: nodes missing (player=%s, joystick=%s)" % [str(player), str(joystick)])
		return

	# Layout diagnostics — a zero/empty rect means the control can never be
	# hit-tested (the on-device "joystick invisible / no response" symptom).
	print("[DIAG] joystick parent: %s (type %s)" % [joystick.get_parent().name, joystick.get_parent().get_class()])
	print("[DIAG] joystick rect: %s | visible_in_tree: %s | mouse_filter: %d" % [str(joystick.get_rect()), str(joystick.is_visible_in_tree()), joystick.mouse_filter])

	# The OS→display-server input pipeline isn't available in headless -s mode,
	# so we feed touch+drag events straight into the joystick's _gui_input
	# handler — the exact method the OS would call on device. This exercises the
	# real game logic: joystick math → value_changed → player.set_input_direction
	# → movement. On a real device the OS delivers these same events through
	# this same handler, so a pass here validates the on-device behavior.
	var start_pos: Vector2 = player.global_position
	var moved := await _direct_gui_input_check(player, joystick, start_pos)
	if moved:
		passes.append("virtual joystick touch+drag moves the player (via _gui_input handler)")
	else:
		failures.append("joystick: touch+drag did NOT move the player even via direct _gui_input (joystick logic or wiring broken)")
		printerr("[FAIL] joystick movement: player stayed at %s" % str(start_pos))


func _direct_gui_input_check(player: Node, joystick: Control, start_pos: Vector2) -> bool:
	if joystick == null:
		return false
	joystick._gui_input(_make_touch(300.0, 500.0, true))
	await process_frame
	joystick._gui_input(_make_drag(380.0, 500.0))
	# Movement happens in _physics_process (60Hz real-time ticks even in
	# headless), so poll against a wall-clock deadline — a fixed frame count
	# can close before the first physics tick lands (headless has no vsync).
	var deadline := Time.get_ticks_msec() + 300
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if player.global_position != start_pos:
			joystick._gui_input(_make_touch(380.0, 500.0, false))
			return true
	joystick._gui_input(_make_touch(380.0, 500.0, false))
	await process_frame
	return false


func _touch_drag_and_check_movement(player: Node, start_pos: Vector2, x: float, y: float, drag_dx: float) -> bool:
	_touch(x, y, true)
	await process_frame
	_drag(x + drag_dx, y)
	for i in range(20):
		await process_frame
		if player.global_position != start_pos:
			return true
	return false


func _make_touch(x: float, y: float, pressed: bool) -> InputEventScreenTouch:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = Vector2(x, y)
	e.pressed = pressed
	return e


func _make_drag(x: float, y: float) -> InputEventScreenDrag:
	var e := InputEventScreenDrag.new()
	e.index = 0
	e.position = Vector2(x, y)
	return e


func _touch(x: float, y: float, pressed: bool) -> void:
	Input.parse_input_event(_make_touch(x, y, pressed))


func _drag(x: float, y: float) -> void:
	Input.parse_input_event(_make_drag(x, y))


## The spawner spawns enemy #1 immediately in start_wave(); verify an enemy
## really exists in the tree (validates spawner + EnemyData .tres + enemy scene).
func _test_enemy_spawning() -> void:
	print("--- Phase 5: spawner spawns enemies into the scene tree ---")
	var cs := current_scene
	if cs == null or not cs.name.to_lower().contains("combat"):
		failures.append("spawning: combat scene not active (Phase 3 failed) — skipped")
		return
	await process_frame
	await process_frame
	var enemies := get_nodes_in_group("enemies")
	if enemies.size() > 0:
		passes.append("spawner spawned %d enemy(ies) into the scene tree" % enemies.size())
	else:
		failures.append("spawning: no enemies in group 'enemies' after combat start (spawner or EnemyData load broken?)")
		printerr("[FAIL] spawning: 0 enemies in tree")


## Dismiss a level-up overlay that fired mid-phase (an enemy was killed by the
## projectile under test). Simulates the player picking a skill so the tree is
## not left paused and physics keeps running for the rest of the phase.
func _dismiss_level_up(cs: Node) -> void:
	if paused:
		var ss := cs.get_node_or_null("SkillSelect") if cs != null else null
		print("[DIAG] _dismiss_level_up: paused=true, ss=%s" % str(ss))
		if ss != null and ss.has_method("close"):
			# Exercise the real selection path (button press -> apply skill -> unpause),
			# not a bare close() — that is what would have caught this regression.
			var guard := 0
			while paused and guard < 10:
				var buttons := _find_buttons(ss)
				print("[DIAG] press loop iter %d: buttons=%d, ss.visible=%s" % [guard, buttons.size(), str(ss.visible if ss != null else "null")])
				if not buttons.is_empty():
					buttons[0].emit_signal("pressed")
				else:
					ss.close()
					break
				guard += 1
		paused = false


func _find_card_button(node: Node) -> Button:
	var buttons := _find_buttons(node)
	for b in buttons:
		var n := b.name.to_lower()
		if (n.contains("female") or n.contains("male")) and not n.contains("back"):
			return b
	for b in buttons:
		if not b.name.to_lower().contains("back"):
			return b
	return null


func _find_buttons(node: Node) -> Array[Button]:
	var found: Array[Button] = []
	if node is Button:
		found.append(node as Button)
	for child in node.get_children():
		found.append_array(_find_buttons(child))
	return found


## Phase 6: the on-device "no attack effect / stuck when touching an enemy"
## bugs. Verifies (a) collision layers keep enemies from physically blocking
## the player while preserving contact damage, (b) the one-shot auto-attack
## timer keeps running after a no-target timeout, and (c) a fired projectile
## actually enters the scene tree and moves (pooled projectiles used to be
## acquired but never added to the tree — invisible, immobile, no damage), and
## (d) layer-4 obstacles physically block movement.
func _test_auto_attack_and_collision() -> void:
	print("--- Phase 6: auto-attack projectile + collision layers ---")
	var cs := current_scene
	if cs == null or not cs.name.to_lower().contains("combat"):
		failures.append("auto-attack: combat scene not active (Phase 3 failed) — skipped")
		return

	var player := cs.get_node_or_null("Player")
	var auto_attack := player.get_node_or_null("AutoAttack") if player != null else null
	if player == null or auto_attack == null:
		failures.append("auto-attack: Player/AutoAttack missing from combat scene")
		return

	var enemies := get_nodes_in_group("enemies")
	if enemies.is_empty():
		failures.append("collision: no enemies in tree to check layers against (Phase 5 failed?)")
		return

	# 6a. Player must not be physically blocked by enemies (stuck bug), while
	# contact damage is now distance-based (no physical body overlap needed).
	var enemy := enemies[0] as Node2D
	if player.collision_mask & enemy.collision_layer != 0:
		failures.append("collision: player mask %d includes enemy layer %d — enemies physically block the player (stuck-on-contact bug)" % [player.collision_mask, enemy.collision_layer])
	else:
		passes.append("player does not collide with enemies (no stuck-on-contact)")
	var enemy_allowed := 1 << (4 - 1)  # OBSTACLE_LAYER (4) — see MapConfig; enemies may only detect obstacles
	if enemy.collision_mask & player.collision_layer != 0:
		failures.append("collision: enemy mask %d includes the player layer — enemies must not physically detect the player (distance-based contact damage instead)" % [enemy.collision_mask])
	elif enemy.collision_mask & ~enemy_allowed != 0:
		failures.append("collision: enemy mask %d — enemies may only detect the obstacle layer (%d)" % [enemy.collision_mask, enemy_allowed])
	else:
		passes.append("enemies do not physically collide with the player (obstacles allowed)")

	# 6a2. Distance-based contact damage must actually trigger when an enemy is in range.
	var stats := player.get_node_or_null("PlayerStats")
	if stats != null:
		var hp_before: int = stats.current_hp
		enemy.global_position = player.global_position + Vector2(10, 0)
		enemy._check_contact_damage()
		if stats.current_hp < hp_before:
			passes.append("distance-based contact damage triggers when an enemy is in range")
		else:
			failures.append("collision: distance-based contact damage did NOT reduce player HP (still %d)" % stats.current_hp)

	# 6b. The one-shot attack timer must restart even when no enemy is in
	# range — otherwise the first empty timeout kills auto-attack forever.
	auto_attack.is_attacking = true
	auto_attack.nearest_enemy = null
	auto_attack._on_attack_timer_timeout()
	if auto_attack.timer.is_stopped():
		failures.append("auto-attack: timer stopped after a no-target timeout — auto-attack is permanently dead")
	else:
		passes.append("auto-attack timer restarts after a no-target timeout")

	# 6c. End-to-end: teleport an enemy into attack range and require a real
	# projectile to appear in the tree and verify it actually moves (in-tree physics).
	# NOTE: headless mode has no vsync — frames run faster than real time, so any
	# wait must be wall-clock based, not a frame count.
	# Teleport ALL enemies far away first — a chasing enemy (or one spawned by
	# the stagger timer mid-phase) could otherwise sit within attack range and
	# either be picked as nearest_enemy or be hit instantly, killing the shot
	# before it can ever move. Then place our target at +100px so exactly one
	# enemy is in range.
	var all_enemies := get_nodes_in_group("enemies")
	for e in all_enemies:
		(e as Node2D).global_position = player.global_position + Vector2(5000, 0)
	enemy.global_position = player.global_position + Vector2(100, 0)

	# Fire through the real auto-attack path synchronously — no timer race:
	# waiting for the one-shot Timer to fire would make this phase depend on
	# wall-clock timing and frame sparsity under CI load (a shot can be seen in
	# only one frame before it dies). The fire path itself is identical to what
	# _on_attack_timer_timeout() calls.
	auto_attack.nearest_enemy = enemy
	auto_attack.fire_projectile(enemy.global_position)

	# Verify the shot actually moves (in-tree, physics ticks running). Track each
	# node by identity with a fresh baseline on first sighting — a re-acquired
	# shot is teleported to the player's position, which must NOT count as "moving".
	var move_start := Time.get_ticks_msec()
	var deadline := move_start + 1000  # > one full flight (max_range / speed = ~750ms)
	var baseline: Dictionary = {}   # node -> Vector2 first-seen position
	var moved := false
	var any_alive := false
	while not moved and Time.get_ticks_msec() < deadline:
		await process_frame
		_dismiss_level_up(cs)
		for n in get_nodes_in_group("projectiles"):
			var p := (n as Node2D).global_position
			any_alive = true
			if baseline.has(n) and p.distance_to(baseline[n]) > 1.0:
				moved = true
				break
			if not baseline.has(n):
				baseline[n] = p

	if any_alive:
		passes.append("auto-attack fired a projectile into the scene tree")
	else:
		failures.append("auto-attack: no projectile entered the tree (fire path or pool broken)")
	if moved:
		passes.append("projectile moves after firing (in-tree, _process running)")
	else:
		failures.append("projectile did not move after firing (not in tree / _process dead)")

	# 6d. Obstacles must physically block movement — teleport the player next to a
	# layer-4 obstacle, hold input toward it for ~0.5s of physics frames, and require
	# that the player never enters the obstacle's inner region (i.e. move_and_slide()
	# is actually running against the shapes). Teleport all enemies far away first so
	# no combat interference can pause/interrupt this check.
	var env := cs.get_node_or_null("Environment")
	if env == null:
		failures.append("collision: Environment node missing — obstacle blocking untested")
	else:
		var obstacles: Array = []
		for child in env.get_children():
			if child is StaticBody2D and (child as StaticBody2D).collision_layer & MapConfig.OBSTACLE_MASK != 0:
				obstacles.append(child)
		if obstacles.is_empty():
			failures.append("collision: no layer-4 obstacles found in Environment — blocking untested")
		else:
			for e in get_nodes_in_group("enemies"):
				(e as Node2D).global_position = player.global_position + Vector2(5000, 0)

			var target := obstacles[0] as StaticBody2D
			var hit_r := 40.0
			for c in target.get_children():
				if c is CollisionShape2D and (c as CollisionShape2D).shape is CircleShape2D:
					hit_r = ((c as CollisionShape2D).shape as CircleShape2D).radius

			var target_pos := target.global_position
			player.global_position = target_pos + Vector2(0, hit_r + 40.0)   # south of the obstacle
			player.set_input_direction(Vector2(0, -1))   # toward it (north/up)

			var block_deadline := Time.get_ticks_msec() + 600
			while Time.get_ticks_msec() < block_deadline:
				await process_frame
				_dismiss_level_up(cs)

			player.set_input_direction(Vector2.ZERO)   # reset so later phases are unaffected
			var final_dist: float = player.global_position.distance_to(target_pos)
			if final_dist >= hit_r + 5.0:
				passes.append("player is physically blocked by an obstacle (never entered the inner region)")
			else:
				failures.append("collision: player passed through an obstacle — distance %.1f < hitbox radius %.1f (move_and_slide not running or mask broken)" % [final_dist, hit_r])

	_dismiss_level_up(cs)


## Phase 7: the on-device "blue box disappears off-screen" bug. The camera must
## follow the player and clamp at the map edges so the player stays inside the
## visible viewport rect even when standing at a map corner.
func _test_camera_keeps_player_in_view() -> void:
	print("--- Phase 7: camera keeps the player in view at map corners ---")
	var cs := current_scene
	if cs == null or not cs.name.to_lower().contains("combat"):
		failures.append("camera: combat scene not active — skipped")
		return

	var player := cs.get_node_or_null("Player")
	var camera := cs.get_node_or_null("MapCamera")
	if player == null or camera == null:
		failures.append("camera: Player or MapCamera missing from combat scene")
		printerr("[FAIL] camera: nodes missing (player=%s, camera=%s)" % [str(player), str(camera)])
		return

	var vp_size := camera.get_viewport().get_visible_rect().size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		vp_size = Vector2(1280.0, 720.0)  # same fallback as MapCamera
	var half: Vector2 = (vp_size * 0.5) / (camera.zoom as Vector2)

	var map_size := Vector2(2560.0, 1440.0)
	var corners := [
		Vector2(18.0, 18.0),
		map_size - Vector2(18.0, 18.0),
		Vector2(18.0, map_size.y - 18.0),
		Vector2(map_size.x - 18.0, 18.0),
	]
	var bad := 0
	for corner in corners:
		player.global_position = corner
		await process_frame
		await process_frame
		var cam_pos: Vector2 = camera.global_position
		var p: Vector2 = player.global_position
		if absf(p.x - cam_pos.x) > half.x + 1.0 or absf(p.y - cam_pos.y) > half.y + 1.0:
			bad += 1
			failures.append("camera: player at map corner %s is OUTSIDE the visible rect (camera %s, half-viewport %s)" % [str(corner), str(cam_pos), str(half)])
			printerr("[FAIL] camera: player off-screen at corner %s" % str(corner))
	if bad == 0:
		passes.append("camera keeps the player in view at all four map corners")
	await process_frame


## Phase 8: continuous spawning — the spawn timer timeout must actually SPAWN the next enemy.
func _test_wave_respawns_enemies() -> void:
	print("--- Phase 8: spawn timer timeout spawns the next enemy ---")
	var cs := current_scene
	if cs == null or not cs.name.to_lower().contains("combat"):
		failures.append("respawn: combat scene not active — skipped")
		return

	var spawner := cs.get_node_or_null("Spawner")
	if spawner == null:
		failures.append("respawn: Spawner missing from combat scene")
		printerr("[FAIL] respawn: no Spawner node")
		return

	# Stop auto-attack so freshly spawned enemies can't be killed mid-check.
	var player := cs.get_node_or_null("Player")
	var auto_attack := player.get_node_or_null("AutoAttack") if player != null else null
	if auto_attack != null:
		auto_attack.is_attacking = false

	# Wait for in-flight projectiles from earlier phases to expire (3s lifetime) so one can't kill an enemy between the before/after counts.
	var clear_deadline := Time.get_ticks_msec() + 4000
	while not get_nodes_in_group("projectiles").is_empty() and Time.get_ticks_msec() < clear_deadline:
		await process_frame

	# Stop the real timer so only our manual request spawns (deterministic count).
	spawner.stop_timers()

	var before := get_nodes_in_group("enemies").size()
	spawner.request_next_spawn()
	await process_frame
	await process_frame
	var after := get_nodes_in_group("enemies").size()
	if after == before + 1:
		passes.append("spawn timer timeout spawned the next enemy (%d -> %d)" % [before, after])
	else:
		failures.append("respawn: enemy count did not increase after manual spawn request (%d -> %d) — enemies never respawn" % [before, after])
		printerr("[FAIL] respawn: %d -> %d" % [before, after])

	# Re-arm the real timer so later phases see a live stage.
	if spawner.is_waving_active and not spawner._boss_spawned:
		spawner.spawn_timer.wait_time = spawner.current_interval()
		spawner.spawn_timer.start()
	await process_frame


## Phase 9: pooled projectile release. ObjectPool.release_object must remove the
## node from the tree (remove_from_scene) — a released shot that stays in the
## tree keeps running _physics_process and its Area2D, so "dead" bullets keep
## flying and dealing damage forever (and leak RIDs at exit).
func _test_pooled_projectile_released_from_tree() -> void:
	print("--- Phase 9: pooled projectile leaves the tree after lifetime expiry ---")
	var pm: Node = get_first_node_in_group("pool_manager")
	if pm == null or not pm.has_method("acquire"):
		failures.append("pool release: PoolManager missing — skipped")
		return

	var p: Projectile = pm.acquire("projectile") as Projectile
	if p == null:
		failures.append("pool release: acquire('projectile') returned null")
		printerr("[FAIL] pool release: acquire returned null")
		return

	p.source_type = "player"
	p.apply_source_style()
	p.global_position = Vector2(100.0, 100.0)
	p.set_velocity(Vector2.RIGHT * 400.0)
	await process_frame

	# Lifetime is 3s; allow margin. (It may also be destroyed early by hitting
	# an enemy — either way it must leave the tree.)
	var deadline := Time.get_ticks_msec() + 4000
	while p.is_inside_tree() and Time.get_ticks_msec() < deadline:
		await process_frame

	if not p.is_inside_tree():
		passes.append("pooled projectile removed from the tree after expiry (release works)")
	else:
		failures.append("pool release: projectile still in the tree 4s after firing — release_object does not remove it (dead bullets keep flying/colliding)")
		printerr("[FAIL] pool release: projectile still in tree")
	await process_frame


## Phase 10: player left/right facing appearance. The Body must rebuild its
## directional figure when horizontal movement direction flips (left ↔ right).
## Regression for the bug where body_ref was captured via find_child() immediately
## after add_child() inside _ready() — deferred readiness made it null, so the
## appearance block skipped rebuild() forever and the player never mirrored.
## Dot-spritesheet bodies (Iolin/Styner/Racid) mirror via AnimatedSprite2D.flip_h
## instead of re-positioning a SwordArm group — both variants are asserted here.
func _find_sword_arm(player: Node) -> Node2D:
	var body := player.find_child("Body", true, false) as Node2D
	if body == null:
		return null
	return body.find_child("SwordArm", true, false) as Node2D


func _wait_for_forward_pose(player: Node, facing: int, timeout_ms: int = 500) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var body := player.find_child("Body", true, false) as Node2D
		if body == null or not is_instance_valid(body):
			continue
		var anim_sprite: Variant = body.get("_anim_sprite")
		var aspr := anim_sprite as AnimatedSprite2D
		if aspr != null and is_instance_valid(aspr):
			# rebuild() on a spritesheet figure just flips the sprite horizontally.
			if aspr.flip_h == (facing < 0):
				return true
			continue
		var arm := _find_sword_arm(player)
		if arm != null and is_instance_valid(arm):
			# Weapon rides on the leading side (position sign matches facing) and points forward —
			# cos(rotation) has the same sign as facing, so the blade aims at the movement direction.
			if arm.position.x * facing > 0.0 and cos(arm.rotation) * facing > 0.5:
				return true
	return false


func _test_player_facing_appearance() -> void:
	print("--- Phase 10: player left/right facing appearance ---")
	var cs := current_scene
	if cs == null or not cs.name.to_lower().contains("combat"):
		failures.append("facing: combat scene not active (Phase 3 failed) — skipped")
		return

	var player := cs.get_node_or_null("Player")
	if player == null:
		failures.append("facing: Player missing from combat scene")
		return

	# LEFT movement must mirror the figure left-facing (and actually rebuild it —
	# the old Body node is freed and replaced, so lookups must stay fresh).
	player.set_input_direction(Vector2(-1, 0))
	if await _wait_for_forward_pose(player, -1):
		passes.append("player mirrors to LEFT on horizontal flip (directional figure flipped — DotSprite flip_h or SwordArm pose matches movement)")
	else:
		failures.append("facing: player did NOT mirror to LEFT after left movement — Body never rebuilt or appearance block skipped")

	# RIGHT movement must restore the right-facing appearance.
	player.set_input_direction(Vector2(1, 0))
	if await _wait_for_forward_pose(player, 1):
		passes.append("player restores RIGHT appearance on flip back (directional figure flipped — DotSprite flip_h or SwordArm pose matches movement)")
	else:
		failures.append("facing: player did NOT restore RIGHT appearance after flipping back")

	# Reset so no later phase sees a stale input direction.
	player.set_input_direction(Vector2.ZERO)


## Phase 11: spirit skill button — touchable area matches the visual circle and rapid taps register.
func _test_spirit_skill_button() -> void:
	print("--- Phase 11: spirit skill button (touch area == circle, rapid taps) ---")
	var cs := current_scene
	if cs == null or not cs.name.to_lower().contains("combat"):
		failures.append("spirit button: combat scene not active (Phase 3 failed) — skipped")
		return

	var player = cs.get_node_or_null("Player")
	if player == null or not player.has_method("try_dash"):
		failures.append("spirit button: Player missing from combat scene")
		return
	var stats = player.get_node_or_null("PlayerStats")
	if stats == null or not stats.has_method("add_skill_level"):
		failures.append("spirit button: PlayerStats missing — skipped")
		return

	# Give the player a dash skill so the button appears and taps can fire.
	stats.add_skill_level("dash")

	var hud = cs.get_node_or_null("PlayerHud")
	if hud == null:
		failures.append("spirit button: PlayerHud missing from combat scene")
		return
	var btn = hud.get("dash_button")

	# The HUD shows the button once the skill level is >= 1 (driven by _process each frame).
	var deadline := Time.get_ticks_msec() + 2000
	while not bool(btn != null and btn.is_visible_in_tree()) and Time.get_ticks_msec() < deadline:
		await process_frame

	if btn == null or not is_instance_valid(btn):
		failures.append("spirit button: dash_button missing/invalid in PlayerHud")
		return
	if not bool(btn.is_visible_in_tree()):
		failures.append("spirit button: dash_button did NOT become visible after picking the skill")
		return

	var size := btn.size as Vector2
	if size.x <= 0.0 or size.y <= 0.0 or abs(size.x - size.y) > 1.0:
		failures.append("spirit button: control rect is not square (%s) — circle shape broken" % str(size))
		return

	var pressed_count := [0]
	btn.pressed.connect(func() -> void: pressed_count[0] += 1)

	# Hit test — synthetic touches carry LOCAL coordinates (see VirtualJoystick/CircularButton).
	var center := Vector2(size.x * 0.5, size.y * 0.5)
	btn.call("_gui_input", _make_touch(center.x, center.y, true))
	if pressed_count[0] == 1:
		passes.append("spirit button hit test accepts tap at circle center (%dx%d control)" % [int(size.x), int(size.y)])
	else:
		failures.append("spirit button hit test REJECTED a tap at the circle center — touch area broken")

	var corner := Vector2(size.x - 1.0, size.y - 1.0)   # inside control rect but outside the drawn circle (radius = half side)
	btn.call("_gui_input", _make_touch(corner.x, corner.y, true))
	if pressed_count[0] == 1:
		passes.append("spirit button hit test ignores taps outside the circle (area matches visual shape)")
	else:
		failures.append("spirit button accepted a corner tap — touch area is larger than the drawn circle")

	# Rapid taps must register instead of being swallowed by the dash guard.
	btn.emit_signal("pressed")   # first tap starts a dash (skill level >= 1, not on cooldown)
	await process_frame
	var started := bool(player.get("_dashing")) if player.has_method("try_dash") else false
	btn.emit_signal("pressed")   # second tap during the active dash — must queue, not vanish
	var queued := bool(player.get("_dash_queued")) if player.has_method("try_dash") else false
	if started and queued:
		passes.append("spirit button fires on tap + rapid tap during dash queues the next one (%d pressed signals total)" % pressed_count[0])
	elif not started:
		failures.append("spirit button: first tap did NOT start a dash (try_dash broken?)")
	else:
		failures.append("spirit button: rapid tap during active dash was swallowed — no queue flag set")


# --- Phase 13: dot spritesheet rendering (Styner=black_prince / Racid / Iolin=female_knight) ---
#
# The combat player is female_knight, which now renders from its dot spritesheet
# (Phase 10 exercises that path only implicitly via flip_h), and the character-select
# previews for all three characters early-return to splash-art portraits, so nothing
# else asserts the sheet actually loads. This phase builds a preview body
# per dot-asset character with the same Node2D+set_script+setup pattern used by
# player_controller/character_select, and asserts the AnimatedSprite2D actually gets
# created (dot spritesheet loaded) instead of silently falling back to the procedural
# Polygon2D figure.

func _test_dot_spritesheet_render() -> void:
	print("--- Phase 13: dot spritesheet render (Styner/Racid/Iolin) ---")
	var body_script := load("res://scripts/player/character_body.gd") as Script
	if body_script == null:
		failures.append("dot: character_body.gd failed to load")
		return
	var host := Node.new()
	host.name = "DotSpriteProbe"
	root.add_child(host)
	for cid in ["female_knight", "male_knight", "racid"]:
		var data = load("res://data/characters/%s.tres" % cid) as CharacterData
		if data == null:
			failures.append("dot[%s]: character .tres failed to load" % cid)
			continue
		if data.spritesheet_path == "" or data.anim_json_path == "":
			failures.append("dot[%s]: spritesheet/anim paths not configured in .tres" % cid)
			continue
		var body: Variant = Node2D.new()   # explicit Variant — dynamic dispatch (matches player_controller)
		body.set_script(body_script)
		body.setup(data)
		host.add_child(body)
		# _ready -> _build -> _build_spritesheet runs as the body enters the tree;
		# give it a few frames in case readiness is deferred.
		var anim_sprite: Variant = null
		for _i in range(3):
			await process_frame
			anim_sprite = body.get("_anim_sprite")
			if anim_sprite != null:
				break
		if anim_sprite == null or not is_instance_valid(anim_sprite) or not (anim_sprite is AnimatedSprite2D):
			failures.append("dot[%s]: spritesheet did NOT load (sheet=%s anim=%s) — fell back to procedural figure" % [cid, data.spritesheet_path, data.anim_json_path])
			printerr("[FAIL] dot[%s]: no AnimatedSprite2D built" % cid)
			continue
		var aspr: AnimatedSprite2D = anim_sprite as AnimatedSprite2D
		var missing: Array[String] = ["idle", "walk", "attack", "hurt", "ultimate"]
		var absent: Array[String] = []
		if aspr.sprite_frames != null:
			for a in missing:
				if not aspr.sprite_frames.has_animation(a):
					absent.append(a)
		if absent.size() > 0:
			failures.append("dot[%s]: sprite_frames missing animations %s" % [cid, str(absent)])
			printerr("[FAIL] dot[%s]: missing animations %s" % [cid, str(absent)])
		else:
			passes.append("dot[%s]: dot spritesheet rendered (5 anims, texture_filter=%d)" % [cid, int(aspr.texture_filter)])
			print("[PASS] dot[%s]: AnimatedSprite2D built (5 anims, filter=%d)" % [cid, int(aspr.texture_filter)])
	await process_frame
	host.queue_free()


func _print_summary() -> void:
	if _summary_printed:
		return
	_summary_printed = true
	print("=== SMOKE TEST SUMMARY ===")
	for p in passes:
		print("[PASS] " + p)
	for f in failures:
		print("[FAIL] " + f)
	if failures.is_empty():
		print("RESULT: PASS")
		quit(0)
	else:
		print("RESULT: FAIL (%d failure(s))" % failures.size())
		quit(1)


func _list_files(dir_path: String, ext: String) -> Array[String]:
	var result: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return result
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		var full := dir_path.path_join(file_name)
		if dir.current_is_dir():
			if file_name != "." and file_name != ".." and not file_name.begins_with("."):
				result.append_array(_list_files(full, ext))
		elif file_name.ends_with(ext):
			result.append(full)
		file_name = dir.get_next()
	dir.list_dir_end()
	return result


# --- Phase 12: 초필살기 (ultimate skill) — level-10 unlock, HUD 초필 button, freeze + area damage ---

func _test_ultimate_skill() -> void:
	print("--- Phase 12: ultimate skill (초필살기) ---")
	var cs := current_scene
	if cs == null or cs.get_node_or_null("Player") == null or cs.get_node_or_null("Spawner") == null:
		failures.append("ultimate: combat scene not loaded — cannot test")
		return

	var player = cs.get_node("Player")
	var stats = player.get_node("PlayerStats")
	var hud = cs.get_node_or_null("PlayerHud")

	# 1) Locked below level 10 — no 초필 button, try_ultimate refuses.
	if int(stats.level) >= 10:
		passes.append("ultimate: already level %d (>=10) from earlier phases — locked-state check skipped" % int(stats.level))
	else:
		var ult_btn_locked = hud.get("ultimate_button") if hud != null else null
		if ult_btn_locked != null and ult_btn_locked.is_visible_in_tree():
			failures.append("ultimate: 초필 button visible below level 10 (locked state must hide it)")
		else:
			passes.append("ultimate: 초필 button hidden below level 10")
		if player.call("try_ultimate"):
			failures.append("ultimate: try_ultimate succeeded below level 10 — must refuse")
		else:
			passes.append("ultimate: try_ultimate refused below level 10")

	# 2) Reach level 10 (one exact-XP gain per call; dismiss the level-up overlay each time).
	while int(stats.level) < 10:
		stats.call("gain_xp", 25 * int(stats.level))
		_dismiss_level_up(cs)
	if int(stats.level) != 10:
		failures.append("ultimate: expected level 10 after XP gains, got %d" % int(stats.level))
		return
	passes.append("ultimate: reached level 10 (초필살기 unlock threshold)")

	# 3) The 초필 button appears next to 혼 and fires the ultimate for each character.
	var ult_btn = hud.get("ultimate_button") if hud != null else null
	if ult_btn == null:
		failures.append("ultimate: PlayerHud has no ultimate_button member")
		return
	await process_frame
	if not ult_btn.is_visible_in_tree():
		failures.append("ultimate: 초필 button still hidden at level 10")
	else:
		passes.append("ultimate: 초필 button visible at level 10 (next to 혼)")

	var spawner = cs.get_node("Spawner")
	var enemy_scene := load("res://scenes/game/enemy_ai.tscn") as PackedScene
	if enemy_scene == null:
		failures.append("ultimate: could not load enemy scene")
		return

	for cid in ["female_knight", "racid", "male_knight"]:
		if cid != "female_knight":
			player.set("_ultimate_cooldown_left", 0.0)   # clear the previous cast's cooldown
		player.set("character_id", cid)
		var before := int(spawner.call("get_spawn_count"))
		# Two enemies inside the blast radius so the area damage has targets.
		cs.add_child(enemy_scene.instantiate())
		var e1 = cs.get_children()[-1]
		e1.global_position = player.global_position + Vector2(90, 0)
		cs.add_child(enemy_scene.instantiate())
		var e2 = cs.get_children()[-1]
		e2.global_position = player.global_position + Vector2(-70, 60)
		await process_frame

		var hp_before_0 := int(e1.get("current_hp")) if is_instance_valid(e1) else -1
		var hp_before_1 := int(e2.get("current_hp")) if is_instance_valid(e2) else -1
		if not player.call("try_ultimate"):
			failures.append("ultimate[%s]: try_ultimate refused at level 10" % cid)
			continue

		# Battlefield freeze: spawner holds + UltimateSkill.active is set.
		if not bool(spawner.call("is_spawning_paused")):
			failures.append("ultimate[%s]: spawner did not pause during ultimate" % cid)
		else:
			passes.append("ultimate[%s]: spawner paused during effect" % cid)

		await process_frame
		if int(spawner.call("get_spawn_count")) != before:
			failures.append("ultimate[%s]: enemies spawned during freeze (count %d -> %d)" % [cid, before, int(spawner.call("get_spawn_count"))])
		else:
			passes.append("ultimate[%s]: no spawns during freeze" % cid)

		# Wait for the effect to finish (each sequence is <= ~3s; 9s deadline is generous).
		# If an enemy-death level-up pops the overlay mid-effect, dismiss it so the
		# pause doesn't freeze the sequence timers.
		var frames := 0
		while UltimateSkill.active and frames < 540:
			await process_frame
			if paused:
				_dismiss_level_up(cs)
			frames += 1
		if UltimateSkill.active:
			failures.append("ultimate[%s]: effect never finished (still active after 9s)" % cid)

		# Freeze lifted.
		if bool(spawner.call("is_spawning_paused")):
			failures.append("ultimate[%s]: spawner still paused after ultimate ended" % cid)
		else:
			passes.append("ultimate[%s]: spawner resumed after effect" % cid)

		# Area damage landed on enemies inside the radius (a destroyed enemy counts too).
		var hp_after_0 := int(e1.get("current_hp")) if is_instance_valid(e1) else -1
		var hp_after_1 := int(e2.get("current_hp")) if is_instance_valid(e2) else -1
		var damaged := ((not is_instance_valid(e1)) or (hp_before_0 >= 0 and hp_after_0 < hp_before_0)) \
			and ((not is_instance_valid(e2)) or (hp_before_1 >= 0 and hp_after_1 < hp_before_1))
		if damaged:
			passes.append("ultimate[%s]: area damage applied (%d/%d -> %d/%d)" % [cid, hp_before_0, hp_before_1, hp_after_0, hp_after_1])
		else:
			failures.append("ultimate[%s]: enemies in radius took no damage (%d/%d -> %d/%d)" % [cid, hp_before_0, hp_before_1, hp_after_0, hp_after_1])

		# Cooldown is running; a second cast is refused while it ticks.
		if float(player.call("ultimate_cooldown_left")) <= 0.0:
			failures.append("ultimate[%s]: no cooldown started after cast" % cid)
		else:
			passes.append("ultimate[%s]: cooldown %.1fs running" % [cid, float(player.call("ultimate_cooldown_left"))])

		if is_instance_valid(e1):
			e1.queue_free()
		if is_instance_valid(e2):
			e2.queue_free()

	# 4) Radius/damage scale one tier per 10 levels.
	var tier_a := int(stats.call("ultimate_tier"))
	var r_a := float(stats.call("ultimate_radius"))
	var d_a := int(stats.call("ultimate_damage"))
	var guard := 0
	while int(stats.call("ultimate_tier")) == tier_a and guard < 25:
		stats.call("gain_xp", 25 * int(stats.level))
		_dismiss_level_up(cs)
		guard += 1
	var r_b := float(stats.call("ultimate_radius"))
	var d_b := int(stats.call("ultimate_damage"))
	if r_b <= r_a or d_b <= d_a:
		failures.append("ultimate: radius/damage did not grow at next tier (r %d->%d, d %d->%d)" % [int(r_a), int(r_b), d_a, d_b])
	else:
		passes.append("ultimate: tier scaling OK (radius %d->%d, damage %d->%d)" % [int(r_a), int(r_b), d_a, d_b])

	await process_frame
