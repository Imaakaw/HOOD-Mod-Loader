extends RefCounted
## The overlay pack: one .pck with the files of every replacement mod and Godot Mod Loader mod that is on,
## mounted over res:// so the game loads the mods' files instead of its own. Files that are still raw (as the
## mod author made them, not exported by the Godot editor) are converted the way the editor would import them:
##   textures .png .jpg .jpeg .webp .tga .bmp .svg -> lossless texture, with mipmaps if the game's had them
##   sounds   .ogg .wav .mp3                         -> audio stream, looping like the game's own
##   models   .glb .gltf .fbx                        -> scene
##   fonts    .ttf .otf .woff .woff2                  -> font
## plus a <file>.import that points the game at the converted copy. Scripts, scenes and resources
## (.gd .tscn .tres .scn .res) get a .remap to themselves (the game's own .remap points at its exported copy).
## Anything else (json, cfg, csv...) goes in as it is, and so does whatever the mod ships with its own
## .import/.remap (exported from the editor). Rebuilt only when a mod file, the mod list or the game changes.
## Engine-only: runs in the loader's early phase.

const Gml := preload("res://hood_modloader/compat/gml/gml.gd")
const FORMAT := 2
const CACHE := "user://hood_cache"
var cache_dir := CACHE
const VROOT := "res://hood_overlay"
const TEX := ["png", "jpg", "jpeg", "webp", "tga", "bmp", "svg"]
const SND := ["ogg", "wav", "mp3"]
const MODEL := ["glb", "gltf", "fbx"]
const FONT := ["ttf", "otf", "woff", "woff2"]
const REMAPPED := ["gd", "tscn", "tres", "scn", "res"]
const LOOP_PROPS := ["loop", "loop_offset", "loop_mode", "loop_begin", "loop_end", "bpm", "beat_count", "bar_beats"]

var log_info: Callable
var log_error: Callable
## res path -> mod id, for every file in the pack.
var files := {}


## entries: [{mod, root, prefix, files: [paths relative to root], gml: bool}]. Returns the pack's cache key
## ("" when there is nothing to mount or it failed).
func build_and_mount(entries: Array, game_stamp: String) -> String:
	if entries.is_empty():
		return ""
	var key := _key(entries, game_stamp)
	var info := _read(cache_dir.path_join("hood_overlay.json"))
	if String(info.get("key", "")) == key and FileAccess.file_exists(cache_dir.path_join("hood_overlay.pck")):
		files = info.get("files", {})
		if ProjectSettings.load_resource_pack(cache_dir.path_join("hood_overlay.pck"), true):
			log_info.call("overlay cache hit: %d file(s)" % files.size())
			return key
	var t0 := Time.get_ticks_msec()
	_clear(cache_dir.path_join("overlay_build"))
	DirAccess.make_dir_recursive_absolute(cache_dir.path_join("overlay_build"))
	var packer := PCKPacker.new()
	if packer.pck_start(cache_dir.path_join("hood_overlay.pck")) != OK:
		log_error.call("cannot create " + cache_dir.path_join("hood_overlay.pck"))
		return ""
	files = {}
	for e: Dictionary in entries:
		var mod_id := String(e["mod"])
		var root := String(e["root"])
		var prefix := String(e.get("prefix", ""))
		var rels: Array = e["files"]
		var have := {}
		for r in rels:
			have[String(r)] = true
		var n := 0
		var replaced := 0
		for r in rels:
			var rel := String(r)
			var dest := "res://" + prefix + rel
			if files.has(dest):
				log_error.call("%s comes from %s too; %s's copy is used" % [dest, mod_id, files[dest]], mod_id)
				continue
			var src := root.path_join(rel)
			var ext := rel.get_extension().to_lower()
			var ok := false
			if have.has(rel + ".import") or have.has(rel + ".remap") or ext in ["import", "remap"] or rel.begins_with(".godot/"):
				ok = _raw(packer, dest, src)
			elif ext in TEX or ext in SND or ext in MODEL or ext in FONT:
				ok = _convert(packer, dest, src, ext, mod_id)
			elif ext in REMAPPED:
				ok = _remapped(packer, dest, src, bool(e.get("gml", false)) and ext == "gd")
			else:
				ok = _raw(packer, dest, src)
			if ok:
				files[dest] = mod_id
				n += 1
				if _in_game(dest):
					replaced += 1
		log_info.call("overlay: %d file(s), %d of them replace game files" % [n, replaced], mod_id)
	packer.flush()
	_write(cache_dir.path_join("hood_overlay.json"), JSON.stringify({"key": key, "files": files}, "\t"))
	log_info.call("overlay pack built: %d file(s) in %d ms" % [files.size(), Time.get_ticks_msec() - t0])
	if not ProjectSettings.load_resource_pack(cache_dir.path_join("hood_overlay.pck"), true):
		log_error.call("failed to mount " + cache_dir.path_join("hood_overlay.pck"))
		return ""
	return key


# ------------------------------------------------------------------ files

