class_name SettingsPanel
extends Control
## The one screen besides the cat. Opened by the settings button (top right)
## or a long press. Two groups: the app (version, updates, debug clocks) and
## the senses (share camera and mic with the laptop, its address, what is sent).
##
## Motion: a critically damped spring (damping 1.0, response 0.35 s) slides the
## card in from the right edge, where the button lives, and back out the same
## way. A new tap retargets the spring from its current value, so it can be
## reversed mid-flight. The scrim dims the room because this is a modal task.
## Sizes are in the 1600x720 base viewport (about 1.5x on a 1080p phone).

signal debug_toggled(on: bool)

# --- Tokens --------------------------------------------------------------------
const C_SCRIM := Color(0.20, 0.14, 0.09, 0.26)
const C_SURFACE := Color(0.985, 0.958, 0.92, 0.985)
const C_INK := Color(0.25, 0.18, 0.12)
const C_INK_SOFT := Color(0.45, 0.36, 0.28)
const C_LINE := Color(0.25, 0.18, 0.12, 0.12)
const C_ACCENT := Color(0.74, 0.42, 0.17)
const C_ACCENT_DOWN := Color(0.62, 0.34, 0.12)
const C_ACCENT_INK := Color(1.0, 0.98, 0.95)
const C_QUIET := Color(0.25, 0.18, 0.12, 0.06)
const C_QUIET_DOWN := Color(0.25, 0.18, 0.12, 0.13)
const C_FIELD := Color(1, 1, 1, 0.75)
const C_FOCUS := Color(0.25, 0.18, 0.12, 0.85)
const C_LIVE := Color(0.24, 0.47, 0.27)
const SIZE_TITLE := 30
const SIZE_HEAD := 24
const SIZE_BODY := 22
const SIZE_SMALL := 19
const RADIUS := 22
const PAD := 32
const GAP := 14
const COL_GAP := 40
const CONTROL_H := 68
const CARD_W := 1040.0
const EDGE := 24.0
const TOP := 110.0
const SPRING_RESPONSE := 0.35

