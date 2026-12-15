extends Node3D

## Match screen. The board fills the screen; everything else fits around or inside it:
## - StageRig frames the board in whatever area the HUD leaves free, at any aspect ratio
## - the view is turned so the (first) human's home is at the bottom of the screen
## - crew cards sit inside the four homes on the board
## - portrait: title strip on top, action tray below; landscape: one action column on the right

const GADGET_NAMES := {
	"blaster": "BLASTER",
	"dynamite": "DYNAMITE",
	"smoke_bomb": "SMOKE",
	"shield": "SHIELD",
}
const GADGET_HINTS := {
	"blaster": "Blaster: tap a rival within 3 tiles",
	"dynamite": "Dynamite: tap a tile to trap it",
	"smoke_bomb": "Smoke: tap a thief to hide from Blasters",
	"shield": "Shield: tap a thief to block one hit",
}
const PORTRAIT_TOP := 124.0
const PORTRAIT_BOTTOM := 262.0
const LANDSCAPE_COLUMN := 372.0
## Once every human is out, the bots play the match out at this speed.
const SPECTATE_SPEED := 3.0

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
var _overlay_layer: CanvasLayer   # pause / results; survives a HUD rebuild on rotation
var _frame: Control
var _fx_root: Control
var _world_die: Dice3D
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
var _human_seats: Array[int] = []
var _announced_turn := ""

var base_speed := 1.0                 # raised by the automated play test
var mode := "casual"                  # casual | master | weekly | tutorial | online
var _online := false
var _tutorial: TutorialDirector = null
var _looks: Dictionary = {}           # seat -> {"outfit", "dice"}
var _personas: Dictionary = {}        # bot seat -> BotAI persona id
var _emotes: EmoteBar
var _stats := {"banked": 0, "captures": 0, "crowns": 0, "gadgets": 0, "pickups": 0, "won": 0}
var _closed_for := -1                 # Master Heist: whose closed lanes the board shows
var _last_record: Dictionary = {}     # the latest action, kept for the results replay
var _best_bank: Dictionary = {}       # seat -> {"coins", "record"}
var _replaying := false
var _in_moment := false
var _spectating := false
var _net_queue: Array[Dictionary] = []
var _net_busy := false
var _turn_deadline := 0.0             # online: seconds left for the current player


func _ready() -> void:
	_bot_rng.randomize()
	AudioManager.play_music("match")
	var cfg: Dictionary = AppRouter.match_config
	mode = String(cfg.get("mode", "casual"))
	_online = mode == "online"
	engine = RulesEngine.create_default(int(cfg.get("seed", 0)))
	engine.override_rules(cfg.get("overrides", {}))
	if _online:
		state = MatchState.from_dict(NetClient.match_info["state"])
		_turn_deadline = float(NetClient.match_info.get("turn_seconds", 0.0))
		_human_seats.append(NetClient.my_seat)
	else:
		var humans: Array[int] = []
		for h in cfg.get("human_seats", [0]):
			humans.append(int(h))
		if mode == "tutorial":
			_tutorial = TutorialDirector.new()
			_tutorial.scene = self
			humans = [0]
			state = _tutorial.prepare(engine, String(cfg.get("lesson", "first")))
		else:
			state = engine.create_match(int(cfg.get("room_size", 4)), humans)
		for s in state.active_seats:
			if humans.has(s):
				_human_seats.append(s)
	Board3DBuilder.treasure_values = engine.ruleset["treasure_values"]
	_pick_looks()

	Board3DBuilder.view_yaw = _wanted_view_yaw()
	_setup_stage_and_board()
	_overlay_layer = CanvasLayer.new()
	_overlay_layer.layer = 5
	add_child(_overlay_layer)
	_setup_2d_hud()
	get_viewport().size_changed.connect(_queue_relayout)
	_sync_board_and_tokens_instant()
	_refresh_hud()
	_update_selection_visuals()
	if _online:
		NetClient.match_updated.connect(_on_net_update)
		NetClient.match_synced.connect(_on_net_sync)
		NetClient.emote_received.connect(func(seat: int, id: int) -> void: _emotes.show_emote(seat, id))
		NetClient.status_changed.connect(_on_net_status)
		NetClient.match_lost.connect(_on_match_lost)
	_open_play.call_deferred()


## Nobody moves until the loading doors are out of the way.
func _open_play() -> void:
	if AppRouter.is_covered():
		await AppRouter.doors_opened
		if not is_inside_tree():
			return
	if _tutorial != null:
		add_child(_tutorial)
		_tutorial.begin()
	_check_bot_turn()


func _exit_tree() -> void:
	Engine.time_scale = 1.0


## Everyone's hat and die. Bots wear something random; online players bring their own.
func _pick_looks() -> void:
	var habits: Array = BotAI.PERSONAS.keys()
	habits.shuffle()
	for seat in state.active_seats:
		if _online:
			_looks[seat] = NetClient.looks_of(seat)
		elif _human_seats.size() == 1 and seat == _human_seats[0]:
			_looks[seat] = {"outfit": ProfileStore.equipped_id("outfit"), "dice": ProfileStore.equipped_id("dice")}
		elif bool(state.players[seat]["is_bot"]) and mode != "tutorial":
			_looks[seat] = {"outfit": Cosmetics.random_outfit(), "dice": "ivory"}
			if not habits.is_empty():
				_personas[seat] = habits.pop_back()
		else:
			_looks[seat] = {"outfit": "", "dice": "ivory"}


## True when the player at this screen decides what happens next.
func _my_turn() -> bool:
	return _human_seats.has(state.get_current_seat())


func _player_label(seat: int) -> String:
	if _online:
		return tr("YOU") if seat == NetClient.my_seat else NetClient.name_of(seat).left(9)
	if bool(state.players[seat]["is_bot"]):
		return String(BotAI.PERSONAS[_personas[seat]]["name"]).get_slice(" ", 1).to_upper() if _personas.has(seat) else tr("BOT")
	return tr("YOU") if _human_seats.size() == 1 else "P%d" % (_human_seats.find(seat) + 1)


func _process(delta: float) -> void:
	if state != null and state.phase != MatchState.TurnPhase.MATCH_OVER and not _paused:
		_elapsed_seconds += delta / Engine.time_scale
		if _timer_lbl != null:
			var mins := int(_elapsed_seconds) / 60
			var secs := int(_elapsed_seconds) % 60
			_timer_lbl.text = (tr("ROUND %d/%d") + "   %02d:%02d%s") % [mini(state.round_number, state.max_rounds), state.max_rounds,
				mins, secs, "   x%d" % engine.get_bank_multiplier(state) if engine.get_bank_multiplier(state) > 1 else ""]
		if _online and _turn_deadline > 0.0:
			_turn_deadline = maxf(0.0, _turn_deadline - delta / Engine.time_scale)
			if _my_turn() and not _is_animating and _turn_deadline < 10.0:
				_set_status(tr("%d seconds left!") % ceili(_turn_deadline))


# ------------------------------------------------------------------------------
# Scene setup
# ------------------------------------------------------------------------------

func _setup_stage_and_board() -> void:
	stage_rig = StageRig.new()
	stage_rig.name = "StageRig"
	add_child(stage_rig)
	var tuner := QualityTuner.new()
	tuner.key_light = stage_rig.get_node("KeyLight")
	tuner.environment = stage_rig.environment
	add_child(tuner)

	board_root = Node3D.new()
	board_root.name = "BoardRoot"
	add_child(board_root)

	board_3d = Board3DBuilder.new()
	board_3d.name = "Board3D"
	board_root.add_child(board_3d)
	board_3d.theme = Cosmetics.find("theme", ProfileStore.equipped_id("theme"))
	board_3d.build_board(engine.graph, state.active_seats)

	tokens_container = Node3D.new()
	tokens_container.name = "TokensContainer"
	board_root.add_child(tokens_container)

	for seat in state.active_seats:
		var col := Color(String(engine.graph.get_seat(seat)["color_hex"]))
		for t in state.players[seat]["tokens"]:
			var tid := int(t["id"])
			var tok_node := ThiefToken3D.new()
			tok_node.setup(tid, seat, col, String(_looks[seat].get("outfit", "")))
			tokens_container.add_child(tok_node)
			_token_nodes[tid] = tok_node

	_world_die = Dice3D.new()
	_world_die.scale = Vector3.ONE * 1.25
	_world_die.visible = false
	board_root.add_child(_world_die)


