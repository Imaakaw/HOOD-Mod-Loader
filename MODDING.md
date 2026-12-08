# HOOD Mod Loader: guía para crear mods

> **Guías completas, paso a paso:** [docs/guias](docs/guias/README.md) (español) · [docs/guides](docs/guides/README.md) (English).

Versión 0.2.2, para HOOD 0.14.x (Godot 4.7.2).

## Instalación

1. Copia `override.cfg`, `hood_modloader/` y `mods/` al lado de `HOOD.exe` (Steam > HOOD > Administrar > Ver archivos locales).
2. Arranca HOOD. En el menú principal aparece **MODS**, y **F10** abre la misma ventana dentro de la partida.
3. En la ventana MODS, cada mod tiene un botón **ENABLE / DISABLE**. La elección se guarda en `%APPDATA%\Godot\app_userdata\HOOD\hood_mods\mod_states.json`, se aplica al reiniciar y tiene prioridad sobre `"enabled"` en `mod.json`. Los mods de ejemplo vienen desactivados.
4. Para quitarlo, borra `override.cfg` y `hood_modloader/`. Para arrancar sin mods, usa el parámetro `--no-mods` o crea un archivo `mods/DISABLE_MODS`.
5. Al arrancar, después del "made by" del juego sale la pantalla del loader (HOOD MOD LOADER BY JuCyCaaT). Se salta con ESPACIO. Para quitarla: parámetro `--no-splash` o archivo `mods/NO_SPLASH`. Tiempos y canción en `hood_modloader/splash/splash.json`.

Log del loader: `%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log`. Los errores de GDScript aparecen en `godot.log`, en la misma carpeta.

## Mods clásicos (con su propio override.cfg)

Los mods hechos para ir al lado de `HOOD.exe` con su propio `override.cfg` (WAF Core, por ejemplo) funcionan sin tocar nada: mete su carpeta, tal cual, en `HOOD\mods\`. El loader encuentra su `override.cfg`, lo revisa con Mod Guard, coloca sus archivos al lado de `HOOD.exe` (o en `user://` si carga desde ahí) mientras está activado y arranca sus autoloads como `/root/<Nombre>`. Al desactivarlo o borrarlo, retira esos archivos. Si haces un mod nuevo, mejor usa el formato con `mod.json`: tienes la API `hood`, traducciones y parches.

## Estructura de un mod

```
mods/
  mi_mod/
    mod.json
    main.gd
    (lo que quieras: .gd, .png, .tscn, patches.json...)
```

`mod.json`:
```json
{
  "id": "mi_mod",
  "name": "Mi Mod",
  "version": "1.0.0",
  "author": "Tu nombre",
  "description": "Qué hace.",
  "entry": "main.gd",
  "priority": 0,
  "dependencies": [],
  "requires_features": ["phone"],
  "permissions": [],
  "patches": []
}
```

`main.gd`:
```gdscript
extends Node

func _mod_init(hood, mod: Dictionary) -> void:
    hood.log_info("hola", mod.id)

# opcional: botón SETTINGS en la ventana MODS
func _mod_settings(box: VBoxContainer, hood) -> void:
    box.add_child(hood.ui.text("Opciones de mi mod"))
```

Un mod también puede ser un `.pck` o `.zip` dentro de `mods/`. Sus archivos se montan **encima** de los del juego, así que sirve para reemplazar texturas, sonidos, escenas o scripts. Si quieres que además ejecute código, incluye `res://mods/<nombre>/mod.json`.

Desde un mod puedes usar **cualquier** clase o autoload del juego directamente: `GameState`, `ItemDB`, `QuestLog`, `UIManager`, `WorldRuntime`, `Vehicle`, `Player`…

## Qué ofrece `hood`

### Armas y objetos: `hood.items`
```gdscript
hood.items.derive(&"pistol", &"mi_smg", {"display_name": "SMG", "automatic": true,
    "attack_cooldown": 0.08, "magazine_size": 30, "damage": 10.0}, mod.id)
hood.items.create(&"mi_soda", {"display_name": "Soda", "category": ItemData.Category.FOOD,
    "use_action": ItemData.UseAction.CONSUME, "hunger_restore": 10.0}, mod.id)
hood.items.give(&"mi_smg", 1)
```
Campos de arma: `weapon_kind`, `damage`, `attack_range`, `attack_cooldown`, `knockback`, `ammo_item_id`, `magazine_size`, `pellet_count`, `spread_degrees`, `projectile_speed`, `automatic`, `long_gun`, `blast_radius`, `fuse_seconds`. Para cambiar el aspecto: `icon`, `world_scene`, `hand_scene`, `tint`.
Armas del juego que sirven de base: `pistol`, `rifle`, `shotgun`, `knife`, `police_baton`, `grenade`.

