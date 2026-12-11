extends Node3D
## Friendly Fire & Brimstone — bot manager (v0.4).
##
## Owns the BOT_COUNT bots. In solo and on the multiplayer host the
## bots are simulated here (AI in scripts/bot.gd); on a multiplayer
## client they are puppets fed by the host's bot_state broadcasts
## (Net routes those RPCs here). Waypoints come from the map
## builder (Map.waypoints / Map.waypoint_edges) so the graph always
## matches the layout — streets, bridges, house interiors, the
## strip mall. BFS pathfinding over that graph gets bots through
## doorways when direct steering would stick them on a wall.

const BotScript := preload("res://scripts/bot.gd")
const WeaponFx := preload("res://scripts/weapon.gd")

const BOT_COUNT: int = 5
# Spread around the arena, clear of pits and house footprints.
const BOT_SPAWNS: Array[Vector3] = [
	Vector3(42, 1, -30), Vector3(-42, 1, 30),
	Vector3(30, 1, 42), Vector3(-30, 1, -42),
	Vector3(64, 1, -30),
]

var ai_enabled: bool = true # tests can freeze the AI; production: on
var simulated: bool = true

var _net: Node = null
var _bots: Dictionary = {} # bot_id -> bot node


func setup(net: Node) -> void:
	_net = net


func _map() -> Node:
	return get_parent().get_node_or_null("Map")


# ------------------------------------------------------------ lifecycle

func start_simulated() -> void:
	simulated = true
	_clear()
	for i in BOT_COUNT:
		var bot := _make_bot(i + 1, true)
		bot.global_position = BOT_SPAWNS[i % BOT_SPAWNS.size()]
		bot.rotation.y = randf() * TAU


func start_puppets() -> void:
	# Client: no local bots until the host's first bot_state lands.
	simulated = false
	_clear()


func _clear() -> void:
	for id in _bots:
		var bot: Node = _bots[id]
		if is_instance_valid(bot):
			remove_child(bot)
			bot.queue_free()
	_bots.clear()


func _make_bot(bot_id: int, p_simulated: bool) -> Node3D:
	var bot: Node3D = BotScript.new()
	bot.setup(bot_id, p_simulated, self)
	bot.name = "Bot%d" % bot_id
	add_child(bot)
	_bots[bot_id] = bot
	return bot


func get_bot(bot_id: int) -> Node:
	return _bots.get(bot_id, null)


func get_bot_count() -> int:
	return _bots.size()


func get_bot_positions() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for id in _bots:
		out.append((_bots[id] as Node3D).global_position)
	return out


# ------------------------------------------------------- host broadcast

## [[bot_id, pos, yaw, hp, alive], ...] for Net's bot_state RPC.
func get_state_array() -> Array:
	var out: Array = []
	for id in _bots:
		var bot: Node3D = _bots[id]
		out.append([int(id), bot.global_position, bot.rotation.y,
			int(bot.get("hp")), bool(bot.get("alive"))])
	return out


## Client side: apply the host's bot_state.
func apply_state(state: Array) -> void:
	if simulated:
		return
	for entry in state:
		var bot_id := int(entry[0])
		var bot := get_bot(bot_id)
		if bot == null:
			bot = _make_bot(bot_id, false)
			bot.global_position = entry[1]
		bot.call("set_target_state", entry[1], float(entry[2]),
			int(entry[3]), bool(entry[4]))


# ------------------------------------------------------------- combat

## Simulated side: apply a player's hit. Returns [hp, alive] or []
## if the bot is unknown/already down.
func apply_damage(bot_id: int, dmg: int, attacker_peer: int) -> Array:
	var bot := get_bot(bot_id)
	if bot == null or not bool(bot.get("alive")):
		return []
	bot.call("take_damage", dmg, attacker_peer)
	return [int(bot.get("hp")), bool(bot.get("alive"))]


## Client side events from the host.
func apply_bot_damaged(bot_id: int, hp: int) -> void:
	var bot := get_bot(bot_id)
	if bot != null and not simulated:
		bot.call("set_target_state", bot.global_position, bot.rotation.y, hp, hp > 0)


## Simulated side: grenade explosion. Returns [[bot_id, hp, alive]]
## for every bot caught in the blast; knockback applied here.
func apply_explosion(center: Vector3, radius: float,
		dmg_center: int, dmg_edge: int, attacker_peer: int) -> Array:
	var out: Array = []
	if not simulated:
		return out
	for id in _bots:
		var bot: Node3D = _bots[id]
		if not bool(bot.get("alive")):
			continue
		var chest: Vector3 = bot.global_position + Vector3(0, 1.0, 0)
		var dist := center.distance_to(chest)
		if dist > radius:
			continue
		var t := clampf(dist / radius, 0.0, 1.0)
		var dmg := int(round(lerpf(float(dmg_center), float(dmg_edge), t)))
		var dir := chest - center
		dir.y = 0.0
		if dir.length() < 0.05:
			dir = Vector3(0, 0, 1)
		var impulse := dir.normalized() * lerpf(15.0, 4.0, t) \
			+ Vector3(0, lerpf(9.0, 3.0, t), 0)
		(bot as CharacterBody3D).velocity += impulse
		bot.call("take_damage", dmg, attacker_peer)
		out.append([int(id), int(bot.get("hp")), bool(bot.get("alive"))])
	return out


