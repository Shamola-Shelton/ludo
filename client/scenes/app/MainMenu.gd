extends Control

## Main Menu matching docs/art-reference: live 3D vault hero (Blender assets), profile and
## currency bar, LUDO:HEIST logo + ribbon, Battle Royale / Heist Duel / Private Room / Practice
## CTAs and a bottom navigation bar (post-launch features shown as coming soon).

var _modal_overlay: Control = null


func _ready() -> void:
	_build_ui()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = UIStyle.BG_DARK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	# 1. Live 3D hero: open bank vault, the four crews and their loot (Blender assets)
	var hero_box := SubViewportContainer.new()
	hero_box.stretch = true
	hero_box.set_anchors_preset(Control.PRESET_TOP_WIDE)
	hero_box.anchor_bottom = 0.64
	hero_box.offset_bottom = 0
	hero_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hero_box)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	hero_box.add_child(vp)
	vp.add_child(MenuHero3D.new())

	# Fade the hero into the button area
	var fade := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(UIStyle.BG_DARK, 0.0))
	grad.set_color(1, UIStyle.BG_DARK)
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	fade.texture = gt
	fade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fade.stretch_mode = TextureRect.STRETCH_SCALE
	fade.set_anchors_preset(Control.PRESET_TOP_WIDE)
	fade.anchor_top = 0.54
	fade.anchor_bottom = 0.645
	fade.offset_top = 0
	fade.offset_bottom = 0
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fade)

	var safe := SafeAreaContainer.new()
	safe.base_margin_left = 34
	safe.base_margin_right = 34
	safe.base_margin_top = 30
	safe.base_margin_bottom = 26
	safe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	safe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(safe)

	var root_vb := VBoxContainer.new()
	root_vb.add_theme_constant_override("separation", 20)
	root_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe.add_child(root_vb)

	# 2. Profile / currency bar
	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 14)
	root_vb.add_child(top_bar)

	var profile := PanelContainer.new()
	profile.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	profile.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#24406E"), Color("#5C8BD6"), 22, 3, 6, 10, 6))
	top_bar.add_child(profile)
	var prof_row := HBoxContainer.new()
	prof_row.add_theme_constant_override("separation", 12)
	profile.add_child(prof_row)
	prof_row.add_child(Icons.make_rect("avatar_blue", Vector2(96, 96)))
	var lv_vb := VBoxContainer.new()
	lv_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	prof_row.add_child(lv_vb)
	var lv := Label.new()
	lv.text = "LV. 1"
	UIStyle.style_label(lv, 34, UIStyle.TEXT_PRIMARY, 7)
	lv_vb.add_child(lv)
	var xp := ProgressBar.new()
	xp.custom_minimum_size = Vector2(170, 20)
	xp.value = 15
	xp.show_percentage = false
	xp.add_theme_stylebox_override("background", UIStyle.make_panel_style(Color("#0E1626"), Color("#0E1626"), 10, 0, 0, 0, 0))
	xp.add_theme_stylebox_override("fill", UIStyle.make_panel_style(UIStyle.EMERALD, UIStyle.EMERALD, 10, 0, 0, 0, 0))
	lv_vb.add_child(xp)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(sp)

	var right_vb := VBoxContainer.new()
	right_vb.add_theme_constant_override("separation", 10)
	top_bar.add_child(right_vb)
	var cur_row := HBoxContainer.new()
	cur_row.add_theme_constant_override("separation", 12)
	right_vb.add_child(cur_row)
	cur_row.add_child(_currency_pill("coin", "0"))
	cur_row.add_child(_currency_pill("gem", "0"))
	var util_row := HBoxContainer.new()
	util_row.alignment = BoxContainer.ALIGNMENT_END
	util_row.add_theme_constant_override("separation", 10)
	right_vb.add_child(util_row)

	var sfx_btn := _small_btn("🔊" if SettingsStore.sfx_enabled else "🔇")
	sfx_btn.pressed.connect(func() -> void:
		SettingsStore.sfx_enabled = not SettingsStore.sfx_enabled
		SettingsStore.save_settings()
		sfx_btn.text = "🔊" if SettingsStore.sfx_enabled else "🔇"
	)
	util_row.add_child(sfx_btn)
	var help_btn := _small_btn("?")
	help_btn.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_show_tutorial_modal()
	)
	util_row.add_child(help_btn)
	var settings_btn := _small_btn("⚙")
	settings_btn.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_show_settings_modal()
	)
	util_row.add_child(settings_btn)

	# 3. Logo
	var logo_vb := VBoxContainer.new()
	logo_vb.add_theme_constant_override("separation", -18)
	logo_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_vb.add_child(logo_vb)
	var title := Label.new()
	title.text = "LUDO:HEIST"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_label(title, 132, UIStyle.GOLD, 26)
	title.add_theme_color_override("font_outline_color", Color("#5A2C06"))
	title.add_theme_constant_override("shadow_offset_y", 10)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	logo_vb.add_child(title)
	var ribbon := UIStyle.make_ribbon("BATTLE ROYALE", 46)
	ribbon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var main_panel := ribbon.get_child(ribbon.get_child_count() - 1) as PanelContainer
	main_panel.add_theme_stylebox_override("panel", UIStyle.make_panel_style(UIStyle.CRIMSON, Color("#7E1A12"), 14, 4, 10, 40, 8))
	(ribbon.get_meta("label") as Label).add_theme_color_override("font_outline_color", Color("#5E130C"))
	logo_vb.add_child(ribbon)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_vb.add_child(spacer)

	var tagline := Label.new()
	tagline.text = "Steal. Attack. Escape. Get rich."
	tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_label(tagline, 30, UIStyle.TEXT_MUTED, 6)
	root_vb.add_child(tagline)

	# 4. Play CTAs (reference layout)
	var play_4p := Button.new()
	play_4p.text = "BATTLE ROYALE (4P)\n▶ PLAY"
	play_4p.custom_minimum_size = Vector2(0, 200)
	play_4p.add_theme_font_size_override("font_size", 52)
	UIStyle.style_button(play_4p, UIStyle.GOLD, true, 30)
	play_4p.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		AppRouter.go_to_room_setup(4)
	)
	root_vb.add_child(play_4p)

	var play_1v1 := Button.new()
	play_1v1.text = "HEIST DUEL (1v1)"
	play_1v1.custom_minimum_size = Vector2(0, 130)
	play_1v1.add_theme_font_size_override("font_size", 46)
	UIStyle.style_button(play_1v1, UIStyle.COBALT, false, 26)
	play_1v1.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		AppRouter.go_to_room_setup(2)
	)
	root_vb.add_child(play_1v1)

	var quick_row := HBoxContainer.new()
	quick_row.add_theme_constant_override("separation", 18)
	root_vb.add_child(quick_row)

	var priv_btn := Button.new()
	priv_btn.text = "PRIVATE ROOM"
	priv_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	priv_btn.custom_minimum_size = Vector2(0, 112)
	priv_btn.add_theme_font_size_override("font_size", 34)
	UIStyle.style_button(priv_btn, UIStyle.EMERALD, false, 24)
	priv_btn.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		AppRouter.go_to_room_setup(4)
	)
	quick_row.add_child(priv_btn)

	var prac_btn := Button.new()
	prac_btn.text = "PRACTICE"
	prac_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prac_btn.custom_minimum_size = Vector2(0, 112)
	prac_btn.add_theme_font_size_override("font_size", 34)
	UIStyle.style_button(prac_btn, UIStyle.ORANGE, false, 24)
	prac_btn.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		AppRouter.start_match(2, [0])
	)
	quick_row.add_child(prac_btn)

	# 5. Bottom navigation (post-launch features, shown as coming soon)
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 12)
	root_vb.add_child(nav)
	for item in [["COSMETICS", "avatar_red"], ["LEADERBOARD", "royal_treasure"], ["MISSIONS", "gadget_crate"]]:
		var nb := Button.new()
		nb.text = String(item[0])
		nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nb.custom_minimum_size = Vector2(0, 124)
		nb.add_theme_font_size_override("font_size", 24)
		nb.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		nb.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nb.icon = Icons.get_icon(String(item[1]))
		nb.expand_icon = true
		nb.add_theme_constant_override("icon_max_width", 60)
		nb.disabled = true
		nb.tooltip_text = "Coming soon"
		UIStyle.style_button(nb, Color("#2A3552"), false, 18)
		nb.add_theme_color_override("font_disabled_color", Color(0.85, 0.88, 0.95, 0.85))
		nav.add_child(nb)


