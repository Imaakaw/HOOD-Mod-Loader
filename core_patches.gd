extends RefCounted
## Patches the loader itself applies to HOOD 0.14.x so the modding API can reach the game's systems.
## Each one is small and anchored on text from the game's own scripts; if the game changes and an
## anchor disappears, only that feature is switched off (see "feature") and the log says which.

const PHONE := "res://scripts/ui/phone_window.gd"
const QUEST_CATALOG := "res://scripts/quests/quest_catalog.gd"
const STORY := "res://scripts/quests/story.gd"
const CAR_DEALER := "res://scripts/vehicles/car_dealer_catalog.gd"
const JOBS_CATALOG := "res://scripts/jobs/jobs_catalog.gd"
const WORLD := "res://scripts/world/world_runtime.gd"
const BOOT_INTRO := "res://scripts/ui/boot_intro.gd"
const PLAYER := "res://scripts/player/player.gd"
const COMBAT := "res://scripts/gameplay/combat_controller.gd"
const ARMS_VIEW := "res://scripts/player/arms_viewmodel.gd"


static func list() -> Array:
	return [
		# ---- phone: modifiable app list + hooks for mod apps
		{"feature": "phone", "script": PHONE, "desc": "APPS becomes a static var",
			"find": "const APPS: Array[Dictionary] = [", "replace": "static var APPS: Array[Dictionary] = ["},
		{"feature": "phone", "script": PHONE, "desc": "app press hook", "func": "_on_app_pressed",
			"prepend": "if HoodModLoader.phone_app_pressed(self, id):\n\treturn"},
		{"feature": "phone", "script": PHONE, "desc": "show_page hook", "func": "show_page",
			"prepend": "if HoodModLoader.phone_app_pressed(self, id):\n\treturn"},
		{"feature": "phone", "script": PHONE, "desc": "page switch hook", "func": "_set_page",
			"prepend": "HoodModLoader.phone_set_page(self, id)"},
		{"feature": "phone", "script": PHONE, "desc": "back button hook", "func": "_back_step",
			"prepend": "if HoodModLoader.phone_back(self):\n\treturn"},
		{"feature": "phone", "script": PHONE, "desc": "screen built hook",
			"find": "\t_build_incoming(_screen_fx)\n\t_show_home()",
			"replace": "\t_build_incoming(_screen_fx)\n\tHoodModLoader.phone_built(self, _screen_fx)\n\t_show_home()"},
		{"feature": "phone_glyph", "script": PHONE, "desc": "apps may pick an icon glyph", "optional": true,
			"find": "\tbtn.glyph = id\n", "replace": "\tbtn.glyph = StringName(app.get(\"glyph\", id))\n"},

		# ---- quests: modifiable quest list + custom objective conditions
		{"feature": "quests", "script": QUEST_CATALOG, "desc": "QUESTS becomes a static var",
			"find": "const QUESTS: Array[Dictionary] = [", "replace": "static var QUESTS: Array[Dictionary] = ["},
		{"feature": "conditions", "script": STORY, "desc": "custom condition kinds", "func": "check",
			"prepend": "if HoodModLoader.has_condition(cond):\n\treturn HoodModLoader.check_condition(cond, tree)"},
		{"feature": "conditions", "script": STORY, "desc": "custom condition progress", "func": "progress",
			"prepend": "if HoodModLoader.has_condition(cond):\n\treturn HoodModLoader.condition_progress(cond, tree)"},

		# ---- vehicles: modifiable car dealer list
		{"feature": "vehicles", "script": CAR_DEALER, "desc": "ROWS becomes a static var",
			"find": "const ROWS: Array[Dictionary] = [", "replace": "static var ROWS: Array[Dictionary] = ["},

		# ---- jobs: modifiable job templates
		{"feature": "jobs", "script": JOBS_CATALOG, "desc": "TEMPLATES becomes a static var",
			"find": "const TEMPLATES := {", "replace": "static var TEMPLATES := {"},

		# ---- loader splash: after the game's "made by" intro, "HOOD MOD LOADER BY JuCyCaaT" (splash/splash.gd)
		{"feature": "splash", "script": BOOT_INTRO, "desc": "loader splash plays before the intro hands over", "optional": true,
			"func": "_finish",
			"prepend": "if not _done and not has_meta(&\"hood_splash\") and HoodModLoader.splash_wanted():\n"
				+ "\tset_meta(&\"hood_splash\", true)\n"
				+ "\tif _timeline != null and _timeline.is_valid():\n\t\t_timeline.kill()\n"
				+ "\tset_process_input(false)\n"
				+ "\tHoodModLoader.play_splash(self, _finish)\n"
				+ "\treturn"},
		{"feature": "splash", "script": BOOT_INTRO, "desc": "instant intro skips (joining a game) skip the splash", "optional": true,
			"func": "skip",
			"prepend": "if instant:\n\tset_meta(&\"hood_splash\", true)"},

		# ---- guns: first-person gun views from mods join the game's own (pistol/shotgun/rifle)
		{"feature": "guns", "script": PLAYER, "desc": "mod gun views in _fp_guns",
			"find": "\tif rifle_view != null:\n\t\tviews.append(rifle_view)\n\treturn views",
			"replace": "\tif rifle_view != null:\n\t\tviews.append(rifle_view)\n"
				+ "\tfor hood_view in HoodModLoader.extra_gun_views(self):\n\t\tviews.append(hood_view)\n\treturn views"},
		{"feature": "guns", "script": COMBAT, "desc": "combat uses every gun view", "all": true,
			"find": "[_player.pistol_view, _player.shotgun_view, _player.rifle_view]",
			"replace": "_player._fp_guns()"},
		{"feature": "guns", "script": ARMS_VIEW, "desc": "bare arms hide behind mod guns too", "func": "_pistol_out",
			"prepend": "for hood_view in get_parent().get_children():\n"
				+ "\tif hood_view is PistolViewmodel and (hood_view as PistolViewmodel).visible:\n\t\treturn true"},

		# ---- world: event when a play session's world is ready
		{"feature": "world", "script": WORLD, "desc": "world ready hook", "func": "_announce_ready",
			"prepend": "HoodModLoader.world_ready(self)"},
	]
