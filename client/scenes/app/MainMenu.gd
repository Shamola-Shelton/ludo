extends AppScreen

## Main menu: live 3D vault scene, the player's real profile, and one tap to a match.
## Portrait stacks everything; landscape puts the controls in a column beside the scene.

const COLUMN_WIDTH := 660.0
const HERO_STILL := "res://assets/ui/hero_still.webp"

var _hero: SubViewportContainer = null   # kept between rebuilds: the 3D scene is costly to make
var _hero_look := ""
var _stale := false


func has_banner() -> bool:
	return false


func _ready() -> void:
	super()
	Store.changed.connect(func() -> void: _refresh.call_deferred())
	NetClient.wallet_changed.connect(func(_msg: Dictionary) -> void: _refresh.call_deferred())
	Ads.start()
	LiveConfig.changed.connect(_on_live_config)
	if LiveConfig.must_update():
		AppRouter.go_to_update.call_deferred()
	elif _can_suggest_update():
		_show_update()
	# Asked once, after the player knows the game. Saying no changes nothing.
	elif ProfileStore.matches > 0 and not SettingsStore.consent_asked and DisplayServer.get_name() != "headless":
		_show_consent()


## New coins or items. An open question stays open; the screen follows when it is closed.
func _refresh() -> void:
	_stale = _modal_overlay != null
	if not _stale:
		rebuild()


func close_modal() -> void:
	super()
	if _stale:
		_refresh.call_deferred()


func _on_live_config() -> void:
	if LiveConfig.must_update():
		AppRouter.go_to_update()
	elif _modal_overlay == null:
		rebuild()
		if _can_suggest_update():
			_show_update()


func _can_suggest_update() -> bool:
	return LiveConfig.update_available() and SettingsStore.update_seen != LiveConfig.text("latest_version")


## Asked once per new version. A version that is too old gets UpdateScreen instead.
func _show_update() -> void:
	SettingsStore.update_seen = LiveConfig.text("latest_version")
	SettingsStore.save_settings()
	var vb := make_modal("NEW VERSION")
	vb.add_child(make_text("A new version of the game is ready.", 38, Color.WHITE))
	vb.add_child(make_button("UPDATE", UIStyle.GOLD, 120, 48, func() -> void:
		close_modal()
		LiveConfig.open_store(), true))
	vb.add_child(make_button("LATER", Color("#3A4670"), 90, 34, close_modal))


func _room_cfg(room_size: int) -> Dictionary:
	return RulesEngine.create_default(1).ruleset["room_configs"][str(room_size)]


func rebuild() -> void:
	if not is_inside_tree():
		return
	wide = DisplayManager.landscape
	var look := "%s %s" % [wide, ProfileStore.equipped_id("outfit")]
	if look != _hero_look:
		_hero = null
		_hero_look = look
	for c in get_children():
		if c != _hero:
			c.free()
	_modal_overlay = null
	var bg := ColorRect.new()
	bg.color = UIStyle.BG_DARK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	_build_hero(wide)

	var safe := SafeAreaContainer.new()
	safe.base_margin_left = 34
	safe.base_margin_right = 34
	safe.base_margin_top = 28
	safe.base_margin_bottom = 34
	safe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	safe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(safe)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 16)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wide:
		col.size_flags_horizontal = Control.SIZE_SHRINK_END
		col.custom_minimum_size = Vector2(COLUMN_WIDTH, 0)
	safe.add_child(col)

	col.add_child(_build_top_bar())
	col.add_child(_build_logo(90 if wide else 150))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(spacer)

	if not LiveConfig.notice().is_empty():
		var board := PanelContainer.new()
		board.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#1B2547"), UIStyle.GOLD, 22, 3, 6, 20, 12))
		board.add_child(make_text(LiveConfig.notice(), 30, Color.WHITE))
		col.add_child(board)

	col.add_child(_big_button("PLAY", tr("Battle Royale: 4 crews, first to bank %d") % int(_room_cfg(4)["banked_coin_win_target"]), UIStyle.GOLD, true, 180, 84, func() -> void:
		AppRouter.start_match(4, [0] as Array[int])))

	var row := _row(col)
	row.add_child(_big_button("HEIST DUEL", tr("1 v 1, first to bank %d") % int(_room_cfg(2)["banked_coin_win_target"]), UIStyle.COBALT, false, 130, 42, func() -> void:
		AppRouter.start_match(2, [0] as Array[int])))
	row.add_child(_big_button("ONLINE", "Quick match or friends", UIStyle.EMERALD, false, 130, 42, AppRouter.go_to_online))

	var row2 := _row(col)
	var week := WeeklyHeist.current()
	row2.add_child(_big_button("WEEKLY", week["title"], UIStyle.CRIMSON, false, 118, 36, _show_weekly))
	row2.add_child(_big_button("PASS & PLAY", "One device", UIStyle.ORANGE, false, 118, 34, func() -> void: AppRouter.go_to_room_setup(4)))
	row2.add_child(_big_button("SHOP", "Hats, dice, boards", Color("#7B4FD0"), false, 118, 36, AppRouter.go_to_shop))
	col.add_child(_build_mission_strip())


