extends Node3D

## Main 2.5D Match Scene:
## - StageRig: fixed 45-degree orthographic diamond camera, warm key + cool fill
## - BoardRoot: Blender-built heist plateau, pickups and thief tokens
## - HUDLayer (matches docs/art-reference): ribbon banner + timer, four corner crew cards
##   (avatar, BANKED coins, CARRYING loot, token pips, ACTIVE tag), gadget slots,
##   ROLL button and a docked 3D die.

const GADGET_NAMES := {
	"blaster": "BLASTER",
	"dynamite": "DYNAMITE",
	"smoke_bomb": "SMOKE",
	"shield": "SHIELD",
}
## Card corner per board side (board side -> screen corner under the 45-degree camera).
const SIDE_CORNERS := {
	"north": "top_right",
	"east": "bottom_right",
	"south": "bottom_left",
	"west": "top_left",
}

var engine: RulesEngine
var state: MatchState
var stage_rig: StageRig
var board_root: Node3D
var board_3d: Board3DBuilder
var tokens_container: Node3D
var dice_3d: Dice3D

var _token_nodes: Dictionary = {}
var _selected_token_id: int = -1
var _armed_gadget: String = ""
var _is_animating: bool = false
var _elapsed_seconds: float = 0.0
var _bot_rng := RandomNumberGenerator.new()

# 2D HUD references
var _hud_layer: CanvasLayer
var _banner_lbl: Label
var _timer_lbl: Label
var _status_lbl: Label
var _status_pill: PanelContainer
var _toast_lbl: Label
var _roll_btn: Button
var _gadget_btns: Array[Button] = []
var _gadget_icons: Array[TextureRect] = []
var _gadget_lbls: Array[Label] = []
var _player_cards: Dictionary = {}
var _gameover_overlay: Control = null
var _pause_overlay: Control = null
var _paused: bool = false
var _sfx_btn: Button


func _ready() -> void:
	_bot_rng.randomize()
	var room_size := int(AppRouter.match_config.get("room_size", 4))
	var raw_humans: Array = AppRouter.match_config.get("human_seats", [0])
	var human_seats: Array[int] = []
	for h in raw_humans:
		human_seats.append(int(h))
	var seed_val := int(AppRouter.match_config.get("seed", 0))

	engine = RulesEngine.create_default(seed_val)
	state = engine.create_match(room_size, human_seats)

	_setup_stage_and_board()
	_setup_2d_hud()
	_sync_board_and_tokens_instant()
	_refresh_hud()
	_update_selection_visuals()
	_check_bot_turn()


func _process(delta: float) -> void:
	if state != null and state.phase != MatchState.TurnPhase.MATCH_OVER and not _paused:
		_elapsed_seconds += delta
		if _timer_lbl != null:
			var mins := int(_elapsed_seconds) / 60
			var secs := int(_elapsed_seconds) % 60
			_timer_lbl.text = "%02d:%02d   ROUND %d/%d" % [mins, secs, mini(state.round_number, state.max_rounds), state.max_rounds]


# ------------------------------------------------------------------------------
# Scene setup
# ------------------------------------------------------------------------------

func _setup_stage_and_board() -> void:
	stage_rig = StageRig.new()
	stage_rig.name = "StageRig"
	add_child(stage_rig)

	board_root = Node3D.new()
	board_root.name = "BoardRoot"
	add_child(board_root)

	board_3d = Board3DBuilder.new()
	board_3d.name = "Board3D"
	board_root.add_child(board_3d)
	board_3d.build_board(engine.graph, state.active_seats)

	tokens_container = Node3D.new()
	tokens_container.name = "TokensContainer"
	board_root.add_child(tokens_container)

	for seat in state.active_seats:
		var col := Color(String(engine.graph.get_seat(seat)["color_hex"]))
		for t in state.players[seat]["tokens"]:
			var tid := int(t["id"])
			var tok_node := ThiefToken3D.new()
			tok_node.setup(tid, seat, col)
			tokens_container.add_child(tok_node)
			_token_nodes[tid] = tok_node


func _seat_corner(seat: int) -> String:
	return String(SIDE_CORNERS.get(String(engine.graph.get_seat(seat).get("side", "north")), "top_right"))


func _setup_2d_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "HUDLayer"
	add_child(_hud_layer)

	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(root)

	var safe := SafeAreaContainer.new()
	safe.base_margin_left = 22
	safe.base_margin_right = 22
	safe.base_margin_top = 22
	safe.base_margin_bottom = 26
	safe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	safe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(safe)

	var frame := Control.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe.add_child(frame)

	_build_top_bar(frame)
	_build_player_cards(frame)
	_build_bottom_tray(frame)
	_build_toasts(frame)


