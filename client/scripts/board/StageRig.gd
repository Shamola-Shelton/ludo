@tool
class_name StageRig
extends Node3D

## Fixed 2.5D isometric stage (no free camera, per plan section 5):
## - 45 degree yaw diamond view, steep pitch, orthographic Camera3D
## - Board fills the portrait width like the art reference (plateau tips may crop)
## - Linear tonemapping keeps the cartoon palette saturated; warm key + cool fill + soft shadows

@export var camera_ortho_width: float = 19.6
@export var camera_pitch_deg: float = -54.0
@export var camera_yaw_deg: float = 45.0
@export var camera_distance: float = 40.0
## Screen-space nudge (world units) so the board sits between the top cards and the action tray.
@export var portrait_v_offset: float = -0.2

var camera: Camera3D
var _pivot: Node3D
var _shake_time: float = 0.0
var _shake_intensity: float = 0.0
var _base_v_offset: float = 0.0


func _ready() -> void:
	_setup_environment()
	_setup_lights()
	_setup_camera()
	if not Engine.is_editor_hint():
		get_viewport().size_changed.connect(_update_ortho_framing)


func _setup_environment() -> void:
	var env_node: WorldEnvironment = get_node_or_null("WorldEnvironment")
	if not env_node:
		env_node = WorldEnvironment.new()
		env_node.name = "WorldEnvironment"
		add_child(env_node)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#1B2236")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#B9C6E4")
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.2
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.04
	env.fog_enabled = false
	env_node.environment = env


func _setup_lights() -> void:
	var key: DirectionalLight3D = get_node_or_null("KeyLight")
	if not key:
		key = DirectionalLight3D.new()
		key.name = "KeyLight"
		add_child(key)
	key.light_color = Color("#FFF1DC")
	key.light_energy = 1.15
	key.shadow_enabled = true
	key.shadow_blur = 2.0
	key.shadow_opacity = 0.55
	key.directional_shadow_max_distance = 70.0
	key.rotation_degrees = Vector3(-58.0, 20.0, 0.0)

	var fill: DirectionalLight3D = get_node_or_null("FillLight")
	if not fill:
		fill = DirectionalLight3D.new()
		fill.name = "FillLight"
		add_child(fill)
	fill.light_color = Color("#9DBBFF")
	fill.light_energy = 0.38
	fill.shadow_enabled = false
	fill.rotation_degrees = Vector3(-35.0, -150.0, 0.0)


func _setup_camera() -> void:
	_pivot = get_node_or_null("CameraPivot")
	if not _pivot:
		_pivot = Node3D.new()
		_pivot.name = "CameraPivot"
		add_child(_pivot)
	_pivot.position = Vector3.ZERO
	_pivot.rotation_degrees = Vector3(camera_pitch_deg, camera_yaw_deg, 0.0)

	camera = _pivot.get_node_or_null("Camera3D")
	if not camera:
		camera = Camera3D.new()
		camera.name = "Camera3D"
		_pivot.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position = Vector3(0.0, 0.0, camera_distance)
	camera.near = 1.0
	camera.far = 120.0
	camera.current = true
	_update_ortho_framing()


func _update_ortho_framing() -> void:
	if camera == null or Engine.is_editor_hint():
		return
	var vp := get_viewport().get_visible_rect().size
	var aspect := vp.x / maxf(1.0, vp.y)
	var ref_aspect := 1080.0 / 1920.0
	if aspect <= ref_aspect:
		# 9:16 and taller phones: lock the width so the diamond spans the screen.
		camera.keep_aspect = Camera3D.KEEP_WIDTH
		camera.size = camera_ortho_width
		_base_v_offset = portrait_v_offset
	elif aspect < 1.0:
		# Wider portrait screens (tablets, 3:4, foldables): the HUD keeps its 1920-unit height
		# (stretch aspect "expand"), so lock the height and the board keeps the same vertical
		# share of the screen between the crew cards and the bottom tray.
		camera.keep_aspect = Camera3D.KEEP_HEIGHT
		camera.size = camera_ortho_width / ref_aspect
		_base_v_offset = portrait_v_offset
	else:
		camera.keep_aspect = Camera3D.KEEP_HEIGHT
		camera.size = 22.0
		_base_v_offset = 0.0
	camera.v_offset = _base_v_offset


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or camera == null:
		return
	if _shake_time > 0.0:
		_shake_time = maxf(0.0, _shake_time - delta)
		var amt := _shake_intensity * (_shake_time / 0.25)
		camera.h_offset = randf_range(-amt, amt)
		camera.v_offset = _base_v_offset + randf_range(-amt, amt)
	else:
		camera.h_offset = 0.0
		camera.v_offset = _base_v_offset


func shake(intensity: float = 0.24, duration: float = 0.24) -> void:
	_shake_intensity = intensity
	_shake_time = duration
