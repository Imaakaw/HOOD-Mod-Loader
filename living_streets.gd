extends Node
## Living streets (host only: NPCs and traffic run there). Pedestrians hurry out of the way of a car that is about to
## hit them, traffic brakes for people in its way, and there are more pedestrians and cars around the players.
## Crashed traffic backing up and going back to its lane is the core patch "traffic_unstick" (vehicle.gd _tick_wedged).

const DODGE_TIME := 1.8      # a pedestrian the car reaches within this many seconds hurries
const DODGE_WIDTH := 1.8     # metres either side of the car's centre line (half a car + a person + margin)
const DODGE_SPEED := 4.0     # m/s; slower cars are ignored
const DODGE_FOR := 1.8       # seconds the pedestrian runs, then walks on at their own pace
const RUN_SPEED := 4.6       # the game's running pace (Npc.FLEE_SPEED); pedestrians walk at ~1.5
const TRAFFIC_CAP := 14      # cars at once (the game's 8); the game still checks the spot is free (7.5 m)
const TRAFFIC_DELAY := 1.4   # seconds between new cars (the game's 2.2)

var loader
var _world: Node
var _tick := 0.0
var _hurry := {}   # Npc -> [walk_speed before, msec when they slow down again]
var dodges := 0


func _ready() -> void:
	name = "HoodStreets"
	var cfg := get_node_or_null(^"/root/GameConfig")
	if cfg != null and cfg.has_signal(&"ped_density_changed"):
		cfg.connect(&"ped_density_changed", _more_people, CONNECT_DEFERRED)   # after the game's own handler


func _host() -> bool:
	return not Net.is_online() or Net.is_server()


## hood.world_ready
func on_world_ready(world: Node) -> void:
	_world = world
	if not _host():
		return
	_link_dead_ends()
	_more_people()
	_more_traffic()


## The game links a road's end to the roads starting within 10 m of it, but never for the oncoming lanes it generates
## for two-way streets, so every car on one drove straight to its end (often a wall) and was teleported back to its
## start. Dead ends (after the game's own linking) get the roads starting within 14 m that don't turn back.
const LINK_RADIUS := 14.0

func _link_dead_ends() -> void:
	var all: Array = get_tree().get_nodes_in_group(&"vehicle_path")
	var fixed := 0
	var left := 0
	for node in all:
		var road := node as MavsTrafficPath
		if road == null or road.end_action != MavsTrafficPath.EndAction.WRAP_START or road.is_closed_loop():
			continue
		road.refresh_links()
		if not road.outgoing().is_empty():
			continue
		var end := road.end_point()
		var dir := road.tangent_at(road.length())
		var added := 0
		for other_node in all:
			var other := other_node as MavsTrafficPath
			if other == null or other == road or other == road.get_parent() or other.get_parent() == road:
				continue   # itself, or the other direction of the same street (a U-turn)
			var start := other.start_point()
			if end.distance_to(start) > LINK_RADIUS or dir.dot(other.tangent_at(0.0)) < -0.3:
				continue   # too far, or it would turn back
			var to := start - end
			to.y = 0.0
			if to.length() > 2.0 and dir.dot(to.normalized()) < -0.5:
				continue   # starts behind the end
			road.roads.append(other)
			added += 1
		if added > 0:
			fixed += 1
		else:
			left += 1
	loader.log_info("streets: %d dead-end road(s) now turn into the next street, %d still end (cars wait there out of sight)" % [fixed, left])


## One step above the player's pedestrian density (HIGH = 3 -> 4).
func _more_people() -> void:
	if _world == null or not is_instance_valid(_world) or not _host():
		return
	var director = _world.get("director")
	var spawner = _world.get("npc_spawner")
	if director == null or not director.has_method("set_density"):
		return
	var scale: int = GameConfig.ped_density_scale() + 1
	director.set_density(scale)
	var base := int(director.get("_base_spawn_limit"))
	if spawner != null and base > 0:
		spawner.spawn_limit = base * scale
	loader.log_info("streets: pedestrian density x%d (up to %d)" % [scale, int(director.get("hard_cap"))])


## shortcut: roads added after world_ready keep the game's car count; hook node_added if streamed roads ever appear.
func _more_traffic() -> void:
	var roads := 0
	for road: Node in get_tree().get_nodes_in_group(&"vehicle_path"):
		# roads the game keeps at 0 cars are links / dead ends that cars only pass through: never spawn on them
		if not road.has_meta(&"hood_streets") and int(road.get("vehicle_count")) > 0:
			road.set_meta(&"hood_streets", true)
			road.set("vehicle_count", int(road.get("vehicle_count")) + 1)
			roads += 1
	var director := _find_traffic_director(_world, 0)
	if director != null:
		director.set("hard_cap", TRAFFIC_CAP)
		director.set("spawn_delay", TRAFFIC_DELAY)
	loader.log_info("streets: traffic up to %d cars, one every %.1f s, +1 car on %d road(s)%s" % [TRAFFIC_CAP,
		TRAFFIC_DELAY, roads, "" if director != null else " (traffic director not found: cap unchanged)"])