func _build_top_bar(frame: Control) -> void:
	var top := HBoxContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_bottom = 150
	top.add_theme_constant_override("separation", 10)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(top)

	var menu_btn := _icon_button("⚙", 30)
	menu_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	menu_btn.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_show_pause_menu()
	)
	top.add_child(menu_btn)

	var banner_vb := VBoxContainer.new()
	banner_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	banner_vb.add_theme_constant_override("separation", -6)
	banner_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(banner_vb)

	var ribbon := UIStyle.make_ribbon()
	ribbon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ribbon.custom_minimum_size = Vector2(620, 0)
	banner_vb.add_child(ribbon)
	_banner_lbl = ribbon.get_meta("label") as Label

	var timer_pill := PanelContainer.new()
	timer_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	timer_pill.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color(0.10, 0.12, 0.2, 0.92), Color(0.32, 0.38, 0.52), 14, 3, 3, 22, 6))
	banner_vb.add_child(timer_pill)
	_timer_lbl = Label.new()
	_timer_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_label(_timer_lbl, 26, UIStyle.TEXT_PRIMARY, 5)
	timer_pill.add_child(_timer_lbl)

	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 6)
	top.add_child(right)
	var sfx_btn := _icon_button("🔊" if SettingsStore.sfx_enabled else "🔇", 26)
	sfx_btn.pressed.connect(func() -> void:
		SettingsStore.sfx_enabled = not SettingsStore.sfx_enabled
		SettingsStore.save_settings()
		sfx_btn.text = "🔊" if SettingsStore.sfx_enabled else "🔇"
	)
	right.add_child(sfx_btn)
	_sfx_btn = sfx_btn
	var conn := Label.new()
	conn.text = "OFFLINE"
	conn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_label(conn, 16, UIStyle.TEXT_MUTED, 3)
	right.add_child(conn)


func _icon_button(glyph: String, font_size: int) -> Button:
	var b := Button.new()
	b.text = glyph
	b.custom_minimum_size = Vector2(84, 84)
	b.add_theme_font_size_override("font_size", font_size)
	UIStyle.style_button(b, Color("#2A3552"), false, 20)
	return b


func _build_player_cards(frame: Control) -> void:
	for seat in state.active_seats:
		var sd := engine.graph.get_seat(seat)
		var col := Color(String(sd["color_hex"]))
		var corner := _seat_corner(seat)
		var card := UIStyle.make_crew_card(String(sd["key"]), col, corner.ends_with("right"))
		var top_side := corner.begins_with("top")
		var right_side := corner.ends_with("right")
		card.anchor_left = 1.0 if right_side else 0.0
		card.anchor_right = card.anchor_left
		card.anchor_top = 0.0 if top_side else 1.0
		card.anchor_bottom = card.anchor_top
		card.grow_horizontal = Control.GROW_DIRECTION_BEGIN if right_side else Control.GROW_DIRECTION_END
		card.grow_vertical = Control.GROW_DIRECTION_END if top_side else Control.GROW_DIRECTION_BEGIN
		card.offset_top = 168.0 if top_side else -400.0
		card.offset_bottom = card.offset_top
		card.offset_left = 0.0
		card.offset_right = 0.0
		frame.add_child(card)
		_player_cards[seat] = card.get_meta("refs")
		(_player_cards[seat] as Dictionary)["root"] = card
		(_player_cards[seat] as Dictionary)["color"] = col


func _build_bottom_tray(frame: Control) -> void:
	var tray := HBoxContainer.new()
	tray.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	tray.offset_top = -190
	tray.add_theme_constant_override("separation", 16)
	tray.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(tray)

	var gadget_panel := PanelContainer.new()
	gadget_panel.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color(0.1, 0.13, 0.22, 0.94), Color(0.26, 0.32, 0.48), 24, 3, 6, 12, 10))
	tray.add_child(gadget_panel)
	var g_row := HBoxContainer.new()
	g_row.add_theme_constant_override("separation", 12)
	gadget_panel.add_child(g_row)

	_gadget_btns.clear()
	_gadget_icons.clear()
	_gadget_lbls.clear()
	for slot_idx in range(2):
		var gbtn := Button.new()
		gbtn.custom_minimum_size = Vector2(132, 148)
		UIStyle.style_button(gbtn, Color("#2C3D66"), false, 20)
		gbtn.pressed.connect(_on_gadget_slot_pressed.bind(slot_idx))
		g_row.add_child(gbtn)
		var icon := Icons.make_rect("", Vector2(96, 96))
		icon.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		icon.offset_left = -50
		icon.offset_right = 50
		icon.offset_top = 6
		icon.offset_bottom = 104
		gbtn.add_child(icon)
		var lbl := Label.new()
		lbl.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		lbl.offset_top = -40
		lbl.offset_bottom = -8
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		UIStyle.style_label(lbl, 18, UIStyle.TEXT_PRIMARY, 4)
		gbtn.add_child(lbl)
		_gadget_btns.append(gbtn)
		_gadget_icons.append(icon)
		_gadget_lbls.append(lbl)

	_roll_btn = Button.new()
	_roll_btn.text = "ROLL"
	_roll_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roll_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_roll_btn.custom_minimum_size = Vector2(0, 132)
	_roll_btn.add_theme_font_size_override("font_size", 58)
	UIStyle.style_button(_roll_btn, UIStyle.GOLD, true, 28)
	_roll_btn.pressed.connect(_on_roll_pressed)
	tray.add_child(_roll_btn)

	# Docked 3D die in its own little world (like the reference's bottom-right die)
	var dice_box := SubViewportContainer.new()
	dice_box.custom_minimum_size = Vector2(176, 176)
	dice_box.stretch = true
	dice_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dice_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tray.add_child(dice_box)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.size = Vector2i(176, 176)
	dice_box.add_child(vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 2.4
	cam.position = Vector3(2.2, 3.0, 2.2)
	vp.add_child(cam)
	cam.look_at_from_position(Vector3(2.2, 3.0, 2.2), Vector3(0, 0.35, 0), Vector3.UP)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, 30, 0)
	light.light_energy = 1.3
	vp.add_child(light)
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#C8D2EA")
	env.ambient_light_energy = 0.7
	env_node.environment = env
	vp.add_child(env_node)
	dice_3d = Dice3D.new()
	dice_3d.name = "Dice3D"
	vp.add_child(dice_3d)


