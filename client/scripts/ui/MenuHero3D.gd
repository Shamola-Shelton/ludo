class_name MenuHero3D
extends Node3D

## Main-menu hero diorama (art reference #1): an open bank vault glowing behind the four
## thief crews, surrounded by loot. Built from the Blender .glb assets; idles with small hops.

## Moves the cast sideways on screen (world units) so a landscape menu column does not cover it.
var view_shift: float = 0.0

var _thieves: Array[Node3D] = []
var _t: float = 0.0
var _cam: Camera3D
var _env: Environment
var _key: DirectionalLight3D

## Steps down until the scene runs smoothly: glow, sharpness, shadows, and at last the movement.
const SCALES := [1.0, 0.85, 0.7, 0.7]
var quality := 0
var _times: Array[float] = []
var _last := 0
var _slow := 0
var watching := false     # AppRouter sets it once the phone has finished preparing the match


func _ready() -> void:
	_build_environment()
	_build_set()
	_build_cast()
	use_quality(mini(SettingsStore.home_quality, 2) if SettingsStore.graphics != "high" else 0)


func use_quality(step: int) -> void:
	quality = clampi(step, 0, SCALES.size() - 1)
	_env.glow_enabled = quality < 1
	_key.shadow_enabled = quality < 2
	var vp := get_viewport() as SubViewport
	if vp != null:
		vp.scaling_3d_scale = SCALES[quality]
		if quality == 3:
			vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _watch_speed() -> void:
	var now := Time.get_ticks_usec()
	_times.append((now - _last) / 1000.0)
	_last = now
	if _times.size() < 60:
		return
	_times.sort()
	var median := _times[30]   # single hitches don't count
	_times.clear()
	# The first seconds after the start are busy with ads and loading, so one slow stretch proves
	# nothing. A standing picture is the last resort, and the next start tries again.
	_slow = _slow + 1 if median > (60.0 if quality == 2 else 24.0) else 0
	if _slow >= (5 if quality == 2 else 2):
		_slow = 0
		use_quality(quality + 1)
		SettingsStore.home_quality = mini(quality, 2)
		SettingsStore.save_settings()


func _build_environment() -> void:
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	_env = env
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#141C3C")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#AFC0E6")
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = true
	env.glow_intensity = 0.8
	env.glow_hdr_threshold = 1.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.1
	env_node.environment = env
	add_child(env_node)

	var key := DirectionalLight3D.new()
	_key = key
	key.light_color = Color("#FFEBD0")
	key.light_energy = 1.0
	key.shadow_enabled = true
	key.rotation_degrees = Vector3(-42, 28, 0)
	add_child(key)

	var vault_glow := OmniLight3D.new()
	vault_glow.light_color = Color("#FFD98A")
	vault_glow.light_energy = 2.4
	vault_glow.omni_range = 8.0
	vault_glow.position = Vector3(0.0, 2.4, 0.9)
	add_child(vault_glow)

	_cam = Camera3D.new()
	_cam.fov = 40.0
	add_child(_cam)
	_cam.h_offset = view_shift
	_cam.current = true
	get_viewport().size_changed.connect(_frame_cast)
	_frame_cast()


## Steps back on narrow screens until the whole crew and both chests fit.
func _frame_cast() -> void:
	var s := get_viewport().get_visible_rect().size
	var wide_enough := 3.05 / (tan(deg_to_rad(20.0)) * maxf(0.2, s.x / maxf(1.0, s.y)))
	var away := clampf(wide_enough + 2.2, 13.5, 24.0)
	var up := (away - 13.5) * 0.06   # the logo needs the room above
	_cam.look_at_from_position(Vector3(0.0, 3.0 + up, away), Vector3(0.0, 2.0 + up, 0.0), Vector3.UP)