func _row(col: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	col.add_child(row)
	return row


func _build_hero(wide: bool) -> void:
	if _hero != null:
		move_child(_hero, -1)
		_build_hero_fade(wide)
		return
	var hero_box := SubViewportContainer.new()
	_hero = hero_box
	hero_box.stretch = true
	hero_box.set_anchors_preset(Control.PRESET_FULL_RECT if wide else Control.PRESET_TOP_WIDE)
	if not wide:
		hero_box.anchor_bottom = 0.66
	hero_box.offset_bottom = 0
	hero_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hero_box)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	hero_box.add_child(vp)
	var hero := MenuHero3D.new()
	hero.view_shift = 3.0 if wide else 0.0
	vp.add_child(hero)
	_cover_until_drawn(hero_box)
	_build_hero_fade(wide)


## The first 3D frame takes a phone some seconds. Until then the same scene shows as a picture.
func _cover_until_drawn(hero_box: Control) -> void:
	var cover := ColorRect.new()
	cover.color = UIStyle.BG_DARK
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hero_box.add_child(cover)
	if not wide:
		var still := TextureRect.new()
		still.texture = load(HERO_STILL)
		still.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		still.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		still.mouse_filter = Control.MOUSE_FILTER_IGNORE
		still.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		cover.add_child(still)
	if DisplayServer.get_name() == "headless":
		return
	for _i in range(4):
		await RenderingServer.frame_post_draw
	if is_instance_valid(cover):
		var tween := cover.create_tween()
		tween.tween_property(cover, "modulate:a", 0.0, 0.4)
		tween.tween_callback(cover.queue_free)


## Blends the scene into the button area.
func _build_hero_fade(wide: bool) -> void:
	var fade := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(UIStyle.BG_DARK, 0.0))
	grad.set_color(1, Color(UIStyle.BG_DARK, 0.94 if wide else 1.0))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2.ZERO
	gt.fill_to = Vector2(0.4, 0) if wide else Vector2(0, 1)
	fade.texture = gt
	fade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fade.stretch_mode = TextureRect.STRETCH_SCALE
	if wide:
		fade.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
		fade.offset_left = -COLUMN_WIDTH - 240.0
		fade.offset_right = 0
	else:
		fade.set_anchors_preset(Control.PRESET_TOP_WIDE)
		fade.anchor_top = 0.55
		fade.anchor_bottom = 0.665
		fade.offset_top = 0
		fade.offset_bottom = 0
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fade)


func _build_top_bar() -> Control:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	var profile := Button.new()
	profile.custom_minimum_size = Vector2(270, 104)
	profile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UIStyle.style_button(profile, Color("#24406E"), false, 22)
	profile.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_show_profile()
	)
	bar.add_child(profile)
	var prof_row := HBoxContainer.new()
	prof_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	prof_row.offset_left = 12
	prof_row.offset_bottom = -8
	prof_row.add_theme_constant_override("separation", 12)
	prof_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	profile.add_child(prof_row)
	prof_row.add_child(Icons.make_rect("avatar_blue", Vector2(80, 80)))
	var lv_vb := VBoxContainer.new()
	lv_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	lv_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prof_row.add_child(lv_vb)
	lv_vb.add_child(make_label(tr("LEVEL %d") % ProfileStore.level(), 30, UIStyle.TEXT_PRIMARY, 7))
	var xp := ProgressBar.new()
	xp.custom_minimum_size = Vector2(140, 18)
	xp.max_value = 1.0
	xp.step = 0.001
	xp.value = ProfileStore.level_progress()
	xp.show_percentage = false
	xp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	xp.add_theme_stylebox_override("background", UIStyle._bar_style(Color("#0E1626")))
	xp.add_theme_stylebox_override("fill", UIStyle._bar_style(UIStyle.EMERALD))
	lv_vb.add_child(xp)

	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(gap)
	bar.add_child(_build_coin_button())
	var help := UIStyle.make_icon_button("ui_help", 80)
	help.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		AppRouter.go_to_school()
	)
	var sound := UIStyle.make_icon_button("ui_sound_on", 80)
	UIStyle.set_sound_icon(sound)
	sound.pressed.connect(func() -> void:
		SettingsStore.set_all_sound(not SettingsStore.sfx_enabled)
		UIStyle.set_sound_icon(sound)
		AudioManager.play_ui_click()
	)
	var gear := UIStyle.make_icon_button("ui_gear", 80)
	gear.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_show_settings_modal()
	)
	for b in [help, sound, gear]:
		(b as Button).size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.add_child(b)
	return bar


