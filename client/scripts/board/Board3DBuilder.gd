class_name Board3DBuilder
extends Node3D

## Full-screen heist board assembled from the Blender-generated `board_heist.glb`
## (tools/blender/generate_heist_assets.py builds it from board.json, so every
## Tile_<id> mesh sits exactly on its rules-graph position).
##
## Layers:
## - Vault floor with set dressing, filling whatever the board does not cover
## - Navy slab, cream track, crew-coloured lanes and one crew home per quadrant
## - Flat markers: vault hatch on each Vault Gate, star on each Deploy Tile
## - Dynamic pickups (gold bags, diamond chests, Royal Treasure, gadget crates, dynamite)

## Pickups that are drawn as one mesh (see ModelLibrary.instantiate_merged).
const PROPS := ["gold_bag", "diamond_chest", "royal_treasure_chest", "gadget_crate", "dynamite_bundle"]
const TILE_SIZE := 1.0
const TILE_TOP_Y := 0.22
const BASE_TOP_Y := 0.28
const CENTER_TOP_Y := 0.40
const FLOOR_Y := -1.1

## Props lean back so their fronts face the steep camera.
const PROP_LEAN := deg_to_rad(-22.0)

const PATH_COLOR := Color("#FBF1DA")
const PATH_COLOR_ALT := Color("#F0E0BE")
const INACTIVE_LANE := Color("#4A5270")
const INACTIVE_BASE := Color("#333B57")

const FLOOR_SHADER := """
shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform vec3 tile_a : source_color = vec3(0.075, 0.098, 0.215);
uniform vec3 tile_b : source_color = vec3(0.092, 0.120, 0.255);
uniform vec3 line_col : source_color = vec3(0.145, 0.185, 0.36);
uniform vec3 glow_col : source_color = vec3(0.20, 0.27, 0.55);
varying vec3 world;
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = vec2(world.x + world.z, world.x - world.z) / 2.9;
	vec2 cell = floor(p);
	vec2 f = abs(fract(p) - 0.5);
	float checker = mod(cell.x + cell.y, 2.0);
	vec3 col = mix(tile_a, tile_b, checker);
	float edge = smoothstep(0.478, 0.49, max(f.x, f.y));
	col = mix(col, line_col, edge * 0.8);
	float d = length(world.xz / vec2(8.5, 11.5));
	col += glow_col * 0.45 * exp(-d * d * 0.75);
	col *= mix(1.0, 0.5, smoothstep(0.9, 2.1, d));
	ALBEDO = col;
}
"""

## Yaw the camera looks along. Characters, props and stacked pieces turn to face it.
static var view_yaw: float = 0.0

## Board theme from the shop (data/cosmetics.json). Set before build_board().
var theme: Dictionary = Cosmetics.find("theme", "vault")

var graph: BoardGraph
var _active_seats: Array[int] = []
static var _floor_shader: Shader = null
var _board_model: Node3D
var _pickups_container: Node3D
var _tile_nodes: Dictionary = {}          # sid -> MeshInstance3D
var _tile_highlights: Dictionary = {}     # sid -> MeshInstance3D overlay
var _highlighted_spaces: Array[int] = []
var _floating_props: Array[Node3D] = []
var _dynamite_rings: Array[Node3D] = []
var _pulse_t: float = 0.0
var _mat_cache: Dictionary = {}
var _trim_mats: Dictionary = {}           # seat -> StandardMaterial3D of the home's border
var _gate_glows: Dictionary = {}          # seat -> MeshInstance3D light burst on the Vault Gate
var _gate_ready_seat: int = -1            # crew that is carrying loot and can bank it
var _active_seat: int = -1
var _tags_container: Node3D
var _closed_signs: Node3D
var _closed_gates: Array[int] = []
var _dressing: Node3D


func build_board(p_graph: BoardGraph, active_seats: Array[int]) -> void:
	graph = p_graph
	_active_seats = active_seats.duplicate()
	for c in get_children():
		c.queue_free()
	_tile_nodes.clear()
	_tile_highlights.clear()
	_floating_props.clear()
	_trim_mats.clear()
	_gate_glows.clear()

	for step in BUILD_STEPS:
		call(step)