### Vehículos: `hood.vehicles`
```gdscript
var path = hood.vehicles.derive("cohete", "res://scenes/vehicles/sedan.tscn",
    {"max_speed": "*1.6", "engine_power": "*2"}, mod.id)      # "*x" multiplica el valor original
hood.vehicles.add_to_dealer({"id": &"cohete", "scene": path, "name": "Cohete", "price": 12000}, mod.id)
hood.vehicles.spawn_near_player(path)
```
Escenas base: `basic_car`, `hatchback`, `usps_van`, `sedan`, `sedan2`, `base_van` (en `res://scenes/vehicles/`). Un modelo propio se hace en Godot 4.7, partiendo de una copia de un coche del juego, y se distribuye dentro de un `.pck`.

### Teléfono: `hood.phone`
```gdscript
hood.phone.add_app({"id": "radio", "label": "Radio", "glyph": &"music",
    "build": func(page, ui):
        page.add_child(ui.title("RADIO"))
        page.add_child(ui.button("PLAY", func(): print("play")))}, mod.id)
hood.phone.override_app(&"taxi", func(phone): print("mi taxi"))       # reemplazar una app del juego
hood.phone.on_built(func(phone, root): phone._bank.add_child(Label.new())) # editar páginas del juego
hood.phone.remove_app(&"map")
```
Apps del juego: `jobs`, `bank`, `quests`, `map`, `messages`, `taxi`. `ui` (la herramienta de interfaz del teléfono) ofrece `title`, `label`, `big`, `button`, `padded`, `list` y `back_hint`, con el mismo estilo que el teléfono.

### Misiones: `hood.quests`
```gdscript
hood.quests.add_condition("mi_cond", func(cond, tree): return GameState.money > 1000)
hood.quests.add({"id": "mi_quest", "title": "Rico", "respect": 10, "objectives": [
    {"id": "mi_q1", "text": "Ten $1000 en el bolsillo", "when": {"kind": "mi_cond"}},
    {"id": "mi_q2", "text": "Consigue una pistola", "show_if": ["mi_q1"],
     "when": {"kind": "has_item", "item": "pistol"}},
]}, mod.id)
hood.quests.set_flag("mi_desbloqueo")   # para activar objetivos con "show_if": ["mi_desbloqueo"]
```
Un objetivo aparece cuando se cumplen sus `show_if` y se completa solo cuando se cumple su `when`. El progreso se guarda con la partida.
**No uses** `QuestLog.start_quest()`: es una herramienta de desarrollo y da por terminada toda la historia anterior.

### Mapa: `hood.world`
```gdscript
hood.world.add_block(Vector3(6, 0.4, 6), Transform3D(Basis(), Vector3(14, 0.2, 50)), Color.ORANGE, mod.id)
hood.world.add_scene("res://mods/mi_mod/skatepark.tscn", Transform3D(Basis(), Vector3(40, 0, 10)), mod.id)
hood.world.on_ready(func(world): print("ciudad lista"))
hood.world.player_position()   # para encontrar coordenadas
```

### Interfaz del juego: `hood.ui`
```gdscript
hood.ui.on_node("MainMenu", func(menu): ...)                  # cualquier nodo: class_name o ruta de script
hood.ui.on_node("res://scripts/ui/hud.gd", func(hud): ...)    # el HUD
hood.ui.on_window(&"menu_settings", func(w): ...)             # cualquier ventana del juego
hood.ui.add_menu_button("MI MOD", func(): hood.ui.open(&"mi_win"), mod.id)  # fila nativa en el menú
hood.ui.window(&"mi_win", "Mi Mod", func(box, w): box.add_child(hood.ui.text("hola")))
hood.ui.add_hud(func(): return mi_control)
hood.ui.toast("Hecho", 1)
```
Para saber qué nodos tiene una interfaz, crea el archivo `mods/HOOD_DUMP_UI` y arranca el juego. El log mostrará el árbol del menú principal (`ui-dump`) y, a los 12 segundos, los nodos de menús que existen (`ui-find`).

`hood.ui.window` crea ventanas `JuicyWindow` de verdad, con el tema, las animaciones, los sonidos y el cierre con Esc del juego. Para textos y botones usa `hood.ui.title`, `text`, `button` y `rule`, que usan las fuentes y colores del juego.