func _build_toasts(frame: Control) -> void:
	_status_pill = PanelContainer.new()
	_status_pill.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_status_pill.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_status_pill.offset_top = -262
	_status_pill.offset_bottom = -206
	_status_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_pill.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color(0.07, 0.09, 0.16, 0.88), Color(0.3, 0.36, 0.5, 0.9), 28, 2, 2, 28, 8))
	frame.add_child(_status_pill)
	_status_lbl = Label.new()
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_label(_status_lbl, 26, UIStyle.TEXT_PRIMARY, 5)
	_status_pill.add_child(_status_lbl)

	_toast_lbl = Label.new()
	_toast_lbl.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_toast_lbl.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast_lbl.grow_vertical = Control.GROW_DIRECTION_BOTH
	_toast_lbl.offset_top = -420
	_toast_lbl.offset_bottom = -340
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIStyle.style_label(_toast_lbl, 56, UIStyle.GOLD, 12)
	_toast_lbl.modulate.a = 0.0
	frame.add_child(_toast_lbl)


func _show_toast(text: String, color: Color = UIStyle.GOLD) -> void:
	_toast_lbl.text = text
	_toast_lbl.add_theme_color_override("font_color", color)
	_toast_lbl.pivot_offset = _toast_lbl.size * 0.5
	_toast_lbl.scale = Vector2(0.6, 0.6)
	var tw := _toast_lbl.create_tween()
	tw.tween_property(_toast_lbl, "modulate:a", 1.0, 0.12)
	tw.parallel().tween_property(_toast_lbl, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.9)
	tw.tween_property(_toast_lbl, "modulate:a", 0.0, 0.3)


func _set_status(text: String) -> void:
	_status_lbl.text = text
	_status_pill.visible = not text.is_empty()


# ------------------------------------------------------------------------------
# Input
# ------------------------------------------------------------------------------

func _on_gadget_slot_pressed(slot_idx: int) -> void:
	if _is_animating or state.phase == MatchState.TurnPhase.MATCH_OVER or state.gadget_used_this_turn:
		return
	var seat := state.get_current_seat()
	if bool(state.players[seat]["is_bot"]):
		return
	var inv: Array = state.players[seat]["gadgets"]
	if slot_idx >= inv.size():
		return
	var gtype := String(inv[slot_idx])
	AudioManager.play_ui_click()
	if _armed_gadget == gtype:
		_armed_gadget = ""
	else:
		_armed_gadget = gtype
		_selected_token_id = -1
	_refresh_hud()
	_update_selection_visuals()


func _unhandled_input(event: InputEvent) -> void:
	if _is_animating or state.phase == MatchState.TurnPhase.MATCH_OVER:
		return
	var seat := state.get_current_seat()
	if bool(state.players[seat]["is_bot"]):
		return

	var tap_pos := Vector2(-1, -1)
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		tap_pos = event.position
	elif event is InputEventScreenTouch and event.pressed:
		tap_pos = event.position
	else:
		return

	if not _armed_gadget.is_empty():
		_handle_gadget_tap(tap_pos)
	elif state.phase == MatchState.TurnPhase.AWAITING_MOVE:
		_handle_move_tap(tap_pos)


func _pick_radius_px() -> float:
	return get_viewport().get_visible_rect().size.x * 0.06


func _screen_dist(screen_pos: Vector2, world_pos: Vector3) -> float:
	var cam := stage_rig.camera
	if cam.is_position_behind(world_pos):
		return INF
	return cam.unproject_position(world_pos).distance_to(screen_pos)


func _handle_gadget_tap(screen_pos: Vector2) -> void:
	var legal_g := engine.get_legal_gadget_actions(state)
	var best_action: Dictionary = {}
	var best_dist := _pick_radius_px()
	for act in legal_g:
		if String(act["gadget"]) != _armed_gadget:
			continue
		var sid := int(act["target_space_id"])
		var pos := board_3d.get_token_surface_pos(sid, state.get_current_seat(), 0) + Vector3(0, 0.3, 0)
		var d := _screen_dist(screen_pos, pos)
		if d < best_dist:
			best_dist = d
			best_action = act
	if not best_action.is_empty():
		_execute_gadget(best_action)
	else:
		_armed_gadget = ""
		_refresh_hud()
		_update_selection_visuals()


