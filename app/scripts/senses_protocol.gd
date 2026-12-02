class_name SensesProtocol
extends RefCounted
## Pure helpers for the /senses stream, kept apart so they test headless.
##
## Contract with the orchestrator (server/main.py, phase 3 step 1 is an echo):
##   phone -> server : {"t": <phone ms>, "seq": <n>, "frame": "<base64 JPEG>",
##                      "w": <px>, "h": <px>, "level": {"rms": <dBFS>, "peak": <dBFS>}}
##   server -> phone : the same text back; RTT = now - t.
## "level" is the only thing the mic contributes. Audio itself never leaves the phone.


## "192.168.1.20:8000", "http://host:8000/" or "ws://host:8000/senses" -> "ws://host:8000/senses".
## Returns "" when the address can't be a host.
static func ws_url(address: String) -> String:
	var a := address.strip_edges()
	for p in ["ws://", "wss://", "http://", "https://"]:
		if a.begins_with(p):
			var secure: bool = p in ["wss://", "https://"]
			a = a.substr(p.length())
			return _finish(a, "wss://" if secure else "ws://")
	return _finish(a, "ws://")


static func _finish(rest: String, scheme: String) -> String:
	var host_port := rest.get_slice("/", 0)
	if host_port == "" or " " in host_port:
		return ""
	if not ":" in host_port:
		host_port += ":8000"
	return scheme + host_port + "/senses"


static func encode(t_ms: int, seq: int, frame_b64: String, w: int, h: int, rms_db: float, peak_db: float) -> String:
	return JSON.stringify({
		"t": t_ms, "seq": seq, "frame": frame_b64, "w": w, "h": h,
		"level": {"rms": snappedf(rms_db, 0.1), "peak": snappedf(peak_db, 0.1)},
	})


## RTT in ms for an echoed message, or -1 if it isn't one of ours.
static func echo_rtt(text: String, now_ms: int, expected_seq: int) -> int:
	var d = JSON.parse_string(text)
	if typeof(d) != TYPE_DICTIONARY or not d.has("t") or not d.has("seq"):
		return -1
	if int(d.seq) != expected_seq:
		return -1
	return maxi(0, now_ms - int(d.t))


## {last, avg, p95} over the recent RTT samples (ms).
static func stats(samples: Array) -> Dictionary:
	if samples.is_empty():
		return {"last": -1, "avg": -1, "p95": -1}
	var s := samples.duplicate()
	s.sort()
	var total := 0
	for x in s:
		total += int(x)
	var i := clampi(int(ceil(0.95 * s.size())) - 1, 0, s.size() - 1)
	return {"last": int(samples[-1]), "avg": int(round(float(total) / s.size())), "p95": int(s[i])}


## Seconds to wait before reconnect attempt n (1, 2, 4, 8, then 10).
static func backoff(attempt: int) -> float:
	return minf(10.0, pow(2.0, maxi(0, attempt - 1)))


## dBFS of a linear level, floored at -90.
static func dbfs(x: float) -> float:
	return maxf(-90.0, 20.0 * log(maxf(x, 1e-6)) / log(10.0))
