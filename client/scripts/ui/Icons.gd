class_name Icons
extends RefCounted

## PNG icons (res://assets/ui/icons/): Blender renders plus the flat `ui_*` glyphs drawn by
## tools/ui/generate_ui_icons.py. The UI uses no emoji, because they
## do not render on every Android font stack.

const ALIASES := {
	"coin": "icon_coin",
	"gem": "icon_gem",
	"gold_bag": "icon_gold_bag",
	"diamond_chest": "icon_diamond_chest",
	"royal_treasure": "icon_royal_treasure",
	"blaster": "icon_blaster",
	"dynamite": "icon_dynamite",
	"smoke_bomb": "icon_smoke_bomb",
	"shield": "icon_shield",
	"gadget_crate": "icon_gadget_crate",
}

static var _cache: Dictionary = {}


static func get_icon(icon_name: String) -> Texture2D:
	var file := String(ALIASES.get(icon_name, icon_name))
	if _cache.has(file):
		return _cache[file]
	var path := "res://assets/ui/icons/%s.png" % file
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_cache[file] = tex
	return tex


static func avatar(seat_key: String) -> Texture2D:
	return get_icon("avatar_" + seat_key)


static func make_rect(icon_name: String, size: Vector2) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = get_icon(icon_name)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = size
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr
