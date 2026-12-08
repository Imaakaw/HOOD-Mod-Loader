# Guía para desarrolladores de mods: los mods de ejemplo

[English](en.md) · **Español** · [Русский](ru.md) · [简体中文](zh_CN.md) · [繁體中文](zh_TW.md) · [Português (Brasil)](pt_BR.md) · [日本語](ja.md) · [한국어](ko.md) · [Deutsch](de.md) · [Français](fr.md) · [Italiano](it.md) · [Türkçe](tr.md)

El loader trae dos mods de ejemplo, **desactivados**. Abre **MODS** en el menú principal, pulsa **ACTIVAR** en uno y reinicia HOOD.

## Instalar los mods de ejemplo

Vienen instalados con el loader, en `HOOD\mods\hello_hood` y `HOOD\mods\ejemplo_hood`, pero **desactivados**.

1. Abre HOOD y entra en **MODS** en el menú principal (o pulsa **F10**).
2. Pulsa **ACTIVAR** en Hello HOOD o en Ejemplo HOOD.
3. Reinicia HOOD.

Si los borraste, vuelve a copiar las carpetas `mods\hello_hood` y `mods\ejemplo_hood` del zip del loader a `HOOD\mods\`.

## Hello HOOD

El mod más pequeño posible. Escribe en el registro los autoloads del juego y cada cambio de escena (`%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log`). Lee `mods/hello_hood/main.gd`: son unas 20 líneas.

## Ejemplo HOOD

Un solo archivo legible (`mods/ejemplo_hood/main.gd`) que usa todas las partes de la API:

| Qué añade | Cómo |
|---|---|
| Subfusil callejero (variante automática de la pistola) | `hood.items.derive` |
| Sedan Cohete en el concesionario | `hood.vehicles.derive`, `hood.vehicles.add_to_dealer` |
| App EJEMPLO en el móvil | `hood.phone.add_app` |
| Misión "Con mods" con objetivos propios | `hood.quests.add_condition`, `hood.quests.add` |
| Plataforma naranja en el mapa | `hood.world.add_block` |
| Ventana nativa, etiqueta en el HUD, mensajes | `hood.ui.window`, `hood.ui.add_hud`, `hood.ui.toast` |
| Botón AJUSTES en la ventana MODS | `_mod_settings(box, hood)` |

**Pruébalo:** activa Ejemplo HOOD, empieza una partida, abre el móvil y usa la app EJEMPLO. La misión "Con mods" te guía en el resto.

## Crea tu propio mod

Copia uno de los ejemplos, cambia el nombre de la carpeta y el `id` en `mod.json`. El loader llama a `_mod_init(hood, mod)` al arrancar el juego.

```
mods/
  my_mod/
    mod.json
    main.gd
    lang/
      es.json
```

```json
{ "id": "my_mod", "name": "My Mod", "version": "1.0.0", "author": "you", "entry": "main.gd", "permissions": [] }
```

```gdscript
extends Node

func _mod_init(hood, mod: Dictionary) -> void:
    hood.ui.toast(hood.t("Hello from my mod!"))
```

## Traduce tu mod

Escribe tus textos en inglés y muéstralos con `hood.t("...")`. Añade un archivo por idioma en `lang/`, con el texto en inglés como clave:

```json
{ "Hello from my mod!": "¡Hola desde mi mod!" }
```

Idiomas de HOOD: `ru es zh_CN zh_TW pt_BR ja ko de fr it tr`. Los textos de la ventana MODS (nombre, descripción) se traducen igual. Lo que falte sale en inglés.

## Mod Guard

Cada mod se revisa antes de ejecutarse. Si el tuyo necesita algo poco habitual (internet, ejecutar programas, archivos fuera de los datos del juego…), ponlo en `"permissions"` de `mod.json`. El jugador tendrá que permitirlo en la ventana MODS. Para guardar datos usa `user://hood_mods/<tu_mod>/`: eso nunca da aviso.

## Más

Guías completas paso a paso: [docs/guias](../../docs/guias/README.md). Referencia de la API: [MODDING.md](../../MODDING.md) (español) y [README.md](../../README.md) (inglés y español).