## Coins lead to the shop. A red dot means that today's gift is waiting.
func _build_coin_button() -> Control:
	var pill := make_coin_pill(ProfileStore.coins)
	pill.mouse_filter = Control.MOUSE_FILTER_STOP
	pill.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			AudioManager.play_ui_click()
			AppRouter.go_to_shop("coins"))
	for child in pill.find_children("*", "Control", true, false):
		(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ProfileStore.gift_day != Wallet.utc_day() and ProfileStore.matches > 0 and not NetClient.public_url().is_empty():
		pill.add_child(_make_dot())
	return pill


func _make_dot() -> Control:
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dot := Panel.new()
	dot.size = Vector2(30, 30)
	dot.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	dot.position = Vector2(-10, -14)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot.add_theme_stylebox_override("panel", UIStyle.make_panel_style(UIStyle.CRIMSON, Color.WHITE, 15, 3, 0))
	holder.add_child(dot)
	return holder


func _build_logo(font_size: int) -> Control:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", -16)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title := Label.new()
	title.text = "LUDO:HEIST"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_label(title, font_size, UIStyle.GOLD, 30)
	title.add_theme_color_override("font_outline_color", Color("#6B3305"))
	title.add_theme_constant_override("shadow_offset_y", 10)
	title.add_theme_constant_override("shadow_outline_size", 30)
	title.add_theme_color_override("font_shadow_color", Color(0.14, 0.05, 0.0, 0.9))
	vb.add_child(title)
	var ribbon := UIStyle.make_ribbon("BATTLE ROYALE", int(font_size * 0.32))
	ribbon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var panel := ribbon.get_child(ribbon.get_child_count() - 1) as PanelContainer
	panel.add_theme_stylebox_override("panel", UIStyle.make_panel_style(UIStyle.CRIMSON, Color("#7E1A12"), 14, 4, 10, 40, 8))
	(ribbon.get_meta("label") as Label).add_theme_color_override("font_outline_color", Color("#5E130C"))
	vb.add_child(ribbon)
	return vb


func _big_button(title: String, subtitle: String, col: Color, dark: bool, height: int, title_size: int, on_press: Callable) -> Button:
	var b := Button.new()
	b.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		on_press.call()
	)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, height)
	UIStyle.style_button(b, col, dark, 30)
	var vb := VBoxContainer.new()
	vb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vb.offset_bottom = -8
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", -2)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(vb)
	var t := Label.new()
	t.text = title
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_label(t, title_size, Color.WHITE, 12)
	t.add_theme_color_override("font_outline_color", col.darkened(0.6))
	vb.add_child(t)
	var sub := Label.new()
	sub.text = subtitle
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_body(sub, 25 if height < 140 else 30, Color("#3A2406") if dark else Color(1, 1, 1, 0.92))
	vb.add_child(sub)
	b.resized.connect(func() -> void:
		UIStyle.fit_width(t, b.size.x - 20.0)
		UIStyle.fit_width(sub, b.size.x - 20.0)
	)
	return b


## Today's missions at a glance; tap for the details.
func _build_mission_strip() -> Control:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 112)
	UIStyle.style_button(btn, Color("#202B52"), false, 24)
	btn.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_show_missions()
	)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 20
	row.offset_right = -20
	row.offset_bottom = -8
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(row)
	for m in ProfileStore.todays_missions():
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.alignment = BoxContainer.ALIGNMENT_CENTER
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(cell)
		var t := make_text(ProfileStore.mission_text(m), 24, Color.WHITE)
		t.autowrap_mode = TextServer.AUTOWRAP_OFF
		t.clip_text = true
		cell.add_child(t)
		cell.add_child(_mission_bar(m))
	return btn


