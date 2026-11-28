class_name Board3DBuilder
extends Node3D

## 2.5D heist board assembled from the Blender-generated `board_heist.glb`
## (tools/blender/generate_heist_assets.py builds it from board.json, so every
## Tile_<id> mesh sits exactly on its rules-graph position).
##
## Layers:
## - Plateau (dirt deck, grass shoulder, earth cliff) + corner decor
## - Path tiles tinted by role (cream loop, crew-coloured deploy / gate / lanes)
## - Home bases with 4 token pads (inactive 1v1 seats are locked behind a steel grate)
## - Vault Gate arches, Central Royal Vault dais
## - Dynamic pickups (gold bags, diamond chests, Royal Treasure, gadget crates, dynamite)

const TILE_SIZE := 1.0
const TILE_TOP_Y := 0.22
const BASE_TOP_Y := 0.28
const CENTER_TOP_Y := 0.40

const PATH_COLOR := Color("#F6EEDC")
const PATH_COLOR_ALT := Color("#EEE3CC")
const INACTIVE_LANE := Color("#A79C8E")
const INACTIVE_BASE := Color("#6E727C")

var graph: BoardGraph
var _active_seats: Array[int] = []
var _board_model: Node3D
var _pickups_container: Node3D
var _tile_nodes: Dictionary = {}          # sid -> MeshInstance3D
var _tile_highlights: Dictionary = {}     # sid -> MeshInstance3D overlay
var _highlighted_spaces: Array[int] = []
var _floating_props: Array[Node3D] = []
var _dynamite_rings: Array[Node3D] = []
var _pulse_t: float = 0.0
var _mat_cache: Dictionary = {}


func build_board(p_graph: BoardGraph, active_seats: Array[int]) -> void:
	graph = p_graph
	_active_seats = active_seats.duplicate()
	for c in get_children():
		c.queue_free()
	_tile_nodes.clear()
	_tile_highlights.clear()
	_floating_props.clear()

	_build_ground()
	_board_model = ModelLibrary.instantiate_model("board_heist")
	assert(_board_model != null, "board_heist.glb missing: run tools/blender/generate_heist_assets.py")
	_board_model.name = "BoardModel"
	add_child(_board_model)

	_style_tiles()
	_style_bases()
	_build_vault_gates()
	_build_highlights()

	_pickups_container = Node3D.new()
	_pickups_container.name = "PickupsContainer"
	add_child(_pickups_container)


# ------------------------------------------------------------------------------
# Static board
# ------------------------------------------------------------------------------

func _build_ground() -> void:
	# Dim "hideout floor" under the floating plateau so the board pops.
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(90.0, 90.0)
	floor_mi.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color("#2A3247")
	fm.roughness = 1.0
	floor_mi.material_override = fm
	floor_mi.position = Vector3(0.0, -1.95, 0.0)
	floor_mi.name = "HideoutFloor"
	add_child(floor_mi)


func _mat(col: Color, rough: float = 0.68, emit: float = 0.0) -> StandardMaterial3D:
	var key := "%s_%.2f_%.2f" % [col.to_html(), rough, emit]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emit
	_mat_cache[key] = m
	return m


func _seat_color(seat_idx: int) -> Color:
	return Color(String(graph.get_seat(seat_idx).get("color_hex", "#FFFFFF")))


func _owner_seat(nd: Dictionary) -> int:
	return int(graph.seat_by_key.get(String(nd.get("owner", "")), -1))


func get_tile_color(sid: int) -> Color:
	var nd := graph.get_node_data(sid)
	var kind := String(nd.get("type", "path"))
	var owner := _owner_seat(nd)
	var active := owner >= 0 and _active_seats.has(owner)
	match kind:
		"deploy":
			return _seat_color(owner) if active else INACTIVE_LANE
		"vault_gate":
			return _seat_color(owner).lightened(0.35) if active else INACTIVE_LANE.lightened(0.2)
		"spoke", "gadget_spawn":
			return _seat_color(owner).lightened(0.08) if active else INACTIVE_LANE
	return PATH_COLOR if sid % 2 == 0 else PATH_COLOR_ALT


