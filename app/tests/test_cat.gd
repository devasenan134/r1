extends SceneTree
## Headless checks of the phase-1 rules in scripts/cat.gd.
## Run: godot --headless --path app -s res://tests/test_cat.gd
## Exit code = number of failed checks.

const DT := 1.0 / 30.0

var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _test("tap during a walk quiets the cat", _t_tap_quiets_walk)
	await _test("taps: squint, approach, then the 3rd tap fades", _t_tap_habituation)
	await _test("nap clock: settled at 3 min, dozing at 8 min", _t_nap_clock)
	await _test("dozing: tap cracks one eye, 2nd tap within 5 s wakes", _t_doze_wake)
	await _test("dozing: 2nd tap after 5 s only cracks the eye again", _t_doze_slow_taps)
	await _test("settled: tap greets with a slow blink", _t_settled_greets)
	await _test("hunt: dot stops, cat crouches and pounces", _t_hunt_pounce)
	await _test("hunt: tap quiets it and blocks hunts for 30 s", _t_hunt_tap_quiet)
	await _test("hunt: bored after 3 pounces in a minute", _t_bored)
	await _test("dozing cat ignores the dot", _t_doze_ignores_dot)
	await _test("quiet cat does not wander", _t_quiet_no_wander)
	print("\n%d checks, %d failed" % [checks, failures])
	quit(failures)


func _test(name: String, fn: Callable) -> void:
	print("- ", name)
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var cat: Cat = main.get_node("Cat")
	cat.set_process(false)
	main.set_process(false)
	cat._next_wander = INF
	await fn.call(cat)
	main.queue_free()
	await process_frame


func _ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		print("    FAIL: ", what)


func _run_for(cat: Cat, seconds: float) -> void:
	for i in int(seconds / DT):
		cat.tick(DT)


func _t_tap_quiets_walk(cat: Cat) -> void:
	cat._start_walk(Vector3(2.0, 0, 0.5), "wander")
	_run_for(cat, 1.5)
	var p := cat.position
	_ok(cat.mode == "walk", "walking before the tap (mode %s)" % cat.mode)
	cat.tap()
	_ok(cat.mode == "sit", "sits after the tap (mode %s)" % cat.mode)
	_ok(cat.reaction == "quiet", "reaction quiet (%s)" % cat.reaction)
	_run_for(cat, 2.0)
	_ok(cat.position.distance_to(p) < 0.05, "stays where it was quieted")
	_ok(cat.body.walk_speed == 0.0, "gait stopped")


func _t_tap_habituation(cat: Cat) -> void:
	cat.tap()
	_ok(cat.reaction == "squint", "1st tap squints (%s)" % cat.reaction)
	_run_for(cat, 0.5)
	cat.tap()
	_ok(cat.reaction == "approach" and cat.mode == "walk", "2nd tap approaches (%s)" % cat.reaction)
	_run_for(cat, 0.5)
	cat.tap()
	_ok(cat.reaction == "quiet" and cat.mode == "sit", "3rd tap still quiets an active cat")
	_run_for(cat, 0.5)
	cat.tap()
	_ok(cat.reaction == "ignored" and cat.mode == "sit", "4th tap in the window is ignored (%s)" % cat.reaction)
	_run_for(cat, 7.0)
	cat.tap()
	_ok(cat.reaction == "squint", "after the window a tap reacts again (%s)" % cat.reaction)


func _t_nap_clock(cat: Cat) -> void:
	cat.fast = 20.0
	_run_for(cat, 170.0 / 20.0)
	_ok(cat.nap == "awake", "awake before 3 min")
	_run_for(cat, 20.0 / 20.0)
	_ok(cat.nap == "settled" and cat.mode == "loaf", "settled after 3 min (%s/%s)" % [cat.nap, cat.mode])
	_ok(cat.body.lid < 0.6, "half-lidded when settled")
	_run_for(cat, 300.0 / 20.0)
	_ok(cat.nap == "dozing", "dozing after 8 min (%s)" % cat.nap)
	_ok(cat.body.lid == 0.0, "eyes shut when dozing")


