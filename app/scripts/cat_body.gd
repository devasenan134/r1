class_name CatBody
extends Node3D
## Stand-in rig for the R1 cat, built from primitives so the first prototype
## needs no Blender. The brain (cat.gd) only writes the pose targets below and
## calls blink()/slow_blink(); this node eases toward them every frame.
## A later glTF rig can replace this node behind the same fields.
##
## Units are metres. The cat faces +Z. A seated cat is about 0.8 m tall here;
## the scale only matters relative to the room and camera.

const FUR_SHADER := preload("res://shaders/fur.gdshader")

# --- Pose targets, written by the brain -------------------------------------
var sit := 1.0            ## 0 standing .. 1 sitting
var loaf := 0.0           ## 0 .. 1 lying down (wins over sit)
var crouch := 0.0         ## 0 .. 1 hunting crouch (from standing)
var bow := 0.0            ## 0 .. 1 play-bow stretch, used when waking
var leap := 0.0           ## 0 .. 1 stretched out mid-pounce
var walk_speed := 0.0     ## m/s along the body, drives the gait cycle
var lid := 1.0            ## eye openness for both eyes, 0 shut .. 1 open
var lid_left := -1.0      ## >= 0 overrides the left eye (one eye cracked open)
var pupil := 0.5         ## 0.2 slit .. 1.0 round and wide
var look := Vector2.ZERO  ## head yaw, pitch (radians) relative to the body
var head_drop := 0.0      ## 0 .. 1 head resting low (dozing)
var wiggle := 0.0         ## 0 .. 1 pre-pounce butt wiggle
var breath_rate := 0.30   ## breaths per second
var tail_energy := 0.3    ## 0 calm .. 1 twitchy

# --- Eased state ---------------------------------------------------------------
var _sit := 1.0
var _loaf := 0.0
var _crouch := 0.0
var _bow := 0.0
var _leap := 0.0
var _gait_amp := 0.0
var _lid := 1.0
var _lid_l := 1.0
var _pupil := 0.5
var _look := Vector2.ZERO
var _head_drop := 0.0
var _wiggle := 0.0
var _tail_energy := 0.3
var _breath_rate := 0.30

var _t := 0.0
var _gait_phase := 0.0
var _breath_phase := 0.0
var _blink_t := -1.0
var _blink_close := 0.0
var _blink_hold := 0.0
var _blink_open := 0.0
var _blink_depth := 1.0
var _ear_twitch_t := -1.0
var _ear_side := 0

# --- Rig nodes -------------------------------------------------------------------
var _hips: Node3D
var _spine: Node3D
var _torso: MeshInstance3D
var _chest: MeshInstance3D
var _neck: Node3D
var _head: Node3D
var _front: Array[Dictionary] = []   # {pivot, leg, paw_pivot, side}
var _hind: Array[Dictionary] = []
var _thighs: Array[MeshInstance3D] = []
var _tail: Array[Node3D] = []
var _eyes: Array[Dictionary] = []    # {pivot, iris, pupil, glint}
var _ears: Array[Node3D] = []

var _sphere_meshes := {}

const PAW_R := 0.032
const TAIL_SEGS := 10
const TAIL_LEN := 0.052

