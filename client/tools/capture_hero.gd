extends SceneTree

## Still picture of the home scene, shown while a phone prepares the live one (MainMenu._build_hero).
## Run again after changing MenuHero3D.
## Usage: Godot --path client -s res://tools/capture_hero.gd


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(1080, 1776)   # the scene area of a tall phone
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	vp.add_child((load("res://scripts/ui/MenuHero3D.gd") as GDScript).new())
	for _i in range(30):
		await process_frame
	vp.get_texture().get_image().save_webp("res://assets/ui/hero_still.webp", true, 0.85)
	quit(0)
