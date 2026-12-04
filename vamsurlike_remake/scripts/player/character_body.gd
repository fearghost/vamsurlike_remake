class_name CharacterBody
extends Node2D

## Builds the quarter-view knight figure (shadow + cape + armored body + head/helmet
## + held sword) from a CharacterData resource. Used by PlayerController in combat
## and by the character select screen previews — one drawing path for both.

@export var character: CharacterData = null


var _facing := 1   # sticky movement direction the figure was built for (-1 left / +1 right)


func setup(data: CharacterData, facing := 1) -> void:
	character = data
	_facing = facing if facing != 0 else 1


## Rebuilds the figure with a new directional appearance — used when the player's
## horizontal movement direction flips (left-moving vs right-moving look).
func rebuild(facing := 1) -> void:
	if character == null:
		return
	_facing = facing if facing != 0 else 1
	for child in get_children():
		remove_child(child)
		child.free()
	_build(character, _facing)


static func load_character(id: String) -> CharacterData:
	var path := "res://data/characters/%s.tres" % id
	if ResourceLoader.exists(path):
		var data := load(path) as CharacterData
		if data != null:
			return data
	printerr("[CharacterBody] character '%s' not found at %s — falling back to female_knight" % [id, path])
	if ResourceLoader.exists("res://data/characters/female_knight.tres"):
		var f := load("res://data/characters/female_knight.tres") as CharacterData
		if f != null:
			return f
	# Last resort — create via a fresh Resource with the script attached (global-class .new() is broken in Godot 4)
	var data_script := load("res://scripts/data/character_data.gd") as Script
	if data_script == null:
		return null
	var fallback := Resource.new()
	fallback.set_script(data_script)
	return fallback as CharacterData


func _ready() -> void:
	if get_child_count() > 0:
		return  # already built (e.g. declared in a .tscn) — do not duplicate
	var data := character if character != null else load_character("female_knight")
	_build(data, _facing)


func _ellipse_polygon(rx: float, ry: float, segments: int = 20) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(segments):
		var a := TAU * float(i) / float(segments)
		pts.append(Vector2(cos(a) * rx, sin(a) * ry))
	return pts


func _add_poly(parent: Node2D, polygon: PackedVector2Array, color: Color, pos: Vector2 = Vector2.ZERO) -> Polygon2D:
	var p := Polygon2D.new()
	p.polygon = polygon
	p.color = color
	if pos != Vector2.ZERO:
		p.position = pos
	parent.add_child(p)
	return p


