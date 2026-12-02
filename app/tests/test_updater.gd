extends SceneTree
## Headless checks of the update check's decisions (scripts/updater.gd).
## Run: godot --headless --path app -s res://tests/test_updater.gd

var failures := 0
var checks := 0


func _initialize() -> void:
	var cur := "0.1.0"
	_ok(Updater.is_newer("0.2.0", "0.1.9"), "0.2.0 > 0.1.9")
	_ok(Updater.is_newer("0.1.10", "0.1.9"), "numeric, not text, compare")
	_ok(Updater.is_newer("1.0", "0.9.9"), "missing parts count as 0")
	_ok(not Updater.is_newer("0.1.0", "0.1.0"), "same is not newer")
	_ok(not Updater.is_newer("0.0.9", "0.1.0"), "older is not newer")

	var apk := '{"tag_name":"v0.2.0","assets":[{"name":"r1-0.2.0.apk","browser_download_url":"https://example.test/r1-0.2.0.apk"}]}'
	var r := Updater.read_release(200, apk, cur)
	_ok(r.state == "available" and r.latest == "0.2.0", "newer release is available (%s)" % r.state)
	_ok(r.url.ends_with("r1-0.2.0.apk"), "download points at the APK asset")
	_ok(Updater.read_release(200, '{"tag_name":"v0.1.0","assets":[]}', cur).state == "current", "same tag is current")
	_ok(Updater.read_release(200, '{"tag_name":"v0.3.0","assets":[{"name":"notes.txt"}]}', cur).state == "no_apk", "release without an APK")
	_ok(Updater.read_release(404, "", cur).state == "none", "no releases yet")
	_ok(Updater.read_release(403, "", cur).state == "limited", "rate limited")
	_ok(Updater.read_release(500, "", cur).state == "offline", "server error reads as offline")
	_ok(Updater.read_release(200, "not json", cur).state == "offline", "bad body reads as offline")
	var re := RegEx.create_from_string("^\\d+\\.\\d+\\.\\d+$")
	_ok(re.search(Updater.current_version()) != null, "project.godot carries an X.Y.Z version (%s)" % Updater.current_version())
	print("\n%d checks, %d failed" % [checks, failures])
	quit(failures)


func _ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		print("    FAIL: ", what)
