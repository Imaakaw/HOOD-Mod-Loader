extends RefCounted
## hood.assets: load your own files straight from a mod folder at runtime, no Godot editor needed.
##   models     .fbx (ufbx), .glb / .gltf     -> PackedScene  (cached as .scn after the first load)
##   textures   .png .jpg .webp .tga .bmp     -> Texture2D    (pixel-art friendly: no filtering)
##   animations first clip of a model file    -> Animation
## Paths may be absolute or relative to your mod folder (pass mod["_dir"] as `base`).
##
##   var gun: PackedScene = hood.assets.scene("models/gun.fbx", mod._dir)
##   var tex := hood.assets.texture("textures/gun.png", mod._dir, "res://mods/mymod/gun.png")
##     (the 3rd argument also makes load("res://mods/mymod/gun.png") return it, for game code
##      that loads textures by path)

const CACHE := "user://hood_cache/assets"

var hood
var _keep := {}      # virtual path -> Resource (ResourceCache only keeps weak refs)
var _scenes := {}    # absolute path -> PackedScene (this session)


func _init(api) -> void:
	hood = api


func resolve(path: String, base := "") -> String:
	if path.is_absolute_path() or path.begins_with("res://") or path.begins_with("user://"):
		return path
	return base.path_join(path)


func texture(path: String, base := "", virtual_path := "", mipmaps := false) -> Texture2D:
	var full := resolve(path, base)
	var img := Image.load_from_file(full)
	if img == null or img.is_empty():
		hood.log_error("assets: cannot read image " + full)
		return null
	if mipmaps:
		img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	if virtual_path != "":
		publish(tex, virtual_path)
	return tex


## Makes load(virtual_path) return `res` from now on (and keeps it alive).
func publish(res: Resource, virtual_path: String) -> void:
	_keep[virtual_path] = res
	res.take_over_path(virtual_path)


func scene(path: String, base := "") -> PackedScene:
	var full := resolve(path, base)
	if _scenes.has(full):
		return _scenes[full]
	if not FileAccess.file_exists(full):
		hood.log_error("assets: missing model " + full)
		return null
	var key := "%s|%d|%d" % [full, FileAccess.get_modified_time(full), _size(full)]
	var cache_path := CACHE.path_join(key.sha256_text().left(32) + ".scn")
	if FileAccess.file_exists(cache_path):
		var cached := ResourceLoader.load(cache_path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
		if cached != null:
			_scenes[full] = cached
			return cached
	var t0 := Time.get_ticks_msec()
	var root := _import(full)
	if root == null:
		return null
	_own(root, root)
	var packed := PackedScene.new()
	var err := packed.pack(root)
	root.free()
	if err != OK:
		hood.log_error("assets: cannot pack %s (%s)" % [full, error_string(err)])
		return null
	DirAccess.make_dir_recursive_absolute(CACHE)
	ResourceSaver.save(packed, cache_path)
	hood.log_info("assets: imported %s in %d ms" % [full.get_file(), Time.get_ticks_msec() - t0])
	_scenes[full] = packed
	return packed


## The first (non-RESET) animation inside a model file, or the one called `take`.
func animation(path: String, base := "", take := "") -> Animation:
	var packed := scene(path, base)
	if packed == null:
		return null
	var root := packed.instantiate()
	var player := root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var out: Animation = null
	if player != null:
		for anim_name in player.get_animation_list():
			var leaf := String(anim_name).get_file().to_lower()
			if leaf.begins_with("reset"):
				continue
			if take == "" or leaf == take.to_lower():
				out = player.get_animation(anim_name).duplicate(true) as Animation
				break
	root.free()
	if out == null:
		hood.log_error("assets: no animation in " + resolve(path, base))
	return out


## Adds every track of `extra` to `into` (e.g. a gun's slide animation onto the arms' fire clip).
static func merge_animation(into: Animation, extra: Animation) -> void:
	if into == null or extra == null:
		return
	for i in extra.get_track_count():
		var t := into.add_track(extra.track_get_type(i))
		into.track_set_path(t, extra.track_get_path(i))
		into.track_set_interpolation_type(t, extra.track_get_interpolation_type(i))
		for k in extra.track_get_key_count(i):
			into.track_insert_key(t, extra.track_get_key_time(i, k), extra.track_get_key_value(i, k),
				extra.track_get_key_transition(i, k))
	into.length = maxf(into.length, extra.length)


func _import(full: String) -> Node:
	var ext := full.get_extension().to_lower()
	var doc
	var state
	if ext == "fbx":
		doc = FBXDocument.new()
		state = FBXState.new()
	elif ext == "glb" or ext == "gltf":
		doc = GLTFDocument.new()
		state = GLTFState.new()
	else:
		hood.log_error("assets: unsupported model format ." + ext)
		return null
	var err: int = doc.append_from_file(full, state)
	if err != OK:
		hood.log_error("assets: cannot import %s (%s)" % [full, error_string(err)])
		return null
	var root: Node = doc.generate_scene(state)
	if root == null:
		hood.log_error("assets: empty scene in " + full)
	return root


static func _own(n: Node, owner: Node) -> void:
	for c in n.get_children():
		c.owner = owner
		_own(c, owner)


static func _size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f else 0
