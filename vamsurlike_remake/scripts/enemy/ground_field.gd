class_name GroundField
extends Node2D


## Transient AoE ground field dropped by a mage enemy - fire/ice/lightning.
## Lays down at the player's position for `duration` seconds; standing inside deals DoT damage per tick.
## Fades out over the last FADE_TIME seconds of life and then frees itself.
## Visuals are element-specific: fire flickers with rising embers, ice shows slowly rotating crystals,
## lightning crackles with jagged bolts that regenerate every ~0.12s.

const FADE_TIME := 0.6           # visual fade-out window at the end of life (seconds)
const TICK_INTERVAL := 0.6       # DoT tick cadence while active (seconds)
const BOLT_REGEN := 0.12         # lightning bolt regeneration interval (seconds)

@export var element: String = "fire"        # "fire" | "ice" | "lightning"
@export var radius: float = 90.0             # field radius in px
@export var duration: float = 3.5            # active lifetime (seconds) - DoT ticks only while this elapses
@export var tick_damage: int = 10            # damage per tick (<= 0 disables DoT - visual-only sub-field)
var damage_radius: float = -1.0               # if > 0, hit check uses this instead of radius (cluster owner field)

var _elapsed := 0.0
var _tick_timer := 0.0
var _freed := false

# animation handles (rebuilt in _build())
var _glow: Polygon2D = null
var _disc: Polygon2D = null
var _rim: Polygon2D = null
var _core: Polygon2D = null
var _flames: Array[Polygon2D] = []      # fire lobes (children of a rotating ring)
var _flame_phases: Array[float] = []
var _flame_speeds: Array[float] = []
var _flame_ring: Node2D = null
var _embers: Array[Polygon2D] = []       # rising ember dots (fire only)
var _ember_speeds: Array[float] = []
var _shards: Array[Polygon2D] = []        # ice crystals (children of a rotating ring)
var _shard_phases: Array[float] = []
var _shard_ring: Node2D = null
var _bolts: Array[Line2D] = []           # lightning jagged bolts
var _bolt_angles: Array[float] = []
var _bolt_timer := 0.0


func setup(p_element: String, p_radius: float, p_duration: float, p_damage: int) -> void:
	element = p_element
	radius = p_radius
	duration = p_duration
	tick_damage = p_damage
	_build()


func _ready() -> void:
	if get_child_count() > 0:
		return   # already built by setup() - do not duplicate
	_build()


# --- visuals -----------------------------------------------------------------------

func _annulus(r_out: float, r_in: float, segments: int = 28) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(segments + 1):
		var a := TAU * (float(i) / float(segments))
		pts.append(Vector2(cos(a) * r_out, sin(a) * r_out))
	for i in range(segments, -1, -1):
		var a := TAU * (float(i) / float(segments))
		pts.append(Vector2(cos(a) * r_in, sin(a) * r_in))
	return pts


func _disc_poly(r: float, segments: int = 28) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(segments + 1):
		var a := TAU * (float(i) / float(segments))
		pts.append(Vector2(cos(a) * r, sin(a) * r))
	return pts


