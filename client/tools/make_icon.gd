extends SceneTree

## Draws the app icon: the real board set up for a match, with a big die, on a burst of gold.
## Writes the square icon and the separate layers Android crops into circles and squircles.
## Usage: Godot --path client -s res://tools/make_icon.gd -- <out_dir>

const N := 1024
const SQUEEZE := 0.72
const TILT := 0.24

const BURST := "shader_type canvas_item;
void fragment() {
	vec2 p = UV - vec2(0.5, 0.52);
	float ray = smoothstep(-0.12, 0.12, sin(atan(p.y, p.x) * 12.0 + 0.3));
	float d = length(p) * 1.5;
	vec3 base = mix(vec3(1.0, 0.88, 0.36), vec3(0.98, 0.56, 0.08), smoothstep(0.1, 1.0, d));
	vec3 lit = mix(vec3(1.0, 0.95, 0.60), vec3(1.0, 0.68, 0.14), smoothstep(0.1, 1.0, d));
	COLOR = vec4(mix(base, lit, ray), 1.0);
}"


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	root.mode = Window.MODE_WINDOWED
	await process_frame
	var out := OS.get_cmdline_user_args()[0]
	var burst := await _shoot(_burst(), false)
	var art := await _shoot(_table(1.0), true)
	var full := burst.duplicate() as Image
	_shadow(full, art)
	full.blend_rect(art, Rect2i(0, 0, N, N), Vector2i.ZERO)
	full.resize(512, 512, Image.INTERPOLATE_LANCZOS)
	full.save_png(out.path_join("app_icon.png"))
	# Android shows only the middle two thirds for sure, so the same art is drawn smaller
	var small := await _shoot(_table(1.62), true)
	var layer := Image.create(N, N, false, Image.FORMAT_RGBA8)
	_shadow(layer, small)
	layer.blend_rect(small, Rect2i(0, 0, N, N), Vector2i.ZERO)
	var mono := Image.create(N, N, false, Image.FORMAT_RGBA8)
	for y in range(N):
		for x in range(N):
			var c := small.get_pixel(x, y)
			mono.set_pixel(x, y, Color(1, 1, 1, c.a * clampf(0.22 + minf(c.r, minf(c.g, c.b)) * 1.1, 0.0, 1.0)))
	for pair in [["icon_android_fg.png", layer], ["icon_android_bg.png", burst], ["icon_android_mono.png", mono]]:
		var img: Image = pair[1]
		img.resize(432, 432, Image.INTERPOLATE_LANCZOS)
		img.save_png(out.path_join(pair[0]))
	quit(0)


## A soft dark halo lifts the board off the gold.
func _shadow(onto: Image, art: Image) -> void:
	var s := Image.create(N, N, false, Image.FORMAT_RGBA8)
	for y in range(N):
		for x in range(N):
			s.set_pixel(x, y, Color(0.36, 0.12, 0.0, art.get_pixel(x, y).a * 0.55))
	s.resize(48, 48, Image.INTERPOLATE_BILINEAR)
	s.resize(N, N, Image.INTERPOLATE_CUBIC)
	onto.blend_rect(s, Rect2i(0, 0, N, N), Vector2i(0, 16))


func _shoot(content: Node, clear: bool) -> Image:
	var vp := SubViewport.new()
	vp.size = Vector2i(N, N)
	vp.transparent_bg = clear
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_8X
	vp.mesh_lod_threshold = 0.0
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.add_child(content)
	root.add_child(vp)
	for _i in range(12):
		await process_frame
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	vp.queue_free()
	return img


func _burst() -> Control:
	var r := ColorRect.new()
	r.size = Vector2(N, N)
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = BURST
	r.material = m
	return r


## The board seen from above at an angle, squeezed a little so it fills a square, with the
## loot, the crown and the thieves in place and a big die at the corner. `room` > 1 draws the same picture smaller.
func _table(room: float) -> Node3D:
	var world := Node3D.new()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#D5DCF5")
	env.environment.ambient_light_energy = 0.55
	world.add_child(env)
	var key := DirectionalLight3D.new()
	key.light_color = Color("#FFF3E0")
	key.light_energy = 0.85
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 80.0
	key.rotation_degrees = Vector3(-58, 32, 0)
	world.add_child(key)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 13.2 * room
	cam.rotation_degrees = Vector3(-56, 0, 0)
	cam.position = cam.basis.z * 30.0 + Vector3(0, 0, 0.55)
	world.add_child(cam)
	var engine: RefCounted = load("res://scripts/rules/RulesEngine.gd").create_default(4)
	var humans: Array[int] = [0]
	var state: RefCounted = engine.create_match(4, humans)
	state.board_treasures[engine.graph.center_space_id] = ["royal_treasure"]
	state.grand_heist_state = "active"
	var builder := load("res://scripts/board/Board3DBuilder.gd") as GDScript
	builder.view_yaw = -TILT
	var board: Node3D = builder.new()
	world.add_child(board)
	board.build_board(engine.graph, state.active_seats)
	board.get_node("VaultFloor").free()
	board.get_node("FloorDressing").free()
	board.scale = Vector3(1.0, 1.0, SQUEEZE)
	board.rotation.y = TILT
	board.sync_board_items(state)
	for item in board.get_node("PickupsContainer").get_children():
		var middle: bool = Vector2(item.position.x, item.position.z).length() < 1.0
		_unsqueeze(item, 1.6 if middle else 1.25)
		if middle and item.get_child_count() > 1:
			item.get_child(1).visible = false   # the light rays would wash out the crew colours
		for kind in ["Label3D", "Sprite3D"]:   # numbers and gadget pictures are too small to read here
			for note in item.find_children("*", kind, true, false):
				note.visible = false
	var token_script := load("res://scripts/board/ThiefToken3D.gd") as GDScript
	for seat in state.active_seats:
		for i in range(4):
			var thief: Node3D = token_script.new()
			thief.setup(int(state.players[seat]["tokens"][i]["id"]), seat, Color(String(engine.graph.get_seat(seat)["color_hex"])))
			board.add_child(thief)
			thief.position = board.get_token_surface_pos(-1, seat, i)
			_unsqueeze(thief, 1.1)
	var die: Node3D = (load("res://scripts/board/Dice3D.gd") as GDScript).new()
	var turn := Node3D.new()
	turn.position = Vector3(3.35, 2.2, 5.0)
	turn.rotation.y = 0.62
	turn.scale = Vector3.ONE * 2.75
	world.add_child(turn)
	turn.add_child(die)
	die.show_value(5)
	return world


## Pieces keep their shape on the squeezed board, and are a little bigger than in a match.
func _unsqueeze(piece: Node3D, bigger: float) -> void:
	piece.scale = Vector3(bigger, bigger, bigger / SQUEEZE)
