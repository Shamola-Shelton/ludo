extends SceneTree

## A new player's first match, whichever button started it, begins with the tutorial and then
## goes on to the match they chose. The player's own save is not touched.
## Usage: Godot --headless --path client -s res://tests/tutorial_test.gd

var _failed := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("[ok]   " if ok else "[FAIL] ", what)
	_failed += 0 if ok else 1


func _run() -> void:
	var router := root.get_node("AppRouter")
	var profile := root.get_node("ProfileStore")
	var was_done: bool = profile.tutorial_done
	var one: Array[int] = [0]
	var none: Array[int] = []
	var routes := {
		"play": [router.start_match.bind(4, one), "casual", 4],
		"duel": [router.start_match.bind(2, one), "casual", 2],
		"master": [router.start_match.bind(4, one, 0, true), "master", 4],
		"weekly": [router.start_weekly, "weekly", 4],
	}
	for route in routes:
		var want: Array = routes[route]
		profile.tutorial_done = false
		want[0].call()
		_check(router.match_config["mode"] == "tutorial" and router.match_config["lesson"] == "first", route + ": a new player is taught first")
		profile.tutorial_done = true
		router.play_after_tutorial()
		_check(router.match_config["mode"] == want[1] and router.match_config["room_size"] == want[2], route + ": then the chosen match starts")
		want[0].call()
		_check(router.match_config["mode"] == want[1], route + ": the tutorial comes only once")

	profile.tutorial_done = false
	router.go_to_online()
	_check(router.match_config["mode"] == "tutorial", "online: a new player is taught first")
	profile.tutorial_done = true
	router.play_after_tutorial()
	for _i in range(3):
		await process_frame
	_check(current_scene != null and current_scene.scene_file_path.ends_with("OnlineLobby.tscn"), "online: then the lobby opens")

	profile.tutorial_done = false
	router.start_match(4, none)
	_check(router.match_config["mode"] == "casual", "watching bots needs no tutorial")
	router.start_weekly()
	router.start_lesson("first")
	profile.tutorial_done = true
	router.play_after_tutorial()
	_check(router.match_config["mode"] == "casual", "a lesson from Thief School forgets an earlier choice")

	profile.tutorial_done = was_done
	print("[OK] tutorial" if _failed == 0 else "[FAILED] %d" % _failed)
	quit(_failed)