func _handle_move_tap(screen_pos: Vector2) -> void:
	var legal := engine.get_legal_moves(state)
	if legal.is_empty():
		return
	var radius := _pick_radius_px()

	# 1. Tapping a highlighted destination of the selected token
	if _selected_token_id != -1:
		var best_move_idx := -1
		var best_dist := radius
		for i in range(legal.size()):
			var mv: Dictionary = legal[i]
			if int(mv["token_id"]) != _selected_token_id:
				continue
			var dest_pos := board_3d.get_token_surface_pos(int(mv["destination"]), state.get_current_seat(), 0)
			var d := _screen_dist(screen_pos, dest_pos)
			if d < best_dist:
				best_dist = d
				best_move_idx = i
		if best_move_idx != -1:
			# Royal Vault with several rivals: one legal move per possible victim -> let the player pick.
			var variants: Array[int] = []
			for i in range(legal.size()):
				if int(legal[i]["token_id"]) == _selected_token_id and int(legal[i]["destination"]) == int(legal[best_move_idx]["destination"]):
					variants.append(i)
			if variants.size() > 1:
				_show_capture_chooser(variants, legal)
			else:
				_execute_move(best_move_idx)
			return

	# 2. Tapping a movable token (its body, not just its feet)
	var tapped_tid := -1
	var closest := radius * 1.1
	for mv in legal:
		var tid := int(mv["token_id"])
		var tok_node: ThiefToken3D = _token_nodes[tid]
		var d := minf(_screen_dist(screen_pos, tok_node.global_position + Vector3(0, 0.45, 0)),
			_screen_dist(screen_pos, tok_node.global_position))
		if d < closest:
			closest = d
			tapped_tid = tid

	if tapped_tid != -1:
		var moves_for_token: Array[int] = []
		for i in range(legal.size()):
			if int(legal[i]["token_id"]) == tapped_tid:
				moves_for_token.append(i)
		if moves_for_token.size() == 1:
			_execute_move(moves_for_token[0])
		else:
			AudioManager.play_ui_click()
			_selected_token_id = tapped_tid
			_update_selection_visuals()


func _on_roll_pressed() -> void:
	if _is_animating or state.phase != MatchState.TurnPhase.AWAITING_ROLL:
		return
	if bool(state.players[state.get_current_seat()]["is_bot"]):
		return
	_armed_gadget = ""
	_execute_roll()


# ------------------------------------------------------------------------------
# Actions
# ------------------------------------------------------------------------------

func _execute_gadget(action: Dictionary) -> void:
	_is_animating = true
	_armed_gadget = ""
	board_3d.set_highlighted_destinations([])
	var events := engine.apply_gadget(state, action)
	await _play_events(events)
	_after_action()


func _execute_roll() -> void:
	_is_animating = true
	_selected_token_id = -1
	_roll_btn.disabled = true
	var events := engine.roll_dice(state)
	await _play_events(events)
	_after_action()


func _execute_move(move_index: int) -> void:
	_is_animating = true
	_selected_token_id = -1
	_armed_gadget = ""
	board_3d.set_highlighted_destinations([])
	_clear_token_selectables()
	var events := engine.apply_move(state, move_index)
	await _play_events(events)
	_after_action()


func _after_action() -> void:
	_is_animating = false
	_sync_board_and_tokens_instant()
	_refresh_hud()
	_update_selection_visuals()
	_check_bot_turn()


func _seat_name(seat: int) -> String:
	return String(state.players[seat]["name"]).to_upper()