func _plane(size: Vector2, pos: Vector3, rot: Vector3, col: Color, unshaded: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = size
	mi.mesh = qm
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.95
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	add_child(mi)
	return mi


func _build_set() -> void:
	# Back wall + floor
	_plane(Vector2(26, 12), Vector3(0, 4.0, -0.5), Vector3.ZERO, Color("#2C3476"))
	_plane(Vector2(26, 14), Vector3(0, 0, 3.0), Vector3(-PI * 0.5, 0, 0), Color("#3D3170"))
	# Glowing vault interior behind the frame
	var glow := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 2.0
	disc.bottom_radius = 2.0
	disc.height = 0.05
	glow.mesh = disc
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.albedo_color = Color("#FFE7A6")
	glow.material_override = gm
	glow.rotation = Vector3(PI * 0.5, 0, 0)
	glow.position = Vector3(0, 2.3, -0.42)
	add_child(glow)
	# Brighter in the middle, deep gold towards the frame
	var shade := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(4.0, 4.0)
	shade.mesh = quad
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.55, 0.97, 1.0])
	grad.colors = PackedColorArray([Color(1.0, 0.97, 0.82, 1.0), Color(1.0, 0.82, 0.4, 1.0), Color(0.93, 0.5, 0.1, 1.0), Color(0.93, 0.5, 0.1, 0.0)])
	var disc_tex := GradientTexture2D.new()
	disc_tex.gradient = grad
	disc_tex.fill = GradientTexture2D.FILL_RADIAL
	disc_tex.fill_from = Vector2(0.5, 0.5)
	disc_tex.fill_to = Vector2(1.0, 0.5)
	disc_tex.width = 256
	disc_tex.height = 256
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_texture = disc_tex
	shade.material_override = sm
	shade.position = Vector3(0, 2.3, -0.37)
	add_child(shade)
	# Light fanning out over the wall
	var rays := VFX3D.make_ray_disc(Color("#FFB84A"), 9.0, 0.42)
	rays.rotation = Vector3(PI * 0.5, 0, 0)
	rays.position = Vector3(0, 2.3, -0.45)
	add_child(rays)
	if not SettingsStore.reduced_motion:
		add_child(_gold_dust())
	var scenery := MeshInstance3D.new()
	scenery.mesh = MeshMerger.baked("hero_set", make_scenery)
	add_child(scenery)


## Everything that never moves, as one mesh: about 170 draw calls less.
static func make_scenery() -> Mesh:
	var pile := Node3D.new()
	_prop(pile, "vault_door", Vector3.ZERO, 1.0)
	for x in [-4.6, 4.7]:
		_prop(pile, "gadget_crate", Vector3(x, 0, 0.9), 2.6, 0.3 * signf(x))
	_prop(pile, "gadget_crate", Vector3(0.0, 0, 1.1), 2.35, 0.0)
	# The two big prizes share the front row
	_prop(pile, "diamond_chest", Vector3(0.0, 0, 3.7), 2.5, 0.0)
	_prop(pile, "royal_treasure_chest", Vector3(2.1, 0, 2.7), 1.7, -0.3)
	_prop(pile, "gold_bag", Vector3(-1.35, 0, 3.75), 1.6, 0.35)
	_prop(pile, "gold_bag", Vector3(1.3, 0, 4.0), 1.35, -0.35)
	_prop(pile, "gold_stack", Vector3(-3.5, 0, 1.0), 0.8, 0.4)
	_prop(pile, "gold_stack", Vector3(3.5, 0, 1.0), 0.8, -0.4)
	for c in [[-2.9, 4.4, 0.4], [-1.75, 4.55, 1.2], [-0.35, 4.75, 2.2], [0.1, 4.3, 0.1], [0.55, 4.8, 3.0], [1.75, 4.5, 4.0], [2.75, 4.4, 5.1], [-3.3, 3.2, 0.8], [3.3, 3.1, 2.6]]:
		_prop(pile, "coin", Vector3(c[0], 0.02, c[1]), 1.1, c[2])
	var mesh := MeshMerger.merge_by_material(pile)
	pile.free()
	return mesh


