class_name MenuHero3D
extends Node3D

## Main-menu hero diorama (art reference #1): an open bank vault glowing behind the four
## thief crews, surrounded by loot. Built from the Blender .glb assets; idles with small hops.

var _thieves: Array[Node3D] = []
var _t: float = 0.0


func _ready() -> void:
	_build_environment()
	_build_set()
	_build_cast()


func _build_environment() -> void:
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = UIStyle.BG_DARK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#AFC0E6")
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = true
	env.glow_intensity = 0.8
	env.glow_hdr_threshold = 1.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.1
	env_node.environment = env
	add_child(env_node)

	var key := DirectionalLight3D.new()
	key.light_color = Color("#FFEBD0")
	key.light_energy = 1.0
	key.shadow_enabled = true
	key.rotation_degrees = Vector3(-42, 28, 0)
	add_child(key)

	var vault_glow := OmniLight3D.new()
	vault_glow.light_color = Color("#FFD98A")
	vault_glow.light_energy = 3.2
	vault_glow.omni_range = 8.0
	vault_glow.position = Vector3(0.0, 2.4, 0.9)
	add_child(vault_glow)

	var cam := Camera3D.new()
	cam.fov = 40.0
	add_child(cam)
	cam.look_at_from_position(Vector3(0.0, 3.0, 13.5), Vector3(0.0, 2.0, 0.0), Vector3.UP)
	cam.current = true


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
	_plane(Vector2(26, 12), Vector3(0, 4.0, -0.5), Vector3.ZERO, Color("#273250"))
	_plane(Vector2(26, 14), Vector3(0, 0, 3.0), Vector3(-PI * 0.5, 0, 0), Color("#3A3140"))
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
	var vault := ModelLibrary.instantiate_model("vault_door")
	if vault != null:
		add_child(vault)
	# Side crates
	for x in [-4.6, 4.7]:
		var crate := ModelLibrary.instantiate_model("gadget_crate")
		if crate != null:
			crate.scale = Vector3.ONE * 2.6
			crate.position = Vector3(x, 0, 0.9)
			crate.rotation.y = 0.3 * signf(x)
			add_child(crate)


func _prop(model: String, pos: Vector3, s: float, yaw: float = 0.0) -> Node3D:
	var n := ModelLibrary.instantiate_model(model)
	if n != null:
		n.position = pos
		n.scale = Vector3.ONE * s
		n.rotation.y = yaw
		add_child(n)
	return n


func _build_cast() -> void:
	var cast := [
		["thief_red", Vector3(-2.35, 0, 2.2), 0.35],
		["thief_yellow", Vector3(-0.95, 0, 2.9), 0.15],
		["thief_blue", Vector3(0.55, 0.55, 1.6), -0.1],
		["thief_green", Vector3(2.35, 0, 2.3), -0.35],
	]
	for c in cast:
		var th := _prop(String(c[0]), c[1], 1.75, float(c[2]))
		if th != null:
			_thieves.append(th)
	_prop("gadget_crate", Vector3(0.55, 0, 1.6), 1.35, 0.2)
	_prop("royal_treasure_chest", Vector3(0.9, 0, 3.6), 1.6, -0.25)
	_prop("gold_bag", Vector3(-3.3, 0, 3.1), 1.7, 0.4)
	_prop("gold_bag", Vector3(-0.15, 0, 4.0), 1.2, -0.3)
	_prop("diamond_chest", Vector3(-3.4, 0, 1.4), 1.5, 0.5)
	_prop("diamond_chest", Vector3(3.4, 0, 3.2), 1.5, -0.5)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for i in range(14):
		var coin := _prop("coin", Vector3(rng.randf_range(-3.8, 3.8), 0.02, rng.randf_range(2.6, 4.6)), 1.1, rng.randf() * TAU)
		if coin != null:
			coin.rotation.x = rng.randf_range(-0.2, 0.2)


func _process(delta: float) -> void:
	_t += delta
	for i in range(_thieves.size()):
		var th := _thieves[i]
		var phase := _t * 2.4 + float(i) * 1.3
		var base_y := 0.55 if i == 2 else 0.0
		th.position.y = base_y + maxf(0.0, sin(phase)) * 0.12
