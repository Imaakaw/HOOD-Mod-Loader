extends RefCounted
## hood.vehicles: cars in HOOD are scenes (M.A.V.S) with a Vehicle root. Game scenes:
##   res://scenes/vehicles/basic_car.tscn, hatchback, usps_van, sedan, sedan2, base_van
##
##   # a tuned variant of an existing car, sold at the dealer
##   var path := hood.vehicles.derive("street_rocket", "res://scenes/vehicles/sedan.tscn",
##       {"max_speed": 70.0, "engine_power": 9000.0}, mod.id)
##   hood.vehicles.add_to_dealer({"id": &"street_rocket", "scene": path, "name": "Street Rocket",
##       "price": 15000, "glyph": &"car", "blurb": "Sedan with a bad attitude."}, mod.id)
##   hood.vehicles.spawn_near_player(path)
##
## Your own vehicle model: build it in Godot 4.7 from a copy of a game car scene, export it in a .pck
## inside your mod and pass its res:// path as "scene".

const GAME_SCENES := {
	&"basic_car": "res://scenes/vehicles/basic_car.tscn",
	&"hatchback": "res://scenes/vehicles/hatchback.tscn",
	&"usps_van": "res://scenes/vehicles/usps_van.tscn",
	&"sedan": "res://scenes/vehicles/sedan.tscn",
	&"sedan2": "res://scenes/vehicles/sedan2.tscn",
	&"base_van": "res://scenes/vehicles/base_van.tscn",
}

var hood
var _keep := {}   # virtual path -> Resource (ResourceCache only holds weak refs)


func _init(api) -> void:
	hood = api


## Dealer rows (live, editable): [{id, scene, name, price, glyph, blurb}, ...]
func dealer_rows() -> Array[Dictionary]:
	return CarDealerCatalog.ROWS


## Adds (or replaces, same id) a car at the dealer. Optional "picture": Texture2D for the dealer UI.
func add_to_dealer(row: Dictionary, mod_id := "") -> bool:
	for key in ["id", "scene", "name", "price"]:
		if not row.has(key):
			hood.log_error("vehicles.add_to_dealer: missing \"%s\"" % key, mod_id)
			return false
	var rows := CarDealerCatalog.ROWS
	if rows.is_read_only():
		hood.log_error("vehicles feature unavailable (car dealer patch failed)", mod_id)
		return false
	var entry := {
		"id": StringName(row["id"]), "scene": String(row["scene"]), "name": String(row["name"]),
		"price": int(row["price"]), "glyph": StringName(row.get("glyph", &"car")),
		"blurb": String(row.get("blurb", "")),
	}
	if row.get("picture") is Texture2D:
		var pic_path := "%s/%s.png" % [CarDealerCatalog.PICTURE_DIR, entry["id"]]
		_keep[pic_path] = row["picture"]
		(row["picture"] as Texture2D).take_over_path(pic_path)
	hood.claim("dealer car", String(entry["id"]), mod_id)
	remove_from_dealer(entry["id"])
	rows.append(entry)
	CarDealerCatalog._stats_cache.erase(entry["id"])
	hood.log_info("dealer: %s ($%d)" % [entry["name"], entry["price"]], mod_id)
	return true


func remove_from_dealer(id: StringName) -> void:
	var rows := CarDealerCatalog.ROWS
	for i in range(rows.size() - 1, -1, -1):
		if StringName(rows[i]["id"]) == id:
			rows.remove_at(i)


## Builds a variant of a vehicle scene with different properties on its root (and optionally on
## child nodes: "nodes": {"Body/Mesh": {"visible": false}}). Returns the new scene path, usable
## anywhere a scene path is (dealer, spawn, saves). Re-register it every start (in _mod_init).
## Common root fields: max_speed, engine_power, mass, max_occupants, all_wheel_drive.
## A value like "*1.5" multiplies the base car's value.
func derive(id: String, base_scene: String, props := {}, mod_id := "", nodes := {}) -> String:
	var base := load(base_scene) as PackedScene
	if base == null:
		hood.log_error("vehicles.derive: cannot load " + base_scene, mod_id)
		return ""
	var root := base.instantiate()
	for key in props:
		if not key in root:
			hood.log_error("vehicles.derive: %s has no field '%s'" % [base_scene.get_file(), key], mod_id)
			continue
		var val = props[key]
		if val is String and val.begins_with("*"):   # "*1.5" = 1.5 x the base car's value
			val = float(root.get(key)) * float(val.substr(1))
		root.set(key, val)
	for node_path in nodes:
		var n := root.get_node_or_null(NodePath(node_path))
		if n == null:
			hood.log_error("vehicles.derive: no node " + node_path, mod_id)
			continue
		for key in nodes[node_path]:
			n.set(key, nodes[node_path][key])
	var packed := PackedScene.new()
	var err := packed.pack(root)
	root.free()
	if err != OK:
		hood.log_error("vehicles.derive: pack failed (%d)" % err, mod_id)
		return ""
	var path := "res://mods/%s/vehicles/%s.tscn" % [mod_id if mod_id != "" else "shared", id]
	_keep[path] = packed
	packed.take_over_path(path)
	hood.log_info("vehicle variant %s <- %s" % [path, base_scene.get_file()], mod_id)
	return path


## Spawns a vehicle (host only; clients' requests are ignored by the game). Returns the Vehicle.
func spawn(scene_path: String, position: Vector3, yaw := 0.0, owned := true) -> Node:
	return WorldRuntime.spawn_saved_vehicle(scene_path, position, yaw, -1, {"unlocked": true, "owned": owned})


func spawn_near_player(scene_path: String, distance := 7.0, owned := true) -> Node:
	var p: Node3D = hood.player()
	if p == null:
		hood.log_error("vehicles.spawn_near_player: no player yet")
		return null
	var fwd := -p.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var at := p.global_position + fwd * distance + Vector3.UP * 0.8
	return spawn(scene_path, at, atan2(fwd.x, fwd.z), owned)
