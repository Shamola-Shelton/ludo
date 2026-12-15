class_name VaultDoors
extends CanvasLayer

## Two vault doors that slide shut over the screen, hide the loading of a match and open on the
## finished board. They react to the tap at once, whatever the phone still has to load.

const CLOSE_TIME := 0.24
const OPEN_TIME := 0.42
const STEEL := Color("#2B3A66")
## Lines from the rule book, true in every mode.
const TIPS := [
	"Nobody can be caught on a star tile.",
	"A 6 or a catch gives a bonus roll. A third 6 in a row ends your turn.",
	"Land on rivals to catch all of them on that tile. They are out for good and drop their loot.",
	"Your own thieves can share a tile, and nobody blocks the way.",
	"Roll the die and move one thief exactly that far. Green tiles show where you can go.",
]

static var _next_tip := randi() % TIPS.size()

var _root: Control
var _halves: Array[Control] = []
var _front: Control      # wheel and texts, in front of both doors
var _wheel: Control
var _shut := 0.0         # 0 = open, 1 = closed


func _init(title: String) -> void:
	layer = 90
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_STOP   # no second tap while it loads
	add_child(_root)
	for side in [-1, 1]:
		var half := Control.new()
		half.mouse_filter = Control.MOUSE_FILTER_IGNORE
		half.draw.connect(_draw_half.bind(half, side))
		_root.add_child(half)
		_halves.append(half)
	_front = Control.new()
	_front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_front.modulate.a = 0.0
	_root.add_child(_front)
	_wheel = Control.new()
	_wheel.draw.connect(_draw_wheel)
	_front.add_child(_wheel)
	var name_lbl := AppScreen.make_label(title, 72, UIStyle.GOLD, 16)
	var name_plate := _plate(name_lbl, UIStyle.GOLD)
	var tip := AppScreen.make_text(TIPS[_next_tip], 38, Color.WHITE)
	_next_tip = (_next_tip + 1) % TIPS.size()
	var tip_plate := _plate(tip, Color("#4A5E9C"))
	# A wrapped text asks for too much height until it knows its width
	tip_plate.minimum_size_changed.connect(func() -> void: tip_plate.set_deferred("size", Vector2(tip_plate.size.x, 140)))
	_root.resized.connect(func() -> void:
		var c := _root.size * 0.5
		var w := minf(_root.size.x - 120.0, 900.0)
		var gap := minf(290.0, _root.size.y * 0.5 - 180.0)
		_wheel.position = c
		_wheel.scale = Vector2.ONE * minf(1.0, (gap - 20.0) / 226.0)
		UIStyle.fit_width(name_lbl, w - 80.0)
		name_plate.size = Vector2(w, 124)
		name_plate.position = Vector2(c.x - w * 0.5, c.y - gap - 124.0)
		tip.custom_minimum_size.x = w - 80.0
		tip_plate.size = Vector2(w, 140)
		tip_plate.position = Vector2(c.x - w * 0.5, c.y + gap)
		_place())


func _plate(lbl: Label, edge: Color) -> PanelContainer:
	var plate := PanelContainer.new()
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#141C3C"), edge, 30, 5, 10, 36, 14))
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	plate.add_child(lbl)
	_front.add_child(plate)
	return plate


func _ready() -> void:
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_place()


func _process(delta: float) -> void:
	_wheel.rotation += minf(delta, 0.05) * 2.6


func _place() -> void:
	var half := _root.size.x * 0.5
	for i in range(2):
		_halves[i].size = Vector2(half, _root.size.y)
		_halves[i].position.x = lerpf(-half - 30.0, 0.0, _shut) if i == 0 else lerpf(_root.size.x + 30.0, half, _shut)
		_halves[i].queue_redraw()


func _set_shut(v: float) -> void:
	_shut = v
	_place()


func close() -> void:
	if SettingsStore.reduced_motion:
		_set_shut(1.0)
		_front.modulate.a = 1.0
		return
	var tw := create_tween()
	tw.tween_method(_set_shut, 0.0, 1.0, CLOSE_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(_front, "modulate:a", 1.0, 0.12)
	await tw.finished


func open() -> void:
	if not SettingsStore.reduced_motion:
		var tw := create_tween()
		tw.tween_property(_front, "modulate:a", 0.0, 0.1)
		tw.tween_method(_set_shut, 1.0, 0.0, OPEN_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		await tw.finished
	queue_free()


func _draw_half(c: Control, side: int) -> void:
	var s := c.size
	c.draw_rect(Rect2(Vector2.ZERO, s), STEEL)
	# Sunken plates
	var inset := 46.0
	var rows := 3 if s.y > s.x else 2
	var h := (s.y - inset * (rows + 1)) / rows
	for r in range(rows):
		var plate := Rect2(inset, inset + r * (h + inset), s.x - inset * 2.0, h)
		c.draw_rect(plate, STEEL.darkened(0.22))
		c.draw_rect(Rect2(plate.position, Vector2(plate.size.x, 8)), STEEL.darkened(0.5))
		c.draw_rect(Rect2(plate.position + Vector2(0, plate.size.y - 6), Vector2(plate.size.x, 6)), STEEL.lightened(0.16))
		for corner in [Vector2(30, 34), Vector2(plate.size.x - 30, 34), Vector2(30, plate.size.y - 30), plate.size - Vector2(30, 30)]:
			c.draw_circle(plate.position + corner + Vector2(0, 3), 11.0, STEEL.darkened(0.55))
			c.draw_circle(plate.position + corner, 10.0, STEEL.lightened(0.22))
	# Gold edge where the doors meet
	var x := s.x - 18.0 if side < 0 else 0.0
	c.draw_rect(Rect2(x, 0, 18, s.y), UIStyle.GOLD_DARK)
	c.draw_rect(Rect2(x + (4.0 if side < 0 else 8.0), 0, 6, s.y), UIStyle.GOLD)


func _draw_wheel() -> void:
	var w := _wheel
	w.draw_circle(Vector2.ZERO, 226.0, Color(0.03, 0.05, 0.12, 0.55), true, -1.0, true)
	w.draw_circle(Vector2.ZERO, 210.0, UIStyle.GOLD_DARK.darkened(0.3), true, -1.0, true)
	w.draw_circle(Vector2.ZERO, 198.0, UIStyle.GOLD, true, -1.0, true)
	w.draw_circle(Vector2.ZERO, 158.0, STEEL.darkened(0.35), true, -1.0, true)
	for i in range(6):
		var d := Vector2.RIGHT.rotated(i * TAU / 6.0)
		w.draw_line(d * 40.0, d * 172.0, UIStyle.GOLD_DARK, 34.0, true)
		w.draw_line(d * 40.0, d * 172.0, UIStyle.GOLD, 22.0, true)
		w.draw_circle(d * 178.0, 17.0, UIStyle.GOLD_DARK.darkened(0.25), true, -1.0, true)
	w.draw_circle(Vector2.ZERO, 66.0, UIStyle.GOLD_DARK, true, -1.0, true)
	w.draw_circle(Vector2.ZERO, 54.0, UIStyle.GOLD.lightened(0.25), true, -1.0, true)
	w.draw_circle(Vector2.ZERO, 22.0, STEEL.darkened(0.5), true, -1.0, true)
