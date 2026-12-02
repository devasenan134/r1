extends Node
## Verification helper, not shipped behaviour (excluded from the Android export).
##  --capture=DIR : poses the cat directly and saves one PNG per pose.
##  --demo        : drives the real brain through taps and a hunt, for
##                  recording with Godot's --write-movie.

var main: Node3D
var out_dir := ""
var demo := false
var only := ""   ## --only=01,10 limits the capture to shots with these prefixes
var sun := -1.0  ## --sun=E overrides the sun energy (lighting experiments)


func _ready() -> void:
	if demo:
		_run_demo.call_deferred()
	else:
		_run_capture.call_deferred()


func _run_capture() -> void:
	var cat: Cat = main.cat
	var body: CatBody = cat.body
	cat.set_process(false)  # pose the body by hand; the brain would fight us
	DirAccess.make_dir_recursive_absolute(out_dir)
	var cam_look: Vector3 = main.cam.global_position
	var shots := [
		["01_sit_front", {}, 0.0, Vector3(0, 0, -0.5)],
		["02_slow_blink", {"_slow": true}, 0.0, Vector3(0, 0, -0.5)],
		["03_walk_side", {"sit": 0.0, "walk_speed": 0.42}, PI * 0.5, Vector3(0, 0, -0.5)],
		["04_settled_loaf", {"loaf": 1.0, "lid": 0.5}, -0.25, Vector3(0, 0, -0.5)],
		["05_dozing", {"loaf": 1.0, "lid": 0.0, "head_drop": 1.0, "breath_rate": 0.17}, -0.25, Vector3(0, 0, -0.5)],
		["06_eye_crack", {"loaf": 1.0, "lid": 0.0, "lid_left": 0.45, "head_drop": 1.0}, -0.25, Vector3(0, 0, -0.5)],
		["07_hunt_crouch", {"sit": 0.0, "crouch": 1.0, "wiggle": 1.0, "pupil": 1.0, "tail_energy": 1.0}, 0.9, Vector3(0, 0, -0.5)],
		["08_pounce", {"sit": 0.0, "leap": 1.0, "pupil": 1.0}, PI * 0.5, Vector3(0, 0.14, -0.5)],
		["09_stretch_bow", {"sit": 0.0, "bow": 1.0, "lid": 0.7}, 0.6, Vector3(0, 0, -0.5)],
		["10_close_up", {}, 0.0, cat.close_spot],
		["11_back", {}, PI, Vector3(0, 0, -0.5)],
	]
	if sun >= 0.0:
		main.get_node("Sun").light_energy = sun
	for shot in shots:
		if only != "" and not only.split(",").has(String(shot[0]).left(2)):
			continue
		_reset(body)
		cat.position = shot[3]
		cat.rotation = Vector3(0, shot[2], 0)
		var fields: Dictionary = shot[1]
		for k in fields:
			if k != "_slow":
				body.set(k, fields[k])
		if fields.get("sit", 1.0) > 0.5 and fields.get("loaf", 0.0) < 0.5:
			body.look = cat._look_toward(cam_look)
		elif shot[0] == "07_hunt_crouch":
			body.look = Vector2(0.0, -0.35)
		await get_tree().create_timer(2.2).timeout
		if fields.has("_slow"):
			body.slow_blink()
			await get_tree().create_timer(0.62).timeout
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png(out_dir.path_join(shot[0] + ".png"))
		print("saved ", shot[0])
	# The settings panel: update states, then the senses off and live.
	if only == "" or only.split(",").has("12"):
		_reset(body)
		cat.position = Vector3(0, 0, -0.5)
		cat.rotation = Vector3.ZERO
		var panel: SettingsPanel = main.panel
		panel.snap_open()
		var panel_shots := [["idle", "off", ""], ["available", "off", "192.168.1.20:8000"],
			["current", "live", "192.168.1.20:8000"], ["offline", "retrying", "192.168.1.20:8000"]]
		for sh in panel_shots:
			panel.updater.latest = "0.2.0"
			main.senses.address = sh[2]
			main.senses.rtt = {"last": 38, "avg": 41, "p95": 61}
			main.senses.state = sh[1]
			main.senses.enabled = sh[1] != "off"
			panel.updater._set_state(sh[0])
			main.button.live = sh[1] == "live"
			await get_tree().create_timer(0.4).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(out_dir.path_join("12_panel_%s_%s.png" % [sh[0], sh[1]]))
			print("saved panel ", sh[0], " ", sh[1])
		panel.close()
		await get_tree().create_timer(1.0).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("13_button_live.png"))
		print("saved button")
	get_tree().quit()


func _reset(b: CatBody) -> void:
	b.sit = 1.0
	b.loaf = 0.0
	b.crouch = 0.0
	b.bow = 0.0
	b.leap = 0.0
	b.walk_speed = 0.0
	b.lid = 1.0
	b.lid_left = -1.0
	b.pupil = 0.5
	b.look = Vector2.ZERO
	b.head_drop = 0.0
	b.wiggle = 0.0
	b.breath_rate = 0.3
	b.tail_energy = 0.3


## About 30 s: tap (squint), tap again (it comes to the screen and slow-blinks),
## tap while it walks back (quiet), then a dot hunt with one pounce.
func _run_demo() -> void:
	var cat: Cat = main.cat
	cat._next_wander = INF
	var size := get_viewport().get_visible_rect().size
	await _wait(2.0)
	cat.tap()
	await _wait(1.6)
	cat.tap()
	await _wait(13.0)
	cat._close_until = cat.now  # head home now rather than in 15-25 s
	await _wait(2.5)
	cat.tap()                   # quiets the walk back
	await _wait(2.5)
	cat.quiet_until = cat.now   # skip the 30 s hunt cooldown for the recording
	cat.hunt_cool_until = cat.now
	var a := Vector2(size.x * 0.30, size.y * 0.86)
	var b := Vector2(size.x * 0.62, size.y * 0.80)
	for i in 50:
		main.move_dot(a.lerp(b, i / 49.0))
		await _wait(1.0 / 30.0)
	await _wait(4.0)
	main.release_dot()
	await _wait(3.0)
	get_tree().quit()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout
