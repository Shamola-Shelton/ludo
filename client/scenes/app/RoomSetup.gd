extends Control

## Pass & Play setup: pick the format and which crews are played by people on this device.

const SEAT_KEYS: Array[String] = ["blue", "green", "yellow", "red"]
const MAX_WIDTH := 1500.0

var _room_size: int = 4
var _master := false
var _seat_is_human: Dictionary = {0: true, 1: false, 2: true, 3: false}
var _engine: RulesEngine


func _ready() -> void:
	_engine = RulesEngine.create_default(1)
	_room_size = int(AppRouter.match_config.get("room_size", 4))
	_master = String(AppRouter.match_config.get("mode", "")) == "master"
	AudioManager.play_music("menu")
	DisplayManager.layout_changed.connect(func(_l: bool) -> void: _rebuild.call_deferred())
	_rebuild()


func _rebuild() -> void:
	for c in get_children():
		c.free()
	var wide := DisplayManager.landscape
	var bg := ColorRect.new()
	bg.color = Color("#141C3C")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var side := maxi(40, int((get_viewport_rect().size.x - MAX_WIDTH) * 0.5))
	var safe := SafeAreaContainer.new()
	safe.base_margin_left = side
	safe.base_margin_right = side
	safe.base_margin_top = 40
	safe.base_margin_bottom = 46
	safe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(safe)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 22 if wide else 34)
	safe.add_child(vb)

	var header := HBoxContainer.new()
	vb.add_child(header)
	var back := UIStyle.make_icon_button("ui_back", 92)
	back.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		AppRouter.go_to_main_menu()
	)
	header.add_child(back)
	var title := Label.new()
	title.text = "PASS & PLAY"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_label(title, 68, UIStyle.GOLD, 14)
	header.add_child(title)
	var balance := Control.new()
	balance.custom_minimum_size = Vector2(92, 0)
	header.add_child(balance)

	var formats := HBoxContainer.new()
	formats.add_theme_constant_override("separation", 18)
	vb.add_child(formats)
	formats.add_child(_format_button(4, "BATTLE ROYALE"))
	formats.add_child(_format_button(2, "HEIST DUEL"))
	var rules := HBoxContainer.new()
	rules.add_theme_constant_override("separation", 18)
	vb.add_child(rules)
	rules.add_child(_rules_button(false, "NORMAL RULES"))
	rules.add_child(_rules_button(true, "MASTER HEIST"))

	var cfg: Dictionary = _engine.ruleset["room_configs"][str(_room_size)]
	var summary := Label.new()
	summary.text = tr("First crew to bank %d coins wins, or the richest after %d rounds.\nTap a crew to switch between player and bot.") % [int(cfg["banked_coin_win_target"]), int(cfg["max_rounds"]) + (int(RulesEngine.MASTER["rules"]["extra_rounds"]) if _master else 0)]
	if _master:
		summary.text += "\n" + tr("Before banking, a thief must cross the middle and pass two other hatches.")
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UIStyle.style_body(summary, 32, Color("#CBD6F5"))
	vb.add_child(summary)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 20)
	vb.add_child(grid)
	var player_no := 0
	for seat in _active_seats():
		if bool(_seat_is_human[seat]):
			player_no += 1
		grid.add_child(_seat_card(seat, player_no, wide))

	var start := Button.new()
	start.text = "START THE HEIST" if player_no > 0 else "WATCH THE BOTS"
	start.custom_minimum_size = Vector2(0, 130 if wide else 170)
	start.add_theme_font_size_override("font_size", 60)
	UIStyle.style_button(start, UIStyle.GOLD, true, 32)
	start.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		var humans: Array[int] = []
		for s in _active_seats():
			if bool(_seat_is_human[s]):
				humans.append(s)
		AppRouter.start_match(_room_size, humans, 0, _master)
	)
	vb.add_child(start)


func _active_seats() -> Array[int]:
	var seats: Array[int] = []
	for s in _engine.ruleset["room_configs"][str(_room_size)]["active_seats"]:
		seats.append(int(s))
	return seats


func _format_button(room_size: int, text: String) -> Button:
	var on := _room_size == room_size
	var b := Button.new()
	b.text = "%s\n%s" % [tr(text), tr("%d CREWS") % room_size]
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 140)
	b.add_theme_font_size_override("font_size", 40)
	UIStyle.style_button(b, (UIStyle.GOLD if room_size == 4 else UIStyle.COBALT) if on else Color("#2A3766"), on and room_size == 4, 26)
	b.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_room_size = room_size
		_rebuild.call_deferred()
	)
	return b


func _rules_button(master: bool, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 92)
	b.add_theme_font_size_override("font_size", 34)
	UIStyle.style_button(b, UIStyle.EMERALD if master == _master else Color("#2A3766"), false, 24)
	b.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_master = master
		_rebuild.call_deferred()
	)
	return b


func _seat_card(seat: int, player_no: int, wide: bool) -> Button:
	var human := bool(_seat_is_human[seat])
	var col := Color(String(_engine.graph.get_seat(seat)["color_hex"]))
	var card := Button.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UIStyle.style_button(card, col if human else col.darkened(0.55), false, 34)
	card.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_seat_is_human[seat] = not human
		_rebuild.call_deferred()
	)
	var box := BoxContainer.new()
	box.vertical = not wide
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 30 if wide else 8)
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_bottom = -10
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(box)
	var px := 112.0 if wide else 240.0
	var av := Icons.make_rect("avatar_" + SEAT_KEYS[seat], Vector2(px, px))
	av.modulate = Color.WHITE if human else Color(0.7, 0.7, 0.78)
	box.add_child(av)
	var txt := VBoxContainer.new()
	txt.alignment = BoxContainer.ALIGNMENT_CENTER
	txt.add_theme_constant_override("separation", -4)
	txt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(txt)
	var who := Label.new()
	who.text = tr("PLAYER %d") % player_no if human else "BOT"
	who.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_label(who, 52, Color.WHITE if human else Color("#B9C4E6"), 12)
	txt.add_child(who)
	var crew := Label.new()
	crew.text = tr("%s crew") % tr(SEAT_KEYS[seat].capitalize())
	crew.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_body(crew, 30, Color(1, 1, 1, 0.9 if human else 0.65))
	txt.add_child(crew)
	return card


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		AppRouter.go_to_main_menu()