func _is_landscape() -> bool:
	var v := get_viewport().get_visible_rect().size
	return v.x > v.y


## Turns the board so the first human's home is at the bottom, next to the player's thumbs.
## The long axis of the board always follows the long axis of the screen.
func _wanted_view_yaw() -> float:
	var seat: int = _human_seats[0] if not _human_seats.is_empty() else 2
	var home: Array = engine.graph.get_seat(seat)["base_center"]
	if _is_landscape():
		return PI * 0.5 if float(home[0]) > 0.0 else -PI * 0.5
	return 0.0 if float(home[1]) > 0.0 else PI


var _relayout_queued := false


func _queue_relayout() -> void:
	if _relayout_queued:
		return
	_relayout_queued = true
	_relayout.call_deferred()


## Window resized or phone rotated: rebuild the HUD for the new shape and re-frame the board.
func _relayout() -> void:
	_relayout_queued = false
	if not is_inside_tree():
		return
	board_3d.set_view_yaw(_wanted_view_yaw())
	for tid in _token_nodes.keys():
		(_token_nodes[tid] as ThiefToken3D).face_view()
	_hud_layer.free()
	_setup_2d_hud()
	if not _is_animating:
		_sync_board_and_tokens_instant()
		_update_selection_visuals()
	_refresh_hud()


func _setup_2d_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "HUDLayer"
	add_child(_hud_layer)
	_player_cards.clear()

	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(root)

	_add_edge_shade(root, true, 170.0)
	if not _is_landscape():
		_add_edge_shade(root, false, 380.0)

	# Cards go in first so banners and toasts draw above them.
	for seat in state.active_seats:
		var sd := engine.graph.get_seat(seat)
		var card := UIStyle.make_crew_card(String(sd["key"]), Color(String(sd["color_hex"])), _is_landscape())
		root.add_child(card)
		_player_cards[seat] = card.get_meta("refs")

	var safe := SafeAreaContainer.new()
	safe.base_margin_left = 18
	safe.base_margin_right = 18
	safe.base_margin_top = 14
	safe.base_margin_bottom = 18
	safe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	safe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(safe)
	_frame = Control.new()
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe.add_child(_frame)

	if _is_landscape():
		_build_landscape_column(_frame)
	else:
		_build_portrait_bars(_frame)
	_build_toasts(_frame)

	_emotes = EmoteBar.new()
	root.add_child(_emotes)
	_emotes.setup(_frame, _is_landscape(), _player_cards, mode != "tutorial")
	_emotes.chosen.connect(_on_emote_chosen)

	_fx_root = Control.new()
	_fx_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fx_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_fx_root)
	_frame_board(safe)


## Darkens the floor behind the title strip and the action tray so they stay readable.
func _add_edge_shade(parent: Control, at_top: bool, height: float) -> void:
	var shade := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(0.03, 0.04, 0.1, 0.9 if at_top else 0.0))
	grad.set_color(1, Color(0.03, 0.04, 0.1, 0.0 if at_top else 0.95))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.width = 4
	gt.height = 64
	gt.fill_to = Vector2(0, 1)
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_TOP_WIDE if at_top else Control.PRESET_BOTTOM_WIDE)
	shade.offset_top = 0.0 if at_top else -height
	shade.offset_bottom = height if at_top else 0.0
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(shade)


func _frame_board(safe: SafeAreaContainer) -> void:
	var view := get_viewport().get_visible_rect().size
	var left := float(safe.get_theme_constant("margin_left"))
	var top := float(safe.get_theme_constant("margin_top"))
	var right := float(safe.get_theme_constant("margin_right"))
	var bottom := float(safe.get_theme_constant("margin_bottom"))
	var area: Rect2
	if _is_landscape():
		area = Rect2(left - 8.0 + (LANDSCAPE_COLUMN + 12.0 if SettingsStore.left_handed else 0.0), 10.0, view.x - left - right - LANDSCAPE_COLUMN - 12.0, view.y - 20.0)
	else:
		# The board may touch the side edges of the screen; only notches push it inwards.
		area = Rect2(left - 14.0, top + PORTRAIT_TOP, view.x - left - right + 28.0, view.y - top - bottom - PORTRAIT_TOP - PORTRAIT_BOTTOM)
	board_3d.show_floor_dressing(view.y / view.x > 1.95)
	stage_rig.frame_board(board_3d.get_frame_points(), area, Board3DBuilder.view_yaw)

	for seat in _player_cards.keys():
		var box := Rect2()
		var first := true
		for p in board_3d.get_card_corners(int(seat)):
			var sp := stage_rig.camera.unproject_position(p)
			box = Rect2(sp, Vector2.ZERO) if first else box.expand(sp)
			first = false
		var card: Control = _player_cards[seat]["root"]
		var design := UIStyle.CARD_TALL if _is_landscape() else UIStyle.CARD_WIDE
		var fit := minf(box.size.x * 0.94 / design.x, box.size.y * 0.96 / design.y)
		card.scale = Vector2.ONE * fit
		card.position = box.get_center() - design * fit * 0.5


func _build_portrait_bars(frame: Control) -> void:
	var top := HBoxContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.add_theme_constant_override("separation", 10)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(top)
	top.add_child(_make_menu_button())
	var title := _make_title_block(38, 24)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	top.add_child(_make_sound_button())

	var tray := HBoxContainer.new()
	tray.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	tray.offset_top = -172
	tray.add_theme_constant_override("separation", 14)
	tray.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(tray)
	tray.add_child(_make_gadget_row(Vector2(136, 152)))
	_make_roll_button()
	_roll_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roll_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_roll_btn.custom_minimum_size = Vector2(0, 148)
	tray.add_child(_roll_btn)
	tray.add_child(_make_die_view(168))
	if SettingsStore.left_handed:
		for i in range(tray.get_child_count()):
			tray.move_child(tray.get_child(-1), i)

	# The teacher's card sits where the title bar would be.
	top.visible = _tutorial == null

	_make_status_pill()
	_status_pill.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_status_pill.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_status_pill.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_status_pill.offset_top = -184
	_status_pill.offset_bottom = -184
	frame.add_child(_status_pill)


func _build_landscape_column(frame: Control) -> void:
	var col := VBoxContainer.new()
	var lefty := SettingsStore.left_handed
	col.set_anchors_preset(Control.PRESET_LEFT_WIDE if lefty else Control.PRESET_RIGHT_WIDE)
	col.offset_left = 0.0 if lefty else -LANDSCAPE_COLUMN
	col.offset_right = LANDSCAPE_COLUMN if lefty else 0.0
	col.grow_horizontal = Control.GROW_DIRECTION_END if lefty else Control.GROW_DIRECTION_BEGIN
	col.add_theme_constant_override("separation", 16)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(col)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 12)
	buttons.add_child(_make_sound_button())
	buttons.add_child(_make_menu_button())
	col.add_child(buttons)
	col.add_child(_make_title_block(26, 24))

	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(gap)
	_make_status_pill()
	_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_lbl.custom_minimum_size = Vector2(LANDSCAPE_COLUMN - 70.0, 0)
	col.add_child(_status_pill)
	var die := _make_die_view(230)
	die.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(die)
	_make_roll_button()
	_roll_btn.custom_minimum_size = Vector2(0, 140)
	col.add_child(_roll_btn)
	col.add_child(_make_gadget_row(Vector2(148, 152)))


func _make_menu_button() -> Button:
	var b := UIStyle.make_icon_button("ui_gear")
	b.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	b.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_show_pause_menu()
	)
	return b


func _make_sound_button() -> Button:
	var b := UIStyle.make_icon_button("ui_sound_on")
	b.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	UIStyle.set_sound_icon(b)
	b.pressed.connect(func() -> void:
		SettingsStore.set_all_sound(not SettingsStore.sfx_enabled)
		UIStyle.set_sound_icon(b)
		AudioManager.play_ui_click()
	)
	_sfx_btn = b
	return b


func _make_title_block(title_size: int, info_size: int) -> Control:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", -4)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ribbon := UIStyle.make_ribbon("", title_size)
	ribbon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vb.add_child(ribbon)
	_banner_lbl = ribbon.get_meta("label") as Label
	var pill := PanelContainer.new()
	pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color(0.06, 0.08, 0.18, 0.95), Color(0.36, 0.44, 0.7), 14, 2, 2, 20, 3))
	vb.add_child(pill)
	_timer_lbl = Label.new()
	UIStyle.style_label(_timer_lbl, info_size, UIStyle.TEXT_PRIMARY, 5)
	pill.add_child(_timer_lbl)
	return vb


