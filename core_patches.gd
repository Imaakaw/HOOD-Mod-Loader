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
const SETTINGS_BLOCK := "res://scripts/ui/settings_block.gd"
const NPC := "res://scripts/npc/npc.gd"
const VEHICLE := "res://scripts/vehicles/vehicle.gd"
const TRAFFIC_PATH := "res://scripts/vehicles/mavs_traffic_path.gd"
const BOOT := "res://scripts/boot.gd"
const PED_PATH := "res://addons/pedestrian_ai/scripts/pedestrian_path.gd"
const STORAGE := "res://scripts/gameplay/storage_volume.gd"
const WORLD_PROP := "res://scripts/props/world_prop.gd"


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

		# ---- settings: "Show FPS" switch under VSync in the game's own SETTINGS (fps_counter.gd)
		{"feature": "settings_fps", "script": SETTINGS_BLOCK, "desc": "Show FPS row in the settings", "optional": true,
			"find": "\t_build_bind_rows()\n", "replace": "\t_build_bind_rows()\n\tHoodModLoader.settings_fps_row(self)\n"},

		# ---- far detail: the game's NPC animation level of detail can be tuned at runtime (far_detail.gd)
		{"feature": "far_detail", "script": NPC, "desc": "ANIM_NEAR becomes a static var", "optional": true,
			"find": "const ANIM_NEAR := ", "replace": "static var ANIM_NEAR := "},
		{"feature": "far_detail", "script": NPC, "desc": "ANIM_FAR becomes a static var", "optional": true,
			"find": "const ANIM_FAR := ", "replace": "static var ANIM_FAR := "},
		{"feature": "far_detail", "script": NPC, "desc": "ANIM_MID_STEP becomes a static var", "optional": true,
			"find": "const ANIM_MID_STEP := ", "replace": "static var ANIM_MID_STEP := "},
		{"feature": "far_detail", "script": NPC, "desc": "ANIM_FAR_STEP becomes a static var", "optional": true,
			"find": "const ANIM_FAR_STEP := ", "replace": "static var ANIM_FAR_STEP := "},

		# ---- entering a game: the black fade after the world is ready, 1.7 s -> 0.35 s (the world is already loaded)
		{"feature": "fast_fade", "script": BOOT, "desc": "shorter fade into the game", "optional": true,
			"find": "const FADE_HOLD := 0.28000000000000003\nconst FADE_DURATION := 1.45",
			"replace": "const FADE_HOLD := 0.0\nconst FADE_DURATION := 0.35"},

		# ---- pedestrians spawn where no player is looking (HoodModLoader.ped_spawn_offset)
		{"feature": "ped_spawn", "script": PED_PATH, "desc": "spawn slots out of view", "optional": true,
			"func": "next_offset",
			"prepend": "var hood_at: float = HoodModLoader.ped_spawn_offset(self)\nif hood_at >= 0.0:\n\treturn hood_at"},
		{"feature": "ped_spawn", "script": PED_PATH, "desc": "no spawn while every slot is in view", "optional": true,
			"find": "\tif not has_players_in_range(activate_range):\n\t\treturn false\n\treturn _slots.size()",
			"replace": "\tif not has_players_in_range(activate_range):\n\t\treturn false\n\tif not HoodModLoader.ped_spawn_allowed(self):\n\t\treturn false\n\treturn _slots.size()"},

		# ---- crashed traffic: the game resets its "wedged" timer while anything is in front of the car, so a car that
		#      hit another car and is turned off its route stays there forever. Now a car that is waiting, pressed
		#      against something (look-ahead from its centre < 2.5 m; a queue stops at ~3 m) and turned > ~70 degrees
		#      from its guide point backs up and retries every 4 s, and after 10 s it is put back on its lane, only
		#      where no player can see it. Cars waiting in a queue or a turn (guide point up to 20 m ahead) still wait.
		{"feature": "traffic_unstick", "script": VEHICLE, "desc": "crashed cars count as stuck", "optional": true,
			"find": "\tif (speed_xz > 1.5 and not tipped) or (waiting and not tipped) or not (off_lane or tipped):\n\t\t_wedged_time = 0.0\n\t\treturn false\n\t_wedged_time += delta\n",
			"replace": "\tvar hood_to := target.global_position - global_position\n\thood_to.y = 0.0\n"
				+ "\tvar hood_crashed := waiting and (_gap_ahead_cached < 1.0 or (_gap_ahead_cached < 2.5 and hood_to.length() > 1.0 and _world_forward().dot(hood_to.normalized()) < 0.3))\n"
				+ "\tif (linear_velocity.dot(_world_forward()) > 1.5 and not tipped) or (waiting and not tipped and not hood_crashed) or not (off_lane or tipped or hood_crashed):\n"
				+ "\t\t_wedged_time = 0.0\n\t\treturn false\n\t_wedged_time += delta\n"
				+ "\tif hood_crashed and _unstuck_mode == &\"\" and fmod(_wedged_time, 4.0) < delta:\n\t\t_begin_unstuck()\n"},
		{"feature": "traffic_unstick", "script": VEHICLE, "desc": "stuck cars go back to their lane out of sight", "optional": true,
			"find": "\tif PlayerViews.nearest_distance(get_tree(), global_position) < WEDGED_HIDE_RANGE:\n\t\treturn false\n",
			"replace": "\tif PlayerViews.nearest_distance(get_tree(), global_position) < 12.0 or HoodModLoader.point_seen(self, global_position) or HoodModLoader.point_seen(self, target.global_position):\n\t\treturn false\n"},

		# ---- traffic brakes for people in its way and stays stopped 2 s after they're gone (living_streets.gd sets the
		#      "hood_hold" meta: the game's own look-ahead only saw a person within 2.2 m of the car's centre)
		{"feature": "traffic_hold", "script": VEHICLE, "desc": "traffic waits for people", "optional": true,
			"func": "_traffic_ai",
			"prepend": "if Time.get_ticks_msec() < int(get_meta(&\"hood_hold\", 0)):\n\t_apply_throttle(0.0, true)\n\treturn"},

		# ---- far traffic: past 63 m the game stops driving a car and slides it onto its guide point 8 times a second
		#      (20 m/s, through anything), and at the end of a dead-end road jumps it back to the road's start. The game
		#      never drew cars that far, but the loader's draw distance (ULTRA) does, so they were seen racing and
		#      teleporting. Now cars slide only past the distance they are drawn at, wait at a road's end while it or the
		#      road's start can be seen, and new cars appear out of every player's view (like pedestrians).
		{"feature": "traffic_view", "script": VEHICLE, "desc": "cars that can be drawn keep driving", "optional": true,
			"find": "\t\tfar = nearest < INF and nearest > _cull_range + 8.0\n",
			"replace": "\t\tfar = nearest < INF and nearest > maxf(_cull_range, maxf(_cull_range, mesh_cull_range) * GameConfig.view_scale()) + 8.0\n"},
		{"feature": "traffic_view", "script": VEHICLE, "desc": "no jump to the road's start in view", "optional": true,
			"find": "\t\t\t_wrap_to_path_start(road, target)\n\t\t\treturn false\n",
			"replace": "\t\t\tif HoodModLoader.point_seen(self, global_position) or HoodModLoader.point_seen(self, road.start_point()):\n"
				+ "\t\t\t\t_apply_throttle(0.0, true)\n\t\t\t\treturn true\n"
				+ "\t\t\t_wrap_to_path_start(road, target)\n\t\t\treturn false\n"},
		{"feature": "traffic_view", "script": TRAFFIC_PATH, "desc": "first car slot out of view", "optional": true,
			"find": "\tif _offset_free(inset, 8.0) and is_clear_at(sample_offset(inset), 7.5):\n",
			"replace": "\tif _offset_free(inset, 8.0) and is_clear_at(sample_offset(inset), 7.5) and HoodModLoader.traffic_slot_free(self, inset):\n"},
		{"feature": "traffic_view", "script": TRAFFIC_PATH, "desc": "other car slots out of view", "optional": true,
			"find": "\t\tif _offset_free(off, 7.0) and is_clear_at(sample_offset(off), 7.5):\n",
			"replace": "\t\tif _offset_free(off, 7.0) and is_clear_at(sample_offset(off), 7.5) and HoodModLoader.traffic_slot_free(self, off):\n"},

		# ---- idle objects tick 1 physics frame in 4 (spread by instance): empty storage, sleeping physics props.
		#      Anything held, tracked or awake runs every frame as before.
		{"feature": "idle_throttle", "script": STORAGE, "desc": "empty storage checks 15x/s", "optional": true,
			"func": "_physics_process",
			"prepend": "if HoodModLoader.idle_throttle and _tracked.is_empty() and _held.is_empty() and (Engine.get_physics_frames() + get_instance_id()) % 4 != 0:\n\treturn"},
		{"feature": "idle_throttle", "script": WORLD_PROP, "desc": "sleeping props check 15x/s", "optional": true,
			"func": "_physics_process",
			"prepend": "if HoodModLoader.idle_throttle and sleeping and net_carried_by == 0 and (Engine.get_physics_frames() + get_instance_id()) % 4 != 0:\n\treturn"},
	]