func _play_events(events: Array[Dictionary]) -> void:
	for ev in events:
		var etype := String(ev.get("type", ""))
		match etype:
			"DICE_ROLLED":
				var val := int(ev["value"])
				AudioManager.play_dice_six() if val == 6 else AudioManager.play_dice_roll()
				_roll_btn.text = "..."
				await dice_3d.animate_roll(val)
				_roll_btn.text = str(val)
				if bool(ev.get("forfeited", false)):
					_set_status("Three 6s in a row! Turn forfeited.")
					await get_tree().create_timer(0.6).timeout
			"TOKEN_DEPLOYED":
				AudioManager.play_deploy()
				var tok: ThiefToken3D = _token_nodes[int(ev["token_id"])]
				var target_pos := board_3d.get_token_surface_pos(int(ev["destination"]), int(ev["seat"]), int(ev["slot"]))
				await tok.animate_hop_path([target_pos], 0.22)
			"TOKEN_MOVED":
				var tok: ThiefToken3D = _token_nodes[int(ev["token_id"])]
				var seat := int(ev["seat"])
				var pts: Array[Vector3] = []
				for sid in ev["path"]:
					pts.append(board_3d.get_token_surface_pos(int(sid), seat, 0))
				await tok.animate_hop_path(pts, 0.13)
			"LOOT_BANKED":
				AudioManager.play_vault_bank()
				var tok: ThiefToken3D = _token_nodes[int(ev["token_id"])]
				tok.sync_status([], false, false)
				var bpos := board_3d.get_token_surface_pos(int(ev["space_id"]), int(ev["seat"]), 0)
				VFX3D.spawn_coin_burst(board_root, bpos)
				VFX3D.spawn_floating_text(board_root, bpos, "+%d BANKED" % int(ev["coins"]), Color("#7CFF9B"))
				_show_toast("VAULT +%d" % int(ev["coins"]), Color("#7CFF9B"))
				_bump_card(int(ev["seat"]))
				_refresh_hud()
				await get_tree().create_timer(0.45).timeout
			"TREASURE_PICKED":
				AudioManager.play_loot_pickup()
				var value := 0
				for it in ev["items"]:
					value += engine.get_treasure_value(String(it))
				var ppos := board_3d.get_token_surface_pos(int(ev["space_id"]), int(ev["seat"]), 0)
				VFX3D.spawn_floating_text(board_root, ppos, "+%d" % value)
				var t: Dictionary = state.tokens_by_id[int(ev["token_id"])]
				(_token_nodes[int(ev["token_id"])] as ThiefToken3D).sync_status(t["carried_loot"], bool(t["shielded"]), bool(t["smoked_until_owner_turn"]))
				board_3d.sync_board_items(state)
				_refresh_hud()
				await get_tree().create_timer(0.25).timeout
			"GADGET_PICKED":
				AudioManager.play_loot_pickup()
				var gpos := board_3d.get_token_surface_pos(int(ev["space_id"]), int(ev["seat"]), 0)
				VFX3D.spawn_floating_text(board_root, gpos, String(GADGET_NAMES.get(String(ev["gadget"]), "GADGET")), Color("#7FE7FF"))
				board_3d.sync_board_items(state)
			"LOOT_DROPPED":
				var dpos := board_3d.get_token_surface_pos(int(ev["space_id"]), 0, 0)
				VFX3D.spawn_floating_text(board_root, dpos, "LOOT DROPPED", Color("#FFB347"))
				board_3d.sync_board_items(state)
			"BLASTER_FIRED":
				AudioManager.play_blaster()
				var src_tok: ThiefToken3D = _token_nodes.get(int(ev["source_token_id"]), null)
				var dst_tok: ThiefToken3D = _token_nodes.get(int(ev["target_token_id"]), null)
				if src_tok != null and dst_tok != null:
					VFX3D.spawn_blaster_beam(board_root, src_tok.position, dst_tok.position)
				stage_rig.shake(0.24, 0.20)
				await get_tree().create_timer(0.2).timeout
			"SHIELD_ACTIVATED", "SHIELD_BLOCKED":
				AudioManager.play_shield()
				if etype == "SHIELD_BLOCKED":
					var spos := board_3d.get_token_surface_pos(int(ev["space_id"]), int(ev["seat"]), 0)
					VFX3D.spawn_shield_shatter(board_root, spos)
					_show_toast("SHIELD BLOCKED!", Color("#7FE7FF"))
					await get_tree().create_timer(0.35).timeout
			"SMOKE_ACTIVATED":
				AudioManager.play_smoke()
			"DYNAMITE_PLACED":
				AudioManager.play_ui_click()
				board_3d.sync_board_items(state)
			"DYNAMITE_DETONATED":
				AudioManager.play_dynamite()
				var xpos := board_3d.get_token_surface_pos(int(ev["space_id"]), 0, 0)
				VFX3D.spawn_explosion(board_root, xpos)
				stage_rig.shake(0.34, 0.28)
				await get_tree().create_timer(0.25).timeout
			"TOKEN_ELIMINATED":
				AudioManager.play_capture()
				stage_rig.shake(0.26, 0.22)
				var vtok: ThiefToken3D = _token_nodes[int(ev["victim_token_id"])]
				await vtok.animate_eliminate()
			"PLAYER_ELIMINATED":
				_show_toast("%s CREW OUT!" % _seat_name(int(ev["seat"])), UIStyle.CRIMSON)
				await get_tree().create_timer(0.5).timeout
			"UPKEEP_PENALTY":
				_show_toast("%s HIDEOUT UPKEEP -%d" % [_seat_name(int(ev["seat"])), int(ev["coins_lost"])], Color("#FFB347"))
				await get_tree().create_timer(0.5).timeout
			"GRAND_HEIST_ANNOUNCED":
				AudioManager.play_grand_heist()
				_show_toast("GRAND HEIST IN %d ROUNDS!" % maxi(1, int(ev.get("rounds_left", 2))))
				await get_tree().create_timer(0.6).timeout
			"GRAND_HEIST_OPENED":
				AudioManager.play_grand_heist()
				stage_rig.shake(0.28, 0.30)
				board_3d.sync_board_items(state)
				_show_toast("ROYAL VAULT OPEN!")
				await get_tree().create_timer(0.7).timeout
			"BONUS_ROLL":
				_show_toast("BONUS ROLL!", Color("#7CFF9B"))
			"NO_LEGAL_MOVES":
				_set_status("No legal moves.")
				await get_tree().create_timer(0.5).timeout
			"MATCH_ENDED":
				AudioManager.play_victory()
				_refresh_hud()
				_show_match_over(ev)


func _bump_card(seat: int) -> void:
	if not _player_cards.has(seat):
		return
	var card: Control = _player_cards[seat]["root"]
	card.pivot_offset = card.size * 0.5
	var tw := card.create_tween()
	tw.tween_property(card, "scale", Vector2(1.12, 1.12), 0.1)
	tw.tween_property(card, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK)


func _check_bot_turn() -> void:
	if _is_animating or _paused or state.phase == MatchState.TurnPhase.MATCH_OVER:
		return
	if not bool(state.players[state.get_current_seat()]["is_bot"]):
		return
	await get_tree().create_timer(SettingsStore.bot_turn_delay).timeout
	if not is_inside_tree() or _is_animating or _paused or state.phase == MatchState.TurnPhase.MATCH_OVER:
		return
	if not bool(state.players[state.get_current_seat()]["is_bot"]):
		return
	if not state.gadget_used_this_turn:
		var g_act := BotAI.choose_gadget_action(state, engine)
		if not g_act.is_empty():
			_execute_gadget(g_act)
			return
	if state.phase == MatchState.TurnPhase.AWAITING_ROLL:
		_execute_roll()
	elif state.phase == MatchState.TurnPhase.AWAITING_MOVE:
		var idx := BotAI.choose_move_index(state, engine, _bot_rng)
		if idx != -1:
			_execute_move(idx)


