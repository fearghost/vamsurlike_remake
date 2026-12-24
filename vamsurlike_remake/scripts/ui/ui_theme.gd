extends RefCounted

## Shared dark-fantasy UI kit for menu screens (main menu, character select,
## game over, dialogue box). Screens apply these helpers in _ready() so the
## .tscn files stay layout-only skeletons and the palette lives in one place.
## Look: near-black blue-slate base, warm gold accents (titles, hover borders,
## dividers), rounded steel-bordered panels, radial bloom + edge vignette.

# --- Palette ---------------------------------------------------------------
const BG_DEEP := Color(0.035, 0.045, 0.065)      # near-black blue-slate base
const PANEL := Color(0.10, 0.125, 0.17, 0.95)    # button / card body
const PANEL_HOVER := Color(0.16, 0.21, 0.30)     # hover fill
const PANEL_PRESSED := Color(0.07, 0.09, 0.13)   # pressed fill
const BORDER_STEEL := Color(0.38, 0.42, 0.50)    # resting border
const GOLD := Color(0.85, 0.68, 0.32)            # titles / accents
const GOLD_DIM := Color(0.55, 0.44, 0.22)        # dividers / subtle accents
const TEXT := Color(0.91, 0.89, 0.84)            # warm off-white body text
const CRIMSON := Color(0.78, 0.24, 0.20)         # death / danger accent

# Pre-mixed soft glows for the radial bloom overlays (low alpha).
const GOLD_GLOW := Color(0.85, 0.68, 0.32, 0.13)
const CRIMSON_GLOW := Color(0.78, 0.24, 0.20, 0.12)
const STEEL_GLOW := Color(0.38, 0.42, 0.50, 0.10)


# --- Buttons ---------------------------------------------------------------

## Restyles a Button with the kit look: rounded steel panel, gold hover border,
## dimmed disabled state (used by the main menu's save-dependent Continue).
static func style_button(btn: Button, font_size: int = 20) -> void:
	btn.add_theme_stylebox_override("normal", _button_box(PANEL, BORDER_STEEL))
	btn.add_theme_stylebox_override("hover", _button_box(PANEL_HOVER, GOLD))
	btn.add_theme_stylebox_override("pressed", _button_box(PANEL_PRESSED, GOLD_DIM))
	var focus_box := _button_box(Color(0, 0, 0, 0), GOLD)
	focus_box.set_border_width_all(2)
	btn.add_theme_stylebox_override("focus", focus_box)
	btn.add_theme_stylebox_override("disabled", _button_box(Color(0.06, 0.07, 0.09, 0.6), Color(0.22, 0.24, 0.28)))
	btn.add_theme_color_override("font_color", TEXT)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.97, 0.88))
	btn.add_theme_color_override("font_pressed_color", Color(0.78, 0.75, 0.68))
	btn.add_theme_color_override("font_focus_color", TEXT)
	btn.add_theme_color_override("font_disabled_color", Color(0.45, 0.45, 0.45, 0.7))
	btn.add_theme_font_size_override("font_size", font_size)


static func _button_box(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 18.0
	sb.content_margin_right = 18.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0
	return sb


# --- Text ------------------------------------------------------------------

## Styles a Label as a screen title: large, colored, dark outline + drop shadow
## so it stays readable over the bloom/vignette overlays.
static func style_title(label: Label, color: Color, font_size: int = 56) -> void:
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	label.add_theme_constant_override("outline_size", 8)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	label.add_theme_constant_override("shadow_offset_x", 0)
	label.add_theme_constant_override("shadow_offset_y", 4)
	label.add_theme_constant_override("shadow_outline_size", 4)


# --- Overlays --------------------------------------------------------------

## Full-rect radial overlay built from a GradientTexture2D (FILL_RADIAL with
## UV-space fill_from/fill_to). Use for vignettes (transparent center -> dark
## edges) and soft blooms (bright center -> transparent edges). Insert right
## after the background node so UI stays crisp; mouse_filter is IGNORE so
## clicks pass through to the controls underneath.
static func make_radial_overlay(inner: Color, outer: Color, center: Vector2 = Vector2(0.5, 0.5), radius: float = 0.7) -> TextureRect:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 1.0])
	grad.colors = PackedColorArray([inner, outer])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = center
	tex.fill_to = center + Vector2(radius, 0.0)
	tex.width = 256
	tex.height = 256
	var tr := TextureRect.new()
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


