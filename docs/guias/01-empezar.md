# 1. Empezar

[← Índice](README.md) · [Siguiente: Objetos, armas y assets →](02-objetos-armas-y-assets.md)

## Tu primer mod en 2 minutos

1. Crea la carpeta `HOOD\mods\mi_mod\`.
2. Dentro, crea `mod.json`:

```json
{
  "id": "mi_mod",
  "name": "Mi Mod",
  "version": "1.0.0",
  "author": "Tu nombre",
  "description": "Mi primer mod.",
  "entry": "main.gd"
}
```

3. Y `main.gd`:

```gdscript
extends Node

var hood

func _mod_init(api, mod: Dictionary) -> void:
	hood = api
	hood.log_info("¡Mi mod arrancó!", mod["id"])
	hood.world.on_ready(func(_world) -> void:
		hood.ui.toast("Hola desde mi mod", 1))
```

4. Abre HOOD. Al entrar a una partida verás el aviso. En **MODS → HOOD MOD LOADER ›** (o **F10**) aparece tu mod.

> Usa **tabuladores** para sangrar en `.gd` (como el resto del juego). Mezclar espacios y tabuladores da error.

## `mod.json` completo

| Campo | Obligatorio | Qué hace |
|---|---|---|
| `id` | sí | Identificador único: minúsculas, números y `_`. No lo cambies después de publicar. |
| `name` | sí | Nombre que ve el jugador. |
| `version` | sí | `1.0.0`. Súbela en cada versión: los servidores y el aviso de novedades la comparan. |
| `author`, `description` | no | Se muestran en la ventana MODS. |
| `entry` | no | Script principal (`main.gd`). Sin él, el mod solo aporta archivos. |
| `enabled` | no | `false` = viene apagado hasta que el jugador lo active. |
| `priority` | no | Orden de carga: **menor = antes** (por defecto 0). Las `dependencies` siempre cargan antes. |
| `dependencies` | no | `["otro_mod"]`: no arranca si esos mods no están cargados. |
| `requires_features` | no | Partes del loader que necesitas (`"phone"`, `"quests"`, `"item_used"`…). Si falta alguna, el mod no arranca y dice por qué. |
| `permissions` | no | Lo que Mod Guard va a encontrar y tú declaras: ver [capítulo 8](08-traducciones-seguridad-y-publicar.md). |
| `patches` | no | Cambios a scripts del juego: ver [capítulo 7](07-parches-y-codigo-del-juego.md). |
| `multiplayer` | no | `"local"` = solo cambia tu pantalla, no cuenta al comparar mods con el host. |

> **No pongas `"mod_api"`**: ese campo marca los mods del **formato oficial del juego** (sin la API `hood`). Si
> lo pones, este loader deja el mod al cargador del juego. Ver [capítulo 8](08-traducciones-seguridad-y-publicar.md).

## El ciclo de vida de tu mod

```gdscript
extends Node

func _mod_init(hood, mod: Dictionary) -> void:
	# al arrancar el juego (o al activar/recargar el mod): registra aquí todo
	pass

func _mod_settings(box: VBoxContainer, hood) -> void:
	# opcional: botón SETTINGS en la ventana MODS; añade tus controles a `box`
	box.add_child(hood.ui.text("Opciones de mi mod"))

func _mod_unload() -> void:
	# opcional: justo antes de apagar o recargar el mod; libera lo que creaste por tu cuenta
	pass
