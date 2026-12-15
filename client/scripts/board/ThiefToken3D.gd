class_name ThiefToken3D
extends Node3D

## Stylised 3D cartoon thief token powered by Blender-sculpted .glb character meshes,
## with smooth facing rotation, glowing selection ring, 3D Shield hex-dome,
## 3D Smoke Bomb shroud, and a floating Carried-Loot bubble (loot icon + coin value).

const MODEL_SCALE := 1.3
## The camera looks down steeply, so thieves lean back a little to keep their faces visible.
const LEAN_BACK := deg_to_rad(-27.0)
const FACE_HEIGHT := 0.85 # in the model's own units

const SEAT_KEYS := ["blue", "green", "yellow", "red"]

var token_id: int = -1
var seat: int = 0
var crew_color: Color = Color.WHITE
var outfit: String = ""
var _model: ThiefModel
var _carrying := false
var _symbol: Sprite3D

var _visual_root: Node3D
var _select_ring: MeshInstance3D
var _shield_dome: MeshInstance3D
var _smoke_cloud: Node3D
var _loot_bubble: Node3D
var _loot_icon: Sprite3D
var _loot_label: Label3D
var _crown_glow: MeshInstance3D  # gold rays: everyone can see who carries the crown
var _selectable: bool = false
var _selected: bool = false
var _pulse_time: float = 0.0
var _tour_dots: Array[MeshInstance3D] = []
static var _dot_mats := {}


func setup(p_token_id: int, p_seat: int, p_color: Color, p_outfit: String = "") -> void:
	outfit = p_outfit
	token_id = p_token_id
	seat = p_seat
	crew_color = p_color
	_build_mesh()


static var _shared: Dictionary = {}   # shapes and materials that are the same on all 16 thieves


static func _build_shared() -> void:
	var dome := SphereMesh.new()
	dome.radius = 0.72
	dome.height = 1.5
	dome.radial_segments = 24
	dome.rings = 12
	_shared["dome"] = dome
	var shield := StandardMaterial3D.new()
	shield.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shield.albedo_color = Color(0.45, 0.92, 1.0, 0.24)
	shield.emission_enabled = true
	shield.emission = Color(0.18, 0.82, 1.0)
	shield.emission_energy_multiplier = 0.35
	shield.rim_enabled = true
	shield.rim = 1.0
	_shared["shield"] = shield
	var puff := SphereMesh.new()
	puff.radius = 0.25
	puff.height = 0.45
	puff.radial_segments = 20
	puff.rings = 10
	_shared["puff"] = puff
	var smoke := StandardMaterial3D.new()
	smoke.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke.albedo_color = Color(0.74, 0.62, 0.94, 0.64)
	smoke.roughness = 0.9
	_shared["smoke"] = smoke
	var ring := TorusMesh.new()
	ring.inner_radius = 0.43
	ring.outer_radius = 0.56
	ring.rings = 40
	ring.ring_segments = 12
	_shared["ring"] = ring
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color(1.0, 0.90, 0.28)
	gold.emission_enabled = true
	gold.emission = Color(1.0, 0.85, 0.22)
	gold.emission_energy_multiplier = 2.2
	_shared["gold"] = gold