func _t_doze_wake(cat: Cat) -> void:
	cat.doze()
	cat.nap_length = 1300.0
	cat.tap()
	_ok(cat.reaction == "eye_crack" and cat.nap == "dozing", "1st tap cracks an eye")
	_ok(cat.body.lid_left > 0.0, "left eye opens")
	_run_for(cat, 2.0)
	cat.tap()
	_ok(cat.reaction == "wake" and cat.mode == "stretch", "2nd tap within 5 s wakes with a stretch")
	_run_for(cat, 1.6)
	_ok(cat.mode == "sit" and cat.nap == "awake", "sits up awake after the stretch")
	_ok(cat._slow_blink_at > 0.0 or cat.body.is_blinking(), "a 20 min nap earns a slow blink")


func _t_doze_slow_taps(cat: Cat) -> void:
	cat.doze()
	cat.tap()
	_run_for(cat, 5.5)
	_ok(cat.body.lid_left < 0.0, "eye closes again after 5 s")
	cat.tap()
	_ok(cat.reaction == "eye_crack" and cat.nap == "dozing", "late 2nd tap only cracks the eye")


func _t_settled_greets(cat: Cat) -> void:
	cat.fast = 20.0
	_run_for(cat, 190.0 / 20.0)
	cat.tap()
	_ok(cat.reaction == "slow_blink", "settled cat greets (%s)" % cat.reaction)
	_run_for(cat, 1.0)
	_ok(cat.body.is_blinking(), "slow blink is playing")
	_ok(cat.nap == "awake" and cat.mode == "sit", "sits up awake")


func _drag(cat: Cat, from: Vector3, to: Vector3, seconds: float) -> void:
	var n := int(seconds / DT)
	for i in n:
		cat.dot_moved(from.lerp(to, float(i) / (n - 1)))
		cat.tick(DT)


func _pounce_once(cat: Cat) -> void:
	_drag(cat, cat.position + Vector3(-0.6, 0, 0.6), cat.position + Vector3(0.3, 0, 0.8), 1.0)
	_ok(cat.mode == "track", "tracks the moving dot (%s)" % cat.mode)
	for i in int(6.0 / DT):
		cat.tick(DT)
		if cat.mode == "landed":
			break
	_ok(cat.mode == "landed", "pounced and landed (%s)" % cat.mode)


func _t_hunt_pounce(cat: Cat) -> void:
	var start := cat.position
	_pounce_once(cat)
	_ok(cat.position.distance_to(start) > 0.2, "pounce moved the cat toward the dot")
	_ok(is_zero_approx(cat.position.y), "landed on the floor")
	cat.dot_gone()
	_run_for(cat, 1.5)
	_ok(cat.mode == "sit", "hunt ends when the dot fades (%s)" % cat.mode)


func _t_hunt_tap_quiet(cat: Cat) -> void:
	_drag(cat, cat.position + Vector3(-0.6, 0, 0.6), cat.position + Vector3(0.3, 0, 0.8), 0.6)
	cat.tap()
	_ok(cat.mode == "sit" and cat.reaction == "quiet", "tap quiets the hunt")
	_drag(cat, cat.position + Vector3(-0.6, 0, 0.6), cat.position + Vector3(0.3, 0, 0.8), 0.6)
	_ok(cat.mode == "sit", "ignores the dot during the cooldown (%s)" % cat.mode)
	_run_for(cat, 30.5)
	_drag(cat, cat.position + Vector3(-0.6, 0, 0.6), cat.position + Vector3(0.3, 0, 0.8), 0.6)
	_ok(cat.mode == "track", "hunts again after 30 s (%s)" % cat.mode)


func _t_bored(cat: Cat) -> void:
	for k in 3:
		_pounce_once(cat)
		_run_for(cat, 1.0)
	_ok(cat.reaction == "bored" and cat.mode == "sit", "bored after 3 pounces (%s/%s)" % [cat.reaction, cat.mode])
	_drag(cat, cat.position + Vector3(-0.6, 0, 0.6), cat.position + Vector3(0.3, 0, 0.8), 0.6)
	_ok(cat.mode == "sit", "ignores the dot while bored")


func _t_doze_ignores_dot(cat: Cat) -> void:
	cat.doze()
	_drag(cat, cat.position + Vector3(-0.6, 0, 0.6), cat.position + Vector3(0.3, 0, 0.8), 0.6)
	_ok(cat.mode == "loaf" and cat.nap == "dozing", "keeps dozing (%s)" % cat.mode)


func _t_quiet_no_wander(cat: Cat) -> void:
	cat.quiet()
	cat._next_wander = cat.now + 1.0
	_run_for(cat, 5.0)
	_ok(cat.mode == "sit", "no wandering during the quiet cooldown (%s)" % cat.mode)