func _triangle_poly(tip: Vector2, base_left: Vector2, base_right: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.append(tip)
	pts.append(base_left)
	pts.append(base_right)
	return pts


func _build() -> void:
	if get_child_count() > 0:
		for child in get_children():
			remove_child(child)
			child.free()
	_flames.clear()
	_flame_phases.clear()
	_flame_speeds.clear()
	_embers.clear()
	_ember_speeds.clear()
	_shards.clear()
	_shard_phases.clear()
	_bolts.clear()
	_bolt_angles.clear()
	var palette := _palette()

	# Soft outer glow - large translucent disc reads as the field's aura
	_glow = Polygon2D.new()
	_glow.polygon = _annulus(radius * 1.15, radius * 0.55)
	_glow.color = Color(palette[0], palette[1], palette[2], 0.16)
	add_child(_glow)
	# Main disc - translucent fill of the element color
	_disc = Polygon2D.new()
	_disc.polygon = _annulus(radius * 0.92, radius * 0.30)
	_disc.color = Color(palette[0], palette[1], palette[2], 0.26)
	add_child(_disc)
	# Rim ring - bright outline that pulses while the field is active
	_rim = Polygon2D.new()
	_rim.polygon = _annulus(radius, radius * 0.82)
	_rim.color = Color(palette[0], palette[1], palette[2], 0.85)
	add_child(_rim)
	# Hot core - small bright center that breathes (lightning/ice read as "energy" here)
	_core = Polygon2D.new()
	_core.polygon = _annulus(radius * 0.30, radius * 0.10)
	_core.color = Color(palette[3], palette[4], palette[5], 0.55)
	add_child(_core)

	if element == "fire":
		_build_fire()
	elif element == "ice":
		_build_ice()
	else:
		_build_lightning()


func _build_fire() -> void:
	# Rotating ring of flame lobes - triangles pointing outward, pulsing/flickering in update
	_flame_ring = Node2D.new()
	add_child(_flame_ring)
	var count := 12
	for i in range(count):
		var a := TAU * (float(i) / float(count)) + randf() * 0.3
		var dist := radius * (0.45 + randf() * 0.35)
		var tip_dist := dist + radius * (0.30 + randf() * 0.25)
		var perp := Vector2(cos(a + PI / 2.0), sin(a + PI / 2.0))
		var base_half := radius * 0.10
		var tip := Vector2(cos(a) * tip_dist, sin(a) * tip_dist)
		var bl := Vector2(cos(a) * dist, sin(a) * dist) + perp * base_half
		var br := Vector2(cos(a) * dist, sin(a) * dist) - perp * base_half
		var flame := Polygon2D.new()
		flame.polygon = _triangle_poly(tip, bl, br)
		flame.color = Color(1.0, 0.55 + randf() * 0.25, 0.15, 0.75)
		var phase := randf() * TAU
		var speed := 8.0 + randf() * 6.0
		_flame_ring.add_child(flame)
		_flames.append(flame)
		_flame_phases.append(phase)
		_flame_speeds.append(speed)
	# Rising ember dots - small circles that drift upward and fade, then respawn near the center
	var ember_count := 6
	for i in range(ember_count):
		var ember := Polygon2D.new()
		ember.polygon = _disc_poly(radius * (0.05 + randf() * 0.04), 8)
		ember.color = Color(1.0, 0.75 + randf() * 0.2, 0.30, 0.9)
		var ang := randf() * TAU
		var rad := randf() * radius * 0.55
		ember.position = Vector2(cos(ang) * rad, sin(ang) * rad)
		add_child(ember)
		_embers.append(ember)
		_ember_speeds.append(28.0 + randf() * 26.0)


func _build_ice() -> void:
	# Slowly rotating ring of crystal shards - thin triangles pointing outward
	_shard_ring = Node2D.new()
	add_child(_shard_ring)
	var count := 10
	for i in range(count):
		var a := TAU * (float(i) / float(count)) + randf() * 0.25
		var dist := radius * (0.40 + randf() * 0.35)
		var tip_dist := dist + radius * (0.28 + randf() * 0.22)
		var perp := Vector2(cos(a + PI / 2.0), sin(a + PI / 2.0))
		var base_half := radius * 0.055
		var tip := Vector2(cos(a) * tip_dist, sin(a) * tip_dist)
		var bl := Vector2(cos(a) * dist, sin(a) * dist) + perp * base_half
		var br := Vector2(cos(a) * dist, sin(a) * dist) - perp * base_half
		var shard := Polygon2D.new()
		shard.polygon = _triangle_poly(tip, bl, br)
		shard.color = Color(0.72 + randf() * 0.20, 0.88 + randf() * 0.10, 1.00, 0.80)
		var phase := randf() * TAU
		_shard_ring.add_child(shard)
		_shards.append(shard)
		_shard_phases.append(phase)


func _build_lightning() -> void:
	var count := 4
	for i in range(count):
		var angle := randf() * TAU
		var bolt := Line2D.new()
		bolt.width = 3.0 + randf() * 1.5
		bolt.default_color = Color(1.00, 0.96, 0.55, 0.95)
		bolt.joint_mode = Line2D.LINE_JOINT_ROUND
		bolt.begin_cap_mode = Line2D.LINE_CAP_ROUND
		bolt.end_cap_mode = Line2D.LINE_CAP_ROUND
		add_child(bolt)
		_bolts.append(bolt)
		_bolt_angles.append(angle)
		_regenerate_bolt(i, bolt, angle)


func _regenerate_bolt(idx: int, bolt: Line2D, angle: float) -> void:
	var pts := PackedVector2Array()
	var segs := 5
	for i in range(segs + 1):
		var t := float(i) / float(segs)
		var dist := radius * (0.15 + 0.80 * t)
		var perp_offset := 0.0
		if i > 0 and i < segs:
			perp_offset = randf() * radius * 0.22 - radius * 0.11
		var perp := Vector2(cos(angle + PI / 2.0), sin(angle + PI / 2.0))
		var base := Vector2(cos(angle) * dist, sin(angle) * dist)
		pts.append(base + perp * perp_offset)
	bolt.points = pts


func _palette() -> Array:
	if element == "ice":
		return [0.55, 0.80, 1.00, 0.92, 0.97, 1.00]
	if element == "lightning":
		return [0.95, 0.85, 0.35, 1.00, 0.99, 0.80]
	# fire (default)
	return [1.00, 0.42, 0.12, 1.00, 0.92, 0.45]


# --- gameplay -----------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not is_inside_tree() or _freed:
		return
	var active := _elapsed < duration
	_elapsed += delta

	# DoT ticks only while the field is active (not fading out)
	if active:
		_tick_timer -= delta
		if _tick_timer <= 0.0:
			_tick_timer = TICK_INTERVAL
			_apply_dot()

	var t := Time.get_ticks_msec() / 1000.0
	if active:
		var s := 1.0 + 0.05 * sin(t * 6.0)   # gentle breathing pulse on the rim/core
		scale = Vector2(s, s)
		modulate = Color(1.0, 1.0, 1.0, 1.0)
		if element == "fire":
			_update_fire(delta, t)
		elif element == "ice":
			_update_ice(delta, t)
		else:
			_update_lightning(delta, t)
	elif _elapsed < duration + FADE_TIME:
		var over := -(duration - _elapsed)   # seconds since the field expired (0 at expiry)
		var fade := clampf(1.0 - over / FADE_TIME, 0.0, 1.0)
		modulate = Color(1.0, 1.0, 1.0, fade)
	if _elapsed >= duration + FADE_TIME:
		_freed = true
		queue_free()


func _update_fire(delta: float, t: float) -> void:
	# Rotating flame ring with per-lobe flicker (scale + alpha)
	if _flame_ring != null:
		_flame_ring.rotation += delta * 0.9
	for i in range(_flames.size()):
		var flame := _flames[i]
		if not is_instance_valid(flame):
			continue
		var phase := _flame_phases[i]
		var speed := _flame_speeds[i]
		var pulse := 0.75 + 0.45 * sin(t * speed + phase)
		flame.scale = Vector2(pulse, pulse * (1.15 + 0.35 * sin(t * speed * 1.7 + phase)))
		var c := flame.color
		c.a = clampf(0.55 + 0.40 * sin(t * speed * 2.3 + phase), 0.15, 1.0)
		flame.color = c
	# Rising embers - drift up and fade; respawn near the center when spent
	for i in range(_embers.size()):
		var ember := _embers[i]
		if not is_instance_valid(ember):
			continue
		var pos := ember.position
		pos = Vector2(pos.x, pos.y - _ember_speeds[i] * delta)
		ember.position = pos
		var c2 := ember.color
		c2.a = clampf(c2.a - delta * 0.9, 0.0, 1.0)
		ember.color = c2
		if c2.a <= 0.03:
			var ang := randf() * TAU
			var rad := randf() * radius * 0.55
			ember.position = Vector2(cos(ang) * rad, sin(ang) * rad + radius * 0.35)
			var c3 := ember.color
			c3.a = 0.9
			ember.color = c3
	# Disc/glow flicker - burning feel, not a steady wash
	if _disc != null:
		var dc := _disc.color
		dc.a = 0.20 + 0.10 * sin(t * 11.0) + 0.04 * sin(t * 23.0)
		_disc.color = dc
	if _glow != null:
		var gc := _glow.color
		gc.a = 0.13 + 0.07 * sin(t * 9.0 + 1.3)
		_glow.color = gc
	if _rim != null:
		var rc := _rim.color
		rc.a = 0.70 + 0.25 * sin(t * 13.0 + 2.1)
		_rim.color = rc
	if _core != null:
		var cc := _core.color
		cc.a = 0.45 + 0.25 * sin(t * 17.0)
		_core.color = cc


func _update_ice(delta: float, t: float) -> void:
	# Slowly rotating crystal ring with gentle per-shard breathing
	if _shard_ring != null:
		_shard_ring.rotation += delta * 0.35
	for i in range(_shards.size()):
		var shard := _shards[i]
		if not is_instance_valid(shard):
			continue
		var phase := _shard_phases[i]
		var pulse := 1.0 + 0.18 * sin(t * 2.4 + phase)
		shard.scale = Vector2(pulse, pulse)
		var c := shard.color
		c.a = 0.62 + 0.25 * sin(t * 1.8 + phase)
		shard.color = c
	# Slow gentle breathing on the field itself - cold and calm, not flickering
	if _disc != null:
		var dc := _disc.color
		dc.a = 0.24 + 0.06 * sin(t * 2.2)
		_disc.color = dc
	if _rim != null:
		var rc := _rim.color
		rc.a = 0.72 + 0.18 * sin(t * 1.6 + 0.7)
		_rim.color = rc
	if _core != null:
		var cc := _core.color
		cc.a = 0.42 + 0.18 * sin(t * 2.8 + 1.9)
		_core.color = cc
	if _glow != null:
		var gc := _glow.color
		gc.a = 0.14 + 0.05 * sin(t * 2.6 + 3.4)
		_glow.color = gc


func _update_lightning(delta: float, t: float) -> void:
	# Regenerate jagged bolts on a short timer - crackling feel
	_bolt_timer -= delta
	if _bolt_timer <= 0.0:
		_bolt_timer = BOLT_REGEN
		for i in range(_bolts.size()):
			var bolt := _bolts[i]
			if is_instance_valid(bolt):
				_regenerate_bolt(i, bolt, _bolt_angles[i] + randf() * 0.15 - 0.075)
	# Fast flashing core and rim - electric crackle
	if _core != null:
		var cc := _core.color
		cc.a = 0.45 + 0.40 * abs(sin(t * 24.0))
		_core.color = cc
	if _rim != null:
		var rc := _rim.color
		rc.a = 0.60 + 0.35 * abs(sin(t * 19.0 + 1.2))
		_rim.color = rc
	if _disc != null:
		var dc := _disc.color
		dc.a = 0.20 + 0.12 * abs(sin(t * 15.0 + 2.3))
		_disc.color = dc
	if _glow != null:
		var gc := _glow.color
		gc.a = 0.12 + 0.10 * abs(sin(t * 21.0 + 0.6))
		_glow.color = gc


func _apply_dot() -> void:
	if tick_damage <= 0:
		return
	var tree := get_tree()
	if tree == null:
		return
	var effective_radius := damage_radius if damage_radius > 0.0 else radius
	for p in tree.get_nodes_in_group("player"):
		if not is_instance_valid(p) or not (p is Node2D):
			continue
		var d := global_position.distance_to((p as Node2D).global_position)
		if d < effective_radius + 20.0:   # small forgiveness margin (player body ~40px wide, center-based check)
			var stats := p.get_node_or_null("PlayerStats")
			if stats != null and stats.has_method("take_damage"):
				stats.take_damage(tick_damage)