func _build_mesh() -> void:
	if _shared.is_empty():
		_build_shared()
	_visual_root = Node3D.new()
	_visual_root.rotation.y = Board3DBuilder.view_yaw
	add_child(_visual_root)

	var crew_key := String(SEAT_KEYS[seat % SEAT_KEYS.size()])
	_model = ThiefModel.create(crew_key, outfit)
	_model.scale = Vector3.ONE * MODEL_SCALE
	_model.rotation.x = LEAN_BACK
	_visual_root.add_child(_model)

	# Translucent cyan 3D Shield Dome
	_shield_dome = MeshInstance3D.new()
	_shield_dome.mesh = _shared["dome"]
	_shield_dome.material_override = _shared["shield"]
	_shield_dome.position = Vector3(0.0, 0.62, 0.0)
	_shield_dome.visible = false
	_visual_root.add_child(_shield_dome)

	# Stylised 3D Smoke Bomb Cloud Shroud
	_smoke_cloud = Node3D.new()
	for ang in [0.0, 1.25, 2.5, 3.75, 5.0]:
		var puff := MeshInstance3D.new()
		puff.mesh = _shared["puff"]
		puff.material_override = _shared["smoke"]
		puff.position = Vector3(cos(ang) * 0.34, 0.28 + sin(ang * 2.0) * 0.06, sin(ang) * 0.34)
		_smoke_cloud.add_child(puff)
	_smoke_cloud.visible = false
	_visual_root.add_child(_smoke_cloud)

	# Floating Carried-Loot bubble (kept on the token root so it never spins)
	_loot_bubble = Node3D.new()
	_loot_bubble.visible = false
	add_child(_loot_bubble)
	_loot_icon = Sprite3D.new()
	_loot_icon.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_loot_icon.pixel_size = 0.002
	_loot_icon.position = Vector3(0.0, 0.0, 0.0)
	_loot_icon.offset = Vector2(-95.0, 0.0)
	_loot_icon.no_depth_test = true
	_loot_icon.render_priority = 20
	_loot_bubble.add_child(_loot_icon)
	_loot_label = Label3D.new()
	_loot_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_loot_label.pixel_size = 0.009
	_loot_label.font = UIStyle.get_display_font()
	_loot_label.font_size = 48
	_loot_label.outline_size = 12
	_loot_label.outline_modulate = Color("#3A2205")
	_loot_label.modulate = Color("#FFE27A")
	_loot_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_loot_label.offset = Vector2(4.0, 0.0)
	_loot_label.no_depth_test = true
	_loot_label.render_priority = 21
	_loot_label.outline_render_priority = 20
	_loot_bubble.add_child(_loot_label)

	# Emissive selection ring
	_select_ring = MeshInstance3D.new()
	_select_ring.mesh = _shared["ring"]
	_select_ring.material_override = _shared["gold"]
	_select_ring.position = Vector3(0.0, 0.04, 0.0)
	_select_ring.scale = Vector3(1.0, 0.4, 1.0)
	_select_ring.visible = false
	add_child(_select_ring)

	# Crown carrier marker (rules: the crown carrier is visibly marked to all players)
	_crown_glow = VFX3D.make_ray_disc(Color("#FFC93C"), 1.7, 1.3)
	_crown_glow.position = Vector3(0.0, 0.1, 0.0)
	_crown_glow.visible = false
	add_child(_crown_glow)

	# Crew shape for colour-blind players (Settings > Crew symbols)
	_symbol = Sprite3D.new()
	_symbol.texture = Icons.get_icon("sym_" + crew_key)
	_symbol.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_symbol.pixel_size = 0.0036
	_symbol.no_depth_test = true
	_symbol.render_priority = 12
	_symbol.visible = SettingsStore.crew_symbols
	add_child(_symbol)
	face_view()


func sync_status(carried_loot: Array, is_shielded: bool, is_smoked: bool) -> void:
	if _shield_dome != null:
		_shield_dome.visible = is_shielded
	if _smoke_cloud != null:
		_smoke_cloud.visible = is_smoked
	_carrying = not carried_loot.is_empty()
	_rest_pose()
	if _loot_bubble != null:
		if carried_loot.is_empty():
			_loot_bubble.visible = false
		else:
			var total := 0
			var best := "gold_bag"
			for item in carried_loot:
				var k := String(item)
				total += Board3DBuilder._treasure_value(k)
				if k == "royal_treasure" or (k == "diamond_chest" and best == "gold_bag"):
					best = k
			_loot_icon.texture = Icons.get_icon(best)
			_loot_label.text = "%d" % total
			_loot_bubble.visible = true
	if _crown_glow != null:
		var has_crown := carried_loot.has("royal_treasure")
		_crown_glow.visible = has_crown
		if _loot_label != null:
			_loot_label.modulate = Color("#FFB020") if has_crown else Color("#FFE27A")


## Master Heist: a dot for the middle and two for other crews' hatches, gold when done. All three
## turn green once the thief may bank. `left` comes from RulesEngine.get_tour_left().
func show_tour(left: Dictionary, on_street: bool) -> void:
	if _tour_dots.is_empty():
		var ball := SphereMesh.new()
		ball.radius = 0.115
		ball.height = 0.23
		ball.radial_segments = 12
		ball.rings = 6
		for i in range(3):
			var dot := MeshInstance3D.new()
			dot.mesh = ball
			dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(dot)
			_tour_dots.append(dot)
		face_view()
	var hatches := RulesEngine.TOUR_HATCHES - int(left["hatches"])
	var done := [hatches >= 1, not bool(left["middle"]), hatches >= 2]
	var ready := not done.has(false)
	for i in range(3):
		_tour_dots[i].visible = on_street
		_tour_dots[i].material_override = _dot_mat(Color("#35E06A") if ready else (Color("#FFC93C") if done[i] else Color("#1B2036")))


static func _dot_mat(col: Color) -> StandardMaterial3D:
	if not _dot_mats.has(col):
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = col
		_dot_mats[col] = mat
	return _dot_mats[col]


const RING_GOLD := Color(1.0, 0.85, 0.22)


func set_selectable(can_select: bool, is_selected: bool = false) -> void:
	_selectable = can_select
	_selected = is_selected
	if _select_ring != null:
		_select_ring.visible = can_select or is_selected
		_set_ring_color(RING_GOLD)


## Gadget aiming: a pulsing ring in the gadget's colour marks a thief as a valid target.
func set_targeted(col: Color) -> void:
	_selectable = true
	_selected = false
	if _select_ring != null:
		_select_ring.visible = true
		_set_ring_color(col)


func _set_ring_color(col: Color) -> void:
	var mat := _select_ring.material_override as StandardMaterial3D
	mat.albedo_color = col
	mat.emission = col