## Specks of gold drifting up through the light.
func _gold_dust() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 34
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(4.2, 2.6, 1.6)
	p.position = Vector3(0, 2.4, 3.4)
	p.direction = Vector3.UP
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = 0.1
	p.initial_velocity_max = 0.32
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.4
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.3, 0.7, 1.0])
	fade.colors = PackedColorArray([Color(1, 0.85, 0.45, 0.0), Color(1, 0.85, 0.45, 0.9), Color(1, 0.8, 0.35, 0.7), Color(1, 0.8, 0.35, 0.0)])
	p.color_ramp = fade
	var speck := SphereMesh.new()
	speck.radius = 0.022
	speck.height = 0.044
	speck.radial_segments = 6
	speck.rings = 3
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	speck.material = m
	p.mesh = speck
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


static func _prop(pile: Node3D, model: String, pos: Vector3, s: float, yaw: float = 0.0) -> void:
	var n := ModelLibrary.instantiate_model(model)
	n.position = pos
	n.scale = Vector3.ONE * s
	n.rotation.y = yaw
	pile.add_child(n)


func _build_cast() -> void:
	var cast := [
		["red", Vector3(-2.3, 0, 2.0), 0.28, ThiefModel.Mode.IDLE],
		["yellow", Vector3(-1.22, 0, 1.6), 0.15, ThiefModel.Mode.CHEER],
		["blue", Vector3(0.0, 0.95, 1.1), 0.0, ThiefModel.Mode.IDLE],
		["green", Vector3(1.3, 0, 1.6), -0.2, ThiefModel.Mode.IDLE],
	]
	for c in cast:
		var th := ThiefModel.create(String(c[0]), ProfileStore.equipped_id("outfit") if c[0] == "blue" else "")
		th.position = c[1]
		th.rotation.y = float(c[2])
		th.scale = Vector3.ONE * 1.85
		th.mode = c[3]
		add_child(th)
		_thieves.append(th)


## The graphics driver of a phone needs seconds to prepare a match's materials. They are made
## here, out of sight behind the camera and a piece at a time, so it is done before PLAY.
## Returns every material, for AppRouter to hold on to: unused ones would be thrown away again.
func prepare_match() -> Array[Material]:
	var kept: Array[Material] = []
	var away := Node3D.new()
	away.position = Vector3(0, 0, 500)
	add_child(away)
	var engine := RulesEngine.create_default(1)
	var board := Board3DBuilder.new()
	board.theme = Cosmetics.find("theme", ProfileStore.equipped_id("theme"))
	board.graph = engine.graph
	board._active_seats = [0, 1, 2, 3] as Array[int]
	away.add_child(board)
	var jobs: Array[Callable] = []
	for step in Board3DBuilder.BUILD_STEPS:
		jobs.append(Callable(board, step))
	jobs.append(func() -> void:
		var token := ThiefToken3D.new()
		token.setup(0, 0, Color.WHITE, "king")
		token.sync_status(["royal_treasure"], true, true)
		away.add_child(token))
	for prop in Board3DBuilder.PROPS:
		jobs.append(func() -> void: away.add_child(ModelLibrary.instantiate_merged(prop)))
	jobs.append(func() -> void: away.add_child(Dice3D.new()))
	for job in jobs:
		job.call()
		for _i in range(2):
			await get_tree().process_frame
			if not is_inside_tree():
				return kept
	for node in away.find_children("*", "GeometryInstance3D", true, false):
		var g := node as GeometryInstance3D
		if g.material_override != null:
			kept.append(g.material_override)
		if g is MeshInstance3D and (g as MeshInstance3D).mesh != null:
			for s in range((g as MeshInstance3D).mesh.get_surface_count()):
				var m := (g as MeshInstance3D).get_active_material(s)
				if m != null and not kept.has(m):
					kept.append(m)
	away.queue_free()
	return kept


func _process(delta: float) -> void:
	_t += delta
	if watching and quality < SCALES.size() - 1 and SettingsStore.graphics != "high":
		_watch_speed()
	for i in range(_thieves.size()):
		var base_y := 0.95 if i == 2 else 0.0
		_thieves[i].position.y = base_y + maxf(0.0, sin(_t * 2.4 + float(i) * 1.3)) * 0.1
