extends SceneTree

## End-to-end check of the match screen: plays whole matches through real mouse clicks (roll
## button, thieves, glowing tiles, gadgets) and resizes the window on the way. Fails if the
## screen stops responding, a click does nothing, or one tap causes two actions.
## Matches 1-4 are local (some pass-and-play), 5 is the tutorial, 6 the weekly heist and 7 an
## online match against a server in this process, with the connection cut halfway. 8 to 12 are
## the other Thief School lessons, 13 and 14 Master Heist. Comfort
## settings are switched on along the way, and every results screen plays its replay.
## Usage: godot --headless --path client -s res://tests/play_match_scene.gd -- [matches] [screenshot_dir]

const STALL_FRAMES := 1500
const ONLINE_PORT := 18912
const SIZES: Array[Vector2i] = [Vector2i(1080, 1920), Vector2i(1920, 1080), Vector2i(1080, 2400), Vector2i(1536, 2048)]

var _rng := RandomNumberGenerator.new()
var _shots := ""
var _shot_names := {}
var _failed := false


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var count := int(args[0]) if args.size() > 0 else 7
	_shots = args[1] if args.size() > 1 else ""
	var profile := root.get_node("ProfileStore")
	var saved := {}
	for key in profile._fields():
		var v: Variant = profile.get(key)
		saved[key] = v.duplicate(true) if v is Array or v is Dictionary else v
	var settings := root.get_node("SettingsStore")
	root.mode = Window.MODE_WINDOWED
	root.get_node("SettingsStore").bot_turn_delay = 0.15
	for i in range(count):
		_rng.seed = 100 + i
		settings.crew_symbols = i in [2, 5]
		settings.left_handed = i in [2, 3, 5]
		settings.reduced_motion = i == 3
		await _play(i)
		if _failed:
			break
	for key in saved.keys():
		profile.set(key, saved[key])
	profile.save()
	print("[FAIL] match screen" if _failed else "[OK] match screen: %d matches played by mouse" % count)
	quit(1 if _failed else 0)


func _click(pos: Vector2) -> void:
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		# push_input takes window pixels; the scene works in canvas units.
		ev.position = root.get_final_transform() * pos
		ev.global_position = ev.position
		root.push_input(ev)


func _shot(shot_name: String) -> void:
	if _shots == "" or _shot_names.has(shot_name):
		return
	_shot_names[shot_name] = true
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(_shots.path_join(shot_name + ".png"))


func _play(index: int) -> void:
	var room_size := 2 if index in [1, 3, 4, 13] else 4
	var router := root.get_node("AppRouter")
	var kind: String = {4: "tutorial", 5: "weekly", 6: "online"}.get(index, "tutorial" if index > 6 and index < 12 else "casual")
	root.size = SIZES[index % SIZES.size()]
	await process_frame
	var server: GameServer = null
	var net := root.get_node("NetClient")
	var scene: Node
	if kind == "online":
		server = GameServer.new()
		server.data_dir = "user://server_test"
		server.turn_seconds = 400.0
		root.add_child(server)
		server.start(ONLINE_PORT)
		net.connect_to("ws://127.0.0.1:%d" % ONLINE_PORT)
		net.create_room(4)
		while net.room.is_empty():
			await process_frame
		net.start_match()
		while current_scene == null or current_scene.get("engine") == null:
			await process_frame
		scene = current_scene
	else:
		if kind == "tutorial":
			router.match_config = {"mode": "tutorial", "lesson": Lessons.ALL[maxi(0, index - 6) % Lessons.ALL.size()]["id"]}
		else:
			router.match_config = {"room_size": room_size, "human_seats": [0] if index % 4 < 2 else [0, 2], "seed": 500 + index, "mode": "casual"}
		if index >= 12:
			router.match_config.merge({"mode": "master", "title": "MASTER HEIST", "overrides": RulesEngine.MASTER, "human_seats": [0] if index % 2 == 0 else [0, 2]}, true)
		if kind == "weekly":
			var week := WeeklyHeist.current()
			router.match_config.merge({"mode": "weekly", "title": week["title"], "overrides": week["overrides"]}, true)
		scene = (load("res://scenes/app/MatchScene.tscn") as PackedScene).instantiate()
		root.add_child(scene)
		current_scene = scene
	await process_frame
	scene.base_speed = 12.0
	Engine.time_scale = 12.0
	var last_version := -1
	var idle := 0
	var clicks := 0
	var frames := 0
	var cut := false
	while not scene._tutorial._done if kind == "tutorial" else scene.state.phase != MatchState.TurnPhase.MATCH_OVER:
		await process_frame
		frames += 1
		var st: MatchState = scene.state
		if frames % 900 == 0:
			root.size = SIZES[_rng.randi_range(0, SIZES.size() - 1)]
		if kind == "online" and st.round_number == 4 and not cut:
			cut = true
			net._ws.close(4000, "test")
		if st.match_version != last_version:
			last_version = st.match_version
			idle = 0
		else:
			idle += 1
		if idle > STALL_FRAMES:
			printerr("stalled in match %d (%s): phase %d seat %d round %d animating %s" % [index, kind, st.phase, st.get_current_seat(), st.round_number, scene._is_animating])
			_failed = true
			break
		if frames == 40:
			await _shot("%s_%d" % [kind, index])
		if scene._is_animating or not scene._my_turn() or frames % 3 != 0 or (kind == "online" and not net.online):
			continue
		clicks += 1
		if kind == "tutorial":
			await _act_tutorial(scene)
		else:
			await _act(scene, st)
	if kind == "tutorial" and clicks > scene._tutorial.steps.size() * 3:
		printerr("lesson %s needed %d clicks for %d steps: something covers a tile" % [scene._tutorial.lesson["id"], clicks, scene._tutorial.steps.size()])
		_failed = true
	if not _failed:
		for _i in range(300):
			await process_frame
			if scene._gameover_overlay != null and not scene._is_animating:
				break
		if scene._gameover_overlay == null:
			printerr("match %d (%s) ended without a results screen" % [index, kind])
			_failed = true
		await _shot("results_%s_%d" % [kind, index])
		if kind != "tutorial":
			await _check_replay(scene, index)
		print("match %d %s (%dP): %s, round %d, %d clicks" % [index, kind, room_size, scene.state.end_reason, scene.state.round_number, clicks])
	if server != null:
		net.leave_room()
		net.disconnect_now()
		server.stop()
		server.queue_free()
	scene.queue_free()
	current_scene = null
	await process_frame
	Engine.time_scale = 1.0


