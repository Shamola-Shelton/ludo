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

## Large text setting (SettingsStore.large_text).
static var text_scale := 1.0

static var _display_font: Font = null
static var _body_font: Font = null


## Chunky face for titles, buttons and numbers (bundled, so every device looks the same).
static func get_display_font() -> Font:
	if _display_font == null:
		_display_font = load("res://assets/fonts/LilitaOne-Regular.ttf")
	return _display_font


## Rounded face for sentences.
static func get_body_font() -> Font:
	if _body_font == null:
		var fv := FontVariation.new()
		fv.base_font = load("res://assets/fonts/Fredoka.ttf")
		fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("weight"): 500}
		_body_font = fv
	return _body_font


static func style_body(lbl: Label, font_size: int = 28, color: Color = TEXT_PRIMARY) -> void:
	lbl.add_theme_font_override("font", get_body_font())
	lbl.add_theme_font_size_override("font_size", int(font_size * text_scale))
	lbl.add_theme_color_override("font_color", color)


## Square button with a drawn glyph (res://assets/ui/icons/ui_*.png).
static func make_icon_button(icon_name: String, size: float = 84.0) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(size, size)
	b.icon = Icons.get_icon(icon_name)
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	style_button(b, Color("#2C3A66"), false, 22)
	return b


static func set_sound_icon(btn: Button) -> void:
	btn.icon = Icons.get_icon("ui_sound_on" if SettingsStore.sfx_enabled else "ui_sound_off")


static func style_label(lbl: Label, font_size: int = 26, color: Color = TEXT_PRIMARY, outline: int = 5) -> void:
	lbl.add_theme_font_override("font", get_display_font())
	lbl.add_theme_font_size_override("font_size", int(font_size * text_scale))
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


const GLOSS_SHADER := """
shader_type canvas_item;
uniform vec2 size = vec2(100.0);
uniform float radius = 30.0;
uniform float sweep = 1.0;
void fragment() {
	vec2 p = UV * size;
	vec2 half_size = vec2(size.x * 0.5 - 7.0, size.y * 0.5 - 11.0);
	vec2 q = abs(p - vec2(size.x * 0.5, size.y * 0.5 - 2.0)) - half_size + radius;
	float edge = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
	float inside = 1.0 - smoothstep(-1.5, 0.5, edge);
	float y = p.y / size.y;
	float light = 0.34 * (1.0 - smoothstep(0.05, 0.52, y));
	float shade = 0.16 * smoothstep(0.55, 1.0, y);
	float at = mod(TIME * 0.28, 1.0) * 3.4 - 0.6;                 // crosses, then rests
	float band = 1.0 - smoothstep(0.0, 0.07, abs(UV.x + UV.y * 0.16 - at));
	float white = light + band * 0.4 * sweep;
	COLOR = vec4(vec3(step(0.001, white)), max(white, shade) * inside);
}
"""

const LOGO_SHADER := """
shader_type canvas_item;
uniform float height = 200.0;
varying float y;
void vertex() { y = VERTEX.y / height; }
void fragment() {
	// Only the bright letter faces; their dark outline and shadow stay as they are.
	if (COLOR.r > 0.8) {
		vec3 c = mix(vec3(1.0, 0.95, 0.62), vec3(1.0, 0.76, 0.16), smoothstep(0.28, 0.5, y));
		COLOR.rgb = mix(c, vec3(0.98, 0.52, 0.06), smoothstep(0.5, 0.8, y));
	}
}
"""

static var _gloss: Shader = null


## Lit from above, with a glint that passes now and then (`sweep`).
static func add_gloss(btn: Control, radius: float, sweep: bool = false) -> void:
	if _gloss == null:
		_gloss = Shader.new()
		_gloss.code = GLOSS_SHADER
	var m := ShaderMaterial.new()
	m.shader = _gloss
	m.set_shader_parameter("radius", radius)
	m.set_shader_parameter("sweep", 1.0 if sweep and not SettingsStore.reduced_motion else 0.0)
	var rect := ColorRect.new()
	rect.material = m
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.resized.connect(func() -> void: m.set_shader_parameter("size", rect.size))
	btn.add_child(rect)


## The button gives way under the finger.
static func add_press(btn: Button) -> void:
	btn.resized.connect(func() -> void: btn.pivot_offset = btn.size * 0.5)
	var to := func(s: float, time: float) -> void:
		btn.create_tween().tween_property(btn, "scale", Vector2.ONE * s, time).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	btn.button_down.connect(to.bind(0.96, 0.06))
	btn.button_up.connect(to.bind(1.0, 0.18))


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


## Crew card that sits inside the crew's home on the board: avatar, banked coins with a
## progress bar to the win target, carried loot and held gadgets. The card has a fixed design
## size; the match screen scales it to the home's on-screen size.
const CARD_WIDE := Vector2(320, 184)
const CARD_TALL := Vector2(212, 300)


