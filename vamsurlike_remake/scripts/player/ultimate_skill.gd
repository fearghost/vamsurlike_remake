class_name UltimateSkill
extends Node2D

# Per-character ULTIMATE skill (초필살기) — unlocked automatically at level 10 and fired from
# its own HUD button (초필) next to 혼, exactly like the dash skill.
#
# While an effect plays, `UltimateSkill.active` freezes the whole battlefield:
#   - Spawner holds new spawns (_process / _on_spawn_timer_timeout guards),
#   - spawned enemies hold still (EnemyAI._physics_process guard),
#   - the player holds position (PlayerController._physics_process guard).
# When the sequence climaxes, every enemy inside `radius` takes `damage` once, then the
# freeze lifts and the game resumes. Radius and damage grow one tier per 10 player levels
# (see PlayerStats.ultimate_radius / ultimate_damage).
#
# Sequences (all effects are drawn with code — no external assets):
#   이올린  블리자드 스톰  : sword raised → sparkles ripple out to the radius → snap back
#                            inward → burst outward and explode → area damage.
#   라시드  설화 난영참    : rises slightly → ~10 giant sword-qi scatter across the radius →
#                            each impact freezes into an ice chunk → chunks explode →
#                            area damage → lands.
#   스타이너 아수라파천무  : sword raised → fire pillars erupt sequentially over every enemy
#                            in range → a screen-splitting slash → area damage.

const IOLIN_SPARKLES := 26
const RACID_QI_COUNT := 10
const STYNER_PILLAR_MAX := 18

static var active := false   # true while any ultimate effect is playing (battlefield freeze)
# Generation of the instance that currently owns `active`. queue_free() is deferred, so a
# finished ultimate's _exit_tree can fire AFTER a new cast has started — without this, the
# stale teardown would lift the new ultimate's freeze early. Each instance only clears
# `active` if it is still the newest generation.
static var _active_generation := -1

var character_id := "female_knight"
var _generation := -1   # set in _ready(); compared against UltimateSkill._active_generation in _exit_tree
var _setup_origin := Vector2.ZERO   # world position handed to setup(); applied in _ready (see below)
var radius := 260.0
var damage := 50
var _player: Node2D = null
var _sword_arm: Node2D = null
var _sword_arm_rest := 0.0
var _sparkles: Array[Node2D] = []


func setup(char_id: String, origin: Vector2, ult_radius: float, ult_damage: int, player: Node2D) -> void:
	character_id = char_id
	# global_position is deliberately NOT written here: the node is outside the tree at
	# setup time and gets parented under the player afterwards, so a pre-add global write
	# would be misread as a local offset (effect lands at ~2x the player position).
	# _ready applies it once the node is really in the tree.
	_setup_origin = origin
	radius = ult_radius
	damage = ult_damage
	_player = player


func _ready() -> void:
	# Claim ownership of the freeze flag; older instances' deferred teardowns then skip it.
	_generation = UltimateSkill._active_generation + 1
	UltimateSkill._active_generation = _generation
	active = true
	global_position = _setup_origin   # in-tree now → correct world placement under the player
	z_index = 60
	if _player != null and is_instance_valid(_player):
		_sword_arm = _find_sword_arm()
		if _sword_arm != null:
			_sword_arm_rest = _sword_arm.rotation
	match character_id:
		"racid":
			_play_racid()
		"male_knight":
			_play_styner()
		_:
			_play_iolin()


func _exit_tree() -> void:
	# Safety net: if the effect node is torn down mid-sequence (scene change, game over),
	# never leave the battlefield frozen. Generation-guarded: a stale instance being freed
	# after a newer cast has started must NOT lift the new ultimate's freeze.
	if _generation == UltimateSkill._active_generation:
		active = false


# --- 이올린 — 블리자드 스톰 (Blizzard Storm) --------------------------------------

