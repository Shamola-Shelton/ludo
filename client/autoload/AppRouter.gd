extends Node

## Manages high-level screen transitions and active match launch config.

var match_config: Dictionary = {
	"room_size": 4,
	"mode_name": "Heist Battle Royale",
	"human_seats": [0],
	"seed": 0,
}


func go_to_main_menu() -> void:
	get_tree().change_scene_to_file("res://scenes/app/MainMenu.tscn")


func go_to_room_setup(default_room_size: int = 4) -> void:
	match_config["room_size"] = default_room_size
	match_config["mode_name"] = "Heist Duel (1v1)" if default_room_size == 2 else "Heist Battle Royale (4P)"
	get_tree().change_scene_to_file("res://scenes/app/RoomSetup.tscn")


func start_match(room_size: int, human_seats: Array[int], rng_seed: int = 0) -> void:
	match_config = {
		"room_size": room_size,
		"mode_name": "Heist Duel (1v1)" if room_size == 2 else "Heist Battle Royale (4P)",
		"human_seats": human_seats.duplicate(),
		"seed": rng_seed,
	}
	get_tree().change_scene_to_file("res://scenes/app/MatchScene.tscn")
