class_name Cat
extends Node3D
## The phase-1 cat (docs/phases.md): reflexes that live on the phone.
## Nap clock, taps with habituation, coming up to the screen, hunt and pounce.
##
## Rules that win over every behaviour here:
##  - One tap quiets an active cat (walking, hunting, pouncing, stretching).
##  - Repeated cues fade: the 3rd tap within tap_window gets no reaction.
##  - It never speaks. There is no audio at all in phase 1.
## Decisions about the room (presence, return greetings) belong to the
## orchestrator later; it will call the verbs quiet(), slow_blink(), doze(), wake().

signal mode_changed(mode: String)

## Idle clocks run this many times faster (debug, --fast=20 or a long press).
var fast := 1.0
## Where the viewer is: the cat looks here when it looks "at you".
var camera_position := Vector3(0, 0.9, 4.0)

@export var home := Vector3(0, 0, -0.5)
@export var close_spot := Vector3(0, 0, 1.2)
@export var room_min := Vector2(-2.5, -1.7)   ## x, z
@export var room_max := Vector2(2.5, 1.3)
@export var walk_speed := 0.42
@export var stalk_speed := 0.2
@export var settle_after := 180.0     ## seconds idle before it settles (half-lidded loaf)
@export var doze_after := 480.0       ## seconds idle before it dozes
@export var long_nap := 1200.0        ## a nap this long earns a slow blink on waking
@export var tap_window := 6.0
@export var wake_window := 5.0
@export var quiet_cooldown := 30.0
@export var bored_cooldown := 60.0
@export var pounce_range := 1.3
@export var hunt_timeout := 20.0

@onready var body: CatBody = $Body

var mode := "sit"     ## sit | walk | loaf | doze | stretch | track | crouch | pounce | landed
var nap := "awake"    ## awake | settled | dozing
var now := 0.0
var idle := 0.0       ## nap-clock seconds since the last interaction (scaled by fast)
var nap_length := 0.0
var quiet_until := -1.0
var hunt_cool_until := -1.0
var taps: Array[float] = []
var pounces: Array[float] = []
var reaction := ""    ## what the last tap did (for tests and the debug HUD)

var dot_active := false
var dot_pos := Vector3.ZERO

var _mode_t := 0.0
var _walk_target := Vector3.ZERO
var _walk_purpose := ""   ## wander | approach | home | stalk
var _arrived := false
var _arrive_yaw := 0.0
var _crack_until := -1.0
var _close_until := -1.0
var _slow_blink_at := -1.0
var _next_blink := 2.0
var _next_glance := 4.0
var _next_slow_blink := 70.0
var _next_wander := 150.0
var _next_ear := 9.0
var _look_target := Vector2.ZERO
var _look_at_camera := true
var _dot_moved_at := 0.0
var _hunt_started := 0.0
var _crouch_started := 0.0
var _crouch_until := 0.0
var _pounce_from := Vector3.ZERO
var _pounce_to := Vector3.ZERO


func _ready() -> void:
	_next_wander = randf_range(90.0, 200.0)
	_set_mode("sit")


func _process(delta: float) -> void:
	tick(delta)


## True while the cat is resting, so the host can lower the frame rate.
func is_calm() -> bool:
	return mode in ["sit", "loaf", "doze"] and not body.is_blinking()


## True while the cat is doing something a tap should interrupt.
func is_active() -> bool:
	return mode in ["walk", "stretch", "track", "crouch", "pounce", "landed"]


# --- Inputs from the screen --------------------------------------------------------

func tap() -> void:
	taps = taps.filter(func(x: float) -> bool: return now - x < tap_window)
	taps.append(now)
	if nap != "dozing":
		idle = 0.0  # any tap is company; only a dozing cat keeps its nap clock
	if is_active():
		quiet()
		reaction = "quiet"
		return
	if taps.size() >= 3:
		reaction = "ignored"
		return
	match nap:
		"dozing":
			if now < _crack_until:
				wake()
				reaction = "wake"
			else:
				_crack_until = now + wake_window
				body.lid_left = 0.45
				reaction = "eye_crack"
		"settled":
			_set_nap("awake")
			_set_mode("sit")
			_slow_blink_at = now + 0.9
			reaction = "slow_blink"
		_:
			idle = 0.0
			_look_at_camera = true
			if taps.size() == 2 and position.distance_to(close_spot) > 0.4:
				_start_walk(close_spot, "approach")
				reaction = "approach"
			else:
				body.squint()
				reaction = "squint"


