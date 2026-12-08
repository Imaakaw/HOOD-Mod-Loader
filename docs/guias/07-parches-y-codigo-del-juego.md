# 7. Parches y código del juego

[← Multijugador y servidores](06-multijugador-y-servidores.md) · [Índice](README.md) · [Siguiente: Traducciones, seguridad y publicar →](08-traducciones-seguridad-y-publicar.md)

Cuando la API `hood` no llega, puedes cambiar **cualquier script del juego**. Es la herramienta más potente y la más
delicada: úsala solo si no hay otra forma.

## 1. Ver el código del juego

Crea un archivo vacío llamado `HOOD_DUMP_SOURCES` en `HOOD\mods\` y arranca el juego. El loader escribe todos los
scripts del juego, legibles, en:

`%APPDATA%\Godot\app_userdata\HOOD\hood_cache\decompiled\`

Se generan a partir de **tu** copia del juego: úsalos para leer, **no los compartas**. Borra el archivo cuando acabes.

Desde código: `hood.game_source("res://scripts/player/player.gd")` devuelve el texto de un script.

## 2. Parches en `mod.json`

Se aplican **al arrancar el juego, antes de que el juego compile sus scripts**. Por eso un mod con parches necesita
reiniciar el juego para activarse o desactivarse (los demás mods no).

```json
"patches": [
  {"script": "res://scripts/player/player.gd", "func": "_ready", "prepend": "print('player listo')"},
  {"script": "res://scripts/ui/hud.gd", "find": "texto exacto", "replace": "texto nuevo"},
  {"script": "res://scripts/npc/npc.gd", "regex": "const SPEED := [0-9.]+", "replace": "const SPEED := 9.0"},
  {"script": "res://scripts/core/item_data.gd", "append": "func mi_funcion():\n\treturn 1"}
]
```

| Tipo | Qué hace |
|---|---|
| `find` + `replace` | Cambia un texto exacto (la primera vez; con `"all": true`, todas) |
| `regex` + `replace` | Expresión regular sobre todo el script (todas las coincidencias) |
| `func` + `prepend` | Mete líneas al principio de una función (sin sangría: el loader la pone) |
| `append` | Añade texto al final del script (funciones nuevas, clases internas) |

- `"optional": true`: si el texto no aparece (otra versión del juego), no cuenta como error.
- `"prepend_file"` / `"append_file"`: el código en un archivo de tu mod, para trozos largos.
- `"patches": "patches.json"`: la lista en un archivo aparte.
- En `\n` y `\t` dentro del JSON: salto de línea y tabulador.

### Llamar a tu mod desde un parche

Un parche puede llamar al loader (`HoodModLoader`) o a tu propio autoload. El patrón más limpio: el parche llama a
una función estática o a una señal tuya, y toda la lógica vive en tu mod.

```json
{"script": "res://scripts/player/player.gd", "func": "_die", "prepend": "MiModGlobal.al_morir(self)"}
```

### Si dos mods cambian lo mismo

- Los cambios de un mod a un script entran **todos o ninguno**. Si otro mod ya cambió ese mismo código, ninguno de
  los cambios del segundo a ese script se aplica (nunca a medias) y los dos mods reciben un aviso en la ventana MODS
  diciendo con quién chocan. El juego sigue funcionando.
- Si dos mods juntos rompen un script, en el siguiente arranque se apagan solo los cambios de esos mods a ese script.
- Si dos mods registran el mismo id (objeto, app, misión, coche, trabajo), gana el último y los dos reciben el aviso.
  Por eso conviene usar ids con el prefijo de tu mod.

### Si un parche rompe el juego

- Si un script no compila con tus cambios, el loader lo dice en el log y **en el siguiente arranque desactiva los
  parches de ese script**.
- Si el juego no llega a cargar, el siguiente arranque entra en **modo seguro** (sin parches ni mods) y el log dice
  qué pasó.
- Cuando HOOD se actualiza, un `find` puede dejar de encontrar su texto: haz tus parches con trozos cortos y
  `"optional": true` cuando puedas.

## 3. Extender un script del juego

Estilo Godot Mod Loader: tu script hereda del original y sobrescribe funciones. Afecta a lo que se cree **después**.

```gdscript
# mods/mimod/npc_extra.gd
extends "res://scripts/npc/npc.gd"

func _ready() -> void:
	super()            # lo original
	print("un NPC nuevo")
```

```gdscript
# en _mod_init
hood.extend_script(String(mod["_dir"]).path_join("npc_extra.gd"), mod["id"])
```

## 4. Reemplazar recursos del juego

Una textura, un sonido, un modelo o una escena del juego, sin tocar `HOOD.pck`:

```gdscript
var tex := hood.assets.texture("texturas/mi_logo.png", mod["_dir"])
hood.replace_resource("res://textures/ui/logo.png", tex, mod["id"])
```

O sin código: un **mod de reemplazo** pone archivos en las mismas rutas que el juego (`res://textures/...`) dentro
de su carpeta; el loader los monta encima de los del juego.

## 5. Usar el juego directamente

Desde cualquier mod puedes usar las clases y autoloads del juego: `GameState`, `ItemDB`, `QuestLog`, `UIManager`,
`WorldRuntime`, `Net`, `SaveGame`, `Player`, `Vehicle`, `Npc`… Lee su código (paso 1) para saber qué hacen.