func _build(data: CharacterData, facing := 1) -> void:
	if data != null and data.character_id == "female_knight":
		# Iolin gets a dedicated SD-blend redraw (bigger head, defined legs/limbs, flowing hair) — same footprint as the generic figure.
		_build_iolin(data, facing)
		return
	var hx := facing * 2.5   # head features shift toward the movement direction (slight turn, not full profile)
	var fx := facing * 2.0   # face/visor details shift slightly less
	# Ground shadow — light from upper-left, so the shadow falls lower-right and peeks out below the base
	var shadow := Polygon2D.new()
	shadow.polygon = _ellipse_polygon(15.0, 6.0)
	shadow.color = Color(0, 0, 0, 0.30)
	shadow.position = Vector2(4, 9)
	add_child(shadow)

	# Cloak/cape — flows behind the figure down past the feet (drawn first so it sits under everything else)
	var cape := PackedVector2Array([
		Vector2(-8.0, -12.0), Vector2(8.0, -12.0),
		Vector2(13.5, 6.0), Vector2(9.0, 16.0),
		Vector2(-9.0, 16.0), Vector2(-13.5, 6.0),
	])
	_add_poly(self, cape, data.cape_color)
	var cape_shade := PackedVector2Array([
		Vector2(-6.5, -10.0), Vector2(6.5, -10.0),
		Vector2(9.5, 4.0), Vector2(6.0, 12.5),
		Vector2(-6.0, 12.5), Vector2(-9.5, 4.0),
	])
	_add_poly(self, cape_shade, data.cape_color.darkened(0.35))

	# Armored body — slightly flattened ellipse reads as viewed from above at an angle
	var circle := Polygon2D.new()
	circle.polygon = _ellipse_polygon(13.5, 11.0)
	circle.color = data.armor_color
	circle.position = Vector2(0, -3)
	add_child(circle)

	# Highlight — upper-left light source (brighter than the armor)
	var hi := Polygon2D.new()
	hi.polygon = _ellipse_polygon(6.0, 4.5)
	hi.color = data.armor_color.lightened(0.35) if not data.has_helmet else Color(1.00, 1.00, 1.00, 1)
	hi.position = Vector2(-4.5, -7.5)
	add_child(hi)

	if data.has_helmet:
		# Full black helmet — covers the whole head ellipse (no skin/hair visible)
		var helm := Polygon2D.new()
		helm.polygon = _ellipse_polygon(6.5, 6.0)
		helm.color = data.helmet_color
		helm.position = Vector2(hx, -14.5)
		add_child(helm)
		# Visor slit — horizontal dark band across the face area
		var visor := PackedVector2Array([
			Vector2(-4.6 + fx, -14.8), Vector2(4.6 + fx, -14.8), Vector2(3.8 + fx, -12.9), Vector2(-3.8 + fx, -12.9),
		])
		_add_poly(self, visor, Color(0.02, 0.02, 0.03, 1))
		# Helmet sheen — small bright arc upper-left of the dome
		var sheen := Polygon2D.new()
		sheen.polygon = _ellipse_polygon(2.6, 1.8)
		sheen.color = Color(0.55, 0.56, 0.62, 1)
		sheen.position = Vector2(-2.4 + fx, -17.3)
		add_child(sheen)
	else:
		# Head — skin tone with hair (female look: visible locks past the shoulders)
		var head := Polygon2D.new()
		head.polygon = _ellipse_polygon(6.0, 5.5)
		head.color = data.skin_color
		head.position = Vector2(hx, -14.5)
		add_child(head)

		var hair := PackedVector2Array([
			Vector2(-6.0 + hx, -15.5), Vector2(-4.5 + hx, -20.5), Vector2(0 + hx, -21.5),
			Vector2(4.5 + hx, -20.5), Vector2(6.0 + hx, -15.5), Vector2(3.5 + hx, -17.5),
			Vector2(-3.5 + hx, -17.5),
		])
		_add_poly(self, hair, data.hair_color)

		if data.side_locks:
			# Side locks — two strands hanging down past the shoulders (in front of the cape edges)
			for side in [-1, 1]:
				var lock := PackedVector2Array([
					Vector2(side * 5.0 + fx, -15.0), Vector2(side * 8.5 + fx, -13.0),
					Vector2(side * 7.0 + fx, -3.0), Vector2(side * 4.5 + fx, -6.0),
				])
				_add_poly(self, lock, data.hair_color)

		# Headband across the forehead — reads as a knight's headband over the hairline
		var band := PackedVector2Array([
			Vector2(-5.0 + hx, -18.5), Vector2(5.0 + hx, -18.5), Vector2(4.2 + hx, -16.8), Vector2(-4.2 + hx, -16.8),
		])
		_add_poly(self, band, data.band_color)

	# Sword held forward toward the leading side — same pose as the enemy spearman (enemy_ai.gd _build_spear):
	# the arm group rides on the leading edge and rotates so the blade points forward; rebuilding with a new
	# facing flips position/rotation, matching the enemy's _rebuild_facing pattern instead of scale-mirroring.
	var arm := Node2D.new()
	arm.name = "SwordArm"
	arm.position = Vector2(facing * 9, -6)
	arm.rotation = (-0.62 if facing == 1 else PI + 0.62)
	add_child(arm)
	var grip := PackedVector2Array([
		Vector2(-3.5, -1.6), Vector2(2.5, -1.6), Vector2(2.5, 1.6), Vector2(-3.5, 1.6),
	])
	_add_poly(arm, grip, Color(0.24, 0.18, 0.14, 1))
	var guard := PackedVector2Array([
		Vector2(2.5, -4.6), Vector2(6.5, -4.6), Vector2(6.5, 4.6), Vector2(2.5, 4.6),
	])
	_add_poly(arm, guard, data.sword_guard_color)
	var blade := PackedVector2Array([
		Vector2(6.5, -3.0), Vector2(30.0, -1.4), Vector2(34.5, 0.0), Vector2(30.0, 1.4), Vector2(6.5, 3.0),
	])
	_add_poly(arm, blade, data.sword_blade_color)
	# Center ridge — thin lighter stripe down the blade (reads as a polished edge)
	var ridge := PackedVector2Array([
		Vector2(7.0, -1.0), Vector2(29.5, -0.6), Vector2(29.5, 0.6), Vector2(7.0, 1.0),
	])
	_add_poly(arm, ridge, data.sword_blade_color.lightened(0.30))


