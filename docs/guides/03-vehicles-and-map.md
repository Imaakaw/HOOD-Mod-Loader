# 3. Vehicles and the map

[← Items, weapons and assets](02-items-weapons-and-assets.md) · [Index](README.md) · [Next: Phone, quests and jobs →](04-phone-quests-and-jobs.md) · [Español](../guias/03-vehiculos-y-mapa.md)

## Vehicles

HOOD's cars are scenes with a `Vehicle` root node. The game's:
`res://scenes/vehicles/basic_car.tscn`, `hatchback.tscn`, `usps_van.tscn`, `sedan.tscn`, `sedan2.tscn`, `base_van.tscn`.

### A variant of an existing car

```gdscript
var path := hood.vehicles.derive("rocket", "res://scenes/vehicles/sedan.tscn", {
	"max_speed": 70.0,
	"engine_power": 9000.0,
	"mass": "*0.8",            # a text with * multiplies the base car's value
}, mod["id"])
```

- Returns the new scene's path: use it at the dealer, for spawning and in saved games.
- **Register it on every start** (in `_mod_init`), or saved cars won't find it.
- Common root fields: `max_speed`, `engine_power`, `mass`, `max_occupants`, `all_wheel_drive`.
- Changing child nodes: fifth argument, `{"Body/Mesh": {"visible": false}}`.

### Selling it at the dealer

```gdscript
hood.vehicles.add_to_dealer({
	"id": &"rocket",
	"scene": path,
	"name": "Street Rocket",
	"price": 15000,
	"glyph": &"car",                      # icon drawn by the game
	"blurb": "A sedan with a bad attitude.",
	# "picture": texture,                 # optional: picture for the shop
}, mod["id"])

hood.vehicles.remove_from_dealer(&"hatchback")    # remove one of the game's
var rows := hood.vehicles.dealer_rows()           # the live list, editable
```

### Spawning a car

```gdscript
hood.vehicles.spawn_near_player(path)                          # in front of the player
hood.vehicles.spawn(path, Vector3(10, 0, 50), 0.0, true)       # position, yaw, owned by the player?
```

Only the **host / server** can create cars (the game ignores clients' requests).

### A brand-new car model

Build it in Godot 4.7 from a copy of one of the game's car scenes, export it in a `.pck` inside your mod and pass its
`res://` path as `"scene"`. Mod Guard asks for permission for `.pck` files (it can't check what's inside).

## The map: adding things to the city

What you add with `hood.world` is built **every time** a game is loaded, on every PC that has the mod (it doesn't go
over the network: each player builds it in their own game).

```gdscript
# a solid coloured block (floor, wall, ramp...) without the editor
hood.world.add_block(Vector3(6, 0.4, 6), Transform3D(Basis(), Vector3(12, 0.2, 58)), Color.ORANGE, mod["id"])

# a scene of yours (from a .pck, or one made with hood.assets.scene)
hood.world.add_scene("res://mods/mymod/skatepark.tscn", Transform3D(Basis(), Vector3(40, 0, 10)), mod["id"])

# any node you build yourself
hood.world.add_node(func() -> Node3D:
	var light := OmniLight3D.new()
	light.position = Vector3(12, 3, 58)
	light.light_color = Color.MAGENTA
	return light, mod["id"])

# code when the city is ready (right away if it already is)
hood.world.on_ready(func(world) -> void:
	print("city ready"))
```

- Positions are world coordinates. To know where you are: in the console, `hood.world.player_position()`.
- To rotate: `Transform3D(Basis(Vector3.UP, deg_to_rad(45)), position)`.
- `hood.world.current` is the loaded city (null outside a game). The 3D world lives in a `SubViewport`, so use
  `hood.world.current` (or `WorldRuntime.current`), not `get_tree().current_scene`.
