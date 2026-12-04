extends RefCounted
## Godot Mod Loader (GodotModding) compatibility: reads its manifest.json and makes its scripts find the
## ModLoaderMod / ModLoaderLog / ModLoaderConfig / ModLoaderUtils / ModLoader classes, which HOOD doesn't have.
## The mod's files go in the overlay pack at res://mods-unpacked/<Namespace-Name>/, where Godot Mod Loader puts
## them, and every script that uses one of those names gets a `const Name = preload(...)` line at its end
## pointing at the loader's stand-ins (bridge.gd and friends). Its mod_main.gd starts in the loader's early
## phase, like Godot Mod Loader does, so install_script_extension() works on the game's scripts.
## Not supported: install_script_hooks / add_hook (Godot Mod Loader 7's preprocessed hooks): use script extensions.

const DIR := "res://hood_modloader/compat/gml/"
const SHIMS := {
	"ModLoaderMod": DIR + "mod_loader_mod.gd",
	"ModLoaderLog": DIR + "mod_loader_log.gd",
	"ModLoaderConfig": DIR + "mod_loader_config.gd",
	"ModLoaderUtils": DIR + "mod_loader_utils.gd",
	"ModLoader": DIR + "mod_loader.gd",
}


## The loader manifest for a Godot Mod Loader mod folder (manifest.json + mod_main.gd), or {}.
static func manifest(dir: String) -> Dictionary:
	if not FileAccess.file_exists(dir.path_join("manifest.json")):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("manifest.json")))
	if not data is Dictionary:
		return {}
	var ns := String(data.get("namespace", ""))
	var nm := String(data.get("name", ""))
	if nm == "":
		return {}
	var id := ns + "-" + nm if ns != "" else nm
	var extra: Dictionary = data.get("extra", {}) if data.get("extra") is Dictionary else {}
	var godot: Dictionary = extra.get("godot", {}) if extra.get("godot") is Dictionary else {}
	var authors: Array = godot.get("authors", []) if godot.get("authors") is Array else []
	var deps: Array = []
	if data.get("dependencies") is Array:
		for d in data["dependencies"]:
			deps.append(String(d))
	return {"id": id, "name": nm.replace("_", " "), "version": String(data.get("version_number", "?")),
		"author": ", ".join(PackedStringArray(authors)) if not authors.is_empty() else (ns if ns != "" else "?"),
		"description": String(data.get("description", "")), "website": String(data.get("website_url", "")),
		"entry": "", "dependencies": deps,
		"_gml": {"res": "res://mods-unpacked/" + id, "config_schema": godot.get("config_schema", {})}}


## Adds `const ModLoaderX = preload(...)` at the end of a script for each stand-in it uses (and doesn't define).
static func rewrite(src: String) -> String:
	var tail := ""
	for n: String in SHIMS:
		if RegEx.create_from_string("\\b" + n + "\\b").search(src) == null:
			continue
		if RegEx.create_from_string("(?m)^\\s*(static\\s+)?(const|var|class_name|class|enum|signal)\\s+" + n + "\\b").search(src) != null:
			continue
		tail += "const %s = preload(\"%s\")\n" % [n, SHIMS[n]]
	if tail == "":
		return src
	return src.rstrip(" \t\r\n") + "\n\n\n# Added by HOOD Mod Loader: Godot Mod Loader compatibility\n" + tail
