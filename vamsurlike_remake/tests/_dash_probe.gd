extends SceneTree
## TEMPORARY probe — dash button input behavior (rapid taps + hit-testing).
var _start_ms := 0
const WATCHDOG_MS := 30000

func _initialize() -> void:
	_start_ms = Time.get_ticks_msec()
	print("=== DASH PROBE START ===")
	_run()

func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() - _start_ms > WATCHDOG_MS:
		print("[FAIL] watchdog timeout")
		quit(1)
	return false

func _run() -> void:
	await _ensure_autoloads()
	if current_scene == null and has_method("set_current_scene"):
		var container := Node.new()
		container.name = "DashProbeRoot"
		root.add_child(container)
		call("set_current_scene", container)
	await process_frame
	var menu := (load("res://scenes/ui/main_menu.tscn") as PackedScene).instantiate()
	root.add_child(menu)
	await process_frame
	menu._on_start_pressed()
	await process_frame; await process_frame; await process_frame
	var cs := current_scene
	if cs == null:
		print("[FAIL] no combat scene after start press"); quit(1); return
	var pick := _find_card_button(cs)
	pick.emit_signal("pressed")
	await process_frame; await process_frame; await process_frame
	cs = current_scene
	if cs == null or not cs.name.to_lower().contains("combat"):
		print("[FAIL] combat scene missing after character pick (%s)" % str(cs)); quit(1); return
	await process_frame; await process_frame
	var player := cs.get_node_or_null("Player") as PlayerController
	if player == null:
		print("[FAIL] no Player node"); quit(1); return
	var stats := player.player_stats as PlayerStats
	print("[info] dash skill level before: %d" % (0 if stats == null else stats.get_skill_level("dash")))
	if stats != null:
		stats.add_skill_level("dash")
	await process_frame; await process_frame
	var hud := cs.get_node_or_null("PlayerHud")
	if hud == null:
		print("[FAIL] no PlayerHud node"); quit(1); return
	# Dynamic access (same pattern as smoke_test.gd) — avoids static member resolution on custom classes in the probe.
	var btn = hud.get("dash_button")
	if btn == null or not is_instance_valid(btn as Object):
		print("[FAIL] dash button missing from HUD (level=%d, visible=false)" % [0 if stats == null else stats.get_skill_level("dash")]); quit(1); return
	print("[info] dash button visible=%s rect=%s size=%s mouse_filter=%d" % [str(btn.is_visible_in_tree()), str(btn.get_global_rect()), str(btn.size), btn.mouse_filter])
	# Which controls contain the button's center point? (topmost = last in tree order among those that cover it)
	var center: Vector2 = btn.get_global_rect().get_center()
	print("[info] button center: %s" % str(center))
	var covering := []
	for node in cs.find_children("*", "Control", true, false):
		if not is_instance_valid(node) or not node.is_visible_in_tree():
			continue
		var r := (node as Control).get_global_rect()
		if r.has_point(center) and (node as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE:
			covering.append("%s(%s,mf=%d)" % [node.get_path(), node.get_class(), (node as Control).mouse_filter])
	print("[info] controls covering button center: %s" % str(covering))
	# Rapid tap test — 5 presses spaced ~40ms apart via direct pressed emit (same path as real input).
	var pressed_count := [0]
	var dash_started := [0]
	var prev_dashing := false
	btn.pressed.connect(func(): pressed_count[0] += 1)
	for i in range(5):
		btn.emit_signal("pressed")
		await process_frame; await process_frame
		if player != null and is_instance_valid(player):
			var d := bool(player.get("_dashing")) if player.has_method("try_dash") else false
			if d and not prev_dashing:
				dash_started[0] += 1
			prev_dashing = d
	print("[info] rapid taps: pressed signals=%d dash starts so far=%d (5 taps)" % [pressed_count[0], dash_started[0]])
	# Wait for the cooldown to expire — a queued tap should fire automatically.
	var deadline := Time.get_ticks_msec() + 15000
	var saw_second_dash := false
	while Time.get_ticks_msec() < deadline:
		await process_frame; await process_frame
		if player != null and is_instance_valid(player):
			var d := bool(player.get("_dashing")) if player.has_method("try_dash") else false
			if d and not prev_dashing:
				dash_started[0] += 1
				saw_second_dash = true
			prev_dashing = d
	print("[info] after cooldown: dash starts total=%d (expect >=2 with queue fix), second auto-fire=%s" % [dash_started[0], str(saw_second_dash)])
	await process_frame; await process_frame
	quit(0)

func _find_card_button(node: Node) -> Button:
	if node is Button and not (node as Button).text.to_lower().contains("start"):
		return node as Button
	for child in node.get_children():
		var r := _find_card_button(child)
		if r != null: return r
	return null

func _ensure_autoloads() -> void:
	var needed := {"GameManager": "res://scripts/autoload/game_manager.gd", "SaveManager": "res://scripts/autoload/save_manager.gd", "PoolManager": "res://scripts/autoload/pool_manager.gd"}
	for name in needed:
		if root.get_node_or_null(name) != null: continue
		var script := load(needed[name])
		if script == null: print("[FAIL] autoload %s failed to load" % name); continue
		var node := Node.new(); node.name = name; node.set_script(script); root.add_child(node)
	await process_frame
