class_name ThiefToken3D
extends Node3D

## Stylised 3D cartoon thief token powered by Blender-sculpted .glb character meshes,
## with smooth facing rotation, glowing selection ring, 3D Shield hex-dome,
## 3D Smoke Bomb shroud, and a floating Carried-Loot bubble (loot icon + coin value).

const FACE_CAMERA_YAW := PI * 0.25
const MODEL_SCALE := 1.22

const SEAT_KEYS := ["blue", "green", "yellow", "red"]

var token_id: int = -1
var seat: int = 0
var crew_color: Color = Color.WHITE

var _visual_root: Node3D
var _select_ring: MeshInstance3D
var _shield_dome: MeshInstance3D
var _smoke_cloud: Node3D
var _loot_bubble: Node3D
var _loot_icon: Sprite3D
var _loot_label: Label3D
var _crown_beacon: MeshInstance3D  # gold light column: everyone can see who carries the crown
var _crown_mat: StandardMaterial3D
var _selectable: bool = false
var _selected: bool = false
var _pulse_time: float = 0.0


func setup(p_token_id: int, p_seat: int, p_color: Color) -> void:
	token_id = p_token_id
	seat = p_seat
	crew_color = p_color
	_build_mesh()


func _build_mesh() -> void:
	_visual_root = Node3D.new()
	# Face the 45° diamond isometric camera by default
	_visual_root.rotation.y = FACE_CAMERA_YAW
	add_child(_visual_root)

	var crew_key := String(SEAT_KEYS[seat % SEAT_KEYS.size()])
	var glb_model := ModelLibrary.instantiate_model("thief_" + crew_key)
	if glb_model != null:
		glb_model.scale = Vector3.ONE * MODEL_SCALE
		_visual_root.add_child(glb_model)
	else:
		_build_fallback_mesh()

	# Translucent cyan 3D Shield Dome
	_shield_dome = MeshInstance3D.new()
	var dome_mesh := SphereMesh.new()
	dome_mesh.radius = 0.56
	dome_mesh.height = 1.12
	dome_mesh.radial_segments = 12
	dome_mesh.rings = 6
	_shield_dome.mesh = dome_mesh
	var shield_mat := StandardMaterial3D.new()
	shield_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shield_mat.albedo_color = Color(0.22, 0.86, 1.0, 0.34)
	shield_mat.emission_enabled = true
	shield_mat.emission = Color(0.18, 0.82, 1.0)
	shield_mat.emission_energy_multiplier = 1.8
	_shield_dome.material_override = shield_mat
	_shield_dome.position = Vector3(0.0, 0.50, 0.0)
	_shield_dome.visible = false
	_visual_root.add_child(_shield_dome)

	# Stylised 3D Smoke Bomb Cloud Shroud
	_smoke_cloud = Node3D.new()
	var smoke_mat := StandardMaterial3D.new()
	smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_mat.albedo_color = Color(0.74, 0.62, 0.94, 0.64)
	smoke_mat.roughness = 0.9
	var puff_mesh := SphereMesh.new()
	puff_mesh.radius = 0.25
	puff_mesh.height = 0.45
	for ang in [0.0, 1.25, 2.5, 3.75, 5.0]:
		var puff := MeshInstance3D.new()
		puff.mesh = puff_mesh
		puff.material_override = smoke_mat
		puff.position = Vector3(cos(ang) * 0.34, 0.28 + sin(ang * 2.0) * 0.06, sin(ang) * 0.34)
		_smoke_cloud.add_child(puff)
	_smoke_cloud.visible = false
	_visual_root.add_child(_smoke_cloud)

	# Floating Carried-Loot bubble (kept on the token root so it never spins)
	_loot_bubble = Node3D.new()
	_loot_bubble.position = Vector3(0.0, 1.62, 0.0)
	_loot_bubble.visible = false
	add_child(_loot_bubble)
	_loot_icon = Sprite3D.new()
	_loot_icon.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_loot_icon.pixel_size = 0.0024
	_loot_icon.position = Vector3(0.0, 0.0, 0.0)
	_loot_icon.offset = Vector2(-80.0, 0.0)
	_loot_icon.no_depth_test = true
	_loot_icon.render_priority = 20
	_loot_bubble.add_child(_loot_icon)
	_loot_label = Label3D.new()
	_loot_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_loot_label.pixel_size = 0.009
	_loot_label.font = UIStyle.get_display_font()
	_loot_label.font_size = 56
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
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.36
	ring_mesh.outer_radius = 0.47
	_select_ring.mesh = ring_mesh
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(1.0, 0.90, 0.28)
	ring_mat.emission_enabled = true
	ring_mat.emission = Color(1.0, 0.85, 0.22)
	ring_mat.emission_energy_multiplier = 2.2
	_select_ring.material_override = ring_mat
	_select_ring.position = Vector3(0.0, 0.04, 0.0)
	_select_ring.scale = Vector3(1.0, 0.4, 1.0)
	_select_ring.visible = false
	add_child(_select_ring)

	# Crown carrier beacon (ruleset 1.2.0: the crown carrier is visibly marked to all players)
	_crown_beacon = MeshInstance3D.new()
	var beam := CylinderMesh.new()
	beam.top_radius = 0.22
	beam.bottom_radius = 0.42
	beam.height = 3.2
	beam.cap_top = false
	beam.cap_bottom = false
	_crown_beacon.mesh = beam
	_crown_mat = StandardMaterial3D.new()
	_crown_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_crown_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_crown_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_crown_mat.albedo_color = Color(1.0, 0.82, 0.2, 0.3)
	_crown_beacon.material_override = _crown_mat
	_crown_beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_crown_beacon.position = Vector3(0.0, 1.6, 0.0)
	_crown_beacon.visible = false
	add_child(_crown_beacon)


