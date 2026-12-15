class_name TutorialDirector
extends Node

## Runs one Thief School lesson (see Lessons.gd) on the real match screen: shows what to do,
## lets only that action through, and closes with a tip and a reward.

var scene: Node                      # MatchScene
var lesson: Dictionary = {}
var steps: Array = []
var _step := 0
var _holder: MarginContainer
var _panel: PanelContainer
var _text: Label
var _next_btn: Button
var _progress: ProgressBar
var _pulse := 0.0
var _done := false


func prepare(engine: RulesEngine, lesson_id: String) -> MatchState:
	lesson = Lessons.find(lesson_id)
	steps = lesson["steps"]
	return Lessons.prepare(lesson, engine)


func begin() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 4
	add_child(layer)
	var holder := MarginContainer.new()
	holder.set_anchors_preset(Control.PRESET_TOP_WIDE)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top"]:
		holder.add_theme_constant_override("margin_" + side, 30)
	layer.add_child(holder)
	_holder = holder
	get_viewport().size_changed.connect(_place_panel)
	_panel = PanelContainer.new()
	_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_panel.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#FFFDF3"), UIStyle.GOLD, 30, 5, 10, 22, 14))
	holder.add_child(_panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	_panel.add_child(col)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	col.add_child(row)
	_progress = ProgressBar.new()
	_progress.custom_minimum_size = Vector2(0, 10)
	_progress.max_value = steps.size()
	_progress.show_percentage = false
	_progress.add_theme_stylebox_override("background", UIStyle._bar_style(Color("#E4DCC4")))
	_progress.add_theme_stylebox_override("fill", UIStyle._bar_style(UIStyle.EMERALD))
	col.add_child(_progress)
	row.add_child(Icons.make_rect("avatar_blue", Vector2(120, 120)))
	_text = Label.new()
	_text.custom_minimum_size = Vector2(600, 0)
	_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UIStyle.style_body(_text, 36, Color("#22284A"))
	row.add_child(_text)
	var buttons := VBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 10)
	row.add_child(buttons)
	_next_btn = Button.new()
	_next_btn.text = "NEXT"
	_next_btn.custom_minimum_size = Vector2(150, 92)
	_next_btn.add_theme_font_size_override("font_size", 34)
	UIStyle.style_button(_next_btn, UIStyle.EMERALD, false, 20)
	_next_btn.pressed.connect(func() -> void:
		if _done or String(steps[_step]["do"]) != "next":
			return
		AudioManager.play_ui_click()
		_advance()
	)
	buttons.add_child(_next_btn)
	var skip := Button.new()
	skip.text = "SKIP"
	skip.custom_minimum_size = Vector2(150, 70)
	skip.add_theme_font_size_override("font_size", 26)
	UIStyle.style_button(skip, Color("#7C88AE"), false, 18)
	skip.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		Telemetry.track("tutorial", {"lesson": lesson["id"], "finished": false, "step": _step})
		if ProfileStore.tutorial_done:
			AppRouter.go_to_school()
			return
		ProfileStore.tutorial_done = true
		ProfileStore.save()
		AppRouter.play_after_tutorial()
	)
	buttons.add_child(skip)
	_show_step()


func _show_step() -> void:
	var step: Dictionary = steps[_step]
	Lessons.start_step(step, scene.state)
	scene._refresh_hud()
	scene._update_selection_visuals()   # only the tile this step asks for glows
	if step.has("point"):
		var spots: Array[int] = []
		spots.assign(step["point"])
		scene.board_3d.set_highlighted_destinations(spots, UIStyle.GOLD)
	_text.text = step["text"]
	_next_btn.visible = String(step["do"]) == "next"
	_progress.value = _step
	_place_panel()
	_panel.pivot_offset = _panel.size * 0.5
	_panel.scale = Vector2.ONE * 0.92
	_panel.create_tween().tween_property(_panel, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)


## Puts the box where it hides the fewest tiles this step is about: top, bottom or middle.
func _place_panel() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if _done or not is_instance_valid(_panel):
		return
	var step: Dictionary = steps[_step]
	var spots: Array = (step.get("point", []) as Array).duplicate()
	for key in ["dest", "target"]:
		if step.has(key):
			spots.append(step[key])
	if String(step["do"]) == "move":
		for mv in scene.engine.get_legal_moves(scene.state):
			if int(mv["destination"]) == int(step["dest"]):
				spots.append(int(scene.state.tokens_by_id[int(mv["token_id"])]["space_id"]))
	var screen := get_viewport().get_visible_rect().size
	var tall := _holder.get_combined_minimum_size().y
	var floor_y: float = screen.y - 30.0 if screen.x > screen.y else (scene._roll_btn as Control).get_global_rect().position.y - 96.0
	var best := INF
	for y in [0.0, floor_y - tall, (floor_y - tall) * 0.5]:
		var box := Rect2(Vector2((screen.x - _panel.size.x) * 0.5, y), Vector2(_panel.size.x, tall + 24.0)).grow(24.0)
		var hidden := 0
		for spot in spots:
			if int(spot) < 0:
				continue
			var at: Vector3 = scene.board_3d.get_token_surface_pos(int(spot), 0, 0)
			for up in [0.0, 0.9]:
				if box.has_point(scene.stage_rig.camera.unproject_position(at + Vector3(0, up, 0))):
					hidden += 1
		if hidden < best:
			best = hidden
			_holder.position.y = y
	_holder.size.y = tall