const UPDATE_TEXT := {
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
var senses: Senses

var _card: PanelContainer
var _scrim: ColorRect
var _update_status: Label
var _update_btn: Button
var _debug: CheckButton
var _share: CheckButton
var _address: LineEdit
var _senses_status: Label
var _preview: TextureRect
var _preview_box: HBoxContainer
var _senses_sub: Label
var _font: SystemFont
var _font_strong: SystemFont

var _p := 0.0        # 0 hidden .. 1 shown (spring value)
var _v := 0.0        # spring velocity
var _target := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_process(false)
	updater = Updater.new()
	add_child(updater)
	updater.changed.connect(_refresh)
	_font = _system_font(400)
	_font_strong = _system_font(600)
	_build()
	_refresh()


func attach_senses(s: Senses) -> void:
	senses = s
	senses.changed.connect(_refresh)
	_address.text = senses.address
	_share.set_pressed_no_signal(senses.enabled)
	_refresh()


func is_open() -> bool:
	return _target > 0.5


func open(debug_on: bool) -> void:
	_debug.set_pressed_no_signal(debug_on)
	_target = 1.0
	visible = true
	set_process(true)


func close() -> void:
	_target = 0.0
	_address.release_focus()
	set_process(true)


func toggle(debug_on: bool) -> void:
	if is_open():
		close()
	else:
		open(debug_on)


func _process(delta: float) -> void:
	# Critically damped spring toward _target, integrated in small steps.
	var omega := TAU / SPRING_RESPONSE
	var t := delta
	while t > 0.0:
		var h := minf(t, 1.0 / 240.0)
		var a := -omega * omega * (_p - _target) - 2.0 * omega * _v
		_v += a * h
		_p += _v * h
		t -= h
	if absf(_p - _target) < 0.001 and absf(_v) < 0.01:
		_p = _target
		_v = 0.0
		set_process(false)
		if _target == 0.0:
			visible = false
	_apply()


## Jump straight to fully open (captures and tests).
func snap_open() -> void:
	open(_debug.button_pressed)
	_p = 1.0
	_v = 0.0
	_apply()


func _apply() -> void:
	var shown := clampf(_p, 0.0, 1.0)
	_scrim.color = Color(C_SCRIM, C_SCRIM.a * shown)
	_card.position = Vector2(size.x - CARD_W - EDGE + (1.0 - shown) * (CARD_W + EDGE * 2.0), TOP)
	_card.modulate.a = clampf(shown * 1.6, 0.0, 1.0)
	if _card.size.y > _card.get_combined_minimum_size().y + 1.0:
		_fit()


func _gui_input(event: InputEvent) -> void:
	# A tap on the dimmed room (outside the card) closes the panel.
	if event is InputEventMouseButton and event.pressed and not _card.get_global_rect().has_point(event.position):
		close()
		accept_event()


func _refresh() -> void:
	var s := updater.state
	var text: String = UPDATE_TEXT.get(s, UPDATE_TEXT.offline)
	_update_status.text = text % updater.latest if "%s" in text else text
	_update_btn.disabled = s == "checking"
	match s:
		"checking":
			_update_btn.text = "Checking"
		"available":
			_update_btn.text = "Download %s" % updater.latest
		"offline", "limited":
			_update_btn.text = "Try again"
		_:
			_update_btn.text = "Check for updates"
	if senses == null:
		return
	_share.set_pressed_no_signal(senses.enabled)
	_senses_sub.text = "On while R1 is open" if senses.enabled else "Off until you turn it on"
	_senses_status.text = senses_text(senses.state, senses.address, senses.rtt)
	_senses_status.add_theme_color_override("font_color", C_LIVE if senses.state == "live" else C_INK)
	_preview_box.visible = senses.state == "live"
	if senses.state == "live":
		_preview.texture = senses.preview()
	_fit.call_deferred()


## Wrapped labels report a tall minimum before layout; shrink the card to its content.
func _fit() -> void:
	_card.size = Vector2(CARD_W, 0)
	_card.reset_size()


static func senses_text(state: String, address: String, rtt: Dictionary) -> String:
	match state:
		"asking":
			return "Allow camera and microphone to start sharing."
		"denied":
			return "Camera or microphone access is off. Allow both for R1 in Android settings, then turn sharing on again."
		"no_camera":
			return "This phone has no camera R1 can use."
		"connecting":
			return "Connecting to %s." % address
		"retrying":
			return "Can't reach the laptop at %s. Trying again." % address
		"live":
			if int(rtt.get("last", -1)) < 0:
				return "Sharing with the laptop."
			return "Sharing with the laptop. Round trip %d ms, slowest %d ms." % [rtt.last, rtt.p95]
		_:
			if address == "":
				return "Enter the address the orchestrator prints, then turn sharing on."
			return "Not sharing."


func _on_share(on: bool) -> void:
	if senses == null:
		return
	if on and SensesProtocol.ws_url(_address.text) == "":
		_share.set_pressed_no_signal(false)
		_senses_status.text = "Enter the laptop's address first."
		_address.grab_focus()
		return
	senses.address = _address.text.strip_edges()
	senses.set_enabled(on)


func _on_address_done(_text: String = "") -> void:
	if senses and _address.text.strip_edges() != senses.address:
		senses.set_address(_address.text)
	_refresh()


func _on_update() -> void:
	if updater.state == "available":
		updater.open_download()
	else:
		updater.check()


# --- Build -----------------------------------------------------------------------

func _build() -> void:
	_scrim = ColorRect.new()
	_scrim.color = C_SCRIM
	_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_scrim)

	_card = PanelContainer.new()
	var card_box := _box(C_SURFACE, RADIUS, PAD)
	card_box.shadow_color = Color(0.2, 0.12, 0.06, 0.18)
	card_box.shadow_size = 24
	card_box.shadow_offset = Vector2(0, 8)
	_card.add_theme_stylebox_override("panel", card_box)
	_card.custom_minimum_size.x = CARD_W
	_card.position = Vector2(4000, TOP)
	add_child(_card)

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", COL_GAP)
	_card.add_child(cols)
	var app := _column(cols)
	var sense := _column(cols)

	# App group.
	app.add_child(_label("R1", SIZE_TITLE, C_INK, true))
	app.add_child(_label("Version %s" % Updater.current_version(), SIZE_SMALL, C_INK_SOFT))
	app.add_child(_rule())
	_update_status = _wrap(_label("", SIZE_BODY, C_INK), 2.6)
	app.add_child(_update_status)
	_update_btn = _button("Check for updates", true)
	_update_btn.pressed.connect(_on_update)
	app.add_child(_update_btn)
	app.add_child(_rule())
	_debug = _toggle("Fast clocks and state overlay")
	_debug.toggled.connect(func(on: bool) -> void: debug_toggled.emit(on))
	app.add_child(_debug)
	_fit.call_deferred()

	# Senses group: the address sits near the top so the keyboard never hides it.
	sense.add_child(_label("Senses", SIZE_TITLE, C_INK, true))
	_senses_sub = _label("", SIZE_SMALL, C_INK_SOFT)
	sense.add_child(_senses_sub)
	sense.add_child(_rule())
	_address = LineEdit.new()
	_address.placeholder_text = "Laptop address, like 192.168.1.20:8000"
	_address.custom_minimum_size.y = CONTROL_H - 8
	_address.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	_address.add_theme_font_override("font", _font)
	_address.add_theme_font_size_override("font_size", SIZE_BODY)
	_address.add_theme_color_override("font_color", C_INK)
	_address.add_theme_color_override("font_placeholder_color", C_INK_SOFT)
	_address.add_theme_color_override("caret_color", C_INK)
	_address.add_theme_stylebox_override("normal", _box(C_FIELD, RADIUS - 10, 14))
	_address.add_theme_stylebox_override("focus", _focus_box())
	_address.text_submitted.connect(_on_address_done)
	_address.focus_exited.connect(_on_address_done)
	sense.add_child(_address)
	_share = _toggle("Share camera and mic with the laptop")
	_share.toggled.connect(_on_share)
	sense.add_child(_share)
	_senses_status = _wrap(_label("", SIZE_BODY, C_INK), 2.6)
	sense.add_child(_senses_status)
	_preview_box = HBoxContainer.new()
	_preview_box.add_theme_constant_override("separation", 16)
	_preview = TextureRect.new()
	_preview.custom_minimum_size = Vector2(144, 108)
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	_preview_box.add_child(_preview)
	var cap := _wrap(_label("What R1 sends. Sound stays on the phone; only how loud it is goes to the laptop.", SIZE_SMALL, C_INK_SOFT), 2.2)
	cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_box.add_child(cap)
	_preview_box.visible = false
	sense.add_child(_preview_box)


