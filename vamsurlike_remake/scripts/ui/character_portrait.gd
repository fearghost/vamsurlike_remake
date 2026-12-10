extends Node2D

## Character-select portrait card — shows a user-supplied splash-art PNG
## (assets/sprites/<name>_portrait.png) as a centered Sprite2D with the same
## framed treatment as Iolin's illustration (iolin_illustration.gd).
## Set `texture_path` BEFORE add_child; _ready() builds frame + rim + sprite.

const TARGET_WIDTH := 170.0   # final on-screen width of the portrait, in px

var texture_path: String = ""

func _ready() -> void:
	if get_child_count() > 0:
		return  # already built — do not duplicate
	if texture_path.is_empty():
		push_error("[CharacterPortrait] texture_path not set — no portrait shown")
		return
	var tex := load(texture_path) as Texture2D
	if tex == null:
		push_error("[CharacterPortrait] failed to load %s — no portrait shown" % texture_path)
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