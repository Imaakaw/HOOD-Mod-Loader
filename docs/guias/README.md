# Guías de modding de HOOD Mod Loader

[English](../guides/README.md) · **Español**

Todo lo que necesitas para crear mods para HOOD con HOOD Mod Loader, de cero a publicarlo. Cada capítulo trae
ejemplos que puedes copiar tal cual.

| # | Capítulo | Qué aprendes |
|---|---|---|
| 1 | [Empezar](01-empezar.md) | Tu primer mod, `mod.json` completo, el objeto `hood`, consola, recarga en caliente, logs y errores típicos |
| 2 | [Objetos, armas y assets](02-objetos-armas-y-assets.md) | Objetos nuevos, variantes, armas con modelo y animaciones propias, cargar `.fbx`/`.glb`/`.png` |
| 3 | [Vehículos y mapa](03-vehiculos-y-mapa.md) | Coches en el concesionario, variantes, spawnear, añadir cosas a la ciudad |
| 4 | [Teléfono, misiones y trabajos](04-telefono-misiones-y-trabajos.md) | Apps propias, editar apps del juego, misiones con objetivos propios, trabajos |
| 5 | [Interfaz y efectos](05-interfaz-y-efectos.md) | Botones del menú, ventanas, HUD, avisos, efectos de drogas/alcohol, desmayos |
| 6 | [Multijugador y servidores](06-multijugador-y-servidores.md) | Mensajes entre jugadores, valores compartidos, mods en servidores dedicados |
| 7 | [Parches y código del juego](07-parches-y-codigo-del-juego.md) | Cambiar cualquier script del juego, ver su código, extender scripts, reemplazar recursos |
| 8 | [Traducciones, seguridad y publicar](08-traducciones-seguridad-y-publicar.md) | 12 idiomas, Mod Guard y permisos, Nexus, GitHub y la Workshop |

## Antes de empezar

- Instala HOOD Mod Loader (copia `override.cfg` y la carpeta `hood_modloader` al lado de `HOOD.exe`).
- No necesitas el editor de Godot: los mods son scripts `.gd` de texto y tus propios archivos.
- Pulsa la tecla **debajo de Esc** (`º`) en el juego para abrir la consola, y escribe `dev on`: desde ese momento,
  cada vez que guardes un archivo de tu mod se recarga solo, sin reiniciar el juego.

## Referencia rápida

| Parte | Para qué |
|---|---|
| `hood.items` | Objetos, armas, comida, recetas, dar objetos |
| `hood.weapons` | Armas con su propio modelo y animaciones |
| `hood.assets` | Cargar modelos, texturas y animaciones de tu carpeta |
| `hood.vehicles` | Coches: variantes, concesionario, spawnear |
| `hood.world` | Añadir escenas y bloques a la ciudad |
| `hood.phone` | Apps del teléfono |
| `hood.quests` | Misiones, condiciones, flags |
| `hood.jobs` | Trabajos del teléfono |
| `hood.ui` | Menú, ventanas, HUD, avisos |
| `hood.effects` | Efectos de pantalla, alucinaciones, desmayos, "cuando alguien usa un objeto" |
| `hood.net` | Multijugador entre mods |
