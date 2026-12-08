# 3. Vehículos y mapa

[← Objetos, armas y assets](02-objetos-armas-y-assets.md) · [Índice](README.md) · [Siguiente: Teléfono, misiones y trabajos →](04-telefono-misiones-y-trabajos.md)

## Vehículos

Los coches de HOOD son escenas con un nodo raíz `Vehicle`. Las del juego:
`res://scenes/vehicles/basic_car.tscn`, `hatchback.tscn`, `usps_van.tscn`, `sedan.tscn`, `sedan2.tscn`, `base_van.tscn`.

### Una variante de un coche existente

```gdscript
var ruta := hood.vehicles.derive("cohete", "res://scenes/vehicles/sedan.tscn", {
	"max_speed": 70.0,
	"engine_power": 9000.0,
	"mass": "*0.8",            # un texto con * multiplica el valor del coche base
}, mod["id"])
```

- Devuelve la ruta de la nueva escena: úsala en el concesionario, para spawnear y en las partidas guardadas.
- **Regístrala en cada arranque** (dentro de `_mod_init`), si no los coches guardados no la encuentran.
- Campos habituales del nodo raíz: `max_speed`, `engine_power`, `mass`, `max_occupants`, `all_wheel_drive`.
- Cambiar nodos hijos: quinto argumento, `{"Body/Mesh": {"visible": false}}`.

### Venderlo en el concesionario

```gdscript
hood.vehicles.add_to_dealer({
	"id": &"cohete",
	"scene": ruta,
	"name": "Sedan Cohete",
	"price": 15000,
	"glyph": &"car",                      # icono dibujado por el juego
	"blurb": "Un sedán con mala actitud.",
	# "picture": textura,                 # opcional: imagen para la tienda
}, mod["id"])

hood.vehicles.remove_from_dealer(&"hatchback")    # quitar uno del juego
var filas := hood.vehicles.dealer_rows()          # la lista en vivo, editable
```

### Spawnear un coche

```gdscript
hood.vehicles.spawn_near_player(ruta)                          # delante del jugador
hood.vehicles.spawn(ruta, Vector3(10, 0, 50), 0.0, true)       # posición, giro, ¿del jugador?
```

Solo el **host / servidor** puede crear coches (el juego ignora las peticiones de los clientes).

### Un modelo de coche totalmente nuevo

Hazlo en Godot 4.7 partiendo de una copia de una escena de coche del juego, expórtalo en un `.pck` dentro de tu mod
y pasa su ruta `res://` como `"scene"`. Ten en cuenta que Mod Guard pide permiso para los `.pck` (no puede revisar
lo que llevan dentro).

## El mapa: añadir cosas a la ciudad

Lo que añades con `hood.world` se construye **cada vez** que se carga una partida, en cada PC que tenga el mod (no
viaja por la red: cada jugador lo crea en su juego).

```gdscript
# un bloque sólido de color (suelo, pared, rampa...) sin usar el editor
hood.world.add_block(Vector3(6, 0.4, 6), Transform3D(Basis(), Vector3(12, 0.2, 58)), Color.ORANGE, mod["id"])

# una escena tuya (de un .pck, o una creada con hood.assets.scene)
hood.world.add_scene("res://mods/mimod/skatepark.tscn", Transform3D(Basis(), Vector3(40, 0, 10)), mod["id"])

# cualquier nodo que construyas tú
hood.world.add_node(func() -> Node3D:
	var luz := OmniLight3D.new()
	luz.position = Vector3(12, 3, 58)
	luz.light_color = Color.MAGENTA
	return luz, mod["id"])

# código cuando la ciudad está lista (al momento si ya lo está)
hood.world.on_ready(func(world) -> void:
	print("ciudad lista"))
```

- Las posiciones son coordenadas del mundo. Para saber dónde estás: en la consola, `hood.world.player_position()`.
- Para girar: `Transform3D(Basis(Vector3.UP, deg_to_rad(45)), posición)`.
- `hood.world.current` es la ciudad cargada (null fuera de partida). Ojo: el mundo 3D vive en un `SubViewport`, así
  que usa `hood.world.current` (o `WorldRuntime.current`) y no `get_tree().current_scene`.
