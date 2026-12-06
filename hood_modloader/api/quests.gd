extends RefCounted
## hood.quests: HOOD quests are data. An objective shows up when all its "show_if" flags are done and
## completes itself when its "when" condition is true (checked every few frames by QuestLog).
## Completing an objective sets a flag with its id; flags are saved with the game.
##
##   hood.quests.add({
##       "id": "mymod_first", "title": "Fresh Wheels", "description": "Get a ride.",
##       "respect": 15,
##       "objectives": [
##           {"id": "mymod_get_car", "text": "Drive any car", "when": {"kind": "driving_car"}},
##           {"id": "mymod_bank", "text": "Have $500 in the bank", "show_if": ["mymod_get_car"],
##            "when": {"kind": "bank_at_least", "amount": 500}},
##       ]}, mod.id)
##   hood.quests.add_condition("driving_car", func(cond, tree): return Story.driven_car(tree) != null)
##
## Game condition kinds: has_item(item,count) bank_at_least(amount) rank job_taken job_started
## heist_done owns_business driving_van rent_paid at_npc weed_sold shop_stat ... + {"any": [...]},
## {"all": [...]}. Other objective keys the game understands: description, optional, hidden,
## waypoint, mark, key, stock, tip, keep, show_if_rank, show_if_contact, hide_when_done.
## Gate a whole quest behind your own flag: "show_if": ["mymod_unlocked"], then
## hood.quests.set_flag("mymod_unlocked") whenever you like (host only).

const SN_KEYS := ["id", "kind", "item", "waypoint", "call", "key", "tip", "contact", "heist", "show_if_rank",
	"show_if_contact"]

var hood
var conditions := {}   # kind -> {check: Callable, progress: Callable}


func _init(api) -> void:
	hood = api


## The live quest list (static var, editable).
func all() -> Array[Dictionary]:
	if hood.loader.dedicated_launch:
		return []
	return QuestCatalog.QUESTS


func add(quest: Dictionary, mod_id := "") -> bool:
	if hood.loader.dedicated_launch:
		hood.log_error("quests.add: missions are disabled on dedicated servers", mod_id)
		return false
	if not quest.has("id") or not quest.has("objectives"):
		hood.log_error("quests.add: needs id and objectives", mod_id)
		return false
	var list := QuestCatalog.QUESTS
	if list.is_read_only():
		hood.log_error("quests feature unavailable (quest patch failed)", mod_id)
		return false
	var q: Dictionary = _normalise(quest.duplicate(true))
	for i in range(list.size() - 1, -1, -1):
		if StringName(list[i].get("id", &"")) == q["id"]:
			list.remove_at(i)
	list.append(q)
	hood.log_info("quest '%s' (%d objectives)" % [q.get("title", q["id"]), (q["objectives"] as Array).size()], mod_id)
	return true


## check(cond: Dictionary, tree: SceneTree) -> bool ; optional progress(cond, tree) -> Vector2i(done, total)
func add_condition(kind: String, check: Callable, progress := Callable()) -> void:
	conditions[kind] = {"check": check, "progress": progress}


## Marks an objective/flag as done (host only, saved with the game).
func set_flag(id: String) -> void:
	QuestLog.complete(StringName(id))


func is_done(id: String) -> bool:
	return QuestLog.is_done(StringName(id))


## Feeds QuestLog's event system (objectives with "event" rows count these).
func event(event_name: String, data := {}) -> void:
	QuestLog.note_event(StringName(event_name), data)


func _normalise(v: Variant) -> Variant:
	if v is Dictionary:
		for k in (v as Dictionary).keys():
			var val = v[k]
			if SN_KEYS.has(String(k)) and val is String:
				v[k] = StringName(val)
			elif String(k) == "show_if" and val is Array:
				v[k] = (val as Array).map(func(x): return StringName(x))
			else:
				v[k] = _normalise(val)
	elif v is Array:
		for i in (v as Array).size():
			v[i] = _normalise(v[i])
	return v


# ------------------------------------------------------------- hooks (called from the patched Story)

func _has_condition(cond: Dictionary) -> bool:
	return not cond.is_empty() and conditions.has(String(cond.get("kind", "")))


func _check(cond: Dictionary, tree: SceneTree) -> bool:
	var c: Dictionary = conditions[String(cond.get("kind", ""))]
	return bool((c["check"] as Callable).call(cond, tree))


func _progress(cond: Dictionary, tree: SceneTree) -> Vector2i:
	var c: Dictionary = conditions[String(cond.get("kind", ""))]
	var p: Callable = c["progress"]
	if p.is_valid():
		return p.call(cond, tree)
	return Vector2i(1 if _check(cond, tree) else 0, 1)