## In this order. AppRouter runs them one per frame on the home screen to warm up the phone.
const BUILD_STEPS := ["_build_ground", "_load_board_model", "_style_slab", "_style_tiles", "_style_bases",
	"_build_markers", "_build_lane_arrows", "_build_highlights", "_merge_static_board", "_build_containers"]


func _load_board_model() -> void:
	_board_model = ModelLibrary.instantiate_model("board_heist")
	assert(_board_model != null, "board_heist.glb missing: run tools/blender/generate_heist_assets.py")
	_board_model.name = "BoardModel"
	add_child(_board_model)


func _build_containers() -> void:
	_pickups_container = Node3D.new()
	_pickups_container.name = "PickupsContainer"
	add_child(_pickups_container)
	_tags_container = Node3D.new()
	_tags_container.name = "DestinationTags"
	add_child(_tags_container)


# ------------------------------------------------------------------------------
# Static board
# ------------------------------------------------------------------------------

func _build_ground() -> void:
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(120.0, 120.0)
	floor_mi.mesh = pm
	if _floor_shader == null:
		_floor_shader = Shader.new()
		_floor_shader.code = FLOOR_SHADER
	var fm := ShaderMaterial.new()
	fm.shader = _floor_shader
	for pair in [["tile_a", "floor_a"], ["tile_b", "floor_b"], ["line_col", "line"], ["glow_col", "glow"]]:
		fm.set_shader_parameter(pair[0], Color(String(theme[pair[1]])))
	floor_mi.material_override = fm
	floor_mi.position = Vector3(0.0, FLOOR_Y, 0.0)
	floor_mi.name = "VaultFloor"
	add_child(floor_mi)

	# Loot scattered past the two short ends. Only tall phones have visible floor there.
	_dressing = Node3D.new()
	_dressing.name = "FloorDressing"
	add_child(_dressing)
	var loot := MeshInstance3D.new()
	loot.mesh = MeshMerger.baked("floor_loot", _make_floor_loot)
	_dressing.add_child(loot)


func _make_floor_loot() -> Mesh:
	var pile := Node3D.new()
	for end in [-1.0, 1.0]:
		_dress(pile, "gold_stack", Vector3(-3.4, 0, 10.4) * Vector3(end, 1, end), 1.15, 0.35)
		_dress(pile, "gadget_crate", Vector3(3.6, 0, 10.2) * Vector3(end, 1, end), 2.6, -0.4)
		_dress(pile, "gold_bag", Vector3(1.7, 0, 10.9) * Vector3(end, 1, end), 2.4, 0.2)
		_dress(pile, "diamond_chest", Vector3(-0.6, 0, 11.2) * Vector3(end, 1, end), 2.2, -0.15)
		_dress(pile, "gold_stack", Vector3(4.2, 0, 13.2) * Vector3(end, 1, end), 1.3, -0.5)
		_dress(pile, "gold_bag", Vector3(-4.3, 0, 13.0) * Vector3(end, 1, end), 2.8, 0.6)
		for i in range(9):
			_dress(pile, "coin", Vector3(sin(i * 2.3) * 4.4, 0.03, 9.6 + fmod(i * 1.37, 3.4)) * Vector3(end, 1, end), 1.7, i)
	var mesh := MeshMerger.merge_by_material(pile)
	pile.free()
	return mesh


func _dress(pile: Node3D, model: String, pos: Vector3, scale_f: float, yaw: float) -> void:
	var n := ModelLibrary.instantiate_model(model)
	if n == null:
		return
	n.position = Vector3(pos.x, FLOOR_Y + pos.y, pos.z)
	n.scale = Vector3.ONE * scale_f
	n.rotation.y = yaw
	pile.add_child(n)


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
			return _seat_color(owner) if active else INACTIVE_LANE
		"spoke", "gadget_spawn":
			return _seat_color(owner) if active else INACTIVE_LANE
	return PATH_COLOR if sid % 2 == 0 else PATH_COLOR_ALT