func _make_roll_button() -> void:
	_roll_btn = Button.new()
	_roll_btn.text = "ROLL"
	_roll_btn.add_theme_font_size_override("font_size", 68)
	UIStyle.style_button(_roll_btn, UIStyle.GOLD, true, 32)
	for st_name in ["normal", "hover", "pressed"]:
		var sb := _roll_btn.get_theme_stylebox(st_name) as StyleBoxFlat
		sb.border_color = Color("#A85C08")
		sb.border_width_bottom = 12
		sb.shadow_color = Color(1.0, 0.72, 0.16, 0.30)
		sb.shadow_size = 20
		sb.shadow_offset = Vector2(0, 4)
	_roll_btn.add_theme_color_override("font_color", Color.WHITE)
	_roll_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	_roll_btn.add_theme_color_override("font_pressed_color", Color("#FFF2CC"))
	_roll_btn.add_theme_color_override("font_outline_color", Color("#7A3F04"))
	_roll_btn.add_theme_constant_override("outline_size", 16)
	UIStyle.add_gloss(_roll_btn, 32.0, true)
	var idle := UIStyle.make_panel_style(Color("#1A244A"), Color("#2E3E72"), 32, 3, 8)
	_roll_btn.add_theme_stylebox_override("disabled", idle)
	_roll_btn.add_theme_color_override("font_disabled_color", Color("#8FA2D6"))
	_roll_btn.pressed.connect(_on_roll_pressed)


func _make_gadget_row(btn_size: Vector2) -> Control:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_theme_constant_override("separation", 10)
	_gadget_btns.clear()
	_gadget_icons.clear()
	_gadget_lbls.clear()
	for slot_idx in range(2):
		var gbtn := Button.new()
		gbtn.custom_minimum_size = btn_size
		UIStyle.style_button(gbtn, Color("#1D2A54"), false, 24)
		for st_name in ["normal", "hover", "pressed"]:
			var gsb := gbtn.get_theme_stylebox(st_name) as StyleBoxFlat
			gsb.border_color = Color("#465FA0")
			gsb.set_border_width_all(3)
			gsb.border_width_bottom = 8
		gbtn.pressed.connect(_on_gadget_slot_pressed.bind(slot_idx))
		row.add_child(gbtn)
		var icon := Icons.make_rect("", Vector2(98, 98))
		icon.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		icon.offset_left = -49
		icon.offset_right = 49
		icon.offset_top = 8
		icon.offset_bottom = 106
		gbtn.add_child(icon)
		var lbl := Label.new()
		lbl.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		lbl.offset_top = -46
		lbl.offset_bottom = -14
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		UIStyle.style_label(lbl, 22, UIStyle.TEXT_PRIMARY, 6)
		gbtn.add_child(lbl)
		_gadget_btns.append(gbtn)
		_gadget_icons.append(icon)
		_gadget_lbls.append(lbl)
	return row


## Docked 3D die in its own little world. Tapping it rolls, like the ROLL button.
## The view is drawn exactly like the board (2x smoothing, glow, solid background). Any other
## setup makes a phone prepare every material of the match a second time.
func _make_die_view(px: int) -> Control:
	var tile := PanelContainer.new()
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := Color("#151F42")
	var frame := UIStyle.make_panel_style(back, Color("#465FA0"), 30, 4, 8, 8, 8)
	frame.content_margin_bottom = 12
	tile.add_theme_stylebox_override("panel", frame)
	px -= 20
	var dice_box := SubViewportContainer.new()
	dice_box.custom_minimum_size = Vector2(px, px)
	dice_box.stretch = true
	dice_box.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_on_roll_pressed()
	)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_2X
	vp.size = Vector2i(px, px)
	dice_box.add_child(vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 2.0
	vp.add_child(cam)
	cam.look_at_from_position(Vector3(1.5, 4.2, 2.1), Vector3(0, 0.15, 0), Vector3.UP)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, 30, 0)
	light.light_energy = 0.85
	vp.add_child(light)
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = back
	env.glow_enabled = true
	env.glow_hdr_threshold = 4.0
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#C8D2EA")
	env.ambient_light_energy = 0.4
	env_node.environment = env
	vp.add_child(env_node)
	dice_3d = Dice3D.new()
	dice_3d.name = "Dice3D"
	dice_3d.skin = String(_looks[_human_seats[0]]["dice"]) if not _human_seats.is_empty() else "ivory"
	vp.add_child(dice_3d)
	if state.last_dice_roll > 0:
		dice_3d.show_value(state.last_dice_roll)
	tile.add_child(dice_box)
	return tile


func _make_status_pill() -> void:
	_status_pill = PanelContainer.new()
	_status_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_pill.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color(0.05, 0.07, 0.16, 0.92), Color(0.36, 0.44, 0.7, 0.9), 26, 2, 2, 28, 8))
	_status_lbl = Label.new()
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_label(_status_lbl, 30, UIStyle.TEXT_PRIMARY, 5)
	_status_pill.add_child(_status_lbl)


func _build_toasts(frame: Control) -> void:
	_toast_lbl = Label.new()
	_toast_lbl.set_anchors_preset(Control.PRESET_CENTER)
	if _is_landscape():
		var shift := LANDSCAPE_COLUMN * (0.5 if SettingsStore.left_handed else -0.5)
		_toast_lbl.offset_left = shift
		_toast_lbl.offset_right = shift
	_toast_lbl.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast_lbl.grow_vertical = Control.GROW_DIRECTION_BOTH
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIStyle.style_label(_toast_lbl, 84, UIStyle.GOLD, 22)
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
	if not _my_turn():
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
	if _is_animating or _paused or state.phase == MatchState.TurnPhase.MATCH_OVER:
		return
	if not _my_turn():
		return

	var tap_pos := Vector2(-1, -1)
	# Godot turns each touch into a mouse click as well. Handling only the click means one tap
	# is one action; reacting to both used to select a thief and move it with the same tap.
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		tap_pos = event.position
	else:
		return

	if not _armed_gadget.is_empty():
		_handle_gadget_tap(tap_pos)
	elif state.phase == MatchState.TurnPhase.AWAITING_MOVE:
		_handle_move_tap(tap_pos)


func _pick_radius_px() -> float:
	return stage_rig.pixels_per_unit() * 0.72


func _screen_dist(screen_pos: Vector2, world_pos: Vector3) -> float:
	var cam := stage_rig.camera
	if cam.is_position_behind(world_pos):
		return INF
	return cam.unproject_position(world_pos).distance_to(screen_pos)


## Distance to a thief's whole figure, from feet to face: people tap the face as often as the feet.
func _thief_dist(screen_pos: Vector2, token_id: int) -> float:
	var thief: ThiefToken3D = _token_nodes[token_id]
	var feet := thief.global_position
	var cam := stage_rig.camera
	if cam.is_position_behind(feet):
		return INF
	return Geometry2D.get_closest_point_to_segment(screen_pos, cam.unproject_position(feet),
		cam.unproject_position(thief.face_position())).distance_to(screen_pos)


func _handle_gadget_tap(screen_pos: Vector2) -> void:
	var legal_g := engine.get_legal_gadget_actions(state)
	var best_action: Dictionary = {}
	var best_dist := _pick_radius_px()
	for act in legal_g:
		if String(act["gadget"]) != _armed_gadget:
			continue
		var sid := int(act["target_space_id"])
		if _tutorial != null and not _tutorial.wants_target(sid):
			continue
		var d := INF
		if act.has("target_token_id"):
			d = _thief_dist(screen_pos, int(act["target_token_id"]))
		else:
			d = _screen_dist(screen_pos, board_3d.get_token_surface_pos(sid, state.get_current_seat(), 0))
			for t in state.get_tokens_at_space(sid):
				d = minf(d, _thief_dist(screen_pos, int(t["id"])))
		if d < best_dist:
			best_dist = d
			best_action = act
	if not best_action.is_empty():
		_execute_gadget(best_action)
	elif _tutorial == null: # in a lesson a missed tap keeps the gadget ready
		_armed_gadget = ""
		_refresh_hud()
		_update_selection_visuals()


