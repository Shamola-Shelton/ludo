extends Node

## Keeps the UI readable in both orientations. The game is portrait: phones are locked to it, and
## on a computer it opens in a portrait window as tall as the screen.
##
## Players can still widen the window or press F11. The UI is laid out on a 1080-wide portrait canvas. Stretching that onto a landscape window
## shrinks everything to about half size, so a landscape window gets a 1920x1080 canvas
## instead and screens switch to their landscape layout.

signal layout_changed(landscape: bool)

const PORTRAIT := Vector2i(1080, 1920)
const LANDSCAPE := Vector2i(1920, 1080)

var landscape := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_open_portrait()
	get_window().size_changed.connect(_apply)
	_apply()


## Skipped when a size was asked for (--resolution), in the editor's own game view and on phones.
func _open_portrait() -> void:
	var win := get_window()
	var asked := Vector2i(ProjectSettings.get_setting("display/window/size/window_width_override"), ProjectSettings.get_setting("display/window/size/window_height_override"))
	if not OS.has_feature("pc") or DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() \
			or win.mode != Window.MODE_WINDOWED or win.size != asked:
		return
	var area := DisplayServer.screen_get_usable_rect(win.current_screen)
	var frame := win.get_size_with_decorations() - win.size
	var height := area.size.y - frame.y
	win.size = Vector2i(mini(roundi(height * 9.0 / 16.0), area.size.x - frame.x), height)
	var title_bar := win.position - win.get_position_with_decorations()
	win.position = area.position + (area.size - win.size - frame) / 2 + title_bar


func _apply() -> void:
	var win := get_window()
	var now_landscape := win.size.x > win.size.y
	var base := LANDSCAPE if now_landscape else PORTRAIT
	if win.content_scale_size != base:
		win.content_scale_size = base
	if now_landscape != landscape:
		landscape = now_landscape
		layout_changed.emit(landscape)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_F11 or (key.keycode == KEY_ENTER and key.alt_pressed):
		var win := get_window()
		win.mode = Window.MODE_WINDOWED if win.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
		get_viewport().set_input_as_handled()
