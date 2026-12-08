# 4. Teléfono, misiones y trabajos

[← Vehículos y mapa](03-vehiculos-y-mapa.md) · [Índice](README.md) · [Siguiente: Interfaz y efectos →](05-interfaz-y-efectos.md)

## Teléfono

### Una app nueva

```gdscript
hood.phone.add_app({
	"id": "mimod_radio",
	"label": "Radio",
	"glyph": &"music",                      # o "icon": una Texture2D tuya
	"build": func(page: VBoxContainer, ui) -> void:
		page.add_child(ui.title("RADIO"))
		var lista: VBoxContainer = ui.list(page)
		lista.add_child(ui.button("Poner música", func() -> void: print("play")))
		page.add_child(ui.back_hint()),
	"on_open": func(page, phone) -> void: pass,          # opcional
	"on_close": func(page, phone) -> void: pass,         # opcional
	"on_back": func(page, phone) -> bool: return false,  # opcional: true = tú manejaste "Atrás"
}, mod["id"])

hood.phone.open("mimod_radio")       # abrir el teléfono en tu app
```

**Kit de interfaz** (`ui` en `build`), con el aspecto del teléfono: `ui.title(texto)`, `ui.label(texto, tamaño, apagado)`,
`ui.big(texto)`, `ui.button(texto, al_pulsar)`, `ui.padded(control)`, `ui.list(padre)` (columna con scroll) y
`ui.back_hint()`.

**Iconos del juego** (`glyph`): gun bag cash card news person backpack crew friends house garage jobs bank quests map
messages music truck leaf atm wrench trash taxi car key crosshair lock star rank phone contact shop save pizza
workbench pistol globe bomb vest shirt gear paint engine pin grid couch bed chair table lamp stove gamepad…

### Cambiar las apps del juego

Apps del juego: `jobs`, `bank`, `quests`, `map`, `messages`, `taxi`.

```gdscript
hood.phone.remove_app(&"map")                                        # quitar una
hood.phone.override_app(&"taxi", func(phone) -> void: print("mi taxi"))   # que haga otra cosa
hood.phone.on_built(func(phone, raiz) -> void:                       # editar cualquier pantalla al construirse
	pass)   # phone._bank, phone._jobs, phone._taxi, phone._messages, phone._menu, phone._apps_box...
```

`hood.phone.app_list()` es la lista en vivo de apps (editable) y `hood.phone.page("mimod_radio")` la página de tu app
si está construida.

## Misiones

En HOOD las misiones son **datos**. Un objetivo aparece cuando sus `show_if` están cumplidos y se completa solo
cuando su condición `when` es verdadera. Al completarse guarda un *flag* con su id (se guarda con la partida).

```gdscript
hood.quests.add({
	"id": "mimod_ruedas",
	"title": "Ruedas nuevas",
	"description": "Consigue con qué moverte.",
	"respect": 15,
	"objectives": [
		{"id": "mimod_conducir", "text": "Conduce cualquier coche", "when": {"kind": "driving_car"}},
		{"id": "mimod_banco", "text": "Ten $500 en el banco", "show_if": ["mimod_conducir"],
			"when": {"kind": "bank_at_least", "amount": 500}},
	]}, mod["id"])

# una condición propia: se comprueba cada pocos frames
hood.quests.add_condition("driving_car", func(cond: Dictionary, tree: SceneTree) -> bool:
	return Story.driven_car(tree) != null)
```

- Condiciones del juego: `has_item(item, count)`, `bank_at_least(amount)`, `rank`, `job_taken`, `job_started`,
  `heist_done`, `owns_business`, `driving_van`, `rent_paid`, `at_npc`, `weed_sold`, `shop_stat`… y combinarlas con
  `{"any": [...]}` o `{"all": [...]}`.
- Más claves de objetivo: `description`, `optional`, `hidden`, `waypoint`, `mark`, `key`, `stock`, `tip`, `keep`,
  `show_if_rank`, `show_if_contact`, `hide_when_done`.
- Progreso ("3/5"): tercer argumento de `add_condition`, `func(cond, tree) -> Vector2i(hechos, total)`.

### Flags y eventos

```gdscript
hood.quests.set_flag("mimod_desbloqueada")     # solo en el host; se guarda con la partida
if hood.quests.is_done("mimod_conducir"): ...
hood.quests.event("mimod_algo_paso", {"cantidad": 1})   # para objetivos que cuentan eventos
```

Para que una misión entera aparezca solo cuando tú quieras, ponle `"show_if": ["mimod_desbloqueada"]` y llama a
`set_flag` cuando toque. `hood.quests.all()` es la lista en vivo.

## Trabajos del teléfono

Lo más fácil es copiar uno del juego y cambiarlo:

```gdscript
var t := hood.jobs.template(hood.jobs.ids()[0])   # una copia, se puede editar sin miedo
t["title"] = "Reparto nocturno"
hood.jobs.add_template("mimod_reparto", t, mod["id"])

hood.jobs.remove_template(&"algun_trabajo")
```

Todos los campos están en `scripts/jobs/jobs_catalog.gd` (créalo legible con `mods/HOOD_DUMP_SOURCES`).
