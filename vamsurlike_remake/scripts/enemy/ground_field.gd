class_name GroundField
extends Node2D


## Transient AoE ground field dropped by a mage enemy — fire/ice/lightning.
## Lays down at the player's position for `duration` seconds; standing inside deals DoT damage per tick.
## Fades out over the last FADE_TIME seconds of life and then frees itself.

const FADE_TIME := 0.6           # visual fade-out window at the end of life (seconds)
const TICK_INTERVAL := 0.6       # DoT tick cadence while active (seconds)

@export var element: String = "fire"        # "fire" | "ice" | "lightning"
@export var radius: float = 90.0             # field radius in px
@export var duration: float = 3.5            # active lifetime (seconds) — DoT ticks only while this elapses
@export var tick_damage: int = 10            # damage per tick

var _elapsed := 0.0
var _tick_timer := 0.0
var _freed := false


func setup(p_element: String, p_radius: float, p_duration: float, p_damage: int) -> void:
	element = p_element
	radius = p_radius
	duration = p_duration
	tick_damage = p_damage
	_build()


func _ready() -> void:
	if get_child_count() > 0:
		return   # already built by setup() — do not duplicate
	_build()


# --- visuals -------------------------------------------------------------------

func _annulus(r_out: float, r_in: float, segments: int = 28) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(segments + 1):
		var a := TAU * (float(i) / float(segments))
		pts.append(Vector2(cos(a) * r_out, sin(a) * r_out))
	for i in range(segments, -1, -1):
		var a := TAU * (float(i) / float(segments))
		pts.append(Vector2(cos(a) * r_in, sin(a) * r_in))
	return pts


func _build() -> void:
	if get_child_count() > 0:
		for child in get_children():
			remove_child(child)
			child.free()
	var palette := _palette()
	# Soft outer glow — large translucent disc reads as the field's aura
	var glow := Polygon2D.new()
	glow.polygon = _annulus(radius * 1.15, radius * 0.55)
	glow.color = Color(palette[0], palette[1], palette[2], 0.16)
	add_child(glow)
	# Main disc — translucent fill of the element color
	var disc := Polygon2D.new()
	disc.polygon = _annulus(radius * 0.92, radius * 0.30)
	disc.color = Color(palette[0], palette[1], palette[2], 0.26)
	add_child(disc)
	# Rim ring — bright outline that pulses while the field is active
	var rim := Polygon2D.new()
	rim.polygon = _annulus(radius, radius * 0.82)
	rim.color = Color(palette[0], palette[1], palette[2], 0.85)
	add_child(rim)
	# Hot core — small bright center that breathes (lightning/ice read as "energy" here)
	var core := Polygon2D.new()
	core.polygon = _annulus(radius * 0.30, radius * 0.10)
	core.color = Color(palette[3], palette[4], palette[5], 0.55)
	add_child(core)


func _palette() -> Array:
	if element == "ice":
		return [0.55, 0.80, 1.00,   # glow/disc color — pale ice blue
		       0.92, 0.97, 1.00]     # core — near-white facets
	if element == "lightning":
		return [0.95, 0.85, 0.35,   # glow/disc color — bright yellow
		       1.00, 0.99, 0.80]     # core — white-hot trace
	# fire (default)
	return [1.00, 0.42, 0.12,   # glow/disc color — deep orange
	       1.00, 0.92, 0.45]     # core — hot yellow


# --- gameplay -------------------------------------------------------------------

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

	# Visual pulse while active; after the field expires it fades out over FADE_TIME and frees itself.
	var remaining := duration - _elapsed
	if active:
		var t := Time.get_ticks_msec() / 1000.0
		var s := 1.0 + 0.05 * sin(t * 6.0)   # gentle breathing pulse on the rim/core
		scale = Vector2(s, s)
		modulate = Color(1.0, 1.0, 1.0, 1.0)
	else:
		var over := -remaining   # seconds since the field expired (0 at expiry)
		var fade := clampf(1.0 - over / FADE_TIME, 0.0, 1.0)
		modulate = Color(1.0, 1.0, 1.0, fade)
	if remaining <= -FADE_TIME:
		_freed = true
		queue_free()


func _apply_dot() -> void:
	var tree := get_tree()
	if tree == null:
		return
	for p in tree.get_nodes_in_group("player"):
		if not is_instance_valid(p) or not (p is Node2D):
			continue
		var d := global_position.distance_to((p as Node2D).global_position)
		if d < radius + 20.0:   # small forgiveness margin (player body ~40px wide, center-based check)
			var stats := p.get_node_or_null("PlayerStats")
			if stats != null and stats.has_method("take_damage"):
				stats.take_damage(tick_damage)