func _handle_move_tap(screen_pos: Vector2) -> void:
	var legal := engine.get_legal_moves(state)
	if legal.is_empty():
		return
	var radius := _pick_radius_px()

	# 1. Tapping a highlighted destination. With no thief selected this works whenever only one
	#    thief can get there.
	var best_dest := -1
	var best_dist := radius
	for mv in legal:
		if _selected_token_id != -1 and int(mv["token_id"]) != _selected_token_id:
			continue
		var d := _screen_dist(screen_pos, board_3d.get_token_surface_pos(int(mv["destination"]), state.get_current_seat(), 0))
		if d < best_dist:
			best_dist = d
			best_dest = int(mv["destination"])
	if best_dest == -1:
		best_dest = _tapped_rival_tile(screen_pos, legal, radius)
	if best_dest != -1:
		var variants: Array[int] = []
		var movers := {}
		for i in range(legal.size()):
			var mv: Dictionary = legal[i]
			if int(mv["destination"]) == best_dest and (_selected_token_id == -1 or int(mv["token_id"]) == _selected_token_id):
				variants.append(i)
				movers[int(mv["token_id"])] = String(mv["type"])
		# Thieves waiting at home are interchangeable when deploying.
		var all_deploys := movers.values().all(func(ty: String) -> bool: return ty == "deploy")
		if movers.size() == 1 or all_deploys:
			_execute_move(variants[0])
			return

	# 2. Tapping a movable token (its body, not just its feet)
	var tapped_tid := -1
	var closest := radius * 1.1
	for mv in legal:
		if _tutorial != null and not _tutorial.wants(int(mv["destination"])):
			continue
		var tid := int(mv["token_id"])
		var d := _thief_dist(screen_pos, tid)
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
			_refresh_hud()


## A tap on the figure of a rival that can be caught means its tile, unless one of the player's
## own movable thieves is closer to the finger.
func _tapped_rival_tile(screen_pos: Vector2, legal: Array, radius: float) -> int:
	var tile := -1
	var closest := radius
	for mv in legal:
		closest = minf(closest, _thief_dist(screen_pos, int(mv["token_id"])))
	for mv in legal:
		if _selected_token_id != -1 and int(mv["token_id"]) != _selected_token_id:
			continue
		for t in state.get_tokens_at_space(int(mv["destination"])):
			if int(t["seat"]) == state.get_current_seat():
				continue
			var d := _thief_dist(screen_pos, int(t["id"]))
			if d < closest:
				closest = d
				tile = int(mv["destination"])
	return tile


func _on_roll_pressed() -> void:
	if _is_animating or state.phase != MatchState.TurnPhase.AWAITING_ROLL:
		return
	if not _my_turn() or _paused:
		return
	_armed_gadget = ""
	_execute_roll()


# ------------------------------------------------------------------------------
# Actions
# ------------------------------------------------------------------------------

func _execute_gadget(action: Dictionary) -> void:
	_submit({"a": "gadget", "gadget": action})


func _execute_roll() -> void:
	_submit({"a": "roll"})


func _execute_move(move_index: int) -> void:
	_submit({"a": "move", "index": move_index})


## Every action goes through here, whoever took it. Offline it is resolved on the spot; online
## it is sent to the server and the result comes back through _on_net_update().
func _submit(action: Dictionary) -> void:
	if _tutorial != null and not _tutorial.allows(action):
		return
	_is_animating = true
	_selected_token_id = -1
	_armed_gadget = ""
	_roll_btn.disabled = true
	board_3d.set_highlighted_destinations([])
	board_3d.set_destination_tags({})
	_clear_token_selectables()
	if _online:
		NetClient.send_action(action, state.match_version)
		return
	var before := state.to_dict()
	var forced := _tutorial.forced_roll() if _tutorial != null and String(action["a"]) == "roll" else 0
	var events := engine.roll_dice(state, forced) if forced > 0 else engine.apply_action(state, action)
	await _resolve(before, events)


func _resolve(before: Dictionary, events: Array[Dictionary]) -> void:
	_remember(before, events)
	_collect_stats(events)
	await _play_events(events)
	if is_inside_tree():
		_after_action()


# ------------------------------------------------------------------------------
# Online
# ------------------------------------------------------------------------------

func _on_net_update(msg: Dictionary) -> void:
	_net_queue.append(msg)
	if not _net_busy:
		_drain_net_queue()


func _drain_net_queue() -> void:
	_net_busy = true
	while not _net_queue.is_empty():
		var msg: Dictionary = _net_queue.pop_front()
		var before := state.to_dict()
		state = MatchState.from_dict(msg["state"])
		_turn_deadline = float(msg.get("turn_seconds", 0.0))
		var events: Array[Dictionary] = []
		for ev in msg["events"]:
			events.append(ev)
		_is_animating = true
		# After a stall, jump to the present instead of replaying everything that was missed.
		if _net_queue.size() > 5:
			events = events.filter(func(e: Dictionary) -> bool: return String(e["type"]) == "MATCH_ENDED")
		await _resolve(before, events)
		if not is_inside_tree():
			return
	_net_busy = false


## Full state after reconnecting or a rejected action.
func _on_net_sync(msg: Dictionary) -> void:
	_net_queue.clear()
	state = MatchState.from_dict(msg["state"])
	_turn_deadline = float(msg.get("turn_seconds", 0.0))
	if not _net_busy:
		_after_action()
	if state.phase == MatchState.TurnPhase.MATCH_OVER and _gameover_overlay == null:
		_show_match_over({"winner_seat": state.winner_seat, "is_draw": state.is_draw, "reason": state.end_reason})


func _on_net_status(online: bool) -> void:
	if online:
		_refresh_hud()
	else:
		_set_status("Connection lost. Reconnecting...")


func _on_match_lost() -> void:
	if _gameover_overlay != null:
		return
	_hide_pause_menu()
	_set_status("")
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.03, 0.08, 0.78)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay_layer.add_child(backdrop)
	_gameover_overlay = backdrop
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
	heading.text = "MATCH LOST CONTACT"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UIStyle.style_label(heading, 54, UIStyle.GOLD, 10)
	vb.add_child(heading)
	var why := Label.new()
	why.text = "This match can't be continued. You can start a new one."
	why.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UIStyle.style_body(why, 34, Color("#DCE4FB"))
	vb.add_child(why)
	for b in [["PLAY ONLINE", UIStyle.GOLD, AppRouter.go_to_online], ["MAIN MENU", UIStyle.COBALT, AppRouter.go_to_main_menu]]:
		var go: Callable = b[2]
		var button := Button.new()
		button.text = b[0]
		button.custom_minimum_size = Vector2(0, 110)
		button.add_theme_font_size_override("font_size", 40)
		UIStyle.style_button(button, b[1], b[1] == UIStyle.GOLD, 24)
		button.pressed.connect(func() -> void:
			AudioManager.play_ui_click()
			NetClient.leave_room()
			go.call()
		)
		vb.add_child(button)


func _on_emote_chosen(id: int) -> void:
	if _online:
		NetClient.send_emote(id)
	elif not _human_seats.is_empty():
		_emotes.show_emote(state.get_current_seat() if _my_turn() else _human_seats[0], id)


## Bots answer big moments now and then.
func _bot_emote(seat: int, id: int, chance: float) -> void:
	if _online or _replaying or not _personas.has(seat) or not bool(state.players[seat]["alive"]):
		return
	if randf() < chance:
		_emotes.show_emote(seat, id)


# ------------------------------------------------------------------------------
# Match stats and replay
# ------------------------------------------------------------------------------

func _collect_stats(events: Array[Dictionary]) -> void:
	if _human_seats.size() != 1:
		return
	var me := _human_seats[0]
	for ev in events:
		match String(ev["type"]):
			"LOOT_BANKED":
				if int(ev["seat"]) == me and (ev["items"] as Array).has("royal_treasure"):
					_stats["crowns"] += 1
			"TOKEN_ELIMINATED":
				if int(ev["attacker_seat"]) == me and int(ev["victim_seat"]) != me:
					_stats["captures"] += 1
			"BLASTER_FIRED", "DYNAMITE_PLACED", "SMOKE_ACTIVATED", "SHIELD_ACTIVATED":
				if int(ev["seat"]) == me:
					_stats["gadgets"] += 1
			"TREASURE_PICKED":
				if int(ev["seat"]) == me:
					_stats["pickups"] += (ev["items"] as Array).size()