func _style_slab() -> void:
	if String(theme["id"]) == Cosmetics.default_id("theme"):
		return
	for node_name in ["SlabDeck", "SlabSide", "SlabTrim"]:
		var mi := _board_model.find_child(node_name, true, false) as MeshInstance3D
		if mi != null:
			var col := Color(String(theme["trim" if node_name == "SlabTrim" else "slab"]))
			mi.material_override = _mat(col.darkened(0.3) if node_name == "SlabSide" else col, 0.55)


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
			mi.material_override = _mat(get_tile_color(sid), 0.50)


func _style_bases() -> void:
	for seat_idx in range(4):
		var key := String(graph.get_seat(seat_idx).get("key", ""))
		var plate := _board_model.find_child("Base_" + key, true, false) as MeshInstance3D
		var pads := _board_model.find_child("BasePads_" + key, true, false) as MeshInstance3D
		var active := _active_seats.has(seat_idx)
		var col := _seat_color(seat_idx)
		var trim := _board_model.find_child("BaseTrim_" + key, true, false) as MeshInstance3D
		if trim != null:
			var tm := StandardMaterial3D.new()
			tm.albedo_color = (col if active else INACTIVE_BASE).darkened(0.35)
			tm.roughness = 0.6
			trim.material_override = tm
			if active:
				_trim_mats[seat_idx] = tm
		if plate != null:
			plate.material_override = _mat(col if active else INACTIVE_BASE, 0.48)
		if pads != null:
			pads.material_override = _mat(col.darkened(0.32) if active else INACTIVE_BASE.darkened(0.3), 0.68)
		if not active:
			var grate := ModelLibrary.instantiate_model("jail_grate")
			if grate != null:
				# Sits in place of the home plate, low enough not to cover the Royal Vault dais.
				grate.position = graph.get_base_center_3d(seat_idx) + Vector3(0, -0.14, 0)
				for part in [trim, plate, pads]:
					if part != null:
						part.visible = false
				_board_model.add_child(grate)


func _build_markers() -> void:
	for seat_idx in range(4):
		var sd := graph.get_seat(seat_idx)
		var active := _active_seats.has(seat_idx)
		if not active:
			continue
		var col := _seat_color(seat_idx)
		var gate_pos := graph.get_world_pos_3d(int(sd["vault_gate_tile"]), TILE_SIZE, TILE_TOP_Y)
		var hatch := ModelLibrary.instantiate_model("vault_hatch")
		if hatch != null:
			hatch.position = gate_pos
			hatch.scale = Vector3(1.04, 1.0, 1.04)
			ModelLibrary.tint_crew_parts(hatch, col)
			_board_model.add_child(hatch)
		var star := ModelLibrary.instantiate_model("safe_star")
		if star != null:
			star.position = graph.get_world_pos_3d(int(sd["deploy_tile"]), TILE_SIZE, TILE_TOP_Y)
			star.rotation.y = view_yaw
			star.set_meta("face_view", true)
			add_child(star)
		var glow := VFX3D.make_ray_disc(col.lightened(0.45), 1.65, 0.22)
		glow.position = gate_pos + Vector3(0, 0.14, 0)
		add_child(glow)
		_gate_glows[seat_idx] = glow
		# Glowing team-coloured portal arch framing the Vault Gate (art-reference signature)
		var arch := _make_gate_arch(col)
		arch.position = gate_pos + Vector3(0, 0.06, 0)
		# Orient arch perpendicular to the lane axis pointing toward the center
		arch.rotation.y = PI * 0.5 if absf(gate_pos.x) > absf(gate_pos.z) else 0.0
		_board_model.add_child(arch)


