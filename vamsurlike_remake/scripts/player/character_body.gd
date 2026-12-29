class_name CharacterBody
extends Node2D

## Builds the quarter-view knight figure (shadow + cape + armored body + head/helmet
## + held sword) from a CharacterData resource. Used by PlayerController in combat
## and by the character select screen previews — one drawing path for both.

@export var character: CharacterData = null


var _facing := 1   # sticky movement direction the figure was built for (-1 left / +1 right)

# --- Spritesheet rendering (data.spritesheet_path + anim_json_path) ---
var _anim_sprite: AnimatedSprite2D = null
var _base_anim: String = "idle"   # "idle" or "walk"
var _oneshot_playing: bool = false
# v2 sprite packs use 96px frames (v1 used 40px); 0.73 keeps the on-screen
# character height at ~43-51px — the same footprint v1 had at 1.25 — so
# gameplay scale (collision radius, enemy proportions) is unchanged.
const SPRITE_SCALE := Vector2(0.73, 0.73)
const SPRITE_FOOT_Y := 14.0


func setup(data: CharacterData, facing := 1) -> void:
	character = data
	_facing = facing if facing != 0 else 1


## Rebuilds the figure with a new directional appearance — used when the player's
## horizontal movement direction flips (left-moving vs right-moving look).
## Spritesheet figures just flip the sprite horizontally; procedural figures are
## rebuilt from scratch (their SwordArm group is positioned per-facing).
func rebuild(facing := 1) -> void:
	if character == null:
		return
	_facing = facing if facing != 0 else 1
	if _anim_sprite != null and is_instance_valid(_anim_sprite):
		_anim_sprite.flip_h = (_facing < 0)
		return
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


func _build_spritesheet(data: CharacterData, facing: int) -> bool:
	# Dot-art characters (BlackPrince / Racid) render with an AnimatedSprite2D driven by a
	# spritesheet texture + animation-metadata json (frame size, pivot, per-animation
	# row/fps/loop/frames). Returns false when an asset is missing so _build() falls back
	# to the procedural figures below instead of crashing.
	var sheet_tex: Texture2D = null
	if ResourceLoader.exists(data.spritesheet_path):
		sheet_tex = load(data.spritesheet_path) as Texture2D
	if sheet_tex == null:
		push_warning("[CharacterBody] spritesheet load failed: %s" % data.spritesheet_path)
		return false
	var meta := _load_anim_meta(data.anim_json_path)
	if meta.is_empty():
		push_warning("[CharacterBody] anim json load failed: %s" % data.anim_json_path)
		return false
	var fw := int(meta.get("frame_width", 40))
	var fh := int(meta.get("frame_height", 40))
	var anims: Dictionary = meta.get("animations", {})
	if fw <= 0 or fh <= 0 or anims.is_empty():
		return false
	var pivot: Dictionary = meta.get("pivot", {})
	var px := float(pivot.get("x", fw * 0.5))
	var py := float(pivot.get("y", float(fh) - 2.0))
	# Ground contact shadow — same footprint as the procedural figures (feet at SPRITE_FOOT_Y).
	_add_poly(self, _ellipse_polygon(12.5, 4.8), Color(0, 0, 0, 0.30), Vector2(0, SPRITE_FOOT_Y))
	_add_poly(self, _ellipse_polygon(7.0, 2.4), Color(0, 0, 0, 0.28), Vector2(0, SPRITE_FOOT_Y + 0.5))
	var sf := SpriteFrames.new()
	for anim_name in anims:
		var spec: Dictionary = anims[anim_name]
		var row := int(spec.get("row", 0))
		var fps := float(spec.get("fps", 6.0))
		var loop := bool(spec.get("loop", true))
		var cols: Array = _normalize_frames(spec.get("frames", 1))
		sf.add_animation(anim_name)
		sf.set_animation_speed(anim_name, fps)
		sf.set_animation_loop(anim_name, loop)
		for col in cols:
			var atlas := AtlasTexture.new()
			atlas.atlas = sheet_tex
			atlas.region = Rect2(int(col) * fw, row * fh, fw, fh)
			sf.add_frame(anim_name, atlas)
	_anim_sprite = AnimatedSprite2D.new()
	_anim_sprite.name = "DotSprite"
	_anim_sprite.sprite_frames = sf
	_anim_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_anim_sprite.centered = true
	_anim_sprite.scale = SPRITE_SCALE
	# Position so the sprite pivot lands at (0, SPRITE_FOOT_Y): with centered=true the frame
	# center sits at the node position, so offset by (pivot - frame_center) * scale.
	_anim_sprite.position = Vector2(-(px - fw * 0.5) * SPRITE_SCALE.x, SPRITE_FOOT_Y - (py - fh * 0.5) * SPRITE_SCALE.y)
	_anim_sprite.flip_h = (facing < 0)
	add_child(_anim_sprite)
	_anim_sprite.animation_finished.connect(_on_animation_finished)
	var start_anim := "idle"
	if not sf.has_animation("idle"):
		start_anim = str(anims.keys()[0])
	_base_anim = start_anim
	_oneshot_playing = false
	if sf.has_animation(start_anim):
		_anim_sprite.play(start_anim)
	return true


func play_animation(anim_name: String, oneshot := false) -> void:
	if _anim_sprite == null or not is_instance_valid(_anim_sprite):
		return
	var sf := _anim_sprite.sprite_frames
	if sf == null or not sf.has_animation(anim_name):
		return
	if oneshot:
		_oneshot_playing = true
		_anim_sprite.play(anim_name)
		return
	_base_anim = anim_name
	if _oneshot_playing:
		return
	if String(_anim_sprite.animation) != anim_name or not _anim_sprite.is_playing():
		_anim_sprite.play(anim_name)


func _on_animation_finished() -> void:
	_oneshot_playing = false
	if _anim_sprite == null or not is_instance_valid(_anim_sprite):
		return
	var sf := _anim_sprite.sprite_frames
	if sf == null:
		return
	var target := _base_anim
	if not sf.has_animation(target):
		target = "idle" if sf.has_animation("idle") else ""
	if target != "" and String(_anim_sprite.animation) != target:
		_anim_sprite.play(target)


func _load_anim_meta(path: String) -> Dictionary:
	if path == "" or not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed
	return {}


func _normalize_frames(frames_val) -> Array:
	# The anim json encodes "frames" either as an explicit column-index array (black_prince)
	# or as a plain frame count (racid). Normalize both to a list of column indices.
	var result: Array = []
	if frames_val is Array:
		for f in frames_val:
			result.append(int(f))
	elif frames_val is int or frames_val is float:
		for i in range(maxi(int(frames_val), 1)):
			result.append(i)
	if result.is_empty():
		result.append(0)
	return result


