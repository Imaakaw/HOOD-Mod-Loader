extends RefCounted
## hood.weapons: guns with their OWN model and animations, working exactly like HOOD's pistol, shotgun
## and rifle (first-person arms + gun, aim, recoil, muzzle flash, reload, holster, third-person model).
## Models and clips are loaded from your mod folder (.fbx / .glb), no Godot editor needed.
##
##   hood.weapons.add_gun({
##       "id": "mymod_smg",
##       "base_item": "rifle",                    # game gun to copy stats/behaviour from
##       "props": {"display_name": "SMG", "automatic": true, "attack_cooldown": 0.075,
##                 "magazine_size": 30, "damage": "*0.6", "ammo_item_id": &"pistol_ammo"},
##       "arms": "assets/FP_Arms.fbx",            # arms rig + mesh the clips animate
##       "gun_model": "assets/SMG_01.fbx",        # attached to the arms' "hand_item_r" bone
##       "gun_albedo": "assets/SMG_01_Albedo.png",
##       "icon": "assets/SMG_01_silhouette.png",
##       "clips": {"idle": "...", "walk": "...", "fire": "...", "reload": "...", "draw": "...",
##                 "aim_start": "...", "aim_idle": "...", "aim_fire": "..."},
##       "gun_clips": {"fire": "...", "aim_fire": "...", "reload": "..."},   # gun parts (bolt, mag)
##   }, mod)
##
## Optional: "attach_bone", "gun_offset" / "view_offset" / "held_offset" (Transform3D tweaks),
## "held_template" ("rifle" | "pistol" | "shotgun": which game gun's third-person setup to reuse).

const ModGunView := preload("res://hood_modloader/api/mod_gun_view.gd")
const CLIP_KEYS := ["idle", "walk", "fire", "reload", "draw", "aim_start", "aim_idle", "aim_fire"]
const HELD_TEMPLATES := {
	"rifle": "res://scenes/weapons/rifle.tscn",
	"pistol": "res://scenes/weapons/pistol.tscn",
	"shotgun": "res://scenes/weapons/shotgun.tscn",
}
const GAME_RIGS := {
	"rifle": "res://assets/FirstPersonAnims/Rifle/Base_Rifle.glb",
	"pistol": "res://assets/FirstPersonAnims/Pistol/Base_Pistol.glb",
	"shotgun": "res://assets/FirstPersonAnims/Shotgun/BaseShotgun.glb",
}
const VIEW_TUNING := ["loco_blend_speed", "oneshot_fade_in", "oneshot_fade_out", "aim_xfade", "flash_scale",
	"sway_amount", "sway_rotation", "sway_speed", "sway_return"]

var hood
var guns := {}      # id -> {def, dir, mod, albedo, gun_scene, arms, clips, ready, failed}
var _views := {}    # player instance id -> Array of views
var _hooked := false


func _init(api) -> void:
	hood = api


func add_gun(def: Dictionary, mod: Dictionary) -> ItemData:
	var mod_id: String = mod["id"]
	var dir: String = mod["_dir"]
	if not def.has("id") or not def.has("arms") or not def.has("clips"):
		hood.log_error("weapons.add_gun: needs id, arms and clips", mod_id)
		return null
	if not hood.has_feature("guns"):
		hood.log_error("weapons feature unavailable (gun patches failed)", mod_id)
		return null
	var id := StringName(def["id"])
	var vbase := "res://mods/%s/%s" % [mod_id, id]
	var albedo_v := vbase + "/gun_albedo.png"
	if def.has("gun_albedo"):
		hood.assets.texture(def["gun_albedo"], dir, albedo_v)

	var item: ItemData = hood.items.derive(StringName(def.get("base_item", "rifle")), id, def.get("props", {}), mod_id)
	if item == null:
		return null
	if def.has("icon"):
		item.icon = _icon(hood.assets.resolve(def["icon"], dir))

	var gun_scene: PackedScene = hood.assets.scene(def["gun_model"], dir) if def.has("gun_model") else null
	var held := _held_scene(def, gun_scene, albedo_v, dir)
	if held != null:
		item.hand_scene = held

	guns[id] = {"def": def, "dir": dir, "mod": mod_id, "albedo": albedo_v, "gun_scene": gun_scene,
		"vbase": vbase, "ready": false, "failed": false}
	if not _hooked:
		_hooked = true
		hood.ui.on_node("Player", _on_player)
	hood.log_info("gun %s (%s)" % [id, item.display_name], mod_id)
	return item