func _play_iolin() -> void:
	_raise_sword(0.28)
	_after(0.30, _iolin_sparkle_outward)          # 반짝임이 원형으로 범위까지 퍼져나감
	_after(1.25, _iolin_sparkle_converge)         # 다시 빠르게 모여들었다가
	_after(1.60, _iolin_sparkle_burst)            # 다시 퍼져 나가며
	_after(1.94, _iolin_explosion)                # 폭발 + 범위 내 적 전체 데미지
	_after(2.20, _lower_sword)
	_after(2.60, _finish)


func _raise_sword(duration: float) -> void:
	if _sword_arm == null or not is_instance_valid(_sword_arm):
		return
	var tw := create_tween()
	tw.tween_property(_sword_arm, "rotation", -PI * 0.5, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _lower_sword() -> void:
	if _sword_arm == null or not is_instance_valid(_sword_arm):
		return
	var tw := create_tween()
	tw.tween_property(_sword_arm, "rotation", _sword_arm_rest, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)


func _iolin_sparkle_outward() -> void:
	# Sparkles ripple from the sword out to the ultimate radius, then fade at the rim.
	for i in range(IOLIN_SPARKLES):
		var dir := Vector2.RIGHT.rotated(TAU * float(i) / float(IOLIN_SPARKLES) + randf_range(-0.12, 0.12))
		var s := _make_sparkle(dir * 14.0, Color(0.75, 0.92, 1.0, 0.95), randf_range(3.0, 6.0))
		_sparkles.append(s)
		var tw := s.create_tween()
		tw.tween_property(s, "position", dir * radius, 0.85).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(s, "modulate:a", 0.25, 0.85)


func _iolin_sparkle_converge() -> void:
	# The spread-out sparkles snap back toward the sword quickly.
	for s in _sparkles:
		if not is_instance_valid(s):
			continue
		var tw := s.create_tween()
		tw.tween_property(s, "position", Vector2.ZERO, 0.30).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(s, "modulate:a", 1.0, 0.30)


func _iolin_sparkle_burst() -> void:
	# ...and burst outward again, faster, right before the explosion lands.
	for s in _sparkles:
		if not is_instance_valid(s):
			continue
		var dir: Vector2 = s.position
		if dir.length_squared() < 1.0:
			dir = Vector2.RIGHT.rotated(randf() * TAU)
		dir = dir.normalized()
		var tw := s.create_tween()
		tw.tween_property(s, "position", dir * (radius + 30.0), 0.34).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(s, "modulate:a", 0.0, 0.34)


func _iolin_explosion() -> void:
	# Blizzard burst: expanding frost rings + a flash, then area damage on everything in range.
	_damage_area()
	var flash := Polygon2D.new()
	flash.polygon = _circle_points(20.0)
	flash.color = Color(0.85, 0.95, 1.0, 0.9)
	add_child(flash)
	var ftw := flash.create_tween()
	ftw.tween_property(flash, "scale", Vector2.ONE * (radius / 20.0), 0.30).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	ftw.parallel().tween_property(flash, "modulate:a", 0.0, 0.30)
	ftw.tween_callback(flash.queue_free)
	var waves := [
		[Color(0.55, 0.85, 1.0, 0.9), 1.0],
		[Color(0.85, 0.95, 1.0, 0.7), 0.72],
	]
	for w in waves:
		var col: Color = w[0]
		var target_scale: float = w[1]
		var ring := _make_ring(col, 4.0)
		ring.scale = Vector2.ONE * 0.08
		var rtw := ring.create_tween()
		rtw.tween_property(ring, "scale", Vector2.ONE * target_scale, 0.38).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		rtw.parallel().tween_property(ring, "modulate:a", 0.0, 0.38)
		rtw.tween_callback(ring.queue_free)
	for s in _sparkles:
		if is_instance_valid(s):
			s.queue_free()
	_sparkles.clear()


# --- 라시드 — 설화 난영참 (Sulhwa Nan-yeongam) -------------------------------------

func _play_racid() -> void:
	if _player == null or not is_instance_valid(_player):
		_finish()
		return
	# 캐릭터가 공중으로 살짝 떠오르며 시작.
	var lift := create_tween()
	lift.tween_property(_player, "global_position:y", _player.global_position.y - 16.0, 0.30).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	# 범위에 내 약 10개의 거대한 검기를 순차적으로 흩뿌린다.
	for i in range(RACID_QI_COUNT):
		var target_local := _random_point_in_radius()
		_after(0.35 + float(i) * 0.11, _racid_launch_sword_qi.bind(target_local))
	# 마지막 검기 착지 → 얼음 폭발 + 데미지 → 착륙 → 재개.
	var last_landing := 0.35 + float(RACID_QI_COUNT - 1) * 0.11 + 0.22
	_after(last_landing + 0.18, _racid_ice_pulse)
	_after(last_landing + 0.43, _racid_ice_explode)
	_after(last_landing + 0.80, func() -> void:
		var land := create_tween()
		land.tween_property(_player, "global_position:y", _player.global_position.y + 16.0, 0.35).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT))
	_after(last_landing + 1.15, _finish)


