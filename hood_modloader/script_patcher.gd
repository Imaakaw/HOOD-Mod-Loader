extends RefCounted
## Builds a small .pck that replaces game scripts with patched copies, then mounts it over res://.
## For every patched script it adds the patched source as a text .gd at the script's own path plus a
## <path>.remap pointing at it (instead of the game's .gdc), so EVERY way the game loads that script
## (load, preload, class_name) gets the patched version. Must run before the game loads the script (first autoload, in _init).
## Engine-only on purpose: this file must not mention any of the game's classes or autoloads.

const Gdc := preload("res://hood_modloader/gdc_source.gd")
const CACHE := "user://hood_cache"
const PACK := CACHE + "/hood_patches.pck"
const INFO := CACHE + "/hood_patches.json"

var log_info: Callable
var log_error: Callable
## Results, filled by build_and_mount().
var applied: Array = []      # [{script, mod, desc}]
var failed: Array = []       # [{script, mod, desc, error}]
var scripts: PackedStringArray = []  # scripts actually replaced


## patches: Array of {script, mod, desc, optional, and one of:
##   find + replace           exact text, first occurrence (or every one with "all": true)
##   regex + replace          RegEx.sub on the whole source ("all" defaults to true)
##   func + prepend           inserts lines at the top of `func <name>(...)`'s body
##   append                   adds text at the end of the script (new functions, inner classes)}
func build_and_mount(patches: Array, cache_key: String) -> bool:
	DirAccess.make_dir_recursive_absolute(CACHE + "/build")
	if patches.is_empty():
		return true
	if _try_cache(cache_key):
		_log("patch cache hit: %d script(s), %d patch(es)" % [scripts.size(), applied.size()])
		return ProjectSettings.load_resource_pack(PACK, true)

	var by_script := {}
	for p: Dictionary in patches:
		var key := String(p.get("script", ""))
		if not by_script.has(key):
			by_script[key] = []
		by_script[key].append(p)

	var packer := PCKPacker.new()
	if packer.pck_start(PACK) != OK:
		_err("cannot create " + PACK)
		return false
	var t0 := Time.get_ticks_msec()
	for script_path: String in by_script:
		var dec := Gdc.decompile(script_path)
		if not dec["ok"]:
			for p: Dictionary in by_script[script_path]:
				_fail_patch(p, "decompile failed: " + str(dec["error"]))
			continue
		var vanilla: String = dec["source"]
		var src := vanilla
		var changed := false
		var touched: Array = []   # mods (not "core") whose changes this script already holds
		var list: Array = by_script[script_path]
		var i := 0
		while i < list.size():
			# one mod's patches on this script go in together or not at all (core patches: one by one)
			var mod := String(list[i].get("mod", "?"))
			var group: Array = []
			while i < list.size() and String(list[i].get("mod", "?")) == mod and (mod != "core" or group.is_empty()):
				group.append(list[i])
				i += 1
			var before := src
			var done: Array = []
			var bad := {}
			for p: Dictionary in group:
				var res := apply_patch(src, p)
				if res["ok"]:
					src = res["source"]
					done.append(p)
				elif bool(p.get("optional", false)) or mod == "core":
					_fail_patch(p, res["error"])
				else:
					bad = {"p": p, "error": res["error"]}
					break
			if not bad.is_empty():
				src = before   # never half of a mod's changes to a script: that is what crashes games
				var others := touched.filter(func(t) -> bool: return t != mod)
				# its target is in the game's own script, so another mod changed that spot first: a clash
				var clash: bool = not others.is_empty() and bool(apply_patch(vanilla, bad["p"])["ok"])
				_fail_patch(bad["p"], String(bad["error"]), others if clash else [], group.size())
				continue
			for p: Dictionary in done:
				applied.append({"script": script_path, "mod": p.get("mod", "?"), "desc": p.get("desc", "")})
				changed = true
			if not done.is_empty() and mod != "core" and not touched.has(mod):
				touched.append(mod)
		if not changed:
			continue
		# The patched source goes at the script's ORIGINAL path, and the .remap points at itself:
		# Godot names a remapped script after the file it read, and a class_name script must keep
		# its registered path ("Class X hides a global script class" otherwise).
		var rel := script_path.trim_prefix("res://")
		var local := CACHE + "/build/" + rel.replace("/", "__")
		_write(local, src)
		_write(local + ".remap", "[remap]\n\npath=\"%s\"\n" % script_path)
		packer.add_file(script_path, local)
		packer.add_file(script_path + ".remap", local + ".remap")
		scripts.append(script_path)
	packer.flush()
	_write(INFO, JSON.stringify({"key": cache_key, "scripts": scripts, "applied": applied, "failed": failed}, "\t"))
	_log("patched %d script(s) with %d patch(es), %d failed, in %d ms" % [
		scripts.size(), applied.size(), failed.size(), Time.get_ticks_msec() - t0])
	if scripts.is_empty():
		return true
	return ProjectSettings.load_resource_pack(PACK, true)