func _mission_bar(m: Dictionary) -> ProgressBar:
	var done := ProfileStore.mission_paid.has(m["id"])
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 16)
	bar.max_value = int(m["goal"])
	bar.value = int(m["goal"]) if done else int(ProfileStore.mission_progress.get(m["id"], 0))
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", UIStyle._bar_style(Color("#0E1626")))
	bar.add_theme_stylebox_override("fill", UIStyle._bar_style(UIStyle.EMERALD if done else UIStyle.GOLD))
	return bar


# ------------------------------------------------------------------------------
# Modals
# ------------------------------------------------------------------------------

func _show_missions() -> void:
	var vb := make_modal("TODAY'S MISSIONS")
	for m in ProfileStore.todays_missions():
		var done := ProfileStore.mission_paid.has(m["id"])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 20)
		vb.add_child(row)
		var left := VBoxContainer.new()
		left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(left)
		var t := make_text(ProfileStore.mission_text(m), 36, Color.WHITE)
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		left.add_child(t)
		left.add_child(_mission_bar(m))
		var reward := make_label("DONE" if done else "+%d" % int(m["reward"]), 40, UIStyle.EMERALD if done else UIStyle.GOLD, 8)
		reward.custom_minimum_size = Vector2(150, 0)
		row.add_child(reward)
	vb.add_child(make_text("Rewards are paid at the end of the match. New missions every day.", 28))
	add_close_button(vb, "DONE")


func _show_weekly() -> void:
	var week := WeeklyHeist.current()
	var vb := make_modal("WEEKLY HEIST")
	vb.add_child(make_label(week["title"], 60, UIStyle.CRIMSON.lightened(0.25), 12))
	vb.add_child(make_text(week["text"], 38, Color.WHITE))
	var won := ProfileStore.weekly_won == WeeklyHeist.week_number()
	vb.add_child(make_text("You won this week's heist!" if won else tr("First win this week pays %d coins.") % ProfileStore.WEEKLY_REWARD, 32))
	vb.add_child(make_text(tr("Days until the next heist: %d") % WeeklyHeist.days_left(), 28))
	vb.add_child(make_button("PLAY", UIStyle.GOLD, 120, 52, AppRouter.start_weekly, true))
	vb.add_child(make_button("CLOSE", Color("#3A4670"), 84, 32, close_modal))


func _show_profile() -> void:
	var vb := make_modal(ProfileStore.display_name())
	var rows := [
		["Level", str(ProfileStore.level())], ["Matches", str(ProfileStore.matches)], ["Wins", str(ProfileStore.wins)],
		["Win streak", str(ProfileStore.streak)], ["Best bank", str(ProfileStore.best_bank)],
	]
	if not ProfileStore.rating_season.is_empty():
		rows.append(["Season rank", "%s  %d" % [tr(ProfileStore.rank_name()), ProfileStore.rating]])
	for r in rows:
		var row := HBoxContainer.new()
		vb.add_child(row)
		var k := make_text(r[0], 36)
		k.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(k)
		row.add_child(make_label(r[1], 40))
	if ProfileStore.account:
		vb.add_child(make_text("Signed in with Google: your coins and items are safe.", 30, Color("#7CFF9B")))
		var out := make_button("SIGN OUT", Color("#3A4670"), 84, 32, func() -> void: pass)
		out.pressed.connect(func() -> void:
			if out.has_meta("armed"):
				Store.sign_out()
				rebuild.call_deferred()
			else:
				out.set_meta("armed", true)
				out.text = "TAP AGAIN TO SIGN OUT")
		vb.add_child(out)
	elif Store.available():
		vb.add_child(make_button("SIGN IN WITH GOOGLE", UIStyle.COBALT, 100, 38, func() -> void:
			close_modal()
			Store.sign_in()))
		vb.add_child(make_text("Keeps your coins and items safe if you lose this phone.", 28))
	add_close_button(vb, "DONE")