func _find_traffic_director(n: Node, depth: int) -> Node:
	for c: Node in n.get_children():
		var s: Script = c.get_script()
		if s != null and s.resource_path.ends_with("mavs_traffic_director.gd"):
			return c
		if depth < 2:
			var found := _find_traffic_director(c, depth + 1)
			if found != null:
				return found
	return null


## 10 times a second, for every car: pedestrians in the path of a car faster than DODGE_SPEED hurry along their route,
## and a traffic car with a person (pedestrian or player on foot) in its stopping distance brakes, then stays stopped
## HOLD_MS after they're out of the way (core patch "traffic_hold" reads the "hood_hold" meta in _traffic_ai). The
## game's own look-ahead only counted a person within 2.2 m of the car's centre: right at the bumper, too late.
const BRAKE_GAP := 5.0       # metres from the car's centre it stops at (half a car + ~3 m)
const BRAKE_DECEL := 6.0     # m/s2 assumed for the stopping distance (the game brakes with the handbrake: more)
const HOLD_REACH := 9.0      # a stopped car keeps seeing a person this far ahead (it stopped ~5-8 m before them)
const BRAKE_WIDTH := 1.6     # metres either side of the car's centre line
const HOLD_MS := 2000        # the car stays stopped this long after the way is clear

func _physics_process(delta: float) -> void:
	_tick += delta
	if _tick < 0.1:
		return
	_tick = 0.0
	var now := Time.get_ticks_msec()
	for npc in _hurry.keys():
		if not is_instance_valid(npc):
			_hurry.erase(npc)
		elif now >= int(_hurry[npc][1]):
			(npc as Npc).walk_speed = float(_hurry[npc][0])
			_hurry.erase(npc)
	if _world == null or not is_instance_valid(_world) or not _host():
		return
	var people: Array[Node] = []
	for car: Node in get_tree().get_nodes_in_group(&"vehicle"):
		var body := car as VehicleBody3D
		if body == null:
			continue
		var v := body.linear_velocity
		v.y = 0.0
		var speed := v.length()
		var traffic := car is Vehicle and (car as Vehicle).is_ambient_traffic() and not (car as Vehicle)._traffic_culled
		if speed < DODGE_SPEED and not traffic:
			continue
		if people.is_empty():
			people = get_tree().get_nodes_in_group(&"npc")
			people.append_array(get_tree().get_nodes_in_group(&"player"))
		var dir := v / speed if speed > 0.5 else (car as Vehicle)._world_forward()
		var from := body.global_position
		var reach := speed * DODGE_TIME + 2.0 if speed >= DODGE_SPEED else 0.0   # + half a car: from the bumper
		# stopping distance + 0.1 s (this runs 10x a second) + the gap; a car already stopped keeps waiting
		var stop := maxf(BRAKE_GAP + speed * speed / (2.0 * BRAKE_DECEL) + speed * 0.1, HOLD_REACH if speed < 2.0 else 0.0) \
			if traffic else 0.0
		var blocked := false
		for p: Node in people:
			var npc := p as Npc
			if npc != null:
				if npc._asleep or npc._vacant or npc._ragdolling or npc.is_dead():
					continue
			elif not p is Node3D or (p.has_method("is_in_vehicle") and p.call("is_in_vehicle")) \
					or (p.has_method("is_dead") and p.call("is_dead")):
				continue
			var to := (p as Node3D).global_position - from
			if absf(to.y) > 3.0:
				continue   # another floor, a bridge
			to.y = 0.0
			var along := to.dot(dir)
			if along < 1.0 or along > maxf(reach, stop):
				continue
			var side := (to - dir * along).length_squared()
			if along <= stop and side <= BRAKE_WIDTH * BRAKE_WIDTH:
				blocked = true
			if npc != null and along <= reach and side <= DODGE_WIDTH * DODGE_WIDTH and npc._panic_left <= 0.0:
				_dodge(npc)
		if blocked:
			car.set_meta(&"hood_hold", now + HOLD_MS)


## Run along their own route (sidewalk, crosswalk) at the game's running pace until the car is past, then walk on at
## their own pace; standing on their route, they set off along it. No panic, no leaving the route.
## shortcut: walk_speed isn't synced, so in co-op other players see them hurry with the walking animation.
func _dodge(npc: Npc) -> void:
	if not npc.can_panic() or npc._brawl_peer != 0 or npc._talking_to != 0:
		return
	var until := Time.get_ticks_msec() + int(DODGE_FOR * 1000.0)
	if _hurry.has(npc):
		_hurry[npc][1] = until
		return
	_hurry[npc] = [npc.walk_speed, until]
	npc.walk_speed = maxf(npc.walk_speed, RUN_SPEED)
	if npc._state == 0 and npc.nav.route != null:
		npc._state = 1
		npc._route_walked = 0.0
	dodges += 1
