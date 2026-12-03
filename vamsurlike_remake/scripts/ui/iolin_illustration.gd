extends Node2D

## Original stylized portrait of Iolin (female knight) drawn in code — used on the
## character select screen's Iolin panel instead of a tiny live body preview.
## Vector-style game art consistent with the project's quarter-view aesthetic;
## not a painted/photorealistic illustration.

func _ready() -> void:
	if get_child_count() > 0:
		return  # already built — do not duplicate
	_build()


func _ellipse_polygon(rx: float, ry: float, segments: int = 24) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(segments):
		var a := TAU * float(i) / float(segments)
		pts.append(Vector2(cos(a) * rx, sin(a) * ry))
	return pts


func _poly(polygon: PackedVector2Array, color: Color, pos: Vector2 = Vector2.ZERO) -> Polygon2D:
	var p := Polygon2D.new()
	p.polygon = polygon
	p.color = color
	if pos != Vector2.ZERO:
		p.position = pos
	add_child(p)
	return p


func _build() -> void:
	var skin := Color(0.96, 0.80, 0.66, 1)
	var hair := Color(0.07, 0.06, 0.08, 1)
	var armor := Color(0.90, 0.92, 0.96, 1)
	var cape_blue := Color(0.14, 0.30, 0.85, 1)

	# Backdrop aura — dark blue glow panel behind the bust
	var aura := Polygon2D.new()
	aura.polygon = _ellipse_polygon(33.0, 40.0)
	aura.color = Color(0.09, 0.11, 0.20, 1)
	aura.position = Vector2(0, -4)
	add_child(aura)
	var aura_inner := Polygon2D.new()
	aura_inner.polygon = _ellipse_polygon(26.0, 32.0)
	aura_inner.color = Color(0.13, 0.16, 0.28, 1)
	aura_inner.position = Vector2(0, -4)
	add_child(aura_inner)

	# Back hair — big flowing mass behind the bust (dark, with a slightly lighter rim)
	var back_hair := PackedVector2Array([
		Vector2(-12.0, -38.0), Vector2(12.0, -38.0),
		Vector2(17.5, -18.0), Vector2(19.5, 8.0), Vector2(13.0, 20.0),
		Vector2(6.0, 24.0), Vector2(-6.0, 24.0), Vector2(-13.0, 20.0),
		Vector2(-19.5, 8.0), Vector2(-17.5, -18.0),
	])
	_poly(back_hair, hair)
	var back_rim := PackedVector2Array([
		Vector2(-10.5, -37.0), Vector2(10.5, -37.0),
		Vector2(15.5, -18.0), Vector2(17.0, 6.0), Vector2(12.0, 16.0),
		Vector2(-12.0, 16.0), Vector2(-17.0, 6.0), Vector2(-15.5, -18.0),
	])
	_poly(back_rim, Color(0.13, 0.11, 0.14, 1))

	# Cape — blue flowing past the shoulders with angular folds (drawn over back hair)
	var cape := PackedVector2Array([
		Vector2(-15.5, -13.0), Vector2(15.5, -13.0),
		Vector2(25.0, 12.0), Vector2(17.0, 27.0), Vector2(7.0, 22.0),
		Vector2(-1.5, 28.0), Vector2(-11.0, 24.0), Vector2(-23.0, 15.0),
	])
	_poly(cape, cape_blue)
	var cape_shade := PackedVector2Array([
		Vector2(-13.5, -11.0), Vector2(10.0, -11.0),
		Vector2(19.0, 12.0), Vector2(12.0, 22.0), Vector2(3.0, 18.0),
		Vector2(-8.0, 21.0), Vector2(-17.5, 13.0),
	])
	_poly(cape_shade, Color(0.09, 0.18, 0.55, 1))
	var cape_sheen := PackedVector2Array([
		Vector2(-12.5, -11.5), Vector2(0.5, -11.5),
		Vector2(-4.0, -3.0), Vector2(-10.5, -3.0),
	])
	_poly(cape_sheen, Color(0.22, 0.40, 1.00, 1))

	# Chest plate — white armored trapezoid with a steel rim and center gem
	var chest := PackedVector2Array([
		Vector2(-16.5, -14.0), Vector2(16.5, -14.0),
		Vector2(12.5, 17.0), Vector2(-12.5, 17.0),
	])
	_poly(chest, armor)
	var chest_shade := PackedVector2Array([
		Vector2(-15.5, -13.0), Vector2(1.0, -13.0),
		Vector2(-3.0, 16.0), Vector2(-11.5, 16.0),
	])
	_poly(chest_shade, Color(0.72, 0.75, 0.82, 1))
	var chest_rim := PackedVector2Array([
		Vector2(-12.5, 13.4), Vector2(12.5, 13.4),
		Vector2(11.8, 17.0), Vector2(-11.8, 17.0),
	])
	_poly(chest_rim, Color(0.40, 0.42, 0.50, 1))
	var gem := PackedVector2Array([
		Vector2(0.0, -6.5), Vector2(4.5, -1.5), Vector2(0.0, 3.5), Vector2(-4.5, -1.5),
	])
	_poly(gem, Color(0.16, 0.32, 0.95, 1))
	var gem_hi := PackedVector2Array([
		Vector2(0.0, -4.8), Vector2(2.6, -1.5), Vector2(0.0, 1.8), Vector2(-2.6, -1.5),
	])
	_poly(gem_hi, Color(0.45, 0.62, 1.00, 1))

	# Pauldrons — angular plates on either shoulder (drawn over chest edges)
	for side in [-1, 1]:
		var pauldron := PackedVector2Array([
			Vector2(side * 9.0, -15.5), Vector2(side * 22.0, -13.0),
			Vector2(side * 20.0, -4.5), Vector2(side * 8.0, -6.0),
		])
		_poly(pauldron, Color(0.78, 0.80, 0.86, 1))
		var pauldron_hi := PackedVector2Array([
			Vector2(side * 10.5, -14.8), Vector2(side * 20.5, -12.6),
			Vector2(side * 19.0, -9.4), Vector2(side * 10.5, -10.2),
		])
		_poly(pauldron_hi, Color(0.96, 0.97, 1.00, 1))

	# Neck — small skin trapezoid between head and chest
	var neck := PackedVector2Array([
		Vector2(-4.5, -23.0), Vector2(4.5, -23.0),
		Vector2(3.5, -15.5), Vector2(-3.5, -15.5),
	])
	_poly(neck, skin)
	var neck_shade := PackedVector2Array([
		Vector2(-4.0, -22.0), Vector2(1.0, -22.0),
		Vector2(0.5, -16.0), Vector2(-3.5, -16.0),
	])
	_poly(neck_shade, Color(0.82, 0.66, 0.52, 1))

	# Face — skin ellipse (drawn over back hair so the dark mass frames it)
	var face := Polygon2D.new()
	face.polygon = _ellipse_polygon(7.5, 6.8)
	face.color = skin
	face.position = Vector2(0, -29.0)
	add_child(face)
	var face_shade := Polygon2D.new()
	face_shade.polygon = _ellipse_polygon(3.6, 4.2)
	face_shade.color = Color(0.88, 0.70, 0.55, 1)
	face_shade.position = Vector2(-2.8, -28.5)
	add_child(face_shade)

	# Headband — white band across the forehead (knight's headband over the hairline)
	var band := PackedVector2Array([
		Vector2(-7.8, -34.5), Vector2(7.8, -34.5),
		Vector2(6.4, -31.0), Vector2(-6.4, -31.0),
	])
	_poly(band, Color(0.95, 0.95, 1.00, 1))
	var band_gem := PackedVector2Array([
		Vector2(0.0, -34.6), Vector2(2.4, -32.9), Vector2(0.0, -31.3), Vector2(-2.4, -32.9),
	])
	_poly(band_gem, Color(0.16, 0.32, 0.95, 1))

	# Front side locks — two strands hanging down past the shoulders (in front of chest edges)
	for side in [-1, 1]:
		var lock := PackedVector2Array([
			Vector2(side * 5.0, -33.5), Vector2(side * 11.5, -30.0),
			Vector2(side * 10.0, 8.0), Vector2(side * 5.5, 12.0),
		])
		_poly(lock, hair)
		var lock_sheen := PackedVector2Array([
			Vector2(side * 6.4, -32.5), Vector2(side * 9.0, -30.5),
			Vector2(side * 8.2, 2.0), Vector2(side * 6.6, 3.0),
		])
		_poly(lock_sheen, Color(0.16, 0.13, 0.17, 1))