func _racid_launch_sword_qi(target_local: Vector2) -> void:
	# 기본 공격과 같은 형태의 거대한 검기를 발사 → 충돌 지점에서 얼음 덩어리로 변경.
	var dir := target_local
	if dir.length() < 1.0:
		dir = Vector2.RIGHT
	var flight := _make_giant_qi()
	add_child(flight)
	flight.rotation = dir.angle()
	var tw := flight.create_tween()
	tw.tween_property(flight, "position", target_local, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		flight.queue_free()
		_racid_spawn_ice(target_local))


func _make_giant_qi() -> Node2D:
	# A much larger copy of the default sword-qi silhouette (tapered blade + tip).
	var qi := Node2D.new()
	var blade := Polygon2D.new()
	blade.polygon = PackedVector2Array([Vector2(-30, -9), Vector2(46, -5), Vector2(78, 0), Vector2(46, 5), Vector2(-30, 9)])
	blade.color = Color(0.80, 0.92, 1.0, 0.95)
	qi.add_child(blade)
	var core := Polygon2D.new()
	core.polygon = PackedVector2Array([Vector2(-24, -3), Vector2(50, -1.5), Vector2(70, 0), Vector2(50, 1.5), Vector2(-24, 3)])
	core.color = Color(1, 1, 1, 0.9)
	qi.add_child(core)
	return qi


func _racid_spawn_ice(local_pos: Vector2) -> void:
	# 검기가 충돌한 영역에서 거대한 얼음 덩어리로 변경.
	var ice := Node2D.new()
	ice.position = local_pos
	ice.set_meta("ult_ice", true)
	var chunk := Polygon2D.new()
	chunk.polygon = _jagged_polygon(9, randf_range(26.0, 38.0), 0.62)
	chunk.color = Color(0.62, 0.85, 1.0, 0.92)
	ice.add_child(chunk)
	var inner := Polygon2D.new()
	inner.polygon = _jagged_polygon(7, randf_range(12.0, 18.0), 0.55)
	inner.color = Color(0.88, 0.97, 1.0, 0.85)
	ice.add_child(inner)
	add_child(ice)
	var tw := ice.create_tween()
	tw.tween_property(ice, "scale", Vector2.ONE, 0.14).from(Vector2.ZERO).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _racid_ice_pulse() -> void:
	# 얼음들이 떨며 폭발을 예고한다.
	for c in get_children():
		if c is Node2D and c.has_meta("ult_ice") and is_instance_valid(c):
			var tw := (c as Node2D).create_tween()
			tw.tween_property(c, "scale", Vector2.ONE * 1.15, 0.12).set_trans(Tween.TRANS_SINE)
			tw.tween_property(c, "scale", Vector2.ONE * 0.95, 0.12).set_trans(Tween.TRANS_SINE)


