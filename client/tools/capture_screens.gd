extends SceneTree

## Dev utility: renders key scenes and saves PNG screenshots for visual review.
## Usage: Godot --path client -s res://tools/capture_screens.gd -- <out_dir> [room_size] [WxH] [language] [large]
## WxH (default 1080x1920) simulates other phone/tablet aspect ratios.

var _out_dir := "user://screens"
var _room_size := 4
var _size := Vector2i(1080, 1920)


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() >= 1:
		_out_dir = args[0]
	if args.size() >= 2:
		_room_size = int(args[1])
	if args.size() >= 3 and "x" in args[2]:
		var wh := args[2].split("x")
		_size = Vector2i(int(wh[0]), int(wh[1]))
	DirAccess.make_dir_recursive_absolute(_out_dir)
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var prefs := root.get_node("SettingsStore")
	prefs.graphics = "high"
	if args.size() >= 4:
		prefs.language = args[3]
		prefs.apply_language()
	if args.size() >= 5:
		prefs.large_text = true
		(load("res://scripts/ui/UIStyle.gd") as GDScript).set("text_scale", 1.15)
	root.mode = Window.MODE_WINDOWED
	await process_frame
	root.size = _size
	await process_frame
	await _capture("res://scenes/app/MainMenu.tscn", "main_menu.png", 40)
	await _capture("res://scenes/app/School.tscn", "school.png", 30)
	await _capture("res://scenes/app/School.tscn", "school_rules.png", 30, 0, "", false, {"_tab": "rules"})
	await _capture("res://scenes/app/MainMenu.tscn", "menu_settings.png", 40, 0, "_show_settings_modal")
	for m in ["missions", "weekly", "profile", "privacy"]:
		await _capture("res://scenes/app/MainMenu.tscn", "menu_%s.png" % m, 30, 0, "_show_" + m)
	await _capture("res://scenes/app/Shop.tscn", "shop_hats.png", 30)
	for tab in ["dice", "theme"]:
		await _capture("res://scenes/app/Shop.tscn", "shop_%s.png" % tab, 30, 0, "", false, {"_tab": tab})
	await _capture("res://scenes/app/OnlineLobby.tscn", "online.png", 20)
	var net := root.get_node("NetClient")
	net.room = {"code": "K7PXQ", "size": 4, "quick": false, "host": true, "members": [
		{"name": "Robin", "host": true, "online": true}, {"name": "Sam", "host": false, "online": true}]}
	await _capture("res://scenes/app/OnlineLobby.tscn", "online_room.png", 20)
	net.room = {}
	await _capture("res://scenes/app/RoomSetup.tscn", "room_setup.png", 20)
	var router := root.get_node_or_null("AppRouter")
	if router != null:
		router.match_config = {"room_size": _room_size, "human_seats": [0], "seed": 1234, "mode": "casual"}
	var settings := root.get_node_or_null("SettingsStore")
	if settings != null:
		settings.bot_turn_delay = 99.0
	await _capture("res://scenes/app/MatchScene.tscn", "match_%dp.png" % _room_size, 60)
	await _capture("res://scenes/app/MatchScene.tscn", "match_%dp_mid.png" % _room_size, 60, 70)
	await _capture("res://scenes/app/MatchScene.tscn", "match_paused.png", 40, 0, "_show_pause_menu")
	await _capture("res://scenes/app/MatchScene.tscn", "match_gadgets.png", 60, 70, "", true)
	quit(0)


func _capture(scene_path: String, file_name: String, frames: int, fast_forward_steps: int = 0, call_method: String = "", stage_gadgets: bool = false, vars := {}) -> void:
	for c in root.get_children():
		if c.name not in ["SettingsStore", "ProfileStore", "DisplayManager", "AudioManager", "AppRouter", "NetClient", "Telemetry"]:
			c.queue_free()
	var scene: Node = (load(scene_path) as PackedScene).instantiate()
	for key in vars:
		scene.set(key, vars[key])
	root.add_child(scene)
	for _i in range(frames):
		await process_frame
	if fast_forward_steps > 0:
		_fast_forward(scene, fast_forward_steps)
		if stage_gadgets:
			_stage_gadgets(scene)
		for _i in range(20):
			await process_frame
	if call_method != "":
		scene.call(call_method)
		for _i in range(10):
			await process_frame
	var img := root.get_texture().get_image()
	img.save_png(_out_dir.path_join(file_name))
	print("[CAPTURED] ", _out_dir.path_join(file_name))
	scene.queue_free()
	await process_frame


func _fast_forward(scene: Node, steps: int) -> void:
	## Plays bot moves straight through the rules engine, then re-syncs the view, so the
	## capture shows a realistic mid-game board (loot carried, coins banked, gadgets held).
	var eng: RulesEngine = scene.get("engine")
	var st: MatchState = scene.get("state")
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var n := 0
	while n < steps and st.phase != MatchState.TurnPhase.MATCH_OVER:
		n += 1
		if st.phase == MatchState.TurnPhase.AWAITING_ROLL:
			eng.roll_dice(st)
		elif st.phase == MatchState.TurnPhase.AWAITING_MOVE:
			eng.apply_move(st, BotAI.choose_move_index(st, eng, rng))
	# Stop on the human's turn after a roll so move highlights are visible
	var guard := 0
	while guard < 40 and st.phase != MatchState.TurnPhase.MATCH_OVER and not (st.get_current_seat() == 0 and st.phase == MatchState.TurnPhase.AWAITING_MOVE):
		guard += 1
		if st.phase == MatchState.TurnPhase.AWAITING_ROLL:
			eng.roll_dice(st)
		elif st.phase == MatchState.TurnPhase.AWAITING_MOVE:
			eng.apply_move(st, BotAI.choose_move_index(st, eng, rng))
	scene.call("_sync_board_and_tokens_instant")
	scene.call("_refresh_hud")
	scene.call("_update_selection_visuals")


func _stage_gadgets(scene: Node) -> void:
	## Phase 4 visual check: an armed and an unarmed Dynamite charge, a shielded and a smoked
	## thief, and the human aiming a Blaster (targets highlighted).
	var st: MatchState = scene.get("state")
	var board_ids: Array[int] = []
	for tid in st.tokens_by_id.keys():
		var t: Dictionary = st.tokens_by_id[tid]
		if int(t["space_id"]) >= 0 and int(t["seat"]) != 0:
			board_ids.append(int(tid))
	if board_ids.size() >= 2:
		st.tokens_by_id[board_ids[0]]["shielded"] = true
		st.tokens_by_id[board_ids[1]]["smoked_until_owner_turn"] = true
	st.dynamites.append({"id": 900, "owner_seat": 1, "space_id": 22, "turns_remaining": 1, "armed": true})
	st.dynamites.append({"id": 901, "owner_seat": 2, "space_id": 31, "turns_remaining": 1, "armed": false})
	for tid in board_ids:
		var sid := int(st.tokens_by_id[tid]["space_id"])
		if sid >= 2 and sid < 36 and not st.tokens_by_id[tid]["shielded"]:
			st.players[0]["tokens"][0]["space_id"] = sid - 2  # Blue thief in Blaster range
			break
	st.gadget_used_this_turn = false
	st.players[0]["gadgets"] = ["blaster", "shield"]
	scene.call("_sync_board_and_tokens_instant")
	scene.set("_armed_gadget", "blaster")
	scene.call("_refresh_hud")
	scene.call("_update_selection_visuals")
