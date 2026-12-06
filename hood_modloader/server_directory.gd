extends RefCounted
## Game identity shared by dedicated registration and the SERVERS browser.

const GAME_ID := "hood"
const MODES := ["RP", "PVP", "SURVIVAL", "PVE", "SANDBOX", "CUSTOM"]
const DEFAULT_CONFIG := "res://hood_modloader/server_directory.cfg"


static func default_url() -> String:
	var config := ConfigFile.new()
	if config.load(DEFAULT_CONFIG) != OK:
		return ""
	var url = config.get_value("directory", "url", "")
	return url.strip_edges().trim_suffix("/") if url is String else ""



## Mode is optional; unknown values remain unspecified.
static func mode(value: Variant) -> String:
	if not value is String:
		return ""
	var result: String = value.strip_edges().to_upper()
	return result if result in MODES else ""


static func mode_label(value: String) -> String:
	match value:
		"RP": return "RP"
		"PVP": return "PvP"
		"SURVIVAL": return "Survival"
		"PVE": return "PvE"
		"SANDBOX": return "Sandbox"
		"CUSTOM": return "Custom"
		_: return ""