func _currency_pill(icon_name: String, value: String) -> Control:
	var pill := PanelContainer.new()
	pill.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color(0.06, 0.09, 0.16, 0.85), Color(0.3, 0.36, 0.5), 30, 2, 2, 12, 4))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	pill.add_child(row)
	row.add_child(Icons.make_rect(icon_name, Vector2(56, 56)))
	var lbl := Label.new()
	lbl.text = value
	lbl.custom_minimum_size = Vector2(90, 0)
	UIStyle.style_label(lbl, 34, UIStyle.TEXT_PRIMARY, 6)
	row.add_child(lbl)
	return pill


func _small_btn(glyph: String) -> Button:
	var b := Button.new()
	b.text = glyph
	b.custom_minimum_size = Vector2(80, 76)
	b.add_theme_font_size_override("font_size", 30)
	UIStyle.style_button(b, Color("#2A3552"), false, 18)
	return b


func _close_modal() -> void:
	if _modal_overlay != null:
		_modal_overlay.queue_free()
		_modal_overlay = null


func _make_modal(heading: String) -> VBoxContainer:
	_close_modal()
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.0, 0.0, 0.0, 0.78)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	_modal_overlay = backdrop

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(860, 0)
	card.add_theme_stylebox_override("panel", UIStyle.make_panel_style(UIStyle.PANEL_BG, UIStyle.GOLD, 24, 3))
	center.add_child(card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 18)
	card.add_child(vb)

	var lbl := Label.new()
	lbl.text = heading
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 36)
	lbl.add_theme_color_override("font_color", UIStyle.GOLD)
	vb.add_child(lbl)
	return vb