func _make_gate_arch(col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.44
	tm.outer_radius = 0.56
	tm.rings = 24
	tm.ring_segments = 12
	mi.mesh = tm
	# Stand the torus upright so its upper half forms a glowing portal arch over the hatch
	mi.rotation.x = PI * 0.5
	mi.scale = Vector3(1.0, 1.0, 0.72)
	var m := StandardMaterial3D.new()
	m.albedo_color = col.lightened(0.32)
	m.roughness = 0.22
	m.emission_enabled = true
	m.emission = col.lightened(0.25)
	m.emission_energy_multiplier = 1.45
	mi.material_override = m
	return mi


## Two-way arrows on the lanes: any crew may walk any lane, in either direction. The middle tile
## stays free because gadget crates land there.
func _build_lane_arrows() -> void:
	for sid in graph.nodes.keys():
		if String(graph.get_node_data(int(sid)).get("type", "")) != "spoke":
			continue
		var pos := graph.get_world_pos_3d(int(sid), TILE_SIZE, TILE_TOP_Y)
		var along_z := absf(pos.x) < 0.01
		var arrow := MeshInstance3D.new()
		arrow.mesh = _lane_arrow_mesh()
		arrow.material_override = _mat(get_tile_color(int(sid)).lightened(0.6 if _active_seats.has(_owner_seat(graph.get_node_data(int(sid)))) else 0.3), 0.7)
		arrow.position = pos + Vector3(0, 0.012, 0)
		arrow.rotation.y = PI * 0.5 if along_z else 0.0
		arrow.scale = Vector3(1.25, 1.0, 1.0) if along_z else Vector3(0.85, 1.0, 1.0)
		_board_model.add_child(arrow)


static func _lane_arrow_mesh() -> ArrayMesh:
	var pts := PackedVector2Array([Vector2(-0.36, 0), Vector2(-0.14, -0.24), Vector2(-0.14, -0.09), Vector2(0.14, -0.09), Vector2(0.14, -0.24),
		Vector2(0.36, 0), Vector2(0.14, 0.24), Vector2(0.14, 0.09), Vector2(-0.14, 0.09), Vector2(-0.14, 0.24)])
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for p in pts:
		verts.append(Vector3(p.x, 0.0, p.y))
		norms.append(Vector3.UP)
	var idx := Geometry2D.triangulate_polygon(pts)
	for t in range(0, idx.size(), 3):   # Godot shows the side whose corners run clockwise
		var a := pts[idx[t]]
		if (pts[idx[t + 1]] - a).cross(pts[idx[t + 2]] - a) < 0.0:
			var keep := idx[t + 1]
			idx[t + 1] = idx[t + 2]
			idx[t + 2] = keep
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _build_highlights() -> void:
	for sid in _tile_nodes.keys():
		var src: MeshInstance3D = _tile_nodes[sid]
		var hl := MeshInstance3D.new()
		hl.mesh = src.mesh
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.1, 0.92, 0.42, 0.8)
		m.no_depth_test = false
		hl.material_override = m
		hl.transform = _model_space_transform(src)
		hl.position.y += 0.035
		hl.visible = false
		hl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(hl)
		_tile_highlights[sid] = hl


