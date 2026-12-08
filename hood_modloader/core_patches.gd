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
const PRINTER_RACK := "res://scripts/props/money_printer_rack.gd"
const GROW_POT := "res://scripts/ProductProduce/Canabis/canabis_pot.gd"
const WATER_PUMP := "res://scripts/props/irrigation/water_pump.gd"
const SPRINKLER := "res://scripts/props/irrigation/water_sprinkler.gd"
const BOOT := "res://scripts/boot.gd"
const SAVE_GAME := "res://scripts/autoload/save_game.gd"
const PAUSE_WINDOW := "res://scripts/ui/pause_window.gd"
const PED_PATH := "res://addons/pedestrian_ai/scripts/pedestrian_path.gd"
const STORAGE := "res://scripts/gameplay/storage_volume.gd"
const WORLD_PROP := "res://scripts/props/world_prop.gd"
## The only game scripts that name the GodotSteam class directly (Steam.foo).
const STEAM_USERS := ["res://scripts/autoload/net_manager.gd", "res://scripts/autoload/game_config.gd",
	"res://scripts/core/graphics_api.gd", "res://scripts/core/mod_workshop.gd"]


static func list() -> Array:
	return _no_steam() + [
		# ---- the game's own mod loader (0.14.36+) runs inside ours: it must not start the mods ours runs
		{"feature": "native_mods", "script": "res://scripts/autoload/mod_loader.gd", "desc": "leave our mods to us",
			"optional": true, "func": "_wants",
			"prepend": "var _hml: Object = Engine.get_meta(&\"hood_loader\", null)\nif _hml != null and _hml.call(&\"owns_mod\", row):\n\trow[\"note\"] = \"Runs with HOOD Mod Loader (F10)\"\n\treturn false"},
		{"feature": "native_mods", "script": "res://scripts/ui/menu_mods_window.gd", "desc": "its mods apply right away",
			"optional": true, "find": "Turning one on or off applies after a restart.",
			"replace": "Turning one on or off applies right away."},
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

		# ---- items: someone ate / drank / used an item (server, after the game accepted it) -> hood.effects.on_use
		{"feature": "item_used", "script": PLAYER, "desc": "tell mods when an item is used", "optional": true,
			"find": "\t_rpc_eaten.rpc(item_id)\n", "replace": "\t_rpc_eaten.rpc(item_id)\n\tHoodModLoader.item_used(self, item_id)\n"},
		{"feature": "item_used", "script": PLAYER, "desc": "tell mods when someone smokes", "optional": true,
			"find": "\tnet_smoking = true\n\t_rpc_smoke_sound.rpc()\n",
			"replace": "\tnet_smoking = true\n\t_rpc_smoke_sound.rpc()\n\tif inventory.selected_item() != null:\n\t\tHoodModLoader.item_used(self, inventory.selected_item().id)\n"},
		# ---- joining: when the host's spawn of my character is lost (it often is: the client is busy loading), ask
		#      again after 2 s instead of 12. Safe to repeat: the host ignores a second "ready" (_claimed) and takes at
		#      most one "still no body" every 5 s.
		{"feature": "fast_join", "script": BOOT, "desc": "ask for my character again after 2 s", "optional": true,
			"find": "var player_nudge_seconds := PLAYER_NUDGE_SECONDS", "replace": "var player_nudge_seconds := 2.0"},
		# ---- dedicated server: consume an explicit launcher flag before normal menu autostart handling.
		{"feature": "dedicated_server", "script": BOOT, "desc": "dedicated server autostart", "func": "_handle_autostart",
			"prepend": "if HoodModLoader.start_dedicated_server():\n\treturn true"},
		{"feature": "dedicated_server", "script": SAVE_GAME, "desc": "parked server actor is not saved", "func": "capture_peer",
			"prepend": "if WorldRuntime.current != null and WorldRuntime.current.players_root != null:\n"
				+ "\tvar hood_server_actor := WorldRuntime.current.players_root.get_node_or_null(str(peer_id))\n"
				+ "\tif hood_server_actor != null and hood_server_actor.is_in_group(&\"hood_server_ghost\"):\n\t\treturn"},
		{"feature": "dedicated_server", "script": SAVE_GAME, "desc": "skip server actor in full world saves",
			"find": "\t\tif player == null:\n\t\t\tcontinue",
			"replace": "\t\tif player == null or player.is_in_group(&\"hood_server_ghost\"):\n\t\t\tcontinue"},

		# Hide the dedicated host card from clients without removing peer 1 from Net.peers.
		{"feature": "dedicated_server", "script": PAUSE_WINDOW, "desc": "hide dedicated host card", "optional": true,
			"find": "\tvar ids: Array = Net.peers.keys()\n\tids.sort()",
			"replace": "\tvar ids: Array = Net.peers.keys()\n\tif HoodModLoader.server_mode != null and HoodModLoader.server_mode.is_dedicated_session():\n\t\tids.erase(1)\n\tids.sort()"},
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

		# ---- busy bases in multiplayer (net_relief.gd): printer racks, grow pots and water pumps sent a full reliable
		#      update to every player on each $1 / sprinkler top-up / 1% of tank; now at most every few seconds, with
		#      the newest state. "+$" pop-ups and sprinkler effects only for players near them.
		# printer_net (rack state every 4 s, "+$" pop-ups only near the printer): removed, HOOD 0.14.36 does both itself
		# (money_printer_rack.gd _update_ticking / _send_prints / PRINT_POP_REACH).
		{"feature": "pot_net", "script": GROW_POT, "desc": "sprinkler water synced at most every 5 s", "optional": true,
			"find": "\twater = clampf(water + amount, 0.0, 100.0)\n\t_broadcast()\n",
			"replace": "\twater = clampf(water + amount, 0.0, 100.0)\n\tHoodModLoader.relief.send(self, &\"water\", 5000, _broadcast)\n"},
		{"feature": "pump_net", "script": WATER_PUMP, "desc": "tank level synced at most every 2 s (empty/refilled at once)", "optional": true,
			"find": "\t\t_rpc_tank.rpc(now)\n",
			"replace": "\t\tHoodModLoader.relief.send(self, &\"tank\", 0 if (was > 0) != (now > 0) else 2000, _hood_send_tank)\n"},
		{"feature": "pump_net", "script": WATER_PUMP, "desc": "tank sender", "optional": true,
			"append": "func _hood_send_tank() -> void:\n\tif multiplayer.multiplayer_peer != null and NetUtil.is_server(self):\n\t\t_rpc_tank.rpc(tank_percent())"},
		{"feature": "sprinkler_fx", "script": SPRINKLER, "desc": "spray effects only near the camera", "optional": true,
			"func": "_play_spray",
			"prepend": "if not HoodModLoader.relief.near_camera(self):\n\treturn"},
		{"feature": "sprinkler_fx", "script": SPRINKLER, "desc": "far players skip the spray scan", "optional": true,
			"func": "_spray",
			"prepend": "if flowing and not NetUtil.is_server(self) and not HoodModLoader.relief.near_camera(self):\n\t_timer.start(SPRAY_SECONDS)\n\tsprays += 1\n\treturn"},

		# ---- idle objects tick 1 physics frame in 4 (spread by instance): empty storage, sleeping physics props.
		#      Anything held, tracked or awake runs every frame as before.
		{"feature": "idle_throttle", "script": STORAGE, "desc": "empty storage checks 15x/s", "optional": true,
			"func": "_physics_process",
			"prepend": "if HoodModLoader.idle_throttle and _tracked.is_empty() and _held.is_empty() and (Engine.get_physics_frames() + get_instance_id()) % 4 != 0:\n\treturn"},
		{"feature": "idle_throttle", "script": WORLD_PROP, "desc": "sleeping props check 15x/s", "optional": true,
			"func": "_physics_process",
			"prepend": "if HoodModLoader.idle_throttle and sleeping and net_carried_by == 0 and (Engine.get_physics_frames() + get_instance_id()) % 4 != 0:\n\treturn"},
	]