# ------------------------------------------------------------------------------
# Sync
# ------------------------------------------------------------------------------

func _sync_board_and_tokens_instant() -> void:
	board_3d.sync_board_items(state)
	var by_space: Dictionary = {}
	for tid in state.tokens_by_id.keys():
		var sid := int(state.tokens_by_id[tid]["space_id"])
		if sid >= 0:
			if not by_space.has(sid):
				by_space[sid] = []
			by_space[sid].append(int(tid))

	for tid in _token_nodes.keys():
		var tok_node: ThiefToken3D = _token_nodes[tid]
		var t: Dictionary = state.tokens_by_id[tid]
		var sid := int(t["space_id"])
		if sid == BoardGraph.ELIMINATED_SPACE:
			tok_node.visible = false
			continue
		tok_node.visible = true
		tok_node.sync_status(t["carried_loot"], bool(t["shielded"]), bool(t["smoked_until_owner_turn"]))
		if sid == BoardGraph.HOME_BASE_SPACE:
			tok_node.position = board_3d.get_token_surface_pos(sid, int(t["seat"]), int(t["slot"]))
		else:
			var arr: Array = by_space[sid]
			tok_node.position = board_3d.get_token_surface_pos(sid, int(t["seat"]), int(t["slot"]), arr.find(int(tid)), arr.size())


func _clear_token_selectables() -> void:
	for tid in _token_nodes.keys():
		(_token_nodes[tid] as ThiefToken3D).set_selectable(false, false)


func _update_selection_visuals() -> void:
	_clear_token_selectables()
	board_3d.set_highlighted_destinations([])
	if state.phase == MatchState.TurnPhase.MATCH_OVER:
		return
	if bool(state.players[state.get_current_seat()]["is_bot"]):
		return

	if not _armed_gadget.is_empty():
		var targets: Array[int] = []
		for act in engine.get_legal_gadget_actions(state):
			if String(act["gadget"]) == _armed_gadget:
				var sid := int(act["target_space_id"])
				if not targets.has(sid):
					targets.append(sid)
		var gcol := Color(1.0, 0.25, 0.25) if _armed_gadget == "blaster" else (Color(1.0, 0.55, 0.12) if _armed_gadget == "dynamite" else Color(0.25, 0.88, 1.0))
		board_3d.set_highlighted_destinations(targets, gcol)
		return

	if state.phase != MatchState.TurnPhase.AWAITING_MOVE:
		return

	var legal := engine.get_legal_moves(state)
	var movable_tids: Dictionary = {}
	for mv in legal:
		movable_tids[int(mv["token_id"])] = true
	if _selected_token_id == -1 and movable_tids.size() == 1:
		_selected_token_id = int(movable_tids.keys()[0])
	for tid in movable_tids.keys():
		(_token_nodes[tid] as ThiefToken3D).set_selectable(true, int(tid) == _selected_token_id)

	var dests: Array[int] = []
	var caps: Array[int] = []
	for mv in legal:
		if _selected_token_id == -1 or int(mv["token_id"]) == _selected_token_id:
			var d := int(mv["destination"])
			if not dests.has(d):
				dests.append(d)
			if not (mv["would_capture"] as Array).is_empty() and not caps.has(d):
				caps.append(d)
	board_3d.set_highlighted_destinations(dests, Color(0.20, 1.0, 0.55), caps)


func _carried_value(seat: int) -> int:
	var total := 0
	for t in state.players[seat]["tokens"]:
		for it in t["carried_loot"]:
			total += engine.get_treasure_value(String(it))
	return total