## About 130 board pieces become one mesh. Only the home borders stay separate: they light up
## for the crew whose turn it is.
func _merge_static_board() -> void:
	var borders: Array = []
	for seat_idx in _trim_mats:
		borders.append(_board_model.find_child("BaseTrim_" + String(graph.get_seat(seat_idx)["key"]), true, false))
	var board := MeshInstance3D.new()
	board.name = "StaticBoard"
	var key := "board_%s_%s" % [theme["id"], "".join(_active_seats)]
	board.mesh = MeshMerger.baked(key, func() -> Mesh:
		return MeshMerger.merge_by_material(_board_model, borders, false))   # its round pads would turn into polygons
	for node in _board_model.find_children("*", "MeshInstance3D", true, false):
		if not borders.has(node):
			(node as MeshInstance3D).mesh = null
	board.transform = _board_model.transform
	add_child(board)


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

	# Locked Royal Chest centrepiece until the Grand Heist opens / after it is banked
	if not state.board_treasures.has(graph.center_space_id) and state.grand_heist_state in ["inactive", "countdown", "secured"]:
		var locked_chest := ModelLibrary.instantiate_merged("royal_treasure_chest")
		if locked_chest != null:
			locked_chest.position = _chest_pos()
			locked_chest.rotation.y = view_yaw
			locked_chest.scale = Vector3.ONE * (1.0 if state.grand_heist_state == "secured" else 1.75)
			_pickups_container.add_child(locked_chest)
			if state.grand_heist_state != "secured":
				var aura := VFX3D.make_ray_disc(Color("#FFD24A"), 2.8, 0.52)
				aura.position = _chest_pos() + Vector3(0, 0.06, 0)
				_pickups_container.add_child(aura)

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
		var pos := _chest_pos() if sid == graph.center_space_id else graph.get_world_pos_3d(sid, TILE_SIZE, TILE_TOP_Y)
		_spawn_treasure_prop(top_item, pos, pile)

	for sid_raw in state.board_gadgets.keys():
		var sid := int(sid_raw)
		_spawn_gadget_crate_prop(String(state.board_gadgets[sid]), graph.get_world_pos_3d(sid, TILE_SIZE, TILE_TOP_Y))

	for dyn in state.dynamites:
		var sid := int(dyn["space_id"])
		var y := CENTER_TOP_Y if sid == graph.center_space_id else TILE_TOP_Y
		_spawn_dynamite_prop(graph.get_world_pos_3d(sid, TILE_SIZE, y), bool(dyn.get("armed", true)))


## The chest stands towards the back of the dais so a thief fits in front of it.
func _chest_pos() -> Vector3:
	return graph.get_world_pos_3d(graph.center_space_id, TILE_SIZE, CENTER_TOP_Y) - _view_down() * 0.4


## Board-plane direction that points down the screen.
static func _view_down() -> Vector3:
	return Vector3(sin(view_yaw), 0.0, cos(view_yaw))


func _spawn_treasure_prop(kind: String, pos: Vector3, pile: Array) -> void:
	var holder := Node3D.new()
	holder.position = pos
	_pickups_container.add_child(holder)

	var model_name := "gold_bag"
	var scale_f := 1.75
	if kind == "royal_treasure":
		model_name = "royal_treasure_chest"
		scale_f = 1.8
	elif kind == "diamond_chest":
		model_name = "diamond_chest"
		scale_f = 1.55

	var prop := ModelLibrary.instantiate_merged(model_name)
	if prop != null:
		prop.scale = Vector3.ONE * scale_f
		prop.rotation = Vector3(PROP_LEAN, view_yaw, 0.0)
		holder.add_child(prop)
		if kind == "royal_treasure":
			_floating_props.append(prop)
			var rays := VFX3D.make_ray_disc(Color("#FFD24A"), 3.0, 1.0)
			rays.position.y = 0.16
			holder.add_child(rays)

	var total := 0
	for it in pile:
		total += _treasure_value(String(it))
	if pile.size() > 1 or kind == "royal_treasure":
		var lbl := _make_value_label(total)
		lbl.position = Vector3(0.0, 2.2 if kind == "royal_treasure" else 1.15, 0.0)
		holder.add_child(lbl)


## Set from the match ruleset, because weekly heists can change what loot is worth.
static var treasure_values: Dictionary = {}


static func _treasure_value(kind: String) -> int:
	return int(treasure_values.get(kind, 10))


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
	var prop := ModelLibrary.instantiate_merged("gadget_crate")
	if prop != null:
		prop.rotation = Vector3(PROP_LEAN, view_yaw, 0.0)
		prop.scale = Vector3.ONE * 1.5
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


## Unarmed (placed this turn): goes off after the NEXT player's turn. Armed: after the current turn.
func _spawn_dynamite_prop(pos: Vector3, armed: bool) -> void:
	var holder := Node3D.new()
	holder.position = pos
	_pickups_container.add_child(holder)
	var prop := ModelLibrary.instantiate_merged("dynamite_bundle")
	if prop != null:
		prop.rotation = Vector3(PROP_LEAN, view_yaw, 0.0)
		prop.scale = Vector3.ONE * 1.5
		holder.add_child(prop)

	var ring := MeshInstance3D.new()
	var rm := TorusMesh.new()
	rm.inner_radius = 0.44
	rm.outer_radius = 0.55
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
	lbl.pixel_size = 0.0075
	lbl.font = UIStyle.get_display_font()
	lbl.font_size = 40
	lbl.outline_size = 14
	lbl.outline_modulate = Color("#0B1024")
	lbl.modulate = Color(1.0, 0.25, 0.15) if armed else Color(1.0, 0.62, 0.2)
	# Counts turns that still have to end before the blast.
	lbl.text = tr("BOOM IN %d") % (1 if armed else 2)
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
			col.a = 0.8
			mat.albedo_color = col


