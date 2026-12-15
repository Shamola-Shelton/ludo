extends SceneTree

## Dev utility: every 3D model up close, lit like the match, for judging its shape.
## Usage: Godot --path client -s res://tools/model_sheet.gd -- <out.png>

const MODELS := ["thief_blue", "thief_green", "thief_yellow", "thief_red", "royal_treasure_chest",
	"diamond_chest", "gold_bag", "gadget_crate", "dynamite_bundle", "blaster",
	"smoke_bomb", "shield_emitter", "coin", "gold_stack", "vault_hatch",
	"hat_party", "hat_top_hat", "hat_horns", "hat_propeller", "hat_king"]
const COLS := 5
const CELL := 420


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var rows := ceili(MODELS.size() / float(COLS))
	var sheet := Image.create(CELL * COLS, CELL * rows, false, Image.FORMAT_RGBA8)
	for i in range(MODELS.size()):
		var vp := SubViewport.new()
		vp.size = Vector2i(CELL, CELL)
		vp.own_world_3d = true
		vp.msaa_3d = Viewport.MSAA_4X
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(vp)
		var model := ModelLibrary.instantiate_model(MODELS[i])
		vp.add_child(model)
		if MODELS[i].begins_with("hat_"):
			vp.add_child(ModelLibrary.instantiate_model("thief_green"))
		var box := AABB()
		var first := true
		for n in vp.find_children("*", "MeshInstance3D", true, false):
			var b := (n as MeshInstance3D).global_transform * (n as MeshInstance3D).get_aabb()
			box = b if first else box.merge(b)
			first = false
		var rig := StageRigLite.add_to(vp)
		rig.fov = 20.0
		var d := box.size.length() * 2.9
		var dir := Vector3(0.45, 1.0, 1.5).normalized()
		rig.look_at_from_position(box.get_center() + dir * d, box.get_center())
		for _k in range(4):
			await process_frame
		var img := vp.get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(0, 0, CELL, CELL), Vector2i(i % COLS, i / COLS) * CELL)
		vp.queue_free()
	sheet.save_png(OS.get_cmdline_user_args()[0])
	quit(0)


class StageRigLite:
	static func add_to(vp: SubViewport) -> Camera3D:
		var key := DirectionalLight3D.new()
		key.light_color = Color("#FFF0DA")
		key.light_energy = 0.78
		key.shadow_enabled = true
		key.rotation_degrees = Vector3(-56.0, -28.0, 0.0)
		vp.add_child(key)
		var env := WorldEnvironment.new()
		env.environment = Environment.new()
		env.environment.background_mode = Environment.BG_COLOR
		env.environment.background_color = Color("#39476F")
		env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.environment.ambient_light_color = Color("#C3CFF2")
		env.environment.ambient_light_energy = 0.5
		vp.add_child(env)
		var cam := Camera3D.new()
		vp.add_child(cam)
		return cam
