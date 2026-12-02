class_name Senses
extends Node
## The phone's side of the orchestrator's /senses stream. Opt-in: nothing
## starts until the user turns on "Share camera and mic with the laptop".
##
## Camera: front camera, scaled to FRAME_W px wide, JPEG, at most FPS frames a
## second and one frame in flight (the next waits for the echo or a timeout).
## Mic: audio never leaves the phone. Each message carries only the level
## (RMS and peak in dBFS) for the orchestrator's sound saliency.
## The device never thinks: no detection happens here.

signal changed

const FPS := 3.0
const FRAME_W := 320
const JPEG_QUALITY := 0.6
const ECHO_TIMEOUT_S := 3.0
const RTT_WINDOW := 40
const PERM_CAMERA := "android.permission.CAMERA"
const PERM_MIC := "android.permission.RECORD_AUDIO"
const SETTINGS := "user://settings.cfg"

const YCBCR_SHADER := """
shader_type canvas_item;
uniform sampler2D y_tex : filter_linear;
uniform sampler2D cbcr_tex : filter_linear;
uniform sampler2D rgb_tex : filter_linear;
uniform bool separate = true;
uniform vec2 tx = vec2(1.0, 0.0);
uniform vec2 ty = vec2(0.0, 1.0);
uniform vec2 to = vec2(0.0, 0.0);
void fragment() {
	vec2 uv = tx * UV.x + ty * UV.y + to;
	if (separate) {
		float y = texture(y_tex, uv).r;
		vec2 c = texture(cbcr_tex, uv).rg - vec2(0.5);
		COLOR = vec4(y + 1.402 * c.y, y - 0.344136 * c.x - 0.714136 * c.y, y + 1.772 * c.x, 1.0);
	} else {
		COLOR = vec4(texture(rgb_tex, uv).rgb, 1.0);
	}
}
"""

## off | asking | denied | no_camera | connecting | live | retrying
var state := "off"
var enabled := false
var address := ""
var rtt := {"last": -1, "avg": -1, "p95": -1}
var level_db := -90.0
var frames_sent := 0

var _ws: WebSocketPeer
var _url := ""
var _attempt := 0
var _retry_at := 0.0
var _clock := 0.0
var _seq := 0
var _in_flight := false
var _sent_at := 0.0
var _last_send := -10.0
var _capturing := false
var _rtts: Array = []
var _feed: CameraFeed
var _vp: SubViewport
var _rect: ColorRect
var _mic_player: AudioStreamPlayer
var _capture: AudioEffectCapture
var _bus := -1
var _peak_lin := 0.0
var _rms_lin := 0.0
var _paused := false
var _starting := false
var _asked_mic := false
var _req := 0          # id of the latest permission request; one answer per id
var _bound_type := -1
var _format := {}


## What R1 is sending, for the settings panel (null until the camera runs).
func preview() -> Texture2D:
	return _vp.get_texture() if _vp else null


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		address = cfg.get_value("senses", "address", "")
		if cfg.get_value("senses", "enabled", false) and address != "":
			set_enabled.call_deferred(true)
	get_tree().on_request_permissions_result.connect(_on_permission)


func set_address(a: String) -> void:
	address = a.strip_edges()
	_save()
	if enabled:
		_stop_link()
		_connect()


func set_enabled(on: bool) -> void:
	enabled = on
	_save()
	if on:
		_start()
	else:
		_stop()


func _start() -> void:
	if _starting:
		return
	if SensesProtocol.ws_url(address) == "":
		_set_state("off")
		return
	if not _have(PERM_CAMERA) or not _have(PERM_MIC):
		# Ask at the moment of use, only for what's needed. The system dialogs
		# pause the app; _settle_permissions() decides once they are gone.
		_set_state("asking")
		_asked_mic = _have(PERM_CAMERA)
		_ask(PERM_MIC if _asked_mic else PERM_CAMERA)
		return
	_starting = true
	await _start_camera()
	_starting = false
	if not enabled or _feed == null:
		return
	_start_mic()
	_connect()


func _stop() -> void:
	_stop_link()
	_stop_camera()
	_stop_mic()
	_set_state("off")


func _have(perm: String) -> bool:
	if OS.get_name() != "Android":
		return true
	return perm in OS.get_granted_permissions()


func _ask(perm: String) -> void:
	_req += 1
	OS.request_permission(perm)


func _on_permission(perm: String, _granted: bool) -> void:
	if perm in [PERM_CAMERA, PERM_MIC]:
		_settle_permissions.call_deferred(_req)


