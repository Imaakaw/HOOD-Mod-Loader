# 5. UI and effects

[← Phone, quests and jobs](04-phone-quests-and-jobs.md) · [Index](README.md) · [Next: Multiplayer and servers →](06-multiplayer-and-servers.md) · [Español](../guias/05-interfaz-y-efectos.md)

## UI: `hood.ui`

The idea is that your mod looks like part of the game: same buttons, windows, sounds and animations.

### A main menu button

```gdscript
hood.ui.add_menu_button("MY MOD", func() -> void: hood.ui.open(&"mymod_window"), mod["id"])
# optional: accent (true = highlighted) and after ("PlayRow": under PLAY; empty = above QUIT)
```

### A native window

With the game's theme, its animation and Esc to close:

```gdscript
hood.ui.window(&"mymod_window", "My Mod", func(box: VBoxContainer, w) -> void:
	box.add_child(hood.ui.title("HELLO"))
	box.add_child(hood.ui.text("Normal text"))
	box.add_child(hood.ui.text("Dim text", true))
	box.add_child(hood.ui.rule())
	box.add_child(hood.ui.button("Give me $100", func() -> void: GameState.add_money(100))),
	{"width": 420})

hood.ui.open(&"mymod_window")     # also close() and toggle()
```

Pieces: `hood.ui.title`, `text`, `text_label(text, size, color)`, `button(text, on_press)`, `rule()`.

### HUD and toasts

```gdscript
hood.ui.add_hud(func() -> Control:
	var l := Label.new()
	l.text = "MY MOD"
	l.position = Vector2(20, 120)
	return l, mod["id"])            # built again every time the game builds its HUD

hood.ui.toast("Saved!", 1)          # 0 info, 1 good, 2 warning, 3 error; third argument: seconds
```

### Changing any game screen

```gdscript
# as soon as a node exists (by class_name, script path or "name:Node")
hood.ui.on_node("MainMenu", func(menu) -> void: menu.get_node("%CreditsRow").visible = false)
hood.ui.on_node("res://scripts/ui/hud.gd", func(hud) -> void: hud.add_child(my_label))
# any game window by its id
hood.ui.on_window(&"menu_settings", func(w) -> void: pass)
```

> Texts with player names, ids or anything that isn't a sentence: set
> `label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED`, or the game's auto-translation may "translate" them
> (a surname "De la Cruz" once became "Of the Cross").

### SETTINGS button in the MODS window

```gdscript
func _mod_settings(box: VBoxContainer, hood) -> void:
	var c := CheckBox.new()
	c.text = hood.t("Enable the thing")
	c.toggled.connect(func(on: bool) -> void: print(on))
	box.add_child(c)
```

Save your options in `user://hood_mods/<your_mod>/` (a `ConfigFile` or a `.json`): that never triggers Mod Guard.

## Effects: `hood.effects`

For drugs, alcohol, hits, poison…

```gdscript
hood.effects.screen("wobble", 30.0)                   # on your screen
hood.effects.screen("colors", 30.0, 0.8, player)      # on another player's screen (from the host/server)
hood.effects.hallucinate("clones", 25.0, player)      # sees the people around them two or three times
hood.effects.collapse(player, 8.0)                    # falls to the ground convulsing: EVERYONE sees it
hood.effects.clear()                                  # remove screen effects on this PC
```

| Screen effect | What it does |
|---|---|
| `wobble` | The picture waves |
| `colors` | Colours drift |
| `double` | Double vision |
| `tunnel` | Dark edges, bright centre |
| `blur` | Blur |

- Strength 0 to 1 (up to 1.5). They fade in over 1.5 s and out over 3 s, and can be stacked.
- Screen effects and hallucinations are **only seen by the affected player**. The body on the floor is real for all.
- `collapse`: on the host it works on anyone; on a client only on itself (it asks the server).

### When someone uses an item

```gdscript
hood.effects.on_use(&"mymod_lean", func(player, item_id) -> void:   # on the host/server
	hood.effects.screen("double", 60.0, 0.8, player)
	hood.effects.screen("blur", 60.0, 0.5, player)
	if randf() < 0.33:
		get_tree().create_timer(20.0).timeout.connect(func() -> void:
			if is_instance_valid(player):
				hood.effects.collapse(player, 10.0)))
```

Fires when someone **eats, drinks or smokes** that item. `"*"` = any item. Ask for the loader part in your
`mod.json`: `"requires_features": ["item_used"]`. Full example: `mods/drug_effects`.
