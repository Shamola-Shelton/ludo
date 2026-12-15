extends Node

## Opt-in diagnostics: crash detection and a handful of gameplay counters. Nothing is recorded
## or sent unless the player says yes (Settings > Share diagnostics). No names, contacts,
## location or advertising id. The exact list is in docs/PRIVACY.md.
## On Android it goes to Firebase (Analytics and Crashlytics, through the plugin in
## addons/ludo_firebase). Elsewhere it goes to our own server with the next online match.

const QUEUE_PATH := "user://diagnostics.jsonl"
const RUNNING_PATH := "user://session.lock"
const MAX_QUEUE := 200

const MAX_ERRORS := 10              # per session: one broken line can fail on every frame

var _firebase: Object = null       # the Android plugin, where there is one
var _sharing := false
var _news := false
var _errors := 0


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if Engine.has_singleton("LudoFirebase"):
		_firebase = Engine.get_singleton("LudoFirebase")
		_apply_choices()
		SettingsStore.settings_changed.connect(_apply_choices)
		OS.add_logger(ErrorCatcher.new(_on_script_error))
	# The marker is removed on a clean exit. If it is still here, the last session crashed or was
	# killed by the system while in front.
	var crashed := FileAccess.file_exists(RUNNING_PATH)
	track("session_start", {"after_crash": crashed, "version": ProjectSettings.get_setting("application/config/version", "dev"),
		"os": OS.get_name(), "renderer_mb": int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0)})
	_mark_running(true)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_EXIT_TREE:
			_mark_running(false)
		NOTIFICATION_APPLICATION_RESUMED:
			_mark_running(true)


func _mark_running(on: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if on and SettingsStore.share_diagnostics:
		var f := FileAccess.open(RUNNING_PATH, FileAccess.WRITE)
		if f != null:
			f.store_string("1")
	elif FileAccess.file_exists(RUNNING_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(RUNNING_PATH))


## Hands the player's choices to Firebase. Everything is off until they say yes.
func _apply_choices() -> void:
	if SettingsStore.share_diagnostics != _sharing:
		_sharing = SettingsStore.share_diagnostics
		_firebase.setSharing(_sharing)
		if _sharing:
			_firebase.setCrashInfo("graphics", RenderingServer.get_video_adapter_name())
	if SettingsStore.news != _news:
		_news = SettingsStore.news
		_firebase.setNews(_news, SettingsStore.active_language())


func has_news() -> bool:
	return _firebase != null


## The screen the player is on: where do people stop, and where was a crash?
func screen(title: String) -> void:
	if _firebase != null and _sharing:
		_firebase.logEvent("screen_view", JSON.stringify({"screen_name": title}))
		_firebase.setCrashInfo("screen", title)


func _on_script_error(message: String, function: String, file: String, line: int) -> void:
	if _sharing and _errors < MAX_ERRORS:
		_errors += 1
		_firebase.recordError(message, function, file, line)


func track(event: String, data: Dictionary = {}) -> void:
	if not SettingsStore.share_diagnostics or DisplayServer.get_name() == "headless":
		return
	if _firebase != null:
		# Analytics already counts sessions, and Crashlytics the crashes
		if event != "session_start":
			_firebase.logEvent(event, JSON.stringify(data.merged({"fps": int(Engine.get_frames_per_second())})))
		return
	var line := data.duplicate()
	line["e"] = event
	line["fps"] = int(Engine.get_frames_per_second())
	line["day"] = Time.get_date_string_from_system(true)
	var lines := _read()
	lines.append(JSON.stringify(line))
	_write(lines.slice(maxi(0, lines.size() - MAX_QUEUE)))


## Sends what is waiting, when the game is connected to the public server anyway.
func flush() -> void:
	if not SettingsStore.share_diagnostics or NetClient.local_server != null or not FileAccess.file_exists(QUEUE_PATH):
		return
	var events := []
	for l in _read().slice(0, 40):
		events.append(JSON.parse_string(l))
	if not events.is_empty():
		NetClient.send({"t": "diag", "events": events})
		_write(_read().slice(40))


func forget_everything() -> void:
	if _firebase != null:
		_firebase.setSharing(false)
		_sharing = false
		_apply_choices()
	if FileAccess.file_exists(QUEUE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(QUEUE_PATH))


func _read() -> PackedStringArray:
	return FileAccess.get_file_as_string(QUEUE_PATH).split("\n", false) if FileAccess.file_exists(QUEUE_PATH) else PackedStringArray()


func _write(lines: PackedStringArray) -> void:
	var f := FileAccess.open(QUEUE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(lines))


## Passes errors in our own scripts on. Godot calls this from any thread.
class ErrorCatcher extends Logger:
	var _report: Callable

	func _init(report: Callable) -> void:
		_report = report

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool,
			error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_WARNING:
			_report.call_deferred(rationale if not rationale.is_empty() else code, function, file, line)