## Dark rounded panel used behind character-select knight columns.
static func make_card() -> Panel:
	var card := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.085, 0.12, 0.9)
	sb.border_color = Color(0.30, 0.33, 0.40)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	card.add_theme_stylebox_override("panel", sb)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return card


# --- Backdrop art & ornate frames (menu overhaul) ------------------------------

const BG_MAIN_MENU := "res://assets/ui/menu_bg.png"
const TITLE_LOGO := "res://assets/ui/title_logo.png"
const EMBLEM_SWORD := "res://assets/ui/emblem_sword.png"
const BUTTON_FRAME := "res://assets/ui/button_frame.png"
const CARD_FRAME := "res://assets/ui/card_frame.png"


## Full-rect backdrop TextureRect stretching a PNG artwork over the screen.
## darken < 1.0 scales the art down (secondary screens) so foreground UI stays
## readable. Mouse clicks pass through; insert right after the Background node.
static func make_backdrop(tex_path: String, darken := 1.0) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = load(tex_path) as Texture2D
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if darken < 1.0:
		tr.modulate = Color(darken, darken, darken)
	return tr


## Centered decorative-art TextureRect (title logo / emblem): sized to
## target_width keeping aspect, positioned so `center` is the node's center.
static func make_centered_art(tex_path: String, center: Vector2, target_width: float) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = load(tex_path) as Texture2D
	var tex_size := tr.texture.get_size()
	var art_size := Vector2(target_width, target_width * tex_size.y / tex_size.x)
	tr.size = art_size
	tr.position = center - art_size * 0.5
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


## Ornate button: 9-slice StyleBoxTexture from a frame PNG. Per-state looks are
## tinted via modulate_color (no per-state textures). The frame art keeps every
## decoration inside the border bands, so stretching never distorts them.
static func style_button_ornate(btn: Button, frame_path: String, font_size: int = 20, margin := 8.0) -> void:
	var tex := load(frame_path) as Texture2D
	btn.add_theme_stylebox_override("normal", _ornate_box(tex, margin, Color(1, 1, 1)))
	btn.add_theme_stylebox_override("hover", _ornate_box(tex, margin, Color(1.30, 1.24, 1.08)))
	btn.add_theme_stylebox_override("pressed", _ornate_box(tex, margin, Color(0.72, 0.72, 0.80)))
	btn.add_theme_stylebox_override("disabled", _ornate_box(tex, margin, Color(0.45, 0.45, 0.52, 0.85)))
	var focus_box := _button_box(Color(0, 0, 0, 0), GOLD)
	focus_box.set_border_width_all(2)
	btn.add_theme_stylebox_override("focus", focus_box)
	btn.add_theme_color_override("font_color", TEXT)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.95, 0.80))
	btn.add_theme_color_override("font_pressed_color", Color(0.85, 0.80, 0.68))
	btn.add_theme_color_override("font_focus_color", TEXT)
	btn.add_theme_color_override("font_disabled_color", Color(0.45, 0.45, 0.45, 0.7))
	btn.add_theme_font_size_override("font_size", font_size)


static func _ornate_box(tex: Texture2D, margin: float, mod: Color) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.set_texture_margin_all(margin)
	sb.modulate_color = mod
	sb.content_margin_left = 18.0
	sb.content_margin_right = 18.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	return sb


## Character-select column card: the frame art is generated at the exact card
## size (320x455) and used 1:1 (no 9-slice), so flourishes/studs stay crisp.
## Same contract as make_card(): insert behind the column content.
static func make_card_art(rect: Rect2) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = load(CARD_FRAME) as Texture2D
	tr.position = rect.position
	tr.size = rect.size
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr
