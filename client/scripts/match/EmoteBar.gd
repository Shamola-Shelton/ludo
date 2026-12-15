class_name EmoteBar
extends Control

## Six ready-made reactions. There is no free text chat on purpose: nothing to moderate.

signal chosen(id: int)

const EMOTES: Array[String] = ["HAHA!", "NICE ONE!", "NO WAY!", "SORRY!", "HURRY UP!", "GOOD GAME"]
const COOLDOWN_MS := 2500

var _cards: Dictionary
var _popup: PanelContainer
var _last_sent := -COOLDOWN_MS


func setup(frame: Control, landscape: bool, cards: Dictionary, with_button: bool) -> void:
	_cards = cards
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not with_button:
		return
	var lefty := SettingsStore.left_handed
	var btn := UIStyle.make_icon_button("ui_emote", 84)
	btn.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_popup.visible = not _popup.visible
	)
	_popup = PanelContainer.new()
	_popup.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#1B2547"), UIStyle.GOLD, 26, 4, 8, 16, 14))
	_popup.visible = false
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	_popup.add_child(grid)
	for i in range(EMOTES.size()):
		var b := Button.new()
		b.text = EMOTES[i]
		b.custom_minimum_size = Vector2(250, 84)
		b.add_theme_font_size_override("font_size", 32)
		UIStyle.style_button(b, UIStyle.COBALT, false, 20)
		b.pressed.connect(_send.bind(i))
		grid.add_child(b)

	# Portrait: just above the tray, in the corner the rounded board leaves empty.
	# Landscape: top of the action column, opposite the sound and menu buttons.
	var on_left := lefty if landscape else not lefty
	if landscape:
		btn.set_anchors_preset(Control.PRESET_TOP_LEFT if lefty else Control.PRESET_TOP_RIGHT)
		btn.offset_left = 0.0 if lefty else -372.0
		btn.offset_top = 0.0
	else:
		btn.set_anchors_preset(Control.PRESET_BOTTOM_LEFT if on_left else Control.PRESET_BOTTOM_RIGHT)
		btn.offset_left = 0.0 if on_left else -84.0
		btn.offset_top = -272.0
	btn.offset_right = btn.offset_left + 84.0
	btn.offset_bottom = btn.offset_top + 84.0
	frame.add_child(btn)

	if landscape:
		_popup.set_anchors_preset(Control.PRESET_TOP_LEFT if on_left else Control.PRESET_TOP_RIGHT)
		_popup.grow_vertical = Control.GROW_DIRECTION_END
		_popup.offset_top = 100.0
	else:
		_popup.set_anchors_preset(Control.PRESET_BOTTOM_LEFT if on_left else Control.PRESET_BOTTOM_RIGHT)
		_popup.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_popup.offset_top = -290.0
	_popup.offset_bottom = _popup.offset_top
	_popup.grow_horizontal = Control.GROW_DIRECTION_END if on_left else Control.GROW_DIRECTION_BEGIN
	frame.add_child(_popup)


func _send(id: int) -> void:
	_popup.visible = false
	if Time.get_ticks_msec() - _last_sent < COOLDOWN_MS:
		return
	_last_sent = Time.get_ticks_msec()
	chosen.emit(id)


## Speech bubble popping out of the crew's card.
func show_emote(seat: int, id: int) -> void:
	if not _cards.has(seat) or id < 0 or id >= EMOTES.size():
		return
	var card: Control = _cards[seat]["root"]
	var bubble := PanelContainer.new()
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#FFFDF3"), Color("#2A3052"), 26, 4, 8, 22, 8))
	var lbl := Label.new()
	lbl.text = EMOTES[id]
	UIStyle.style_label(lbl, 44, Color("#22284A"), 0)
	lbl.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	bubble.add_child(lbl)
	add_child(bubble)
	bubble.reset_size()
	var pos := card.position + card.size * card.scale * Vector2(0.5, 0.1) - bubble.size * Vector2(0.5, 1.0)
	bubble.position = pos.clamp(Vector2(10, 10), get_viewport_rect().size - bubble.size - Vector2(10, 10))
	bubble.pivot_offset = bubble.size * Vector2(0.5, 1.0)
	bubble.scale = Vector2.ONE * 0.2
	AudioManager.play("pop", 0.8, 0.1)
	var tw := bubble.create_tween()
	tw.tween_property(bubble, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(1.7)
	tw.tween_property(bubble, "modulate:a", 0.0, 0.25)
	tw.tween_callback(bubble.queue_free)
