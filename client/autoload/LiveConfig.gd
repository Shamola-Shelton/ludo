extends Node

## Settings that can be changed for every installed game without a new version: force update,
## closing online play for maintenance, moving to another server, a message on the home screen.
## They are edited in the Firebase console (Remote Config); docs/FIREBASE.md lists them.
## Nothing about the player is sent to read them. Offline, the last known settings count.

signal changed

const CACHE_PATH := "user://live_config.json"
const ASK_AGAIN_AFTER := 3600.0   # seconds, when the game comes back to the front

var values: Dictionary = {}
var _asked_at := -ASK_AGAIN_AFTER


func _ready() -> void:
	if DisplayServer.get_name() == "headless" or get_tree().get_script() != null:   # tests and tools
		return
	if FileAccess.file_exists(CACHE_PATH):
		var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(CACHE_PATH))
		if saved is Dictionary:
			values = saved
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED and is_inside_tree() and get_tree().get_script() == null:
		refresh()


func refresh() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _asked_at < ASK_AGAIN_AFTER:
		return
	_asked_at = now
	var fresh: Variant = await fetch()
	if fresh is Dictionary:
		if fresh != values:
			values = fresh
			var f := FileAccess.open(CACHE_PATH, FileAccess.WRITE)
			if f != null:
				f.store_string(JSON.stringify(values))
			changed.emit()
	else:
		_asked_at = -ASK_AGAIN_AFTER   # no connection: try again next time


## The settings as {name: text}, or null when Firebase can't be reached.
func fetch() -> Variant:
	var cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/firebase.json"))
	if not cfg is Dictionary:
		return null
	var http := HTTPRequest.new()
	http.timeout = 10.0
	add_child(http)
	var url := "https://firebaseremoteconfig.googleapis.com/v1/projects/%s/namespaces/firebase:fetch?key=%s" % [cfg["project_number"], cfg["api_key"]]
	var out: Variant = null
	if http.request(url, ["Content-Type: application/json"], HTTPClient.METHOD_POST,
			JSON.stringify({"appId": cfg["app_id"], "appInstanceId": "game"})) == OK:
		var answer: Array = await http.request_completed
		if answer[0] == HTTPRequest.RESULT_SUCCESS and answer[1] == 200:
			var data: Variant = JSON.parse_string((answer[3] as PackedByteArray).get_string_from_utf8())
			if data is Dictionary and data.get("entries") is Dictionary:
				out = data["entries"]
	http.queue_free()
	return out


func text(key: String) -> String:
	return String(values.get(key, ""))


## This version is too old to play.
func must_update() -> bool:
	return is_older(_version(), text("min_version"))


func update_available() -> bool:
	return is_older(_version(), text("latest_version"))


func open_store() -> void:
	var url := text("store_url")
	if url.begins_with("https://"):
		OS.shell_open(url)


func online_open() -> bool:
	return text("online_open") != "false"


## Another server for every installed game, or "".
func server_url() -> String:
	var url := text("server_url")
	return url if url.begins_with("wss://") else ""


## Message for the home screen in the player's language, or "".
func notice() -> String:
	var by_language: Variant = JSON.parse_string(text("notice")) if not text("notice").is_empty() else null
	if not by_language is Dictionary:
		return ""
	return String(by_language.get(SettingsStore.active_language(), by_language.get("en", "")))


static func _version() -> String:
	return String(ProjectSettings.get_setting("application/config/version", "0.0.0"))


## Compares versions such as "0.9.0" and "0.10". An empty or broken `than` never blocks anybody.
static func is_older(version: String, than: String) -> bool:
	var a := version.split(".")
	var b := than.split(".")
	for part in b:
		if not part.is_valid_int():
			return false
	for i in range(maxi(a.size(), b.size())):
		var x := int(a[i]) if i < a.size() else 0
		var y := int(b[i]) if i < b.size() else 0
		if x != y:
			return x < y
	return false
