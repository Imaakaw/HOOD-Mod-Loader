extends Node
## PSX shadows: low-resolution, hard-edged sun shadows that match HOOD's PSX look and cost less to draw.
## The game's own "Shadows" setting still decides IF there are shadows and how far they reach; this only makes
## the shadow map a quarter of the game's size (between 512 and 1024 pixels) and turns off the soft filter.
## Re-applied every time the game applies its own shadow settings. Switched with "PSX shadows" in the game's own
## SETTINGS; saved as "psx_shadows" in user://hood_mods/settings.json. On by default.

const SETTINGS := "user://hood_mods/settings.json"
const ATLAS_SETTING := "rendering/lights_and_shadows/directional_shadow/size"
const ATLAS_16_BITS := "rendering/lights_and_shadows/directional_shadow/16_bits"
const SOFT_SETTING := "rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality"
const POS_SOFT_SETTING := "rendering/lights_and_shadows/positional_shadow/soft_shadow_filter_quality"
const MIN_ATLAS := 512
const MAX_ATLAS := 1024
## Shadow map size of each of the game's levels (OFF, LOW, MEDIUM, HIGH -> the project default).
const GAME_ATLAS := [256, 1024, 2048, 0]

const REACH := 1.5          # shadow reach fix: x the game's distance (2x cost ~18% FPS, 1.5x is the middle)...
const MAX_REACH := 100.0    # ...up to this many metres
const FADE_START := 0.5     # fade over the last half instead of a hard line

var loader
var enabled := true
var _sun: DirectionalLight3D


func _ready() -> void:
	name = "HoodPsxShadows"
	enabled = bool(_read().get("psx_shadows", true))
	var cfg := get_node_or_null(^"/root/GameConfig")
	if cfg != null and cfg.has_signal(&"shadow_settings_changed"):
		cfg.connect(&"shadow_settings_changed", apply, CONNECT_DEFERRED)   # after the game's own apply
	apply.call_deferred()


func set_enabled(on: bool) -> void:
	enabled = on
	var s := _read()
	s["psx_shadows"] = on
	DirAccess.make_dir_recursive_absolute(SETTINGS.get_base_dir())
	var f := FileAccess.open(SETTINGS, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(s, "\t"))
	apply()
	if loader != null:
		loader.log_info("PSX shadows " + ("on" if on else "off"))


## Called by the loader when a world is ready, and on every change of the game's shadow setting.
func apply(world = null) -> void:
	if world is Node and (world as Node).is_inside_tree():
		_sun = (world as Node).get_node_or_null(^"Sun") as DirectionalLight3D
	_fix_reach()
	var bits := bool(ProjectSettings.get_setting(ATLAS_16_BITS, true))
	var game := _game_atlas()
	if enabled:
		RenderingServer.directional_shadow_atlas_set_size(clampi(game / 4, MIN_ATLAS, MAX_ATLAS) if game > 256 else game, bits)
		RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
		RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
	else:
		RenderingServer.directional_shadow_atlas_set_size(game, bits)
		RenderingServer.directional_soft_shadow_filter_set_quality(int(ProjectSettings.get_setting(SOFT_SETTING, 2)))
		RenderingServer.positional_soft_shadow_filter_set_quality(int(ProjectSettings.get_setting(POS_SOFT_SETTING, 2)))


## Fix for the game's cut-off shadows (always on): its sun only casts shadows up to 25-45 m and they stop with a
## visible line that moves with you. 1.5 x the reach, the shadow splits blended and a long fade at the end.
func _fix_reach() -> void:
	if _sun == null or not is_instance_valid(_sun) or not _sun.shadow_enabled:
		return
	var cfg := get_node_or_null(^"/root/GameConfig")
	var level := int(cfg.get("shadows")) if cfg != null and cfg.get("shadows") != null else 3
	var base := 45.0
	match level:
		1:
			base = 25.0
		2:
			base = 35.0
		_:
			var authored = _sun.get_meta(&"shadow_quality_authored", null)
			if authored is Array and not (authored as Array).is_empty():
				base = float(authored[0])
	_sun.directional_shadow_max_distance = minf(base * REACH, MAX_REACH)
	_sun.directional_shadow_blend_splits = true
	_sun.directional_shadow_fade_start = FADE_START


func _game_atlas() -> int:
	var cfg := get_node_or_null(^"/root/GameConfig")
	var level := int(cfg.get("shadows")) if cfg != null and cfg.get("shadows") != null else 3
	var size := int(GAME_ATLAS[clampi(level, 0, 3)])
	return size if size > 0 else int(ProjectSettings.get_setting(ATLAS_SETTING, 4096))


func _read() -> Dictionary:
	if not FileAccess.file_exists(SETTINGS):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS))
	return d if d is Dictionary else {}