func _build(data: CharacterData, facing := 1) -> void:
	# Data-driven spritesheet path first — falls back to the procedural figures below
	# when spritesheet_path is empty or the texture fails to load.
	if data != null and data.spritesheet_path != "" and _build_spritesheet(data, facing):
		return
	if data != null and data.character_id == "female_knight":
		# Iolin gets a dedicated SD-blend redraw (bigger head, defined legs/limbs, flowing hair) — same footprint as the generic figure.
		_build_iolin(data, facing)
		return
	if data != null and data.character_id == "male_knight":
		# Styner gets a dedicated redraw from the BlackPrince splash art (horned helm, red glowing eyes, gold-inlaid dark-teal plate, crimson-lined cape) — same footprint as the generic figure.
		_build_styner(data, facing)
		return
	if data != null and data.character_id == "racid":
		# Racid gets a dedicated redraw from the Racid splash art (violet swept-back spikes, gold-crested steel armor, crimson cape, blue glowing sword) — same footprint as the generic figure.
		_build_racid(data, facing)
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
	# Darker core under the feet — grounds the figure on the ground plane (quarter-view depth cue)
	var shadow_core := Polygon2D.new()
	shadow_core.polygon = _ellipse_polygon(7.0, 2.4)
	shadow_core.color = Color(0, 0, 0, 0.28)
	shadow_core.position = Vector2(3.5, 14.6)
	add_child(shadow_core)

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
	# Right-side shadow strip — light from upper-left so the right edge falls into shade (quarter-view depth cue)
	var cape_right := PackedVector2Array([
		Vector2(5.0, -7.5), Vector2(9.8, -7.5),
		Vector2(11.6, 1.5), Vector2(8.6, 10.4), Vector2(4.6, 12.3), Vector2(3.0, 1.5),
	])
	_add_poly(self, cape_right, data.cape_color.darkened(0.45))
	# Two fold lines — thin darker strands following the drape so it reads as fabric, not a flat sheet
	var fold_l := PackedVector2Array([
		Vector2(-3.6, -7.0), Vector2(-2.4, -7.0),
		Vector2(-3.9, 1.5), Vector2(-5.4, 10.6), Vector2(-6.8, 1.5),
	])
	_add_poly(self, fold_l, data.cape_color.darkened(0.55))
	var fold_r := PackedVector2Array([
		Vector2(3.4, -7.0), Vector2(4.6, -7.0),
		Vector2(5.9, 1.5), Vector2(6.8, 10.9), Vector2(8.2, 1.5),
	])
	_add_poly(self, fold_r, data.cape_color.darkened(0.55))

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
	# Outer light stripe on the left leg — upper-left light source (quarter-view depth cue)
	var leg_l_hi := PackedVector2Array([
		Vector2(-6.8, 3.5), Vector2(-5.4, 3.5), Vector2(-5.9, 12.0), Vector2(-6.3, 12.0),
	])
	_add_poly(self, leg_l_hi, Color(0.74, 0.76, 0.82, 1))
	# Inner shadow strip between the two legs — separates them from the chest plate (depth cue)
	var leg_gap := PackedVector2Array([
		Vector2(-1.4, 3.5), Vector2(1.4, 3.5), Vector2(1.9, 12.0), Vector2(-1.9, 12.0),
	])
	_add_poly(self, leg_gap, Color(0.30, 0.31, 0.36, 1))
	# Knee cap highlights — small bright arcs on the upper-left of each knee (light source from the left)
	var knee_l_hi := PackedVector2Array([
		Vector2(-6.4, 6.0), Vector2(-3.9, 6.0), Vector2(-4.1, 7.0), Vector2(-6.1, 7.0),
	])
	_add_poly(self, knee_l_hi, Color(0.92, 0.93, 0.97, 1))
	var knee_r_hi := PackedVector2Array([
		Vector2(1.8, 6.0), Vector2(4.3, 6.0), Vector2(4.5, 7.0), Vector2(2.1, 7.0),
	])
	_add_poly(self, knee_r_hi, Color(0.92, 0.93, 0.97, 1))
	# Boot rim highlights — small bright strip along the top edge of each boot (light from above-left)
	var boot_l_hi := PackedVector2Array([
		Vector2(-7.0, 11.4), Vector2(-1.6, 11.4), Vector2(-1.55, 12.15), Vector2(-6.95, 12.15),
	])
	_add_poly(self, boot_l_hi, Color(0.42, 0.43, 0.50, 1))
	var boot_r_hi := PackedVector2Array([
		Vector2(1.6, 11.4), Vector2(7.0, 11.4), Vector2(6.95, 12.15), Vector2(1.65, 12.15),
	])
	_add_poly(self, boot_r_hi, Color(0.42, 0.43, 0.50, 1))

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
	# Right-edge dark rim — light from upper-left so the right side falls into shade (quarter-view depth cue)
	var chest_right := PackedVector2Array([
		Vector2(4.5, -8.5), Vector2(10.5, -8.5),
		Vector2(7.6, 4.8), Vector2(3.9, 4.8),
	])
	_add_poly(self, chest_right, data.armor_color.darkened(0.28))
	var rim := PackedVector2Array([
		Vector2(-7.4, 3.6), Vector2(7.4, 3.6),
		Vector2(7.1, 4.8), Vector2(-7.1, 4.8),
	])
	_add_poly(self, rim, Color(0.40, 0.42, 0.50, 1))

	# Gold filigree accent — small diamond at the chest center (echoes the portrait's gold ornamentation)
	var filigree_outline := PackedVector2Array([
		Vector2(fx * 0.5, -4.9), Vector2(2.15 + fx * 0.5, -2.6),
		Vector2(fx * 0.5, -0.3), Vector2(-2.15 + fx * 0.5, -2.6),
	])
	_add_poly(self, filigree_outline, Color(0.42, 0.32, 0.12, 1))
	var filigree := PackedVector2Array([
		Vector2(fx * 0.5, -4.6), Vector2(1.9 + fx * 0.5, -2.6),
		Vector2(fx * 0.5, -0.6), Vector2(-1.9 + fx * 0.5, -2.6),
	])
	_add_poly(self, filigree, Color(0.86, 0.70, 0.30, 1))

	# Pauldrons — angular plates on either shoulder (drawn over chest edges and cape tops)
	for side in [-1, 1]:
		# Drop shadow onto the chest beneath each pauldron — grounds the shoulder plates (quarter-view depth cue)
		var p_shadow := PackedVector2Array([
			Vector2(side * 7.6, -3.9), Vector2(side * 13.9, -3.1),
			Vector2(side * 12.8, -1.4), Vector2(side * 7.6, -2.5),
		])
		_add_poly(self, p_shadow, Color(0, 0, 0, 0.22))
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
		# Bottom rim — darker strip along the lower edge of each plate (depth cue)
		var p_rim := PackedVector2Array([
			Vector2(side * 7.0, -4.6), Vector2(side * 13.5, -3.9),
			Vector2(side * 12.9, -3.1), Vector2(side * 7.4, -3.8),
		])
		_add_poly(self, p_rim, Color(0.55, 0.57, 0.64, 1))

	# Blue cowl — high collar wrapping the neck (deep royal blue like the portrait's scarf)
	var cowl := PackedVector2Array([
		Vector2(-6.5 + fx * 0.4, -11.8), Vector2(6.5 + fx * 0.4, -11.8),
		Vector2(7.6 + fx * 0.4, -9.3), Vector2(4.0 + fx * 0.4, -8.0),
		Vector2(-4.0 + fx * 0.4, -8.0), Vector2(-7.6 + fx * 0.4, -9.3),
	])
	_add_poly(self, cowl, data.cape_color)
	# Left highlight strip along the upper edge — light from upper-left (quarter-view depth cue)
	var cowl_hi := PackedVector2Array([
		Vector2(-6.3 + fx * 0.4, -11.7), Vector2(0.5 + fx * 0.4, -11.7),
		Vector2(-1.8 + fx * 0.4, -9.6), Vector2(-6.3 + fx * 0.4, -10.2),
	])
	_add_poly(self, cowl_hi, data.cape_color.lightened(0.32))
	# Bottom fold line — darker strip along the lower edge (depth cue)
	var cowl_fold := PackedVector2Array([
		Vector2(-6.8 + fx * 0.4, -9.5), Vector2(6.8 + fx * 0.4, -9.5),
		Vector2(4.1 + fx * 0.4, -7.9), Vector2(-4.1 + fx * 0.4, -7.9),
	])
	_add_poly(self, cowl_fold, data.cape_color.darkened(0.40))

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
	# Hair sheen arc — thin lighter strip along the upper-left of the cap (light from upper-left, quarter-view depth cue)
	var scalp_sheen := PackedVector2Array([
		Vector2(hx - 5.0, -18.6), Vector2(hx + 1.5, -20.9),
		Vector2(hx + 3.4, -19.7), Vector2(hx - 3.8, -17.3),
	])
	_add_poly(self, scalp_sheen, Color(0.20, 0.16, 0.22, 1))

	# Side hair masses — narrow strands falling past the shoulders along the chest edges (never over the chest center)
	for side in [-1, 1]:
		var mass := PackedVector2Array([
			Vector2(side * 5.8 + hx, -18.0), Vector2(side * 8.6 + hx, -15.5),
			Vector2(side * 8.1 + hx, 1.0), Vector2(side * 5.9 + hx, 1.8),
		])
		_add_poly(self, mass, data.hair_color)
		# Inner-edge shadow strip — the inner side of each strand falls into shade (quarter-view depth cue)
		var mass_inner := PackedVector2Array([
			Vector2(side * 5.8 + hx, -17.6), Vector2(side * 7.0 + hx, -16.4),
			Vector2(side * 6.9 + hx, 1.3), Vector2(side * 5.9 + hx, 1.8),
		])
		_add_poly(self, mass_inner, Color(0.03, 0.02, 0.04, 1))

	# Face — skin ellipse (midway between SD and realistic: smaller head relative to body than the old redraw)
	var face := Polygon2D.new()
	face.polygon = _ellipse_polygon(4.7, 4.5)
	face.color = data.skin_color
	face.position = Vector2(hx, -14.6)
	add_child(face)
	# Right-side cheek shading — thin strip hugging the right rim of the face (light from upper-left)
	var cheek := PackedVector2Array([
		Vector2(hx + 3.4, -18.0), Vector2(hx + 4.55, -16.6),
		Vector2(hx + 4.55, -13.4), Vector2(hx + 3.7, -11.9), Vector2(hx + 2.85, -14.0),
	])
	_add_poly(self, cheek, data.skin_color.darkened(0.18))
	# Forehead highlight arc — thin lighter strip along the upper-left of the face (light from above)
	var brow := PackedVector2Array([
		Vector2(hx - 3.9, -17.6), Vector2(hx + 0.8, -18.7),
		Vector2(hx + 1.4, -17.5), Vector2(hx - 3.2, -16.6),
	])
	_add_poly(self, brow, data.skin_color.lightened(0.18))

	# Eyes — two small dark slits in the upper half of the face (subtle detail; female reads better with them than the male path)
	for side in [-1, 1]:
		var eye := PackedVector2Array([
			Vector2(side * 2.0 + fx - 0.8, -16.9), Vector2(side * 2.0 + fx + 0.8, -16.9),
			Vector2(side * 2.0 + fx + 0.6, -16.1), Vector2(side * 2.0 + fx - 0.6, -16.1),
		])
		_add_poly(self, eye, Color(0.10, 0.08, 0.10, 1))
		# Catchlight dot — tiny bright pixel in the upper-left of each slit (alive/dimensional cue)
		var catch := PackedVector2Array([
			Vector2(side * 2.0 + fx - 0.45, -16.75), Vector2(side * 2.0 + fx - 0.05, -16.75),
			Vector2(side * 2.0 + fx - 0.1, -16.35), Vector2(side * 2.0 + fx - 0.45, -16.35),
		])
		_add_poly(self, catch, Color(0.95, 0.92, 0.88, 1))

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
	# Peak left-slope highlights — thin bright strips along the light side of each peak (light from upper-left)
	var peak_l := PackedVector2Array([
		Vector2(-4.85 + hx, -18.75), Vector2(-3.15 + hx, -22.55),
		Vector2(-2.6 + hx, -21.9), Vector2(-4.35 + hx, -18.45),
	])
	_add_poly(self, peak_l, Color(1.00, 0.88, 0.45, 1))
	var peak_c := PackedVector2Array([
		Vector2(-1.5 + hx, -19.35), Vector2(0.05 + hx, -23.25),
		Vector2(0.55 + hx, -22.6), Vector2(-1.15 + hx, -18.95),
	])
	_add_poly(self, peak_c, Color(1.00, 0.88, 0.45, 1))
	var peak_r := PackedVector2Array([
		Vector2(1.55 + hx, -19.35), Vector2(3.05 + hx, -22.55),
		Vector2(3.6 + hx, -21.9), Vector2(2.15 + hx, -18.95),
	])
	_add_poly(self, peak_r, Color(1.00, 0.88, 0.45, 1))
	# Base band inner shade — darker strip along the forehead-side edge of the band (depth cue)
	var crown_band := PackedVector2Array([
		Vector2(-4.6 + hx, -17.95), Vector2(4.6 + hx, -17.95),
		Vector2(4.55 + hx, -17.5), Vector2(-4.55 + hx, -17.5),
	])
	_add_poly(self, crown_band, Color(0.62, 0.50, 0.20, 1))
	# Gem at the band center — dark outline + red core + white catchlight (royal depth cue)
	var gem_outline := PackedVector2Array([
		Vector2(hx, -19.45), Vector2(hx + 1.25, -18.15),
		Vector2(hx, -16.85), Vector2(hx - 1.25, -18.15),
	])
	_add_poly(self, gem_outline, Color(0.30, 0.10, 0.12, 1))
	var gem := PackedVector2Array([
		Vector2(hx, -19.15), Vector2(hx + 0.95, -18.15),
		Vector2(hx, -17.15), Vector2(hx - 0.95, -18.15),
	])
	_add_poly(self, gem, Color(0.78, 0.16, 0.22, 1))
	var gem_hi := PackedVector2Array([
		Vector2(hx - 0.35, -18.75), Vector2(hx + 0.05, -18.95),
		Vector2(hx + 0.25, -18.45), Vector2(hx - 0.15, -18.3),
	])
	_add_poly(self, gem_hi, Color(1.00, 0.85, 0.80, 1))

	# Chin shadow — dark strip along the top of the cowl/neck just below the jaw (grounds the head)
	var chin_shadow := PackedVector2Array([
		Vector2(hx - 2.6, -10.05), Vector2(hx + 2.6, -10.05),
		Vector2(hx + 2.3, -9.35), Vector2(hx - 2.3, -9.35),
	])
	_add_poly(self, chin_shadow, Color(0, 0, 0, 0.25))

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
			# Strand separation line — thin darker strand down the center of each lock (flowing-hair cue)
			var strand := PackedVector2Array([
				Vector2(side * 5.9 + fx, -15.6), Vector2(side * 6.35 + fx, -15.4),
				Vector2(side * 5.75 + fx, 3.0), Vector2(side * 5.35 + fx, 3.1),
			])
			_add_poly(self, strand, Color(0.03, 0.02, 0.04, 1))

	# Sword held forward toward the leading side — same pose/geometry as before so combat feel is unchanged
	var arm := Node2D.new()
	arm.name = "SwordArm"
	arm.position = Vector2(facing * 9, -6)
	arm.rotation = (-0.62 if facing == 1 else PI + 0.62)
	add_child(arm)
	# Soft drop shadow behind blade/guard — grounds the weapon (quarter-view depth cue)
	var arm_shadow := PackedVector2Array([
		Vector2(4.5, -3.9), Vector2(32.0, -2.1), Vector2(36.6, 0.8), Vector2(32.0, 3.1), Vector2(4.5, 4.9),
	])
	_add_poly(arm, arm_shadow, Color(0, 0, 0, 0.28))
	var grip := PackedVector2Array([
		Vector2(-3.5, -1.6), Vector2(2.5, -1.6), Vector2(2.5, 1.6), Vector2(-3.5, 1.6),
	])
	_add_poly(arm, grip, Color(0.24, 0.18, 0.14, 1))
	var guard := PackedVector2Array([
		Vector2(2.5, -4.6), Vector2(6.5, -4.6), Vector2(6.5, 4.6), Vector2(2.5, 4.6),
	])
	_add_poly(arm, guard, data.sword_guard_color)
	# Guard rim highlight — thin lighter strip along the top edge of the guard (light from above-left)
	var guard_hi := PackedVector2Array([
		Vector2(2.6, -4.5), Vector2(6.4, -4.5), Vector2(6.4, -3.65), Vector2(2.6, -3.65),
	])
	_add_poly(arm, guard_hi, data.sword_guard_color.lightened(0.35))
	var blade := PackedVector2Array([
		Vector2(6.5, -3.0), Vector2(30.0, -1.4), Vector2(34.5, 0.0), Vector2(30.0, 1.4), Vector2(6.5, 3.0),
	])
	_add_poly(arm, blade, data.sword_blade_color)
	var ridge := PackedVector2Array([
		Vector2(7.0, -1.0), Vector2(29.5, -0.6), Vector2(29.5, 0.6), Vector2(7.0, 1.0),
	])
	_add_poly(arm, ridge, data.sword_blade_color.lightened(0.30))
	# Lower-edge shadow strip — thin darker band along the bottom edge of the blade (light from above)
	var blade_lo := PackedVector2Array([
		Vector2(6.5, 1.75), Vector2(29.8, 0.95), Vector2(29.8, 1.35), Vector2(6.5, 2.45),
	])
	_add_poly(arm, blade_lo, data.sword_blade_color.darkened(0.30))


