class_name SafeAreaContainer
extends MarginContainer

## Automatically applies mobile safe-area insets (notches, rounded corners)
## while preserving clean padding on desktop viewports.

@export var base_margin_left: int = 24
@export var base_margin_top: int = 24
@export var base_margin_right: int = 24
@export var base_margin_bottom: int = 24


func _ready() -> void:
	_apply_safe_area()
	get_viewport().size_changed.connect(_apply_safe_area)


func _apply_safe_area() -> void:
	var left_pad := base_margin_left
	var top_pad := base_margin_top
	var right_pad := base_margin_right
	var bottom_pad := base_margin_bottom

	if OS.has_feature("mobile"):
		var safe := DisplayServer.get_display_safe_area()
		var win_size := DisplayServer.window_get_size()
		var vp_size := get_viewport_rect().size
		if win_size.x > 0 and win_size.y > 0 and safe.size.x > 0 and safe.size.y > 0:
			var sx := vp_size.x / float(win_size.x)
			var sy := vp_size.y / float(win_size.y)
			left_pad = maxi(left_pad, int(safe.position.x * sx))
			top_pad = maxi(top_pad, int(safe.position.y * sy))
			right_pad = maxi(right_pad, int((win_size.x - safe.end.x) * sx))
			bottom_pad = maxi(bottom_pad, int((win_size.y - safe.end.y) * sy))

	add_theme_constant_override("margin_left", left_pad)
	add_theme_constant_override("margin_top", top_pad)
	add_theme_constant_override("margin_right", right_pad)
	add_theme_constant_override("margin_bottom", bottom_pad)
