extends SceneTree

## Dev utility: records a capture and a bank at normal speed as numbered frames, to review the
## camera push-in, slow motion and thief animations.
## Usage: Godot --path client -s res://tools/capture_moment.gd -- <out_dir>


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1080, 1920)
	root.get_node("AppRouter").match_config = {"room_size": 4, "human_seats": [0], "seed": 7, "mode": "casual"}
	root.get_node("SettingsStore").bot_turn_delay = 99.0
	var scene: Node = (load("res://scenes/app/MatchScene.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for _i in range(20):
		await process_frame
	var st: MatchState = scene.state
	st.players[0]["tokens"][0]["space_id"] = 32
	st.players[0]["tokens"][0]["carried_loot"] = ["diamond_chest"]
	st.players[1]["tokens"][0]["space_id"] = 2
	st.players[1]["tokens"][0]["carried_loot"] = ["royal_treasure"]
	st.board_treasures.erase(34)
	scene._sync_board_and_tokens_instant()
	scene.engine.roll_dice(st, 6)
	var legal: Array = scene.engine.get_legal_moves(st)
	for i in range(legal.size()):
		if int(legal[i]["destination"]) == 2 and not (legal[i]["would_capture"] as Array).is_empty():
			scene._execute_move(i)
			break
	# Saving PNGs is slow, so keep the frames in memory until the scene has played out.
	var frames: Array[Image] = []
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 7500:
		await process_frame
		if Time.get_ticks_msec() - t0 >= frames.size() * 200:
			var img := root.get_texture().get_image()
			img.resize(540, 960, Image.INTERPOLATE_BILINEAR)
			frames.append(img)
	for n in range(frames.size()):
		frames[n].save_png(out.path_join("m%02d.png" % n))
	quit(0)
