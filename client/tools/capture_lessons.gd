extends SceneTree

## Plays the Thief School lessons by themselves and saves a picture of every step.
## Usage: Godot --path client -s res://tools/capture_lessons.gd -- <out_dir> [WxH] [language] [lesson]


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var wh := (args[1] if args.size() > 1 else "1080x1920").split("x")
	var prefs := root.get_node("SettingsStore")
	if args.size() > 2:
		prefs.language = args[2]
		prefs.apply_language()
	prefs.bot_turn_delay = 0.1
	root.mode = Window.MODE_WINDOWED
	await process_frame
	root.size = Vector2i(int(wh[0]), int(wh[1]))
	for lesson in Lessons.ALL:
		if args.size() > 3 and args[3] != String(lesson["id"]):
			continue
		root.get_node("AppRouter").match_config = {"mode": "tutorial", "lesson": lesson["id"]}
		var scene: Node = (load("res://scenes/app/MatchScene.tscn") as PackedScene).instantiate()
		root.add_child(scene)
		scene.base_speed = 3.0
		Engine.time_scale = 3.0
		var t: Node = scene._tutorial
		var shown := -1
		while not t._done:
			await process_frame
			if scene._is_animating or not scene._my_turn() or t._step == shown:
				continue
			shown = t._step
			for _i in range(30):
				await process_frame
			var step: Dictionary = t.steps[shown]
			if step["do"] == "gadget":
				scene._on_gadget_slot_pressed(0)
				await process_frame
			root.get_texture().get_image().save_png(args[0].path_join("%s_%02d.png" % [lesson["id"], shown + 1]))
			match String(step["do"]):
				"next":
					t._next_btn.pressed.emit()
				"roll":
					scene._on_roll_pressed()
				"move":
					var legal: Array = scene.engine.get_legal_moves(scene.state)
					for i in range(legal.size()):
						if int(legal[i]["destination"]) == int(step["dest"]):
							scene._execute_move(i)
							break
				"gadget":
					for act in scene.engine.get_legal_gadget_actions(scene.state):
						if int(act["target_space_id"]) == int(step["target"]):
							scene._execute_gadget(act)
							break
		for _i in range(60):
			await process_frame
		root.get_texture().get_image().save_png(args[0].path_join("%s_end.png" % lesson["id"]))
		scene.queue_free()
		await process_frame
	quit(0)
