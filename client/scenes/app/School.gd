extends AppScreen

## Thief School: short playable lessons, each on the real board, and the rule book.

const TABS := [["lessons", "LESSONS"], ["rules", "RULE BOOK"]]

var _tab := "lessons"


func _build(body: VBoxContainer) -> void:
	add_header(body, "THIEF SCHOOL", make_coin_pill(ProfileStore.coins))
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 14)
	body.add_child(tabs)
	for t in TABS:
		var id := String(t[0])
		tabs.add_child(make_button(t[1], UIStyle.GOLD if id == _tab else Color("#2A3766"), 100, 42, func() -> void:
			_tab = id
			rebuild.call_deferred(), id == _tab))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2 if wide else 1
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 18)
	scroll.add_child(grid)
	if _tab == "rules":
		RuleBook.build(grid, RulesEngine.create_default(1).ruleset, 4)
		return
	var next_up := true
	for i in range(Lessons.ALL.size()):
		var lesson: Dictionary = Lessons.ALL[i]
		var done := ProfileStore.lesson_done(lesson["id"])
		grid.add_child(_lesson_card(i + 1, lesson, done, next_up and not done))
		if not done:
			next_up = false


func _lesson_card(number: int, lesson: Dictionary, done: bool, next_up: bool) -> Control:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#1F2B55"), UIStyle.GOLD if next_up else Color("#33437A"), 28, 5 if next_up else 3, 8, 22, 18))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	card.add_child(row)
	var pic := Icons.make_rect(String(lesson["icon"]), Vector2(130, 130))
	pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(pic)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 4)
	row.add_child(col)
	var title := make_label("%d. %s" % [number, tr(lesson["title"])], 38, UIStyle.TEXT_PRIMARY, 8)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(title)
	var about := make_text(lesson["about"], 30)
	about.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	col.add_child(about)
	var state := make_label("DONE" if done else "+%d %s" % [ProfileStore.TUTORIAL_REWARD if lesson["id"] == "first" else Lessons.REWARD, tr("COINS")], 28, Color("#7CFF9B") if done else UIStyle.GOLD, 6)
	state.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	col.add_child(state)
	var go := make_button("AGAIN" if done else "START", Color("#3A4A80") if done else UIStyle.GOLD, 110, 36, AppRouter.start_lesson.bind(lesson["id"]), not done)
	go.size_flags_horizontal = Control.SIZE_SHRINK_END
	go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	go.custom_minimum_size.x = 210
	row.add_child(go)
	return card
