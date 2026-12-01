extends SceneTree
## TEMPORARY probe — verifies the player Body rebuilds its directional appearance
## when horizontal movement direction flips (left vs right). Not part of CI gates;
## delete after verification.
## Run (CI): godot --headless --path . -s tests/_facing_probe.gd

var _failures: Array[String] = []
var _start_ms := 0
var _finished := false
const WATCHDOG_MS := 30000


func _initialize() -> void:
	_start_ms = Time.get_ticks_msec()
	print("=== FACING PROBE START (Godot %s) ===" % Engine.get_version_info().string)
	_run()


func _process(_delta: float) -> bool:
	if not _finished and Time.get_ticks_msec() - _start_ms > WATCHDOG_MS:
		_failures.append("watchdog timeout — probe did not finish in %d ms" % WATCHDOG_MS)
		_finish()
	return false


func _ensure_autoloads() -> void:
	var needed := {
		"GameManager": "res://scripts/autoload/game_manager.gd",
		"SaveManager": "res://scripts/autoload/save_manager.gd",
		"PoolManager": "res://scripts/autoload/pool_manager.gd",
	}
	for name in needed:
		if root.get_node_or_null(name) == null:
			var script := load(needed[name])
			if script != null:
				var node := Node.new()
				node.name = name
				node.set_script(script)
				root.add_child(node)
	await process_frame


func _run() -> void:
	await _ensure_autoloads()
	var scene := load("res://scenes/game/combat_demo.tscn") as PackedScene
	if scene == null:
		_failures.append("P0: cannot load combat_demo.tscn")
		_finish()
		return
	var cs := scene.instantiate()
	root.add_child(cs)
	if has_method("set_current_scene"):
		call("set_current_scene", cs)
	await process_frame
	await process_frame

	var player := cs.get_node_or_null("Player") as Node2D
	if player == null:
		_failures.append("P0: Player missing from combat scene")
		_finish()
		return
	var body := player.find_child("Body", true, false) as Node2D
	if body == null:
		_failures.append("P0: Body missing under Player (player built no figure?)")
		_finish()
		return
	var arm := body.find_child("SwordArm", true, false) as Node2D
	if arm == null:
		_failures.append("P0: SwordArm missing under Body (figure not built?) — children=%d" % body.get_child_count())
		_finish()
		return

	print("[F1] initial arm scale: %s | body child count: %d" % [str(arm.scale), body.get_child_count()])
	var init_id := arm.get_instance_id()

	# --- F2: drive LEFT movement → SwordArm must mirror (scale.x == -1) and be rebuilt ---
	player.set_input_direction(Vector2(-1, 0))
	await _settle(12)
	var body_ref: Variant = player.get("body_ref")
	var body_facing: int = int(player.get("body_facing"))
	print("[F2-DIAG] velocity=%s | current_direction=%s | body_ref null=%s valid=%s | body_facing=%d | pos=%s" % [str(player.get("velocity")), str(player.get("current_direction")), str(body_ref == null), str(is_instance_valid(body_ref) if body_ref != null else false), int(body_facing), str(player.global_position)])
	var arm_left := body.find_child("SwordArm", true, false) as Node2D
	if arm_left == null:
		_failures.append("F2: SwordArm missing after LEFT movement — rebuild never ran? (body children=%d)" % body.get_child_count())
	else:
		print("[F2] left-facing arm scale: %s | new id: %d (init %d, changed=%s)" % [str(arm_left.scale), arm_left.get_instance_id(), init_id, str(arm_left.get_instance_id() != init_id)])
		if absf(arm_left.scale.x - (-1.0)) > 0.01:
			_failures.append("F2: arm scale.x after LEFT movement = %s — expected -1 (mirrored left)" % str(arm_left.scale.x))
		if arm_left.get_instance_id() == init_id:
			_failures.append("F2: SwordArm node identity unchanged after LEFT movement — rebuild never ran")

	# --- F3: drive RIGHT movement → arm must mirror back (scale.x == +1) ---
	player.set_input_direction(Vector2(1, 0))
	await _settle(12)
	var arm_right := body.find_child("SwordArm", true, false) as Node2D
	if arm_right == null:
		_failures.append("F3: SwordArm missing after RIGHT movement — rebuild never ran? (body children=%d)" % body.get_child_count())
	else:
		print("[F3] right-facing arm scale: %s | new id: %d" % [str(arm_right.scale), arm_right.get_instance_id()])
		if absf(arm_right.scale.x - 1.0) > 0.01:
			_failures.append("F3: arm scale.x after RIGHT movement = %s — expected +1 (mirrored right)" % str(arm_right.scale.x))

	player.set_input_direction(Vector2.ZERO)
	await process_frame
	_finish()


func _settle(frames: int) -> void:
	var deadline := Time.get_ticks_msec() + 400
	var count := 0
	while count < frames and Time.get_ticks_msec() < deadline:
		await process_frame
		count += 1


func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _failures.is_empty():
		print("=== FACING PROBE RESULT: PASS ===")
	else:
		print("=== FACING PROBE RESULT: FAIL (%d) ===" % _failures.size())
		for f in _failures:
			printerr("[FACING FAIL] %s" % f)
	quit(1 if not _failures.is_empty() else 0)