```

- `mod` trae los datos de tu `mod.json` y además `mod["_dir"]`: la carpeta de tu mod (para cargar tus archivos).
- Tu script es un `Node`: puedes usar `_process`, `_input`, `get_tree()`, timers, etc.

### Que funcione al activarlo en mitad de una partida

Los mods se activan, desactivan y recargan **sin reiniciar**. Para que el tuyo lo aguante:

- Para todo lo que dependa de la ciudad usa `hood.world.on_ready(func(world): ...)`: si la ciudad ya está cargada
  se ejecuta al momento. (La señal `hood.world_ready` solo salta la próxima vez que se cargue una partida.)
- Lo que registres con `hood` (objetos, botones, apps, HUD, mensajes de red...) se borra y se vuelve a registrar
  solo.
- Lo que crees por tu cuenta fuera de tu nodo, márcalo con `hood.track(nodo, mod["id"])` o bórralo en
  `_mod_unload()`.

## El objeto `hood`

| Función | Qué hace |
|---|---|
| `hood.log_info(texto, mod_id)` / `hood.log_error(...)` | Escribe en el log (y en la consola) |
| `hood.t("Texto")` | Texto en el idioma del jugador ([capítulo 8](08-traducciones-seguridad-y-publicar.md)) |
| `hood.player()` | El jugador local (null en los menús) |
| `hood.autoload("GameState")` | Un autoload del juego por nombre |
| `hood.has_feature("phone")` | Si una parte del loader está activa |
| `hood.track(nodo, mod_id)` | Ese nodo se borra cuando tu mod se apaga o recarga |
| `hood.replace_resource(ruta, recurso)` | Reemplaza una textura, sonido o escena del juego ([cap. 7](07-parches-y-codigo-del-juego.md)) |
| `hood.extend_script(...)`, `hood.game_source(...)` | Ver [capítulo 7](07-parches-y-codigo-del-juego.md) |
| Señales `hood.world_ready(world)`, `hood.player_ready(player)` | Cuando se carga la ciudad / aparece tu personaje |

Además puedes usar **cualquier clase o autoload del juego** directamente: `GameState`, `ItemDB`, `QuestLog`,
`UIManager`, `WorldRuntime`, `Net`, `Player`, `Vehicle`…

## Consola y recarga en caliente

- **Abrir la consola:** tecla debajo de Esc (`º`, `` ` `` o `²`). Se cierra con la misma tecla o con Esc.
- Muestra el log en vivo: tus errores en **rojo** con el archivo y la línea.
- Comandos: `help`, `mods`, `reload mi_mod`, `dev on` / `dev off`, `clear`.
- Cualquier otra cosa se ejecuta como expresión, con `hood`, `player`, `loader`, `world` y `tree` a mano:

```
hood.items.give("pistol", 1)
player.global_position
hood.effects.screen("colors", 10)
```

- **`dev on`**: guarda un archivo de tu mod y en menos de un segundo se recarga. Si tiene un error, sale en rojo;
  cuando lo arreglas y guardas, vuelve solo.

## Dónde mirar cuando algo falla

| Archivo | Qué tiene |
|---|---|
| `%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log` | Lo que hizo el loader con cada mod |
| `%APPDATA%\Godot\app_userdata\HOOD\logs\godot.log` | Todos los errores del juego y de los scripts |

### Errores típicos

| Mensaje | Qué pasa |
|---|---|
| `cannot compile .../main.gd` | Error de sintaxis o de tipos: la línea exacta está en la consola o en `godot.log` |
| `disabled in mod.json` | Tienes `"enabled": false` y el jugador no lo activó |
| `dependency 'x' not loaded` | Falta un mod de `dependencies` o no arrancó |
| `loader feature 'x' unavailable` | Un parche del loader falló con esta versión del juego (mira el log) |
| `waiting for your permission (Mod Guard)` | Tu código usa algo sensible: [capítulo 8](08-traducciones-seguridad-y-publicar.md) |
| `Invalid access to property ... on a null value` | Usaste `hood.player()` o la ciudad antes de que existan: usa `hood.world.on_ready` |

## Para ver ejemplos reales

En `HOOD\mods\` vienen apagados:

- `hello_hood`: el mod más pequeño posible.
- `ejemplo_hood`: un archivo que usa casi toda la API (arma, coche, app, misión, mapa, ventana, HUD).
- `drug_effects`: objetos con efectos de pantalla, alucinaciones y desmayos.
- `identity`: un mod de servidor con ventana propia, datos guardados y mensajes entre jugadores.