## The finger is dragging a dot across the floor.
func dot_moved(p: Vector3) -> void:
	dot_active = true
	dot_pos = _clamp_room(p)
	_dot_moved_at = now
	if mode == "crouch":
		_set_mode("track")
	elif not mode in ["track", "pounce", "landed"] and not (mode == "walk" and _walk_purpose == "stalk") and _can_hunt():
		_hunt_started = now
		idle = 0.0
		_set_nap("awake")
		_set_mode("track")


## The dot has faded out.
func dot_gone() -> void:
	dot_active = false
	if mode in ["track", "crouch"] or (mode == "walk" and _walk_purpose == "stalk"):
		_end_hunt()


# --- Verbs (the orchestrator drives these in phase 3) ------------------------------

## Settle whatever it is doing. Hunts and wandering wait for quiet_cooldown.
func quiet() -> void:
	position.y = 0.0
	quiet_until = now + quiet_cooldown
	hunt_cool_until = maxf(hunt_cool_until, quiet_until)
	_close_until = -1.0
	_slow_blink_at = -1.0
	_look_at_camera = false
	_look_target = Vector2(randf_range(-0.4, 0.4), -0.12)
	if mode in ["loaf", "doze"]:
		return
	_set_mode("sit")


func slow_blink() -> void:
	body.slow_blink()


func doze() -> void:
	idle = maxf(idle, doze_after)
	_settle()
	_set_nap("dozing")


func wake() -> void:
	_set_nap("awake")
	idle = 0.0
	_crack_until = -1.0
	if nap_length >= long_nap:
		_slow_blink_at = now + 2.2
	_set_mode("stretch")


# --- Brain tick ------------------------------------------------------------------------

func tick(d: float) -> void:
	now += d
	_mode_t += d
	if not mode in ["track", "crouch", "pounce", "landed"]:
		idle += d * fast
	if nap == "dozing":
		nap_length += d * fast
	_tick_nap()

	match mode:
		"walk":
			_tick_walk(d)
		"stretch":
			if _mode_t > 1.5:
				_set_mode("sit")
		"track":
			_tick_track(d)
		"crouch":
			_tick_crouch(d)
		"pounce":
			_tick_pounce()
		"landed":
			if _mode_t > 0.9:
				if _bored():
					_end_hunt()
					hunt_cool_until = now + bored_cooldown
					_look_at_camera = false
					_look_target = Vector2(1.0 * signf(randf() - 0.5), 0.05)
					reaction = "bored"
				elif dot_active:
					_set_mode("track")
				else:
					_end_hunt()
		"sit":
			_tick_sit()

	if _crack_until >= 0.0 and now >= _crack_until:
		_crack_until = -1.0
		body.lid_left = -1.0
	if _slow_blink_at >= 0.0 and now >= _slow_blink_at:
		_slow_blink_at = -1.0
		body.slow_blink()
	_tick_life()
	_apply_look()


func _tick_nap() -> void:
	if nap == "awake" and mode == "sit" and idle >= settle_after:
		_settle()
	elif nap == "settled" and idle >= doze_after:
		_set_nap("dozing")


func _tick_sit() -> void:
	if nap != "awake" or now < quiet_until:
		return
	if _close_until >= 0.0 and now >= _close_until:
		_close_until = -1.0
		_start_walk(home, "home")
	elif now >= _next_wander:
		_next_wander = now + randf_range(90.0, 200.0) / fast
		var p := Vector3(randf_range(room_min.x + 0.5, room_max.x - 0.5), 0, randf_range(room_min.y + 0.2, 0.4))
		if p.distance_to(position) > 0.8:
			_start_walk(p, "wander")