static func apply_patch(src: String, p: Dictionary) -> Dictionary:
	var replace := String(p.get("replace", ""))
	if p.has("find"):
		var find := String(p["find"])
		var at := src.find(find)
		if at == -1:
			return {"ok": false, "error": "text not found: " + find.left(80).c_escape()}
		if bool(p.get("all", false)):
			return {"ok": true, "source": src.replace(find, replace)}
		return {"ok": true, "source": src.left(at) + replace + src.substr(at + find.length())}
	if p.has("regex"):
		var re := RegEx.new()
		if re.compile(String(p["regex"])) != OK:
			return {"ok": false, "error": "bad regex"}
		if re.search(src) == null:
			return {"ok": false, "error": "regex not found: " + String(p["regex"]).left(80)}
		return {"ok": true, "source": re.sub(src, replace, bool(p.get("all", true)))}
	if p.has("func"):
		var re := RegEx.new()
		re.compile("(?m)^(\\t*)(static )?func " + String(p["func"]) + "\\(")
		var m := re.search(src)
		if m == null:
			return {"ok": false, "error": "func not found: " + String(p["func"])}
		var indent := m.get_string(1) + "\t"
		# the body starts after the line that closes the signature with ':'
		var depth := 0
		var i := m.get_end() - 1
		while i < src.length():
			var c := src[i]
			if c == "(":
				depth += 1
			elif c == ")":
				depth -= 1
			elif c == ":" and depth == 0:
				break
			i += 1
		var eol := src.find("\n", i)
		if eol == -1:
			return {"ok": false, "error": "func signature not closed: " + String(p["func"])}
		var body := PackedStringArray()
		for line in String(p.get("prepend", "pass")).split("\n"):
			body.append(indent + line)
		return {"ok": true, "source": src.left(eol + 1) + "\n".join(body) + "\n" + src.substr(eol + 1)}
	if p.has("append"):
		return {"ok": true, "source": src + "\n\n" + String(p["append"]) + "\n"}
	return {"ok": false, "error": "patch needs find, regex, func or append"}


func _try_cache(cache_key: String) -> bool:
	if not FileAccess.file_exists(PACK) or not FileAccess.file_exists(INFO):
		return false
	var info = JSON.parse_string(FileAccess.get_file_as_string(INFO))
	if typeof(info) != TYPE_DICTIONARY or info.get("key", "") != cache_key:
		return false
	scripts = PackedStringArray(info.get("scripts", []))
	applied = info.get("applied", [])
	failed = info.get("failed", [])
	for f: Dictionary in failed:
		_report(f)
	return true


## clash_with: other mods that changed the same code first. dropped: how many of this mod's changes to the script were left out.
func _fail_patch(p: Dictionary, error: String, clash_with: Array = [], dropped := 1) -> void:
	var row := {"script": p.get("script", ""), "mod": p.get("mod", "?"), "desc": p.get("desc", ""), "error": error,
		"conflict": clash_with, "dropped": dropped, "optional": bool(p.get("optional", false))}
	failed.append(row)
	_report(row)


## One failed patch in the log (also when it comes back from the patch cache).
func _report(row: Dictionary) -> void:
	var clash_with: Array = row.get("conflict", [])
	var dropped := int(row.get("dropped", 1))
	var error := String(row.get("error", ""))
	if not clash_with.is_empty():
		_err("[%s] its %d change(s) to %s were NOT applied: %s already changed the same code. The game keeps running; keep only one of these mods" % [
			row["mod"], dropped, row["script"], ", ".join(PackedStringArray(clash_with))])
	elif dropped > 1:
		_err("[%s] patch failed on %s: %s (%s); none of its %d changes to that script were applied" % [
			row["mod"], row["script"], error, row["desc"], dropped])
	elif bool(row.get("optional", false)):
		_log("[%s] optional patch skipped on %s: %s" % [row["mod"], row["script"], error])
	else:
		_err("[%s] patch failed on %s: %s (%s)" % [row["mod"], row["script"], error, row["desc"]])


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(text)


func _log(msg: String) -> void:
	if log_info.is_valid():
		log_info.call(msg)


func _err(msg: String) -> void:
	if log_error.is_valid():
		log_error.call(msg)