func _racid_ice_explode() -> void:
	# 얼음 폭발 → 범위 전체 데미지.
	_damage_area()
	for c in get_children():
		if c is Node2D and c.has_meta("ult_ice") and is_instance_valid(c):
			var ice := c as Node2D
			var pos := ice.position
			ice.set_meta("ult_ice", false)
			for sh in range(5):
				var shard := Polygon2D.new()
				shard.polygon = PackedVector2Array([Vector2(-6, -4), Vector2(7, -2), Vector2(2, 6)])
				shard.color = Color(0.75, 0.92, 1.0, 0.9)
				shard.position = pos
				add_child(shard)
				var dir := Vector2.RIGHT.rotated(TAU * float(sh) / 5.0 + randf_range(-0.3, 0.3))
				var tw := shard.create_tween()
				tw.tween_property(shard, "position", pos + dir * randf_range(40.0, 90.0), 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
				tw.parallel().tween_property(shard, "modulate:a", 0.0, 0.4)
				tw.parallel().tween_property(shard, "rotation", randf_range(-3.0, 3.0), 0.4)
				tw.tween_callback(shard.queue_free)
			ice.queue_free()


# --- 스타이너 — 아수라파천무 (Asura Heaven-Splitting Strike) ------------------------

func _play_styner() -> void:
	# 캐릭터가 검을 위로 들면...
	_raise_sword(0.25)
	# ...범위 내 모든 적 각각의 위로 불기둥이 순차적으로 솟구쳐 오름.
	_after(0.38, _styner_pillars)
	# 이 후 화면 전체를 반으로 가르는 검격 이펙트 → 영역 전체 데미지 → 재개.
	_after(1.85, _styner_screen_slash)
	_after(2.10, _damage_area)
	_after(2.55, _lower_sword)
	_after(2.90, _finish)


func _styner_pillars() -> void:
	var origin := global_position
	var targets: Array = []
	for e in get_tree().get_nodes_in_group("enemies"):
		if e is Node2D and is_instance_valid(e) and e.global_position.distance_to(origin) <= radius:
			targets.append(e)
	targets.sort_custom(func(a, b) -> bool: return a.global_position.distance_to(origin) < b.global_position.distance_to(origin))
	targets = targets.slice(0, STYNER_PILLAR_MAX)
	for i in range(targets.size()):
		var pos: Vector2 = targets[i].global_position
		_after(float(i) * 0.07, func() -> void: _styner_fire_pillar(pos))


## Flame-tongue silhouette for the fire pillar: rounded wide base at y=0,
## one bold side bulge per side (few notches read as licks at game scale —
## fine zigzags read as cracks), tip finished with a rounding arc that
## flicks sideways by `curl` instead of tapering to a needle point.
## Half-width w, height h. Base sits on the ground line; tip reaches y=-h.
func _flame_tongue_points(w: float, h: float, curl: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(-w, 0.0),
		Vector2(-w * 1.16, -h * 0.34),       # left bulge — widest, low
		Vector2(-w * 0.78, -h * 0.58),       # gentle waist
		Vector2(curl - w * 0.62, -h * 0.84), # tip approach (leans with curl)
		Vector2(curl - w * 0.30, -h * 0.96), # tip arc — left of apex
		Vector2(curl, -h),                    # apex
		Vector2(curl + w * 0.34, -h * 0.95), # tip arc — right of apex
		Vector2(curl + w * 0.66, -h * 0.82), # tip approach right
		Vector2(w * 0.82, -h * 0.54),        # gentle waist right
		Vector2(w * 1.12, -h * 0.30),        # right bulge — widest, low
		Vector2(w, 0.0),
	])


