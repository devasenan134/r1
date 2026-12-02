class_name Updater
extends Node
## Manual update check against the public GitHub releases of the R1 repo.
## It only runs when the user taps "Check for updates": the app never calls
## out on its own. An available update opens the release's APK in the
## browser, which downloads it; Android then installs it over this one
## (same package, same release key, higher version code).

signal changed

const LATEST_URL := "https://api.github.com/repos/devasenan134/r1/releases/latest"

## idle | checking | current | available | none | no_apk | limited | offline
var state := "idle"
var latest := ""
var download_url := ""

var _http: HTTPRequest


static func current_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0"))


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 12.0
	add_child(_http)
	_http.request_completed.connect(_on_done)


func check() -> void:
	if state == "checking":
		return
	_set_state("checking")
	var err := _http.request(LATEST_URL, ["Accept: application/vnd.github+json", "User-Agent: R1-app"])
	if err != OK:
		_set_state("offline")


func open_download() -> void:
	if download_url != "":
		OS.shell_open(download_url)


func _on_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS:
		_set_state("offline")
		return
	var r := Updater.read_release(code, body.get_string_from_utf8(), current_version())
	latest = r.latest
	download_url = r.url
	_set_state(r.state)


## Pure: turns the GitHub response into {state, latest, url}. Tested headless.
static func read_release(code: int, text: String, current: String) -> Dictionary:
	var out := {"state": "offline", "latest": "", "url": ""}
	if code == 404:
		out.state = "none"
		return out
	if code == 403 or code == 429:
		out.state = "limited"
		return out
	if code != 200:
		return out
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY or not data.has("tag_name"):
		return out
	out.latest = String(data.tag_name).trim_prefix("v")
	if not is_newer(out.latest, current):
		out.state = "current"
		return out
	for asset in data.get("assets", []):
		var name := String(asset.get("name", ""))
		if name.ends_with(".apk"):
			out.url = String(asset.get("browser_download_url", ""))
	out.state = "available" if out.url != "" else "no_apk"
	return out


## True if version a is newer than b ("0.2.0" > "0.1.9"). Missing parts count as 0.
static func is_newer(a: String, b: String) -> bool:
	var pa := a.split(".")
	var pb := b.split(".")
	for i in maxi(pa.size(), pb.size()):
		var x := pa[i].to_int() if i < pa.size() else 0
		var y := pb[i].to_int() if i < pb.size() else 0
		if x != y:
			return x > y
	return false


func _set_state(s: String) -> void:
	state = s
	changed.emit()
