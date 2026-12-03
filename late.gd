extends Node
## Second half of the HOOD Mod Loader: registered as a normal [autoload] so it runs after every game
## autoload is ready, then hands over to HoodModLoader.late_init() (which runs the mods).


func _ready() -> void:
	var core = get_tree().root.get_node_or_null(^"HoodModLoader")
	if core == null:
		push_error("[ModLoader] HoodModLoader autoload missing: check override.cfg ([autoload_prepend])")
		return
	core.late_init()
