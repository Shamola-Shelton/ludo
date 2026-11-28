class_name UIStyle
extends RefCounted

## Chunky cartoon UI kit matching docs/art-reference: rounded heavy display type with dark
## outlines, thick bottom-lip pressable buttons, gold ribbon banners and crew cards.

const BG_DARK := Color("#1B2236")
const PANEL_BG := Color(0.11, 0.15, 0.25, 0.96)
const PANEL_BORDER := Color(0.28, 0.36, 0.54, 0.90)
const GOLD := Color("#FFC22E")
const GOLD_DARK := Color("#C47A0C")
const CRIMSON := Color("#E74C3C")
const COBALT := Color("#2E86DE")
const EMERALD := Color("#2ECC71")
const ORANGE := Color("#F38B1F")
const CYAN_GLOW := Color("#38F2FF")
const TEXT_PRIMARY := Color(0.98, 0.99, 1.0, 1.0)
const TEXT_MUTED := Color(0.74, 0.8, 0.92, 1.0)
const OUTLINE := Color("#10131F")

static var _display_font: Font = null


static func get_display_font() -> Font:
	if _display_font == null:
		var sf := SystemFont.new()
		sf.font_names = PackedStringArray(["Fredoka", "Lilita One", "Baloo 2", "Arial Rounded MT Bold", "Nunito", "Trebuchet MS", "Segoe UI", "Roboto", "sans-serif"])
		sf.font_weight = 900
		sf.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
		_display_font = sf
	return _display_font


static func style_label(lbl: Label, font_size: int = 26, color: Color = TEXT_PRIMARY, outline: int = 5) -> void:
	lbl.add_theme_font_override("font", get_display_font())
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_outline_color", OUTLINE)
	lbl.add_theme_constant_override("outline_size", outline)
	lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.5))
	lbl.add_theme_constant_override("shadow_offset_x", 0)
	lbl.add_theme_constant_override("shadow_offset_y", 3)


static func make_panel_style(bg: Color = PANEL_BG, border: Color = PANEL_BORDER, radius: int = 18, border_w: int = 3, bottom_lip: int = 6, margin_h: int = 18, margin_v: int = 12) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = border_w
	sb.border_width_right = border_w
	sb.border_width_top = border_w
	sb.border_width_bottom = maxi(border_w, bottom_lip)
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 10
	sb.content_margin_left = margin_h
	sb.content_margin_right = margin_h
	sb.content_margin_top = margin_v
	sb.content_margin_bottom = margin_v + 2
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.4)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 5)
	sb.anti_aliasing = true
	return sb


static func style_button(btn: Button, accent: Color = GOLD, dark_text: bool = false, radius: int = 16) -> void:
	var lip := accent.darkened(0.4)
	var top := accent.lightened(0.18)
	var normal := make_panel_style(accent, lip, radius, 3, 10)
	normal.border_color = lip
	normal.border_width_top = 4
	normal.border_blend = false
	var hover := make_panel_style(accent.lightened(0.08), lip, radius, 3, 10)
	var pressed := make_panel_style(accent.darkened(0.08), lip, radius, 3, 4)
	pressed.content_margin_top += 6
	var disabled := make_panel_style(Color(0.2, 0.24, 0.34, 0.9), Color(0.12, 0.15, 0.22, 0.9), radius, 3, 8)
	normal.expand_margin_top = 0
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("disabled", disabled)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_font_override("font", get_display_font())
	var txt_col := Color("#3A2406") if dark_text else TEXT_PRIMARY
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		btn.add_theme_color_override(c, txt_col)
	btn.add_theme_color_override("font_disabled_color", Color(0.6, 0.66, 0.78, 0.7))
	btn.add_theme_color_override("font_outline_color", top.lightened(0.5) if dark_text else OUTLINE)
	btn.add_theme_constant_override("outline_size", 3 if dark_text else 7)


static func make_ribbon(text: String = "", font_size: int = 40) -> Control:
	## Gold ribbon banner with folded tails (art-reference title banner).
	var wrap := MarginContainer.new()
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_theme_constant_override("margin_left", 46)
	wrap.add_theme_constant_override("margin_right", 46)
	for side in [-1, 1]:
		var tail := Panel.new()
		var ts := make_panel_style(GOLD_DARK, GOLD_DARK.darkened(0.35), 8, 3, 3)
		ts.skew = Vector2(0.35 * side, 0.0)
		tail.add_theme_stylebox_override("panel", ts)
		tail.show_behind_parent = true
		tail.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tail.set_anchors_preset(Control.PRESET_LEFT_WIDE if side < 0 else Control.PRESET_RIGHT_WIDE)
		tail.anchor_top = 0.22
		tail.anchor_bottom = 1.0
		tail.offset_top = 0
		tail.offset_bottom = 10
		tail.offset_left = -50 if side < 0 else -60
		tail.offset_right = 60 if side < 0 else 50
		wrap.add_child(tail)
	var main := PanelContainer.new()
	var ms := make_panel_style(GOLD, GOLD_DARK, 16, 4, 10, 34, 10)
	ms.border_color = Color("#9C5A06")
	main.add_theme_stylebox_override("panel", ms)
	main.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(main)
	var lbl := Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	style_label(lbl, font_size, Color("#FFF8E2"), 10)
	lbl.add_theme_color_override("font_outline_color", Color("#7A3F04"))
	main.add_child(lbl)
	wrap.set_meta("label", lbl)
	return wrap