func _tick_walk(d: float) -> void:
	var to := _walk_target - position
	to.y = 0.0
	var dist := to.length()
	var speed := stalk_speed if _walk_purpose == "stalk" else walk_speed
	if _walk_purpose == "stalk":
		_walk_target = dot_pos
		if dist < pounce_range * 0.75:
			_start_crouch()
			return
		if now - _dot_moved_at < 0.4:
			body.walk_speed = 0.0
			_set_mode("track")
			return
	if not _arrived and dist < 0.05:
		_arrived = true
		_arrive_yaw = _yaw_to(camera_position) + randf_range(-0.3, 0.3)
		if _walk_purpose == "approach":
			_arrive_yaw = _yaw_to(camera_position)
	if _arrived:
		body.walk_speed = 0.12
		if _turn_toward(_arrive_yaw, d, 2.0):
			body.walk_speed = 0.0
			if _walk_purpose == "approach":
				_close_until = now + randf_range(15.0, 25.0)
				_slow_blink_at = now + 1.6
				_look_at_camera = true
			_set_mode("sit")
		return
	var diff := _turn_toward(atan2(to.x, to.z), d, 2.4)
	var heading_ok := 1.0 - clampf(absf(wrapf(atan2(to.x, to.z) - rotation.y, -PI, PI)) / 1.1, 0.0, 1.0)
	var rise := clampf((_mode_t - 0.35) / 0.4, 0.0, 1.0)  # stand up before stepping off
	var v := speed * heading_ok * rise * clampf(dist / 0.25, 0.3, 1.0)
	position += Vector3(sin(rotation.y), 0, cos(rotation.y)) * v * d
	body.walk_speed = maxf(v, 0.1 * rise) if not diff else v


func _tick_track(d: float) -> void:
	if not dot_active or now - _hunt_started > hunt_timeout:
		_end_hunt()
		return
	var yaw := _yaw_to(dot_pos)
	if absf(wrapf(yaw - rotation.y, -PI, PI)) > 0.5:
		body.walk_speed = 0.14
		_turn_toward(yaw, d, 2.6)
	else:
		body.walk_speed = 0.0
	if now - _dot_moved_at > 0.6:
		if _flat_dist(dot_pos) > pounce_range:
			_start_walk(dot_pos, "stalk")
		else:
			_start_crouch()


func _tick_crouch(d: float) -> void:
	_turn_toward(_yaw_to(dot_pos), d, 2.0)
	body.wiggle = 1.0 if _mode_t > 0.4 else 0.0
	if not dot_active:
		_end_hunt()
	elif _dot_moved_at > _crouch_started:
		_set_mode("track")
	elif now >= _crouch_until:
		var dir := Vector3(sin(rotation.y), 0, cos(rotation.y))
		_pounce_from = position
		var reach := maxf(_flat_dist(dot_pos) - 0.38, 0.0)
		_pounce_to = _clamp_room(position + dir * reach)
		_set_mode("pounce")


func _tick_pounce() -> void:
	var k := clampf(_mode_t / 0.42, 0.0, 1.0)
	var p := _pounce_from.lerp(_pounce_to, k)
	p.y = 4.0 * 0.16 * k * (1.0 - k)
	position = p
	if k >= 1.0:
		position.y = 0.0
		pounces.append(now)
		_set_mode("landed")


func _tick_life() -> void:
	if now >= _next_blink and not body.is_blinking() and nap != "dozing":
		body.blink()
		_next_blink = now + (randf_range(6.0, 10.0) if mode in ["track", "crouch"] else randf_range(2.5, 7.0))
	if now >= _next_glance and mode == "sit":
		_look_at_camera = randf() < 0.55
		_look_target = Vector2(randf_range(-0.75, 0.75), randf_range(-0.15, 0.18))
		_next_glance = now + randf_range(4.0, 10.0)
	if now >= _next_slow_blink and mode == "sit" and nap == "awake" and _look_at_camera:
		body.slow_blink()
		_next_slow_blink = now + randf_range(60.0, 150.0) / fast
	if now >= _next_ear and nap != "dozing":
		body.twitch_ear()
		_next_ear = now + randf_range(6.0, 16.0)


func _apply_look() -> void:
	if mode in ["track", "crouch", "pounce"] or (mode == "walk" and _walk_purpose == "stalk"):
		body.look = _look_toward(dot_pos + Vector3(0, 0.02, 0))
	elif mode == "walk":
		body.look = Vector2(0, -0.08)
	elif nap == "dozing":
		body.look = _look_toward(camera_position) * 0.4 if _crack_until >= 0.0 else Vector2(0.25, -0.05)
	elif _look_at_camera or mode == "stretch":
		body.look = _look_toward(camera_position)
	else:
		body.look = _look_target