func _refresh_hud() -> void:
	match state.grand_heist_state:
		"active":
			_banner_lbl.text = "GRAND HEIST LIVE"
		"claimed":
			_banner_lbl.text = "CROWN ON THE RUN!"
		"countdown":
			_banner_lbl.text = "GRAND HEIST SOON"
		"secured":
			_banner_lbl.text = "CROWN BANKED!"
		_:
			_banner_lbl.text = "HEIST DUEL 1v1" if state.room_size == 2 else "HEIST BATTLE ROYALE"

	var cur_seat := state.get_current_seat()
	for seat in state.active_seats:
		var p: Dictionary = state.players[seat]
		var refs: Dictionary = _player_cards[seat]
		var is_cur := seat == cur_seat and state.phase != MatchState.TurnPhase.MATCH_OVER
		UIStyle.update_crew_card(refs, {
			"banked": int(p["secured_loot"]),
			"carried": _carried_value(seat),
			"tokens": state.get_active_token_count(seat),
			"alive": bool(p["alive"]),
			"active": is_cur,
			"is_bot": bool(p["is_bot"]),
			"target": state.banked_coin_win_target,
		})

	var cur_p: Dictionary = state.players[cur_seat]
	var is_bot := bool(cur_p["is_bot"])
	var inv: Array = cur_p["gadgets"]
	var legal_g := engine.get_legal_gadget_actions(state)
	for i in range(2):
		var gbtn := _gadget_btns[i]
		if i < inv.size():
			var gtype := String(inv[i])
			var has_targets := legal_g.any(func(a: Dictionary) -> bool: return String(a["gadget"]) == gtype)
			_gadget_icons[i].texture = Icons.get_icon(gtype)
			_gadget_icons[i].modulate = Color.WHITE
			_gadget_lbls[i].text = String(GADGET_NAMES.get(gtype, gtype.to_upper()))
			gbtn.disabled = is_bot or state.gadget_used_this_turn or not has_targets or _is_animating
			UIStyle.style_button(gbtn, UIStyle.CRIMSON if _armed_gadget == gtype else Color("#3A5BA8"), false, 20)
		else:
			_gadget_icons[i].texture = null
			_gadget_lbls[i].text = "EMPTY"
			gbtn.disabled = true
			UIStyle.style_button(gbtn, Color("#24304C"), false, 20)
		if gbtn.disabled and _gadget_icons[i].texture != null:
			_gadget_icons[i].modulate = Color(1, 1, 1, 0.55)

	if state.phase == MatchState.TurnPhase.MATCH_OVER:
		_roll_btn.disabled = true
		_set_status("")
		return

	var cname := _seat_name(cur_seat)
	if not _armed_gadget.is_empty():
		_set_status("Tap a glowing target for %s" % String(GADGET_NAMES.get(_armed_gadget, "")))
		_roll_btn.disabled = true
	elif state.phase == MatchState.TurnPhase.AWAITING_ROLL:
		_set_status("%s is thinking..." % cname if is_bot else "Your turn, %s crew: roll!" % cname)
		_roll_btn.text = "ROLL"
		_roll_btn.disabled = is_bot or _is_animating
	elif state.phase == MatchState.TurnPhase.AWAITING_MOVE:
		_set_status("%s rolled %d" % [cname, state.last_dice_roll] if is_bot else "Rolled %d: tap a thief, then a glowing tile" % state.last_dice_roll)
		_roll_btn.text = str(state.last_dice_roll)
		_roll_btn.disabled = true


# ------------------------------------------------------------------------------
# Match over
# ------------------------------------------------------------------------------

func _show_match_over(ev: Dictionary) -> void:
	if _gameover_overlay != null:
		return
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.03, 0.08, 0.8)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud_layer.add_child(backdrop)
	_gameover_overlay = backdrop

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(820, 0)
	card.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#1E2944"), UIStyle.GOLD, 32, 5, 10, 36, 30))
	center.add_child(card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 18)
	card.add_child(vb)

	var is_draw := bool(ev.get("is_draw", false))
	var wseat := int(ev.get("winner_seat", -1))
	if not is_draw and wseat >= 0:
		var av := Icons.make_rect("avatar_" + String(state.players[wseat]["key"]), Vector2(220, 220))
		vb.add_child(av)

	var heading := Label.new()
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.text = "MATCH DRAW!" if is_draw else "%s CREW WINS!" % _seat_name(wseat)
	UIStyle.style_label(heading, 60, UIStyle.GOLD, 10)
	vb.add_child(heading)

	var reason := Label.new()
	reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var rstr := String(ev.get("reason", ""))
	if rstr == "banked_coins":
		reason.text = "Banked %d coins in round %d" % [state.banked_coin_win_target, state.round_number]
	elif rstr == "survival":
		reason.text = "Last crew standing in round %d" % state.round_number
	else:
		reason.text = "Round cap reached: most banked loot wins"
	UIStyle.style_label(reason, 28, UIStyle.TEXT_MUTED, 4)
	vb.add_child(reason)

	# Final standings: banked coins per crew
	var seats_sorted := state.active_seats.duplicate()
	seats_sorted.sort_custom(func(a: int, b: int) -> bool: return _standing_key(a) > _standing_key(b))
	for s in seats_sorted:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		row.add_child(Icons.make_rect("avatar_" + String(state.players[s]["key"]), Vector2(64, 64)))
		var nm := Label.new()
		nm.text = _seat_name(s) + ("" if bool(state.players[s]["alive"]) else "  (OUT)")
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UIStyle.style_label(nm, 30, Color(String(state.players[s]["color_hex"])).lightened(0.25), 5)
		row.add_child(nm)
		row.add_child(Icons.make_rect("coin", Vector2(44, 44)))
		var val := Label.new()
		val.text = str(int(state.players[s]["secured_loot"]))
		UIStyle.style_label(val, 32, UIStyle.TEXT_PRIMARY, 5)
		row.add_child(val)
		vb.add_child(row)

	var replay_btn := Button.new()
	replay_btn.text = "PLAY AGAIN"
	replay_btn.custom_minimum_size = Vector2(0, 110)
	replay_btn.add_theme_font_size_override("font_size", 40)
	UIStyle.style_button(replay_btn, UIStyle.GOLD, true, 24)
	replay_btn.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		get_tree().reload_current_scene()
	)
	vb.add_child(replay_btn)

	var menu_btn := Button.new()
	menu_btn.text = "MAIN MENU"
	menu_btn.custom_minimum_size = Vector2(0, 90)
	menu_btn.add_theme_font_size_override("font_size", 32)
	UIStyle.style_button(menu_btn, UIStyle.COBALT, false, 22)
	menu_btn.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		AppRouter.go_to_main_menu()
	)
	vb.add_child(menu_btn)


func _standing_key(seat: int) -> Vector3i:
	## Same ordering as the round-cap tie-breakers: banked, active tokens, total collected.
	var p: Dictionary = state.players[seat]
	return Vector3i(int(p["secured_loot"]), state.get_active_token_count(seat), int(p["total_collected"]))