static func _circle_style(fill: Color, border: Color, border_w: int, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 16
	sb.anti_aliasing = true
	return sb


static func make_crew_card(seat_key: String, col: Color, _right_side: bool) -> Control:
	## Corner crew card: round avatar + banked coins, carried loot, 4 token pips.
	var root := HBoxContainer.new()
	root.add_theme_constant_override("separation", -34)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var av_wrap := Control.new()
	av_wrap.custom_minimum_size = Vector2(132, 150)
	av_wrap.z_index = 1
	av_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(av_wrap)

	var glow := Panel.new()
	glow.position = Vector2(-8, -8)
	glow.size = Vector2(148, 148)
	glow.add_theme_stylebox_override("panel", _circle_style(Color(CYAN_GLOW, 0.25), CYAN_GLOW, 6, 74))
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.visible = false
	av_wrap.add_child(glow)

	var ring := Panel.new()
	ring.position = Vector2.ZERO
	ring.size = Vector2(132, 132)
	ring.add_theme_stylebox_override("panel", _circle_style(col.lightened(0.3), col.darkened(0.35), 6, 66))
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	av_wrap.add_child(ring)

	var av := TextureRect.new()
	av.texture = Icons.avatar(seat_key)
	av.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	av.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	av.position = Vector2(6, 6)
	av.size = Vector2(120, 120)
	av.mouse_filter = Control.MOUSE_FILTER_IGNORE
	av_wrap.add_child(av)

	var tag := Label.new()
	tag.text = "ACTIVE"
	tag.position = Vector2(0, 112)
	tag.size = Vector2(132, 34)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	style_label(tag, 22, CYAN_GLOW, 7)
	tag.add_theme_color_override("font_outline_color", Color("#06303A"))
	av_wrap.add_child(tag)

	var info := PanelContainer.new()
	info.custom_minimum_size = Vector2(300, 0)
	info.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var info_style := make_panel_style(col.darkened(0.12), col.darkened(0.5), 20, 4, 9, 18, 8)
	info_style.content_margin_left = 48
	info.add_theme_stylebox_override("panel", info_style)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.position.y = 10
	root.add_child(info)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	info.add_child(vb)

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 8)
	vb.add_child(row1)
	row1.add_child(Icons.make_rect("coin", Vector2(50, 50)))
	var banked := Label.new()
	style_label(banked, 44, TEXT_PRIMARY, 8)
	row1.add_child(banked)
	var target := Label.new()
	target.size_flags_vertical = Control.SIZE_SHRINK_END
	style_label(target, 20, Color(1, 1, 1, 0.75), 5)
	row1.add_child(target)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 6)
	vb.add_child(row2)
	row2.add_child(Icons.make_rect("gold_bag", Vector2(34, 34)))
	var carried := Label.new()
	style_label(carried, 22, Color("#FFE27A"), 6)
	row2.add_child(carried)

	var pips_row := HBoxContainer.new()
	pips_row.add_theme_constant_override("separation", 7)
	vb.add_child(pips_row)
	var pips: Array = []
	for _i in range(4):
		var pip := Panel.new()
		pip.custom_minimum_size = Vector2(22, 22)
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pips_row.add_child(pip)
		pips.append(pip)
	var bot := Label.new()
	bot.text = "  BOT"
	style_label(bot, 18, Color(1, 1, 1, 0.8), 5)
	pips_row.add_child(bot)

	root.set_meta("refs", {
		"glow": glow, "ring": ring, "avatar": av, "tag": tag, "info": info,
		"banked": banked, "target": target, "carried": carried, "pips": pips, "bot": bot,
		"col": col,
	})
	return root


static func update_crew_card(refs: Dictionary, data: Dictionary) -> void:
	var col: Color = refs["col"]
	var alive := bool(data.get("alive", true))
	var active := bool(data.get("active", false))
	(refs["banked"] as Label).text = str(int(data.get("banked", 0)))
	(refs["target"] as Label).text = "/%d" % int(data.get("target", 140))
	var carried := int(data.get("carried", 0))
	(refs["carried"] as Label).text = "CARRYING %d" % carried if carried > 0 else "carrying 0"
	(refs["carried"] as Label).modulate.a = 1.0 if carried > 0 else 0.55
	(refs["glow"] as Panel).visible = active
	(refs["tag"] as Label).visible = active
	(refs["bot"] as Label).visible = bool(data.get("is_bot", false))
	var toks := int(data.get("tokens", 4))
	var pips: Array = refs["pips"]
	for i in range(pips.size()):
		var on := i < toks
		(pips[i] as Panel).add_theme_stylebox_override("panel", _circle_style(
			col.lightened(0.35) if on else Color(0.06, 0.08, 0.13, 0.75),
			Color.WHITE if on else Color(0.0, 0.0, 0.0, 0.35), 3, 11))
	var info := refs["info"] as PanelContainer
	var st := info.get_theme_stylebox("panel") as StyleBoxFlat
	st.border_color = CYAN_GLOW if active else col.darkened(0.5)
	var root_mod := Color(1, 1, 1, 1) if alive else Color(0.55, 0.55, 0.6, 0.75)
	info.modulate = root_mod
	(refs["avatar"] as TextureRect).modulate = root_mod
	if not alive:
		(refs["carried"] as Label).text = "ELIMINATED"