## One answer per dialog: ask for the mic after the camera is allowed, start once
## both are, and turn sharing off with an explanation if either is refused.
func _settle_permissions(req: int) -> void:
	if req != _req or state != "asking" or not enabled:
		return
	_req += 1  # this answer is used; a second report of the same dialog is ignored
	var cam := _have(PERM_CAMERA)
	var mic := _have(PERM_MIC)
	if cam and mic:
		_start()
	elif cam and not _asked_mic:
		_asked_mic = true
		_ask(PERM_MIC)
	else:
		_asked_mic = false
		enabled = false
		_save()
		_set_state("denied")


# --- Camera --------------------------------------------------------------------

func _start_camera() -> void:
	CameraServer.monitoring_feeds = true
	var waited := 0.0
	while CameraServer.get_feed_count() == 0 and waited < 3.0:
		await get_tree().create_timer(0.25).timeout
		waited += 0.25
	_feed = null
	for i in CameraServer.get_feed_count():
		var f := CameraServer.get_feed(i)
		if f.get_position() == CameraFeed.FEED_FRONT:
			_feed = f
		elif _feed == null:
			_feed = f
	if _feed == null:
		_set_state("no_camera")
		return
	if _feed.feed_is_active:
		_feed.feed_is_active = false
	_pick_small_format(_feed)
	_feed.feed_is_active = true
	_build_viewport()


func _pick_small_format(f: CameraFeed) -> void:
	var best := -1
	var best_w := 1 << 30
	var formats := f.get_formats()
	for i in formats.size():
		var w := int(formats[i].get("width", 0))
		if w >= FRAME_W and w < best_w:
			best = i
			best_w = w
	_format = formats[best] if best >= 0 else ({} if formats.is_empty() else formats[0])
	if best >= 0:
		f.set_format(best, {})


func _build_viewport() -> void:
	if _vp == null:
		_vp = SubViewport.new()
		_vp.disable_3d = true
		_vp.transparent_bg = false
		_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_rect = ColorRect.new()
		var m := ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = YCBCR_SHADER
		m.shader = sh
		_rect.material = m
		_vp.add_child(_rect)
		add_child(_vp)
	_bind_feed()


## The feed's data type is only known once frames arrive (YUV cameras report RGB
## until then), so this runs again whenever the type changes.
func _bind_feed() -> void:
	_bound_type = _feed.get_datatype()
	var m: ShaderMaterial = _rect.material
	var sep := _bound_type == CameraFeed.FEED_YCBCR_SEP
	m.set_shader_parameter("separate", sep)
	var id := _feed.get_id()
	if sep:
		m.set_shader_parameter("y_tex", _cam_tex(id, CameraServer.FEED_Y_IMAGE))
		m.set_shader_parameter("cbcr_tex", _cam_tex(id, CameraServer.FEED_CBCR_IMAGE))
	else:
		m.set_shader_parameter("rgb_tex", _cam_tex(id, CameraServer.FEED_RGBA_IMAGE))
	var t := _feed.feed_transform
	m.set_shader_parameter("tx", t.x)
	m.set_shader_parameter("ty", t.y)
	m.set_shader_parameter("to", t.origin)
	_size_viewport()


func _size_viewport() -> void:
	# Keep the camera's aspect; a 90 degree feed transform swaps width and height.
	var w := 4.0
	var h := 3.0
	if not _format.is_empty():
		w = maxf(1.0, float(_format.get("width", 4)))
		h = maxf(1.0, float(_format.get("height", 3)))
	var t := _feed.feed_transform
	if absf(t.x.y) > absf(t.x.x):
		var s := w
		w = h
		h = s
	var size := Vector2i(FRAME_W, int(round(FRAME_W * h / w)))
	_vp.size = size
	_rect.size = Vector2(size)


func _cam_tex(id: int, which: int) -> CameraTexture:
	var ct := CameraTexture.new()
	ct.camera_feed_id = id
	ct.which_feed = which
	ct.camera_is_active = true
	return ct


func _stop_camera() -> void:
	if _feed:
		_feed.feed_is_active = false
	_feed = null
	CameraServer.monitoring_feeds = false


# --- Mic level (no audio leaves the phone) -------------------------------------

func _start_mic() -> void:
	if _bus < 0:
		_bus = AudioServer.bus_count
		AudioServer.add_bus(_bus)
		AudioServer.set_bus_name(_bus, "R1Mic")
		_capture = AudioEffectCapture.new()
		_capture.buffer_length = 0.2
		AudioServer.add_bus_effect(_bus, _capture)
		AudioServer.set_bus_send(_bus, "Master")
		AudioServer.set_bus_volume_db(_bus, -80.0)  # never play the mic back
	if _mic_player == null:
		_mic_player = AudioStreamPlayer.new()
		_mic_player.stream = AudioStreamMicrophone.new()
		_mic_player.bus = "R1Mic"
		add_child(_mic_player)
	_capture.clear_buffer()
	_mic_player.play()