func _style_tiles() -> void:
	for sid_raw in graph.nodes.keys():
		var sid := int(sid_raw)
		var node_name := "Tile_%d" % sid if sid != graph.center_space_id else "CenterTop_48"
		var mi := _board_model.find_child(node_name, true, false) as MeshInstance3D
		if mi == null:
			push_warning("Board model missing node " + node_name)
			continue
		_tile_nodes[sid] = mi
		if sid != graph.center_space_id:
			mi.material_override = _mat(get_tile_color(sid), 0.62)


func _style_bases() -> void:
	for seat_idx in range(4):
		var key := String(graph.get_seat(seat_idx).get("key", ""))
		var plate := _board_model.find_child("Base_" + key, true, false) as MeshInstance3D
		var pads := _board_model.find_child("BasePads_" + key, true, false) as MeshInstance3D
		var active := _active_seats.has(seat_idx)
		var col := _seat_color(seat_idx)
		if plate != null:
			plate.material_override = _mat(col if active else INACTIVE_BASE, 0.6)
		if pads != null:
			pads.material_override = _mat(col.darkened(0.32) if active else INACTIVE_BASE.darkened(0.3), 0.75)
		if not active:
			var grate := ModelLibrary.instantiate_model("jail_grate")
			if grate != null:
				grate.position = graph.get_base_center_3d(seat_idx)
				add_child(grate)


func _build_vault_gates() -> void:
	for seat_idx in range(4):
		var sd := graph.get_seat(seat_idx)
		var gate := int(sd["vault_gate_tile"])
		var arch := ModelLibrary.instantiate_model("vault_gate_arch")
		if arch == null:
			continue
		arch.position = graph.get_world_pos_3d(gate, TILE_SIZE, TILE_TOP_Y - 0.02)
		arch.rotation.y = graph.get_tile_yaw(gate)
		var active := _active_seats.has(seat_idx)
		ModelLibrary.tint_vault_gate(arch, _seat_color(seat_idx) if active else Color("#8C8F98"), active)
		arch.scale = Vector3.ONE * 1.12
		add_child(arch)


func _build_highlights() -> void:
	for sid in _tile_nodes.keys():
		var src: MeshInstance3D = _tile_nodes[sid]
		var hl := MeshInstance3D.new()
		hl.mesh = src.mesh
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.2, 1.0, 0.55, 0.62)
		m.no_depth_test = false
		hl.material_override = m
		hl.transform = _model_space_transform(src)
		hl.position.y += 0.035
		hl.visible = false
		hl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(hl)
		_tile_highlights[sid] = hl


func _model_space_transform(n: Node3D) -> Transform3D:
	var t := n.transform
	var p := n.get_parent()
	while p != null and p != self:
		if p is Node3D:
			t = (p as Node3D).transform * t
		p = p.get_parent()
	return t


# ------------------------------------------------------------------------------
# Dynamic items
# ------------------------------------------------------------------------------

func sync_board_items(state: MatchState) -> void:
	if _pickups_container == null:
		return
	for c in _pickups_container.get_children():
		c.queue_free()
	_floating_props.clear()
	_dynamite_rings.clear()

	# Locked Royal Chest centerpiece until the Grand Heist opens / after it is banked
	if not state.board_treasures.has(graph.center_space_id) and state.grand_heist_state in ["inactive", "countdown", "secured"]:
		var locked_chest := ModelLibrary.instantiate_model("royal_treasure_chest")
		if locked_chest != null:
			locked_chest.position = graph.get_world_pos_3d(graph.center_space_id, TILE_SIZE, CENTER_TOP_Y)
			locked_chest.rotation.y = PI * 0.25
			locked_chest.scale = Vector3.ONE * 1.55
			if state.grand_heist_state == "secured":
				locked_chest.scale = Vector3.ONE * 0.9
			_pickups_container.add_child(locked_chest)

	for sid_raw in state.board_treasures.keys():
		var sid := int(sid_raw)
		var pile: Array = state.board_treasures[sid]
		if pile.is_empty():
			continue
		var top_item := "gold_bag"
		for it in pile:
			if String(it) == "royal_treasure":
				top_item = "royal_treasure"
			elif String(it) == "diamond_chest" and top_item != "royal_treasure":
				top_item = "diamond_chest"
		var y_base := CENTER_TOP_Y if sid == graph.center_space_id else TILE_TOP_Y
		_spawn_treasure_prop(top_item, graph.get_world_pos_3d(sid, TILE_SIZE, y_base), pile)

	for sid_raw in state.board_gadgets.keys():
		var sid := int(sid_raw)
		_spawn_gadget_crate_prop(String(state.board_gadgets[sid]), graph.get_world_pos_3d(sid, TILE_SIZE, TILE_TOP_Y))

	for dyn in state.dynamites:
		var sid := int(dyn["space_id"])
		var y := CENTER_TOP_Y if sid == graph.center_space_id else TILE_TOP_Y
		_spawn_dynamite_prop(graph.get_world_pos_3d(sid, TILE_SIZE, y), int(dyn["turns_remaining"]))