## Iolin (female_knight) — redrawn based on the portrait illustration (aaaaa.png):
## proportions halfway between SD and realistic ratio (smaller head relative to body, longer legs),
## same overall footprint as before (~49px wide x ~40px tall local units) so gameplay size is unchanged.
func _build_iolin(data: CharacterData, facing := 1) -> void:
	var hx := facing * 2.5   # head features shift toward movement direction (slight turn, not full profile)
	var fx := facing * 2.0   # face details shift slightly less

	# Ground shadow — light from upper-left, so the shadow falls lower-right and peeks out below the base
	var shadow := Polygon2D.new()
	shadow.polygon = _ellipse_polygon(12.5, 4.8)
	shadow.color = Color(0, 0, 0, 0.30)
	shadow.position = Vector2(3, 14.0)
	add_child(shadow)

	# Cape — flows behind the figure down past the feet (drawn first so it sits under everything else)
	var cape := PackedVector2Array([
		Vector2(-10.5, -8.5), Vector2(10.5, -8.5),
		Vector2(14.0, 1.5), Vector2(11.0, 13.0), Vector2(4.5, 15.5),
		Vector2(0.0, 16.3), Vector2(-4.5, 15.5), Vector2(-11.0, 13.0),
		Vector2(-14.0, 1.5),
	])
	_add_poly(self, cape, data.cape_color)
	var cape_shade := PackedVector2Array([
		Vector2(-8.5, -7.0), Vector2(8.5, -7.0),
		Vector2(10.5, 1.0), Vector2(8.0, 11.0), Vector2(3.0, 12.6),
		Vector2(-3.0, 12.6), Vector2(-8.0, 11.0), Vector2(-10.5, 1.0),
	])
	_add_poly(self, cape_shade, data.cape_color.darkened(0.35))
	var cape_sheen := PackedVector2Array([
		Vector2(-9.5, -7.5), Vector2(-4.5, -7.5),
		Vector2(-6.2, 1.5), Vector2(-8.0, 10.0), Vector2(-10.2, 1.5),
	])
	_add_poly(self, cape_sheen, data.cape_color.lightened(0.30))

	# Legs — two armored legs with knee caps and dark boot tips (drawn before the chest plate so it overlaps their tops)
	var steel := Color(0.58, 0.60, 0.66, 1)
	var leg_l := PackedVector2Array([
		Vector2(-6.8, 3.5), Vector2(-1.4, 3.5), Vector2(-2.1, 12.0), Vector2(-6.3, 12.0),
	])
	_add_poly(self, leg_l, steel)
	var leg_r := PackedVector2Array([
		Vector2(1.4, 3.5), Vector2(6.8, 3.5), Vector2(6.3, 12.0), Vector2(2.1, 12.0),
	])
	_add_poly(self, leg_r, steel)
	var knee_l := PackedVector2Array([
		Vector2(-6.4, 6.0), Vector2(-1.8, 6.0), Vector2(-2.2, 8.2), Vector2(-6.0, 8.2),
	])
	_add_poly(self, knee_l, Color(0.78, 0.80, 0.86, 1))
	var knee_r := PackedVector2Array([
		Vector2(1.8, 6.0), Vector2(6.4, 6.0), Vector2(6.0, 8.2), Vector2(2.2, 8.2),
	])
	_add_poly(self, knee_r, Color(0.78, 0.80, 0.86, 1))
	var boot_l := PackedVector2Array([
		Vector2(-7.0, 11.4), Vector2(-1.6, 11.4), Vector2(-1.3, 14.3), Vector2(-7.5, 14.3),
	])
	_add_poly(self, boot_l, Color(0.16, 0.17, 0.20, 1))
	var boot_r := PackedVector2Array([
		Vector2(1.6, 11.4), Vector2(7.0, 11.4), Vector2(7.5, 14.3), Vector2(1.3, 14.3),
	])
	_add_poly(self, boot_r, Color(0.16, 0.17, 0.20, 1))

	# Chest plate — white armored trapezoid with a steel rim and upper-left sheen (light source from the left)
	var chest := PackedVector2Array([
		Vector2(-10.5, -8.5), Vector2(10.5, -8.5),
		Vector2(7.6, 4.8), Vector2(-7.6, 4.8),
	])
	_add_poly(self, chest, data.armor_color)
	var chest_sheen := PackedVector2Array([
		Vector2(-9.0, -7.5), Vector2(0.5, -7.5),
		Vector2(-1.6, 2.2), Vector2(-6.8, 2.2),
	])
	_add_poly(self, chest_sheen, data.armor_color.lightened(0.25))
	var rim := PackedVector2Array([
		Vector2(-7.4, 3.6), Vector2(7.4, 3.6),
		Vector2(7.1, 4.8), Vector2(-7.1, 4.8),
	])
	_add_poly(self, rim, Color(0.40, 0.42, 0.50, 1))

	# Gold filigree accent — small diamond at the chest center (echoes the portrait's gold ornamentation)
	var filigree := PackedVector2Array([
		Vector2(fx * 0.5, -4.6), Vector2(1.9 + fx * 0.5, -2.6),
		Vector2(fx * 0.5, -0.6), Vector2(-1.9 + fx * 0.5, -2.6),
	])
	_add_poly(self, filigree, Color(0.86, 0.70, 0.30, 1))

	# Pauldrons — angular plates on either shoulder (drawn over chest edges and cape tops)
	for side in [-1, 1]:
		var pauldron := PackedVector2Array([
			Vector2(side * 7.8, -10.0), Vector2(side * 15.0, -8.6),
			Vector2(side * 13.4, -3.2), Vector2(side * 7.0, -4.2),
		])
		_add_poly(self, pauldron, Color(0.78, 0.80, 0.86, 1))
		var pauldron_hi := PackedVector2Array([
			Vector2(side * 8.9, -9.7), Vector2(side * 14.4, -8.2),
			Vector2(side * 12.9, -6.3), Vector2(side * 8.9, -6.5),
		])
		_add_poly(self, pauldron_hi, Color(0.96, 0.97, 1.00, 1))

	# Blue cowl — high collar wrapping the neck (deep royal blue like the portrait's scarf)
	var cowl := PackedVector2Array([
		Vector2(-6.5 + fx * 0.4, -11.8), Vector2(6.5 + fx * 0.4, -11.8),
		Vector2(7.6 + fx * 0.4, -9.3), Vector2(4.0 + fx * 0.4, -8.0),
		Vector2(-4.0 + fx * 0.4, -8.0), Vector2(-7.6 + fx * 0.4, -9.3),
	])
	_add_poly(self, cowl, data.cape_color)

	# Neck — small skin trapezoid between head and chest (mostly hidden by the cowl)
	var neck := PackedVector2Array([
		Vector2(-3.0, -12.6), Vector2(3.0, -12.6),
		Vector2(2.4, -9.8), Vector2(-2.4, -9.8),
	])
	_add_poly(self, neck, data.skin_color)

	# Scalp — rounded hair cap behind the face so it frames a front view (drawn before the face)
	var scalp := Polygon2D.new()
	scalp.polygon = _ellipse_polygon(5.9, 4.9)
	scalp.color = data.hair_color
	scalp.position = Vector2(hx, -16.5)
	add_child(scalp)

	# Side hair masses — narrow strands falling past the shoulders along the chest edges (never over the chest center)
	for side in [-1, 1]:
		var mass := PackedVector2Array([
			Vector2(side * 5.8 + hx, -18.0), Vector2(side * 8.6 + hx, -15.5),
			Vector2(side * 8.1 + hx, 1.0), Vector2(side * 5.9 + hx, 1.8),
		])
		_add_poly(self, mass, data.hair_color)

	# Face — skin ellipse (midway between SD and realistic: smaller head relative to body than the old redraw)
	var face := Polygon2D.new()
	face.polygon = _ellipse_polygon(4.7, 4.5)
	face.color = data.skin_color
	face.position = Vector2(hx, -14.6)
	add_child(face)

	# Eyes — two small dark slits in the upper half of the face (subtle detail; female reads better with them than the male path)
	for side in [-1, 1]:
		var eye := PackedVector2Array([
			Vector2(side * 2.0 + fx - 0.8, -16.9), Vector2(side * 2.0 + fx + 0.8, -16.9),
			Vector2(side * 2.0 + fx + 0.6, -16.1), Vector2(side * 2.0 + fx - 0.6, -16.1),
		])
		_add_poly(self, eye, Color(0.10, 0.08, 0.10, 1))

	# Mouth — tiny dark-rose slit in the lower half of the face (front-facing cue; matches the portrait's gentle lips)
	var mouth := PackedVector2Array([
		Vector2(hx - 1.3, -12.7), Vector2(hx + 1.3, -12.7),
		Vector2(hx + 0.9, -12.05), Vector2(hx - 0.9, -12.05),
	])
	_add_poly(self, mouth, Color(0.45, 0.20, 0.24, 1))

	# Gold crown — flame-like peaks rising above the hairline (echoes the portrait's golden crown)
	var crown := PackedVector2Array([
		Vector2(-4.9 + hx, -18.8), Vector2(-3.1 + hx, -22.7), Vector2(-1.5 + hx, -19.3),
		Vector2(0.0 + hx, -23.4), Vector2(1.5 + hx, -19.3), Vector2(3.1 + hx, -22.7),
		Vector2(4.9 + hx, -18.8), Vector2(4.6 + hx, -17.5), Vector2(-4.6 + hx, -17.5),
	])
	_add_poly(self, crown, Color(0.88, 0.72, 0.28, 1))

	# Front side locks — two strands hanging down past the shoulders in front of the chest edges
	if data.side_locks:
		for side in [-1, 1]:
			var lock := PackedVector2Array([
				Vector2(side * 4.6 + fx, -17.0), Vector2(side * 7.8 + fx, -14.8),
				Vector2(side * 7.1 + fx, 3.5), Vector2(side * 4.6 + fx, 4.6),
			])
			_add_poly(self, lock, data.hair_color)
			var lock_sheen := PackedVector2Array([
				Vector2(side * 5.3 + fx, -16.0), Vector2(side * 6.7 + fx, -15.4),
				Vector2(side * 6.1 + fx, 0.5), Vector2(side * 5.0 + fx, 0.9),
			])
			_add_poly(self, lock_sheen, Color(0.15, 0.12, 0.16, 1))

	# Sword held forward toward the leading side — same pose/geometry as before so combat feel is unchanged
	var arm := Node2D.new()
	arm.name = "SwordArm"
	arm.position = Vector2(facing * 9, -6)
	arm.rotation = (-0.62 if facing == 1 else PI + 0.62)
	add_child(arm)
	var grip := PackedVector2Array([
		Vector2(-3.5, -1.6), Vector2(2.5, -1.6), Vector2(2.5, 1.6), Vector2(-3.5, 1.6),
	])
	_add_poly(arm, grip, Color(0.24, 0.18, 0.14, 1))
	var guard := PackedVector2Array([
		Vector2(2.5, -4.6), Vector2(6.5, -4.6), Vector2(6.5, 4.6), Vector2(2.5, 4.6),
	])
	_add_poly(arm, guard, data.sword_guard_color)
	var blade := PackedVector2Array([
		Vector2(6.5, -3.0), Vector2(30.0, -1.4), Vector2(34.5, 0.0), Vector2(30.0, 1.4), Vector2(6.5, 3.0),
	])
	_add_poly(arm, blade, data.sword_blade_color)
	var ridge := PackedVector2Array([
		Vector2(7.0, -1.0), Vector2(29.5, -0.6), Vector2(29.5, 0.6), Vector2(7.0, 1.0),
	])
	_add_poly(arm, ridge, data.sword_blade_color.lightened(0.30))