### Trabajos: `hood.jobs`
`hood.jobs.template(id)` devuelve una copia editable de un trabajo del juego, y `hood.jobs.add_template("mi_job", t, mod.id)` lo registra.

### Efectos (drogas, alcohol, golpes): `hood.effects`

```gdscript
hood.effects.on_use(&"mi_droga", func(player, item_id):     # en el servidor: alguien la comió, bebió o fumó ("*" = cualquiera)
	hood.effects.screen("colors", 45.0, 0.9, player)         # solo lo ve ese jugador
	hood.effects.screen("wobble", 45.0, 0.6, player)
	hood.effects.hallucinate("clones", 30.0, player)          # ve a la gente de alrededor repetida
	hood.effects.collapse(player, 10.0))                      # cae al suelo convulsionando: lo ven TODOS
hood.effects.clear()                                          # quita los efectos de pantalla en este PC
```

Pantalla: `wobble` (imagen ondulada), `colors` (colores que cambian), `double` (visión doble), `tunnel` (bordes oscuros),
`blur` (desenfoque). Fuerza 0..1 (hasta 1.5), entran en 1,5 s y salen en 3 s, se pueden sumar. Lo de la pantalla y las
alucinaciones solo pasa en el PC del afectado; el cuerpo en el suelo es real para todos. Sin `player` se aplica a ti.
Ejemplo completo: `mods/drug_effects` (Blunt, Lean y Strange Pill, F8 da uno de cada).

## Convivencia con el cargador oficial del juego (HOOD 0.14.36+)

HOOD trae ahora su propio cargador de mods (formato oficial y Steam Workshop). Con HOOD Mod Loader instalado los dos
funcionan a la vez:

- Un `mod.json` **con** `"mod_api"` es un mod oficial: lo activa la ventana MODS del juego y puedes publicarlo en la
  Workshop desde ahí (el equipo de HOOD lo revisa).
- **Sin** `"mod_api"` es un mod de este loader (con la API `hood`, parches, multijugador...): lo carga este loader y
  la ventana del juego lo muestra como "Runs with HOOD Mod Loader (F10)".
- La ventana MODS del juego tiene arriba el botón **HOOD MOD LOADER ›** que abre la nuestra (también F10).

## Consola de desarrollo y recarga en caliente

