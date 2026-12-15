extends SceneTree

## Draws the launch screen: logo, a thief and the loot on the flat launch colour, so the picture
## has no visible edge on any phone shape.
## Usage: Godot --path client -s res://tools/make_splash.gd -- <out.png>

const SIZE := Vector2i(1080, 1920)

const RAYS := "shader_type canvas_item;
void fragment() {
	vec2 p = UV - vec2(0.5);
	float ray = smoothstep(-0.2, 0.5, sin(atan(p.y, p.x) * 14.0));
	float fade = smoothstep(0.5, 0.05, length(p));
	COLOR = vec4(1.0, 0.76, 0.24, fade * (0.10 + 0.16 * ray));
}"


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	root.mode = Window.MODE_WINDOWED
	await process_frame
	var page := SubViewport.new()
	page.size = SIZE
	page.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(page)
	var bg := ColorRect.new()
	bg.color = ProjectSettings.get_setting("application/boot_splash/bg_color")
	bg.size = SIZE
	page.add_child(bg)
	var rays := ColorRect.new()
	rays.size = Vector2(1080, 1080)
	rays.position = Vector2(0, 560)
	var sm := ShaderMaterial.new()
	sm.shader = Shader.new()
	sm.shader.code = RAYS
	rays.material = sm
	page.add_child(rays)
	page.add_child(_stage())

	var logo: Control = (load("res://scenes/app/MainMenu.gd") as GDScript).new()._build_logo(190)
	logo.position = Vector2(40, 250)
	logo.size = Vector2(1000, 420)
	page.add_child(logo)
	for _i in range(30):
		await process_frame
	page.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	quit(0)


func _stage() -> SubViewportContainer:
	var box := SubViewportContainer.new()
	box.position = Vector2(0, 560)
	var vp := SubViewport.new()
	vp.size = Vector2i(1080, 1100)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_8X
	box.add_child(vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#C3CFF2")
	env.environment.ambient_light_energy = 0.6
	vp.add_child(env)
	var key := DirectionalLight3D.new()
	key.light_color = Color("#FFF0DA")
	key.light_energy = 0.95
	key.shadow_enabled = true
	key.rotation_degrees = Vector3(-46, 24, 0)
	vp.add_child(key)
	var cam := Camera3D.new()
	cam.fov = 24.0
	vp.add_child(cam)
	cam.look_at_from_position(Vector3(0, 2.6, 9.0), Vector3(0, 0.95, 0))
	for c in [["yellow", Vector3(-1.05, 0, -0.55), 0.22], ["green", Vector3(1.05, 0, -0.55), -0.22], ["blue", Vector3(0, 0.78, -0.75), 0.0]]:
		var th: Node3D = (load("res://scripts/board/ThiefModel.gd") as GDScript).create(c[0])
		th.position = c[1]
		th.rotation.y = c[2]
		th.scale = Vector3.ONE * 1.45
		th.mode = 3 if c[0] == "blue" else 0
		vp.add_child(th)
	_prop(vp, "diamond_chest", Vector3(0, 0, 0.75), 2.15, 0.0)
	_prop(vp, "gold_bag", Vector3(-1.05, 0, 0.75), 1.45, 0.3)
	_prop(vp, "gold_bag", Vector3(1.05, 0, 0.75), 1.45, -0.3)
	for c in [[-0.62, 1.5, 0.2], [0.55, 1.55, 1.2], [0.0, 1.65, 2.4], [-1.25, 1.4, 3.3], [1.2, 1.4, 0.7]]:
		_prop(vp, "coin", Vector3(c[0], 0.0, c[1]), 1.15, c[2])
	return box


func _prop(parent: Node, model: String, pos: Vector3, size: float, yaw: float) -> void:
	var n: Node3D = (load("res://scripts/board/ModelLibrary.gd") as GDScript).instantiate_model(model)
	n.position = pos
	n.scale = Vector3.ONE * size
	n.rotation.y = yaw
	parent.add_child(n)