func _process(delta: float) -> void:
	_pulse_t += delta * 4.5
	for p in _floating_props:
		if is_instance_valid(p):
			if p is Sprite3D:
				p.position.y = 1.05 + sin(_pulse_t * 0.7) * 0.06
			else:
				p.rotation.y = view_yaw + sin(_pulse_t * 0.25) * 0.35
				p.position.y = 0.06 + sin(_pulse_t) * 0.06
	for r in _dynamite_rings:
		if is_instance_valid(r):
			var s := 1.0 + absf(sin(_pulse_t)) * 0.18
			r.scale = Vector3(s, 0.25, s)
	for seat_idx in _gate_glows.keys():
		var glow := _gate_glows[seat_idx] as MeshInstance3D
		glow.visible = int(seat_idx) == _gate_ready_seat
		if glow.visible:
			(glow.material_override as ShaderMaterial).set_shader_parameter("strength", 0.8 + 0.5 * absf(sin(_pulse_t * 0.7)))
	for seat_idx in _trim_mats.keys():
		var tm := _trim_mats[seat_idx] as StandardMaterial3D
		var on := int(seat_idx) == _active_seat
		var target := Color.WHITE if on else _seat_color(int(seat_idx)).darkened(0.35)
		tm.albedo_color = tm.albedo_color.lerp(target, minf(1.0, delta * 8.0))
		tm.emission_enabled = on
		if on:
			tm.emission = _seat_color(int(seat_idx)).lightened(0.5)
			tm.emission_energy_multiplier = 0.5 + 0.5 * absf(sin(_pulse_t * 0.6))
	if not _highlighted_spaces.is_empty():
		var a := 0.6 + absf(sin(_pulse_t * 0.8)) * 0.35
		for sid in _highlighted_spaces:
			if _tile_highlights.has(sid):
				var m := (_tile_highlights[sid] as MeshInstance3D).material_override as StandardMaterial3D
				m.albedo_color.a = a


func get_token_surface_pos(space_id: int, seat_idx: int, slot_idx: int, stack_index: int = 0, stack_total: int = 1) -> Vector3:
	if space_id == BoardGraph.HOME_BASE_SPACE:
		return graph.get_base_slot_world_pos_3d(seat_idx, slot_idx, TILE_SIZE, BASE_TOP_Y + 0.03)
	var is_center := space_id == graph.center_space_id
	var pos := graph.get_world_pos_3d(space_id, TILE_SIZE, CENTER_TOP_Y if is_center else TILE_TOP_Y)
	if is_center:
		pos += _view_down() * 0.72
	if stack_total > 1:
		# Side by side across the screen, so every stacked thief stays visible and tappable.
		var right := Vector3(cos(view_yaw), 0.0, -sin(view_yaw))
		var offset := float(stack_index) - float(stack_total - 1) * 0.5
		pos += right * offset * minf(0.56, 1.3 / float(stack_total)) + _view_down() * (0.16 if stack_index % 2 == 0 else -0.16)
	return pos


# ------------------------------------------------------------------------------
# View & turn presentation
# ------------------------------------------------------------------------------

## Outline the camera has to keep on screen: the slab plus the height of pieces at the edges.
func get_frame_points() -> Array[Vector3]:
	var half: Array = graph.layout["slab_half"]
	var hx := float(half[0]) + 0.16
	var hz := float(half[1]) + 0.16
	var r := float(graph.layout["slab_corner_radius"]) * 0.45
	var pts: Array[Vector3] = []
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			pts.append(Vector3(sx * hx, 0.0, sz * (hz - r)))
			pts.append(Vector3(sx * (hx - r), 0.0, sz * hz))
	return pts