func _spawn_treasure_prop(kind: String, pos: Vector3, pile: Array) -> void:
	var holder := Node3D.new()
	holder.position = pos
	_pickups_container.add_child(holder)

	var model_name := "gold_bag"
	var scale_f := 1.6
	if kind == "royal_treasure":
		model_name = "royal_treasure_chest"
		scale_f = 1.5
	elif kind == "diamond_chest":
		model_name = "diamond_chest"
		scale_f = 1.45

	var prop := ModelLibrary.instantiate_model(model_name)
	if prop != null:
		prop.scale = Vector3.ONE * scale_f
		prop.rotation.y = PI * 0.25
		holder.add_child(prop)
		if kind == "royal_treasure":
			_floating_props.append(prop)

	var total := 0
	for it in pile:
		total += _treasure_value(String(it))
	if pile.size() > 1 or kind == "royal_treasure":
		var lbl := _make_value_label(total)
		lbl.position = Vector3(0.0, 1.45 if kind == "royal_treasure" else 0.85, 0.0)
		holder.add_child(lbl)


static func _treasure_value(kind: String) -> int:
	match kind:
		"royal_treasure":
			return 100
		"diamond_chest":
			return 30
	return 10


func _make_value_label(value: int) -> Node3D:
	var root := Node3D.new()
	var coin := Sprite3D.new()
	coin.texture = Icons.get_icon("coin")
	coin.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	coin.pixel_size = 0.0015
	coin.position = Vector3(-0.2, 0.0, 0.0)
	coin.no_depth_test = true
	coin.render_priority = 10
	root.add_child(coin)
	var lbl := Label3D.new()
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.pixel_size = 0.009
	lbl.font = UIStyle.get_display_font()
	lbl.font_size = 40
	lbl.outline_size = 12
	lbl.outline_modulate = Color("#3A2205")
	lbl.modulate = Color("#FFE27A")
	lbl.text = str(value)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	lbl.position = Vector3(0.0, 0.0, 0.0)
	lbl.offset = Vector2(14.0, 0.0)
	lbl.no_depth_test = true
	lbl.render_priority = 11
	lbl.outline_render_priority = 10
	root.add_child(lbl)
	return root


func _spawn_gadget_crate_prop(gadget_type: String, pos: Vector3) -> void:
	var holder := Node3D.new()
	holder.position = pos
	_pickups_container.add_child(holder)
	var prop := ModelLibrary.instantiate_model("gadget_crate")
	if prop != null:
		prop.rotation.y = PI * 0.25
		prop.scale = Vector3.ONE * 1.4
		holder.add_child(prop)
	var tex := Icons.get_icon(gadget_type)
	if tex != null:
		var spr := Sprite3D.new()
		spr.texture = tex
		spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		spr.pixel_size = 0.0026
		spr.position = Vector3(0.0, 1.05, 0.0)
		spr.no_depth_test = true
		spr.render_priority = 5
		holder.add_child(spr)
		_floating_props.append(spr)


