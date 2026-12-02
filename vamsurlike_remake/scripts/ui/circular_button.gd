class_name CircularButton
extends Control


## A round button whose touchable area matches its visual shape exactly — taps are only accepted within the drawn circle (not the full control rect), so what you see is what you can hit. Used for the 혼 skill button in PlayerHud.

signal pressed


@export var radius: float = 40.0
@export var fill_color: Color = Color(0.35, 0.55, 1.0, 0.95)       # ready — bright blue
@export var disabled_color: Color = Color(0.42, 0.44, 0.52, 0.75)   # on cooldown — dimmed gray

var _label := "혼"
var _is_ready := true
var _text_label: Label = null


func _ready() -> void:
	custom_minimum_size = Vector2(radius * 2.0, radius * 2.0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Display-only text child — ignores input so taps pass through to the parent's hit test.
	_text_label = Label.new()
	_text_label.name = "Label"
	_text_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_text_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_text_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text_label.text = _label
	add_child(_text_label)
	queue_redraw()


func set_label(text: String) -> void:
	if _label == text:
		return
	_label = text
	if is_instance_valid(_text_label):
		_text_label.text = text
	queue_redraw()


func set_ready(is_ready: bool) -> void:
	if _is_ready == is_ready:
		return
	_is_ready = is_ready
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	# gui_input events carry LOCAL coordinates — do not subtract the node position.
	var pos := Vector2.ZERO
	if event is InputEventScreenTouch:
		if not event.pressed:
			return
		pos = event.position
	elif event is InputEventMouseButton:
		if not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
			return
		pos = event.position
	else:
		return
	# Touch area == visual shape: only accept taps inside the drawn circle.
	var center := Vector2(size.x * 0.5, size.y * 0.5)
	if pos.distance_to(center) > radius:
		return
	pressed.emit()


func _draw() -> void:
	var center := Vector2(size.x * 0.5, size.y * 0.5)
	# Outer ring — thin light rim so the circle reads against the dark background
	draw_circle(center, radius, Color(1.0, 1.0, 1.0, 0.35))
	# Inner fill — bright when ready, dimmed while on cooldown
	var fill := fill_color if _is_ready else disabled_color
	draw_circle(center, radius - 4.0, fill)