func apply_bot_respawned(bot_id: int, pos: Vector3) -> void:
	var bot := get_bot(bot_id)
	if bot == null and not simulated:
		bot = _make_bot(bot_id, false)
	if bot != null and not simulated:
		bot.call("respawn_at", pos)


func spawn_remote_tracer(from: Vector3, to: Vector3, hit_player: bool,
		weapon_id: String = "ar") -> void:
	if weapon_id == "mg":
		WeaponFx.spawn_tracer(self, from, to, Color(1.0, 0.55, 0.15), 0.11)
	else:
		WeaponFx.spawn_tracer(self, from, to, Color(1.0, 0.35, 0.25), 0.07)
	if hit_player:
		var map := _map()
		if map != null:
			map.call("spawn_word", to, "OW!", Color(1.0, 0.435, 0.38))


# --------------------------------------------------------- bot reports

func player_node(peer_id: int) -> Node:
	if _net == null:
		return null
	return _net.call("get_player_node", peer_id)


func on_bot_hit_player(bot_id: int, victim_peer: int, dmg: int) -> void:
	if _net != null:
		_net.call("apply_bot_damage_to_player", victim_peer, dmg, bot_id)


func on_bot_shot(from: Vector3, to: Vector3, hit_player: bool,
		weapon_id: String = "ar") -> void:
	if _net != null:
		_net.call("notify_bot_shot", from, to, hit_player, weapon_id)


## Bot respawn timer fired (or it fell in a pit): place it at the
## spawn farthest from living players and tell Net for broadcast.
func respawn_bot(bot: Node3D) -> void:
	var pos := _pick_spawn()
	bot.call("respawn_at", pos)
	if _net != null:
		_net.call("on_bot_respawned", int(bot.get("bot_id")), pos)


func on_bot_fell(bot: Node3D) -> void:
	# Death by pit, same as a player: die, wait out the respawn
	# timer at a spawn point (body parked there, tipped over).
	bot.call("take_damage", 9999, 0)
	bot.global_position = _pick_spawn()
	bot.velocity = Vector3.ZERO
	if _net != null:
		_net.call("on_bot_died", int(bot.get("bot_id")), -99)


func _pick_spawn() -> Vector3:
	var best := BOT_SPAWNS[0]
	var best_dist := -1.0
	for s in BOT_SPAWNS:
		var nearest := INF
		for p in get_tree().get_nodes_in_group("player"):
			if bool(p.get("alive")):
				nearest = minf(nearest, s.distance_to((p as Node3D).global_position))
		if nearest > best_dist:
			best_dist = nearest
			best = s
	return best


# ------------------------------------------------------------ waypoints

func waypoint_pos(idx: int) -> Vector3:
	var map := _map()
	if map == null:
		return Vector3.ZERO
	var wps: Array = map.get("waypoints")
	if idx < 0 or idx >= wps.size():
		return Vector3.ZERO
	return wps[idx]


func _nearest_waypoint(pos: Vector3) -> int:
	var map := _map()
	if map == null:
		return -1
	var wps: Array = map.get("waypoints")
	var best := -1
	var best_d := INF
	for i in wps.size():
		var d: float = pos.distance_squared_to(wps[i])
		if d < best_d:
			best_d = d
			best = i
	return best


## Roam step: random graph neighbor, avoiding immediate backtrack.
func next_waypoint(current: int, previous: int, from_pos: Vector3) -> int:
	var map := _map()
	if map == null:
		return -1
	var edges: Array = map.get("waypoint_edges")
	if current < 0 or current >= edges.size():
		return _nearest_waypoint(from_pos)
	var options: Array = []
	for n in edges[current]:
		if int(n) != previous:
			options.append(int(n))
	if options.is_empty():
		options = edges[current]
	if options.is_empty():
		return _nearest_waypoint(from_pos)
	return options[randi() % options.size()]


## BFS path over the waypoint graph, as world points to walk.
## Used when a bot is stuck on a wall or has lost sight of its
## target inside a house.
func find_path(from_pos: Vector3, to_pos: Vector3) -> Array[Vector3]:
	var map := _map()
	var out: Array[Vector3] = []
	if map == null:
		return out
	var wps: Array = map.get("waypoints")
	var edges: Array = map.get("waypoint_edges")
	var start := _nearest_waypoint(from_pos)
	var goal := _nearest_waypoint(to_pos)
	if start < 0 or goal < 0:
		return out
	var prev := {start: -1}
	var queue: Array[int] = [start]
	while not queue.is_empty():
		var cur: int = queue.pop_front()
		if cur == goal:
			break
		for n in edges[cur]:
			var ni := int(n)
			if not prev.has(ni):
				prev[ni] = cur
				queue.append(ni)
	if not prev.has(goal):
		return out
	var chain: Array[int] = []
	var cur := goal
	while cur != -1:
		chain.append(cur)
		cur = int(prev[cur])
	chain.reverse()
	for idx in chain:
		out.append(wps[idx])
	out.append(to_pos)
	return out