func _advance() -> void:
	if _step == steps.size() - 1:
		_finish()
		return
	_step += 1
	_show_step()


func forced_roll() -> int:
	return int(steps[_step].get("roll", 1)) if scene._my_turn() else 1


## Only the action the current step asks for goes through.
func allows(action: Dictionary) -> bool:
	if _done:
		return false
	return not scene._my_turn() or Lessons.step_allows(steps[_step], action, scene.engine, scene.state)


func wants(dest: int) -> bool:
	return int(steps[_step].get("dest", dest)) == dest


func wants_target(space: int) -> bool:
	return int(steps[_step].get("target", space)) == space


func bot_action() -> Dictionary:
	return Lessons.rival_action(scene.engine, scene.state, steps[_step].get("rival", {}))


## Moves on once the action the step asked for has happened, and the rival has had its turn.
func after_action() -> void:
	var st: MatchState = scene.state
	if _done or not (scene._my_turn() or st.phase == MatchState.TurnPhase.MATCH_OVER):
		return
	var finished := false
	match String(steps[_step]["do"]):
		"roll":
			finished = st.phase == MatchState.TurnPhase.AWAITING_MOVE
		"move":
			finished = st.phase in [MatchState.TurnPhase.AWAITING_ROLL, MatchState.TurnPhase.MATCH_OVER]
		"gadget":
			finished = st.gadget_used_this_turn
	if finished:
		_advance()


func _process(delta: float) -> void:
	# The button the lesson is about breathes, so it is obvious where to tap.
	_pulse += delta * 5.0
	if _done or scene == null or not is_instance_valid(scene._roll_btn):
		return
	var want := String(steps[_step]["do"]) if scene._my_turn() and not scene._is_animating else ""
	var glow := Color.WHITE * (1.12 + 0.16 * sin(_pulse))
	glow.a = 1.0
	scene._roll_btn.modulate = glow if want == "roll" else Color.WHITE
	_next_btn.modulate = glow
	scene._gadget_btns[0].modulate = glow if want == "gadget" and scene._armed_gadget.is_empty() else Color.WHITE


func _finish() -> void:
	_done = true
	var id := String(lesson["id"])
	var reward := ProfileStore.finish_lesson(id)
	Telemetry.track("tutorial", {"lesson": id, "finished": true, "step": _step})
	AudioManager.play_victory()
	_panel.visible = false
	var back := ColorRect.new()
	back.color = Color(0.02, 0.03, 0.08, 0.8)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scene._overlay_layer.add_child(back)
	scene._gameover_overlay = back
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	back.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(880, 0)
	card.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#1E2944"), UIStyle.GOLD, 32, 5, 10, 36, 30))
	center.add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 24)
	card.add_child(vb)
	vb.add_child(Icons.make_rect("royal_treasure" if id == "first" else String(lesson["icon"]), Vector2(240, 240)))
	var title := Label.new()
	title.text = "YOU'RE READY!" if id == "first" else "LESSON COMPLETE!"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_label(title, 72, UIStyle.GOLD, 12)
	vb.add_child(title)
	var body := Label.new()
	body.text = lesson["tip"]
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.style_body(body, 36, Color("#CBD6F5"))
	vb.add_child(body)
	if reward > 0:
		var coins := Label.new()
		coins.text = "+%d %s" % [reward, tr("COINS")]
		coins.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		UIStyle.style_label(coins, 48, Color("#7CFF9B"), 8)
		vb.add_child(coins)
	# After the first heist the obvious thing is to play; after a lesson, the next lesson.
	var following := Lessons.next_id(id)
	var play := _card_button("PLAY FOR REAL", AppRouter.play_after_tutorial)
	var school := _card_button("MORE LESSONS" if id == "first" else "THIEF SCHOOL", AppRouter.go_to_school)
	if id != "first" and not following.is_empty():
		vb.add_child(_card_button("NEXT LESSON", func() -> void: AppRouter.start_lesson(following), true))
		play.free()
	else:
		UIStyle.style_button(play, UIStyle.GOLD, true, 28)
		vb.add_child(play)
	vb.add_child(school)


func _card_button(text: String, go: Callable, main: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 116)
	b.add_theme_font_size_override("font_size", 46)
	UIStyle.style_button(b, UIStyle.GOLD if main else UIStyle.COBALT, main, 28)
	b.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		go.call()
	)
	return b
