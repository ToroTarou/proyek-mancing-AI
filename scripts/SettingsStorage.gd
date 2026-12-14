class_name SettingsStorage
extends RefCounted

## Persists audio (SFX & Ambience) and visual (PS1 Filter) settings
## in `user://settings.cfg` using Godot's ConfigFile.

const SETTINGS_PATH := "user://settings.cfg"

var sfx_enabled: bool = true
var sfx_volume: float = 1.0 # 0.0 .. 1.0
var music_enabled: bool = true
var music_volume: float = 1.0 # 0.0 .. 1.0
var ambience_enabled: bool = true
var ambience_volume: float = 1.0 # 0.0 .. 1.0
var ps1_filter_enabled: bool = true


func _init() -> void:
	load_settings()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	sfx_enabled = bool(cfg.get_value("audio", "sfx_enabled", true))
	sfx_volume = clampf(float(cfg.get_value("audio", "sfx_volume", 1.0)), 0.0, 1.0)
	music_enabled = bool(cfg.get_value("audio", "music_enabled", true))
	music_volume = clampf(float(cfg.get_value("audio", "music_volume", 1.0)), 0.0, 1.0)
	ambience_enabled = bool(cfg.get_value("audio", "ambience_enabled", true))
	ambience_volume = clampf(float(cfg.get_value("audio", "ambience_volume", 1.0)), 0.0, 1.0)
	ps1_filter_enabled = bool(cfg.get_value("visual", "ps1_filter_enabled", true))


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "sfx_enabled", sfx_enabled)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("audio", "music_enabled", music_enabled)
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.set_value("audio", "ambience_enabled", ambience_enabled)
	cfg.set_value("audio", "ambience_volume", ambience_volume)
	cfg.set_value("visual", "ps1_filter_enabled", ps1_filter_enabled)
	cfg.save(SETTINGS_PATH)