func _remember(before: Dictionary, events: Array[Dictionary]) -> void:
	_last_record = {"before": before, "after": state.to_dict(), "events": events}
	for ev in events:
		if String(ev["type"]) == "LOOT_BANKED":
			var seat := int(ev["seat"])
			if int(ev["coins"]) > int(_best_bank.get(seat, {"coins": 0})["coins"]):
				_best_bank[seat] = {"coins": int(ev["coins"]), "record": _last_record}


## The move that decided the match: the last one, or the winner's biggest bank at the round cap.
func _deciding_record() -> Dictionary:
	if state.end_reason == "round_cap":
		return _best_bank.get(state.winner_seat, {}).get("record", {})
	return _last_record


func _play_replay() -> void:
	var rec := _deciding_record()
	if rec.is_empty() or _replaying:
		return
	_replaying = true
	_is_animating = true
	_gameover_overlay.visible = false
	var final_state := state
	state = MatchState.from_dict(rec["before"])
	_sync_board_and_tokens_instant()
	_refresh_hud()
	_banner_lbl.text = "REPLAY"
	await get_tree().create_timer(0.7).timeout
	state = MatchState.from_dict(rec["after"])
	var events: Array[Dictionary] = []
	for ev in rec["events"]:
		if String(ev["type"]) != "MATCH_ENDED":
			events.append(ev)
	await _play_events(events)
	await get_tree().create_timer(0.6).timeout
	state = final_state
	_sync_board_and_tokens_instant()
	_refresh_hud()
	_is_animating = false
	_replaying = false
	_gameover_overlay.visible = true


# ------------------------------------------------------------------------------
# Big moments: camera push-in and slow motion
# ------------------------------------------------------------------------------

## Where to point the camera for these events, or INF when they are routine.
func _moment_target(events: Array[Dictionary]) -> Vector3:
	if SettingsStore.reduced_motion or _spectating and not _replaying:
		return Vector3.INF
	var has := func(kind: String) -> bool: return events.any(func(e: Dictionary) -> bool: return String(e["type"]) == kind)
	var ends: bool = _replaying or has.call("MATCH_ENDED")
	var loot_fell: bool = has.call("LOOT_DROPPED")
	for ev in events:
		var big := false
		match String(ev["type"]):
			"TOKEN_ELIMINATED":
				big = ends or loot_fell or _human_seats.has(int(ev["victim_seat"])) or _human_seats.has(int(ev["attacker_seat"]))
			"LOOT_BANKED":
				big = ends or (ev["items"] as Array).has("royal_treasure")
			"TREASURE_PICKED":
				big = (ev["items"] as Array).has("royal_treasure")
		if big:
			return board_3d.get_token_surface_pos(int(ev["space_id"]), 0, 0)
	return Vector3.INF


func _begin_moment(target: Vector3) -> void:
	if target == Vector3.INF or _in_moment:
		return
	_in_moment = true
	stage_rig.focus(target)
	for seat in _player_cards:
		(_player_cards[seat]["root"] as Control).visible = false


func _end_moment() -> void:
	if not _in_moment:
		return
	_in_moment = false
	Engine.time_scale = _normal_speed()
	stage_rig.unfocus()
	await get_tree().create_timer(0.36).timeout
	for seat in _player_cards:
		(_player_cards[seat]["root"] as Control).visible = true
	_fade_covered_cards()


func _normal_speed() -> float:
	return base_speed * (SPECTATE_SPEED if _spectating and not _replaying else 1.0)


func _after_action() -> void:
	_is_animating = false
	_sync_board_and_tokens_instant()
	_update_selection_visuals()
	_refresh_hud()
	_update_spectating()
	_check_bot_turn()
	_auto_move_if_forced()
	if _tutorial != null:
		_tutorial.after_action()


## When the roll leaves exactly one legal move and no gadget could change that, play it.
func _auto_move_if_forced() -> void:
	if _paused or _tutorial != null or state.phase != MatchState.TurnPhase.AWAITING_MOVE or not _my_turn():
		return
	if engine.get_legal_moves(state).size() != 1 or not engine.get_legal_gadget_actions(state).is_empty():
		return
	var version := state.match_version
	await get_tree().create_timer(0.45).timeout
	if is_inside_tree() and not _is_animating and not _paused and state.match_version == version:
		_execute_move(0)


## A human whose crew is out should not have to sit through full-speed bot turns.
func _update_spectating() -> void:
	if _online or _spectating or _human_seats.is_empty() or state.phase == MatchState.TurnPhase.MATCH_OVER:
		return
	var anyone := _human_seats.any(func(s: int) -> bool: return bool(state.players[s]["alive"]))
	if not anyone:
		_spectating = true
		Engine.time_scale = _normal_speed()
		_show_toast("YOUR CREW IS OUT", UIStyle.CRIMSON)


func _seat_name(seat: int) -> String:
	return tr(String(state.players[seat]["name"]).to_upper())


func _play_events(events: Array[Dictionary]) -> void:
	var moment := _moment_target(events)
	# A move can bank on the way and still catch someone: the camera stays until the catch is over.
	var catches := events.filter(func(e: Dictionary) -> bool: return e["type"] == "TOKEN_ELIMINATED").size()
	for ev in events:
		var etype := String(ev.get("type", ""))
		match etype:
			"DICE_ROLLED":
				var val := int(ev["value"])
				await _throw_dice(int(ev["seat"]), val)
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
				_begin_moment(moment)
				await tok.animate_hop_path(pts, 0.13)
			"LOOT_BANKED":
				AudioManager.play_vault_bank()
				var tok: ThiefToken3D = _token_nodes[int(ev["token_id"])]
				tok.sync_status([], false, false)
				tok.celebrate()
				var bpos := board_3d.get_token_surface_pos(int(ev["space_id"]), int(ev["seat"]), 0)
				VFX3D.spawn_coin_burst(board_root, bpos)
				_show_toast("%s +%d" % [tr("DOUBLE LOOT") if int(ev.get("multiplier", 1)) > 1 else tr("BANKED"), int(ev["coins"])], Color("#7CFF9B"))
				AudioManager.vibrate(40)
				if _in_moment and catches > 0:
					_refresh_hud()
					await get_tree().create_timer(0.3).timeout
					continue
				if _in_moment:
					await get_tree().create_timer(0.45).timeout
					await _end_moment()
				await _fly_coins(bpos, int(ev["seat"]), clampi(int(ev["coins"]) / 8, 4, 14))
				_refresh_hud()
				_bump_card(int(ev["seat"]))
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
				# When the catcher scoops it up at once, the pickup value says it all.
				var scooped := events.any(func(e: Dictionary) -> bool: return e["type"] == "TREASURE_PICKED" and int(e["space_id"]) == int(ev["space_id"]))
				if not scooped:
					var dpos := board_3d.get_token_surface_pos(int(ev["space_id"]), 0, 0)
					VFX3D.spawn_floating_text(board_root, dpos, "LOOT DROPPED", Color("#FFB347"))
				board_3d.sync_board_items(state)
			"BLASTER_FIRED":
				_begin_moment(moment)
				if _in_moment:
					await get_tree().create_timer(0.3).timeout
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
				AudioManager.play_fuse()
				board_3d.sync_board_items(state)
			"DYNAMITE_DETONATED":
				AudioManager.play_dynamite()
				var xpos := board_3d.get_token_surface_pos(int(ev["space_id"]), 0, 0)
				VFX3D.spawn_explosion(board_root, xpos)
				stage_rig.shake(0.42, 0.4)
				AudioManager.vibrate(90)
				await get_tree().create_timer(0.25).timeout
			"TOKEN_ELIMINATED":
				AudioManager.play_capture()
				stage_rig.shake(0.3, 0.26)
				AudioManager.vibrate(60)
				var vtok: ThiefToken3D = _token_nodes[int(ev["victim_token_id"])]
				VFX3D.spawn_explosion(board_root, vtok.position, vtok.crew_color.lightened(0.3))
				if String(ev.get("cause", "")) == "capture":
					_show_toast("CAUGHT!", vtok.crew_color.lightened(0.35))
				if _in_moment:
					Engine.time_scale = 0.5 * base_speed
				await vtok.animate_eliminate()
				catches -= 1
				Engine.time_scale = _normal_speed()
				_bot_emote(int(ev["attacker_seat"]), 0, 0.35)
				_bot_emote(int(ev["victim_seat"]), 2, 0.3)
			"PLAYER_ELIMINATED":
				_show_toast(tr("%s CREW OUT!") % _seat_name(int(ev["seat"])), UIStyle.CRIMSON)
				await get_tree().create_timer(0.5).timeout
			"UPKEEP_PENALTY":
				_show_toast(tr("%s HIDEOUT UPKEEP -%d") % [_seat_name(int(ev["seat"])), int(ev["coins_lost"])], Color("#FFB347"))
				await get_tree().create_timer(0.5).timeout
			"GRAND_HEIST_ANNOUNCED":
				AudioManager.play_grand_heist()
				_show_toast(tr("GRAND HEIST IN %d ROUNDS!") % maxi(1, int(ev.get("rounds_left", 2))))
				await get_tree().create_timer(0.6).timeout
			"GRAND_HEIST_OPENED":
				AudioManager.play_grand_heist()
				stage_rig.shake(0.28, 0.30)
				board_3d.sync_board_items(state)
				_show_toast("ROYAL VAULT OPEN!")
				await get_tree().create_timer(0.7).timeout
			"DOUBLE_LOOT_STARTED":
				AudioManager.play_grand_heist()
				_show_toast("DOUBLE LOOT!")
				_refresh_hud()
				await get_tree().create_timer(0.8).timeout
			"TURN_STARTED":
				if not state.dynamites.is_empty():
					board_3d.sync_board_items(state)  # charges re-label once they arm
			"BONUS_ROLL":
				_show_toast("BONUS ROLL!", Color("#7CFF9B"))
			"NO_LEGAL_MOVES":
				_set_status("No legal moves.")
				await get_tree().create_timer(0.5).timeout
			"MATCH_ENDED":
				_spectating = false
				if _tutorial != null:
					continue   # the guided match shows its own closing card
				await _end_moment()
				Engine.time_scale = _normal_speed()
				var bots_won := bool(ev.get("is_draw", false)) or not _human_seats.has(int(ev.get("winner_seat", -1)))
				AudioManager.play_defeat() if bots_won and not _human_seats.is_empty() else AudioManager.play_victory()
				_refresh_hud()
				_show_match_over(ev)
	await _end_moment()


