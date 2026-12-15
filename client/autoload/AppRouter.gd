extends Node

## Screen changes and the settings of the match about to be played.

var match_config: Dictionary = {"room_size": 4, "human_seats": [0], "seed": 0, "mode": "casual"}
var shop_tab := "outfit"
var _after_tutorial := Callable()   # the match a new player chose before being taught


func _ready() -> void:
	# The server starts matches, whichever online screen the player happens to be on.
	NetClient.match_started.connect(func() -> void:
		match_config = {"mode": "online", "title": "ONLINE HEIST" if bool(NetClient.room.get("quick", false)) else "PRIVATE HEIST"}
		_go("res://scenes/app/MatchScene.tscn")
	)


func _go(path: String) -> void:
	Telemetry.screen(path.get_file().get_basename())
	Ads.hide_banner()   # menu screens show it again
	get_tree().change_scene_to_file(path)


func go_to_main_menu() -> void:
	_go("res://scenes/app/MainMenu.tscn")


func go_to_update() -> void:
	_go("res://scenes/app/UpdateScreen.tscn")


func go_to_shop(tab: String = "outfit") -> void:
	shop_tab = tab
	_go("res://scenes/app/Shop.tscn")


func go_to_online() -> void:
	if _teach_first(go_to_online):
		return
	_go("res://scenes/app/OnlineLobby.tscn")


func go_to_room_setup(default_room_size: int = 4) -> void:
	match_config = {"room_size": default_room_size, "mode": "casual"}
	_go("res://scenes/app/RoomSetup.tscn")


func start_match(room_size: int, human_seats: Array[int], rng_seed: int = 0) -> void:
	if not human_seats.is_empty() and _teach_first(start_match.bind(room_size, human_seats.duplicate(), rng_seed)):
		return
	match_config = {"room_size": room_size, "human_seats": human_seats.duplicate(), "seed": rng_seed, "mode": "casual"}
	_go("res://scenes/app/MatchScene.tscn")


func go_to_school() -> void:
	_go("res://scenes/app/School.tscn")


## A new player's first match, of any kind, starts with the tutorial. `then` follows it.
func _teach_first(then: Callable) -> bool:
	if ProfileStore.tutorial_done:
		return false
	start_lesson("first")
	_after_tutorial = then
	return true


## The tutorial was finished or skipped: on to the match the player had chosen.
func play_after_tutorial() -> void:
	var then := _after_tutorial
	_after_tutorial = Callable()
	if then.is_valid():
		then.call()
	else:
		start_match(4, [0] as Array[int])


func start_lesson(id: String) -> void:
	_after_tutorial = Callable()
	match_config = {"mode": "tutorial", "lesson": id, "title": Lessons.find(id)["title"]}
	_go("res://scenes/app/MatchScene.tscn")


func start_weekly() -> void:
	if _teach_first(start_weekly):
		return
	var week := WeeklyHeist.current()
	match_config = {"room_size": 4, "human_seats": [0], "seed": 0, "mode": "weekly", "title": week["title"], "overrides": week["overrides"]}
	_go("res://scenes/app/MatchScene.tscn")