**Consola:** la tecla debajo de Esc (`º`, `` ` `` o `²` según el teclado). Muestra en vivo el log del loader y del juego
(errores en rojo con el archivo y la línea de tu mod) y ejecuta lo que escribas:

```
help                          lista de comandos
mods                          todos los mods y su estado
reload mi_mod                 reinicia ese mod ahora (sin nombre: todos)
dev on / dev off              recarga en caliente sí / no (se recuerda)
clear                         limpia la consola
hood.items.give("pistol", 1)  cualquier expresión: hood, player, loader, world, tree
player.global_position
hood.effects.screen("colors", 10)
```

Flechas arriba/abajo: historial. Mientras está abierta el personaje no se mueve.

**Recarga en caliente** (`dev on`, un archivo `mods/HOOD_DEV` o la opción de arranque `--hood-dev`): guarda cualquier
archivo de tu mod y en menos de un segundo el mod se reinicia, **sin cerrar el juego**. Si tu código tiene un error,
sale en rojo con la línea; cuando lo arreglas y guardas, vuelve solo. Mod Guard revisa el código nuevo antes de
ejecutarlo.

Lo que registraste con `hood` (objetos, botones del menú, partes del HUD, ventanas, mensajes de red, `on_use`, contenido
del mapa…) se olvida y se registra otra vez, sin duplicados. Lo que creaste por tu cuenta fuera de tu mod:

```gdscript
hood.track(mi_nodo, mod.id)       # se borra solo al recargar
func _mod_unload() -> void:       # o límpialo tú: se llama justo antes de recargar
	mi_timer.queue_free()
```

Lo mismo pasa cuando el jugador activa o desactiva tu mod en MODS: se aplica al momento, sin reiniciar (salvo mods
con parches propios, paquetes `.pck`, archivos de reemplazo, mods clásicos o en una partida online). Por eso conviene
que tu mod sepa arrancar con la partida ya empezada y limpiar en `_mod_unload()`.

Para lo que dependa del mundo usa `hood.world.on_ready(func(world): ...)`: si el mundo ya está cargado se ejecuta al
momento, así también funciona al recargar en mitad de una partida. Los cambios en `mod.json` y los mods clásicos o de
Godot Mod Loader necesitan reiniciar el juego.

## Parchear cualquier script del juego

En `mod.json`, campo `"patches"` (una lista, o el nombre de un `.json`):
```json
"patches": [
  {"script": "res://scripts/player/player.gd", "func": "_ready", "prepend": "print('player listo')"},
  {"script": "res://scripts/ui/hud.gd", "find": "texto exacto", "replace": "texto nuevo"},
  {"script": "res://scripts/npc/npc.gd", "regex": "const SPEED := [0-9.]+", "replace": "const SPEED := 9.0"},
  {"script": "res://scripts/core/item_data.gd", "append": "func mi_funcion():\n\treturn 1"}
]
```
Opciones: `"all": true` reemplaza todas las coincidencias, y `"optional": true` hace que no se registre como error si el texto no aparece. Para código largo, usa `"prepend_file"` o `"append_file"` y pon el código en un archivo.

Para ver el código que vas a parchear, crea el archivo `mods/HOOD_DUMP_SOURCES` y arranca el juego. El loader escribe los 483 scripts legibles en `%APPDATA%\Godot\app_userdata\HOOD\hood_cache\decompiled\`. Se generan a partir de **tu** copia del juego: no los compartas.

Si un parche rompe un script, el loader lo detecta, lo dice en el log y desactiva los parches de ese script en el siguiente arranque. Si el juego no llega a cargar, el siguiente arranque entra en **modo seguro** (sin parches ni mods).

## Seguridad: Mod Guard

Al arrancar, el loader revisa cada mod **antes** de cargar nada suyo (scripts, parches de `mod.json`, `.zip`, `.gdc`).

- **BLOQUEADO:** el mod trae programas o código nativo (`.exe`, `.dll`, `.bat`, `.ps1`, `.gdextension`…, o un `.exe` renombrado). No se carga nunca.
- **PARADO:** el mod usa algo que un mod normal no necesita. Entonces no se ejecuta hasta que el jugador lo permita en la ventana MODS. Cuenta como tal:
  - `processes`: `OS.execute`, `OS.create_process`, `OS.shell_open`…
  - `network`: `HTTPRequest`, `StreamPeerTCP`, `WebSocketPeer`…
  - `files`: rutas absolutas, `%APPDATA%`, `..\`, variables de entorno, la carpeta del juego.
  - `hidden_code`: `Expression`, `GDScript.new`, `str_to_var`, nombres partidos como `"exe" + "cute"`.
  - `tamper`: tocar `override.cfg` o los archivos del loader.
  - `packs`: `.pck`, `load_resource_pack`.
- El permiso va atado al contenido (SHA-256): si cambias el mod, el jugador tiene que permitirlo otra vez.

Si tu mod de verdad necesita algo de eso, decláralo en `"permissions"` de `mod.json` (por ejemplo `["network"]`). El jugador lo tendrá que permitir igual, pero verá que lo avisaste. Guarda tus datos en `user://hood_mods/<tu_mod>/`: eso no hace saltar nada.

## Multijugador

El co-op de HOOD lo aloja un jugador y los mods se ejecutan en cada PC. Cuando alguien entra, el loader compara sus mods con los del host y avisa de lo que falta, sobra o es distinto. El host puede cambiar en MODS a "bloquear" para echar a quien no coincida. Lo que solo puede hacer el host (spawnear vehículos, completar objetivos) se ignora en los clientes.

Si tu mod solo cambia la pantalla del propio jugador, pon `"multiplayer": "local"` en `mod.json` y no contará en la comparación.

### `hood.net`

```gdscript
hood.net.is_online()  hood.net.is_host()  hood.net.my_id()  hood.net.peers()
hood.net.on(mod.id, "canal", func(from_id, data): ...)       # recibir
hood.net.send_to_host(mod.id, "canal", data)                 # cliente -> host
hood.net.broadcast(mod.id, "canal", data)                    # host -> todos (con el loader)
hood.net.send_to(peer_id, mod.id, "canal", data)
hood.net.share(mod.id, "clave", valor)                       # valor del host para todos, también los que entran después
hood.net.shared(mod.id, "clave", por_defecto)
hood.net.on_shared(mod.id, func(clave, valor): ...)
hood.net.host_has_mod("otro_mod")
```

Solo datos simples (números, textos, arrays, diccionarios, vectores…), como mucho 64 KB por mensaje. No hace saltar Mod Guard porque solo habla con el loader de los otros jugadores.

## Reglas

- No compartas archivos del juego ni el código descompilado: comparte solo tu `mod.json`, tus scripts y tus assets.
- Este loader no toca `HOOD.exe` ni `HOOD.pck`. Todo se hace al arrancar y en memoria.
