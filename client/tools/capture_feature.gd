extends SceneTree

## Store feature graphic: the menu scene without its buttons.
## Usage: Godot --path client -s res://tools/capture_feature.gd -- <out.png>


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1024, 500)
	var menu: Node = (load("res://scenes/app/MainMenu.tscn") as PackedScene).instantiate()
	root.add_child(menu)
	for _i in range(40):
		await process_frame
	for b in menu.find_children("*", "Button", true, false):
		(b as Button).modulate.a = 0.0
	for p in menu.find_children("*", "PanelContainer", true, false):
		var pc := p as PanelContainer
		# Keep only the BATTLE ROYALE ribbon panel inside the logo
		if not pc.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return (l as Label).text == "BATTLE ROYALE"):
			pc.modulate.a = 0.0
	for l in menu.find_children("*", "Label", true, false):
		if (l as Label).text == "LUDO:HEIST":
			var logo := l.get_parent() as Control
			logo.pivot_offset = logo.size * 0.5
			logo.scale = Vector2.ONE * 1.42
			logo.position += Vector2(-36.0, 290.0)
	for _i in range(4):
		await process_frame
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	quit(0)