# Tail poses: per-segment pitch (+ lifts) and yaw (+ curls to the cat's left).
const TAIL_STAND_PITCH := [-0.75, 0.05, 0.08, 0.12, 0.16, 0.2, 0.24, 0.26, 0.24, 0.2]
const TAIL_SIT_PITCH := [-0.8, 0.3, 0.3, 0.2, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
const TAIL_SIT_YAW := [0.0, 0.2, 0.35, 0.42, 0.42, 0.42, 0.4, 0.36, 0.3, 0.2]
const TAIL_LIE_PITCH := [-0.85, 0.35, 0.3, 0.2, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
const TAIL_LIE_YAW := [0.0, 0.25, 0.35, 0.38, 0.38, 0.36, 0.34, 0.3, 0.26, 0.2]
const TAIL_HUNT_PITCH := [-0.35, -0.05, 0.0, 0.0, 0.02, 0.04, 0.08, 0.12, 0.16, 0.2]

const C_FUR := Color(0.87, 0.58, 0.31)
const C_STRIPE := Color(0.75, 0.44, 0.20)
const C_CREAM := Color(0.98, 0.91, 0.80)
const C_PINK := Color(0.94, 0.63, 0.60)
const C_IRIS := Color(0.78, 0.71, 0.20)
const C_DARK := Color(0.20, 0.13, 0.09)


func _ready() -> void:
	_build()


# --- Public animation verbs -------------------------------------------------------

## A quick ordinary blink.
func blink() -> void:
	if _blink_t >= 0.0:
		return
	_start_blink(0.07, 0.03, 0.10, 1.0)


## The cat's "I trust you" signal: lids close slowly, hold, then reopen.
func slow_blink() -> void:
	_start_blink(0.55, 0.65, 0.75, 1.0)


## A brief squint toward the viewer.
func squint() -> void:
	_start_blink(0.2, 0.9, 0.35, 0.55)


func is_blinking() -> bool:
	return _blink_t >= 0.0


func twitch_ear() -> void:
	_ear_twitch_t = 0.0
	_ear_side = randi() % 2


## World position of the head centre (for gaze and camera framing).
func head_position() -> Vector3:
	return _head.global_transform * Vector3(0, 0.1, 0.06)


# --- Per frame ---------------------------------------------------------------------

func _process(delta: float) -> void:
	step(delta)


## Advance the rig by delta seconds. Public so tests and captures can drive it.
func step(delta: float) -> void:
	_t += delta
	_ease_all(delta)
	_pose(delta)


func _ease_all(d: float) -> void:
	_sit = _ease(_sit, sit, 3.0, d)
	_loaf = _ease(_loaf, loaf, 2.2, d)
	_crouch = _ease(_crouch, crouch, 5.0, d)
	_bow = _ease(_bow, bow, 3.0, d)
	_leap = _ease(_leap, leap, 14.0, d)
	_gait_amp = _ease(_gait_amp, clampf(walk_speed / 0.3, 0.0, 1.0), 6.0, d)
	_lid = _ease(_lid, lid, 5.0, d)
	_lid_l = _ease(_lid_l, lid if lid_left < 0.0 else lid_left, 5.0, d)
	_pupil = _ease(_pupil, pupil, 3.0, d)
	_look = _look.lerp(look, 1.0 - exp(-5.0 * d))
	_head_drop = _ease(_head_drop, head_drop, 1.5, d)
	_wiggle = _ease(_wiggle, wiggle, 6.0, d)
	_tail_energy = _ease(_tail_energy, tail_energy, 2.0, d)
	_breath_rate = _ease(_breath_rate, breath_rate, 1.0, d)


func _ease(cur: float, target: float, rate: float, d: float) -> float:
	return lerpf(cur, target, 1.0 - exp(-rate * d))


func _pose(d: float) -> void:
	var lie := _loaf
	var s := _sit * (1.0 - lie)
	var stand := (1.0 - s) * (1.0 - lie)
	var cr := _crouch * stand
	var bw := _bow * (1.0 - lie)
	var lp := _leap
	var walk := _gait_amp * stand * (1.0 - cr * 0.5)

	_breath_phase += d * _breath_rate * TAU
	var breath := sin(_breath_phase)
	_gait_phase = fmod(_gait_phase + d * walk_speed / 0.33, 1.0)

	# Hips height and spine pitch (positive raises the front).
	var hip_h := 0.27
	hip_h = lerpf(hip_h, 0.12, s)
	hip_h = lerpf(hip_h, 0.105, lie)
	hip_h = lerpf(hip_h, 0.17, cr)
	hip_h = lerpf(hip_h, 0.29, bw)
	hip_h += 0.008 * absf(sin(_gait_phase * TAU * 2.0)) * walk
	var pitch := 0.04
	pitch = lerpf(pitch, 0.80, s)
	pitch = lerpf(pitch, 0.03, lie)
	pitch = lerpf(pitch, -0.07, cr)
	pitch = lerpf(pitch, -0.42, bw)
	pitch = lerpf(pitch, 0.10, lp)

	_hips.position = Vector3(sin(_t * 13.0) * 0.014 * _wiggle, hip_h, -0.17)
	_hips.rotation.z = sin(_t * 13.0) * 0.06 * _wiggle
	_spine.rotation.x = -pitch
	var torso_stretch := 1.0 + 0.12 * lp
	_torso.scale = Vector3(0.29 * (1.0 + 0.022 * breath), 0.27 * (1.0 + 0.03 * breath), 0.54 * torso_stretch)
	_chest.scale = Vector3(0.24, 0.26, 0.22) * (1.0 + 0.02 * breath)

	# Head: the neck cancels the spine pitch so the head is posed in a level frame.
	_neck.rotation.x = pitch
	var head_pitch := _look.y - 0.55 * _head_drop - 0.12 * cr
	_head.rotation = Vector3(-head_pitch, _look.x, _look.x * -0.12)
	_neck.position = Vector3(0, 0.10 - 0.07 * _head_drop, 0.36 + 0.03 * _head_drop)

	var root_y := global_position.y
	# Front legs hang from the shoulders; vertical unless folded (lying, bow, leap).
	for i in _front.size():
		var leg: Dictionary = _front[i]
		var off := 0.25 if i == 0 else 0.75
		var ph := (_gait_phase + off) * TAU
		var swing := -sin(ph) * 0.38 * walk
		var lift := maxf(0.0, cos(ph)) * 0.04 * walk
		var fold_w := maxf(lie, maxf(bw, lp))
		var fold_a := -1.45
		if bw > lie and bw > lp:
			fold_a = -1.15
		elif lp > lie:
			fold_a = -0.95
		var pivot: Node3D = leg.pivot
		pivot.rotation.x = -_spine.rotation.x * (1.0 - fold_w) + swing * (1.0 - fold_w) + fold_a * fold_w + 0.25 * cr
		var shoulder_h := pivot.global_position.y - root_y
		var vertical_len := clampf(shoulder_h - PAW_R - lift, 0.05, 0.42)
		var fold_len := 0.09 if lie >= bw else 0.24
		_set_leg_len(leg, lerpf(vertical_len, fold_len, fold_w))

	# Hind legs hang from the hips; folded forward under the haunch when sitting.
	for i in _hind.size():
		var leg: Dictionary = _hind[i]
		var off := 0.0 if i == 0 else 0.5
		var ph := (_gait_phase + off) * TAU
		var swing := -sin(ph) * 0.36 * walk
		var lift := maxf(0.0, cos(ph)) * 0.04 * walk
		var fold_w := maxf(s, lie)
		var pivot: Node3D = leg.pivot
		pivot.rotation.x = swing * (1.0 - fold_w) - 1.35 * fold_w + 0.75 * lp - 0.25 * cr
		var hip_world := pivot.global_position.y - root_y
		var vertical_len := clampf(hip_world - PAW_R - lift, 0.05, 0.4)
		_set_leg_len(leg, lerpf(vertical_len, 0.17, fold_w * (1.0 - lp)))
	for th in _thighs:
		th.rotation.x = lerpf(0.0, -0.55, maxf(s, lie)) + 0.3 * cr

	# Keep paws flat on the floor whatever the leg angle.
	var yaw := global_rotation.y
	for leg in _front + _hind:
		(leg.paw_pivot as Node3D).global_rotation = Vector3(0, yaw, 0)

	_pose_tail(s, lie, stand, cr, lp)
	_pose_eyes(d)
	_pose_ears(d, cr)


func _set_leg_len(leg: Dictionary, length: float) -> void:
	var mesh: MeshInstance3D = leg.leg
	mesh.scale.y = length
	mesh.position.y = -length * 0.5
	(leg.paw_pivot as Node3D).position = Vector3(0, -length, 0)


func _pose_tail(s: float, lie: float, stand: float, cr: float, lp: float) -> void:
	var root := _tail[0].get_parent() as Node3D
	root.rotation.x = -_spine.rotation.x
	var energy := _tail_energy
	for i in TAIL_SEGS:
		var p: float = TAIL_STAND_PITCH[i] * stand + TAIL_SIT_PITCH[i] * s + TAIL_LIE_PITCH[i] * lie
		p = lerpf(p, TAIL_HUNT_PITCH[i], cr)
		var y: float = TAIL_SIT_YAW[i] * s + TAIL_LIE_YAW[i] * lie
		var k := float(i) / float(TAIL_SEGS - 1)
		# Slow sway, faster flick at the tip when the cat is keyed up.
		y += sin(_t * (0.9 + 2.5 * energy) - i * 0.55) * (0.025 + 0.07 * energy) * k
		p += sin(_t * 1.7 - i * 0.4) * 0.02 * (1.0 + energy) * k
		p += 0.12 * lp
		_tail[i].rotation = Vector3(-p, y, 0)


func _pose_eyes(d: float) -> void:
	var blink := 1.0
	if _blink_t >= 0.0:
		_blink_t += d
		var t := _blink_t
		if t < _blink_close:
			blink = 1.0 - smoothstep(0.0, 1.0, t / _blink_close) * _blink_depth
		elif t < _blink_close + _blink_hold:
			blink = 1.0 - _blink_depth
		elif t < _blink_close + _blink_hold + _blink_open:
			blink = 1.0 - (1.0 - smoothstep(0.0, 1.0, (t - _blink_close - _blink_hold) / _blink_open)) * _blink_depth
		else:
			_blink_t = -1.0
	for i in _eyes.size():
		var e: Dictionary = _eyes[i]
		var open := (_lid_l if i == 0 else _lid) * blink
		var sy := maxf(0.07, open)
		(e.pivot as Node3D).scale = Vector3(1.0, sy, 1.0)
		var show := open > 0.16
		(e.iris as Node3D).visible = show
		(e.pupil as Node3D).visible = show
		(e.glint as Node3D).visible = show and open > 0.45
		var pw := lerpf(0.22, 0.92, _pupil)
		(e.pupil as Node3D).scale = Vector3(0.066 * pw, 0.07, 0.03)


func _pose_ears(d: float, cr: float) -> void:
	var tw := 0.0
	if _ear_twitch_t >= 0.0:
		_ear_twitch_t += d
		tw = sin(clampf(_ear_twitch_t / 0.25, 0.0, 1.0) * PI)
		if _ear_twitch_t > 0.25:
			_ear_twitch_t = -1.0
	for i in _ears.size():
		var side := -1.0 if i == 0 else 1.0
		var ear := _ears[i]
		var twitch := tw if i == _ear_side else 0.0
		ear.rotation = Vector3(-0.15 * cr - 0.35 * twitch, side * (0.22 - 0.25 * twitch), side * -0.32)


func _start_blink(close: float, hold: float, open: float, depth: float) -> void:
	_blink_t = 0.0
	_blink_close = close
	_blink_hold = hold
	_blink_open = open
	_blink_depth = depth


# --- Build ---------------------------------------------------------------------------

func _build() -> void:
	var m_torso := _fur(Vector3(0, 0, 1), 4.2, 0.8, Vector3(0, -1, 0.15), 0.15)
	var m_chest := _fur(Vector3(0, 1, 0), 3.0, 0.0, Vector3(0, -0.2, 1), -0.1)
	var m_head := _fur(Vector3(1, 0.3, 0), 4.0, 0.45, Vector3(0, -0.75, 0.75), 0.62, Vector3(0, 0.3, 1), 0.955)
	var m_leg := _fur(Vector3(0, 1, 0), 3.0, 0.0, Vector3(0, 0, 1), -2.0)
	var m_thigh := _fur(Vector3(0, 1, 0.3), 3.2, 0.7, Vector3(0, -1, 0.4), 0.2)
	var m_cream := _flat(C_CREAM)
	var m_pink := _flat(C_PINK)
	var m_dark := _flat(C_DARK, 0.4)
	var m_iris := _flat(C_IRIS, 0.35, 0.12)
	var m_pupil := _flat(Color(0.06, 0.04, 0.03), 0.25)
	var m_glint := StandardMaterial3D.new()
	m_glint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m_glint.albedo_color = Color(1, 1, 0.97)

	_hips = _node(self, "Hips", Vector3(0, 0.27, -0.17))
	_spine = _node(_hips, "Spine", Vector3.ZERO)
	_torso = _sphere(_spine, Vector3(0.145, 0.135, 0.27), Vector3(0, 0.03, 0.17), m_torso, 32)
	_chest = _sphere(_spine, Vector3(0.12, 0.13, 0.11), Vector3(0, 0.0, 0.31), m_chest, 24)

	for side in [-1.0, 1.0]:
		var th := _sphere(_hips, Vector3(0.075, 0.105, 0.12), Vector3(0.075 * side, 0.0, 0.03), m_thigh, 20)
		_thighs.append(th)
		_hind.append(_make_leg(_hips, Vector3(0.078 * side, -0.02, 0.0), m_leg, m_cream, 0.036))
	for side in [-1.0, 1.0]:
		_front.append(_make_leg(_spine, Vector3(0.068 * side, -0.035, 0.33), m_leg, m_cream, 0.032))

	# Head.
	_neck = _node(_spine, "Neck", Vector3(0, 0.10, 0.36))
	_head = _node(_neck, "Head", Vector3.ZERO)
	var skull := _node(_head, "Skull", Vector3(0, 0.10, 0.06))
	_sphere(skull, Vector3(0.14, 0.122, 0.125), Vector3.ZERO, m_head, 32)
	for side in [-1.0, 1.0]:
		_sphere(skull, Vector3(0.075, 0.06, 0.07), Vector3(0.075 * side, -0.045, 0.03), m_head, 20)
		_sphere(skull, Vector3(0.042, 0.033, 0.04), Vector3(0.024 * side, -0.05, 0.098), m_cream, 16)
	_sphere(skull, Vector3(0.03, 0.022, 0.03), Vector3(0, -0.075, 0.085), m_cream, 12)
	var nose := _sphere(skull, Vector3(0.017, 0.011, 0.012), Vector3(0, -0.026, 0.128), m_pink, 12)
	nose.rotation.x = 0.3

	for side in [-1.0, 1.0]:
		# Eye: a dark rim behind an iris, pupil and glint. The pivot sits low in the eye
		# so closing squashes the lid down toward a soft curve, like a cat's eye.
		var pivot := _node(skull, "Eye", Vector3(0.056 * side, -0.012, 0.103))
		pivot.rotation = Vector3(-0.05, 0.38 * side, 0.08 * side)
		var e_center := Vector3(0, 0.018, 0)
		_sphere(pivot, Vector3(0.0345, 0.0375, 0.011), e_center, m_dark, 20)
		var iris := _sphere(pivot, Vector3(0.033, 0.036, 0.016), e_center + Vector3(0, 0, 0.004), m_iris, 20)
		var pupil_m := _sphere(pivot, Vector3(0.033, 0.035, 0.015), e_center + Vector3(0, 0, 0.009), m_pupil, 16)
		var glint := _sphere(pivot, Vector3(0.007, 0.008, 0.004), e_center + Vector3(-0.011, 0.014, 0.016), m_glint, 8)
		_eyes.append({"pivot": pivot, "iris": iris, "pupil": pupil_m, "glint": glint})

		var ear := _node(skull, "Ear", Vector3(0.078 * side, 0.088, -0.01))
		var outer := _cone(ear, 0.056, 0.115, m_head)
		outer.scale = Vector3(1, 1, 0.42)
		var inner := _cone(ear, 0.038, 0.085, m_pink)
		inner.scale = Vector3(1, 1, 0.25)
		inner.position = Vector3(0, -0.008, 0.012)
		_ears.append(ear)

		for k in 3:
			var w := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.0012
			cyl.bottom_radius = 0.0018
			cyl.height = 0.13
			cyl.radial_segments = 4
			cyl.rings = 1
			w.mesh = cyl
			w.material_override = _flat(Color(1, 0.98, 0.94), 0.6)
			w.position = Vector3(0.09 * side, -0.05 + 0.012 * k, 0.09)
			w.rotation = Vector3(0, 0, side * (PI * 0.5 - 0.12 + 0.12 * k))
			w.rotate_object_local(Vector3(1, 0, 0), side * 0.25)
			skull.add_child(w)

	# Tail.
	var tail_root := _node(_spine, "Tail", Vector3(0, 0.05, -0.09))
	var parent: Node3D = tail_root
	for i in TAIL_SEGS:
		var seg := _node(parent, "T%d" % i, Vector3(0, 0, -TAIL_LEN) if i > 0 else Vector3.ZERO)
		var r := lerpf(0.034, 0.029, float(i) / TAIL_SEGS)
		var cap := CapsuleMesh.new()
		cap.radius = r
		cap.height = TAIL_LEN + 2.0 * r
		cap.radial_segments = 12
		cap.rings = 4
		var mi := MeshInstance3D.new()
		mi.mesh = cap
		mi.material_override = _fur(Vector3(0, 1, 0), 1.0 / TAIL_LEN, 0.85, Vector3(0, 0, 1), 2.0)
		mi.rotation.x = PI * 0.5
		mi.position = Vector3(0, 0, -TAIL_LEN * 0.5)
		seg.add_child(mi)
		_tail.append(seg)
		parent = seg


func _make_leg(parent: Node3D, at: Vector3, m_leg: Material, m_paw: Material, r: float) -> Dictionary:
	var pivot := _node(parent, "Leg", at)
	var cyl := CylinderMesh.new()
	cyl.top_radius = r
	cyl.bottom_radius = r * 0.92
	cyl.height = 1.0
	cyl.radial_segments = 12
	cyl.rings = 1
	var leg := MeshInstance3D.new()
	leg.mesh = cyl
	leg.material_override = m_leg
	pivot.add_child(leg)
	_sphere(pivot, Vector3(r, r, r) * 1.05, Vector3.ZERO, m_leg, 12)
	var paw_pivot := _node(pivot, "Paw", Vector3(0, -0.2, 0))
	_sphere(paw_pivot, Vector3(PAW_R * 1.25, PAW_R, PAW_R * 1.55), Vector3(0, 0, 0.012), m_paw, 16)
	return {"pivot": pivot, "leg": leg, "paw_pivot": paw_pivot}


func _node(parent: Node3D, n: String, pos: Vector3) -> Node3D:
	var node := Node3D.new()
	node.name = n
	node.position = pos
	parent.add_child(node)
	return node


func _sphere(parent: Node3D, radii: Vector3, pos: Vector3, mat: Material, segs := 20) -> MeshInstance3D:
	if not _sphere_meshes.has(segs):
		var sm := SphereMesh.new()
		sm.radius = 0.5
		sm.height = 1.0
		sm.radial_segments = segs
		sm.rings = segs / 2
		_sphere_meshes[segs] = sm
	var mi := MeshInstance3D.new()
	mi.mesh = _sphere_meshes[segs]
	mi.material_override = mat
	mi.scale = radii * 2.0
	mi.position = pos
	parent.add_child(mi)
	return mi


func _cone(parent: Node3D, r: float, h: float, mat: Material) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = 0.004
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 12
	c.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = c
	mi.material_override = mat
	mi.position = Vector3(0, h * 0.5, 0)
	parent.add_child(mi)
	return mi


func _fur(axis: Vector3, freq: float, amount: float, cream_dir: Vector3, cream_start: float,
		cream_dir2 := Vector3(0, 0, 1), cream2_start := 2.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FUR_SHADER
	m.set_shader_parameter("fur_color", C_FUR)
	m.set_shader_parameter("stripe_color", C_STRIPE)
	m.set_shader_parameter("cream_color", C_CREAM)
	m.set_shader_parameter("stripe_axis", axis)
	m.set_shader_parameter("stripe_freq", freq)
	m.set_shader_parameter("stripe_amount", amount)
	m.set_shader_parameter("cream_dir", cream_dir)
	m.set_shader_parameter("cream_start", cream_start)
	m.set_shader_parameter("cream_dir2", cream_dir2)
	m.set_shader_parameter("cream2_start", cream2_start)
	return m


func _flat(c: Color, rough := 1.0, emit := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED if rough >= 1.0 else BaseMaterial3D.SPECULAR_SCHLICK_GGX
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emit
	return m