## The die tumbles on the roller's own home, so it is always clear who rolled, and the docked
## die follows along. Only the board die is awaited: the docked one is rebuilt on rotation.
func _throw_dice(seat: int, value: int) -> void:
	AudioManager.play_dice_roll()
	_roll_btn.text = "..."
	dice_3d.animate_roll(value)
	var skin := String(_looks[seat]["dice"])
	if _world_die.skin != skin:
		_world_die.set_skin(skin)
	_world_die.position = board_3d.get_home_pads_center(seat) + Vector3(0.0, 2.0, 0.0)
	_world_die.rotation.y = Board3DBuilder.view_yaw
	_world_die.visible = true
	await _world_die.animate_roll(value)
	if value == 6:
		AudioManager.play_dice_six()
	_roll_btn.text = str(value)
	await get_tree().create_timer(0.38).timeout
	_world_die.visible = false


## Banked coins fly from the Vault Gate into the crew's card.
func _fly_coins(from_world: Vector3, seat: int, count: int) -> void:
	var start := stage_rig.camera.unproject_position(from_world)
	var card: Control = _player_cards[seat]["root"]
	var goal := card.position + card.size * card.scale * 0.5
	for i in range(count):
		var coin := Icons.make_rect("coin", Vector2(54, 54))
		coin.size = Vector2(54, 54)
		coin.position = start - coin.size * 0.5
		_fx_root.add_child(coin)
		var scatter := start + Vector2.from_angle(TAU * float(i) / float(count)) * randf_range(50.0, 110.0)
		var tw := coin.create_tween()
		tw.tween_property(coin, "position", scatter - coin.size * 0.5, 0.18).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tw.tween_interval(0.02 * i)
		tw.tween_property(coin, "position", goal - coin.size * 0.5, 0.34).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tw.tween_callback(coin.queue_free)
	await get_tree().create_timer(0.54 + 0.02 * count).timeout


func _bump_card(seat: int) -> void:
	if not _player_cards.has(seat):
		return
	var card: Control = _player_cards[seat]["root"]
	var rest := card.scale
	var tw := card.create_tween()
	tw.tween_property(card, "modulate", Color(1.5, 1.5, 1.2), 0.08)
	tw.tween_property(card, "scale", rest * 1.08, 0.1)
	tw.tween_property(card, "scale", rest, 0.2).set_trans(Tween.TRANS_BACK)
	tw.parallel().tween_property(card, "modulate", Color.WHITE, 0.2)


func _check_bot_turn() -> void:
	if _online or _is_animating or _paused or state.phase == MatchState.TurnPhase.MATCH_OVER:
		return
	if _my_turn():
		return
	await get_tree().create_timer(SettingsStore.bot_turn_delay).timeout
	if not is_inside_tree() or _is_animating or _paused or state.phase == MatchState.TurnPhase.MATCH_OVER:
		return
	if _my_turn():
		return
	if _tutorial != null:
		_submit(_tutorial.bot_action())
		return
	var habit := String(_personas.get(state.get_current_seat(), ""))
	if not state.gadget_used_this_turn:
		var g_act := BotAI.choose_gadget_action(state, engine, habit, SettingsStore.bot_skill, _bot_rng)
		if not g_act.is_empty():
			_execute_gadget(g_act)
			return
	if state.phase == MatchState.TurnPhase.AWAITING_ROLL:
		_execute_roll()
	elif state.phase == MatchState.TurnPhase.AWAITING_MOVE:
		var idx := BotAI.choose_move_index(state, engine, _bot_rng, habit, SettingsStore.bot_skill)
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
		if engine.is_master():
			tok_node.show_tour(engine.get_tour_left(t), sid >= 0)
		tok_node.sync_status(t["carried_loot"], bool(t["shielded"]), bool(t["smoked_until_owner_turn"]))
		if sid == BoardGraph.HOME_BASE_SPACE:
			tok_node.position = board_3d.get_token_surface_pos(sid, int(t["seat"]), int(t["slot"]))
		else:
			var arr: Array = by_space[sid]
			tok_node.position = board_3d.get_token_surface_pos(sid, int(t["seat"]), int(t["slot"]), arr.find(int(tid)), arr.size())
	_fade_covered_cards()


## A thief standing behind a crew card stays visible: that card's panel turns see-through.
func _fade_covered_cards() -> void:
	for seat in _player_cards:
		var card: Control = _player_cards[seat]["root"]
		var box := Rect2(card.position, card.size * card.scale).grow(-6.0)
		var covered := false
		for tid in _token_nodes:
			var tok: ThiefToken3D = _token_nodes[tid]
			if tok.visible and box.has_point(stage_rig.camera.unproject_position(tok.global_position + Vector3(0, 0.9, 0))):
				covered = true
				break
		card.self_modulate.a = 0.25 if covered else 1.0


func _clear_token_selectables() -> void:
	for tid in _token_nodes.keys():
		(_token_nodes[tid] as ThiefToken3D).set_selectable(false, false)


func _update_selection_visuals() -> void:
	_clear_token_selectables()
	board_3d.set_highlighted_destinations([])
	board_3d.set_destination_tags({})
	if state.phase == MatchState.TurnPhase.MATCH_OVER:
		return
	if not _my_turn():
		return

	if not _armed_gadget.is_empty():
		var targets: Array[int] = []
		for act in engine.get_legal_gadget_actions(state):
			if String(act["gadget"]) == _armed_gadget and (_tutorial == null or _tutorial.wants_target(int(act["target_space_id"]))):
				var sid := int(act["target_space_id"])
				if not targets.has(sid):
					targets.append(sid)
		var gcol := Color(1.0, 0.25, 0.25) if _armed_gadget == "blaster" else (Color(1.0, 0.55, 0.12) if _armed_gadget == "dynamite" else Color(0.25, 0.88, 1.0))
		board_3d.set_highlighted_destinations(targets, gcol)
		# Thief-targeted gadgets also ring each target thief, since a thief hides its tile.
		for act in engine.get_legal_gadget_actions(state):
			if String(act["gadget"]) == _armed_gadget and act.has("target_token_id") and targets.has(int(act["target_space_id"])):
				var tnode: ThiefToken3D = _token_nodes.get(int(act["target_token_id"]), null)
				if tnode != null:
					tnode.set_targeted(gcol)
		return

	if state.phase != MatchState.TurnPhase.AWAITING_MOVE:
		return

	var legal := engine.get_legal_moves(state)
	if _tutorial != null:
		legal = legal.filter(func(mv: Dictionary) -> bool: return _tutorial.wants(int(mv["destination"])))
	var movable_tids: Dictionary = {}
	for mv in legal:
		movable_tids[int(mv["token_id"])] = true
	if _selected_token_id == -1 and movable_tids.size() == 1:
		_selected_token_id = int(movable_tids.keys()[0])
	for tid in movable_tids.keys():
		(_token_nodes[tid] as ThiefToken3D).set_selectable(true, int(tid) == _selected_token_id)

	var dests: Array[int] = []
	var caps: Array[int] = []
	var tags := {}
	for mv in legal:
		if _selected_token_id == -1 or int(mv["token_id"]) == _selected_token_id:
			var d := int(mv["destination"])
			if not dests.has(d):
				dests.append(d)
			if not (mv["would_capture"] as Array).is_empty() and not caps.has(d):
				caps.append(d)
			var tag := _describe_landing(mv)
			if not tag.is_empty() and not tags.has(d):
				tags[d] = tag
	board_3d.set_destination_tags(tags)
	board_3d.set_highlighted_destinations(dests, Color(0.20, 1.0, 0.55), caps)