func _show_tutorial_modal() -> void:
	var vb := _make_modal("HOW TO PLAY — 60s HEIST GUIDE")
	var rules_text := (
		"1. WIN THE HEIST: Be first to bank 110 coins (1v1) or 140 coins (4P), OR be the last crew with active tokens!\n\n"
		+ "2. CARRY vs BANK: Land on gold bags (10), diamond chests (30) and the crown (100) to CARRY loot (max 2 per thief). Carried loot can be stolen! Move clockwise and pass through YOUR coloured Vault Gate arch to BANK it safely.\n\n"
		+ "3. CAPTURE & MOMENTUM: Landing on an unprotected enemy eliminates them, drops their loot, and grants a BONUS ROLL! Deploy tiles are safe from capture.\n\n"
		+ "4. FOUR LAUNCH GADGETS (Max 2 held):\n"
		+ "   BLASTER: Eliminate an enemy within 3 tiles.\n"
		+ "   DYNAMITE: Trap a tile within 4 tiles. Blows up after the next player's turn.\n"
		+ "   SMOKE BOMB: Blaster can't target you until your next turn.\n"
		+ "   SHIELD: Absorbs 1 Blaster or Dynamite hit.\n\n"
		+ "5. ROYAL VAULT: The centre joins all 4 lanes. Land exactly on it to stop; with steps left you cross it and exit down another lane. Only one rival can be taken out there per landing.\n\n"
		+ "6. GRAND HEIST: Mid-match the crown appears in the Royal Vault. Land exactly on it to grab the 100-coin crown, then get it home through your gate!"
	)
	var body := Label.new()
	body.text = rules_text
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 23)
	body.add_theme_color_override("font_color", UIStyle.TEXT_PRIMARY)
	vb.add_child(body)

	var close_btn := Button.new()
	close_btn.text = "GOT IT — LET'S STEAL!"
	close_btn.custom_minimum_size = Vector2(0, 80)
	close_btn.add_theme_font_size_override("font_size", 28)
	UIStyle.style_button(close_btn, UIStyle.GOLD, true, 16)
	close_btn.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_close_modal()
	)
	vb.add_child(close_btn)


func _show_settings_modal() -> void:
	var vb := _make_modal("SETTINGS")
	var sfx_check := CheckButton.new()
	sfx_check.text = "Sound Effects (SFX)"
	sfx_check.button_pressed = SettingsStore.sfx_enabled
	sfx_check.add_theme_font_size_override("font_size", 28)
	sfx_check.toggled.connect(func(on: bool) -> void:
		SettingsStore.sfx_enabled = on
		SettingsStore.save_settings()
	)
	vb.add_child(sfx_check)

	var speed_lbl := Label.new()
	speed_lbl.text = "Bot Turn Speed: %.2fs" % SettingsStore.bot_turn_delay
	speed_lbl.add_theme_font_size_override("font_size", 26)
	vb.add_child(speed_lbl)

	var speed_slider := HSlider.new()
	speed_slider.min_value = 0.15
	speed_slider.max_value = 1.0
	speed_slider.step = 0.05
	speed_slider.value = SettingsStore.bot_turn_delay
	speed_slider.value_changed.connect(func(val: float) -> void:
		SettingsStore.bot_turn_delay = val
		speed_lbl.text = "Bot Turn Speed: %.2fs" % val
		SettingsStore.save_settings()
	)
	vb.add_child(speed_slider)

	var close_btn := Button.new()
	close_btn.text = "DONE"
	close_btn.custom_minimum_size = Vector2(0, 76)
	close_btn.add_theme_font_size_override("font_size", 28)
	UIStyle.style_button(close_btn, UIStyle.GOLD, true, 16)
	close_btn.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_close_modal()
	)
	vb.add_child(close_btn)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if _modal_overlay != null:
			_close_modal()
		else:
			get_tree().quit()
