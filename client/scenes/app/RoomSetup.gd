extends Control

## Room Setup screen for 1v1 Heist Duel (Blue vs Yellow) and 4P Heist Battle Royale.

const SEAT_KEYS := ["blue", "green", "yellow", "red"]
const SEAT_META := [
	{ "seat": 0, "name": "BLUE CREW\ntop-right vault", "color": Color("#2E86DE") },
	{ "seat": 1, "name": "GREEN CREW\nbottom-right vault", "color": Color("#2ECC71") },
	{ "seat": 2, "name": "YELLOW CREW\nbottom-left vault", "color": Color("#F1C40F") },
	{ "seat": 3, "name": "RED CREW\ntop-left vault", "color": Color("#E74C3C") },
]

var _room_size: int = 4
var _seat_is_human: Dictionary = { 0: true, 1: false, 2: false, 3: false }
var _btn_2p: Button
var _btn_4p: Button
var _seats_container: VBoxContainer
var _summary_lbl: Label


func _ready() -> void:
	_room_size = int(AppRouter.match_config.get("room_size", 4))
	_build_ui()
	_refresh_room_ui()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = UIStyle.BG_DARK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var safe := SafeAreaContainer.new()
	safe.base_margin_left = 44
	safe.base_margin_right = 44
	safe.base_margin_top = 56
	safe.base_margin_bottom = 56
	safe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(safe)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 24)
	safe.add_child(vb)

	var header := HBoxContainer.new()
	vb.add_child(header)

	var back_btn := Button.new()
	back_btn.text = "← BACK"
	back_btn.custom_minimum_size = Vector2(180, 72)
	back_btn.add_theme_font_size_override("font_size", 28)
	UIStyle.style_button(back_btn, Color(0.18, 0.22, 0.34), false, 14)
	back_btn.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		AppRouter.go_to_main_menu()
	)
	header.add_child(back_btn)

	var title := Label.new()
	title.text = "ROOM SETUP"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_label(title, 56, UIStyle.GOLD, 12)
	header.add_child(title)

	var dummy := Control.new()
	dummy.custom_minimum_size = Vector2(180, 0)
	header.add_child(dummy)

	var fmt_panel := PanelContainer.new()
	fmt_panel.add_theme_stylebox_override("panel", UIStyle.make_panel_style())
	vb.add_child(fmt_panel)

	var fmt_vb := VBoxContainer.new()
	fmt_vb.add_theme_constant_override("separation", 14)
	fmt_panel.add_child(fmt_vb)

	var fmt_lbl := Label.new()
	fmt_lbl.text = "CONTEST FORMAT"
	UIStyle.style_label(fmt_lbl, 26, UIStyle.TEXT_MUTED, 5)
	fmt_vb.add_child(fmt_lbl)

	var fmt_row := HBoxContainer.new()
	fmt_row.add_theme_constant_override("separation", 18)
	fmt_vb.add_child(fmt_row)

	_btn_2p = Button.new()
	_btn_2p.text = "1v1 HEIST DUEL\n(2 Players)"
	_btn_2p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_2p.custom_minimum_size = Vector2(0, 130)
	_btn_2p.add_theme_font_size_override("font_size", 32)
	_btn_2p.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_room_size = 2
		_refresh_room_ui()
	)
	fmt_row.add_child(_btn_2p)

	_btn_4p = Button.new()
	_btn_4p.text = "BATTLE ROYALE\n(4 Players)"
	_btn_4p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_4p.custom_minimum_size = Vector2(0, 130)
	_btn_4p.add_theme_font_size_override("font_size", 32)
	_btn_4p.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_room_size = 4
		_refresh_room_ui()
	)
	fmt_row.add_child(_btn_4p)

	var seats_panel := PanelContainer.new()
	seats_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	seats_panel.add_theme_stylebox_override("panel", UIStyle.make_panel_style())
	vb.add_child(seats_panel)

	var seats_outer := VBoxContainer.new()
	seats_outer.add_theme_constant_override("separation", 16)
	seats_panel.add_child(seats_outer)

	var seats_lbl := Label.new()
	seats_lbl.text = "CREW SEATS (TAP TO TOGGLE HUMAN / BOT)"
	UIStyle.style_label(seats_lbl, 26, UIStyle.TEXT_MUTED, 5)
	seats_outer.add_child(seats_lbl)

	_seats_container = VBoxContainer.new()
	_seats_container.add_theme_constant_override("separation", 14)
	seats_outer.add_child(_seats_container)

	_summary_lbl = Label.new()
	_summary_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UIStyle.style_label(_summary_lbl, 28, UIStyle.TEXT_PRIMARY, 6)
	vb.add_child(_summary_lbl)

	var start_btn := Button.new()
	start_btn.text = "START HEIST MATCH"
	start_btn.custom_minimum_size = Vector2(0, 150)
	start_btn.add_theme_font_size_override("font_size", 50)
	UIStyle.style_button(start_btn, UIStyle.GOLD, true, 28)
	start_btn.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		var humans: Array[int] = []
		for s in _get_active_seats():
			if bool(_seat_is_human.get(s, false)):
				humans.append(s)
		AppRouter.start_match(_room_size, humans)
	)
	vb.add_child(start_btn)


