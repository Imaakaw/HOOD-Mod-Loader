extends SceneTree

const Guard := preload("res://hood_modloader/security/mod_guard.gd")
const Universal := preload("res://hood_modloader/compat/universal.gd")


func _initialize() -> void:
	var findings: Array = []
	assert(Guard._valid_utf8("canción € 😀".to_utf8_buffer()))
	for invalid in [
		PackedByteArray([0xff]), PackedByteArray([0xc0, 0x80]),
		PackedByteArray([0xe0, 0x80, 0x80]), PackedByteArray([0xed, 0xa0, 0x80]),
		PackedByteArray([0xf4, 0x90, 0x80, 0x80]), PackedByteArray([0xe2, 0x82]),
	]:
		assert(not Guard._valid_utf8(invalid))
	# Unknown binary files still undergo signature checks, without trying to decode invalid UTF-8.
	var binary := PackedByteArray([0xff])
	binary.append_array("\nHTTPRequest.new()\n".to_utf8_buffer())
	Guard._scan_file("model.binary", binary, findings)
	assert(findings.any(func(f): return f.perm == "network"))
	findings.clear()
	Guard._scan_file("script.gd", binary, findings)
	assert(findings.any(func(f): return f.perm == "hidden_code"))
	assert(findings.any(func(f): return f.perm == "network"))
	findings.clear()
	Guard._scan_file("disguised.png", PackedByteArray([0x4d, 0x5a, 0xff]), findings)
	assert(findings.any(func(f): return f.perm == "blocked"))
	findings.clear()
	Guard._scan_file("mod.json", '{"patch": "HTTPRequest.new()"}'.to_utf8_buffer(), findings)
	assert(findings.any(func(f): return f.perm == "network"))
	findings.clear()
	var utf16 := PackedByteArray([0xff, 0xfe, 0x48, 0, 0x69, 0])
	assert(Guard.is_utf16(utf16))
	assert(Guard.is_utf16(PackedByteArray([0xfe, 0xff, 0, 0x48])))
	assert(not Guard.is_utf16(PackedByteArray([0xff, 0xfe, 0, 0])))
	Guard._scan_file("main.gd", utf16, findings)
	assert(findings.any(func(f): return f.perm == "hidden_code" and f.text.contains("UTF-16")))
	var folder := "user://encoding_test"
	DirAccess.make_dir_recursive_absolute(folder)
	var file := FileAccess.open(folder.path_join("mod.json"), FileAccess.WRITE)
	file.store_buffer(utf16)
	file.close()
	var errors: Array = []
	Universal.detect(folder, "test", "", func(message): errors.append(message))
	assert(errors.size() == 1 and errors[0].contains("UTF-16") and errors[0].contains("mod.json"))
	DirAccess.remove_absolute(folder.path_join("mod.json"))
	file = FileAccess.open(folder.path_join("manifest.json"), FileAccess.WRITE)
	file.store_buffer(utf16)
	file.close()
	file = FileAccess.open(folder.path_join("mod_main.gd"), FileAccess.WRITE)
	file.store_string("extends Node\n")
	file.close()
	errors.clear()
	Universal.detect(folder, "test", "", func(message): errors.append(message))
	assert(errors.size() == 1 and errors[0].contains("UTF-16") and errors[0].contains("manifest.json"))
	DirAccess.remove_absolute(folder.path_join("manifest.json"))
	DirAccess.remove_absolute(folder.path_join("mod_main.gd"))
	DirAccess.remove_absolute(folder)
	var zip_path := "user://encoding_test.zip"
	var zip := ZIPPacker.new()
	assert(zip.open(zip_path) == OK)
	assert(zip.start_file("mods/example/mod.json") == OK)
	assert(zip.write_file(utf16) == OK)
	assert(zip.close_file() == OK)
	zip.close()
	assert(Guard.zip_manifest(zip_path).is_empty())
	assert(Guard.scan_zip(zip_path, []).findings.any(func(f): return f.perm == "hidden_code" and f.text.contains("UTF-16")))
	DirAccess.remove_absolute(zip_path)
	print("PASS: guard scans binary and malformed text without UTF-8 errors")
	quit(0)