# --- Helpers ---------------------------------------------------------------------------

func _set_mode(m: String) -> void:
	var was := mode
	mode = m
	_mode_t = 0.0
	var b := body
	b.bow = 0.0
	b.leap = 0.0
	b.wiggle = 0.0
	match m:
		"sit":
			b.sit = 1.0
			b.loaf = 0.0
			b.crouch = 0.0
			b.walk_speed = 0.0
			b.pupil = 0.5
			b.tail_energy = 0.3
			b.head_drop = 0.0
			b.breath_rate = 0.3
			b.lid = 0.78 if now < quiet_until else 1.0
		"walk":
			b.sit = 0.0
			b.loaf = 0.0
			b.head_drop = 0.0
			b.lid = 1.0
			b.crouch = 0.6 if _walk_purpose == "stalk" else 0.0
		"loaf":
			b.loaf = 1.0
			b.lid = 0.5
			b.breath_rate = 0.24
			b.walk_speed = 0.0
		"stretch":
			b.loaf = 0.0
			b.sit = 0.0
			b.bow = 1.0
			b.head_drop = 0.0
			b.lid = 0.7
			b.breath_rate = 0.3
		"track":
			b.sit = 0.0
			b.loaf = 0.0
			b.crouch = 0.35
			b.pupil = 1.0
			b.tail_energy = 0.8
			b.lid = 1.0
			b.head_drop = 0.0
		"crouch":
			b.sit = 0.0
			b.crouch = 1.0
			b.pupil = 1.0
			b.walk_speed = 0.0
			b.tail_energy = 1.0
		"pounce":
			b.crouch = 0.0
			b.leap = 1.0
		"landed":
			b.sit = 0.0
			b.crouch = 0.2
			b.pupil = 0.8
			b.tail_energy = 0.6
	if was != m:
		mode_changed.emit(m)


func _set_nap(n: String) -> void:
	if n == nap:
		return
	nap = n
	match n:
		"dozing":
			nap_length = 0.0
			body.lid = 0.0
			body.head_drop = 1.0
			body.breath_rate = 0.17
			_next_blink = INF
		"awake":
			body.lid_left = -1.0
			_next_blink = now + 1.5


func _settle() -> void:
	_set_nap("settled")
	_set_mode("loaf")


func _start_walk(target: Vector3, purpose: String) -> void:
	_walk_purpose = purpose
	_walk_target = _clamp_room(target)
	_arrived = false
	_set_mode("walk")


func _start_crouch() -> void:
	_crouch_started = now
	_crouch_until = now + randf_range(1.0, 1.6)
	_set_mode("crouch")


func _end_hunt() -> void:
	_set_mode("sit")
	_look_at_camera = true


func _bored() -> bool:
	pounces = pounces.filter(func(x: float) -> bool: return now - x < 60.0)
	return pounces.size() >= 3


func _can_hunt() -> bool:
	return nap != "dozing" and now >= quiet_until and now >= hunt_cool_until \
		and mode in ["sit", "loaf", "walk"]


## Rotate toward a yaw at max_rate rad/s. Returns true once it is facing it.
func _turn_toward(yaw: float, d: float, max_rate: float) -> bool:
	var diff := wrapf(yaw - rotation.y, -PI, PI)
	rotation.y += clampf(diff, -max_rate * d, max_rate * d)
	return absf(diff) < 0.06


func _yaw_to(p: Vector3) -> float:
	return atan2(p.x - position.x, p.z - position.z)


func _flat_dist(p: Vector3) -> float:
	return Vector2(p.x - position.x, p.z - position.z).length()


func _look_toward(p: Vector3) -> Vector2:
	var local := global_transform.basis.inverse() * (p - body.head_position())
	var yaw := atan2(local.x, local.z)
	var pitch := atan2(local.y, Vector2(local.x, local.z).length())
	return Vector2(clampf(yaw, -1.15, 1.15), clampf(pitch, -0.7, 0.6))


func _clamp_room(p: Vector3) -> Vector3:
	return Vector3(clampf(p.x, room_min.x, room_max.x), 0.0, clampf(p.z, room_min.y, room_max.y))
