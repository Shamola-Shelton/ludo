extends SceneTree

## Records a short gameplay trailer (menu, a busy mid-match, a stolen crown) as an AVI with sound.
## Usage: Godot --path client --resolution 720x1280 --write-movie <file.avi> --fixed-fps 30
##        -s res://tools/record_trailer.gd


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var settings := root.get_node("SettingsStore")
	settings.language = "en"
	settings.apply_language()
	settings.graphics = "high"
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(720, 1280)
	var menu := _show("res://scenes/app/MainMenu.tscn")
	await create_timer(2.5).timeout
	menu.queue_free()

	root.get_node("AppRouter").match_config = {"room_size": 4, "human_seats": [], "seed": 21, "mode": "casual"}
	var busy := _show("res://scenes/app/MatchScene.tscn")
	var st: MatchState = busy.state
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	while st.round_number < 8 and st.phase != MatchState.TurnPhase.MATCH_OVER:
		if st.phase == MatchState.TurnPhase.AWAITING_ROLL:
			busy.engine.roll_dice(st)
		else:
			busy.engine.apply_move(st, BotAI.choose_move_index(st, busy.engine, rng))
	busy._sync_board_and_tokens_instant()
	busy._refresh_hud()
	await create_timer(16.0).timeout
	busy.queue_free()

	root.get_node("AppRouter").match_config = {"room_size": 4, "human_seats": [0], "seed": 7, "mode": "casual"}
	var steal := _show("res://scenes/app/MatchScene.tscn")
	await process_frame
	st = steal.state
	st.round_number = 14
	st.players[0]["tokens"][0]["space_id"] = 32
	st.players[0]["tokens"][0]["carried_loot"] = ["diamond_chest"]
	st.players[1]["tokens"][0]["space_id"] = 2
	st.players[1]["tokens"][0]["carried_loot"] = ["royal_treasure"]
	steal._sync_board_and_tokens_instant()
	steal._refresh_hud()
	await create_timer(1.0).timeout
	steal.engine.roll_dice(st, 6)
	var legal: Array = steal.engine.get_legal_moves(st)
	for i in range(legal.size()):
		if int(legal[i]["destination"]) == 2 and not (legal[i]["would_capture"] as Array).is_empty():
			steal._execute_move(i)
			break
	await create_timer(6.0).timeout
	steal.queue_free()
	_show("res://scenes/app/MainMenu.tscn")
	await create_timer(2.0).timeout
	quit(0)


func _show(path: String) -> Node:
	var scene: Node = (load(path) as PackedScene).instantiate()
	root.add_child(scene)
	return scene