static func make_crew_card(seat_key: String, col: Color, tall: bool) -> Control:
	var root := PanelContainer.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.custom_minimum_size = CARD_TALL if tall else CARD_WIDE
	root.size = root.custom_minimum_size
	var style := make_panel_style(Color(0.06, 0.09, 0.20, 0.84), Color(1, 1, 1, 0.22), 26, 4, 6, 12, 8)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	style.shadow_size = 8
	style.shadow_offset = Vector2(0, 4)
	root.add_theme_stylebox_override("panel", style)

	var box := BoxContainer.new()
	box.vertical = tall
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 4 if tall else 12)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(box)

	var av_col := VBoxContainer.new()
	av_col.alignment = BoxContainer.ALIGNMENT_CENTER
	av_col.add_theme_constant_override("separation", -8)
	av_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(av_col)
	var ring := PanelContainer.new()
	ring.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var ring_style := _circle_style(col.darkened(0.25), Color.WHITE, 4, 60)
	ring_style.set_content_margin_all(2)
	ring.add_theme_stylebox_override("panel", ring_style)
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	av_col.add_child(ring)
	var av := Icons.make_rect("avatar_" + seat_key, Vector2(102, 102))
	ring.add_child(av)
	var who := Label.new()
	who.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	style_label(who, 24, TEXT_PRIMARY, 8)
	av_col.add_child(who)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 5)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(vb)

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 5)
	vb.add_child(row1)
	row1.add_child(Icons.make_rect("coin", Vector2(38, 38)))
	var banked := Label.new()
	style_label(banked, 46, TEXT_PRIMARY, 8)
	row1.add_child(banked)
	var target := Label.new()
	target.size_flags_vertical = Control.SIZE_SHRINK_END
	style_label(target, 22, Color(1, 1, 1, 0.7), 5)
	row1.add_child(target)

	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 16)
	bar.show_percentage = false
	bar.add_theme_stylebox_override("background", _bar_style(Color(0, 0, 0, 0.55)))
	bar.add_theme_stylebox_override("fill", _bar_style(GOLD))
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(bar)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 3)
	row2.custom_minimum_size = Vector2(0, 38)
	vb.add_child(row2)
	var bag := Icons.make_rect("gold_bag", Vector2(34, 34))
	row2.add_child(bag)
	var carried := Label.new()
	carried.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	style_label(carried, 27, Color("#FFE27A"), 6)
	row2.add_child(carried)
	var gadgets: Array = []
	for _i in range(2):
		var g := Icons.make_rect("", Vector2(36, 36))
		row2.add_child(g)
		gadgets.append(g)

	root.set_meta("refs", {
		"root": root, "style": style, "ring_style": ring_style, "avatar": av, "who": who, "banked": banked,
		"target": target, "bar": bar, "bag": bag, "carried": carried, "gadgets": gadgets, "col": col,
	})
	return root


static func _bar_style(col: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(8)
	return sb


static func update_crew_card(refs: Dictionary, data: Dictionary) -> void:
	var alive := bool(data.get("alive", true))
	var active := bool(data.get("active", false))
	var target := maxi(1, int(data.get("target", 140)))
	var carried := int(data.get("carried", 0))
	(refs["who"] as Label).text = String(data.get("who", ""))
	(refs["banked"] as Label).text = str(int(data.get("banked", 0)))
	(refs["target"] as Label).text = "/%d" % target
	(refs["bar"] as ProgressBar).max_value = target
	(refs["bar"] as ProgressBar).value = mini(target, int(data.get("banked", 0)))
	(refs["bag"] as Control).visible = carried > 0 and alive
	(refs["carried"] as Label).text = "OUT" if not alive else ("+%d" % carried if carried > 0 else "")
	var held: Array = data.get("gadgets", [])
	for i in range(2):
		(refs["gadgets"][i] as TextureRect).texture = Icons.get_icon(String(held[i])) if i < held.size() and alive else null
	var card_style := refs["style"] as StyleBoxFlat
	card_style.border_color = GOLD if active else Color(1, 1, 1, 0.22)
	card_style.shadow_color = Color(1.0, 0.78, 0.20, 0.45) if active else Color(0.0, 0.0, 0.0, 0.35)
	card_style.shadow_size = 16 if active else 8
	(refs["ring_style"] as StyleBoxFlat).border_color = GOLD if active else Color(1, 1, 1, 0.85)
	(refs["root"] as Control).modulate = Color.WHITE if alive else Color(0.6, 0.6, 0.66, 0.85)


## Shrinks a one-line label until its (translated) text fits. Labels only ever get smaller than
## the size they were styled with.
static func fit_width(lbl: Label, width: float) -> void:
	if not lbl.has_meta("full_size"):
		lbl.set_meta("full_size", lbl.get_theme_font_size("font_size"))
	var full: int = lbl.get_meta("full_size")
	var w := lbl.get_theme_font("font").get_string_size(lbl.tr(lbl.text), HORIZONTAL_ALIGNMENT_LEFT, -1, full).x
	w += lbl.get_theme_constant("outline_size")
	lbl.add_theme_font_size_override("font_size", int(full * minf(1.0, width / maxf(1.0, w))))
