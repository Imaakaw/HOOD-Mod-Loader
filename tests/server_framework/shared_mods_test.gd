extends SceneTree

const CorePatches := preload("res://hood_modloader/core_patches.gd")
const Patcher := preload("res://hood_modloader/script_patcher.gd")
const ServerLaunch := preload("res://hood_modloader/server_launch.gd")
const ServerDownloads := preload("res://hood_modloader/server_downloads.gd")
const ServerInstances := preload("res://hood_modloader/server_instances.gd")
const ServerFavorites := preload("res://hood_modloader/server_favorites.gd")
const ServerDirectory := preload("res://hood_modloader/server_directory.gd")


class TestUI:
	func add_menu_button(_label, _callback, _owner, _force, _anchor) -> void: pass
	func on_node(_type, _callback) -> void: pass
	func window(_id, _title, _build, _settings) -> void: pass
	func text_label(value: String, _size: int, _color: Color) -> Label:
		var label := Label.new()
		label.text = value
		return label
	func text(value: String, _dim: bool) -> Label:
		var label := Label.new()
		label.text = value
		return label
	func rule() -> Control: return HSeparator.new()
	func button(value: String, action: Callable, _size: int) -> Button:
		var button := Button.new()
		button.text = value
		button.pressed.connect(action)
		return button


class TestHood:
	signal player_ready(player)
	var ui := TestUI.new()


class TestNet:
	var mods := {}
	func my_info() -> Dictionary: return {"mods": mods}