func _build_fallback_mesh() -> void:
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = crew_color
	body_mat.roughness = 0.34
	var torso := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.18
	cyl.bottom_radius = 0.28
	cyl.height = 0.65
	torso.mesh = cyl
	torso.material_override = body_mat
	torso.position = Vector3(0.0, 0.35, 0.0)
	_visual_root.add_child(torso)


func sync_status(carried_loot: Array, is_shielded: bool, is_smoked: bool) -> void:
	if _shield_dome != null:
		_shield_dome.visible = is_shielded
	if _smoke_cloud != null:
		_smoke_cloud.visible = is_smoked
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
	if _crown_beacon != null:
		var has_crown := carried_loot.has("royal_treasure")
		_crown_beacon.visible = has_crown
		if _loot_label != null:
			_loot_label.modulate = Color("#FFB020") if has_crown else Color("#FFE27A")


func set_selectable(can_select: bool, is_selected: bool = false) -> void:
	_selectable = can_select
	_selected = is_selected
	if _select_ring != null:
		_select_ring.visible = can_select or is_selected


func _process(delta: float) -> void:
	_pulse_time += delta * 4.5
	if _crown_beacon != null and _crown_beacon.visible:
		_crown_mat.albedo_color.a = 0.22 + absf(sin(_pulse_time * 0.5)) * 0.18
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


func animate_hop_path(points: Array[Vector3], hop_duration: float = 0.12) -> void:
	if points.is_empty():
		return
	var tw := create_tween()
	var prev := position
	for pt in points:
		var dir := Vector2(pt.x - prev.x, pt.z - prev.z)
		if dir.length_squared() > 0.001:
			var target_yaw := FACE_CAMERA_YAW + wrapf(atan2(dir.x, dir.y) - FACE_CAMERA_YAW, -PI, PI)
			tw.tween_property(_visual_root, "rotation:y", target_yaw, 0.04)
		var mid := prev.lerp(pt, 0.5) + Vector3(0.0, 0.65, 0.0)
		tw.tween_property(self, "position", mid, hop_duration * 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(_visual_root, "scale", Vector3(0.88, 1.18, 0.88), hop_duration * 0.5)
		tw.tween_property(self, "position", pt, hop_duration * 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(_visual_root, "scale", Vector3(1.12, 0.86, 1.12), hop_duration * 0.4)
		tw.tween_property(_visual_root, "scale", Vector3.ONE, 0.05)
		tw.tween_callback(func() -> void: AudioManager.play_token_hop())
		prev = pt
	tw.tween_property(_visual_root, "rotation:y", FACE_CAMERA_YAW, 0.12)
	await tw.finished


func animate_eliminate() -> void:
	var tw := create_tween()
	tw.tween_property(_visual_root, "position:y", 1.25, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_visual_root, "rotation:y", _visual_root.rotation.y + TAU, 0.22)
	tw.parallel().tween_property(_visual_root, "scale", Vector3(0.05, 0.05, 0.05), 0.24)
	await tw.finished
	visible = false
	_visual_root.position.y = 0.0
	_visual_root.scale = Vector3.ONE