func _show_settings_modal() -> void:
	var vb := make_modal("SETTINGS")
	_add_toggle(vb, "Sound effects", "sfx_enabled")
	_add_toggle(vb, "Music", "music_enabled")
	if OS.has_feature("mobile"):
		_add_toggle(vb, "Vibration", "vibration_enabled")
	_add_choice(vb, "Bot skill", "bot_skill", {"easy": "EASY", "normal": "NORMAL", "hard": "HARD"})
	_add_choice(vb, "Bot speed", "bot_turn_delay", {0.8: "SLOW", 0.45: "NORMAL", 0.15: "FAST"})
	var langs := {"": "AUTO"}
	langs.merge(SettingsStore.LANGUAGES)
	_add_choice(vb, "Graphics", "graphics", {"auto": "AUTO", "high": "SHARP", "low": "SMOOTH"}, func() -> void: SettingsStore.auto_quality = 0)
	_add_choice(vb, "Language", "language", langs, func() -> void:
		SettingsStore.apply_language()
		_reopen_settings())

	vb.add_child(make_label("COMFORT", 36, UIStyle.GOLD, 8))
	_add_toggle(vb, "Crew symbols (colour-blind help)", "crew_symbols")
	_add_toggle(vb, "Larger text", "large_text", _reopen_settings)
	_add_toggle(vb, "Left-handed layout", "left_handed")
	_add_toggle(vb, "Less motion", "reduced_motion")

	if Telemetry.has_news():
		_add_toggle(vb, "News and events", "news")

	vb.add_child(make_label("PRIVACY", 36, UIStyle.GOLD, 8))
	_add_toggle(vb, "Share diagnostics", "share_diagnostics", func() -> void:
		SettingsStore.consent_asked = true
		SettingsStore.save_settings()
		if not SettingsStore.share_diagnostics:
			Telemetry.forget_everything())
	vb.add_child(make_button("WHAT IS STORED?", Color("#3A4670"), 80, 30, _show_privacy))
	add_close_button(vb, "DONE")


func _reopen_settings() -> void:
	rebuild.call_deferred()
	_show_settings_modal.call_deferred()


func _show_privacy() -> void:
	var vb := make_modal("YOUR DATA")
	for line in [
			"Your progress and settings are saved on this device. Android can keep a copy in your Google backup.",
			"Online play sends a random id made by the game, the name you typed and your hat and dice. Nothing else.",
			"Coins and items are kept on our server under that id. If you sign in with Google, only a scrambled account number is added, never your name or email. Google Play and RevenueCat handle payments; we never see your card.",
			"If you switch on diagnostics, crashes, screens you open and match results go to Google Firebase with a random number, never with your name.",
			"Ads come from Google AdMob, which can use your phone's advertising id. You can reset or delete that id in Android's settings. The game never asks for your location or contacts."]:
		var t := make_text(line, 32)
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		vb.add_child(t)
	if Ads.has_choices():
		vb.add_child(make_button("AD CHOICES", Color("#3A4670"), 80, 30, Ads.show_choices))
	var wipe := make_button("DELETE MY DATA", UIStyle.CRIMSON, 90, 34, func() -> void: pass)
	wipe.pressed.connect(func() -> void:
		if wipe.has_meta("armed"):
			Telemetry.forget_everything()
			NetClient.forget_me()
			ProfileStore.reset()
			rebuild.call_deferred()
		else:
			wipe.set_meta("armed", true)
			wipe.text = "TAP AGAIN TO DELETE EVERYTHING"
	)
	vb.add_child(wipe)
	add_close_button(vb, "DONE")


func _show_consent() -> void:
	var vb := make_modal("HELP FIX BUGS?")
	vb.add_child(make_text("May the game send anonymous crash reports and match results to its makers? You can change this any time in Settings.", 36))
	for choice in [[true, "YES, SHARE"], [false, "NO THANKS"]]:
		var yes := bool(choice[0])
		vb.add_child(make_button(choice[1], UIStyle.COBALT, 104, 40, func() -> void:
			SettingsStore.share_diagnostics = yes
			SettingsStore.consent_asked = true
			SettingsStore.save_settings()
			close_modal()))


func _add_toggle(vb: VBoxContainer, text: String, property: String, after: Callable = Callable()) -> void:
	_add_choice(vb, text, property, {true: "ON", false: "OFF"}, after)


## One button that steps through the options.
func _add_choice(vb: VBoxContainer, text: String, property: String, options: Dictionary, after: Callable = Callable()) -> void:
	var row := HBoxContainer.new()
	vb.add_child(row)
	var lbl := make_text(text, 34, Color.WHITE)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(lbl)
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(250, 76)
	btn.add_theme_font_size_override("font_size", 32)
	var keys := options.keys()
	var paint := func() -> void:
		var v: Variant = SettingsStore.get(property)
		btn.text = String(options.get(v, "CUSTOM"))
		UIStyle.style_button(btn, Color("#3A4670") if v is bool and not v else (UIStyle.EMERALD if v is bool else UIStyle.COBALT), false, 22)
	paint.call()
	btn.pressed.connect(func() -> void:
		SettingsStore.set(property, keys[(keys.find(SettingsStore.get(property)) + 1) % keys.size()])
		SettingsStore.save_settings()
		paint.call()
		AudioManager.play_ui_click()
		if after.is_valid():
			after.call()
	)
	row.add_child(btn)


func go_back() -> void:
	get_tree().quit()
