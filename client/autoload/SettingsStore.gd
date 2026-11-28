extends Node

const SETTINGS_PATH := "user://settings.cfg"

var sfx_enabled: bool = true
var music_enabled: bool = true
var sfx_volume: float = 0.85
var music_volume: float = 0.65
var bot_turn_delay: float = 0.45

signal settings_changed


func _ready() -> void:
	load_settings()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	var err := cfg.load(SETTINGS_PATH)
	if err != OK:
		return
	sfx_enabled = bool(cfg.get_value("audio", "sfx_enabled", true))
	music_enabled = bool(cfg.get_value("audio", "music_enabled", true))
	sfx_volume = float(cfg.get_value("audio", "sfx_volume", 0.85))
	music_volume = float(cfg.get_value("audio", "music_volume", 0.65))
	bot_turn_delay = float(cfg.get_value("gameplay", "bot_turn_delay", 0.45))
	settings_changed.emit()


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "sfx_enabled", sfx_enabled)
	cfg.set_value("audio", "music_enabled", music_enabled)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.set_value("gameplay", "bot_turn_delay", bot_turn_delay)
	cfg.save(SETTINGS_PATH)
	settings_changed.emit()
