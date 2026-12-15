extends Node

const SETTINGS_PATH := "user://settings.cfg"
const LANGUAGES := {"en": "English", "es": "Español", "fr": "Français", "pt": "Português", "sw": "Kiswahili"}

var sfx_enabled: bool = true
var music_enabled: bool = true
var sfx_volume: float = 0.85
var music_volume: float = 0.65
var vibration_enabled: bool = true
var bot_turn_delay: float = 0.45
var bot_skill: String = "normal"       # easy | normal | hard

var crew_symbols: bool = false         # a shape per crew, for colour-blind players
var large_text: bool = false
var left_handed: bool = false
var reduced_motion: bool = false       # no camera moves, shake or slow motion
var language: String = ""              # empty = follow the device

var home_quality: int = 1 if OS.has_feature("mobile") else 0   # see MenuHero3D
var home_mode: String = "royale"       # what PLAY starts, see MainMenu.MODES

var graphics: String = "auto"          # auto / high / low, see QualityTuner
var auto_quality: int = 0              # step that "auto" settled on

var server_url: String = ""            # empty = data/net_config.json
var share_diagnostics: bool = false    # opt-in, see docs/PRIVACY.md
var consent_asked: bool = false
var news: bool = false                  # push messages, opt-in
var update_seen: String = ""            # newest version the player said "later" to

signal settings_changed

const _SECTIONS := {
	"audio": ["sfx_enabled", "music_enabled", "sfx_volume", "music_volume"],
	"gameplay": ["vibration_enabled", "bot_turn_delay", "bot_skill", "home_mode", "home_quality", "graphics", "auto_quality", "language", "server_url"],
	"access": ["crew_symbols", "large_text", "left_handed", "reduced_motion"],
	"privacy": ["share_diagnostics", "consent_asked", "news", "update_seen"],
}


func _ready() -> void:
	_load_translations()
	load_settings()
	apply_language()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		for section in _SECTIONS:
			for key in _SECTIONS[section]:
				var value: Variant = cfg.get_value(section, key, get(key))
				if typeof(value) == typeof(get(key)):
					set(key, value)
	UIStyle.text_scale = 1.15 if large_text else 1.0
	settings_changed.emit()


func save_settings() -> void:
	var cfg := ConfigFile.new()
	for section in _SECTIONS:
		for key in _SECTIONS[section]:
			cfg.set_value(section, key, get(key))
	if get_tree().get_script() == null:   # tests and tools (godot -s) must not change real settings
		cfg.save(SETTINGS_PATH)
	UIStyle.text_scale = 1.15 if large_text else 1.0
	settings_changed.emit()


## The single speaker button in the HUD and menu mutes effects and music together.
func set_all_sound(on: bool) -> void:
	sfx_enabled = on
	music_enabled = on
	save_settings()


func active_language() -> String:
	var code := language if not language.is_empty() else OS.get_locale_language()
	return code if LANGUAGES.has(code) else "en"


func apply_language() -> void:
	TranslationServer.set_locale(active_language())


## data/i18n/<code>.json maps each English text to its translation. Texts without an entry
## stay in English.
func _load_translations() -> void:
	for code in LANGUAGES:
		var path := "res://data/i18n/%s.json" % code
		if not FileAccess.file_exists(path):
			continue
		var t := Translation.new()
		t.locale = code
		var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		for key in table:
			t.add_message(key, String(table[key]))
		TranslationServer.add_translation(t)
