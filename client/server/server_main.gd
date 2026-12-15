extends SceneTree

## Standalone game server.
## godot --headless --path client -s res://server/server_main.gd -- [port] [data_dir]
## Without arguments it uses the PORT and DATA_DIR environment variables (most hosts set PORT).
## server/build.py packs it without the rest of the game; docs/ONLINE.md covers hosting.

var _server: GameServer


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var port := GameServer.DEFAULT_PORT
	if args.size() > 0:
		port = int(args[0])
	elif OS.has_environment("PORT"):
		port = int(OS.get_environment("PORT"))
	_server = GameServer.new()
	if args.size() > 1:
		_server.data_dir = args[1]
	elif OS.has_environment("DATA_DIR"):
		_server.data_dir = OS.get_environment("DATA_DIR")
	if OS.has_environment("MAX_ROOMS"):
		_server.max_rooms = maxi(1, int(OS.get_environment("MAX_ROOMS")))
	Engine.max_fps = 30
	root.add_child.call_deferred(_server)
	_listen.call_deferred(port)


func _listen(port: int) -> void:
	var err := _server.start(port)
	if err != OK:
		printerr("Cannot listen on port %d: %s" % [port, error_string(err)])
		quit(1)
		return
	print("Ludo Heist server on port %d, rules %s" % [port, RulesEngine.create_default(1).ruleset["ruleset_version"]])


func _finalize() -> void:
	if _server != null:
		_server.stop()