# ------------------------------------------------------------------------------
# Pause menu + Android back button
# ------------------------------------------------------------------------------

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if _gameover_overlay != null:
			AppRouter.go_to_main_menu()
		elif _paused:
			_hide_pause_menu()
		else:
			_show_pause_menu()


func _show_pause_menu() -> void:
	if _pause_overlay != null or _gameover_overlay != null:
		return
	_paused = true
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.03, 0.08, 0.78)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud_layer.add_child(backdrop)
	_pause_overlay = backdrop

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(760, 0)
	card.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#1E2944"), UIStyle.GOLD, 32, 5, 10, 36, 30))
	center.add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 20)
	card.add_child(vb)

	var heading := Label.new()
	heading.text = "PAUSED"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_label(heading, 60, UIStyle.GOLD, 10)
	vb.add_child(heading)

	var sfx := Button.new()
	sfx.custom_minimum_size = Vector2(0, 90)
	sfx.add_theme_font_size_override("font_size", 32)
	var paint_sfx := func() -> void:
		sfx.text = "SOUND: ON" if SettingsStore.sfx_enabled else "SOUND: OFF"
		UIStyle.style_button(sfx, UIStyle.EMERALD if SettingsStore.sfx_enabled else Color("#3A4560"), false, 22)
	paint_sfx.call()
	sfx.pressed.connect(func() -> void:
		SettingsStore.sfx_enabled = not SettingsStore.sfx_enabled
		SettingsStore.save_settings()
		paint_sfx.call()
		AudioManager.play_ui_click()
	)
	vb.add_child(sfx)

	var resume := Button.new()
	resume.text = "RESUME"
	resume.custom_minimum_size = Vector2(0, 110)
	resume.add_theme_font_size_override("font_size", 40)
	UIStyle.style_button(resume, UIStyle.GOLD, true, 24)
	resume.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_hide_pause_menu()
	)
	vb.add_child(resume)

	var quit := Button.new()
	quit.text = "QUIT MATCH"
	quit.custom_minimum_size = Vector2(0, 90)
	quit.add_theme_font_size_override("font_size", 32)
	UIStyle.style_button(quit, UIStyle.CRIMSON, false, 22)
	quit.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		if quit.has_meta("armed"):
			AppRouter.go_to_main_menu()
		else:
			# Two-step quit: a stray tap never throws a match away.
			quit.set_meta("armed", true)
			quit.text = "TAP AGAIN TO LEAVE (MATCH IS LOST)"
			quit.add_theme_font_size_override("font_size", 26)
	)
	vb.add_child(quit)


func _hide_pause_menu() -> void:
	if _pause_overlay != null:
		_pause_overlay.queue_free()
		_pause_overlay = null
	_paused = false
	if _sfx_btn != null:
		_sfx_btn.text = "🔊" if SettingsStore.sfx_enabled else "🔇"
	_refresh_hud()
	_check_bot_turn()


# ------------------------------------------------------------------------------
# Royal Vault capture choice (ruleset 1.2.0: one rival at most, attacker picks)
# ------------------------------------------------------------------------------

func _show_capture_chooser(move_indices: Array[int], legal: Array[Dictionary]) -> void:
	if _pause_overlay != null:
		return
	_paused = true
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.03, 0.08, 0.72)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud_layer.add_child(backdrop)
	_pause_overlay = backdrop

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(820, 0)
	card.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#1E2944"), UIStyle.GOLD, 32, 5, 10, 36, 30))
	center.add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 18)
	card.add_child(vb)

	var heading := Label.new()
	heading.text = "ROYAL VAULT CLASH"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_label(heading, 52, UIStyle.GOLD, 10)
	vb.add_child(heading)
	var sub := Label.new()
	sub.text = "Only one rival can be taken out here. Pick your target:"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UIStyle.style_label(sub, 28, UIStyle.TEXT_PRIMARY, 5)
	vb.add_child(sub)

	for idx in move_indices:
		var victim_id := int((legal[idx]["would_capture"] as Array)[0])
		var victim: Dictionary = state.tokens_by_id[victim_id]
		var vseat := int(victim["seat"])
		var loot := 0
		for it in victim["carried_loot"]:
			loot += engine.get_treasure_value(String(it))
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 110)
		btn.add_theme_font_size_override("font_size", 32)
		btn.text = "%s THIEF   %s" % [_seat_name(vseat), ("carrying %d" % loot) if loot > 0 else "no loot"]
		btn.icon = Icons.avatar(String(state.players[vseat]["key"]))
		btn.add_theme_constant_override("icon_max_width", 84)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		UIStyle.style_button(btn, Color(String(state.players[vseat]["color_hex"])).darkened(0.25), false, 22)
		btn.pressed.connect(func() -> void:
			AudioManager.play_ui_click()
			_close_chooser()
			_execute_move(idx)
		)
		vb.add_child(btn)

	var cancel := Button.new()
	cancel.text = "CANCEL"
	cancel.custom_minimum_size = Vector2(0, 80)
	cancel.add_theme_font_size_override("font_size", 28)
	UIStyle.style_button(cancel, Color("#3A4560"), false, 20)
	cancel.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_close_chooser()
	)
	vb.add_child(cancel)


func _close_chooser() -> void:
	if _pause_overlay != null:
		_pause_overlay.queue_free()
		_pause_overlay = null
	_paused = false
