# 2. Objetos, armas y assets

[← Empezar](01-empezar.md) · [Índice](README.md) · [Siguiente: Vehículos y mapa →](03-vehiculos-y-mapa.md)

Todo lo que hay en el inventario de HOOD es un `ItemData`: armas, munición, comida, herramientas, ropa, muebles.
Los objetos que registras con `hood.items` aparecen en el inventario, las tiendas que los usen, el crafteo y las
misiones (`has_item`), y sobreviven aunque el juego recargue su lista de objetos.

## Ver qué objetos hay

```gdscript
for id in hood.items.all_ids():
	var it: ItemData = hood.items.get_item(id)
	print(id, " -> ", it.display_name)
```

En la consola: `hood.items.all_ids()`. En un servidor: el comando `items pistola` filtra por nombre.

## Variante de un objeto existente (lo más fácil)

`derive(base, id_nuevo, cambios, mod_id)` copia un objeto y cambia lo que digas:

```gdscript
hood.items.derive(&"pistol", &"mimod_smg", {
	"display_name": "Subfusil callejero",
	"description": "Automática. Se come la munición de pistola.",
	"automatic": true,
	"attack_cooldown": 0.09,
	"magazine_size": 30,
	"damage": 9.0,
	"spread_degrees": 5.0,
	"buy_price": 1800,
}, mod["id"])
```

## Objeto desde cero

```gdscript
hood.items.create(&"mimod_soda", {
	"display_name": "Refresco",
	"description": "Quita la sed.",
	"buy_price": 5,
	"hunger_restore": 10.0,
}, mod["id"])
```

O construye tú el `ItemData` y regístralo con `hood.items.add(item, mod["id"])`.

### Campos útiles

| Tipo | Campos |
|---|---|
| Todos | `display_name`, `description`, `buy_price`, `icon` (Texture2D), `tint`, `world_scene` / `hand_scene` (PackedScene) |
| Comida y bebida | `hunger_restore`, `use_action` (`ItemData.UseAction.CONSUME`, `SMOKE`...) |
| Armas | `weapon_kind` (`ItemData.WeaponKind.MELEE` / `GUN`), `damage`, `attack_range`, `attack_cooldown`, `knockback`, `ammo_item_id`, `ammo_per_shot`, `magazine_size`, `pellet_count`, `spread_degrees`, `projectile_speed`, `automatic`, `long_gun`, `reload_sound`, `blast_radius`, `fuse_seconds` |

Para ver todos los campos: crea el archivo `mods/HOOD_DUMP_SOURCES`, arranca el juego y lee
`scripts/core/item_data.gd` en `%APPDATA%\Godot\app_userdata\HOOD\hood_cache\decompiled\`.

## Dar objetos y soltarlos en el suelo

```gdscript
hood.items.give(&"mimod_smg", 1)                       # al jugador local; devuelve cuántos no cupieron
hood.items.give(&"pistol_ammo", 60, otro_jugador)      # a otro jugador (en el servidor/host)
hood.items.spawn_pickup(&"mimod_soda", 3, hood.player().global_position + Vector3(0, 1, 2))
```

En multijugador, dar objetos a otros jugadores solo funciona en el **host / servidor** ([capítulo 6](06-multijugador-y-servidores.md)).

## Recetas

```gdscript
var r := RecipeData.new()
# rellena los campos de RecipeData (míralos en scripts/core/recipe_data.gd con HOOD_DUMP_SOURCES)
hood.items.add_recipe(r, mod["id"])
```

## Reaccionar cuando alguien usa un objeto

Cuando alguien come, bebe o fuma un objeto (en el host/servidor):

```gdscript
hood.effects.on_use(&"mimod_soda", func(player, item_id) -> void:
	hood.effects.screen("colors", 10.0, 0.5, player))
```

`"*"` en vez del id = cualquier objeto. Más en el [capítulo 5](05-interfaz-y-efectos.md).

## Armas con su propio modelo y animaciones

`hood.weapons.add_gun` crea un arma que funciona igual que las del juego (brazos en primera persona, apuntar,
retroceso, fogonazo, recarga, enfundar, modelo en tercera persona), con **tus** modelos `.fbx` / `.glb`. No
necesitas el editor de Godot.

```gdscript
hood.weapons.add_gun({
	"id": "mimod_smg",
	"base_item": "rifle",              # arma del juego de la que copia stats y comportamiento
	"props": {"display_name": "SMG", "automatic": true, "attack_cooldown": 0.075,
		"magazine_size": 30, "damage": "*0.6", "ammo_item_id": &"pistol_ammo"},
	"arms": "assets/FP_Arms.fbx",      # brazos (esqueleto + malla) que animan los clips
	"gun_model": "assets/SMG_01.fbx",  # se engancha al hueso "hand_item_r" de los brazos
	"gun_albedo": "assets/SMG_01_Albedo.png",
	"icon": "assets/SMG_01_silhouette.png",
	"clips": {"idle": "assets/idle.fbx", "walk": "assets/walk.fbx", "fire": "assets/fire.fbx",
		"reload": "assets/reload.fbx", "draw": "assets/draw.fbx",
		"aim_start": "assets/aim_start.fbx", "aim_idle": "assets/aim_idle.fbx", "aim_fire": "assets/aim_fire.fbx"},
	"gun_clips": {"fire": "assets/smg_fire.fbx", "reload": "assets/smg_reload.fbx"},  # piezas del arma (cerrojo, cargador)
}, mod)

# para probar:
hood.weapons.give_and_equip(&"mimod_smg", 90)
```

- `"damage": "*0.6"`: un texto con `*` multiplica el valor del arma base.
- Opcionales: `"attach_bone"`, `"gun_offset"` / `"view_offset"` / `"held_offset"` (ajustes con `Transform3D`),
  `"held_template"` (`"rifle"`, `"pistol"` o `"shotgun"`: qué arma del juego usar como base en tercera persona).
- El tamaño se ajusta solo comparando tus brazos con los del juego.

## Cargar tus propios archivos: `hood.assets`

| Tipo | Archivos | Devuelve |
|---|---|---|
| Modelos | `.fbx`, `.glb`, `.gltf` | `PackedScene` (se guarda en caché tras la primera carga) |
| Texturas | `.png`, `.jpg`, `.webp`, `.tga`, `.bmp` | `Texture2D` (sin filtrado, estilo pixel art) |
| Animaciones | el primer clip de un modelo | `Animation` |

```gdscript
var dir: String = mod["_dir"]
var arma: PackedScene = hood.assets.scene("models/arma.fbx", dir)
var tex := hood.assets.texture("textures/arma.png", dir)
var anim := hood.assets.animation("anims/disparo.fbx", dir)        # o hood.assets.animation(ruta, dir, "NombreDelClip")

# que el código del juego encuentre tu textura con load("res://mods/mimod/arma.png"):
hood.assets.texture("textures/arma.png", dir, "res://mods/mimod/arma.png")
```

- `hood.assets.publish(recurso, "res://ruta/virtual.png")`: cualquier recurso tuyo pasa a cargarse con esa ruta.
- `hood.assets.merge_animation(clip, extra)`: añade las pistas de una animación a otra.
- Para **reemplazar** un recurso del juego (una textura, un sonido, un modelo) usa `hood.replace_resource`
  ([capítulo 7](07-parches-y-codigo-del-juego.md)).
