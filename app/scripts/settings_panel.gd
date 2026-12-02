class_name SettingsPanel
extends Control
## The one screen besides the cat, opened by a long press: version, a manual
## update check, and the debug clocks. Quiet by design: cream card, warm ink,
## the cat's orange only on the primary action. Tap outside or "Close" to leave.
## Sizes are in the 1600x720 base viewport (about 1.5x on a 1080p phone).

signal debug_toggled(on: bool)

# --- Tokens: every colour and size below comes from here ---------------------
const C_SCRIM := Color(0.24, 0.17, 0.11, 0.22)
const C_SURFACE := Color(0.985, 0.955, 0.915, 0.97)
const C_INK := Color(0.27, 0.19, 0.13)
const C_INK_SOFT := Color(0.45, 0.36, 0.28)
const C_LINE := Color(0.27, 0.19, 0.13, 0.14)
const C_ACCENT := Color(0.74, 0.42, 0.17)
const C_ACCENT_DOWN := Color(0.63, 0.35, 0.13)
const C_ACCENT_INK := Color(1.0, 0.98, 0.95)
const C_QUIET := Color(0.27, 0.19, 0.13, 0.06)
const C_QUIET_DOWN := Color(0.27, 0.19, 0.13, 0.12)
const C_FOCUS := Color(0.27, 0.19, 0.13, 0.85)
const SIZE_TITLE := 30
const SIZE_BODY := 24
const SIZE_SMALL := 21
const RADIUS := 18
const PAD := 32
const GAP := 14
const CONTROL_H := 72      # ~11 mm on a 6.5" phone: comfortably above 44 dp
const PANEL_W := 520.0
const FADE_S := 0.14

const STATUS := {
	"idle": "R1 only looks for updates when you ask.",
	"checking": "Checking GitHub.",
	"current": "You have the latest version.",
	"available": "Version %s is ready. It downloads in your browser; open the file to install.",
	"none": "No releases are published yet.",
	"no_apk": "Version %s has no Android file yet.",
	"limited": "GitHub is limiting checks right now. Try again in an hour.",
	"offline": "Couldn't reach GitHub. Check the connection and try again.",
}

var updater: Updater
var _status: Label
var _action: Button
var _debug: CheckButton
var _card: PanelContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	updater = Updater.new()
	add_child(updater)
	updater.changed.connect(_refresh)
	_build()
	_refresh()


func open(debug_on: bool) -> void:
	_debug.set_pressed_no_signal(debug_on)
	visible = true
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, FADE_S)
	# No grab_focus: on touch the ring is noise. Keyboard/controller focus still shows it.


func close() -> void:
	visible = false


func _gui_input(event: InputEvent) -> void:
	# A tap on the scrim (outside the card) closes the panel.
	if event is InputEventMouseButton and event.pressed and not _card.get_global_rect().has_point(event.position):
		close()
		accept_event()


func _on_action() -> void:
	if updater.state == "available":
		updater.open_download()
	else:
		updater.check()


func _refresh() -> void:
	var s := updater.state
	var text: String = STATUS.get(s, STATUS.offline)
	_status.text = text % updater.latest if "%s" in text else text
	_action.disabled = s == "checking"
	match s:
		"checking":
			_action.text = "Checking"
		"available":
			_action.text = "Download %s" % updater.latest
		"offline", "limited":
			_action.text = "Try again"
		_:
			_action.text = "Check for updates"


# --- Build -------------------------------------------------------------------

func _build() -> void:
	var scrim := ColorRect.new()
	scrim.color = C_SCRIM
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scrim)

	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", _box(C_SURFACE, RADIUS, PAD))
	_card.custom_minimum_size.x = PANEL_W
	_card.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_card.anchor_left = 1.0
	_card.offset_left = -PANEL_W - 40.0
	_card.offset_right = -40.0
	_card.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", GAP)
	_card.add_child(col)

	col.add_child(_label("R1", SIZE_TITLE, C_INK))
	col.add_child(_label("Version %s" % Updater.current_version(), SIZE_SMALL, C_INK_SOFT))
	col.add_child(_rule())
	_status = _label("", SIZE_BODY, C_INK)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.y = SIZE_BODY * 2.6
	col.add_child(_status)

	_action = _button("Check for updates", true)
	_action.pressed.connect(_on_action)
	col.add_child(_action)
	col.add_child(_rule())

	_debug = CheckButton.new()
	_debug.text = "Fast clocks and state overlay"
	_debug.custom_minimum_size.y = CONTROL_H
	_style_text(_debug, SIZE_BODY, C_INK)
	_debug.add_theme_stylebox_override("focus", _focus_box())
	_debug.toggled.connect(func(on: bool) -> void: debug_toggled.emit(on))
	col.add_child(_debug)

	var done := _button("Close", false)
	done.pressed.connect(close)
	col.add_child(done)


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	_style_text(l, size, color)
	return l


func _style_text(c: Control, size: int, color: Color) -> void:
	c.add_theme_font_size_override("font_size", size)
	c.add_theme_color_override("font_color", color)
	for k in ["font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		c.add_theme_color_override(k, color)
	c.add_theme_color_override("font_disabled_color", Color(color, 0.75))


func _button(text: String, primary: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = CONTROL_H
	_style_text(b, SIZE_BODY, C_ACCENT_INK if primary else C_INK)
	var base := C_ACCENT if primary else C_QUIET
	var down := C_ACCENT_DOWN if primary else C_QUIET_DOWN
	b.add_theme_stylebox_override("normal", _box(base, RADIUS - 6, 12))
	b.add_theme_stylebox_override("hover", _box(base.lerp(down, 0.4), RADIUS - 6, 12))
	b.add_theme_stylebox_override("pressed", _box(down, RADIUS - 6, 12))
	b.add_theme_stylebox_override("disabled", _box(Color(base, base.a * 0.5), RADIUS - 6, 12))
	b.add_theme_stylebox_override("focus", _focus_box())
	return b


func _box(color: Color, radius: int, pad: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	s.anti_aliasing = true
	return s


func _focus_box() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.draw_center = false
	s.set_border_width_all(3)
	s.border_color = C_FOCUS
	s.set_corner_radius_all(RADIUS - 4)
	s.expand_margin_left = 4
	s.expand_margin_right = 4
	s.expand_margin_top = 4
	s.expand_margin_bottom = 4
	return s


func _rule() -> ColorRect:
	var r := ColorRect.new()
	r.color = C_LINE
	r.custom_minimum_size.y = 2
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r