## Gives a gun (+ ammo) to the local player and puts it in their hands.
func give_and_equip(id: StringName, ammo := 60) -> bool:
	var player: Node = hood.player()
	if player == null:
		return false
	var item: ItemData = ItemDB.get_item(id)
	if item == null:
		return false
	hood.items.give(id, 1)
	if ammo > 0 and String(item.ammo_item_id) != "":
		hood.items.give(item.ammo_item_id, ammo)
	var inv = player.get("inventory")
	if inv == null:
		return true
	var hotbar: int = Inventory.HOTBAR_SIZE
	for i in inv.slots.size():
		if inv.slot_id(i) != id:
			continue
		var target: int = i
		if i >= hotbar:   # landed in the backpack: bring it to the hotbar
			target = -1
			for h in hotbar:
				if inv.is_slot_empty(h):
					target = h
					break
			if target < 0:
				target = inv.selected_index
			inv.swap_slots(i, target)
		inv.set_selected(target)
		break
	return true


func _views_for(player: Node) -> Array:
	var list: Array = _views.get(player.get_instance_id(), [])
	return list.filter(func(v) -> bool: return is_instance_valid(v))


func _on_player(player: Node) -> void:
	var cam := player.get_node_or_null(^"CameraPivot/Head/Camera") as Node3D
	if cam == null:
		hood.log_error("weapons: player camera not found, mod guns have no first-person view")
		return
	var like := cam.get_node_or_null(^"RifleView") as Node3D
	if like == null:
		like = cam.get_node_or_null(^"PistolView") as Node3D
	var list: Array = []
	for id: StringName in guns:
		_prepare(id)
		var g: Dictionary = guns[id]
		if not g["ready"]:
			continue
		var def: Dictionary = g["def"]
		var v := ModGunView.new()
		v.name = "ModGun_" + String(id).validate_node_name()
		v.gun_id = id
		v.clips = g["clips"]
		v.arms_scene = g["arms"]
		v.gun_scene = g["gun_scene"]
		v.gun_albedo_path = g["albedo"]
		v.attach_bone = String(def.get("attach_bone", "hand_item_r"))
		v.gun_offset = def.get("gun_offset", Transform3D.IDENTITY)
		v.muzzle_point = def.get("muzzle", Vector3.INF)
		v.model_offset = def.get("view_offset", Transform3D.IDENTITY)
		v.align_to = like
		if like != null:
			v.transform = like.transform
			for prop in VIEW_TUNING:
				if prop in like:
					v.set(prop, like.get(prop))
		cam.add_child(v)
		list.append(v)
	_views[player.get_instance_id()] = list


## Loads arms + clips the first time a player needs them (then cached on disk by hood.assets).
func _prepare(id: StringName) -> void:
	var g: Dictionary = guns[id]
	if g["ready"] or g["failed"]:
		return
	var def: Dictionary = g["def"]
	var dir: String = g["dir"]
	g["failed"] = true
	g["arms"] = hood.assets.scene(def["arms"], dir)
	if g["arms"] == null:
		return
	var gun_clips: Dictionary = def.get("gun_clips", {})
	var clips := {}
	for key in CLIP_KEYS:
		if not (def["clips"] as Dictionary).has(key):
			continue
		var anim: Animation = hood.assets.animation(def["clips"][key], dir)
		if anim == null:
			continue
		if gun_clips.has(key):
			hood.assets.merge_animation(anim, hood.assets.animation(gun_clips[key], dir))
		_keep_bone_tracks(anim)
		anim.resource_name = key
		clips[StringName(key)] = _clip_holder(anim, "%s/clip_%s.tscn" % [g["vbase"], key])
	g["clips"] = clips
	g["failed"] = clips.is_empty()
	g["ready"] = not clips.is_empty()
	if g["failed"]:
		hood.log_error("weapons: no usable clips for " + String(id), g["mod"])
	else:
		hood.log_info("weapons: %s ready (%d clips)" % [id, clips.size()], g["mod"])