func _column(parent: Control) -> VBoxContainer:
	var c := VBoxContainer.new()
	c.add_theme_constant_override("separation", GAP)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.custom_minimum_size.x = (CARD_W - PAD * 2 - COL_GAP) / 2.0
	parent.add_child(c)
	return c


func _toggle(text: String) -> CheckButton:
	var t := CheckButton.new()
	t.text = text
	t.custom_minimum_size.y = CONTROL_H
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_text(t, SIZE_BODY, C_INK)
	t.add_theme_stylebox_override("focus", _focus_box())
	var flat := StyleBoxEmpty.new()
	for k in ["normal", "pressed", "hover", "hover_pressed", "disabled"]:
		t.add_theme_stylebox_override(k, flat)
	t.add_theme_icon_override("checked", _switch(true))
	t.add_theme_icon_override("unchecked", _switch(false))
	t.add_theme_icon_override("checked_disabled", _switch(true))
	t.add_theme_icon_override("unchecked_disabled", _switch(false))
	return t


## An antialiased pill switch drawn once into a texture: accent track when on.
static var _switch_cache := {}
func _switch(on: bool) -> ImageTexture:
	if _switch_cache.has(on):
		return _switch_cache[on]
	var w := 68
	var h := 40
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var track := C_ACCENT if on else Color(C_INK, 0.2)
	var r := h / 2.0
	var knob_c := Vector2(w - r, r) if on else Vector2(r, r)
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5)
			var cx := clampf(p.x, r, w - r)
			var d_track := p.distance_to(Vector2(cx, r)) - r
			var a := clampf(0.5 - d_track, 0.0, 1.0)
			var col := Color(track, track.a * a)
			var d_knob := p.distance_to(knob_c) - (r - 3.5)
			var k := clampf(0.5 - d_knob, 0.0, 1.0)
			col = col.blend(Color(1, 1, 1, k))
			img.set_pixel(x, y, col)
	var tex := ImageTexture.create_from_image(img)
	_switch_cache[on] = tex
	return tex


func _system_font(weight: int) -> SystemFont:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Roboto", "SF Pro Text", "Helvetica Neue", "sans-serif"])
	f.font_weight = weight
	return f


func _label(text: String, size: int, color: Color, strong := false) -> Label:
	var l := Label.new()
	l.text = text
	_style_text(l, size, color, strong)
	return l


func _wrap(l: Label, lines: float) -> Label:
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.y = l.get_theme_font_size("font_size") * lines
	return l


func _style_text(c: Control, size: int, color: Color, strong := false) -> void:
	c.add_theme_font_override("font", _font_strong if strong else _font)
	c.add_theme_font_size_override("font_size", size)
	c.add_theme_color_override("font_color", color)
	for k in ["font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		c.add_theme_color_override(k, color)
	c.add_theme_color_override("font_disabled_color", Color(color, 0.75))


func _button(text: String, primary: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = CONTROL_H
	b.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE  # highlight on press, commit on release
	_style_text(b, SIZE_BODY, C_ACCENT_INK if primary else C_INK, true)
	var base := C_ACCENT if primary else C_QUIET
	var down := C_ACCENT_DOWN if primary else C_QUIET_DOWN
	b.add_theme_stylebox_override("normal", _box(base, RADIUS - 8, 12))
	b.add_theme_stylebox_override("hover", _box(base, RADIUS - 8, 12))
	b.add_theme_stylebox_override("pressed", _box(down, RADIUS - 8, 12))
	b.add_theme_stylebox_override("disabled", _box(Color(base, base.a * 0.55), RADIUS - 8, 12))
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
	s.set_corner_radius_all(RADIUS - 6)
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
