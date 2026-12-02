class_name SettingsButton
extends Control
## The visible way into settings: a small frosted circle with three dots in the
## top-right corner. Quiet at rest, it highlights the moment a finger lands
## (not on release) and commits on release inside its padded hit area, so a
## finger can slide off to cancel. A small green dot shows while the senses
## are live, so sharing is never invisible.

signal pressed

const C_FILL := Color(0.985, 0.958, 0.92, 0.55)
const C_FILL_DOWN := Color(0.985, 0.958, 0.92, 0.9)
const C_INK := Color(0.25, 0.18, 0.12, 0.8)
const C_LIVE := Color(0.33, 0.62, 0.38)
const C_RIM := Color(1, 1, 1, 0.5)
const RADIUS := 30.0
const HIT := 96.0       # padded hit area, about 14 mm on a 1080p phone
const EDGE := 20.0

var live := false:
	set(v):
		live = v
		queue_redraw()

var _down := false
var _inside := false


func _ready() -> void:
	custom_minimum_size = Vector2(HIT, HIT)
	size = Vector2(HIT, HIT)
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	position = Vector2(get_viewport_rect().size.x - HIT - EDGE + (HIT / 2 - RADIUS), EDGE - (HIT / 2 - RADIUS))
	mouse_filter = Control.MOUSE_FILTER_STOP
	get_viewport().size_changed.connect(_place)
	_place()


func _place() -> void:
	var vp := get_viewport_rect().size
	position = Vector2(vp.x - HIT - EDGE + (HIT / 2 - RADIUS), EDGE - (HIT / 2 - RADIUS))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_down = true
			_inside = true
			queue_redraw()
		elif _down:
			_down = false
			queue_redraw()
			if _inside:
				pressed.emit()
		accept_event()
	elif event is InputEventMouseMotion and _down:
		var now_inside := Rect2(Vector2.ZERO, size).grow(16).has_point(event.position)
		if now_inside != _inside:
			_inside = now_inside
			queue_redraw()


func _draw() -> void:
	var c := size / 2
	var r := RADIUS * (0.95 if _down and _inside else 1.0)
	draw_circle(c, r, C_FILL_DOWN if _down and _inside else C_FILL, true, -1.0, true)
	draw_arc(c, r, 0, TAU, 48, C_RIM, 1.5, true)
	for i in 3:
		draw_circle(c + Vector2((i - 1) * 9.0, 0), 3.2, C_INK, true, -1.0, true)
	if live:
		draw_circle(c + Vector2(r * 0.72, -r * 0.72), 6.0, C_LIVE, true, -1.0, true)
		draw_arc(c + Vector2(r * 0.72, -r * 0.72), 6.0, 0, TAU, 24, Color(1, 1, 1, 0.9), 2.0, true)
