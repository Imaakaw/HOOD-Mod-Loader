# 4. Phone, quests and jobs

[← Vehicles and the map](03-vehicles-and-map.md) · [Index](README.md) · [Next: UI and effects →](05-ui-and-effects.md) · [Español](../guias/04-telefono-misiones-y-trabajos.md)

## Phone

### A new app

```gdscript
hood.phone.add_app({
	"id": "mymod_radio",
	"label": "Radio",
	"glyph": &"music",                      # or "icon": a Texture2D of yours
	"build": func(page: VBoxContainer, ui) -> void:
		page.add_child(ui.title("RADIO"))
		var rows: VBoxContainer = ui.list(page)
		rows.add_child(ui.button("Play music", func() -> void: print("play")))
		page.add_child(ui.back_hint()),
	"on_open": func(page, phone) -> void: pass,          # optional
	"on_close": func(page, phone) -> void: pass,         # optional
	"on_back": func(page, phone) -> bool: return false,  # optional: true = you handled Back
}, mod["id"])

hood.phone.open("mymod_radio")       # open the phone on your app
```

**UI kit** (`ui` in `build`), with the phone's look: `ui.title(text)`, `ui.label(text, size, dim)`, `ui.big(text)`,
`ui.button(text, on_press)`, `ui.padded(control)`, `ui.list(parent)` (scrolling column) and `ui.back_hint()`.

**Game icons** (`glyph`): gun bag cash card news person backpack crew friends house garage jobs bank quests map
messages music truck leaf atm wrench trash taxi car key crosshair lock star rank phone contact shop save pizza
workbench pistol globe bomb vest shirt gear paint engine pin grid couch bed chair table lamp stove gamepad…

### Changing the game's apps

Game apps: `jobs`, `bank`, `quests`, `map`, `messages`, `taxi`.

```gdscript
hood.phone.remove_app(&"map")                                          # remove one
hood.phone.override_app(&"taxi", func(phone) -> void: print("my taxi"))  # make it do something else
hood.phone.on_built(func(phone, root) -> void:                         # edit any screen when it is built
	pass)   # phone._bank, phone._jobs, phone._taxi, phone._messages, phone._menu, phone._apps_box...
```

`hood.phone.app_list()` is the live app list (editable) and `hood.phone.page("mymod_radio")` your app's page if it is
built.

## Quests

In HOOD quests are **data**. An objective shows up when its `show_if` flags are done and completes itself when its
`when` condition is true. Completing it saves a *flag* with its id (saved with the game).

```gdscript
hood.quests.add({
	"id": "mymod_wheels",
	"title": "Fresh Wheels",
	"description": "Get a ride.",
	"respect": 15,
	"objectives": [
		{"id": "mymod_drive", "text": "Drive any car", "when": {"kind": "driving_car"}},
		{"id": "mymod_bank", "text": "Have $500 in the bank", "show_if": ["mymod_drive"],
			"when": {"kind": "bank_at_least", "amount": 500}},
	]}, mod["id"])

# a condition of your own: checked every few frames
hood.quests.add_condition("driving_car", func(cond: Dictionary, tree: SceneTree) -> bool:
	return Story.driven_car(tree) != null)
```

- Game conditions: `has_item(item, count)`, `bank_at_least(amount)`, `rank`, `job_taken`, `job_started`,
  `heist_done`, `owns_business`, `driving_van`, `rent_paid`, `at_npc`, `weed_sold`, `shop_stat`… combined with
  `{"any": [...]}` or `{"all": [...]}`.
- More objective keys: `description`, `optional`, `hidden`, `waypoint`, `mark`, `key`, `stock`, `tip`, `keep`,
  `show_if_rank`, `show_if_contact`, `hide_when_done`.
- Progress ("3/5"): third argument of `add_condition`, `func(cond, tree) -> Vector2i(done, total)`.

### Flags and events

```gdscript
hood.quests.set_flag("mymod_unlocked")     # host only; saved with the game
if hood.quests.is_done("mymod_drive"): ...
hood.quests.event("mymod_something_happened", {"amount": 1})   # for objectives that count events
```

To show a whole quest only when you want, give it `"show_if": ["mymod_unlocked"]` and call `set_flag` when it's time.
`hood.quests.all()` is the live list.

## Phone jobs

Easiest: copy one of the game's and change it:

```gdscript
var t := hood.jobs.template(hood.jobs.ids()[0])   # a copy, safe to edit
t["title"] = "Night Delivery"
hood.jobs.add_template("mymod_night_delivery", t, mod["id"])

hood.jobs.remove_template(&"some_job")
```

Every field is in `scripts/jobs/jobs_catalog.gd` (make it readable with `mods/HOOD_DUMP_SOURCES`).
