extends Node3D
## R1 host scene: the room, the camera and the screen input for the cat.
##
## Touch: a tap goes to cat.tap(); a drag puts a dot on the floor that the cat
## hunts. The settings button (top right) or a long press (1.5 s, no movement)
## opens the settings panel: version, updates, debug clocks and the senses.
## Command-line user args (after "--"): --fast=N, --debug, --capture=DIR, --demo.

const CAMERA_AT := Vector3(0, 0.8, 2.2)
const CAMERA_LOOK := Vector3(0, 0.3, -0.6)
const SUN_FROM := Vector3(-2.2, 4.2, 3.0)
const DRAG_START_PX := 16.0
const TAP_MAX_S := 0.45
const LONG_PRESS_S := 1.5
const DOT_LINGER_S := 3.0  # long enough for stillness (0.6 s) + crouch (up to 1.6 s)

@onready var cam: Camera3D = $Camera3D
@onready var cat: Cat = $Cat
@onready var dot: MeshInstance3D = $Dot
@onready var hud: Label = $HUD/Label

var panel: SettingsPanel
var button: SettingsButton
var senses: Senses

var debug := false
var _clock := 0.0
var _pressing := false
var _dragging := false
var _long_done := false
var _press_pos := Vector2.ZERO
var _press_t := 0.0
var _dot_release_t := -1.0


func _ready() -> void:
	cam.look_at_from_position(CAMERA_AT, CAMERA_LOOK)
	$Sun.look_at_from_position(SUN_FROM, Vector3(0, 0, -0.5))
	cat.camera_position = cam.global_position
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--fast="):
			cat.fast = maxf(1.0, a.get_slice("=", 1).to_float())
			debug = true
		elif a == "--debug":
			debug = true
	hud.visible = debug
	senses = Senses.new()
	add_child(senses)
	button = SettingsButton.new()
	$HUD.add_child(button)
	panel = SettingsPanel.new()
	$HUD.add_child(panel)
	panel.attach_senses(senses)
	panel.debug_toggled.connect(set_debug)
	button.pressed.connect(func() -> void: panel.toggle(debug))
	senses.changed.connect(func() -> void: button.live = senses.state == "live")
	for a in args:
		# The capture tool is left out of the APK, so load it only when asked for.
		if (a.begins_with("--capture=") or a == "--demo") and ResourceLoader.exists("res://tools/capture.gd"):
			var tool: Node = load("res://tools/capture.gd").new()
			tool.main = self
			tool.out_dir = a.get_slice("=", 1) if a.begins_with("--capture=") else ""
			tool.demo = a == "--demo"
			for b in args:
				if b.begins_with("--only="):
					tool.only = b.get_slice("=", 1)
				elif b.begins_with("--sun="):
					tool.sun = b.get_slice("=", 1).to_float()
			add_child(tool)


func set_debug(on: bool) -> void:
	debug = on
	hud.visible = on
	cat.fast = 20.0 if on else 1.0


func _unhandled_input(event: InputEvent) -> void:
	if panel.visible:
		return
	if event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		if e.index != 0:
			return
		if e.pressed:
			if button.get_global_rect().has_point(e.position):
				return  # the settings button handles its own touches
			_pressing = true
			_dragging = false
			_long_done = false
			_press_pos = e.position
			_press_t = _clock
		elif _pressing:
			_pressing = false
			if _dragging:
				release_dot()
			elif not _long_done and _clock - _press_t <= TAP_MAX_S:
				cat.tap()
	elif event is InputEventScreenDrag:
		var e := event as InputEventScreenDrag
		if e.index != 0 or not _pressing or _long_done:
			return
		if not _dragging and e.position.distance_to(_press_pos) > DRAG_START_PX:
			_dragging = true
		if _dragging:
			move_dot(e.position)


## Put the hunt dot under a screen position (also used by the demo script).
func move_dot(screen_pos: Vector2) -> void:
	var o := cam.project_ray_origin(screen_pos)
	var n := cam.project_ray_normal(screen_pos)
	if n.y > -0.02:
		return
	var p := o + n * (-o.y / n.y)
	p = cat._clamp_room(p)
	dot.position = p + Vector3(0, 0.003, 0)
	dot.visible = true
	_dot_release_t = -1.0
	cat.dot_moved(p)


func release_dot() -> void:
	_dot_release_t = _clock


func _process(delta: float) -> void:
	_clock += delta
	if _pressing and not _dragging and not _long_done and _clock - _press_t > LONG_PRESS_S:
		_long_done = true
		panel.open(debug)
	if _dot_release_t >= 0.0 and _clock - _dot_release_t > DOT_LINGER_S:
		_dot_release_t = -1.0
		dot.visible = false
		cat.dot_gone()
	if debug:
		hud.text = "%s, %s, idle %ds, x%d, %d fps\n%s\nsenses %s, %d frames, mic %d dBFS, rtt %d ms" % [
			cat.mode, cat.nap, int(cat.idle), int(cat.fast),
			Engine.get_frames_per_second(), cat.reaction,
			senses.state, senses.frames_sent, int(senses.level_db), senses.rtt.last]
