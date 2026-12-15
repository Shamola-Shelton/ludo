class_name StageRig
extends Node3D

## Fixed stage for the match: camera, light and background.
##
## The camera is not configured with a hand-tuned size. `frame_board()` is given the board's
## outline and the screen area the HUD leaves free, and solves for the pitch, distance and pan
## that make the board fill that area on any aspect ratio. The whole rig turns with the view
## yaw, so light and shadows look the same whichever side of the board the player sits on.

const FOV_DEG := 16.0
const PITCH_STEEPEST := 67.0
const PITCH_SHALLOWEST := 54.0

var camera: Camera3D
var environment: Environment
var _pivot: Node3D
var _home := Vector3.ZERO        # framed camera position
var _focus_tween: Tween
var _shake_time: float = 0.0
var _shake_total: float = 0.25
var _shake_intensity: float = 0.0


func _ready() -> void:
	_setup_environment()
	_setup_lights()
	_pivot = Node3D.new()
	_pivot.name = "CameraPivot"
	add_child(_pivot)
	camera = Camera3D.new()
	camera.name = "Camera3D"
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.fov = FOV_DEG
	camera.near = 1.0
	camera.far = 400.0
	_pivot.add_child(camera)
	camera.current = true


func _setup_environment() -> void:
	var env_node := WorldEnvironment.new()
	env_node.name = "WorldEnvironment"
	add_child(env_node)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#0B1024")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#B8C8F2")
	env.ambient_light_energy = 0.44
	# Linear keeps the crew colours pure; the light energies below add up to about 1.0 on an
	# upward-facing surface, so pale tiles stay cream instead of clipping to white.
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = true
	env.glow_intensity = 0.72
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 0.95
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.05
	env_node.environment = env
	environment = env


func _setup_lights() -> void:
	var key := DirectionalLight3D.new()
	key.name = "KeyLight"
	key.light_color = Color("#FFF3DC")
	key.light_energy = 0.84
	key.shadow_enabled = true
	key.shadow_blur = 1.8
	key.shadow_opacity = 0.64
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.directional_shadow_max_distance = 160.0
	key.rotation_degrees = Vector3(-54.0, -30.0, 0.0)
	add_child(key)

	var fill := DirectionalLight3D.new()
	fill.name = "FillLight"
	fill.light_color = Color("#7DA8FF")
	fill.light_energy = 0.25
	fill.shadow_enabled = false
	fill.rotation_degrees = Vector3(-28.0, 148.0, 0.0)
	add_child(fill)

	var vault_light := OmniLight3D.new()
	vault_light.name = "VaultCenterLight"
	vault_light.light_color = Color("#FFD478")
	vault_light.light_energy = 1.35
	vault_light.omni_range = 6.5
	vault_light.omni_attenuation = 1.5
	vault_light.position = Vector3(0.0, 2.3, 0.0)
	add_child(vault_light)


## Fits `outline` (world points) inside `target` (viewport pixels), looking along `view_yaw`.
func frame_board(outline: Array[Vector3], target: Rect2, view_yaw: float) -> void:
	rotation.y = view_yaw
	# Steeper shows more board. Tilt back only when the board would be too tall for the space.
	var pitch := PITCH_STEEPEST
	while true:
		_pivot.rotation_degrees = Vector3(-pitch, 0.0, 0.0)
		var box := _solve(outline, target)
		if box.size.x >= target.size.x * 0.985 or pitch <= PITCH_SHALLOWEST:
			break
		pitch -= 2.0
	_home = camera.position
	var max_d := 0.0
	for p in outline:
		max_d = maxf(max_d, camera.global_position.distance_to(p))
	var key := get_node("KeyLight") as DirectionalLight3D
	key.directional_shadow_max_distance = max_d + 6.0


func _solve(outline: Array[Vector3], target: Rect2) -> Rect2:
	var view := get_viewport().get_visible_rect().size
	var focal := view.y * 0.5 / tan(deg_to_rad(FOV_DEG) * 0.5)
	var cam_pos := Vector3(0.0, 0.0, 60.0)
	var box := Rect2()
	for _i in range(14):
		camera.position = cam_pos
		box = _project_bounds(outline, view, focal)
		var ratio := maxf(box.size.x / target.size.x, box.size.y / target.size.y)
		var off := box.get_center() - target.get_center()
		cam_pos.x += off.x * cam_pos.z / focal
		cam_pos.y -= off.y * cam_pos.z / focal
		cam_pos.z *= ratio
	return box


func _project_bounds(points: Array[Vector3], view: Vector2, focal: float) -> Rect2:
	var inv := camera.global_transform.affine_inverse()
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in points:
		var q := inv * p
		var s := view * 0.5 + Vector2(q.x, -q.y) * focal / maxf(0.01, -q.z)
		lo = lo.min(s)
		hi = hi.max(s)
	return Rect2(lo, hi - lo)


## On-screen size of one board unit at the board's centre.
func pixels_per_unit() -> float:
	return camera.unproject_position(Vector3.ZERO).distance_to(
		camera.unproject_position(camera.global_transform.basis.x.normalized()))


func _process(delta: float) -> void:
	if camera == null:
		return
	if _shake_time > 0.0:
		_shake_time = maxf(0.0, _shake_time - delta)
		var amt := _shake_intensity * (_shake_time / _shake_total)
		camera.h_offset = randf_range(-amt, amt)
		camera.v_offset = randf_range(-amt, amt)
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0


## Pushes the camera in on a point of the board. zoom 0.6 = 60% of the normal distance.
func focus(world: Vector3, zoom: float = 0.62, duration: float = 0.3) -> void:
	if SettingsStore.reduced_motion:
		return
	var local := _pivot.to_local(world)
	var goal := Vector3(local.x, local.y, local.z + (_home.z - local.z) * zoom)
	goal = Vector3(lerpf(_home.x, goal.x, 0.8), lerpf(_home.y, goal.y, 0.8), goal.z)
	_move_camera(goal, duration)


func unfocus(duration: float = 0.35) -> void:
	if not camera.position.is_equal_approx(_home):
		_move_camera(_home, duration)


func _move_camera(goal: Vector3, duration: float) -> void:
	if _focus_tween != null:
		_focus_tween.kill()
	_focus_tween = create_tween()
	_focus_tween.tween_property(camera, "position", goal, duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func shake(intensity: float = 0.24, duration: float = 0.24) -> void:
	if SettingsStore.reduced_motion:
		return
	_shake_intensity = intensity
	_shake_total = maxf(0.01, duration)
	_shake_time = duration
