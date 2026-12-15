extends AppScreen

## Shown instead of the game when this version is too old (LiveConfig, "min_version").


func _build(body: VBoxContainer) -> void:
	body.alignment = BoxContainer.ALIGNMENT_CENTER
	var icon := TextureRect.new()
	icon.texture = load("res://assets/ui/app_icon.png")
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(0, 260 if wide else 420)
	body.add_child(icon)
	body.add_child(make_label("TIME TO UPDATE", 72, UIStyle.GOLD, 14))
	body.add_child(make_text("This version of the game is too old. Update it to keep playing. Your coins and items stay.", 40, Color.WHITE))
	var update := make_button("UPDATE", UIStyle.GOLD, 150, 60, LiveConfig.open_store, true)
	update.custom_minimum_size.x = 600
	update.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	body.add_child(update)


func _ready() -> void:
	super()
	LiveConfig.changed.connect(func() -> void:
		if not LiveConfig.must_update():
			AppRouter.go_to_main_menu())


func go_back() -> void:
	get_tree().quit()
