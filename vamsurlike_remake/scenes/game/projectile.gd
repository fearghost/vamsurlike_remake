class_name Projectile
extends Area2D


## A projectile fired by either the player or enemies.
## Uses PoolManager for object pooling when available.
## Straight flight: velocity is set once at launch and never adjusted afterwards —
## no homing, no steering; the shot travels in the direction it was fired.

@export var damage: int = 10
@export var speed: float = 400.0
@export var source_type: String = "player"  # "player" or "enemy"
## Max distance (px) this shot may travel from its spawn point before it
## self-destructs. 0 = unlimited (lifetime-only, legacy behavior). Set by the
## firing code — reset on every launch so a recycled/pooled instance never
## inherits a stale range from a previous owner.
@export var max_range: float = 0.0
## Color of the player-shot shockwave — set by the firing code to match the
## selected character basic color (armor). Ignored for enemy arrow shots.
@export var source_color: Color = Color(0.85, 0.72, 1.00, 1)
## Magical element for enemy shots — "fire" | "ice" | "lightning" | "" (arrow).
## Set by the firing code before launch; re-applied on every acquire via apply_source_style().
@export var element: String = ""

var velocity: Vector2 = Vector2.ZERO

# Max time a projectile may live before self-destructing. Missed shots used to
# fly forever and accumulate in the scene tree — dozens of live Area2Ds add
# physics cost every tick, which drags down FPS on mobile (stutter). 3s is
# far more than any shot needs (max engagement distance ~300px at 300-400px/s).
const LIFETIME: float = 3.0
var _lifetime: float = LIFETIME
var _traveled: float = 0.0


## Runs on EVERY tree entry (including re-acquire from the pool, where _ready
## does not re-run), so group membership always reflects live shots only.
func _enter_tree() -> void:
	add_to_group("projectiles")


func _ready() -> void:
	# Areas never participate in physical collision, so layer 0 is fine.
	collision_layer = 0

	apply_source_style()

	# Connect explicitly (guarded) instead of relying on the _on_body_entered
	# auto-connection: pooled projectiles are removed from and re-added to the
	# tree, which made the automatic connection unreliable — hits were lost.
	if not body_entered.is_connected(_handle_body_entered):
		body_entered.connect(_handle_body_entered as Callable)


## (Re)applies the vector-drawn visual and collision mask for the current
## source_type. Called after source_type changes — pooled projectiles are reused,
## and _ready only runs on first tree entry, so both must be re-applied every acquire.
func apply_source_style() -> void:
	# The scene legacy ColorRect is replaced by a vector-drawn visual per source type.
	var legacy := find_child("Sprite")
	if legacy != null:
		legacy.visible = false

	if source_type == "player":
		# Player shots only ever hit enemies (layer 2) — never the player itself.
		collision_mask = 2 | MapConfig.OBSTACLE_MASK
	else:
		# Enemy shots only ever hit the player (layer 1) — never other enemies.
		collision_mask = 1 | MapConfig.OBSTACLE_MASK

	var visual := get_node_or_null("Visual") as Node2D
	if visual == null:
		visual = Node2D.new()
		visual.name = "Visual"
		add_child(visual)
	for child in visual.get_children():
		visual.remove_child(child)
		child.free()

	if source_type == "player":
		_build_shockwave(visual)
	elif element != "":
		_build_element(visual, element)
	else:
		_build_arrow(visual)


## Sets the shockwave color (character basic color) and re-applies the visual.
func set_color(c: Color) -> void:
	source_color = c
	apply_source_style()


## Sword-swing shockwave profile (pointing +X): an expanding crescent of energy —
## nested arc bands ahead of the tip, like a sonic wave from a blade swing.
## Colored with source_color (the character basic color); enemy shots use _build_arrow instead.
func _arc_band(center: Vector2, r_out: float, r_in: float, spread: float, segments: int = 14) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(segments + 1):
		var a := lerpf(-spread, spread, float(i) / float(segments))
		pts.append(center + Vector2(cos(a) * r_out, sin(a) * r_out))
	for i in range(segments, -1, -1):
		var a := lerpf(-spread, spread, float(i) / float(segments))
		pts.append(center + Vector2(cos(a) * r_in, sin(a) * r_in))
	return pts


