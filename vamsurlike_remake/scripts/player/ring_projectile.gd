class_name RingProjectile
extends Area2D


## 원형 고리 (비) — a ring-shaped projectile fired forward that pierces enemies:
## it damages every enemy it passes through and flies until the edge of the
## visible screen, then disappears. Not aimed at any enemy — it travels in a
## straight line along its launch direction.

@export var damage: int = 10
@export var speed: float = 520.0
@export var radius: float = 16.0        # outer ring radius (visual + collision)
@export var source_color: Color = Color(1.0, 0.85, 0.35, 1)

var velocity: Vector2 = Vector2.ZERO

const LIFETIME := 3.5   # safety net — the screen-edge check normally destroys it first
const FLATTEN := 0.55    # quarter-view ground compression — ring lies flat on the floor plane
const LOBE_COUNT := 6    # thick/thin lobes around the circumference
const SPIN_SPEED := 2.8  # rad/s — internal spin for a rotating feel
var _lifetime: float = LIFETIME
var _hit_bodies: Array = []
var _visual: Node2D = null
var _spinner: Node2D = null


func _ready() -> void:
	collision_layer = 0
	# Only enemies — obstacles are ignored (magic ring passes through terrain).
	collision_mask = 2
	var shape := CircleShape2D.new()
	shape.radius = radius * 0.85
	var col := CollisionShape2D.new()
	col.shape = shape
	add_child(col)

	var visual := Node2D.new()
	visual.name = "Visual"
	add_child(visual)
	_visual = visual
	_build_ring(visual, radius)

	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered as Callable)


func launch(direction: Vector2) -> void:
	var dir := direction.normalized() if direction.length() > 0.001 else Vector2.RIGHT
	velocity = dir * speed
	# No root rotation — the flattened ellipse must stay screen-aligned (quarter view),
	# regardless of travel direction. The internal spinner provides the motion cue.
	_lifetime = LIFETIME
	_hit_bodies.clear()


func _physics_process(delta: float) -> void:
	if not is_inside_tree():
		return
	position += velocity * delta
	var t := Time.get_ticks_msec() / 1000.0
	if _visual != null and is_instance_valid(_visual):
		var s := 1.0 + 0.08 * sin(t * 8.0)
		_visual.scale = Vector2(s, s * FLATTEN)
	if _spinner != null and is_instance_valid(_spinner):
		_spinner.rotation += delta * SPIN_SPEED
	_lifetime -= delta
	if _lifetime <= 0.0:
		_destroy()
		return
	# Fly until the edge of the visible screen (the camera's viewport rect).
	var cam := get_tree().get_first_node_in_group("map_camera") as Camera2D
	if cam != null and is_instance_valid(cam):
		var vp_size := cam.get_viewport().get_visible_rect().size
		if vp_size.x <= 0.0 or vp_size.y <= 0.0:
			vp_size = Vector2(1280, 720)
		var half := (vp_size * 0.5) / cam.zoom
		var rect := Rect2(cam.global_position - half, cam.global_position + half)
		if not rect.has_point(position):
			_destroy()
			return
	else:
		# No camera — fall back to a generous max distance so the shot can't fly forever.
		if _lifetime <= 0.2:
			_destroy()


func _on_body_entered(body: Node) -> void:
	if not is_instance_valid(body) or body in _hit_bodies:
		return
	if not body.is_in_group("enemies"):
		return
	_hit_bodies.append(body)
	if body.has_method("take_damage"):
		body.take_damage(damage)


func _destroy() -> void:
	if is_instance_valid(self):
		queue_free()


## Thick/thin lobes alternating around the circumference — two layers out of phase so
## their thick and thin parts cross each other, giving a beating, rotating feel. The whole
## spinner rotates over time; the parent is flattened for the quarter-view look.
func _build_ring(parent: Node2D, r: float) -> void:
	var spinner := Node2D.new()
	spinner.name = "Spinner"
	parent.add_child(spinner)
	_spinner = spinner

	# Outer glow layer — translucent, wide lobes.
	var outer := Polygon2D.new()
	outer.polygon = _lobe_polygon(r * 0.95, 0.28, LOBE_COUNT, 0.0, r * 0.55)
	outer.color = Color(source_color.r, source_color.g, source_color.b, 0.22)
	spinner.add_child(outer)
	# Bright core layer — out of phase with the glow so thick/thin parts cross.
	var mid := Polygon2D.new()
	mid.polygon = _lobe_polygon(r * 0.82, 0.20, LOBE_COUNT, PI, r * 0.62)
	mid.color = Color(source_color.r, source_color.g, source_color.b, 0.95)
	spinner.add_child(mid)
	# Thin bright center ring — static reference so the hole reads as a hole.
	var core := Polygon2D.new()
	core.polygon = _donut_polygon(r * 0.50, r * 0.40, 28)
	core.color = source_color.lightened(0.45)
	spinner.add_child(core)


func _lobe_polygon(r_out_base: float, amp: float, lobes: int, phase: float, inner: float, segments: int = 96) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(segments + 1):
		var a := TAU * float(i) / float(segments)
		var r_out := r_out_base * (1.0 + amp * cos(lobes * a + phase))
		pts.append(Vector2(cos(a) * r_out, sin(a) * r_out))
	for i in range(segments, -1, -1):
		var a := TAU * float(i) / float(segments)
		pts.append(Vector2(cos(a) * inner, sin(a) * inner))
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