class TestLoader extends Node:
	var hood := TestHood.new()
	var net := TestNet.new()
	var messages: Array[String] = []
	func log_info(message: String) -> void: messages.append(message)
	func log_error(message: String) -> void: messages.append(message)
	func tr_text(message: String) -> String: return message


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var loader_script := load("res://hood_modloader/mod_loader.gd") as Script
	assert(loader_script != null and loader_script.can_instantiate())
	var args := PackedStringArray(["--hood-server", "--hood-server-dir=/srv/hood"])
	assert(ServerLaunch.requested(args))
	assert(not ServerLaunch.requested(PackedStringArray(["--hood-server-dir=/srv/hood"])))
	assert(ServerLaunch.mods_dir(args, "/game") == "/srv/hood/mods")
	assert(ServerLaunch.mods_dir(PackedStringArray(["--hood-server"]), "/game") == "/game/server_mods")

	# Apply the actual patch definitions to a quest catalog fixture.
	var source := "extends RefCounted\nconst QUESTS: Array[Dictionary] = [{\"id\": \"intro\"}]\n"
	for dedicated in [false, true]:
		var patched := source
		for patch in CorePatches.list(dedicated):
			if patch["script"] == CorePatches.QUEST_CATALOG:
				var result := Patcher.apply_patch(patched, patch)
				assert(result["ok"])
				patched = result["source"]
		var script := GDScript.new()
		script.source_code = patched
		assert(script.reload() == OK)
		assert(script.QUESTS.size() == (0 if dedicated else 1))

	# Exercise the real patch pack build against an external dedicated cache.
	var path := "res://quest_test_fixture.gd"
	var fixture := FileAccess.open(path, FileAccess.WRITE)
	fixture.store_string(source)
	fixture.close()
	var patches: Array = []
	for patch in CorePatches.list(true):
		if patch["script"] == CorePatches.QUEST_CATALOG:
			var row: Dictionary = patch.duplicate()
			row["script"] = path
			patches.append(row)
	var patcher := Patcher.new()
	patcher.cache_dir = ProjectSettings.globalize_path("user://dedicated_cache")
	assert(patcher.build_and_mount(patches, "dedicated-test"))
	assert(patcher.failed.is_empty())
	assert(FileAccess.file_exists("user://dedicated_cache/hood_patches.pck"))
	assert(not FileAccess.file_exists("user://hood_cache/hood_patches.pck"))
	var catalog := load(path) as Script
	assert(catalog.QUESTS.is_empty())

	var base := OS.get_environment("HOOD_TEST_DIRECTORY")
	var sha := OS.get_environment("HOOD_TEST_ARCHIVE_HASH")
	assert(DirAccess.make_dir_recursive_absolute("user://mods") == OK)
	var personal := FileAccess.open("user://mods/personal.txt", FileAccess.WRITE)
	personal.store_string("personal data")
	personal.close()
	var downloader := ServerDownloads.new()
	root.add_child(downloader)
	var downloaded := await downloader.prepare(base, "published")
	assert(downloaded["ok"] and downloaded["count"] == 1, str(downloaded))
	var cached := String(downloaded["folder"]).path_join(sha + ".zip")
	assert(FileAccess.get_sha256(cached) == sha)
	assert(FileAccess.get_file_as_string("user://mods/personal.txt") == "personal data")
	var generation := String(downloaded["generation"])
	assert(FileAccess.file_exists(generation))
	var record_text := FileAccess.get_file_as_string(generation)
	var record = JSON.parse_string(record_text)
	assert(record.schema_version == 1 and record.server_id == "published")
	assert(record.directory_sha256 == base.sha256_text())
	assert(record.packages.size() == 1 and record.packages[0].sha256 == sha)
	var instance := String(downloaded["instance"])
	var staged := instance.path_join("mods").path_join(sha + ".zip")
	assert(instance.begins_with("user://hood_mods/server_instances/"))
	assert(FileAccess.get_sha256(staged) == sha)
	assert(FileAccess.get_file_as_string(instance.path_join("manifest.json")) == record_text)
	var original_bytes := FileAccess.get_file_as_bytes(cached)
	assert(record.packages[0].size == original_bytes.size())
	var again := await downloader.prepare(base, "published")
	assert(again["ok"] and again["folder"] == downloaded["folder"] and again["generation"] == generation)
	# A damaged generation is rejected, preserved, and rebuilt from verified cache.
	var damaged := FileAccess.open(staged, FileAccess.WRITE)
	damaged.store_buffer(PackedByteArray([4, 5, 6]))
	damaged.close()
	assert(not ServerInstances._verify(instance, record_text, {sha: original_bytes.size()}))
	assert(FileAccess.get_sha256(cached) == sha)
	var recovered := await downloader.prepare(base, "published")
	assert(recovered["ok"] and recovered["instance"] == instance, str(recovered))
	assert(FileAccess.get_sha256(staged) == sha)
	assert(FileAccess.get_sha256(cached) == sha)
	assert(FileAccess.get_file_as_string("user://mods/personal.txt") == "personal data")
	var generations := DirAccess.open(instance.get_base_dir())
	generations.include_hidden = true
	var quarantined: Array[String] = []
	for dir in generations.get_directories():
		if dir.begins_with(".quarantine-" + generation.get_file().get_basename() + "-"):
			quarantined.append(dir)
	assert(quarantined.size() == 1)
	var old_archive := instance.get_base_dir().path_join(quarantined[0]).path_join("mods").path_join(sha + ".zip")
	assert(FileAccess.get_file_as_bytes(old_archive) == PackedByteArray([4, 5, 6]))
	assert(not ServerInstances.prepare(base, "published", generation + "../invalid")["ok"])
	assert(not ServerInstances.prepare(base, "wrong", generation)["ok"])
	# A corrupted cache cannot be committed as a generation.
	var changed := FileAccess.open(cached, FileAccess.WRITE)
	changed.store_buffer(PackedByteArray([1, 2, 3]))
	changed.close()
	assert(ServerDownloads._record_generation(downloaded["folder"], base, "published", {sha: original_bytes.size()}) == "")
	assert(FileAccess.get_file_as_string(generation) == record_text)
	changed = FileAccess.open(cached, FileAccess.WRITE)
	changed.store_buffer(original_bytes)
	changed.close()
	# A damaged generation record must not be silently reused.
	changed = FileAccess.open(generation, FileAccess.WRITE)
	changed.store_string("damaged")
	changed.close()
	assert(not (await downloader.prepare(base, "published"))["ok"])
	changed = FileAccess.open(generation, FileAccess.WRITE)
	changed.store_string(record_text)
	changed.close()
	assert((await downloader.prepare(base, "published"))["ok"])
	# A new version gets a separate record, preserving the preceding generation.
	var updated := "updated package".to_utf8_buffer()
	var updated_hash := "updated package".sha256_text()
	var updated_file := String(downloaded["folder"]).path_join(updated_hash + ".zip")
	changed = FileAccess.open(updated_file, FileAccess.WRITE)
	changed.store_buffer(updated)
	changed.close()
	var next_generation := ServerDownloads._record_generation(downloaded["folder"], base, "published",
		{updated_hash: updated.size()})
	assert(next_generation != "" and next_generation != generation)
	assert(FileAccess.get_file_as_string(generation) == record_text)
	var next_record = JSON.parse_string(FileAccess.get_file_as_string(next_generation))
	assert(next_record.packages[0].sha256 == updated_hash)
	var next_instance := ServerInstances.prepare(base, "published", next_generation)
	assert(next_instance["ok"] and next_instance["folder"] != instance)
	assert(FileAccess.get_sha256(String(next_instance["folder"]).path_join("mods").path_join(updated_hash + ".zip")) == updated_hash)
	assert(FileAccess.get_sha256(staged) == sha)
	# A different server has a separate cache location and record.
	var other_folder := String(downloaded["folder"]).get_base_dir().path_join("other".sha256_text())
	assert(DirAccess.make_dir_recursive_absolute(other_folder) == OK)
	changed = FileAccess.open(other_folder.path_join(updated_hash + ".zip"), FileAccess.WRITE)
	changed.store_buffer(updated)
	changed.close()
	var other_generation := ServerDownloads._record_generation(other_folder, base, "other", {updated_hash: updated.size()})
	assert(other_generation != "" and other_generation != next_generation)
	assert(FileAccess.get_file_as_string(generation) == record_text)
	assert(JSON.parse_string(FileAccess.get_file_as_string(other_generation)).server_id == "other")
	var other_instance := ServerInstances.prepare(base, "other", other_generation)
	assert(other_instance["ok"] and other_instance["folder"] != next_instance["folder"])
	# A symlink in a generation must not be followed or silently reused.
	var moved := "user://mods/staging-test.saved"
	assert(DirAccess.rename_absolute(staged, moved) == OK)
	var instance_mods := DirAccess.open(instance.path_join("mods"))
	var link_result := instance_mods.create_link(ProjectSettings.globalize_path(cached), ProjectSettings.globalize_path(staged))
	if OS.get_name() == "Linux":
		assert(link_result == OK)
	if link_result == OK:
		assert(instance_mods.is_link(sha + ".zip"))
		assert(not ServerInstances.prepare(base, "published", generation)["ok"])
		assert(DirAccess.remove_absolute(staged) == OK)
	assert(DirAccess.rename_absolute(moved, staged) == OK)
	assert(ServerInstances.prepare(base, "published", generation)["ok"])
	# A hidden extra file or symlink to a directory is rejected.
	var hidden := FileAccess.open(instance.path_join("mods/.extra"), FileAccess.WRITE)
	hidden.store_string("unexpected")
	hidden.close()
	var extra_result := ServerInstances.prepare(base, "published", generation)
	assert(not extra_result["ok"] and extra_result["error"].contains("unexpected files or links"))
	assert(FileAccess.get_file_as_string(instance.path_join("mods/.extra")) == "unexpected")
	assert(DirAccess.remove_absolute(instance.path_join("mods/.extra")) == OK)
	var user_dir := DirAccess.open("user://")
	link_result = user_dir.create_link(ProjectSettings.globalize_path("user://mods"), ProjectSettings.globalize_path("user://linked-mods"))
	if OS.get_name() == "Linux":
		assert(link_result == OK)
	if link_result == OK:
		assert(not ServerInstances._safe_dir("user://linked-mods/outside", true))
		assert(not DirAccess.dir_exists_absolute("user://mods/outside"))
		assert(DirAccess.remove_absolute("user://linked-mods") == OK)
	# Cached ZIPs that are links are refused without touching their target.
	assert(DirAccess.rename_absolute(cached, moved) == OK)
	var cache_dir := DirAccess.open(String(downloaded["folder"]))
	link_result = cache_dir.create_link(ProjectSettings.globalize_path(moved), ProjectSettings.globalize_path(cached))
	if OS.get_name() == "Linux":
		assert(link_result == OK)
	if link_result == OK:
		assert(not (await downloader.prepare(base, "published"))["ok"])
		assert(FileAccess.get_sha256(moved) == sha)
		assert(DirAccess.remove_absolute(cached) == OK)
	assert(DirAccess.rename_absolute(moved, cached) == OK)
	assert(FileAccess.get_file_as_string("user://mods/personal.txt") == "personal data")
	assert(not (await downloader.prepare(base, "legacy"))["ok"])
	assert(not (await downloader.prepare(base, "../published"))["ok"])
	var unavailable := await downloader.prepare(base, "legacy")
	assert(String(unavailable["error"]).contains("Refresh"))
	var too_large := await downloader.prepare(base, "oversized")
	assert(not too_large["ok"] and String(too_large["error"]).contains("16 MiB"))
	var bad_name := await downloader.prepare(base, "bad-name")
	assert(not bad_name["ok"] and String(bad_name["error"]).contains("invalid name"))
	var invalid_zip := await downloader.prepare(base, "bad-zip")
	assert(not invalid_zip["ok"] and String(invalid_zip["error"]).contains("invalid"))

	# The fixture deliberately advertises one checksum and returns different bytes.
	var bad_base := OS.get_environment("HOOD_TEST_BAD_DIRECTORY")
	var bad := await downloader.prepare(bad_base, "published")
	assert(not bad["ok"] and String(bad["error"]).contains("SHA-256"), str(bad))
	var loader := TestLoader.new()
	var requirements := {"protocol": 1, "mods": {
		"download-smoke-test": {"version": "1", "hash": "1234567890abcdef", "mp": "required"},
	}}
	root.add_child(loader)
	var browser = load("res://hood_modloader/server_browser.gd").new(loader)
	browser._status = Label.new()
	loader.add_child(browser._status)
	var net := root.get_node("Net")
	var mode = load("res://hood_modloader/server_mode.gd").new(loader)
	loader.add_child(mode)
	mode._config_path = "user://demo-config.cfg"
	mode._config.set_value("server", "id", "game-session")
	mode._config.set_value("server", "mode", "sUrViVaL")
	mode._config.set_value("admin", "password", "demo-password")
	mode._config.set_value("directory", "url", "https://configured.example")
	mode._config.set_value("directory", "token", "configured-token")
	OS.set_environment("HOOD_LOCAL_DIRECTORY_URL", "http://not-local.invalid")
	OS.set_environment("HOOD_LOCAL_DIRECTORY_TOKEN", "directory-test-only")
	assert(mode._load_settings())
	assert(mode._directory_url == "https://configured.example" and not mode._local_shared_mods)
	OS.set_environment("HOOD_LOCAL_DIRECTORY_URL", base)
	assert(mode._load_settings())
	assert(mode._directory_url == base and mode._directory_token == "directory-test-only" and mode._local_shared_mods)
	OS.unset_environment("HOOD_LOCAL_DIRECTORY_URL")
	OS.unset_environment("HOOD_LOCAL_DIRECTORY_TOKEN")
	mode._server_id = "game-session"
	mode._server_name = "Published from Godot"
	mode._active = true
	net.server = true
	mode._send_heartbeat()
	assert(not mode._request_busy)
	assert(mode._heartbeat.use_threads)
	mode._heartbeat.timeout = 0.5
	net.session_started.emit()
	assert(mode._request_busy and not mode._timer.is_stopped())
	# Simulate world loading blocking the main thread beyond the request timeout.
	OS.delay_msec(1500)
	var heartbeat_response = await mode._heartbeat.request_completed
	assert(heartbeat_response[0] == HTTPRequest.RESULT_SUCCESS and heartbeat_response[1] == 200)
	assert(loader.messages.has("server directory: heartbeat accepted"))
	net.session_ended.emit("closed")
	assert(mode._timer.is_stopped() and not mode._directory_published)
	mode._send_heartbeat()
	assert(not mode._request_busy)
	net.server = false

	var config := ConfigFile.new()
	config.set_value("directory", "url", base + "/")
	assert(config.save(ServerDirectory.DEFAULT_CONFIG) == OK)
	assert(browser._read_directory_url() == base)
	browser._directory_edit = LineEdit.new()
	loader.add_child(browser._directory_edit)
	browser._directory_edit.text = browser._read_directory_url()
	browser._refresh_directory(false)
	assert(browser._http_busy)
	await browser._http.request_completed
	assert(not FileAccess.file_exists(browser.DIRECTORY_FILE))
	var advertised: Array = browser._public_servers.filter(func(row): return row.id == "game-session")
	assert(advertised.size() == 1 and advertised[0].game_id == "hood" and advertised[0].shared_mods == true)
	assert(advertised[0].mode == "SURVIVAL")
	assert(advertised[0].mod_requirements.protocol == 1 and advertised[0].mod_requirements.mods.is_empty(), str(advertised[0]))
	var published_rows: Array = browser._public_servers.filter(func(row): return row.id == "published")
	assert(published_rows.size() == 1 and published_rows[0].mode == "RP")
	# Filter the actual directory rows and preserve unknown legacy entries under ALL.
	browser._server_list = VBoxContainer.new()
	loader.add_child(browser._server_list)
	browser._search_edit = LineEdit.new()
	loader.add_child(browser._search_edit)
	browser._favorites_button = loader.hood.ui.button("FAVORITES", browser._toggle_favorites_only, UIThemeLegacy.FONT_MD)
	loader.add_child(browser._favorites_button)
	browser._mode_button = loader.hood.ui.button("MODE: ALL", browser._cycle_mode, UIThemeLegacy.FONT_MD)
	loader.add_child(browser._mode_button)
	browser._fill_server_list()
	assert(_has_label(browser._server_list, "Published from Godot"))
	assert(_has_label(browser._server_list, "Survival"))
	browser._mode_button.pressed.emit() # ALL -> RP
	await process_frame
	assert(browser._selected_mode == "RP" and browser._mode_button.text == "MODE: RP")
	assert(not _has_label(browser._server_list, "Published from Godot"))
	assert(_has_label(browser._server_list, "RP"))
	browser._mode_button.pressed.emit() # RP -> PvP
	await process_frame
	assert(browser._selected_mode == "PVP" and _has_label(browser._server_list, "PvP"))
	browser._search_edit.text = "not a matching server"
	browser._fill_server_list()
	await process_frame
	assert(not _has_label(browser._server_list, "PvP"))
	browser._search_edit.text = ""
	for i in range(5): browser._cycle_mode()
	await process_frame
	assert(browser._selected_mode == "" and _has_label(browser._server_list, "Published from Godot"))
	assert(ServerDirectory.mode([]) == "" and ServerDirectory.mode("unknown") == "")
	var fav_identity := ServerFavorites.identity(base, "published")
	assert(not fav_identity.is_empty())
	assert(ServerFavorites.identity(base, "../bad").is_empty())
	assert(ServerFavorites.identity(base + "/", "published") == fav_identity)
	# The favorite toggle is attached to the real public card.
	var rp_card := _find_card(browser._server_list, "My RP Server")
	assert(rp_card != null)
	var favorite_button := _find_button(rp_card, "FAV")
	assert(favorite_button != null and favorite_button.tooltip_text == "Add favorite")
	favorite_button.pressed.emit()
	await process_frame
	assert(ServerFavorites.contains(ServerFavorites.read()["items"], fav_identity))
	rp_card = _find_card(browser._server_list, "My RP Server")
	assert(_find_button(rp_card, "FAV *").tooltip_text == "Remove favorite")
	_find_button(rp_card, "FAV *").pressed.emit()
	await process_frame
	assert(not ServerFavorites.contains(ServerFavorites.read()["items"], fav_identity))
	rp_card = _find_card(browser._server_list, "My RP Server")
	_find_button(rp_card, "FAV").pressed.emit()
	await process_frame
	assert(ServerFavorites.contains(ServerFavorites.read()["items"], fav_identity))
	# Saving another server and removing it must preserve the first one.
	assert(ServerFavorites.toggle(base, "game-session")["ok"])
	assert(ServerFavorites.toggle(base, "game-session")["ok"])
	assert(ServerFavorites.contains(ServerFavorites.read()["items"], fav_identity))
	# Recover the prior favorites if the program stopped between moving files.
	assert(DirAccess.rename_absolute(ServerFavorites.FILE, ServerFavorites.BACKUP) == OK)
	assert(ServerFavorites.contains(ServerFavorites.read()["items"], fav_identity))
	assert(ServerFavorites.toggle(base, "game-session")["ok"])
	assert(ServerFavorites.toggle(base, "game-session")["ok"])
	assert(ServerFavorites.contains(ServerFavorites.read()["items"], fav_identity))
	assert(not ServerFavorites.contains(ServerFavorites.read()["items"], ServerFavorites.identity(bad_base, "published")))
	browser._favorites_button.pressed.emit()
	await process_frame
	assert(browser._favorites_only and _has_label(browser._server_list, "My RP Server"))
	assert(not _has_label(browser._server_list, "Published from Godot"))
	assert(not _has_label(browser._server_list, "Saved servers"))
	browser._selected_mode = "PVP"
	browser._fill_server_list()
	await process_frame
	assert(not _has_label(browser._server_list, "My RP Server"))
	browser._selected_mode = ""
	browser._search_edit.text = "missing"
	browser._fill_server_list()
	await process_frame
	assert(not _has_label(browser._server_list, "My RP Server"))
	browser._search_edit.text = ""
	browser._fill_server_list()
	await process_frame
	# Favorite JOIN must use the published entry's mod confirmation.
	rp_card = _find_card(browser._server_list, "My RP Server")
	_find_button(rp_card, "JOIN").pressed.emit()
	var fav_dialog := loader.get_node("HoodServerModDownload") as ConfirmationDialog
	assert(fav_dialog.visible and net.joins.is_empty())
	fav_dialog.get_cancel_button().pressed.emit()
	await process_frame
	assert(not browser._join_pending and net.joins.is_empty())
	# Corrupt local data must not be overwritten by a favorite click.
	var original_favorites := FileAccess.get_file_as_string(ServerFavorites.FILE)
	var corrupted := FileAccess.open(ServerFavorites.FILE, FileAccess.WRITE)
	corrupted.store_string("{broken")
	corrupted.close()
	assert(not ServerFavorites.toggle(base, "published")["ok"])
	assert(FileAccess.get_file_as_string(ServerFavorites.FILE) == "{broken")
	browser._fill_server_list()
	await process_frame
	assert(_has_label(browser._server_list, "Could not read favorites. Check your local files."))
	assert(not _has_label(browser._server_list, "No favorite servers currently listed."))
	corrupted = FileAccess.open(ServerFavorites.FILE, FileAccess.WRITE)
	corrupted.store_string(original_favorites)
	corrupted.close()
	# A link to another file must never be used as the favorites store.
	var preserved_path := ServerFavorites.FILE + ".preserved"
	assert(DirAccess.rename_absolute(ServerFavorites.FILE, preserved_path) == OK)
	var private_path := "user://mods/personal.txt"
	var favorites_dir := DirAccess.open(ServerFavorites.FILE.get_base_dir())
	var link_error := favorites_dir.create_link(ProjectSettings.globalize_path(private_path), ProjectSettings.globalize_path(ServerFavorites.FILE))
	if OS.get_name() == "Linux":
		assert(link_error == OK)
	if link_error == OK:
		assert(not ServerFavorites.toggle(base, "published")["ok"])
		assert(FileAccess.get_file_as_string(private_path) == "personal data")
		assert(DirAccess.remove_absolute(ServerFavorites.FILE) == OK)
	assert(DirAccess.rename_absolute(preserved_path, ServerFavorites.FILE) == OK)
	var published_requirements = published_rows[0].mod_requirements
	assert(published_requirements.protocol == 1)
	assert(published_requirements.mods["download-smoke-test"].hash == "1234567890abcdef")
	assert(published_requirements.mods["download-smoke-test"].version == "1")
	browser._directory_edit.text = bad_base
	browser._refresh_directory()
	assert(browser._http_busy)
	await browser._http.request_completed
	assert(browser._public_servers.map(func(row): return row.id) == ["hood", "old-hood"])
	assert(_has_label(browser._server_list, "No favorite servers currently listed."))
	browser._favorites_button.pressed.emit()
	await process_frame
	assert(not browser._favorites_only)
	assert(browser._read_directory_url() == bad_base)

	DirAccess.remove_absolute(cached)
	assert(not FileAccess.file_exists(cached))
	browser._join_public("127.0.0.1", 27015, "published", true, base)
	var dialog := loader.get_node("HoodServerModDownload") as ConfirmationDialog
	assert(dialog.visible and dialog.ok_button_text == "Download")
	assert(dialog.dialog_text.contains("manually"))
	browser._join_public("127.0.0.1", 27016, "legacy", false, "")
	await create_timer(0.1).timeout
	assert(net.joins.is_empty() and not FileAccess.file_exists(cached))
	dialog.get_cancel_button().pressed.emit()
	await process_frame
	assert(not browser._join_pending)
	assert(net.joins.is_empty() and not FileAccess.file_exists(cached))

	browser._join_public("127.0.0.1", 27015, "empty", true, base, requirements)
	dialog = loader.get_node("HoodServerModDownload") as ConfirmationDialog
	dialog.get_ok_button().pressed.emit()
	await _wait_for_join_attempt(browser)
	assert(net.joins.is_empty() and browser._status.text.contains("not active"))

	browser._join_public("127.0.0.1", 27015, "published", true, bad_base)
	dialog = loader.get_node("HoodServerModDownload") as ConfirmationDialog
	dialog.get_ok_button().pressed.emit()
	await _wait_for_join_attempt(browser)
	assert(net.joins.is_empty())
	browser._join_public("127.0.0.1", 27015, "published", true, base, requirements)
	dialog = loader.get_node("HoodServerModDownload") as ConfirmationDialog
	dialog.get_ok_button().pressed.emit()
	await _wait_for_join_attempt(browser)
	assert(net.joins.is_empty() and FileAccess.get_sha256(cached) == sha)
	assert(browser._status.text.contains("not active"))
	# Joining no longer prepares an isolated instance or installs mods, even if
	# an old instance has unexpected content. It tells the player where to install.
	hidden = FileAccess.open(instance.path_join("mods/.extra"), FileAccess.WRITE)
	hidden.store_string("unexpected")
	hidden.close()
	browser._join_public("127.0.0.1", 27015, "published", true, base, requirements)
	dialog = loader.get_node("HoodServerModDownload") as ConfirmationDialog
	dialog.get_ok_button().pressed.emit()
	await _wait_for_join_attempt(browser)
	assert(net.joins.is_empty() and browser._status.text.contains("Copy the ZIP files"))
	assert(browser._status.text.contains(ProjectSettings.globalize_path(downloaded["folder"])))
	assert(FileAccess.get_file_as_string(instance.path_join("mods/.extra")) == "unexpected")
	assert(FileAccess.get_file_as_string("user://mods/personal.txt") == "personal data")
	assert(DirAccess.remove_absolute(instance.path_join("mods/.extra")) == OK)
	loader.net.mods = requirements["mods"].duplicate(true)
	loader.net.mods["client-cosmetic"] = {"version": "1", "hash": "", "mp": "local"}
	browser._join_public("127.0.0.1", 27015, "published", true, base, requirements)
	dialog = loader.get_node("HoodServerModDownload") as ConfirmationDialog
	dialog.get_ok_button().pressed.emit()
	await _wait_for_join_attempt(browser)
	assert(net.joins.size() == 1)
	loader.net.mods["download-smoke-test"]["hash"] = "abcdef1234567890"
	assert(browser._requirements_problem(requirements).contains("do not match"))
	var no_hash := {"protocol": 1, "mods": {"missing-hash": {"version": "1", "hash": "", "mp": "required"}}}
	assert(browser._requirements_problem(no_hash).contains("cannot be checked"))
	browser._join_public("127.0.0.1", 27015, "published", true, base)
	dialog = loader.get_node("HoodServerModDownload") as ConfirmationDialog
	dialog.get_ok_button().pressed.emit()
	await _wait_for_join_attempt(browser)
	assert(net.joins.size() == 1 and browser._status.text.contains("cannot be checked"))
	browser._join_public("127.0.0.1", 27016, "legacy", false, "")
	assert(net.joins.size() == 2)
	var bridge := preload("res://hood_modloader/sandbox_launch.gd")
	var isolated_game := "user://isolated-game"
	assert(DirAccess.make_dir_recursive_absolute(isolated_game) == OK)
	var ticket := FileAccess.open(isolated_game.path_join(bridge.JOIN_FILE), FileAccess.WRITE)
	ticket.store_string(JSON.stringify({"address": "192.0.2.10", "port": 27015, "requirements": requirements}))
	ticket.close()
	var destination: Dictionary = bridge.take_destination(isolated_game)
	assert(not destination.is_empty())
	assert(bridge.take_destination(isolated_game).is_empty())
	assert(browser._join_isolated(destination).contains("do not match"))
	assert(net.joins.size() == 2)
	loader.net.mods = requirements["mods"].duplicate(true)
	assert(browser._join_isolated({"address": "127.0.0.1", "port": 27015, "requirements": requirements}) != "")
	assert(net.joins.size() == 2)
	var menu := Control.new()
	menu.hide()
	root.add_child(menu)
	browser._isolated_destination = destination
	browser._on_isolated_menu(menu)
	await process_frame
	assert(net.joins.size() == 2)
	menu.show()
	await process_frame
	assert(net.joins.size() == 3 and net.joins.back()[0] == "192.0.2.10" and net.joins.back()[1] == 27015)
	menu.hide()
	menu.show()
	await process_frame
	assert(net.joins.size() == 3)
	menu.free()
	browser = null
	loader.queue_free()
	await process_frame
	print("PASS: dedicated launch and quest catalog, real mod download, cache and checksum rejection")
	quit()


func _wait_for_join_attempt(browser) -> void:
	var deadline := Time.get_ticks_msec() + 5000
	while browser._join_pending and Time.get_ticks_msec() < deadline:
		await process_frame
	assert(not browser._join_pending)


func _has_label(node: Node, target: String) -> bool:
	if node is Label and node.text == target and not node.is_queued_for_deletion():
		return true
	for child in node.get_children():
		if not child.is_queued_for_deletion() and _has_label(child, target):
			return true
	return false


func _find_card(container: Node, title: String) -> Node:
	for child in container.get_children():
		if child is PanelContainer and not child.is_queued_for_deletion() and _has_label(child, title):
			return child
	return null


func _find_button(node: Node, text: String) -> Button:
	if node is Button and node.text == text and not node.is_queued_for_deletion():
		return node
	for child in node.get_children():
		var found := _find_button(child, text)
		if found != null:
			return found
	return null