## Styner's dedicated redraw (BlackPrince.png reference). Same draw order and
## footprint as _build_iolin: shadow -> crimson-lined cape -> legs -> gold-inlaid
## chest -> pauldrons -> horned helm with glowing red eyes -> sword arm.
## Hardcoded accents (gold inlay, crimson lining, horn black, eye red) are not in
## CharacterData; plate/cape/steel colors come from the data palette.
func _build_styner(data: CharacterData, facing: int) -> void:
	var gold := Color(0.72, 0.56, 0.24)        # gold inlay trim (BlackPrince ornament)
	var gold_dark := Color(0.42, 0.31, 0.12)   # shaded gold
	var lining := Color(0.55, 0.10, 0.13)      # crimson cape lining
	var horn_black := Color(0.13, 0.12, 0.15)  # horns
	var horn_edge := Color(0.30, 0.29, 0.35)   # horn rim light
	var plume := Color(0.85, 0.13, 0.13)       # red horn-tip plumes
	var plume_hi := Color(0.95, 0.40, 0.35)    # plume cores
	var eye_red := Color(0.92, 0.12, 0.12)     # glowing eye slits

	# Contact shadow — same footprint as the generic figure.
	_add_poly(self, _ellipse_polygon(12.5, 4.8), Color(0, 0, 0, 0.30), Vector2(4, 9))
	_add_poly(self, _ellipse_polygon(7.0, 2.4), Color(0, 0, 0, 0.28), Vector2(3, 12))

	# Cape — crimson lining shell first, near-black outer shell on top so the
	# lining reads as a trim around the dark cloak; then folds and sheen.
	_add_poly(self, PackedVector2Array([Vector2(-11.6, -9.2), Vector2(11.6, -9.2), Vector2(15.0, 1.5), Vector2(11.9, 13.8), Vector2(4.8, 16.4), Vector2(0.0, 17.2), Vector2(-4.8, 16.4), Vector2(-11.9, 13.8), Vector2(-15.0, 1.5)]), lining)
	_add_poly(self, PackedVector2Array([Vector2(-10.5, -8.5), Vector2(10.5, -8.5), Vector2(14.0, 1.5), Vector2(11.0, 13.0), Vector2(4.5, 15.5), Vector2(0.0, 16.3), Vector2(-4.5, 15.5), Vector2(-11.0, 13.0), Vector2(-14.0, 1.5)]), data.cape_color)
	_add_poly(self, PackedVector2Array([Vector2(-8.0, -8.5), Vector2(8.0, -8.5), Vector2(11.0, 1.5), Vector2(8.5, 12.2), Vector2(3.5, 14.2), Vector2(0.0, 14.8), Vector2(-3.5, 14.2), Vector2(-8.5, 12.2), Vector2(-11.0, 1.5)]), data.cape_color.darkened(0.35))
	_add_poly(self, PackedVector2Array([Vector2(5.0, -8.5), Vector2(10.5, -8.5), Vector2(14.0, 1.5), Vector2(11.0, 13.0), Vector2(4.5, 15.5), Vector2(2.0, 15.9)]), data.cape_color.darkened(0.45))
	_add_poly(self, PackedVector2Array([Vector2(-9.8, -7.0), Vector2(-8.6, -7.0), Vector2(-10.4, 8.0), Vector2(-11.6, 7.6)]), data.cape_color.lightened(0.16))  # faint left sheen
	# Fold lines — thin darker strips down the cape face.
	_add_poly(self, PackedVector2Array([Vector2(-6.5, -6.0), Vector2(-5.8, -6.2), Vector2(-7.2, 10.5), Vector2(-8.0, 10.2)]), data.cape_color.darkened(0.55))
	_add_poly(self, PackedVector2Array([Vector2(5.8, -6.2), Vector2(6.5, -6.0), Vector2(8.0, 10.2), Vector2(7.2, 10.5)]), data.cape_color.darkened(0.55))

	# Legs — dark steel cuisses, knee cops, near-black boots (same geometry as Iolin's).
	var leg_steel := Color(0.26, 0.30, 0.38)
	var knee_steel := Color(0.36, 0.40, 0.50)
	var boot_dark := Color(0.10, 0.11, 0.14)
	_add_poly(self, PackedVector2Array([Vector2(-7.4, 3.5), Vector2(-1.4, 3.5), Vector2(-1.6, 12.0), Vector2(-6.6, 12.0)]), leg_steel)
	_add_poly(self, PackedVector2Array([Vector2(1.4, 3.5), Vector2(7.4, 3.5), Vector2(6.6, 12.0), Vector2(1.6, 12.0)]), leg_steel)
	_add_poly(self, PackedVector2Array([Vector2(-6.9, 6.0), Vector2(-1.9, 6.0), Vector2(-1.7, 8.2), Vector2(-7.1, 8.2)]), knee_steel)
	_add_poly(self, PackedVector2Array([Vector2(1.9, 6.0), Vector2(6.9, 6.0), Vector2(7.1, 8.2), Vector2(1.7, 8.2)]), knee_steel)
	_add_poly(self, PackedVector2Array([Vector2(-7.0, 11.4), Vector2(-1.6, 11.4), Vector2(-1.3, 14.3), Vector2(-7.5, 14.3)]), boot_dark)
	_add_poly(self, PackedVector2Array([Vector2(1.6, 11.4), Vector2(7.0, 11.4), Vector2(7.5, 14.3), Vector2(1.3, 14.3)]), boot_dark)
	_add_poly(self, PackedVector2Array([Vector2(-6.6, 4.2), Vector2(-5.6, 4.2), Vector2(-5.9, 11.0), Vector2(-6.9, 11.0)]), leg_steel.lightened(0.16))
	_add_poly(self, PackedVector2Array([Vector2(5.6, 4.2), Vector2(6.6, 4.2), Vector2(6.9, 11.0), Vector2(5.9, 11.0)]), leg_steel.lightened(0.10))
	_add_poly(self, PackedVector2Array([Vector2(-1.4, 3.5), Vector2(1.4, 3.5), Vector2(1.4, 12.0), Vector2(-1.4, 12.0)]), Color(0.14, 0.16, 0.21))  # leg gap

	# Chest — dark-teal plate with gold center stripe + V-scroll inlay.
	_add_poly(self, PackedVector2Array([Vector2(-10.5, -8.5), Vector2(10.5, -8.5), Vector2(9.2, 1.5), Vector2(7.6, 4.8), Vector2(-7.6, 4.8), Vector2(-9.2, 1.5)]), data.armor_color)
	_add_poly(self, PackedVector2Array([Vector2(-9.6, -7.8), Vector2(-4.0, -7.8), Vector2(-4.6, -2.0), Vector2(-9.0, -2.4)]), data.armor_color.lightened(0.20))  # sheen
	_add_poly(self, PackedVector2Array([Vector2(4.0, -7.8), Vector2(9.6, -7.8), Vector2(9.0, -2.4), Vector2(4.6, -2.0)]), data.armor_color.darkened(0.25))  # right shade
	_add_poly(self, PackedVector2Array([Vector2(-7.6, 3.6), Vector2(7.6, 3.6), Vector2(7.2, 4.8), Vector2(-7.2, 4.8)]), data.armor_color.darkened(0.40))  # bottom rim
	_add_poly(self, PackedVector2Array([Vector2(-0.55, -8.2), Vector2(0.55, -8.2), Vector2(0.75, 3.4), Vector2(-0.75, 3.4)]), gold)  # center stripe
	_add_poly(self, PackedVector2Array([Vector2(-4.4, -6.9), Vector2(-3.6, -7.5), Vector2(-0.4, -4.2), Vector2(-1.0, -3.5)]), gold)  # V left arm
	_add_poly(self, PackedVector2Array([Vector2(4.4, -6.9), Vector2(3.6, -7.5), Vector2(0.4, -4.2), Vector2(1.0, -3.5)]), gold)  # V right arm
	_add_poly(self, PackedVector2Array([Vector2(0.0, -4.6), Vector2(0.9, -3.8), Vector2(0.0, -3.0), Vector2(-0.9, -3.8)]), gold_dark)  # V apex gem

	# Pauldrons — angular dark-steel plates with gold top trim.
	_add_poly(self, PackedVector2Array([Vector2(-8.8, -9.9), Vector2(-14.6, -8.5), Vector2(-15.0, -4.6), Vector2(-9.6, -5.4)]), data.armor_color.darkened(0.10))
	_add_poly(self, PackedVector2Array([Vector2(8.8, -9.9), Vector2(14.6, -8.5), Vector2(15.0, -4.6), Vector2(9.6, -5.4)]), data.armor_color.darkened(0.10))
	_add_poly(self, PackedVector2Array([Vector2(-8.6, -10.1), Vector2(-14.6, -8.7), Vector2(-14.5, -8.0), Vector2(-8.7, -9.3)]), gold_dark)
	_add_poly(self, PackedVector2Array([Vector2(8.6, -10.1), Vector2(14.6, -8.7), Vector2(14.5, -8.0), Vector2(8.7, -9.3)]), gold_dark)
	_add_poly(self, PackedVector2Array([Vector2(-9.3, -8.9), Vector2(-13.9, -7.8), Vector2(-13.7, -7.0), Vector2(-9.5, -7.9)]), data.armor_color.lightened(0.22))
	_add_poly(self, PackedVector2Array([Vector2(9.3, -8.9), Vector2(13.9, -7.8), Vector2(13.7, -7.0), Vector2(9.5, -7.9)]), data.armor_color.lightened(0.14))
	_add_poly(self, PackedVector2Array([Vector2(-9.6, -5.4), Vector2(-15.0, -4.6), Vector2(-14.6, -3.4), Vector2(-9.8, -4.2)]), data.armor_color.darkened(0.45))
	_add_poly(self, PackedVector2Array([Vector2(9.6, -5.4), Vector2(15.0, -4.6), Vector2(14.6, -3.4), Vector2(9.8, -4.2)]), data.armor_color.darkened(0.45))

	# Gorget — dark neck plate filling the gap between helm and chest.
	_add_poly(self, PackedVector2Array([Vector2(-4.0, -10.6), Vector2(4.0, -10.6), Vector2(4.6, -8.0), Vector2(-4.6, -8.0)]), Color(0.10, 0.10, 0.13))

	# Horned helm — angular near-black dome; two horns curving up and inward with
	# red plume tips; small side barbs; recessed eye band with glowing red eyes.
	_add_poly(self, PackedVector2Array([Vector2(-4.6, -19.8), Vector2(4.6, -19.8), Vector2(6.4, -15.2), Vector2(5.8, -10.8), Vector2(4.4, -9.6), Vector2(-4.4, -9.6), Vector2(-5.8, -10.8), Vector2(-6.4, -15.2)]), data.helmet_color)
	_add_poly(self, PackedVector2Array([Vector2(6.2, -17.6), Vector2(6.4, -21.4), Vector2(3.8, -25.2), Vector2(5.1, -21.2), Vector2(4.4, -17.6)]), horn_black)  # right horn
	_add_poly(self, PackedVector2Array([Vector2(-6.2, -17.6), Vector2(-6.4, -21.4), Vector2(-3.8, -25.2), Vector2(-5.1, -21.2), Vector2(-4.4, -17.6)]), horn_black)  # left horn
	_add_poly(self, PackedVector2Array([Vector2(6.2, -17.6), Vector2(6.4, -21.4), Vector2(5.7, -21.5), Vector2(5.5, -17.7)]), horn_edge)  # right rim light
	_add_poly(self, PackedVector2Array([Vector2(-6.2, -17.6), Vector2(-6.4, -21.4), Vector2(-5.7, -21.5), Vector2(-5.5, -17.7)]), horn_edge)  # left rim light
	_add_poly(self, PackedVector2Array([Vector2(3.8, -24.8), Vector2(4.6, -26.0), Vector2(3.6, -27.2), Vector2(2.9, -25.8)]), plume)  # right plume
	_add_poly(self, PackedVector2Array([Vector2(-3.8, -24.8), Vector2(-4.6, -26.0), Vector2(-3.6, -27.2), Vector2(-2.9, -25.8)]), plume)  # left plume
	_add_poly(self, PackedVector2Array([Vector2(3.7, -25.3), Vector2(4.1, -26.0), Vector2(3.6, -26.7), Vector2(3.3, -25.9)]), plume_hi)  # right plume core
	_add_poly(self, PackedVector2Array([Vector2(-3.7, -25.3), Vector2(-4.1, -26.0), Vector2(-3.6, -26.7), Vector2(-3.3, -25.9)]), plume_hi)  # left plume core
	_add_poly(self, PackedVector2Array([Vector2(6.2, -15.8), Vector2(8.0, -14.8), Vector2(6.0, -13.8)]), horn_black)  # right side barb
	_add_poly(self, PackedVector2Array([Vector2(-6.2, -15.8), Vector2(-8.0, -14.8), Vector2(-6.0, -13.8)]), horn_black)  # left side barb
	_add_poly(self, PackedVector2Array([Vector2(-5.0, -15.6), Vector2(5.0, -15.6), Vector2(4.6, -13.2), Vector2(-4.6, -13.2)]), Color(0.03, 0.03, 0.05))  # recessed eye band
	_add_poly(self, PackedVector2Array([Vector2(0.5, -15.6), Vector2(4.0, -15.0), Vector2(3.8, -13.3), Vector2(0.3, -13.9)]), Color(0.90, 0.15, 0.15, 0.30))  # right eye glow
	_add_poly(self, PackedVector2Array([Vector2(-0.5, -15.6), Vector2(-4.0, -15.0), Vector2(-3.8, -13.3), Vector2(-0.3, -13.9)]), Color(0.90, 0.15, 0.15, 0.30))  # left eye glow
	_add_poly(self, PackedVector2Array([Vector2(0.9, -15.1), Vector2(3.5, -14.7), Vector2(3.3, -13.7), Vector2(0.7, -14.1)]), eye_red)  # right eye slit
	_add_poly(self, PackedVector2Array([Vector2(-0.9, -15.1), Vector2(-3.5, -14.7), Vector2(-3.3, -13.7), Vector2(-0.7, -14.1)]), eye_red)  # left eye slit
	_add_poly(self, PackedVector2Array([Vector2(-3.8, -19.0), Vector2(-1.0, -19.4), Vector2(-1.4, -18.2), Vector2(-4.2, -17.8)]), Color(0.40, 0.42, 0.50))  # helm sheen

	# Sword held forward — steel blade, aged-gold guard, red gem drawn last so the
	# blade base never covers it. Same pose/geometry family as the generic figure.
	var arm := Node2D.new()
	arm.name = "SwordArm"
	arm.position = Vector2(facing * 9, -6)
	arm.rotation = (-0.62 if facing == 1 else PI + 0.62)
	add_child(arm)
	_add_poly(arm, PackedVector2Array([Vector2(4.5, -3.9), Vector2(32.0, -2.1), Vector2(36.6, 0.8), Vector2(32.0, 3.1), Vector2(4.5, 4.9)]), Color(0, 0, 0, 0.28))  # blade drop shadow
	_add_poly(arm, PackedVector2Array([Vector2(-3.5, -1.6), Vector2(2.5, -1.6), Vector2(2.5, 1.6), Vector2(-3.5, 1.6)]), Color(0.24, 0.18, 0.14))  # grip
	_add_poly(arm, PackedVector2Array([Vector2(2.5, -4.6), Vector2(6.5, -4.6), Vector2(6.5, 4.6), Vector2(2.5, 4.6)]), data.sword_guard_color)  # gold guard
	_add_poly(arm, PackedVector2Array([Vector2(2.6, -4.5), Vector2(6.4, -4.5), Vector2(6.4, -3.65), Vector2(2.6, -3.65)]), data.sword_guard_color.lightened(0.35))  # guard highlight
	_add_poly(arm, PackedVector2Array([Vector2(6.5, -3.0), Vector2(30.0, -1.4), Vector2(34.5, 0.0), Vector2(30.0, 1.4), Vector2(6.5, 3.0)]), data.sword_blade_color)  # steel blade
	_add_poly(arm, PackedVector2Array([Vector2(7.0, -1.0), Vector2(29.5, -0.6), Vector2(29.5, 0.6), Vector2(7.0, 1.0)]), data.sword_blade_color.lightened(0.30))  # ridge
	_add_poly(arm, PackedVector2Array([Vector2(6.5, 1.75), Vector2(29.8, 0.95), Vector2(29.8, 1.35), Vector2(6.5, 2.45)]), data.sword_blade_color.darkened(0.30))  # lower shadow
	_add_poly(arm, PackedVector2Array([Vector2(4.5, -1.7), Vector2(6.0, 0.0), Vector2(4.5, 1.7), Vector2(3.0, 0.0)]), Color(0.45, 0.08, 0.10))  # gem outline
	_add_poly(arm, PackedVector2Array([Vector2(4.5, -1.2), Vector2(5.5, 0.0), Vector2(4.5, 1.2), Vector2(3.5, 0.0)]), Color(0.88, 0.14, 0.16))  # gem core
	_add_poly(arm, PackedVector2Array([Vector2(4.2, -0.5), Vector2(4.8, -0.5), Vector2(4.8, 0.2), Vector2(4.2, 0.2)]), Color(1.0, 0.85, 0.85))  # gem catchlight
	# Blade tip still reaches local x+34.5 — same as the generic figure.


