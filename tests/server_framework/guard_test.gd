extends SceneTree

const Guard := preload("res://hood_modloader/security/mod_guard.gd")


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
	print("PASS: guard scans binary and malformed text without UTF-8 errors")
	quit(0)