func _build_shockwave(parent: Node2D) -> void:
	var c := source_color
	# Center the crescent slightly behind the projectile origin so it opens toward
	# travel direction (+X after rotation) — like a wavefront sweeping ahead.
	var center := Vector2(-4.0, 0.0)
	# Outer halo — large translucent arc reads as the energy aura of the wavefront
	var outer := Polygon2D.new()
	outer.polygon = _arc_band(center, 22.0, 15.5, 1.25)
	outer.color = Color(c.r, c.g, c.b, 0.28)   # translucent aura of the wavefront
	parent.add_child(outer)
	# Mid band — the main body of the wavefront in the character basic color
	var mid := Polygon2D.new()
	mid.polygon = _arc_band(center, 18.5, 11.0, 1.05)
	mid.color = Color(c.r, c.g, c.b, 0.95)
	parent.add_child(mid)
	# Hot core — near-white inner band for the bright center of the wavefront
	var core := Polygon2D.new()
	core.polygon = _arc_band(center, 15.5, 12.0, 0.95)
	core.color = c.lightened(0.55)
	parent.add_child(core)


## Arrow profile (pointing +X): brown shaft, steel head, light fletching at the tail.
func _build_arrow(parent: Node2D) -> void:
	var shaft := Polygon2D.new()
	shaft.polygon = PackedVector2Array([
		Vector2(9, -1.3), Vector2(-7, -1.3), Vector2(-7, 1.3), Vector2(9, 1.3),
	])
	shaft.color = Color(0.45, 0.28, 0.15)   # brown shaft
	parent.add_child(shaft)
	var head := Polygon2D.new()
	head.polygon = PackedVector2Array([
		Vector2(14, 0), Vector2(8, -2.6), Vector2(8, 2.6),
	])
	head.color = Color(0.85, 0.87, 0.9)     # steel head
	parent.add_child(head)
	var fin_top := Polygon2D.new()
	fin_top.polygon = PackedVector2Array([
		Vector2(-7, -1.3), Vector2(-12, -4.6), Vector2(-10, 0),
	])
	fin_top.color = Color(0.9, 0.85, 0.75)   # light fletching
	parent.add_child(fin_top)
	var fin_bottom := Polygon2D.new()
	fin_bottom.polygon = PackedVector2Array([
		Vector2(-7, 1.3), Vector2(-12, 4.6), Vector2(-10, 0),
	])
	fin_bottom.color = Color(0.9, 0.85, 0.75)
	parent.add_child(fin_bottom)


## Sets the magical element and re-applies the visual — call this after changing
## `element` on a pooled instance so reused shots show the right shape.
func set_element(e: String) -> void:
	element = e
	apply_source_style()


## Magical element profile (pointing +X, ~15px long) — fire/ice/lightning instead of an arrow.
func _build_element(parent: Node2D, kind: String) -> void:
	if kind == "fire":
		# Flame teardrop — dark red outer shell, orange mid body, hot yellow core at the tip.
		var outer := Polygon2D.new()
		outer.polygon = PackedVector2Array([
			Vector2(15, 0), Vector2(3, -5.2), Vector2(-7, -3.4), Vector2(-10, 0), Vector2(-7, 3.4), Vector2(3, 5.2),
		])
		outer.color = Color(0.85, 0.22, 0.08, 1)   # deep red shell
		parent.add_child(outer)
		var mid := Polygon2D.new()
		mid.polygon = PackedVector2Array([
			Vector2(12, 0), Vector2(3, -3.6), Vector2(-5, -2.4), Vector2(-7.5, 0), Vector2(-5, 2.4), Vector2(3, 3.6),
		])
		mid.color = Color(1.00, 0.52, 0.10, 1)   # orange body
		parent.add_child(mid)
		var core := Polygon2D.new()
		core.polygon = PackedVector2Array([
			Vector2(10, 0), Vector2(3, -1.9), Vector2(-3, -1.5), Vector2(-4.5, 0), Vector2(-3, 1.5), Vector2(3, 1.9),
		])
		core.color = Color(1.00, 0.92, 0.45, 1)   # hot yellow core
		parent.add_child(core)
	elif kind == "ice":
		# Crystal shard — pale blue elongated diamond with a near-white inner facet.
		var outer := Polygon2D.new()
		outer.polygon = PackedVector2Array([
			Vector2(16, 0), Vector2(3, -3.8), Vector2(-9, -2.4), Vector2(-12, 0), Vector2(-9, 2.4), Vector2(3, 3.8),
		])
		outer.color = Color(0.55, 0.80, 1.00, 1)   # pale ice blue
		parent.add_child(outer)
		var core := Polygon2D.new()
		core.polygon = PackedVector2Array([
			Vector2(12, 0), Vector2(3, -1.9), Vector2(-6, -1.4), Vector2(-8, 0), Vector2(-6, 1.4), Vector2(3, 1.9),
		])
		core.color = Color(0.92, 0.97, 1.00, 1)   # near-white inner facet
		parent.add_child(core)
	elif kind == "lightning":
		# Jagged bolt — bright yellow zigzag with a white core trace.
		var outer := Polygon2D.new()
		outer.polygon = PackedVector2Array([
			Vector2(14, 0), Vector2(6, -1.9), Vector2(3, -5.8), Vector2(-1, -1.5), Vector2(-7, -4.4), Vector2(-4, 0),
			Vector2(-9, 3.9), Vector2(-2, 1.7), Vector2(2, 5.4), Vector2(5, 1.7),
		])
		outer.color = Color(1.00, 0.88, 0.25, 1)   # bright yellow bolt
		parent.add_child(outer)
		var core := Polygon2D.new()
		core.polygon = PackedVector2Array([
			Vector2(10, 0), Vector2(4, -1.1), Vector2(2, -3.6), Vector2(-1, -1.0), Vector2(-5, -2.8), Vector2(-3, 0),
			Vector2(-6, 2.4), Vector2(-1, 1.1), Vector2(1, 3.4), Vector2(3, 1.1),
		])
		core.color = Color(1.00, 0.99, 0.80, 1)   # white-hot core trace
		parent.add_child(core)
	else:
		# Unknown element — fall back to the arrow shape rather than a blank shot.
		_build_arrow(parent)