func _check_replay(scene: Node, index: int) -> void:
	var winner: int = scene.state.winner_seat
	var coins: int = scene.state.players[0].get("secured_loot", 0)
	for b in (scene._gameover_overlay as Node).find_children("*", "Button", true, false):
		if (b as Button).text.begins_with("WATCH"):
			(b as Button).pressed.emit()
	if not scene._replaying:
		printerr("match %d has no replay" % index)
		_failed = true
		return
	var frames := 0
	while scene._replaying and frames < 2000:
		await process_frame
		frames += 1
		if frames == 5:
			await _shot("replay_%d" % index)
	if scene._replaying or not scene._gameover_overlay.visible or scene.state.winner_seat != winner or int(scene.state.players[0]["secured_loot"]) != coins:
		printerr("match %d: the replay did not return to the results" % index)
		_failed = true


## Does what the lesson says, and first something it did not ask for.
func _act_tutorial(scene: Node) -> void:
	var t: Node = scene._tutorial
	var step: int = t._step
	await _shot("%s_%02d" % [t.lesson["id"], step + 1])
	if t._step != step or scene._is_animating:
		return
	match String(t.steps[step]["do"]):
		"next":
			_click((scene._roll_btn as Button).get_global_rect().get_center())
			_click((t._next_btn as Button).get_global_rect().get_center())
		"roll":
			_click((scene._roll_btn as Button).get_global_rect().get_center())
		"move":
			_click((scene._roll_btn as Button).get_global_rect().get_center())
			_click(scene.stage_rig.camera.unproject_position(scene.board_3d.get_token_surface_pos(int(t.steps[step]["dest"]), 0, 0)))
		"gadget":
			_click((scene._gadget_btns[0] as Button).get_global_rect().get_center())
			await process_frame
			# On the head of the thief that stands there, as people do
			for tok in scene.state.get_tokens_at_space(int(t.steps[step]["target"])):
				_click(_face(scene, int(tok["id"])))
				break


## The forehead on screen, worked out from the drawn model and not from the game's own
## hit test. In the thief models the mask is at 0.85 and the hat ends at 1.3.
func _face(scene: Node, token_id: int) -> Vector2:
	return scene.stage_rig.camera.unproject_position(scene._token_nodes[token_id]._model.to_global(Vector3(0, 1.0, 0)))


func _act(scene: Node, st: MatchState) -> void:
	var eng: RulesEngine = scene.engine
	if not st.gadget_used_this_turn and scene._armed_gadget == "":
		var g := BotAI.choose_gadget_action(st, eng)
		if not g.is_empty():
			var slot: int = (st.players[st.get_current_seat()]["gadgets"] as Array).find(String(g["gadget"]))
			_click((scene._gadget_btns[slot] as Button).get_global_rect().get_center())
			await process_frame
			if scene._armed_gadget == "":
				printerr("gadget button did not arm ", g)
				_failed = true
				return
			await _shot("aim_" + String(g["gadget"]))
			if g.has("target_token_id"):
				_click(_face(scene, int(g["target_token_id"])))
			else:
				_click(scene.stage_rig.camera.unproject_position(scene.board_3d.get_token_surface_pos(int(g["target_space_id"]), st.get_current_seat(), 0)))
			return
	if st.phase == MatchState.TurnPhase.AWAITING_ROLL:
		_click((scene._roll_btn as Button).get_global_rect().get_center())
		return
	var legal := eng.get_legal_moves(st)
	var mv: Dictionary = legal[BotAI.choose_move_index(st, eng, _rng)]
	var version := st.match_version
	if scene._selected_token_id != int(mv["token_id"]):
		_click(scene.stage_rig.camera.unproject_position((scene._token_nodes[int(mv["token_id"])] as Node3D).global_position + Vector3(0, 0.45, 0)))
		await process_frame
		if st.match_version > version + 1:
			printerr("one tap caused two actions")
			_failed = true
		if scene._is_animating or st.match_version != version:
			return
	if not (scene.board_3d._tags_container as Node).get_children().is_empty():
		await _shot("destination_tags")
	_click(scene.stage_rig.camera.unproject_position(scene.board_3d.get_token_surface_pos(int(mv["destination"]), int(st.get_current_seat()), 0)))