func _raw(packer: PCKPacker, dest: String, src: String) -> bool:
	return packer.add_file(dest, src) == OK


## Scripts / scenes / resources: the file at its path + a .remap to itself (rewritten first for Godot Mod Loader).
func _remapped(packer: PCKPacker, dest: String, src: String, rewrite_gml: bool) -> bool:
	var local := _local(dest)
	var use := src
	if rewrite_gml:
		_write(local, Gml.rewrite(FileAccess.get_file_as_string(src)))
		use = local
	_write(local + ".remap", "[remap]\n\npath=\"%s\"\n" % dest)
	return packer.add_file(dest, use) == OK and packer.add_file(dest + ".remap", local + ".remap") == OK


func _convert(packer: PCKPacker, dest: String, src: String, ext: String, mod_id: String) -> bool:
	var res: Resource = null
	var original = _original(dest)
	if ext in TEX:
		var img := Image.load_from_file(src)
		if img == null or img.is_empty():
			log_error.call("cannot read image " + src, mod_id)
			return false
		var mip := maxi(img.get_width(), img.get_height()) > 64
		if original is Texture2D:
			var oi: Image = (original as Texture2D).get_image()
			mip = oi != null and oi.has_mipmaps()
		if mip and not img.has_mipmaps():
			img.generate_mipmaps()
		var t := PortableCompressedTexture2D.new()
		t.keep_compressed_buffer = true   # outside the editor the data is dropped after upload and would save empty
		t.create_from_image(img, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
		res = t
	elif ext in SND:
		var s: AudioStream = null
		match ext:
			"ogg":
				s = AudioStreamOggVorbis.load_from_file(src)
			"wav":
				s = AudioStreamWAV.load_from_file(src)
			"mp3":
				var mp3 := AudioStreamMP3.new()
				mp3.data = FileAccess.get_file_as_bytes(src)
				s = mp3
		if s == null:
			log_error.call("cannot read sound " + src, mod_id)
			return false
		if original is AudioStream:
			for p in LOOP_PROPS:
				if p in original and p in s:
					s.set(p, original.get(p))
		res = s
	elif ext in MODEL:
		var doc
		var state
		if ext == "fbx":
			doc = FBXDocument.new()
			state = FBXState.new()
		else:
			doc = GLTFDocument.new()
			state = GLTFState.new()
		if doc.append_from_file(src, state) != OK:
			log_error.call("cannot read model " + src, mod_id)
			return false
		var root: Node = doc.generate_scene(state)
		if root == null:
			log_error.call("empty model " + src, mod_id)
			return false
		_own(root, root)
		var ps := PackedScene.new()
		var err := ps.pack(root)
		root.free()
		if err != OK:
			log_error.call("cannot pack model " + src, mod_id)
			return false
		res = ps
	elif ext in FONT:
		var f := FontFile.new()
		if f.load_dynamic_font(src) != OK:
			log_error.call("cannot read font " + src, mod_id)
			return false
		res = f
	var out_ext := "scn" if res is PackedScene else "res"
	var name := (dest + "|" + src).sha256_text().left(24) + "." + out_ext
	var built := cache_dir.path_join("overlay_build").path_join(name)
	if ResourceSaver.save(res, built) != OK:
		log_error.call("cannot save converted " + src, mod_id)
		return false
	var vpath := VROOT.path_join(name)
	var import_local := _local(dest) + ".import"
	_write(import_local, "[remap]\n\nimporter=\"hood_modloader\"\ntype=\"%s\"\npath=\"%s\"\n" % [res.get_class(), vpath])
	return packer.add_file(vpath, built) == OK and packer.add_file(dest + ".import", import_local) == OK


## The game's own resource at this path (to copy its mipmaps / looping), or null.
func _original(dest: String):
	if not FileAccess.file_exists(dest + ".import"):
		return null
	return ResourceLoader.load(dest, "", ResourceLoader.CACHE_MODE_IGNORE)


func _in_game(dest: String) -> bool:
	return FileAccess.file_exists(dest) or FileAccess.file_exists(dest + ".import") or FileAccess.file_exists(dest + ".remap")


# ------------------------------------------------------------------ internals

func _key(entries: Array, game_stamp: String) -> String:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(("%d|%s|%s" % [FORMAT, game_stamp, JSON.stringify(entries)]).to_utf8_buffer())
	for e: Dictionary in entries:
		for r in e["files"]:
			var p := String(e["root"]).path_join(String(r))
			hc.update(("%s|%d|%d" % [p, FileAccess.get_modified_time(p), _size(p)]).to_utf8_buffer())
	return hc.finish().hex_encode()


func _local(dest: String) -> String:
	return cache_dir.path_join("overlay_build").path_join(dest.trim_prefix("res://").replace("/", "__"))


static func _own(n: Node, owner: Node) -> void:
	for c in n.get_children():
		c.owner = owner
		_own(c, owner)


func _clear(dir: String) -> void:
	if not dir.begins_with(cache_dir + "/") or not DirAccess.dir_exists_absolute(dir):
		return
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))


static func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


static func _size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f else 0