func _styner_fire_pillar(world_pos: Vector2) -> void:
	# Fire pillar: layered flame tongues surge up from a ground flash, flicker
	# while burning, then drift upward and die out with rising embers.
	var local := world_pos - global_position
	# Ground flash pop at the eruption point (root-level so the column's rise tween cannot squash it).
	var flash := Polygon2D.new()
	flash.polygon = _circle_points(10.0, 14)
	flash.color = Color(1.0, 0.95, 0.72, 0.9)
	flash.position = local + Vector2(0.0, 16.0)
	flash.scale = Vector2(1.3, 0.45)
	add_child(flash)
	var ftw := flash.create_tween()
	ftw.tween_property(flash, "scale", Vector2(2.3, 0.8), 0.13).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	ftw.parallel().tween_property(flash, "modulate:a", 0.0, 0.13)
	ftw.tween_callback(flash.queue_free)
	# Lingering heat pool on the ground under the column.
	var glow := Polygon2D.new()
	glow.polygon = _circle_points(13.0, 16)
	glow.color = Color(1.0, 0.45, 0.12, 0.4)
	glow.position = local + Vector2(0.0, 18.0)
	glow.scale = Vector2(1.5, 0.5)
	add_child(glow)
	var gtw := glow.create_tween()
	gtw.tween_property(glow, "modulate:a", 0.0, 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	gtw.tween_callback(glow.queue_free)
	# Flame column: dark orange outer tongues -> orange mid -> gold core -> white-hot base.
	var pillar := Node2D.new()
	pillar.position = local
	pillar.scale = Vector2(1.0, 0.05)
	var tongues := [
		# [x_offset, half_width, height, curl, color]
		[-7.0, 10.0, 64.0, -5.0, Color(0.95, 0.36, 0.10, 0.70)],
		[7.0, 10.0, 70.0, 5.0, Color(0.98, 0.42, 0.12, 0.72)],
		[0.0, 13.0, 78.0, 2.0, Color(1.0, 0.50, 0.14, 0.78)],
		[-4.0, 8.0, 56.0, -3.0, Color(1.0, 0.64, 0.18, 0.88)],
		[5.0, 7.5, 50.0, 4.0, Color(1.0, 0.66, 0.20, 0.88)],
		[0.0, 5.5, 40.0, 1.0, Color(1.0, 0.84, 0.36, 0.95)],
		[0.0, 7.0, 22.0, 0.0, Color(1.0, 0.95, 0.62, 0.95)],
	]
	for t in tongues:
		var tongue := Polygon2D.new()
		tongue.polygon = _flame_tongue_points(t[1], t[2], t[3])
		tongue.color = t[4]
		tongue.position = Vector2(t[0], 20.0)
		pillar.add_child(tongue)
		# Flicker: quick scale/rotation wobble so the column reads as living fire.
		var fw := tongue.create_tween().set_loops(2)
		fw.tween_property(tongue, "scale:y", randf_range(0.88, 1.10), 0.07).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		fw.tween_property(tongue, "scale:x", randf_range(0.90, 1.10), 0.07).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		fw.tween_property(tongue, "rotation", randf_range(-0.06, 0.06), 0.08).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	add_child(pillar)
	var tw := pillar.create_tween()
	tw.tween_property(pillar, "scale:y", 1.0, 0.16).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.28)
	# Die out: fade while drifting upward, like fire losing its fuel.
	tw.tween_property(pillar, "modulate:a", 0.0, 0.32).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(pillar, "position:y", local.y - 10.0, 0.32)
	tw.tween_callback(pillar.queue_free)
	# Embers: small sparks rising from the column (root-level, own fade).
	for i in range(4):
		var ember := Polygon2D.new()
		var s := randf_range(1.5, 3.0)
		ember.polygon = PackedVector2Array([Vector2(0.0, -s), Vector2(s * 0.6, 0.0), Vector2(0.0, s), Vector2(-s * 0.6, 0.0)])
		ember.color = Color(1.0, 0.72, 0.30, 0.9)
		ember.position = local + Vector2(randf_range(-10.0, 10.0), randf_range(-34.0, 8.0))
		add_child(ember)
		var rise := Vector2(randf_range(-8.0, 8.0), -randf_range(34.0, 56.0))
		var dur := randf_range(0.40, 0.60)
		var etw := ember.create_tween()
		etw.tween_property(ember, "position", ember.position + rise, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		etw.parallel().tween_property(ember, "modulate:a", 0.0, dur)
		etw.tween_callback(ember.queue_free)


func _styner_screen_slash() -> void:
	# 화면 전체를 반으로 가르는(검으로 자른 듯한) 이펙트.
	if get_viewport() == null:
		return
	var vp := get_viewport().get_visible_rect().size
	var angle := randf_range(-0.35, 0.35)
	var dir := Vector2.RIGHT.rotated(angle)
	var perp := dir.orthogonal()
	var half_len := vp.length()
	var slash := Node2D.new()
	slash.rotation = angle
	add_child(slash)
	# Two halves pulled apart by the cut + a bright blade line between them.
	for side in [-1.0, 1.0]:
		var half := Polygon2D.new()
		half.polygon = PackedVector2Array([
			Vector2(-half_len, 0), Vector2(half_len, 0),
			Vector2(half_len, float(side) * half_len), Vector2(-half_len, float(side) * half_len),
		])
		half.color = Color(0.05, 0.05, 0.08, 0.55) if side < 0.0 else Color(0.12, 0.10, 0.16, 0.55)
		slash.add_child(half)
		var tw := half.create_tween()
		tw.tween_property(half, "position", perp * side * 26.0, 0.30).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(half, "modulate:a", 0.0, 0.42)
		tw.tween_callback(half.queue_free)
	var line := Polygon2D.new()
	line.polygon = PackedVector2Array([Vector2(-half_len, -5), Vector2(half_len, -2), Vector2(half_len, 2), Vector2(-half_len, 5)])
	line.color = Color(1.0, 0.98, 0.9, 0.95)
	slash.add_child(line)
	var ltw := line.create_tween()
	ltw.tween_property(line, "scale:y", 2.6, 0.12).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	ltw.parallel().tween_property(line, "modulate:a", 0.0, 0.30)
	ltw.tween_callback(line.queue_free)


# --- 공통 — 범위 데미지 / 헬퍼 ------------------------------------------------------

## Damage every enemy inside the radius once (called at each sequence's climax).
func _damage_area() -> void:
	for e in get_tree().get_nodes_in_group("enemies"):
		if e is Node2D and is_instance_valid(e) and e.global_position.distance_to(global_position) <= radius:
			if e.has_method("take_damage"):
				e.call("take_damage", damage)


func _finish() -> void:
	active = false
	queue_free()


func _after(seconds: float, callable: Callable) -> void:
	var t := get_tree().create_timer(seconds)
	t.timeout.connect(callable)
	# SceneTreeTimer is a RefCounted owned by the tree — it fires on its own; do NOT add_child it.


func _random_point_in_radius() -> Vector2:
	var a := randf() * TAU
	var r := radius * sqrt(randf()) * 0.92
	return Vector2.RIGHT.rotated(a) * r


func _make_sparkle(pos: Vector2, color: Color, size: float) -> Polygon2D:
	var s := Polygon2D.new()
	s.polygon = PackedVector2Array([Vector2(0, -size), Vector2(size * 0.4, 0), Vector2(0, size), Vector2(-size * 0.4, 0)])
	s.color = color
	s.position = pos
	add_child(s)
	return s


func _make_ring(color: Color, width: float) -> Polygon2D:
	var ring := Polygon2D.new()
	ring.polygon = _donut_points(1.0, 1.0 - width / maxf(radius, 1.0))
	ring.color = color
	add_child(ring)
	return ring


func _find_sword_arm() -> Node2D:
	if _player == null or not is_instance_valid(_player):
		return null
	var body := _player.find_child("Body", true, false)
	if body != null:
		var arm := body.find_child("SwordArm", true, false)
		if arm is Node2D:
			return arm
	return null


func _circle_points(radius_p: float, segments: int = 24) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(segments):
		pts.append(Vector2.RIGHT.rotated(TAU * float(i) / float(segments)) * radius_p)
	return pts


func _donut_points(outer: float, inner: float, segments: int = 40) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(segments):
		pts.append(Vector2.RIGHT.rotated(TAU * float(i) / float(segments)) * (outer * radius))
	for i in range(segments - 1, -1, -1):
		pts.append(Vector2.RIGHT.rotated(TAU * float(i) / float(segments)) * (inner * radius))
	return pts


func _jagged_polygon(sides: int, base_radius: float, jitter: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(sides):
		var a := TAU * float(i) / float(sides)
		var r := base_radius * randf_range(1.0 - jitter, 1.0 + jitter * 0.6)
		pts.append(Vector2.RIGHT.rotated(a) * r)
	return pts