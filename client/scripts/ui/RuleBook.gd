class_name RuleBook
extends RefCounted

## The complete rules in short cards with pictures. Numbers come from the ruleset, so the book
## can't go out of date. Shown in the Thief School and from the pause menu.


static func sections(rules: Dictionary, room_size: int) -> Array:
	var room: Dictionary = rules["room_configs"][str(room_size)]
	var value: Dictionary = rules["treasure_values"]
	var t := func(text: String, args: Array = []) -> String:
		var line := String(TranslationServer.translate(text))
		return line % args if not args.is_empty() else line
	var master := bool(rules.get("master_tour", false))
	var book := [
		{"icon": "royal_treasure", "title": "THE GOAL", "lines": [
			t.call("Bank %d coins first and you win at once.", [int(room["banked_coin_win_target"])]),
			t.call("You also win if every other crew has lost all its thieves."),
			t.call("After round %d the crew with the most banked coins wins.", [int(room["max_rounds"]) + int(rules.get("extra_rounds", 0))])]},
		{"icon": "avatar_blue", "title": "YOUR TURN", "lines": [
			t.call("Roll the die and move one thief exactly that far. Green tiles show where you can go."),
			t.call("A 5 or a 6 brings a thief out of the hideout onto your star."),
			t.call("A 6 or a catch gives a bonus roll. A third 6 in a row ends your turn."),
			t.call("No thief on the street? You pay %d coins, and a 4, 5 or 6 brings one out.", [int(rules["zero_board_upkeep_penalty"])])]},
		{"icon": "avatar_red", "title": "CATCHING", "lines": [
			t.call("Land on rivals to catch all of them on that tile. They are out for good and drop their loot."),
			t.call("Nobody can be caught on a star tile."),
			t.call("Your own thieves can share a tile, and nobody blocks the way.")]},
		{"icon": "gold_bag", "title": "LOOT", "lines": [
			t.call("Gold bag %d, diamond chest %d, crown %d.", [int(value["gold_bag"]), int(value["diamond_chest"]), int(value["royal_treasure"])]),
			t.call("Stop on loot to take it. Each thief carries %d things.", [int(rules["token_carry_limit"])]),
			t.call("Pass or reach the hatch in your colour to bank everything that thief carries.") if not master else "",
			t.call("From round %d, bags and chests pay twice as much when banked.", [int(room["double_loot_round"])]) if int(room["double_loot_round"]) > 0 else ""]},
		{"icon": "ui_lanes", "title": "LANES AND THE MIDDLE", "lines": [
			t.call("Any crew can use any lane. You enter at the hatches.") if not master else "",
			t.call("Stop exactly on the middle to stay there. With steps left over, you leave by another lane of your choice."),
			t.call("The crown appears in the middle in round %d. Its carrier glows for everyone to see.", [int(room["grand_heist_open_round"])])]},
		{"icon": "gadget_crate", "title": "GADGETS", "lines": [
			t.call("Stop on a crate to get a gadget. You can hold %d and use one per turn, before you move.", [int(rules["player_gadget_limit"])])]},
		{"icon": "blaster", "title": "BLASTER", "lines": [
			t.call("Knocks out a rival up to %d tiles away in any direction.", [int(rules["gadgets"]["blaster"]["range_steps"])])]},
		{"icon": "dynamite", "title": "DYNAMITE", "lines": [
			t.call("Goes on a tile up to %d tiles away and explodes after the next player's turn. It hits everyone there, you too.", [int(rules["gadgets"]["dynamite"]["range_steps"])])]},
		{"icon": "smoke_bomb", "title": "SMOKE", "lines": [
			t.call("Blasters can't aim at that thief until your next turn.")]},
		{"icon": "shield", "title": "SHIELD", "lines": [
			t.call("Stops one Blaster shot or one Dynamite, then breaks. It doesn't stop a rival from landing on you.")]},
	]
	if master:
		book.push_front({"icon": "ui_lanes", "title": "MASTER HEIST", "lines": Lessons.MASTER_LINES.map(func(line: String) -> String: return t.call(line))})
	return book


## Fills `list` with one card per topic.
static func build(list: Container, rules: Dictionary, room_size: int) -> void:
	for s in sections(rules, room_size):
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#1F2B55"), Color("#33437A"), 26, 3, 6, 24, 18))
		list.add_child(card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 24)
		card.add_child(row)
		var pic := Icons.make_rect(String(s["icon"]), Vector2(120, 120))
		pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(pic)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 8)
		row.add_child(col)
		var title := Label.new()
		title.text = s["title"]
		UIStyle.style_label(title, 38, UIStyle.GOLD, 8)
		col.add_child(title)
		for line in s["lines"]:
			if String(line).is_empty():
				continue
			var l := Label.new()
			l.text = line
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			UIStyle.style_body(l, 31, Color("#DCE4FB"))
			col.add_child(l)


## The whole book over a running match, with its own close button.
static func make_overlay(rules: Dictionary, room_size: int) -> Control:
	var back := ColorRect.new()
	back.color = Color("#141C3C")
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var safe := SafeAreaContainer.new()
	safe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		safe.set("base_margin_" + side, 36)
	back.add_child(safe)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 20)
	safe.add_child(col)
	var title := Label.new()
	title.text = "RULE BOOK"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_label(title, 60, UIStyle.GOLD, 12)
	col.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 16)
	scroll.add_child(list)
	build(list, rules, room_size)
	var close := Button.new()
	close.text = "CLOSE"
	close.custom_minimum_size = Vector2(0, 110)
	close.add_theme_font_size_override("font_size", 42)
	UIStyle.style_button(close, UIStyle.GOLD, true, 26)
	close.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		back.queue_free()
	)
	col.add_child(close)
	return back
