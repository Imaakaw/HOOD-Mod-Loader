# 5. Interfaz y efectos

[← Teléfono, misiones y trabajos](04-telefono-misiones-y-trabajos.md) · [Índice](README.md) · [Siguiente: Multijugador y servidores →](06-multijugador-y-servidores.md)

## Interfaz: `hood.ui`

La idea es que tu mod parezca parte del juego: mismos botones, ventanas, sonidos y animaciones.

### Botón en el menú principal

```gdscript
hood.ui.add_menu_button("MI MOD", func() -> void: hood.ui.open(&"mimod_ventana"), mod["id"])
# opcionales: accent (true = resaltado) y after ("PlayRow": debajo de JUGAR; vacío = encima de SALIR)
```

### Ventana nativa

Con el tema del juego, su animación y Esc para cerrar:

```gdscript
hood.ui.window(&"mimod_ventana", "Mi Mod", func(box: VBoxContainer, w) -> void:
	box.add_child(hood.ui.title("HOLA"))
	box.add_child(hood.ui.text("Texto normal"))
	box.add_child(hood.ui.text("Texto apagado", true))
	box.add_child(hood.ui.rule())
	box.add_child(hood.ui.button("Dame $100", func() -> void: GameState.add_money(100))),
	{"width": 420})

hood.ui.open(&"mimod_ventana")     # también close() y toggle()
```

Piezas: `hood.ui.title`, `text`, `text_label(texto, tamaño, color)`, `button(texto, al_pulsar)`, `rule()`.

### HUD y avisos

```gdscript
hood.ui.add_hud(func() -> Control:
	var l := Label.new()
	l.text = "MI MOD"
	l.position = Vector2(20, 120)
	return l, mod["id"])            # se vuelve a crear cada vez que el juego crea su HUD

hood.ui.toast("¡Guardado!", 1)      # 0 info, 1 bien, 2 aviso, 3 error; tercer argumento: segundos
```

### Cambiar cualquier pantalla del juego

```gdscript
# en cuanto exista un nodo (por class_name, ruta de script o "name:Nodo")
hood.ui.on_node("MainMenu", func(menu) -> void: menu.get_node("%CreditsRow").visible = false)
hood.ui.on_node("res://scripts/ui/hud.gd", func(hud) -> void: hud.add_child(mi_label))
# cualquier ventana del juego por su id
hood.ui.on_window(&"menu_settings", func(w) -> void: pass)
```

> Textos con nombres de jugadores, ids o cosas que no son frases: pon
> `label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED`, si no el traductor automático del juego puede
> "traducirlos" (un apellido "De la Cruz" acabó como "Of the Cross").

### Botón SETTINGS en la ventana MODS

```gdscript
func _mod_settings(box: VBoxContainer, hood) -> void:
	var c := CheckBox.new()
	c.text = hood.t("Activar la cosa")
	c.toggled.connect(func(on: bool) -> void: print(on))
	box.add_child(c)
```

Guarda tus opciones en `user://hood_mods/<tu_mod>/` (un `ConfigFile` o un `.json`): eso no da avisos de Mod Guard.

## Efectos: `hood.effects`

Para drogas, alcohol, golpes, venenos…

```gdscript
hood.effects.screen("wobble", 30.0)                   # en tu pantalla
hood.effects.screen("colors", 30.0, 0.8, player)      # en la pantalla de otro jugador (desde el host/servidor)
hood.effects.hallucinate("clones", 25.0, player)      # ve a la gente de alrededor repetida
hood.effects.collapse(player, 8.0)                    # cae al suelo convulsionando: lo ven TODOS
hood.effects.clear()                                  # quitar los efectos de pantalla en este PC
```

| Efecto de pantalla | Qué hace |
|---|---|
| `wobble` | La imagen se ondula |
| `colors` | Los colores cambian |
| `double` | Visión doble |
| `tunnel` | Bordes oscuros, centro claro |
| `blur` | Desenfoque |

- Fuerza de 0 a 1 (hasta 1.5). Entran en 1,5 s y salen en 3 s. Se pueden sumar.
- Lo de la pantalla y las alucinaciones **solo lo ve el afectado**. El cuerpo en el suelo es real para todos.
- `collapse`: en el host vale para cualquiera; en un cliente solo para sí mismo (se lo pide al servidor).

### Cuando alguien usa un objeto

```gdscript
hood.effects.on_use(&"mimod_lean", func(player, item_id) -> void:   # en el host/servidor
	hood.effects.screen("double", 60.0, 0.8, player)
	hood.effects.screen("blur", 60.0, 0.5, player)
	if randf() < 0.33:
		get_tree().create_timer(20.0).timeout.connect(func() -> void:
			if is_instance_valid(player):
				hood.effects.collapse(player, 10.0)))
```

Salta cuando alguien **come, bebe o fuma** ese objeto. `"*"` = cualquier objeto. Pide la parte del loader en tu
`mod.json`: `"requires_features": ["item_used"]`. Ejemplo completo: `mods/drug_effects`.