## _physics_process (not _process) so bullet speed is constant regardless of
## the device render frame rate.
func _physics_process(delta: float) -> void:
	var step := velocity * delta
	position += step
	if velocity.length() > 0.001:
		rotation = velocity.angle()
	_traveled += step.length()
	_lifetime -= delta
	if _lifetime <= 0.0 or (max_range > 0.0 and _traveled >= max_range):
		_on_destroyed()


func set_velocity(dir: Vector2) -> void:
	velocity = dir.normalized() * speed
	if velocity.length() > 0.001:
		rotation = velocity.angle()
	_lifetime = LIFETIME  # pooled projectiles keep stale state — reset on acquire
	_traveled = 0.0
	max_range = 0.0  # firing code sets this explicitly after launch (see AutoAttack)


func set_direction(dir: Vector2) -> void:
	velocity = (dir.normalized() if dir.length() > 0.001 else Vector2.RIGHT) * speed
	if velocity.length() > 0.001:
		rotation = velocity.angle()
	_lifetime = LIFETIME
	_traveled = 0.0
	max_range = 0.0


## Legacy alias kept for callers that still use the old name.
func set_damage(amount: int) -> void:
	damage = amount


func _handle_body_entered(body: Node) -> void:
	# Obstacles (trees/rocks on layer 4) block the shot — it dies on impact,
	# before any damage logic runs. No group check needed: obstacles are the only
	# StaticBody2D in this mask and never carry gameplay groups.
	if body is StaticBody2D and (body as StaticBody2D).collision_layer & MapConfig.OBSTACLE_MASK != 0:
		_on_destroyed()
		return
	# Group/method checks instead of `is EnemyAI` / `is PlayerStats`: type
	# references force GDScript to compile those classes at load time, which
	# created a circular dependency (projectile.gd -> enemy_ai.gd -> ...).
	if source_type == "player" and body.is_in_group("enemies"):
		if body.has_method("take_damage"):
			body.take_damage(damage)
		_on_destroyed()
	elif source_type == "enemy":
		if body.is_in_group("player"):
			var stats := body.get_node_or_null("PlayerStats")
			if stats != null and stats.has_method("take_damage"):
				stats.take_damage(damage)
		_on_destroyed()


func _on_destroyed() -> void:
	# Leave the group immediately so get_nodes_in_group("projectiles") only
	# ever reports live shots (released/pooled nodes stay out of the tree).
	remove_from_group("projectiles")
	var pool_manager := get_tree().get_first_node_in_group("pool_manager")
	if pool_manager != null and pool_manager.has_method("release"):
		pool_manager.release("projectile", self)
	else:
		queue_free()