## Only bone tracks are retargeted onto the view's skeletons; node tracks (camera, empties) go.
static func _keep_bone_tracks(anim: Animation) -> void:
	for i in range(anim.get_track_count() - 1, -1, -1):
		if anim.track_get_path(i).get_subname_count() < 1:
			anim.remove_track(i)


func _clip_holder(anim: Animation, vpath: String) -> PackedScene:
	var root := Node3D.new()
	root.name = "Clip"
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	root.add_child(player)
	player.owner = root
	var lib := AnimationLibrary.new()
	lib.add_animation(&"clip", anim)
	player.add_animation_library(&"", lib)
	var packed := PackedScene.new()
	packed.pack(root)
	root.free()
	hood.assets.publish(packed, vpath)
	return packed


## Third-person model: the game's own held-gun scene (rifle/pistol/shotgun) with our gun inside.
func _held_scene(def: Dictionary, gun_scene: PackedScene, albedo_v: String, dir: String) -> PackedScene:
	if gun_scene == null:
		return null
	var template := String(def.get("held_template", "rifle"))
	var tmpl := load(HELD_TEMPLATES.get(template, HELD_TEMPLATES["rifle"])) as PackedScene
	if tmpl == null:
		return null
	var held := tmpl.instantiate() as Node3D
	if "albedo_path" in held:
		held.set("albedo_path", albedo_v)
	var old := held.get_node_or_null(^"Model") as Node3D
	var gun := gun_scene.instantiate() as Node3D
	gun.scene_file_path = ""
	gun.name = "Model"
	var k := _unit_factor(def, template, dir)
	var at := old.transform if old != null else Transform3D.IDENTITY
	gun.transform = at.scaled_local(Vector3(k, k, k)) * def.get("held_offset", Transform3D.IDENTITY)
	if old != null:
		held.remove_child(old)
		old.free()
	held.add_child(gun)
	held.move_child(gun, 0)
	gun.owner = held
	hood.assets._own(gun, held)
	var packed := PackedScene.new()
	packed.pack(held)
	held.free()
	return packed


## Size ratio between the game's arms rig (glTF) and the mod's arms rig (e.g. FBX), measured on the
## forearm bone, so a gun from the mod's files ends up the right size next to the game's models.
func _unit_factor(def: Dictionary, template: String, dir: String) -> float:
	var mine: PackedScene = hood.assets.scene(def["arms"], dir) if def.has("arms") else null
	var theirs := load(GAME_RIGS.get(template, GAME_RIGS["rifle"])) as PackedScene
	if mine == null or theirs == null:
		return 1.0
	var a := _forearm(theirs)
	var b := _forearm(mine)
	return a / b if a > 0.0 and b > 0.0 else 1.0


static func _forearm(scene: PackedScene) -> float:
	var root := scene.instantiate()
	var out := 0.0
	for node in root.find_children("*", "Skeleton3D", true, false):
		var skel := node as Skeleton3D
		var lo := skel.find_bone("lowerArm_r")
		var hand := skel.find_bone("hand_r")
		if lo < 0 or hand < 0:
			continue
		var chain := Transform3D.IDENTITY
		var n: Node = skel
		while n != null and n != root:
			if n is Node3D:
				chain = (n as Node3D).transform * chain
			n = n.get_parent()
		out = (chain * skel.get_bone_global_rest(hand).origin).distance_to(chain * skel.get_bone_global_rest(lo).origin)
		break
	root.free()
	return out


static func _icon(path: String) -> Texture2D:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		return null
	img.convert(Image.FORMAT_RGBA8)
	var side := 128
	var w := side
	var h := int(round(float(img.get_height()) * side / img.get_width()))
	if h > side:
		h = side
		w = int(round(float(img.get_width()) * side / img.get_height()))
	img.resize(w, h, Image.INTERPOLATE_BILINEAR)
	var square := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	square.blit_rect(img, Rect2i(0, 0, w, h), Vector2i((side - w) / 2, (side - h) / 2))
	return ImageTexture.create_from_image(square)
