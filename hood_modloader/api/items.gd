extends RefCounted
## hood.items: everything in HOOD's inventory is an ItemData: weapons, ammo, food, tools, armor,
## placeables. Items registered here survive ItemDB.reload() and are visible to every system that
## asks ItemDB (inventory, crafting, pickups, quests' has_item...).
##
##   var smg := hood.items.derive(&"pistol", &"mymod_smg", {
##       "display_name": "Street SMG", "automatic": true, "attack_cooldown": 0.08,
##       "magazine_size": 30, "damage": 14.0, "spread_degrees": 4.0}, mod.id)
##   hood.items.give(&"mymod_smg", 1)
##
## Weapon fields: weapon_kind (ItemData.WeaponKind.MELEE/GUN), damage, attack_range, attack_cooldown,
## knockback, ammo_item_id, ammo_per_shot, magazine_size, pellet_count, spread_degrees,
## projectile_speed, automatic, long_gun, reload_sound, blast_radius, fuse_seconds.
## Visuals: icon (Texture2D), world_scene / hand_scene (PackedScene), tint, mesh_kind, icon_shape.

var hood
var _items := {}     # id -> ItemData
var _recipes := {}   # id -> RecipeData


func _init(api) -> void:
	hood = api
	ItemDB.database_loaded.connect(_reapply)


func get_item(id: StringName) -> ItemData:
	return ItemDB.get_item(id)


func all_ids() -> PackedStringArray:
	return PackedStringArray(ItemDB.items.keys())


## Registers (or replaces) an item.
func add(item: ItemData, mod_id := "") -> ItemData:
	if item == null or String(item.id) == "":
		hood.log_error("items.add: item needs an id", mod_id)
		return null
	hood.claim("item", String(item.id), mod_id)
	_items[String(item.id)] = item
	_insert(item)
	hood.log_info("item %s (%s)" % [item.id, item.display_name], mod_id)
	return item


## Copies an existing item under a new id and changes some of its fields.
func derive(base_id: StringName, new_id: StringName, props := {}, mod_id := "") -> ItemData:
	var base := ItemDB.get_item(base_id)
	if base == null:
		hood.log_error("items.derive: no base item '%s'" % base_id, mod_id)
		return null
	var item := base.duplicate() as ItemData
	item.id = new_id
	for key in props:
		if not key in item:
			hood.log_error("items.derive: ItemData has no field '%s'" % key, mod_id)
			continue
		var val = props[key]
		if val is String and val.begins_with("*"):   # "*0.6" = 0.6 x the base item's value
			val = float(item.get(key)) * float(val.substr(1))
			if typeof(item.get(key)) == TYPE_INT:
				val = int(round(val))
		item.set(key, val)
	return add(item, mod_id)


## Builds an item from scratch: hood.items.create(&"mymod_soda", {"display_name": "Soda", ...})
func create(id: StringName, props := {}, mod_id := "") -> ItemData:
	var item := ItemData.new()
	item.id = id
	for key in props:
		item.set(key, props[key])
	return add(item, mod_id)


func add_recipe(recipe: RecipeData, mod_id := "") -> RecipeData:
	if recipe == null or String(recipe.id) == "":
		hood.log_error("items.add_recipe: recipe needs an id", mod_id)
		return null
	_recipes[String(recipe.id)] = recipe
	_insert_recipe(recipe)
	hood.log_info("recipe " + String(recipe.id), mod_id)
	return recipe


## Gives items to a player (default: the local one). Returns how many did not fit.
func give(id: StringName, count := 1, player: Node = null) -> int:
	var who: Node = player if player != null else hood.player()
	if who == null:
		hood.log_error("items.give: no player yet")
		return count
	return WorldRuntime.give_item(who, id, count)


## Drops a pickup in the world.
func spawn_pickup(id: StringName, count: int, position: Vector3) -> Node:
	return WorldRuntime.spawn_pickup(id, count, position)


func _insert(item: ItemData) -> void:
	var key := String(item.id)
	var old: ItemData = ItemDB.items.get(key)
	ItemDB.items[key] = item
	var buckets: Dictionary = ItemDB._by_category
	if old != null and buckets.has(old.category):
		(buckets[old.category] as Array).erase(old)
	var bucket: Array = buckets.get(item.category, [])
	if not bucket.has(item):
		bucket.append(item)
	buckets[item.category] = bucket


func _insert_recipe(recipe: RecipeData) -> void:
	ItemDB.recipes[String(recipe.id)] = recipe
	var station := String(recipe.station) if String(recipe.station) != "" else "crafting_table"
	var bucket: Array = ItemDB._by_station.get(station, [])
	if not bucket.has(recipe):
		bucket.append(recipe)
	ItemDB._by_station[station] = bucket


func _reapply() -> void:
	for item: ItemData in _items.values():
		_insert(item)
	for recipe: RecipeData in _recipes.values():
		_insert_recipe(recipe)
