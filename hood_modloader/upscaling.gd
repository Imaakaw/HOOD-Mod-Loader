extends Node
## Upscaling (FSR): the 3D scene renders at a lower resolution and AMD FSR rebuilds it at full size.
## FSR 2 on the Forward+ renderer (Vulkan / DirectX 12), FSR 1 on Mobile, simple bilinear scaling on OpenGL
## (Compatibility), where Godot has no FSR. DLSS and frame generation don't exist in Godot.
## "Upscaling (FSR)" row in the game's own SETTINGS; saved as "upscale" (0 off .. 3) in user://hood_mods/settings.json.

const SETTINGS := "user://hood_mods/settings.json"
const LABELS := ["OFF", "QUALITY", "BALANCED", "PERFORMANCE"]
const SCALES := [1.0, 0.67, 0.59, 0.5]   # AMD's FSR 2 presets (1.5x, 1.7x, 2x)

var loader
var level := 0
var _viewport: Viewport


func _ready() -> void:
	name = "HoodUpscaling"
	level = clampi(int(_read().get("upscale", 0)), 0, 3)


func set_level(l: int) -> void:
	level = clampi(l, 0, 3)
	var s := _read()
	s["upscale"] = level
	DirAccess.make_dir_recursive_absolute(SETTINGS.get_base_dir())
	var f := FileAccess.open(SETTINGS, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(s, "\t"))
	apply()
	if loader != null:
		loader.log_info("upscaling %s (%s)" % [LABELS[level], mode_name()])


## Called when a play session's world is ready (hood.world_ready), and when changed.
func apply(world = null) -> void:
	if world is Node and (world as Node).is_inside_tree():
		_viewport = (world as Node).get_viewport()
	if _viewport == null or not is_instance_valid(_viewport):
		return
	_viewport.scaling_3d_mode = _mode() if level > 0 else Viewport.SCALING_3D_MODE_BILINEAR
	_viewport.scaling_3d_scale = SCALES[level]


func mode_name() -> String:
	match _mode():
		Viewport.SCALING_3D_MODE_FSR2:
			return "FSR 2"
		Viewport.SCALING_3D_MODE_FSR:
			return "FSR 1"
	return "bilinear (OpenGL has no FSR)"


static func _mode() -> int:
	match RenderingServer.get_current_rendering_method():
		"forward_plus":
			return Viewport.SCALING_3D_MODE_FSR2
		"mobile":
			return Viewport.SCALING_3D_MODE_FSR
	return Viewport.SCALING_3D_MODE_BILINEAR


func _read() -> Dictionary:
	if not FileAccess.file_exists(SETTINGS):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS))
	return d if d is Dictionary else {}