## The four corners of the area each home keeps free for its crew card.
func get_card_corners(seat_idx: int) -> Array[Vector3]:
	var sd := graph.get_seat(seat_idx)
	var c: Array = sd["card_center"]
	var h: Array = sd["card_half"]
	var pts: Array[Vector3] = []
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			pts.append(Vector3(float(c[0]) + sx * float(h[0]), BASE_TOP_Y, float(c[1]) + sz * float(h[1])))
	return pts


func get_home_pads_center(seat_idx: int) -> Vector3:
	var sum := Vector3.ZERO
	for i in range(4):
		sum += graph.get_base_slot_world_pos_3d(seat_idx, i, TILE_SIZE, BASE_TOP_Y)
	return sum / 4.0


func set_view_yaw(yaw: float) -> void:
	view_yaw = yaw
	for c in get_children():
		if c is Node3D and c.has_meta("face_view"):
			(c as Node3D).rotation.y = yaw
	if _closed_signs != null:
		for piece in _closed_signs.get_children():
			(piece as Node3D).rotation.y = yaw


func show_floor_dressing(on: bool) -> void:
	_dressing.visible = on


func set_active_seat(seat_idx: int) -> void:
	_active_seat = seat_idx


## Lights up the Vault Gate of a crew that is carrying loot it could bank there (-1 = none).
func set_gate_ready(seat_idx: int) -> void:
	_gate_ready_seat = seat_idx


## Master Heist: a no-entry sign at both ends of every lane this crew can't use.
func set_closed_lanes(gates: Array[int]) -> void:
	if gates == _closed_gates:
		return
	_closed_gates = gates.duplicate()
	if _closed_signs != null:
		_closed_signs.queue_free()
	_closed_signs = Node3D.new()
	add_child(_closed_signs)
	var disc := CylinderMesh.new()
	disc.top_radius = 0.36
	disc.bottom_radius = 0.36
	disc.height = 0.05
	disc.radial_segments = 24
	var bar := BoxMesh.new()
	bar.size = Vector3(0.46, 0.07, 0.13)
	for gate in gates:
		for tile in graph.get_lane_ends(gate):
			var at := graph.get_world_pos_3d(tile, TILE_SIZE, TILE_TOP_Y + 0.03)
			for part in [[disc, Color("#E0243A")], [bar, Color.WHITE]]:
				var piece := MeshInstance3D.new()
				piece.mesh = part[0]
				piece.material_override = _mat(part[1], 0.6, 0.25)
				piece.position = at
				piece.rotation.y = view_yaw
				_closed_signs.add_child(piece)


## Small callouts above highlighted tiles saying what landing there does.
## tags: space id -> {"text": String, "color": Color}
func set_destination_tags(tags: Dictionary) -> void:
	if _tags_container == null:
		return
	for c in _tags_container.get_children():
		c.queue_free()
	for sid in tags.keys():
		var lbl := Label3D.new()
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.pixel_size = 0.0085
		lbl.font = UIStyle.get_display_font()
		lbl.font_size = 46
		lbl.outline_size = 16
		lbl.outline_modulate = Color("#0B1024")
		lbl.modulate = tags[sid]["color"]
		lbl.text = String(tags[sid]["text"])
		lbl.no_depth_test = true
		lbl.render_priority = 26
		lbl.outline_render_priority = 25
		lbl.position = get_token_surface_pos(int(sid), 0, 0) + Vector3(0.0, 1.5, 0.0)
		_tags_container.add_child(lbl)


func raycast_board_plane(cam: Camera3D, screen_pos: Vector2, plane_y: float = TILE_TOP_Y) -> Vector3:
	var origin := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	var hit: Variant = Plane(Vector3.UP, plane_y).intersects_ray(origin, dir)
	if hit is Vector3:
		return hit as Vector3
	return Vector3(999.0, 0.0, 999.0)