## What a move is worth, in a word or two, for the callout above its destination.
func _describe_landing(mv: Dictionary) -> Dictionary:
	var tok: Dictionary = state.tokens_by_id[int(mv["token_id"])]
	var dest := int(mv["destination"])
	var carried: Array = tok["carried_loot"]
	var banks := bool(mv["crosses_vault_gate"]) and not carried.is_empty()
	if banks:
		return {"text": tr("BANK") + " +%d" % engine.get_bank_value(state, carried), "color": Color("#7CFF9B")}
	if not carried.is_empty() and (mv["path"] as Array).has(int(engine.graph.get_seat(int(tok["seat"]))["vault_gate_tile"])):
		return {"text": tr("TOO EARLY"), "color": Color("#FF9A3D")}   # Master Heist: no banking yet
	if not (mv["would_capture"] as Array).is_empty():
		return {"text": tr("CATCH!"), "color": Color("#FF7A6B")}
	if state.has_dynamite_at(dest) and not bool(tok["shielded"]):
		return {"text": tr("DANGER!"), "color": Color("#FF9A3D")}
	if state.board_treasures.has(dest) and carried.size() < int(engine.ruleset.get("token_carry_limit", 2)):
		var best := 0
		for it in state.board_treasures[dest]:
			best = maxi(best, engine.get_treasure_value(String(it)))
		return {"text": "+%d" % best, "color": Color("#FFE27A")}
	if state.board_gadgets.has(dest) and (state.players[int(tok["seat"])]["gadgets"] as Array).size() < int(engine.ruleset.get("player_gadget_limit", 2)):
		return {"text": String(GADGET_NAMES.get(String(state.board_gadgets[dest]), "GADGET")), "color": Color("#7FE7FF")}
	return {}


func _carried_value(seat: int) -> int:
	var total := 0
	for t in state.players[seat]["tokens"]:
		for it in t["carried_loot"]:
			total += engine.get_treasure_value(String(it))
	return total


## True when a thief of this crew could bank what it carries at its hatch.
func _can_bank_now(seat: int) -> bool:
	return (state.players[seat]["tokens"] as Array).any(func(t: Dictionary) -> bool:
		return not (t["carried_loot"] as Array).is_empty() and engine.can_bank(t))


## Master Heist: what the chosen thief still has to do before it may bank.
func _tour_hint(token_id: int) -> String:
	var left := engine.get_tour_left(state.tokens_by_id[token_id])
	var hatches := int(left["hatches"])
	if bool(left["middle"]):
		return tr("Before banking: the middle, and hatches to pass: %d") % hatches if hatches > 0 else tr("Before banking: cross the middle")
	return tr("Before banking: hatches to pass: %d") % hatches if hatches > 0 else tr("This thief may bank at your hatch!")


