# 8. Traducciones, seguridad y publicar

[← Parches y código del juego](07-parches-y-codigo-del-juego.md) · [Índice](README.md)

## Traducir tu mod

1. Escribe tus textos **en inglés** y muéstralos con `hood.t("...")`:

```gdscript
hood.ui.toast(hood.t("Hello from my mod!"))
hood.ui.toast(hood.t("%d racks") % 5)
```

2. Crea `lang/<idioma>.json` en tu mod, con el texto en inglés como clave:

```json
{ "Hello from my mod!": "¡Hola desde mi mod!", "%d racks": "%d fajos" }
```

- Idiomas de HOOD: `es ru zh_CN zh_TW pt_BR ja ko de fr it tr` (más el inglés).
- Lo que falte sale en inglés. El nombre y la descripción de tu `mod.json` también se traducen así.
- Al escribir textos con `%s` o `%d`, mantén los mismos en cada traducción.

## Mod Guard: la revisión de seguridad

Antes de cargar nada de un mod, el loader lo revisa.

- **Bloqueado** (nunca se carga): trae programas o código nativo (`.exe`, `.dll`, `.bat`, `.ps1`, `.gdextension`…, o un
  programa con otra extensión).
- **Parado hasta que el jugador lo permita** en la ventana MODS, si el código usa algo que un mod normal no necesita:

| Permiso | Se activa con |
|---|---|
| `processes` | `OS.execute`, `OS.create_process`, `OS.shell_open`… |
| `network` | `HTTPRequest`, `StreamPeerTCP`, `WebSocketPeer`… |
| `files` | rutas absolutas, `%APPDATA%`, `..\`, variables de entorno, la carpeta del juego |
| `hidden_code` | `Expression`, `GDScript.new`, `str_to_var`, nombres partidos como `"exe" + "cute"` |
| `tamper` | tocar `override.cfg` o los archivos del loader |
| `packs` | `.pck`, `load_resource_pack` |

- Si de verdad lo necesitas, ponlo en `"permissions"` de `mod.json` (por ejemplo `["network"]`). El jugador tendrá que
  permitirlo igual, pero verá que lo avisaste.
- El permiso va atado al contenido: si cambias el mod, hay que permitirlo otra vez.
- Para guardar datos usa `user://hood_mods/<tu_mod>/`: nunca da aviso.
- `hood.net` no da aviso (solo habla con el loader de los otros jugadores).

## Formas de empaquetar tu mod

| Forma | Cuándo |
|---|---|
| Carpeta `mods/mi_mod/` con `mod.json` | Lo normal |
| `.zip` tal cual se descarga | El loader lo descomprime solo (Mod Guard lo revisa antes) |
| Paquete con `mods/<id>/...` dentro de un `.zip`/`.pck` | Se monta tal cual |
| Carpeta con `mod.json` + un `.zip` con `mods/<id>/...` | El formato de la Workshop del juego: también funciona |
| Archivos en las rutas del juego (`textures/...`) | Mod de reemplazo, sin código |

## Publicar

### Nexus Mods y GitHub

1. Sube la versión en `mod.json` (`"version": "1.1.0"`).
2. Comprime la carpeta de tu mod (la que tiene `mod.json`).
3. En la descripción: "Requiere HOOD Mod Loader" con el enlace, y qué hace tu mod.
4. Los jugadores lo descomprimen en `HOOD\mods\` (o dejan el `.zip` tal cual).

### Steam Workshop (HOOD 0.14.36+)

HOOD trae su propio cargador y su Workshop, y funcionan **a la vez** que HOOD Mod Loader:

- **Mods del formato oficial** (`mod.json` con `"mod_api": 1`): se activan en la ventana MODS del juego y se publican
  desde ahí (botón de publicar del mod). Necesitas Steam abierto, una imagen de portada `.png`/`.jpg` de menos de
  1 MB dentro del mod, y **el equipo de HOOD lo revisa** antes de que lo vean los demás. Estos mods **no** reciben la
  API `hood`: `_mod_init(loader, info)` recibe el cargador del juego.
- **Mods de HOOD Mod Loader** (sin `"mod_api"`, con la API `hood`): los carga este loader. Si los subes a la Workshop,
  quien se suscriba necesita tener HOOD Mod Loader instalado. El loader encuentra los mods de la Workshop solo.
- El juego **no deja** subir a la Workshop mods con `override.cfg` ni que reemplacen archivos del juego, así que
  HOOD Mod Loader en sí se instala desde Nexus/GitHub.

## Reglas

- No compartas archivos del juego ni el código descompilado: solo tu `mod.json`, tus scripts y tus assets.
- Usa ids con prefijo de tu mod (`mimod_smg`, `mimod_radio`) para no chocar con otros mods.
- Prueba tu mod en solitario **y** en co-op antes de publicarlo.
