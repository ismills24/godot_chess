extends RefCounted
## Master gain persists across scenes, including encounters launched directly with F6.
const SETTINGS_FILE := "user://menu_settings.cfg"


static func volume_from(config: ConfigFile) -> float:
	var value: Variant = config.get_value("audio", "master_volume", 1.0)
	if not (value is float or value is int) or not is_finite(float(value)):
		return 1.0
	return clampf(float(value), 0.0, 1.0)


static func apply(volume: float) -> void:
	var master := AudioServer.get_bus_index(&"Master")
	AudioServer.set_bus_volume_linear(master, clampf(volume, 0.0, 1.0))
	AudioServer.set_bus_mute(master, volume <= 0.0)


static func load_and_apply(settings_file := SETTINGS_FILE) -> void:
	var config := ConfigFile.new()
	config.load(settings_file)
	apply(volume_from(config))