func _process(delta: float) -> void:
	_pulse_time += delta * 4.5
	if _smoke_cloud != null and _smoke_cloud.visible:
		_smoke_cloud.rotation.y += delta * 1.4
	if _shield_dome != null and _shield_dome.visible:
		var ds := 1.0 + sin(_pulse_time) * 0.04
		_shield_dome.scale = Vector3(ds, ds, ds)

	if _selectable or _selected:
		var s := (1.12 if _selected else 1.0) + sin(_pulse_time) * 0.08
		_select_ring.scale = Vector3(s, 0.4, s)
		_visual_root.position.y = (0.14 if _selected else 0.05) + absf(sin(_pulse_time * 0.8)) * 0.08
	else:
		_visual_root.position.y = lerpf(_visual_root.position.y, 0.0, minf(1.0, delta * 12.0))


## Where the face is drawn. The lean moves it well away from the point straight above the feet.
func face_position() -> Vector3:
	return _model.to_global(Vector3(0.0, FACE_HEIGHT, 0.0))


func face_view() -> void:
	_visual_root.rotation.y = Board3DBuilder.view_yaw
	# Loot floats above the hat as seen on screen: up, and away from the viewer.
	_symbol.position = Vector3(0.0, 0.25, 0.0) + Board3DBuilder._view_down() * 0.42
	_loot_bubble.position = Vector3(0.0, 1.7, 0.0) - Board3DBuilder._view_down() * 0.42
	var right := Vector3(cos(Board3DBuilder.view_yaw), 0.0, -sin(Board3DBuilder.view_yaw))
	for i in range(_tour_dots.size()):
		_tour_dots[i].position = Vector3(0.0, 0.16, 0.0) + Board3DBuilder._view_down() * 0.46 + right * (float(i) - 1.0) * 0.27


func animate_hop_path(points: Array[Vector3], hop_duration: float = 0.12) -> void:
	if points.is_empty():
		return
	_model.mode = ThiefModel.Mode.CARRY if _carrying else ThiefModel.Mode.RUN
	var tw := create_tween()
	var prev := position
	for pt in points:
		var dir := Vector2(pt.x - prev.x, pt.z - prev.z)
		if dir.length_squared() > 0.001:
			# Turn only part of the way into the run, so the face never leaves the viewer.
			var turn := wrapf(atan2(dir.x, dir.y) - Board3DBuilder.view_yaw, -PI, PI)
			var target_yaw := Board3DBuilder.view_yaw + clampf(turn, -1.1, 1.1)
			tw.tween_property(_visual_root, "rotation:y", target_yaw, 0.04)
		var mid := prev.lerp(pt, 0.5) + Vector3(0.0, 0.65, 0.0)
		tw.tween_property(self, "position", mid, hop_duration * 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(_visual_root, "scale", Vector3(0.88, 1.18, 0.88), hop_duration * 0.5)
		tw.tween_property(self, "position", pt, hop_duration * 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(_visual_root, "scale", Vector3(1.12, 0.86, 1.12), hop_duration * 0.4)
		tw.tween_property(_visual_root, "scale", Vector3.ONE, 0.05)
		tw.tween_callback(func() -> void: AudioManager.play_token_hop())
		prev = pt
	tw.tween_property(_visual_root, "rotation:y", Board3DBuilder.view_yaw, 0.12)
	await tw.finished
	_rest_pose()


func _rest_pose() -> void:
	if _model != null:
		_model.mode = ThiefModel.Mode.CARRY if _carrying else ThiefModel.Mode.IDLE


## Two jumps and a spin. Not awaited by the match: the next turn can start meanwhile.
func celebrate() -> void:
	_model.mode = ThiefModel.Mode.CHEER
	var tw := create_tween()
	for i in range(2):
		tw.tween_property(_model, "position:y", 0.7, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		if i == 1:
			tw.parallel().tween_property(_model, "rotation:y", TAU, 0.32)
		tw.tween_property(_model, "position:y", 0.0, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		_model.rotation.y = 0.0
		_rest_pose()
	)


## Sent flying: up and away from whoever hit them, flailing and shrinking out of sight.
func animate_eliminate(hit_from: Vector3 = Vector3.INF) -> void:
	var away := position - hit_from if hit_from != Vector3.INF else Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
	away.y = 0.0
	away = away.normalized() if away.length() > 0.05 else -Board3DBuilder._view_down()
	_loot_bubble.visible = false
	_symbol.visible = false
	_model.mode = ThiefModel.Mode.FLAIL
	var tw := create_tween()
	tw.tween_property(_visual_root, "position", away * 1.4 + Vector3(0, 2.3, 0), 0.26).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_model, "rotation:z", TAU * 1.5, 0.5)
	tw.tween_property(_visual_root, "position", away * 2.6 + Vector3(0, 0.6, 0), 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(_visual_root, "scale", Vector3.ONE * 0.05, 0.24)
	await tw.finished
	visible = false
	revive()


## Undoes a knock-out (next match state, or a replay).
func revive() -> void:
	_visual_root.position = Vector3.ZERO
	_visual_root.scale = Vector3.ONE
	_model.rotation.z = 0.0
	_symbol.visible = SettingsStore.crew_symbols
	_rest_pose()
