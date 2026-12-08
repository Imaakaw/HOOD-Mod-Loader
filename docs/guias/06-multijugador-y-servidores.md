# 6. Multijugador y servidores

[← Interfaz y efectos](05-interfaz-y-efectos.md) · [Índice](README.md) · [Siguiente: Parches y código del juego →](07-parches-y-codigo-del-juego.md)

## Cómo funciona

- Una partida en co-op la aloja un **host** (un jugador o un servidor dedicado). Los mods se ejecutan en **cada PC**.
- El host manda: dinero, objetos de otros, coches, objetivos de misión, efectos sobre otros jugadores. Lo que
  intente un cliente, el juego lo ignora. En solitario tú eres el host.
- Al entrar, el loader compara tus mods con los del host. En servidores dedicados, los que te faltan **se descargan
  solos** (comprobados con SHA-256).
- Si tu mod solo cambia la pantalla del propio jugador (un HUD, un filtro), pon `"multiplayer": "local"` en
  `mod.json`: no cuenta al comparar mods.

## `hood.net`: mensajes entre los mods de cada jugador

```gdscript
hood.net.is_online()     # ¿hay partida en red?
hood.net.is_host()       # ¿soy el host? (en solitario, sí)
hood.net.my_id()         # mi id de red (1 = host)
hood.net.peers()         # jugadores que tienen el loader
hood.net.host_has_mod("otro_mod")

# recibir
hood.net.on(mod["id"], "pedir_curacion", func(from_id: int, data) -> void:
	if hood.net.is_host():
		print("el jugador ", from_id, " pide ", data))

# enviar
hood.net.send_to_host(mod["id"], "pedir_curacion", {"cantidad": 20})   # cliente -> host (o a ti mismo si eres host)
hood.net.broadcast(mod["id"], "anuncio", "Hola a todos")              # host -> todos
hood.net.send_to(peer_id, mod["id"], "solo_para_ti", 42)              # a uno
```

- Solo datos simples (números, textos, arrays, diccionarios, vectores…), máximo 64 KB por mensaje.
- No hace saltar Mod Guard: solo habla con el loader de los otros jugadores.
- **Valida siempre en el host** lo que pide un cliente: no te fíes de lo que llegue.

### Valores compartidos (el host los fija, todos los reciben)

```gdscript
hood.net.share(mod["id"], "precio_gasolina", 3.5)               # en el host
var p = hood.net.shared(mod["id"], "precio_gasolina", 1.0)      # en cualquiera (con valor por defecto)
hood.net.on_shared(mod["id"], func(clave: String, valor) -> void:
	print(clave, " = ", valor))
```

Los que entran después también reciben los valores.

### El jugador de un id

```gdscript
var p: Node = hood.effects.player_of(from_id)   # el nodo Player de ese jugador (o null)
```

## Tu mod en un servidor dedicado

El servidor dedicado (`HOOD_Server_Slim`, `server_console.exe`) carga los mods de su carpeta `mods` igual que el
juego. Lo que conviene saber:

- **No hay pantalla ni jugador local** en el servidor: `hood.player()` es null. No construyas interfaz ahí; comprueba
  con `hood.loader.server_mode.launch_requested()` si estás en un servidor dedicado.
- Los jugadores que entren **descargan tu mod** del servidor automáticamente.
- **Sin reiniciar el servidor:** cada 3 s mira su carpeta `mods`. Un mod nuevo arranca, uno cambiado se reinicia y
  uno borrado se para. Los jugadores conectados reciben y cargan el cambio al momento. (Los mods con parches de
  scripts del juego esperan a que se reinicie el servidor.)
- Comandos de consola del servidor y del panel web: `mods`, `restart <mod>`, `stop <mod>`, `start <mod>`,
  `refresh`. Todos los comandos: `help`.
- Panel admin (F9 en el juego) para quien tenga grupo: `setgroup "Nombre" admin` en la consola del servidor.

## Consejos

- Lo que tenga que ser igual para todos (precios, eventos, estados del mundo): decídelo en el host y repártelo con
  `share` o `broadcast`.
- Lo que sea de un jugador (su HUD, sus efectos de pantalla): hazlo en su PC.
- Prueba con dos juegos: tu juego + el servidor dedicado en tu PC (`127.0.0.1`).