## Racid's dedicated redraw (Racid.png reference). Same draw order and footprint
## as _build_styner: shadow -> crimson cape -> legs + blue tabard -> steel chest
## with gold wing crest -> pauldrons -> violet swept-back spiky hair -> blue
## glowing sword. Steel/crimson/royal-blue/blade/gold come from the data palette.
func _build_racid(data: CharacterData, facing: int) -> void:
	var gold := Color(0.78, 0.62, 0.28)        # gold trim / wing crest
	var gold_dark := Color(0.45, 0.34, 0.14)   # shaded gold
	var skin := data.skin_color
	var hair := data.hair_color                # violet
	var hair_dark := hair.darkened(0.25)
	var hair_light := hair.lightened(0.22)
	var steel := data.armor_color              # silver steel (data)
	var cape := data.cape_color                # crimson (data)
	var blue := data.band_color                # royal-blue tunic (data)
	var blade := data.sword_blade_color        # blue glow (data)

	# Contact shadow — same footprint as the generic figure.
	_add_poly(self, _ellipse_polygon(12.5, 4.8), Color(0, 0, 0, 0.30), Vector2(4, 9))
	_add_poly(self, _ellipse_polygon(7.0, 2.4), Color(0, 0, 0, 0.28), Vector2(3, 12))

	# Cape — crimson behind everything, with an inner shade and fold lines.
	_add_poly(self, PackedVector2Array([Vector2(-11.0, -9.0), Vector2(11.0, -9.0), Vector2(14.5, 1.5), Vector2(11.5, 13.5), Vector2(4.6, 16.0), Vector2(0.0, 16.8), Vector2(-4.6, 16.0), Vector2(-11.5, 13.5), Vector2(-14.5, 1.5)]), cape)
	_add_poly(self, PackedVector2Array([Vector2(-8.0, -8.5), Vector2(8.0, -8.5), Vector2(11.0, 1.5), Vector2(8.5, 12.2), Vector2(3.5, 14.2), Vector2(0.0, 14.8), Vector2(-3.5, 14.2), Vector2(-8.5, 12.2), Vector2(-11.0, 1.5)]), cape.darkened(0.30))
	_add_poly(self, PackedVector2Array([Vector2(5.0, -8.5), Vector2(10.5, -8.5), Vector2(14.0, 1.5), Vector2(11.0, 13.0), Vector2(4.5, 15.5), Vector2(2.0, 15.9)]), cape.darkened(0.45))
	_add_poly(self, PackedVector2Array([Vector2(-9.8, -7.0), Vector2(-8.6, -7.0), Vector2(-10.4, 8.0), Vector2(-11.6, 7.6)]), cape.lightened(0.14))  # faint left sheen
	_add_poly(self, PackedVector2Array([Vector2(-6.5, -6.0), Vector2(-5.8, -6.2), Vector2(-7.2, 10.5), Vector2(-8.0, 10.2)]), cape.darkened(0.50))  # fold L
	_add_poly(self, PackedVector2Array([Vector2(5.8, -6.2), Vector2(6.5, -6.0), Vector2(8.0, 10.2), Vector2(7.2, 10.5)]), cape.darkened(0.50))  # fold R

	# Neck — skin, drawn early so the chest overlaps its base and the chin its top.
	_add_poly(self, PackedVector2Array([Vector2(-2.0, -10.5), Vector2(2.0, -10.5), Vector2(2.2, -8.0), Vector2(-2.2, -8.0)]), skin.darkened(0.08))

	# Legs — steel cuisses, knee cops, near-black boots (same geometry as Iolin's).
	var boot_dark := Color(0.12, 0.12, 0.16)
	_add_poly(self, PackedVector2Array([Vector2(-7.4, 3.5), Vector2(-1.4, 3.5), Vector2(-1.6, 12.0), Vector2(-6.6, 12.0)]), steel)
	_add_poly(self, PackedVector2Array([Vector2(1.4, 3.5), Vector2(7.4, 3.5), Vector2(6.6, 12.0), Vector2(1.6, 12.0)]), steel)
	_add_poly(self, PackedVector2Array([Vector2(-6.9, 6.0), Vector2(-1.9, 6.0), Vector2(-1.7, 8.2), Vector2(-7.1, 8.2)]), steel.lightened(0.15))
	_add_poly(self, PackedVector2Array([Vector2(1.9, 6.0), Vector2(6.9, 6.0), Vector2(7.1, 8.2), Vector2(1.7, 8.2)]), steel.lightened(0.15))
	_add_poly(self, PackedVector2Array([Vector2(-7.0, 11.4), Vector2(-1.6, 11.4), Vector2(-1.3, 14.3), Vector2(-7.5, 14.3)]), boot_dark)
	_add_poly(self, PackedVector2Array([Vector2(1.6, 11.4), Vector2(7.0, 11.4), Vector2(7.5, 14.3), Vector2(1.3, 14.3)]), boot_dark)
	_add_poly(self, PackedVector2Array([Vector2(-1.4, 3.5), Vector2(1.4, 3.5), Vector2(1.4, 12.0), Vector2(-1.4, 12.0)]), steel.darkened(0.40))  # leg gap

	# Royal-blue tabard hanging over the legs, with a darker right half + belt.
	_add_poly(self, PackedVector2Array([Vector2(-3.4, 3.6), Vector2(3.4, 3.6), Vector2(2.8, 12.5), Vector2(0.0, 13.6), Vector2(-2.8, 12.5)]), blue)
	_add_poly(self, PackedVector2Array([Vector2(0.0, 3.6), Vector2(3.4, 3.6), Vector2(2.8, 12.5), Vector2(0.0, 13.6)]), blue.darkened(0.25))
	_add_poly(self, PackedVector2Array([Vector2(-8.2, 3.2), Vector2(8.2, 3.2), Vector2(7.8, 4.9), Vector2(-7.8, 4.9)]), Color(0.20, 0.16, 0.14))  # leather belt
	_add_poly(self, PackedVector2Array([Vector2(-1.1, 3.3), Vector2(1.1, 3.3), Vector2(1.1, 4.8), Vector2(-1.1, 4.8)]), gold)  # belt buckle

	# Chest — steel plate with a gold collar and a centered gold wing crest.
	_add_poly(self, PackedVector2Array([Vector2(-10.5, -8.5), Vector2(10.5, -8.5), Vector2(9.2, 1.5), Vector2(7.6, 4.8), Vector2(-7.6, 4.8), Vector2(-9.2, 1.5)]), steel)
	_add_poly(self, PackedVector2Array([Vector2(-9.6, -7.8), Vector2(-4.0, -7.8), Vector2(-4.6, -2.0), Vector2(-9.0, -2.4)]), steel.lightened(0.18))  # sheen
	_add_poly(self, PackedVector2Array([Vector2(4.0, -7.8), Vector2(9.6, -7.8), Vector2(9.0, -2.4), Vector2(4.6, -2.0)]), steel.darkened(0.22))  # right shade
	_add_poly(self, PackedVector2Array([Vector2(-7.6, 3.6), Vector2(7.6, 3.6), Vector2(7.2, 4.8), Vector2(-7.2, 4.8)]), steel.darkened(0.35))  # bottom rim
	_add_poly(self, PackedVector2Array([Vector2(-6.0, -8.3), Vector2(6.0, -8.3), Vector2(5.6, -7.1), Vector2(-5.6, -7.1)]), gold)  # gold collar
	_add_poly(self, PackedVector2Array([Vector2(0.0, -5.6), Vector2(1.3, -4.2), Vector2(0.0, -2.8), Vector2(-1.3, -4.2)]), gold)  # crest center
	_add_poly(self, PackedVector2Array([Vector2(-1.1, -4.6), Vector2(-4.2, -5.6), Vector2(-4.0, -4.2), Vector2(-1.1, -3.7)]), gold)  # crest wing L
	_add_poly(self, PackedVector2Array([Vector2(1.1, -4.6), Vector2(4.2, -5.6), Vector2(4.0, -4.2), Vector2(1.1, -3.7)]), gold)  # crest wing R

	# Pauldrons — steel plates with gold top trim (same geometry as Styner's).
	_add_poly(self, PackedVector2Array([Vector2(-8.8, -9.9), Vector2(-14.6, -8.5), Vector2(-15.0, -4.6), Vector2(-9.6, -5.4)]), steel)
	_add_poly(self, PackedVector2Array([Vector2(8.8, -9.9), Vector2(14.6, -8.5), Vector2(15.0, -4.6), Vector2(9.6, -5.4)]), steel)
	_add_poly(self, PackedVector2Array([Vector2(-8.6, -10.1), Vector2(-14.6, -8.7), Vector2(-14.5, -8.0), Vector2(-8.7, -9.3)]), gold)
	_add_poly(self, PackedVector2Array([Vector2(8.6, -10.1), Vector2(14.6, -8.7), Vector2(14.5, -8.0), Vector2(8.7, -9.3)]), gold)
	_add_poly(self, PackedVector2Array([Vector2(-9.3, -8.9), Vector2(-13.9, -7.8), Vector2(-13.7, -7.0), Vector2(-9.5, -7.9)]), steel.lightened(0.20))
	_add_poly(self, PackedVector2Array([Vector2(9.3, -8.9), Vector2(13.9, -7.8), Vector2(13.7, -7.0), Vector2(9.5, -7.9)]), steel.lightened(0.12))
	_add_poly(self, PackedVector2Array([Vector2(-9.6, -5.4), Vector2(-15.0, -4.6), Vector2(-14.6, -3.4), Vector2(-9.8, -4.2)]), steel.darkened(0.40))
	_add_poly(self, PackedVector2Array([Vector2(9.6, -5.4), Vector2(15.0, -4.6), Vector2(14.6, -3.4), Vector2(9.8, -4.2)]), steel.darkened(0.40))

	# Head — skin face with dark eyes, then violet swept-back spiky hair on top
	# (dark under-layer spikes, violet main mass, light highlights, side sweeps).
	_add_poly(self, PackedVector2Array([Vector2(-4.2, -18.5), Vector2(4.2, -18.5), Vector2(4.8, -14.5), Vector2(3.8, -11.0), Vector2(1.5, -9.8), Vector2(-1.5, -9.8), Vector2(-3.8, -11.0), Vector2(-4.8, -14.5)]), skin)
	_add_poly(self, PackedVector2Array([Vector2(1.0, -18.0), Vector2(4.2, -18.5), Vector2(4.8, -14.5), Vector2(3.8, -11.0), Vector2(1.5, -9.8), Vector2(1.0, -12.0)]), skin.darkened(0.12))  # right cheek shade
	_add_poly(self, PackedVector2Array([Vector2(1.0, -15.0), Vector2(3.0, -15.0), Vector2(3.0, -13.0), Vector2(1.0, -13.0)]), Color(0.10, 0.08, 0.12))  # right eye
	_add_poly(self, PackedVector2Array([Vector2(-3.0, -15.0), Vector2(-1.0, -15.0), Vector2(-1.0, -13.0), Vector2(-3.0, -13.0)]), Color(0.10, 0.08, 0.12))  # left eye
	_add_poly(self, PackedVector2Array([Vector2(-5.8, -14.5), Vector2(-6.2, -18.0), Vector2(-4.2, -22.0), Vector2(-2.0, -19.0), Vector2(0.0, -22.5), Vector2(2.0, -19.0), Vector2(4.2, -22.0), Vector2(6.2, -18.0), Vector2(5.8, -14.5), Vector2(4.5, -15.5), Vector2(2.5, -14.8), Vector2(0.0, -16.0), Vector2(-2.5, -14.8), Vector2(-4.5, -15.5)]), hair_dark)  # spiky under-layer
	_add_poly(self, PackedVector2Array([Vector2(-5.2, -15.0), Vector2(-5.6, -18.0), Vector2(-3.8, -21.5), Vector2(-1.8, -19.0), Vector2(0.0, -22.0), Vector2(1.8, -19.0), Vector2(3.8, -21.5), Vector2(5.6, -18.0), Vector2(5.2, -15.0), Vector2(4.0, -16.0), Vector2(2.0, -15.2), Vector2(0.0, -16.4), Vector2(-2.0, -15.2), Vector2(-4.0, -16.0)]), hair)  # main violet mass
	_add_poly(self, PackedVector2Array([Vector2(-3.0, -20.5), Vector2(-2.2, -21.8), Vector2(-1.8, -20.0)]), hair_light)  # highlight L
	_add_poly(self, PackedVector2Array([Vector2(1.8, -20.0), Vector2(2.2, -21.8), Vector2(3.0, -20.5)]), hair_light)  # highlight R
	_add_poly(self, PackedVector2Array([Vector2(-0.4, -21.5), Vector2(0.0, -22.8), Vector2(0.4, -21.5)]), hair_light)  # highlight center
	_add_poly(self, PackedVector2Array([Vector2(5.0, -16.0), Vector2(7.0, -14.5), Vector2(5.2, -13.5)]), hair)  # side sweep R
	_add_poly(self, PackedVector2Array([Vector2(-5.0, -16.0), Vector2(-7.0, -14.5), Vector2(-5.2, -13.5)]), hair)  # side sweep L

	# Sword — blue glowing blade: soft glow halo first, then grip, gold guard,
	# blade, ridge, lower shadow, and a blue gem drawn last.
	var arm := Node2D.new()
	arm.name = "SwordArm"
	arm.position = Vector2(facing * 9, -6)
	arm.rotation = (-0.62 if facing == 1 else PI + 0.62)
	add_child(arm)
	_add_poly(arm, PackedVector2Array([Vector2(5.0, -4.6), Vector2(31.0, -2.6), Vector2(36.5, 0.0), Vector2(31.0, 2.6), Vector2(5.0, 4.6)]), Color(blade.r, blade.g, blade.b, 0.20))  # glow halo
	_add_poly(arm, PackedVector2Array([Vector2(-3.5, -1.6), Vector2(2.5, -1.6), Vector2(2.5, 1.6), Vector2(-3.5, 1.6)]), Color(0.20, 0.16, 0.22))  # grip
	_add_poly(arm, PackedVector2Array([Vector2(2.5, -4.6), Vector2(6.5, -4.6), Vector2(6.5, 4.6), Vector2(2.5, 4.6)]), data.sword_guard_color)  # gold guard
	_add_poly(arm, PackedVector2Array([Vector2(2.6, -4.5), Vector2(6.4, -4.5), Vector2(6.4, -3.65), Vector2(2.6, -3.65)]), data.sword_guard_color.lightened(0.30))  # guard highlight
	_add_poly(arm, PackedVector2Array([Vector2(6.5, -3.0), Vector2(30.0, -1.4), Vector2(34.5, 0.0), Vector2(30.0, 1.4), Vector2(6.5, 3.0)]), blade)  # blue blade
	_add_poly(arm, PackedVector2Array([Vector2(7.0, -1.0), Vector2(29.5, -0.6), Vector2(29.5, 0.6), Vector2(7.0, 1.0)]), blade.lightened(0.35))  # ridge
	_add_poly(arm, PackedVector2Array([Vector2(6.5, 1.75), Vector2(29.8, 0.95), Vector2(29.8, 1.35), Vector2(6.5, 2.45)]), blade.darkened(0.30))  # lower shadow
	_add_poly(arm, PackedVector2Array([Vector2(4.5, -1.7), Vector2(6.0, 0.0), Vector2(4.5, 1.7), Vector2(3.0, 0.0)]), Color(0.10, 0.20, 0.45))  # gem outline
	_add_poly(arm, PackedVector2Array([Vector2(4.5, -1.2), Vector2(5.5, 0.0), Vector2(4.5, 1.2), Vector2(3.5, 0.0)]), blade)  # gem core
	_add_poly(arm, PackedVector2Array([Vector2(4.2, -0.5), Vector2(4.8, -0.5), Vector2(4.8, 0.2), Vector2(4.2, 0.2)]), Color(0.85, 0.95, 1.0))  # gem catchlight
	# Blade tip still reaches local x+34.5 — same as the generic figure.