func _spawn_dynamite_prop(pos: Vector3, turns_left: int) -> void:
	var holder := Node3D.new()
	holder.position = pos
	_pickups_container.add_child(holder)
	var prop := ModelLibrary.instantiate_model("dynamite_bundle")
	if prop != null:
		prop.rotation.y = PI * 0.25
		prop.scale = Vector3.ONE * 1.4
		holder.add_child(prop)

	var ring := MeshInstance3D.new()
	var rm := TorusMesh.new()
	rm.inner_radius = 0.38
	rm.outer_radius = 0.48
	ring.mesh = rm
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.albedo_color = Color(1.0, 0.22, 0.12)
	ring.material_override = rmat
	ring.scale = Vector3(1.0, 0.25, 1.0)
	ring.position = Vector3(0.0, 0.03, 0.0)
	holder.add_child(ring)
	_dynamite_rings.append(ring)

	var lbl := Label3D.new()
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.pixel_size = 0.009
	lbl.font = UIStyle.get_display_font()
	lbl.font_size = 40
	lbl.outline_size = 12
	lbl.modulate = Color(1.0, 0.55, 0.2)
	lbl.text = "BOOM IN %d" % turns_left
	lbl.position = Vector3(0.0, 0.85, 0.0)
	lbl.no_depth_test = true
	holder.add_child(lbl)


# ------------------------------------------------------------------------------
# Highlights & picking
# ------------------------------------------------------------------------------

func set_highlighted_destinations(space_ids: Array[int], highlight_color: Color = Color(0.20, 1.0, 0.55), capture_spaces: Array[int] = []) -> void:
	_highlighted_spaces = space_ids.duplicate()
	for sid in _tile_highlights.keys():
		var hl: MeshInstance3D = _tile_highlights[sid]
		var on := space_ids.has(int(sid))
		hl.visible = on
		if on:
			var mat := hl.material_override as StandardMaterial3D
			var col := Color(1.0, 0.22, 0.26) if capture_spaces.has(int(sid)) else highlight_color
			col.a = 0.62
			mat.albedo_color = col


func _process(delta: float) -> void:
	_pulse_t += delta * 4.5
	for p in _floating_props:
		if is_instance_valid(p):
			if p is Sprite3D:
				p.position.y = 1.05 + sin(_pulse_t * 0.7) * 0.06
			else:
				p.rotation.y += delta * 0.9
				p.position.y = 0.06 + sin(_pulse_t) * 0.06
	for r in _dynamite_rings:
		if is_instance_valid(r):
			var s := 1.0 + absf(sin(_pulse_t)) * 0.18
			r.scale = Vector3(s, 0.25, s)
	if not _highlighted_spaces.is_empty():
		var a := 0.45 + absf(sin(_pulse_t * 0.8)) * 0.3
		for sid in _highlighted_spaces:
			if _tile_highlights.has(sid):
				var m := (_tile_highlights[sid] as MeshInstance3D).material_override as StandardMaterial3D
				m.albedo_color.a = a


func get_token_surface_pos(space_id: int, seat_idx: int, slot_idx: int, stack_index: int = 0, stack_total: int = 1) -> Vector3:
	if space_id == BoardGraph.HOME_BASE_SPACE:
		return graph.get_base_slot_world_pos_3d(seat_idx, slot_idx, TILE_SIZE, BASE_TOP_Y + 0.03)
	var base_y := CENTER_TOP_Y if space_id == graph.center_space_id else TILE_TOP_Y
	var pos := graph.get_world_pos_3d(space_id, TILE_SIZE, base_y)
	if stack_total > 1:
		var spread := 0.5 if space_id == graph.center_space_id else 0.24
		var angle := PI * 0.25 + (TAU * float(stack_index)) / float(stack_total)
		pos += Vector3(cos(angle) * spread, 0.0, sin(angle) * spread)
	return pos


func raycast_board_plane(cam: Camera3D, screen_pos: Vector2, plane_y: float = TILE_TOP_Y) -> Vector3:
	var origin := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	var hit: Variant = Plane(Vector3.UP, plane_y).intersects_ray(origin, dir)
	if hit is Vector3:
		return hit as Vector3
	return Vector3(999.0, 0.0, 999.0)
