extends RefCounted
## hood.jobs: phone jobs are built from JobsCatalog.TEMPLATES (a static var after patching).
## Easiest way to make one: copy a game template and change it.
##
##   var t := hood.jobs.template(hood.jobs.ids()[0])   # a copy
##   t["title"] = "Night Delivery"
##   hood.jobs.add_template("mymod_night_delivery", t, mod.id)
##
## To see every field, dump the game's sources (create mods/HOOD_DUMP_SOURCES) and read
## scripts/jobs/jobs_catalog.gd.

var hood


func _init(api) -> void:
	hood = api


func ids() -> Array:
	return JobsCatalog.TEMPLATES.keys()


## A deep copy of a template, safe to edit.
func template(id: StringName) -> Dictionary:
	return (JobsCatalog.TEMPLATES.get(id, {}) as Dictionary).duplicate(true)


func add_template(id: String, template_data: Dictionary, mod_id := "") -> bool:
	var t := JobsCatalog.TEMPLATES
	if t.is_read_only():
		hood.log_error("jobs feature unavailable (jobs patch failed)", mod_id)
		return false
	hood.claim("job", id, mod_id)
	t[StringName(id)] = template_data
	hood.log_info("job template " + id, mod_id)
	return true


func remove_template(id: StringName) -> void:
	JobsCatalog.TEMPLATES.erase(id)
