# 2. Items, weapons and assets

[← Getting started](01-getting-started.md) · [Index](README.md) · [Next: Vehicles and the map →](03-vehicles-and-map.md) · [Español](../guias/02-objetos-armas-y-assets.md)

Everything in HOOD's inventory is an `ItemData`: weapons, ammo, food, tools, clothes, furniture. Items you register
with `hood.items` show up in the inventory, in shops that use them, in crafting and in quests (`has_item`), and
survive the game reloading its item list.

## See which items exist

```gdscript
for id in hood.items.all_ids():
	var it: ItemData = hood.items.get_item(id)
	print(id, " -> ", it.display_name)
```

In the console: `hood.items.all_ids()`. On a server: the `items pistol` command filters by name.

## A variant of an existing item (easiest)

`derive(base, new_id, changes, mod_id)` copies an item and changes what you say:

```gdscript
hood.items.derive(&"pistol", &"mymod_smg", {
	"display_name": "Street SMG",
	"description": "Automatic. Eats pistol ammo for breakfast.",
	"automatic": true,
	"attack_cooldown": 0.09,
	"magazine_size": 30,
	"damage": 9.0,
	"spread_degrees": 5.0,
	"buy_price": 1800,
}, mod["id"])
```

## An item from scratch

```gdscript
hood.items.create(&"mymod_soda", {
	"display_name": "Soda",
	"description": "Quenches thirst.",
	"buy_price": 5,
	"hunger_restore": 10.0,
}, mod["id"])
```

Or build the `ItemData` yourself and register it with `hood.items.add(item, mod["id"])`.

### Useful fields

| Kind | Fields |
|---|---|
| All | `display_name`, `description`, `buy_price`, `icon` (Texture2D), `tint`, `world_scene` / `hand_scene` (PackedScene) |
| Food and drink | `hunger_restore`, `use_action` (`ItemData.UseAction.CONSUME`, `SMOKE`...) |
| Weapons | `weapon_kind` (`ItemData.WeaponKind.MELEE` / `GUN`), `damage`, `attack_range`, `attack_cooldown`, `knockback`, `ammo_item_id`, `ammo_per_shot`, `magazine_size`, `pellet_count`, `spread_degrees`, `projectile_speed`, `automatic`, `long_gun`, `reload_sound`, `blast_radius`, `fuse_seconds` |

To see every field: create the file `mods/HOOD_DUMP_SOURCES`, start the game and read `scripts/core/item_data.gd` in
`%APPDATA%\Godot\app_userdata\HOOD\hood_cache\decompiled\`.

## Giving items and dropping them

```gdscript
hood.items.give(&"mymod_smg", 1)                       # to the local player; returns how many didn't fit
hood.items.give(&"pistol_ammo", 60, other_player)      # to another player (on the host/server)
hood.items.spawn_pickup(&"mymod_soda", 3, hood.player().global_position + Vector3(0, 1, 2))
```

In multiplayer, giving items to other players only works on the **host / server** ([chapter 6](06-multiplayer-and-servers.md)).

## Recipes

```gdscript
var r := RecipeData.new()
# fill RecipeData's fields (see scripts/core/recipe_data.gd with HOOD_DUMP_SOURCES)
hood.items.add_recipe(r, mod["id"])
```

## React when someone uses an item

When someone eats, drinks or smokes an item (on the host/server):

```gdscript
hood.effects.on_use(&"mymod_soda", func(player, item_id) -> void:
	hood.effects.screen("colors", 10.0, 0.5, player))
```

`"*"` instead of the id = any item. More in [chapter 5](05-ui-and-effects.md).

## Guns with their own model and animations

`hood.weapons.add_gun` makes a gun that works exactly like the game's (first-person arms, aiming, recoil, muzzle
flash, reload, holster, third-person model), with **your** `.fbx` / `.glb` models. No Godot editor needed.

```gdscript
hood.weapons.add_gun({
	"id": "mymod_smg",
	"base_item": "rifle",              # game gun to copy stats and behaviour from
	"props": {"display_name": "SMG", "automatic": true, "attack_cooldown": 0.075,
		"magazine_size": 30, "damage": "*0.6", "ammo_item_id": &"pistol_ammo"},
	"arms": "assets/FP_Arms.fbx",      # arms (skeleton + mesh) the clips animate
	"gun_model": "assets/SMG_01.fbx",  # attached to the arms' "hand_item_r" bone
	"gun_albedo": "assets/SMG_01_Albedo.png",
	"icon": "assets/SMG_01_silhouette.png",
	"clips": {"idle": "assets/idle.fbx", "walk": "assets/walk.fbx", "fire": "assets/fire.fbx",
		"reload": "assets/reload.fbx", "draw": "assets/draw.fbx",
		"aim_start": "assets/aim_start.fbx", "aim_idle": "assets/aim_idle.fbx", "aim_fire": "assets/aim_fire.fbx"},
	"gun_clips": {"fire": "assets/smg_fire.fbx", "reload": "assets/smg_reload.fbx"},  # gun parts (bolt, mag)
}, mod)

# to try it:
hood.weapons.give_and_equip(&"mymod_smg", 90)
```

- `"damage": "*0.6"`: a text with `*` multiplies the base gun's value.
- Optional: `"attach_bone"`, `"gun_offset"` / `"view_offset"` / `"held_offset"` (`Transform3D` tweaks),
  `"held_template"` (`"rifle"`, `"pistol"` or `"shotgun"`: which game gun's third-person setup to reuse).
- Size is matched automatically by comparing your arms with the game's.

## Loading your own files: `hood.assets`

| Kind | Files | Returns |
|---|---|---|
| Models | `.fbx`, `.glb`, `.gltf` | `PackedScene` (cached after the first load) |
| Textures | `.png`, `.jpg`, `.webp`, `.tga`, `.bmp` | `Texture2D` (no filtering, pixel-art friendly) |
| Animations | the first clip of a model | `Animation` |

```gdscript
var dir: String = mod["_dir"]
var gun: PackedScene = hood.assets.scene("models/gun.fbx", dir)
var tex := hood.assets.texture("textures/gun.png", dir)
var anim := hood.assets.animation("anims/fire.fbx", dir)        # or hood.assets.animation(path, dir, "ClipName")

# let game code find your texture with load("res://mods/mymod/gun.png"):
hood.assets.texture("textures/gun.png", dir, "res://mods/mymod/gun.png")
```

- `hood.assets.publish(resource, "res://virtual/path.png")`: any resource of yours loads from that path.
- `hood.assets.merge_animation(clip, extra)`: adds one animation's tracks to another.
- To **replace** a game resource (a texture, a sound, a model) use `hood.replace_resource`
  ([chapter 7](07-patches-and-game-code.md)).
