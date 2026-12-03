extends Node2D

## Iolin's portrait in the character select screen — shows the user-supplied image
## (assets/sprites/iolin_portrait.png) as a centered Sprite2D with a subtle frame behind it.

const TARGET_WIDTH := 170.0   # final on-screen width of the portrait, in px

func _ready() -> void:
	if get_child_count() > 0:
		return  # already built — do not duplicate
	var tex := load("res://assets/sprites/iolin_portrait.png") as Texture2D
	if tex == null:
		push_error("[IolinIllustration] failed to load iolin_portrait.png — no portrait shown")
		return
	var img := tex.get_image()
	var aspect := float(img.get_height()) / float(img.get_width()) if img != null else 1.0

	# Frame — dark panel slightly larger than the image, with a thin light rim
	var frame := Polygon2D.new()
	var fw := TARGET_WIDTH + 10.0
	var fh := (TARGET_WIDTH * aspect) + 10.0
	frame.polygon = PackedVector2Array([
		Vector2(-fw / 2.0, -fh / 2.0), Vector2(fw / 2.0, -fh / 2.0),
		Vector2(fw / 2.0, fh / 2.0), Vector2(-fw / 2.0, fh / 2.0),
	])
	frame.color = Color(0.06, 0.07, 0.12, 1)
	add_child(frame)
	var rim := Polygon2D.new()
	var rw := TARGET_WIDTH + 4.0
	var rh := (TARGET_WIDTH * aspect) + 4.0
	rim.polygon = PackedVector2Array([
		Vector2(-rw / 2.0, -rh / 2.0), Vector2(rw / 2.0, -rh / 2.0),
		Vector2(rw / 2.0, rh / 2.0), Vector2(-rw / 2.0, rh / 2.0),
	])
	rim.color = Color(0.45, 0.48, 0.58, 1)
	add_child(rim)

	var spr := Sprite2D.new()
	spr.texture = tex
	spr.centered = true
	spr.scale = Vector2.ONE * (TARGET_WIDTH / float(img.get_width()) if img != null else 1.0)
	add_child(spr)
