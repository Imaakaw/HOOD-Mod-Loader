extends RefCounted
## Game identity shared by dedicated registration and the SERVERS browser.

const GAME_ID := "hood"
const DEFAULT_CONFIG := "res://hood_modloader/server_directory.cfg"


static func default_url() -> String:
	var config := ConfigFile.new()
	if config.load(DEFAULT_CONFIG) != OK:
		return ""
	var url = config.get_value("directory", "url", "")
	return url.strip_edges().trim_suffix("/") if url is String else ""