func _stop_mic() -> void:
	if _mic_player:
		_mic_player.stop()
	level_db = -90.0


func _read_level() -> void:
	if _capture == null or _mic_player == null or not _mic_player.playing:
		return
	var n := _capture.get_frames_available()
	if n == 0:
		return
	var buf := _capture.get_buffer(n)
	var sum := 0.0
	var peak := 0.0
	for v in buf:
		var m := maxf(absf(v.x), absf(v.y))
		sum += m * m
		peak = maxf(peak, m)
	_rms_lin = sqrt(sum / n)
	_peak_lin = maxf(_peak_lin * 0.9, peak)
	level_db = SensesProtocol.dbfs(_rms_lin)


# --- Link ------------------------------------------------------------------------

func _connect() -> void:
	_url = SensesProtocol.ws_url(address)
	if _url == "":
		_set_state("off")
		return
	_ws = WebSocketPeer.new()
	_ws.outbound_buffer_size = 1 << 20
	_ws.inbound_buffer_size = 1 << 20
	if _ws.connect_to_url(_url) != OK:
		_schedule_retry()
		return
	_in_flight = false
	_set_state("connecting")


func _stop_link() -> void:
	if _ws:
		_ws.close()
	_ws = null
	_in_flight = false
	_attempt = 0
	_rtts.clear()
	rtt = SensesProtocol.stats(_rtts)


func _schedule_retry() -> void:
	_attempt += 1
	_retry_at = _clock + SensesProtocol.backoff(_attempt)
	_ws = null
	_set_state("retrying")


func _process(delta: float) -> void:
	_clock += delta
	if not enabled or _paused:
		return
	_read_level()
	if _ws == null:
		if state == "retrying" and _clock >= _retry_at:
			_connect()
		return
	_ws.poll()
	match _ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if state != "live":
				_attempt = 0
				_set_state("live")
			_receive()
			if _in_flight and _clock - _sent_at > ECHO_TIMEOUT_S:
				_in_flight = false  # lost echo: don't stall the stream
			if not _in_flight and not _capturing and _feed and _clock - _last_send >= 1.0 / FPS:
				_send_frame()
		WebSocketPeer.STATE_CLOSED:
			_schedule_retry()


func _receive() -> void:
	while _ws.get_available_packet_count() > 0:
		var text := _ws.get_packet().get_string_from_utf8()
		var r := SensesProtocol.echo_rtt(text, Time.get_ticks_msec(), _seq)
		if r >= 0 and _in_flight:
			_in_flight = false
			_rtts.append(r)
			if _rtts.size() > RTT_WINDOW:
				_rtts.pop_front()
			rtt = SensesProtocol.stats(_rtts)
			changed.emit()


func _send_frame() -> void:
	if _feed.get_datatype() != _bound_type:
		_bind_feed()
	_capturing = true
	_last_send = _clock
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	_capturing = false
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	var img := _vp.get_texture().get_image()
	var jpg := img.save_jpg_to_buffer(JPEG_QUALITY)
	_seq += 1
	var msg := SensesProtocol.encode(Time.get_ticks_msec(), _seq, Marshalls.raw_to_base64(jpg),
		img.get_width(), img.get_height(), level_db, SensesProtocol.dbfs(_peak_lin))
	if _ws.send_text(msg) == OK:
		_in_flight = true
		_sent_at = _clock
		frames_sent += 1


# --- Lifecycle -------------------------------------------------------------------

func _notification(what: int) -> void:
	# Backgrounded: release the camera and mic and drop the link; come back on resume.
	if state == "asking":
		# A permission dialog pauses and resumes the app; that is not a background trip.
		if what == NOTIFICATION_APPLICATION_RESUMED:
			_settle_permissions.call_deferred(_req)
		return
	if what == NOTIFICATION_APPLICATION_PAUSED and enabled and not _paused:
		_paused = true
		_stop_link()
		_stop_camera()
		_stop_mic()
	elif what == NOTIFICATION_APPLICATION_RESUMED and _paused:
		_paused = false
		if enabled:
			_start()


func _set_state(s: String) -> void:
	state = s
	changed.emit()


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("senses", "address", address)
	cfg.set_value("senses", "enabled", enabled)
	cfg.save(SETTINGS)
