class_name AppScreen
extends Control

## Base for menu screens: dark background, safe area, a header with a back button, and an
## automatic rebuild when the window changes between portrait and landscape.
## Subclasses override _build(body, wide).

const MAX_WIDTH := 1500.0

var wide := false
var _modal_overlay: Control = null
var _safe: SafeAreaContainer = null


func _ready() -> void:
	AudioManager.play_music("menu")
	Store.notice.connect(_show_notice)
	NetClient.account_found.connect(_ask_account)
	if has_banner():
		Ads.banner_changed.connect(_make_room_for_banner)
		Ads.show_banner()
	DisplayManager.layout_changed.connect(func(_l: bool) -> void: rebuild.call_deferred())
	rebuild()


func rebuild() -> void:
	if not is_inside_tree():
		return
	for c in get_children():
		c.free()
	_modal_overlay = null
	wide = DisplayManager.landscape
	var bg := ColorRect.new()
	bg.color = Color("#141C3C")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var side := maxi(36, int((get_viewport_rect().size.x - MAX_WIDTH) * 0.5))
	var safe := SafeAreaContainer.new()
	safe.base_margin_left = side
	safe.base_margin_right = side
	safe.base_margin_top = 36
	safe.base_margin_bottom = 40 + _banner_room()
	_safe = safe
	safe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(safe)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 18 if wide else 28)
	safe.add_child(body)
	_build(body)


func _build(_body: VBoxContainer) -> void:
	pass


## Screens that show an ad banner at the bottom. Buttons keep a distance from it.
func has_banner() -> bool:
	return true


func _banner_room() -> int:
	if Ads.banner_height == 0 or not has_banner():
		return 0
	return int(Ads.banner_height * get_viewport_rect().size.y / float(DisplayServer.window_get_size().y))


func _make_room_for_banner() -> void:
	if _safe == null:
		return
	_safe.base_margin_bottom = 40 + _banner_room()
	_safe._apply_safe_area()


func _show_notice(title: String, text: String) -> void:
	var vb := make_modal(title)
	vb.add_child(make_text(text, 38, Color.WHITE))
	add_close_button(vb, "OK")


## This Google account already has a thief, on another phone.
func _ask_account(found: Dictionary) -> void:
	var vb := make_modal("WELCOME BACK!")
	vb.add_child(make_text(tr("This Google account already has a thief: %s, with %d coins. Continue with that one? What you did on this phone as a guest is replaced.") % [String(found["name"]), int(found["coins"])], 36, Color.WHITE))
	vb.add_child(make_button("YES, CONTINUE", UIStyle.GOLD, 120, 44, func() -> void:
		close_modal()
		Store.use_found_account(), true))
	vb.add_child(make_button("NO THANKS", Color("#3A4670"), 90, 34, func() -> void:
		close_modal()
		Store.refuse_found_account()))


## Where the back button and Android's back gesture lead.
func go_back() -> void:
	AppRouter.go_to_main_menu()


func add_header(body: VBoxContainer, text: String, right: Control = null) -> void:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 16)
	body.add_child(header)
	var back := UIStyle.make_icon_button("ui_back", 92)
	back.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		go_back()
	)
	header.add_child(back)
	var title := make_label(text, 64, UIStyle.GOLD, 14)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	if right == null:
		right = Control.new()
		right.custom_minimum_size = Vector2(92, 0)
	header.add_child(right)


static func make_label(text: String, font_size: int, color: Color = UIStyle.TEXT_PRIMARY, outline: int = 8) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_label(l, font_size, color, outline)
	return l


static func make_text(text: String, font_size: int = 32, color: Color = Color("#CBD6F5")) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UIStyle.style_body(l, font_size, color)
	return l


static func make_button(text: String, color: Color, height: float, font_size: int, on_press: Callable, dark: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, height)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", font_size)
	UIStyle.style_button(b, color, dark, 26)
	b.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		on_press.call()
	)
	return b


static func make_field(placeholder: String, text: String, max_length: int, font_size: int = 48) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.text = text
	e.max_length = max_length
	e.alignment = HORIZONTAL_ALIGNMENT_CENTER
	e.custom_minimum_size = Vector2(0, 110)
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.add_theme_font_override("font", UIStyle.get_display_font())
	e.add_theme_font_size_override("font_size", font_size)
	e.add_theme_stylebox_override("normal", UIStyle.make_panel_style(Color("#0D1430"), Color("#3C4D86"), 24, 4, 4, 20, 8))
	e.add_theme_stylebox_override("focus", UIStyle.make_panel_style(Color("#0D1430"), UIStyle.GOLD, 24, 4, 4, 20, 8))
	return e


static func make_coin_pill(value: int) -> PanelContainer:
	var pill := PanelContainer.new()
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color(0.06, 0.09, 0.16, 0.85), Color(0.3, 0.36, 0.5), 30, 2, 2, 12, 4))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	pill.add_child(row)
	row.add_child(Icons.make_rect("coin", Vector2(52, 52)))
	row.add_child(make_label(str(value), 34, UIStyle.TEXT_PRIMARY, 6))
	return pill


# ------------------------------------------------------------------------------
# Modals
# ------------------------------------------------------------------------------

func close_modal() -> void:
	if _modal_overlay != null:
		_modal_overlay.queue_free()
		_modal_overlay = null


## Dimmed card in the middle of the screen. Long content scrolls.
func make_modal(heading: String, width: float = 890.0) -> VBoxContainer:
	close_modal()
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.01, 0.02, 0.06, 0.88)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	_modal_overlay = backdrop
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#1B2547"), UIStyle.GOLD, 34, 5, 10, 34, 26))
	center.add_child(card)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	card.add_child(scroll)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 14 if DisplayManager.landscape else 22)
	scroll.add_child(vb)
	vb.add_child(make_label(heading, 56, UIStyle.GOLD, 12))
	var limit := get_viewport_rect().size.y - 150.0
	var fit := func() -> void: scroll.custom_minimum_size = Vector2(width, minf(limit, vb.get_combined_minimum_size().y))
	vb.minimum_size_changed.connect(fit)
	fit.call_deferred()
	return vb


func add_close_button(vb: VBoxContainer, text: String) -> void:
	vb.add_child(make_button(text, UIStyle.GOLD, 100, 40, close_modal, true))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if _modal_overlay != null:
			close_modal()
		else:
			go_back()
