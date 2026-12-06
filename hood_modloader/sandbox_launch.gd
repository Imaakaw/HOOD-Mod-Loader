extends RefCounted
## Bridge between the public server browser and the installed Windows Sandbox helper.

const OUTPUT := "user://hood_mods/sandbox_sessions"
const JOIN_FILE := "hood_sandbox_join.json"
const MAX_JOIN_BYTES := 65536


static func is_guest() -> bool:
	return OS.get_name() == "Windows" and OS.get_environment("USERNAME").nocasecmp_to("WDAGUtilityAccount") == 0 \
		and FileAccess.file_exists("C:/HoodInput/Start-HoodSandbox.ps1")


static func python_launcher(game_dir: String) -> String:
	if OS.get_name() != "Windows" or is_guest():
		return ""
	var windows := OS.get_environment("SystemRoot")
	if windows.is_empty() or not FileAccess.file_exists(windows.path_join("System32/WindowsSandbox.exe")):
		return ""
	if not FileAccess.file_exists(game_dir.path_join("hood_modloader/sandbox/isolated_mods.py")):
		return ""
	var launcher := windows.path_join("py.exe")
	if FileAccess.file_exists(launcher):
		return launcher
	var local_app_data := OS.get_environment("LOCALAPPDATA")
	if not local_app_data.is_empty():
		launcher = local_app_data.path_join("Microsoft/WindowsApps/py.exe")
		if FileAccess.file_exists(launcher):
			return launcher
	return ""


static func launch(game_dir: String, instance: String, destination: Dictionary, tree: SceneTree) -> Dictionary:
	var python := python_launcher(game_dir)
	if python.is_empty():
		return {"ok": false, "message": "Windows Sandbox and Python 3 are required."}
	var json := JSON.stringify(destination).to_utf8_buffer()
	if json.size() > MAX_JOIN_BYTES or DirAccess.make_dir_recursive_absolute(OUTPUT) != OK:
		return {"ok": false, "message": "Could not prepare the isolated launch."}
	var request := OUTPUT.path_join(Crypto.new().generate_random_bytes(16).hex_encode() + ".json")
	var file := FileAccess.open(request, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "message": "Could not prepare the isolated launch."}
	file.store_buffer(json)
	file.close()
	var arguments := PackedStringArray(["-3", "-I", game_dir.path_join("hood_modloader/sandbox/isolated_mods.py"),
		ProjectSettings.globalize_path(instance), "--output", ProjectSettings.globalize_path(OUTPUT),
		"--network", "--automate", "--launch", "--join-request", ProjectSettings.globalize_path(request)])
	var worker := Thread.new()
	var err := worker.start(_execute.bind(python, arguments, request))
	if err != OK:
		DirAccess.remove_absolute(request)
		return {"ok": false, "message": "Could not prepare the isolated launch."}
	while worker.is_alive():
		await tree.process_frame
	return worker.wait_to_finish()


static func _execute(python: String, arguments: PackedStringArray, request: String) -> Dictionary:
	var output: Array = []
	var code := OS.execute(python, arguments, output, true)
	DirAccess.remove_absolute(request)
	return {"ok": code == 0, "message": "Could not start Windows Sandbox. Check the game log.",
		"details": str(output[0]).strip_edges() if not output.is_empty() else ""}


## Remove the local ticket before any attempt so a restart cannot connect again.
static func take_destination(game_dir: String) -> Dictionary:
	var path := game_dir.path_join(JOIN_FILE)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var length := file.get_length()
	var content := file.get_buffer(length).get_string_from_utf8() if length <= MAX_JOIN_BYTES else ""
	file.close()
	if DirAccess.remove_absolute(path) != OK:
		return {}
	var data = JSON.parse_string(content) if not content.is_empty() else null
	return data if data is Dictionary else {}
