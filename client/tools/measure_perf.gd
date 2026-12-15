extends SceneTree

## Dev utility: plays a 4-player bot match at normal speed and prints frame times and draw load.
## Usage: Godot --path client -s res://tools/measure_perf.gd -- [seconds] [WxH]


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var seconds := float(args[0]) if args.size() > 0 else 40.0
	var wh := (args[1] if args.size() > 1 else "1080x1920").split("x")
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(int(wh[0]), int(wh[1]))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	root.get_node("AppRouter").match_config = {"room_size": 4, "human_seats": [], "seed": 7, "mode": "casual"}
	root.add_child((load("res://scenes/app/MatchScene.tscn") as PackedScene).instantiate())
	await create_timer(3.0).timeout
	var times: Array[float] = []
	var calls := 0.0
	var tris := 0.0
	var start := Time.get_ticks_usec()
	var last := start
	while Time.get_ticks_usec() - start < seconds * 1e6:
		await process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
		calls = maxf(calls, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		tris = maxf(tris, Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	times.sort()
	print("%s: %.0f fps average | median %.1f ms | slowest 1%% %.1f ms | max %.0f ms | draw calls <= %d | %dk triangles | video memory %d MB | memory %d MB" % [
		"x".join(wh), times.size() / seconds, times[times.size() / 2], times[int(times.size() * 0.99)], times[-1], calls, int(tris / 1000.0),
		int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0), int(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0)])
	quit(0)
