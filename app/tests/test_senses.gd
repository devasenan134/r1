extends SceneTree
## Headless checks of the /senses protocol helpers and the panel's senses text.
## Run: godot --headless --path app -s res://tests/test_senses.gd

var failures := 0
var checks := 0


func _initialize() -> void:
	var P := SensesProtocol
	_ok(P.ws_url("192.168.1.20:8000") == "ws://192.168.1.20:8000/senses", "bare host:port")
	_ok(P.ws_url("192.168.1.20") == "ws://192.168.1.20:8000/senses", "default port 8000")
	_ok(P.ws_url("http://laptop.local:9000/") == "ws://laptop.local:9000/senses", "http URL")
	_ok(P.ws_url("https://r1.example:443") == "wss://r1.example:443/senses", "https becomes wss")
	_ok(P.ws_url("ws://10.0.2.2:8000/senses") == "ws://10.0.2.2:8000/senses", "already a ws URL")
	_ok(P.ws_url("") == "" and P.ws_url("   ") == "" and P.ws_url("two words") == "", "rejects empty and spaced")

	var msg := P.encode(1000, 7, "QUJD", 320, 240, -42.34, -12.06)
	var d = JSON.parse_string(msg)
	_ok(d.t == 1000 and d.seq == 7 and d.frame == "QUJD" and d.w == 320 and d.h == 240, "message carries t, seq, frame, size")
	_ok(is_equal_approx(d.level.rms, -42.3) and is_equal_approx(d.level.peak, -12.1), "level rounded to 0.1 dB")
	_ok(not d.has("audio"), "no audio samples in the message")
	_ok(P.echo_rtt(msg, 1038, 7) == 38, "RTT from the echo")
	_ok(P.echo_rtt(msg, 1038, 8) == -1, "stale echo (other seq) is ignored")
	_ok(P.echo_rtt("nope", 1038, 7) == -1, "garbage is ignored")

	var st := P.stats([30, 40, 50, 200])
	_ok(st.last == 200 and st.avg == 80 and st.p95 == 200, "stats last/avg/p95 (%s)" % st)
	_ok(P.stats([]).last == -1, "empty stats")
	_ok(P.backoff(1) == 1.0 and P.backoff(3) == 4.0 and P.backoff(9) == 10.0, "backoff 1, 2, 4 ... capped at 10 s")
	_ok(is_equal_approx(P.dbfs(1.0), 0.0) and P.dbfs(0.0) == -90.0 and is_equal_approx(P.dbfs(0.1), -20.0), "dBFS")

	var S := SettingsPanel
	_ok(S.senses_text("off", "", {}).begins_with("Enter the address"), "off without address asks for it")
	_ok(S.senses_text("live", "a:1", {"last": 38, "p95": 61}).contains("38 ms"), "live shows the round trip")
	_ok(S.senses_text("denied", "a:1", {}).contains("Android settings"), "denied says where to fix it")
	print("\n%d checks, %d failed" % [checks, failures])
	quit(failures)


func _ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		print("    FAIL: ", what)