## Without GodotSteam (no Steam DLLs: a server, Linux, a copy without Steam) the game's scripts don't compile, since they
## name the class `Steam`. Each `Steam.x` becomes a lookup at run time; the game only reaches those lines after checking
## that Steam exists, so nothing else changes. With Steam installed this list is empty and the scripts stay as they are.
static func _no_steam() -> Array:
	if ClassDB.class_exists(&"Steam"):
		return []
	var out: Array = []
	for s in STEAM_USERS:
		out.append({"feature": "no_steam", "script": s, "desc": "runs without Steam", "optional": true,
			"regex": "\\bSteam\\.(?=[A-Za-z_])", "replace": "Engine.get_singleton(&\"Steam\")."})
	# Steam lobbies make their own network peer (only reached with Steam): build it by name, untyped
	out.append({"feature": "no_steam", "script": STEAM_USERS[0], "desc": "Steam peer built by name", "optional": true,
		"regex": "var (\\w+) := SteamMultiplayerPeer\\.new\\(\\)", "replace": "var $1 = ClassDB.instantiate(&\"SteamMultiplayerPeer\")"})
	out.append({"feature": "no_steam", "script": STEAM_USERS[0], "desc": "Steam peer result typed", "optional": true,
		"regex": "var err := peer\\.", "replace": "var err: int = peer."})
	return out