func _get_active_seats() -> Array[int]:
	if _room_size == 2:
		return [0, 2]
	return [0, 1, 2, 3]


func _refresh_room_ui() -> void:
	UIStyle.style_button(_btn_2p, UIStyle.COBALT if _room_size == 2 else Color(0.18, 0.22, 0.34), false, 16)
	UIStyle.style_button(_btn_4p, UIStyle.GOLD if _room_size == 4 else Color(0.18, 0.22, 0.34), _room_size == 4, 16)

	for child in _seats_container.get_children():
		child.queue_free()

	var active := _get_active_seats()
	for meta in SEAT_META:
		var seat_idx: int = int(meta["seat"])
		var is_active: bool = active.has(seat_idx)
		var row_panel := PanelContainer.new()
		var border_col: Color = meta["color"] if is_active else Color(0.25, 0.28, 0.35, 0.4)
		var bg_col: Color = Color(0.14, 0.18, 0.28, 0.95) if is_active else Color(0.08, 0.10, 0.15, 0.65)
		row_panel.add_theme_stylebox_override("panel", UIStyle.make_panel_style(bg_col, border_col, 22, 4, 8, 14, 10))
		_seats_container.add_child(row_panel)

		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 16)
		row_panel.add_child(hb)

		var avatar := Icons.make_rect("avatar_" + String(SEAT_KEYS[seat_idx]), Vector2(150, 150))
		if not is_active:
			avatar.modulate = Color(0.4, 0.42, 0.48, 0.8)
		hb.add_child(avatar)

		var name_lbl := Label.new()
		name_lbl.text = String(meta["name"])
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UIStyle.style_label(name_lbl, 34, (meta["color"] as Color).lightened(0.3) if is_active else UIStyle.TEXT_MUTED, 7)
		hb.add_child(name_lbl)

		var toggle_btn := Button.new()
		toggle_btn.custom_minimum_size = Vector2(220, 96)
		toggle_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		toggle_btn.add_theme_font_size_override("font_size", 30)
		if not is_active:
			toggle_btn.text = "SEALED"
			toggle_btn.disabled = true
			UIStyle.style_button(toggle_btn, Color(0.2, 0.22, 0.28), false, 12)
		else:
			var is_human: bool = bool(_seat_is_human.get(seat_idx, false))
			toggle_btn.text = "HUMAN" if is_human else "BOT"
			UIStyle.style_button(toggle_btn, UIStyle.EMERALD if is_human else Color(0.28, 0.33, 0.46), is_human, 12)
			toggle_btn.pressed.connect(func() -> void:
				AudioManager.play_ui_click()
				_seat_is_human[seat_idx] = not bool(_seat_is_human.get(seat_idx, false))
				_refresh_room_ui()
			)
		hb.add_child(toggle_btn)

	if _room_size == 2:
		_summary_lbl.text = "1v1 Heist Duel: Blue vs Yellow\nBank 150 coins or lead after 16 rounds"
	else:
		_summary_lbl.text = "4P Battle Royale: all 4 crews\nBank 200 coins or lead after 18 rounds"


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		AppRouter.go_to_main_menu()