func _refresh_hud() -> void:
	match state.grand_heist_state:
		"active":
			_banner_lbl.text = "GRAND HEIST LIVE"
		"claimed":
			_banner_lbl.text = "CROWN ON THE RUN!"
		"countdown":
			_banner_lbl.text = "GRAND HEIST SOON"
		"secured":
			_banner_lbl.text = "DOUBLE LOOT!" if engine.get_bank_multiplier(state) > 1 else "CROWN BANKED!"
		_:
			_banner_lbl.text = String(AppRouter.match_config.get("title", "HEIST DUEL" if state.room_size == 2 else "BATTLE ROYALE"))

	var cur_seat := state.get_current_seat()
	for seat in state.active_seats:
		var p: Dictionary = state.players[seat]
		var refs: Dictionary = _player_cards[seat]
		var is_cur := seat == cur_seat and state.phase != MatchState.TurnPhase.MATCH_OVER
		UIStyle.update_crew_card(refs, {
			"banked": int(p["secured_loot"]),
			"carried": _carried_value(seat),
			"alive": bool(p["alive"]),
			"active": is_cur,
			"gadgets": p["gadgets"],
			"who": _player_label(seat),
			"target": state.banked_coin_win_target,
		})

	board_3d.set_active_seat(-1 if state.phase == MatchState.TurnPhase.MATCH_OVER else cur_seat)
	board_3d.set_gate_ready(cur_seat if _can_bank_now(cur_seat) else -1)
	if engine.is_master() and (_my_turn() or _closed_for == -1):
		_closed_for = cur_seat if _my_turn() or _human_seats.is_empty() else _human_seats[0]
		board_3d.set_closed_lanes(engine.get_closed_gates(_closed_for))

	var cur_p: Dictionary = state.players[cur_seat]
	var watching := not _my_turn()
	# While rivals move, a lone player keeps seeing their own gadgets.
	var inv: Array = state.players[_human_seats[0]]["gadgets"] if watching and _human_seats.size() == 1 else cur_p["gadgets"]
	var legal_g := engine.get_legal_gadget_actions(state)
	for i in range(2):
		var gbtn := _gadget_btns[i]
		if i < inv.size():
			var gtype := String(inv[i])
			var has_targets := legal_g.any(func(a: Dictionary) -> bool: return String(a["gadget"]) == gtype)
			_gadget_icons[i].texture = Icons.get_icon(gtype)
			_gadget_icons[i].modulate = Color.WHITE
			_gadget_lbls[i].text = String(GADGET_NAMES.get(gtype, gtype.to_upper()))
			gbtn.disabled = watching or state.gadget_used_this_turn or not has_targets or _is_animating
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
	var solo := _human_seats.size() == 1
	if watching:
		_roll_btn.disabled = true
		_roll_btn.text = tr("ROLLED %d") % state.last_dice_roll if state.phase == MatchState.TurnPhase.AWAITING_MOVE else "WAIT"
		_set_status(tr("%s is on the move") % cname)
	elif not _armed_gadget.is_empty():
		_set_status(String(GADGET_HINTS.get(_armed_gadget, "")))
		_roll_btn.disabled = true
	elif state.phase == MatchState.TurnPhase.AWAITING_ROLL:
		_set_status("Your turn!" if solo else tr("%s, your turn!") % cname)
		_roll_btn.text = "ROLL"
		_roll_btn.disabled = _is_animating
		var turn_key := "%d/%d" % [state.round_number, cur_seat]
		if turn_key != _announced_turn and not _is_animating:
			_announced_turn = turn_key
			AudioManager.play_your_turn()
	elif state.phase == MatchState.TurnPhase.AWAITING_MOVE:
		if engine.is_master() and _selected_token_id != -1 and int(state.tokens_by_id[_selected_token_id]["space_id"]) >= 0:
			_set_status(_tour_hint(_selected_token_id))
		else:
			_set_status("Tap a glowing tile" if _selected_token_id != -1 else "Choose a thief to move")
		_roll_btn.text = tr("MOVE %d") % state.last_dice_roll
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
	_overlay_layer.add_child(backdrop)
	_gameover_overlay = backdrop

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(1500 if _is_landscape() else 860, 0)
	card.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#1E2944"), UIStyle.GOLD, 32, 5, 10, 36, 30))
	center.add_child(card)

	# Landscape has no height to spare: who won on the left, standings and buttons on the right.
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 50)
	card.add_child(columns)
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 18)
	columns.add_child(vb)

	var is_draw := bool(ev.get("is_draw", false))
	var wseat := int(ev.get("winner_seat", -1))
	if not is_draw and wseat >= 0:
		var av := Icons.make_rect("avatar_" + String(state.players[wseat]["key"]), Vector2(220, 220))
		vb.add_child(av)

	var heading := Label.new()
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var i_won := _human_seats.size() == 1 and _human_seats[0] == wseat
	heading.text = "MATCH DRAW!" if is_draw else ("HEIST COMPLETE!" if i_won else tr("%s CREW WINS!") % _seat_name(wseat))
	UIStyle.style_label(heading, 60, UIStyle.GOLD, 10)
	vb.add_child(heading)

	var reason := Label.new()
	reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var rstr := String(ev.get("reason", ""))
	if rstr == "banked_coins":
		reason.text = tr("Banked %d coins in round %d") % [int(state.players[int(ev["winner_seat"])]["secured_loot"]), state.round_number]
	elif rstr == "survival":
		reason.text = tr("Last crew standing in round %d") % state.round_number
	else:
		reason.text = "Round cap reached: most banked loot wins"
	UIStyle.style_label(reason, 28, UIStyle.TEXT_MUTED, 4)
	vb.add_child(reason)

	# What the player earned (bots-only and pass-and-play matches do not touch the profile).
	if _human_seats.size() == 1:
		var me := _human_seats[0]
		_stats["won"] = 1 if not is_draw and wseat == me else 0
		_stats["banked"] = int(state.players[me]["secured_loot"])
		Telemetry.track("match_end", {"mode": mode, "crews": state.room_size, "rounds": mini(state.round_number, state.max_rounds),
			"reason": state.end_reason, "won": _stats["won"], "seconds": int(_elapsed_seconds)})
		var table := _online and NetClient.match_info.has("entry")
		var gained := ProfileStore.record_match(_stats, mode == "weekly", table)
		var earned := Label.new()
		earned.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		earned.text = "%s+%d XP%s" % ["+%d %s    " % [int(gained["coins"]), tr("COINS")] if int(gained["coins"]) > 0 else "", int(gained["xp"]), "    " + tr("LEVEL UP!") if bool(gained["level_up"]) else ""]
		UIStyle.style_label(earned, 34, Color("#7CFF9B"), 7)
		vb.add_child(earned)
		if table:
			vb.add_child(_prize_label())
		# Premium already gets double loot. At a table the ad pays the entry of the next match.
		var bonus := Wallet.entry() if table else (0 if ProfileStore.premium else int(gained["coins"]))
		if bonus > 0 and Ads.can_reward("double"):
			vb.add_child(_double_button(bonus))
		var extra: Array[String] = []
		for text in gained["missions"]:
			extra.append(tr("Mission done: %s") % text)
		if bool(gained["weekly"]):
			extra.append(tr("Weekly heist won: +%d") % ProfileStore.WEEKLY_REWARD)
		if _online and NetClient.last_rating_change != 0:
			extra.append(tr("Rank: %s (%+d)") % [tr(ProfileStore.rank_name()), NetClient.last_rating_change])
		for text in extra:
			var l := Label.new()
			l.text = text
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			UIStyle.style_body(l, 30, Color("#FFE27A"))
			vb.add_child(l)

	if _is_landscape():
		vb = VBoxContainer.new()
		vb.alignment = BoxContainer.ALIGNMENT_CENTER
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.add_theme_constant_override("separation", 16)
		columns.add_child(vb)

	# Final standings: banked coins per crew
	var seats_sorted := state.active_seats.duplicate()
	seats_sorted.sort_custom(func(a: int, b: int) -> bool: return _standing_key(a) > _standing_key(b))
	for s in seats_sorted:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		row.add_child(Icons.make_rect("avatar_" + String(state.players[s]["key"]), Vector2(64, 64)))
		var nm := Label.new()
		nm.text = "%s · %s%s" % [_seat_name(s), _player_label(s), "" if bool(state.players[s]["alive"]) else "  (%s)" % tr("OUT")]
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var gold := ProfileStore.premium and _human_seats == [s] or _online and NetClient.is_gold(s)
		UIStyle.style_label(nm, 30, UIStyle.GOLD if gold else Color(String(state.players[s]["color_hex"])).lightened(0.25), 5)
		row.add_child(nm)
		row.add_child(Icons.make_rect("coin", Vector2(44, 44)))
		var val := Label.new()
		val.text = str(int(state.players[s]["secured_loot"]))
		UIStyle.style_label(val, 32, UIStyle.TEXT_PRIMARY, 5)
		row.add_child(val)
		vb.add_child(row)

	if not _deciding_record().is_empty():
		var watch := Button.new()
		watch.text = "WATCH THE DECIDING MOVE"
		watch.custom_minimum_size = Vector2(0, 84)
		watch.add_theme_font_size_override("font_size", 30)
		UIStyle.style_button(watch, Color("#3A4A7C"), false, 22)
		watch.pressed.connect(func() -> void:
			AudioManager.play_ui_click()
			_play_replay()
		)
		vb.add_child(watch)

	var table_match := NetClient.match_info.has("entry")
	var replay_btn := Button.new()
	replay_btn.text = ("PLAY ONLINE" if table_match else "BACK TO THE ROOM") if _online else "PLAY AGAIN"
	replay_btn.custom_minimum_size = Vector2(0, 110)
	replay_btn.add_theme_font_size_override("font_size", 40)
	UIStyle.style_button(replay_btn, UIStyle.GOLD, true, 24)
	replay_btn.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		if _online:
			AppRouter.go_to_online()
		else:
			AppRouter.play_again()
	)
	vb.add_child(replay_btn)

	var menu_btn := Button.new()
	menu_btn.text = "MAIN MENU"
	menu_btn.custom_minimum_size = Vector2(0, 90)
	menu_btn.add_theme_font_size_override("font_size", 32)
	UIStyle.style_button(menu_btn, UIStyle.COBALT, false, 22)
	menu_btn.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		if _online:
			NetClient.leave_room()
		AppRouter.go_to_main_menu()
	)
	vb.add_child(menu_btn)
	Ads.match_ended()


func _prize_label() -> Label:
	var prize := NetClient.last_prize
	var won := int(prize.get("coins", 0))
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if bool(prize.get("draw", false)):
		l.text = tr("Draw: your entry of %d coins is back") % won
	elif won > 0:
		l.text = tr("PRIZE FOR PLACE %d: +%d COINS") % [int(prize["place"]), won]
	else:
		l.text = "No prize this time"
	UIStyle.style_label(l, 40, UIStyle.GOLD if won > 0 else UIStyle.TEXT_MUTED, 8)
	return l


## Watch an ad, get the coins of this match once more.
func _double_button(coins: int) -> Button:
	var b := Button.new()
	b.text = tr("WATCH AN AD: +%d COINS") % coins
	b.custom_minimum_size = Vector2(0, 96)
	b.add_theme_font_size_override("font_size", 34)
	UIStyle.style_button(b, UIStyle.EMERALD, false, 24)
	b.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		Ads.show_reward("double", func() -> void:
			var added := ProfileStore.add_coins(coins)
			if is_instance_valid(b):
				b.disabled = true
				b.text = tr("+%d COINS ADDED") % added)
	)
	return b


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
			if _online:
				NetClient.leave_room()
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
	_overlay_layer.add_child(backdrop)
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
	heading.text = "MENU" if _online else "PAUSED"  # an online match goes on without you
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
		SettingsStore.set_all_sound(not SettingsStore.sfx_enabled)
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

	var rules := Button.new()
	rules.text = "RULE BOOK"
	rules.custom_minimum_size = Vector2(0, 90)
	rules.add_theme_font_size_override("font_size", 32)
	UIStyle.style_button(rules, UIStyle.COBALT, false, 22)
	rules.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		backdrop.add_child(RuleBook.make_overlay(engine.ruleset, state.room_size))
	)
	vb.add_child(rules)

	var quit := Button.new()
	quit.text = "QUIT MATCH"
	quit.custom_minimum_size = Vector2(0, 90)
	quit.add_theme_font_size_override("font_size", 32)
	UIStyle.style_button(quit, UIStyle.CRIMSON, false, 22)
	quit.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		if quit.has_meta("armed"):
			Telemetry.track("match_quit", {"mode": mode, "round": state.round_number})
			if _online:
				NetClient.leave_room()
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
		UIStyle.set_sound_icon(_sfx_btn)
	_refresh_hud()
	_check_bot_turn()
	_auto_move_if_forced()
