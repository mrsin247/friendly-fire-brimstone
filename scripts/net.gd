extends Node
## Friendly Fire & Brimstone — session manager (v0.3 multiplayer,
## v0.4 bots + arena).
##
## Rooms + join codes over the Cloudflare relay (relay/worker.js).
## The room creator is Godot peer 1 (host); joiners are clients.
## Host owns the roster, HP, death, respawn — and the bots: bots
## are simulated on the host (and in solo) and broadcast to clients
## as puppets. Movement is client-authoritative (each player syncs
## its own transform at 20 Hz, remote copies lerp to it) — right-
## sized for friends with a room code. Firebase comes later.
##
## Boot state is SOLO with bots roaming the arena. Hosting/joining
## swaps the solo player for the room's roster; leaving (or the
## host leaving) swaps back to solo. Falling in a pit or off the
## island is death + respawn in every mode.
##
## RPC surface (all on this node, same path on every peer):
##   register_name   client -> host   (any_peer, reliable)
##   report_hit_rpc  client -> host   (any_peer, reliable)
##   report_bot_hit_rpc client -> host (any_peer, reliable)
##   report_melee_rpc / report_bot_melee_rpc client -> host
##   report_fell_rpc client -> host   (any_peer, reliable)
##   sync_state      player -> all    (any_peer, unreliable, +weapon)
##   shot_fired      player -> all    (any_peer, unreliable, +weapon)
##   weapon_changed  player -> all    (any_peer, unreliable)
##   grenade_thrown  player -> all    (any_peer, reliable)
##   knockback_rpc   host -> victim   (authority, reliable)
##   pickup_taken_rpc client -> host  (any_peer, reliable)
##   pickup_state    host -> clients  (authority, reliable)
##   roster_updated  host -> all      (authority, call_local)
##   player_damaged  host -> all      (authority, call_local)
##   player_died     host -> all      (authority, call_local)
##   player_respawned host -> all     (authority, call_local)
##   bot_state       host -> clients  (authority, unreliable)
##   bot_damaged     host -> all      (authority, call_local)
##   bot_died        host -> all      (authority, call_local)
##   bot_respawned   host -> all      (authority, call_local)
##   bot_shot_fired  host -> clients  (authority, unreliable)
##   join_rejected   host -> client   (authority, reliable)
##
## Attacker ids in death/damage events: positive = player peer id,
## negative = bot (-bot_id), -99 = the pit.

const RelayPeer := preload("res://scripts/relay_peer.gd")
const PlayerScene := preload("res://player.tscn")
const WeaponFx := preload("res://scripts/weapon.gd")
const GrenadeScript := preload("res://scripts/grenade.gd")

const RELAY_BASE := "wss://friendly-fire-relay.benmiller8291.workers.dev/room/"

## Overridable for headless tests (e.g. a local tunnel in the build VM,
## whose egress proxy Godot cannot use directly). Production uses the
## defaults: the deployed relay over wss with standard TLS.
var relay_base: String = RELAY_BASE
var tls_options: TLSOptions = null
var connect_timeout: float = 12.0 # s before "timed out" error surfaces
const GAME_VERSION := "0.6"
const MAX_PLAYERS := 8
const SYNC_INTERVAL := 0.05 # 20 Hz transform sync
const BOT_SYNC_INTERVAL := 0.1 # 10 Hz bot state broadcast
const RESPAWN_TIME := 3.0
# v0.6: gun damage is reported by the shooter (each weapon has
# its own numbers) and clamped host-side. Melee/explosion damage
# is computed host-side from Gem's numbers, never trusted.
const MAX_GUN_DAMAGE := 60
const MELEE_DAMAGE_FRONT := 65
const MELEE_DAMAGE_BACK := 150
const EXPLOSION_RADIUS := 5.5
const EXPLOSION_DAMAGE_CENTER := 115 # Gem frag numbers
const EXPLOSION_DAMAGE_EDGE := 35
const EXPLOSION_SELF_MULT := 0.35 # rocket-jump fun survives
const CODE_ALPHABET := "ABCDEFGHJKMNPQRSTUVWXYZ23456789" # no 0/O/1/I/L

# Spawn points spread around the arena (streets, ring, mall front),
# clear of pits and house footprints. Index 0 is the solo spawn.
const SPAWN_POINTS: Array[Vector3] = [
	Vector3(0, 2, 14), Vector3(0, 2, -56),
	Vector3(70, 2, 0), Vector3(-70, 2, 0),
	Vector3(56, 2, 56), Vector3(-56, 2, -56),
	Vector3(56, 2, -30), Vector3(-56, 2, 38),
]
# Player colors from Gem's palette + readable extras.
const PLAYER_COLORS: Array[Color] = [
	Color(0.494, 0.839, 0.722), # mint green #7ED6B8
	Color(1.0, 0.435, 0.380), # flamingo coral #FF6F61
	Color(0.965, 0.886, 0.498), # buttercream #F6E27F
	Color(0.35, 0.85, 1.0), # cyan
	Color(1.0, 0.45, 0.95), # magenta
	Color(1.0, 0.65, 0.25), # orange
	Color(0.65, 1.0, 0.45), # lime
	Color(0.70, 0.55, 1.0), # violet
]

enum Mode { SOLO, CONNECTING, HOST, CLIENT }

signal session_changed
signal status_message(text: String, is_error: bool)

var mode: int = Mode.SOLO
var room_code: String = ""
var local_name: String = "Player"
var roster: Dictionary = {} # peer_id -> {name, color, spawn, hp, alive}

var _peer: RelayPeer = null
var _pending_role: String = ""
var _pending_code: String = ""
var _host_attempts: int = 0
var _sync_timer: float = 0.0
var _bot_sync_timer: float = 0.0
var _register_resend_timer: float = -1.0
var _roster_resend_timer: float = -1.0
var _respawn_timers: Dictionary = {} # solo/host: peer_id -> seconds left

@onready var _players_root: Node3D = get_parent().get_node("Players")
@onready var _bots: Node3D = get_parent().get_node("Bots")
@onready var _pickups: Node3D = get_parent().get_node_or_null("Pickups")


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	_bots.call("setup", self)
	_reset_roster_solo()
	_reconcile_players()
	_bots.call("start_simulated") # solo arena: bots roam from boot
	_refresh_hud()


# ---------------------------------------------------------------- solo

func _reset_roster_solo() -> void:
	roster = {1: _fresh_entry(local_name, 0, 0)}


func _fresh_entry(p_name: String, color_idx: int, spawn_idx: int) -> Dictionary:
	return {"name": p_name, "color": color_idx, "spawn": spawn_idx, "hp": 100, "alive": true}


func _my_id() -> int:
	if mode == Mode.SOLO or mode == Mode.CONNECTING:
		return 1
	return multiplayer.get_unique_id()


func local_spawn_point() -> Vector3:
	var entry: Dictionary = roster.get(_my_id(), {})
	if entry.is_empty():
		return SPAWN_POINTS[0]
	return SPAWN_POINTS[int(entry.get("spawn", 0)) % SPAWN_POINTS.size()]


func get_player_node(peer_id: int) -> Node:
	for child in _players_root.get_children():
		if int(child.get("peer_id")) == peer_id:
			return child
	return null


func get_local_player() -> Node:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group("local_player")


# ------------------------------------------------------------ lifecycle

func host_room(p_name: String, fixed_code: String = "") -> void:
	if mode != Mode.SOLO:
		return
	local_name = _sanitize_name(p_name)
	_pending_role = "host"
	_pending_code = fixed_code.to_upper() if fixed_code != "" else _generate_code()
	_host_attempts = 0
	_connect()


func join_room(code: String, p_name: String) -> void:
	if mode != Mode.SOLO:
		return
	local_name = _sanitize_name(p_name)
	_pending_role = "join"
	_pending_code = code.strip_edges().to_upper()
	if _pending_code.length() < 4:
		status_message.emit("Enter the 4-letter room code first.", true)
		return
	_connect()


func leave_session() -> void:
	if mode == Mode.SOLO:
		return
	if mode == Mode.CONNECTING:
		_cleanup_to_solo("Cancelled. Solo play with bots.", false)
		return
	_cleanup_to_solo("Left the room. Solo play with bots.", false)


func _connect() -> void:
	mode = Mode.CONNECTING
	_peer = RelayPeer.new()
	_peer.set("connect_timeout", connect_timeout)
	_peer.relay_connected.connect(_on_connected)
	_peer.relay_failed.connect(_on_connect_failed)
	_peer.relay_server_gone.connect(_on_server_disconnected)
	var url := relay_base + _pending_code + "?role=" + _pending_role
	if _pending_role == "host":
		status_message.emit("Hosting: connecting to the relay...", false)
	else:
		status_message.emit("Joining room %s: connecting to the relay..." % _pending_code, false)
	session_changed.emit()
	# Start the socket BEFORE handing the peer to SceneMultiplayer:
	# it rejects peers whose status is still DISCONNECTED.
	if _peer.connect_to_room(url, tls_options) != OK:
		_on_connect_failed()
		return
	multiplayer.multiplayer_peer = _peer


func _on_connected() -> void:
	room_code = _pending_code
	_clear_players()
	if _pending_role == "host":
		mode = Mode.HOST
		roster = {1: _fresh_entry(local_name, 0, 0)}
		_reconcile_players()
		_bots.call("start_simulated") # host simulates the bots
		_refresh_hud()
		status_message.emit("Hosting room %s — share the code!" % room_code, false)
		_hud_message("Room %s — share the code!" % room_code)
	else:
		mode = Mode.CLIENT
		roster = {}
		_bots.call("start_puppets") # host's bots arrive via bot_state
		rpc_id(1, "register_name", local_name, GAME_VERSION)
		# Insurance: SceneMultiplayer can drop the first packet from a
		# freshly joined peer; register_name is idempotent on the host.
		_register_resend_timer = 1.0
		status_message.emit("Connected — joining room %s..." % room_code, false)
	session_changed.emit()


func _on_connect_failed() -> void:
	var msg := _peer.last_error if _peer != null else ""
	if msg == "":
		msg = "Could not reach the relay. Check your internet/WiFi and try again."
	# Host code collision: quietly roll a new code and retry.
	if _pending_role == "host" and msg.contains("already taken") and _host_attempts < 5:
		_host_attempts += 1
		_pending_code = _generate_code()
		multiplayer.multiplayer_peer = null
		_peer = null
		_connect()
		return
	_cleanup_to_solo(msg, true)


func _on_server_disconnected() -> void:
	if mode == Mode.SOLO:
		return
	_cleanup_to_solo("The host left — back to solo play with bots.", true)


func _cleanup_to_solo(msg: String, is_error: bool) -> void:
	multiplayer.multiplayer_peer = null
	_peer = null
	mode = Mode.SOLO
	room_code = ""
	_respawn_timers.clear()
	_clear_players()
	_reset_roster_solo()
	_reconcile_players()
	_bots.call("start_simulated")
	_refresh_hud()
	if msg != "":
		status_message.emit(msg, is_error)
		_hud_message(msg)
	session_changed.emit()


func _generate_code() -> String:
	var code := ""
	for i in 4:
		code += CODE_ALPHABET[randi() % CODE_ALPHABET.length()]
	return code


func _sanitize_name(p_name: String) -> String:
	var clean := p_name.strip_edges().left(16)
	return clean if clean != "" else "Player"


# ------------------------------------------------------- roster (host)

func _on_peer_connected(id: int) -> void:
	if mode != Mode.HOST:
		return
	roster[id] = _fresh_entry("Joining...", _free_color_index(), _free_spawn_index())
	_broadcast_roster()
	_roster_resend_timer = 1.0 # same first-packet insurance as above


func _on_peer_disconnected(id: int) -> void:
	if mode != Mode.HOST or not roster.has(id):
		return
	var gone_name := String(roster[id].get("name", "Player"))
	roster.erase(id)
	_respawn_timers.erase(id)
	_broadcast_roster()
	status_message.emit("%s left the room." % gone_name, false)
	_hud_message("%s left" % gone_name)


func _free_color_index() -> int:
	var used := {}
	for pid in roster:
		used[int(roster[pid].get("color", 0))] = true
	for i in PLAYER_COLORS.size():
		if not used.has(i):
			return i
	return roster.size() % PLAYER_COLORS.size()


func _free_spawn_index() -> int:
	var used := {}
	for pid in roster:
		used[int(roster[pid].get("spawn", 0))] = true
	for i in SPAWN_POINTS.size():
		if not used.has(i):
			return i
	return roster.size() % SPAWN_POINTS.size()


func _broadcast_roster() -> void:
	rpc("roster_updated", roster)
	_refresh_hud()
	session_changed.emit()


@rpc("authority", "call_local", "reliable")
func roster_updated(new_roster: Dictionary) -> void:
	roster = new_roster
	_reconcile_players()
	_refresh_hud()
	session_changed.emit()


@rpc("any_peer", "call_remote", "reliable")
func register_name(p_name: String, version: String) -> void:
	if mode != Mode.HOST:
		return
	var sender := multiplayer.get_remote_sender_id()
	if version != GAME_VERSION:
		rpc_id(sender, "join_rejected",
			"Version mismatch — the host is on v%s. Update the game and rejoin." % GAME_VERSION)
		if _peer != null:
			_peer._disconnect_peer(sender)
		return
	var first_time := not roster.has(sender) \
			or String(roster[sender].get("name", "")) == "Joining..."
	if not roster.has(sender):
		roster[sender] = _fresh_entry(_sanitize_name(p_name), _free_color_index(), _free_spawn_index())
	else:
		roster[sender]["name"] = _sanitize_name(p_name)
	_broadcast_roster()
	if first_time:
		status_message.emit("%s joined the room." % roster[sender]["name"], false)
		_hud_message("%s joined!" % roster[sender]["name"])


@rpc("authority", "call_remote", "reliable")
func join_rejected(reason: String) -> void:
	_cleanup_to_solo(reason, true)


# ------------------------------------------------------------ spawning

func _clear_players() -> void:
	for child in _players_root.get_children():
		_players_root.remove_child(child)
		child.queue_free()


func _reconcile_players() -> void:
	var my_id := _my_id()
	for child in _players_root.get_children():
		if not roster.has(int(child.get("peer_id"))):
			_players_root.remove_child(child)
			child.queue_free()
	for pid in roster:
		var entry: Dictionary = roster[pid]
		var node := get_player_node(int(pid))
		if node == null:
			node = PlayerScene.instantiate()
			node.setup(int(pid), int(pid) == my_id, String(entry.get("name", "Player")),
				PLAYER_COLORS[int(entry.get("color", 0)) % PLAYER_COLORS.size()])
			node.name = str(pid)
			_players_root.add_child(node)
			node.global_position = SPAWN_POINTS[int(entry.get("spawn", 0)) % SPAWN_POINTS.size()]
		node.call("set_display_name", String(entry.get("name", "Player")))
		node.call("set_hp", int(entry.get("hp", 100)))
		node.call("set_dead", not bool(entry.get("alive", true)))


# ------------------------------------------------------- sync + combat

func _process(delta: float) -> void:
	if _register_resend_timer > 0.0:
		_register_resend_timer -= delta
		if _register_resend_timer <= 0.0 and mode == Mode.CLIENT:
			rpc_id(1, "register_name", local_name, GAME_VERSION)
	if _roster_resend_timer > 0.0:
		_roster_resend_timer -= delta
		if _roster_resend_timer <= 0.0 and mode == Mode.HOST:
			_broadcast_roster()
	if mode == Mode.HOST or mode == Mode.CLIENT:
		_sync_timer -= delta
		if _sync_timer <= 0.0:
			_sync_timer = SYNC_INTERVAL
			var me := get_local_player()
			if me != null and bool(me.get("alive")):
				rpc("sync_state", me.global_position, me.rotation.y,
					me.call("get_pitch"), bool(me.get("crouching")),
					String(me.get("weapon_id")))
	if mode == Mode.HOST:
		_bot_sync_timer -= delta
		if _bot_sync_timer <= 0.0:
			_bot_sync_timer = BOT_SYNC_INTERVAL
			rpc("bot_state", _bots.call("get_state_array"))
	if (mode == Mode.HOST or mode == Mode.SOLO) and not _respawn_timers.is_empty():
		var done: Array = []
		for pid in _respawn_timers:
			_respawn_timers[pid] = float(_respawn_timers[pid]) - delta
			if float(_respawn_timers[pid]) <= 0.0:
				done.append(pid)
		for pid in done:
			_respawn_timers.erase(pid)
			_respawn_player(int(pid))


@rpc("any_peer", "call_remote", "unreliable")
func sync_state(pos: Vector3, yaw: float, pitch: float, p_crouching: bool,
		p_weapon: String = "ar") -> void:
	var sender := multiplayer.get_remote_sender_id()
	var node := get_player_node(sender)
	if node != null and not bool(node.get("is_local")):
		node.call("set_target_state", pos, yaw, pitch, p_crouching, p_weapon)


## Called by the local weapon when its ray hits another player.
## Damage is the weapon's own number, clamped host-side.
func report_player_hit(victim_id: int, headshot: bool, dmg: int) -> void:
	if mode == Mode.HOST:
		_apply_hit(1, victim_id, dmg)
	elif mode == Mode.CLIENT:
		rpc_id(1, "report_hit_rpc", victim_id, headshot, dmg)


@rpc("any_peer", "call_remote", "reliable")
func report_hit_rpc(victim_id: int, _headshot: bool, dmg: int) -> void:
	if mode != Mode.HOST:
		return
	_apply_hit(multiplayer.get_remote_sender_id(), victim_id, dmg)


func _apply_hit(attacker_id: int, victim_id: int, dmg: int) -> void:
	if not roster.has(attacker_id) or not roster.has(victim_id):
		return
	if attacker_id == victim_id:
		return
	if not bool(roster[attacker_id].get("alive", false)):
		return
	_damage_player(victim_id, clampi(dmg, 1, MAX_GUN_DAMAGE), attacker_id)


## R3 knife on a player. Host computes 65/150 — client only
## reports front/back.
func report_player_melee(victim_id: int, backstab: bool) -> void:
	if mode == Mode.HOST:
		_apply_melee(1, victim_id, backstab)
	elif mode == Mode.CLIENT:
		rpc_id(1, "report_melee_rpc", victim_id, backstab)


@rpc("any_peer", "call_remote", "reliable")
func report_melee_rpc(victim_id: int, backstab: bool) -> void:
	if mode != Mode.HOST:
		return
	_apply_melee(multiplayer.get_remote_sender_id(), victim_id, backstab)


func _apply_melee(attacker_id: int, victim_id: int, backstab: bool) -> void:
	if not roster.has(attacker_id) or not roster.has(victim_id):
		return
	if attacker_id == victim_id:
		return
	if not bool(roster[attacker_id].get("alive", false)):
		return
	_damage_player(victim_id,
		MELEE_DAMAGE_BACK if backstab else MELEE_DAMAGE_FRONT, attacker_id)


## Solo/host authority: damage a player (attacker: peer id, -bot_id,
## or -99 for the pit). Broadcasts in multiplayer, applies directly
## in solo.
func _damage_player(victim_id: int, dmg: int, attacker_id: int) -> void:
	if mode != Mode.SOLO and mode != Mode.HOST:
		return
	if not roster.has(victim_id):
		return
	if not bool(roster[victim_id].get("alive", false)):
		return
	var hp: int = maxi(0, int(roster[victim_id].get("hp", 100)) - dmg)
	roster[victim_id]["hp"] = hp
	if mode == Mode.HOST:
		rpc("player_damaged", victim_id, hp, attacker_id)
	else:
		player_damaged(victim_id, hp, attacker_id)
	if hp <= 0:
		roster[victim_id]["alive"] = false
		_respawn_timers[victim_id] = RESPAWN_TIME
		if mode == Mode.HOST:
			rpc("player_died", victim_id, attacker_id)
			_broadcast_roster()
		else:
			player_died(victim_id, attacker_id)


## Bots manager reports a bot shot a player (solo/host simulation).
func apply_bot_damage_to_player(victim_peer: int, dmg: int, bot_id: int) -> void:
	_damage_player(victim_peer, dmg, -bot_id)


## Local player fell in a pit / off the island: death + respawn.
func local_player_fell() -> void:
	var me := get_local_player()
	if me != null:
		# Park the body at spawn right away so the fall stops;
		# death/respawn events drive HP and visibility.
		me.global_position = local_spawn_point()
		me.velocity = Vector3.ZERO
	if mode == Mode.CLIENT:
		if me != null:
			me.call("set_hp", 0)
			me.call("set_dead", true)
		rpc_id(1, "report_fell_rpc")
	else:
		_damage_player(_my_id(), 9999, -99)


@rpc("any_peer", "call_remote", "reliable")
func report_fell_rpc() -> void:
	if mode != Mode.HOST:
		return
	_damage_player(multiplayer.get_remote_sender_id(), 9999, -99)


@rpc("authority", "call_local", "reliable")
func player_damaged(victim_id: int, hp: int, _attacker_id: int) -> void:
	if roster.has(victim_id):
		roster[victim_id]["hp"] = hp
	var node := get_player_node(victim_id)
	if node != null:
		node.call("set_hp", hp)
		var ch: Node = node.get("character")
		if ch != null:
			ch.call("flash")


func _attacker_name(attacker_id: int) -> String:
	if attacker_id == -99:
		return "the pit"
	if attacker_id < 0:
		return "BOT-%d" % -attacker_id
	return String(roster.get(attacker_id, {}).get("name", "Player"))


@rpc("authority", "call_local", "reliable")
func player_died(victim_id: int, attacker_id: int) -> void:
	if roster.has(victim_id):
		roster[victim_id]["alive"] = false
		roster[victim_id]["hp"] = 0
	var node := get_player_node(victim_id)
	if node != null:
		node.call("set_hp", 0)
		node.call("set_dead", true)
	var victim_name := String(roster.get(victim_id, {}).get("name", "Player"))
	var attacker_name := _attacker_name(attacker_id)
	if victim_id == _my_id():
		if attacker_id == -99:
			_hud_message("Into the pit! Respawning...")
		else:
			_hud_message("Dropped by %s! Respawning..." % attacker_name)
	elif attacker_id == _my_id():
		_hud_message("You dropped %s!" % victim_name)
	else:
		_hud_message("%s dropped %s" % [attacker_name, victim_name])
	session_changed.emit()


func _respawn_player(peer_id: int) -> void:
	if not roster.has(peer_id):
		return
	var spawn_idx := _pick_respawn_index(peer_id)
	roster[peer_id]["spawn"] = spawn_idx
	roster[peer_id]["hp"] = 100
	roster[peer_id]["alive"] = true
	if mode == Mode.HOST:
		rpc("player_respawned", peer_id, SPAWN_POINTS[spawn_idx])
		_broadcast_roster()
	else:
		player_respawned(peer_id, SPAWN_POINTS[spawn_idx])


func _pick_respawn_index(peer_id: int) -> int:
	# Spawn farthest from the nearest living enemy (players + bots).
	var best_idx := 0
	var best_dist := -1.0
	var bot_positions: Array = _bots.call("get_bot_positions")
	for i in SPAWN_POINTS.size():
		var nearest := INF
		for pid in roster:
			if int(pid) == peer_id or not bool(roster[pid].get("alive", false)):
				continue
			var node := get_player_node(int(pid))
			if node != null:
				nearest = minf(nearest, SPAWN_POINTS[i].distance_to(node.global_position))
		for bp in bot_positions:
			nearest = minf(nearest, SPAWN_POINTS[i].distance_to(bp))
		if nearest > best_dist:
			best_dist = nearest
			best_idx = i
	return best_idx


@rpc("authority", "call_local", "reliable")
func player_respawned(peer_id: int, pos: Vector3) -> void:
	if roster.has(peer_id):
		roster[peer_id]["alive"] = true
		roster[peer_id]["hp"] = 100
	var node := get_player_node(peer_id)
	if node != null:
		node.call("respawn_at", pos)
	if peer_id == _my_id():
		_hud_message("Back in the fight!")
	session_changed.emit()


## Called by the local weapon on every shot so other players see the
## tracer (color/width per gun) and impact word.
func notify_shot(from: Vector3, to: Vector3, hit_player: bool,
		weapon_id: String = "ar") -> void:
	if mode == Mode.HOST or mode == Mode.CLIENT:
		rpc("shot_fired", from, to, hit_player, weapon_id)


@rpc("any_peer", "call_remote", "unreliable")
func shot_fired(from: Vector3, to: Vector3, hit_player: bool,
		weapon_id: String = "ar") -> void:
	var style: Array = WeaponFx.tracer_style(weapon_id)
	WeaponFx.spawn_tracer(get_parent(), from, to, style[0], float(style[1]))
	var map: Node = get_parent().get_node_or_null("Map")
	if map != null:
		if hit_player:
			map.call("spawn_word", to, "OW!", Color(1.0, 0.435, 0.38))
		else:
			map.call("spawn_word", to, "PING!", Color(0.4, 0.95, 1.0))


# ------------------------------------------------------------------ bots

## Called by the local weapon when its ray hits a bot.
func report_bot_hit(bot_id: int, headshot: bool, dmg: int) -> void:
	if mode == Mode.CLIENT:
		rpc_id(1, "report_bot_hit_rpc", bot_id, headshot, dmg)
	else:
		_apply_bot_damage(_my_id(), bot_id, clampi(dmg, 1, MAX_GUN_DAMAGE))


@rpc("any_peer", "call_remote", "reliable")
func report_bot_hit_rpc(bot_id: int, _headshot: bool, dmg: int) -> void:
	if mode != Mode.HOST:
		return
	_apply_bot_damage(multiplayer.get_remote_sender_id(), bot_id,
		clampi(dmg, 1, MAX_GUN_DAMAGE))


## R3 knife on a bot (host computes 65/150).
func report_bot_melee(bot_id: int, backstab: bool) -> void:
	var dmg := MELEE_DAMAGE_BACK if backstab else MELEE_DAMAGE_FRONT
	if mode == Mode.CLIENT:
		rpc_id(1, "report_bot_melee_rpc", bot_id, backstab)
	else:
		_apply_bot_damage(_my_id(), bot_id, dmg)


@rpc("any_peer", "call_remote", "reliable")
func report_bot_melee_rpc(bot_id: int, backstab: bool) -> void:
	if mode != Mode.HOST:
		return
	_apply_bot_damage(multiplayer.get_remote_sender_id(), bot_id,
		MELEE_DAMAGE_BACK if backstab else MELEE_DAMAGE_FRONT)


func _apply_bot_damage(attacker_id: int, bot_id: int, dmg: int) -> void:
	if mode != Mode.SOLO and mode != Mode.HOST:
		return
	if roster.has(attacker_id) and not bool(roster[attacker_id].get("alive", false)):
		return
	var result: Array = _bots.call("apply_damage", bot_id, dmg, attacker_id)
	if result.is_empty():
		return
	var hp := int(result[0])
	var alive := bool(result[1])
	if mode == Mode.HOST:
		rpc("bot_damaged", bot_id, hp, attacker_id)
		if not alive:
			rpc("bot_died", bot_id, attacker_id)
	else:
		bot_damaged(bot_id, hp, attacker_id)
		if not alive:
			bot_died(bot_id, attacker_id)


@rpc("authority", "call_remote", "unreliable")
func bot_state(state: Array) -> void:
	_bots.call("apply_state", state)


@rpc("authority", "call_local", "reliable")
func bot_damaged(bot_id: int, hp: int, _attacker_id: int) -> void:
	if mode == Mode.CLIENT:
		_bots.call("apply_bot_damaged", bot_id, hp)


@rpc("authority", "call_local", "reliable")
func bot_died(bot_id: int, attacker_id: int) -> void:
	if mode == Mode.CLIENT:
		_bots.call("apply_bot_damaged", bot_id, 0)
	if attacker_id == _my_id():
		_hud_message("You dropped BOT-%d!" % bot_id)
	elif attacker_id == -99:
		_hud_message("BOT-%d fell in a pit!" % bot_id)


@rpc("authority", "call_local", "reliable")
func bot_respawned(bot_id: int, pos: Vector3) -> void:
	if mode == Mode.CLIENT:
		_bots.call("apply_bot_respawned", bot_id, pos)


@rpc("authority", "call_remote", "unreliable")
func bot_shot_fired(from: Vector3, to: Vector3, hit_player: bool,
		weapon_id: String = "ar") -> void:
	_bots.call("spawn_remote_tracer", from, to, hit_player, weapon_id)


## Bots manager events (solo/host simulation side).
func notify_bot_shot(from: Vector3, to: Vector3, hit_player: bool,
		weapon_id: String = "ar") -> void:
	if mode == Mode.HOST:
		rpc("bot_shot_fired", from, to, hit_player, weapon_id)


func on_bot_respawned(bot_id: int, pos: Vector3) -> void:
	if mode == Mode.HOST:
		rpc("bot_respawned", bot_id, pos)


func on_bot_died(bot_id: int, attacker_id: int) -> void:
	if mode == Mode.HOST:
		rpc("bot_died", bot_id, attacker_id)
	elif mode == Mode.SOLO:
		bot_died(bot_id, attacker_id)



# ------------------------------------------------- weapons / grenades

## Local arsenal switched guns: tell everyone now (sync_state at
## 20 Hz also carries it, this just makes the swap instant).
func notify_weapon_changed(weapon_id: String) -> void:
	if mode == Mode.HOST or mode == Mode.CLIENT:
		rpc("weapon_changed", weapon_id)


@rpc("any_peer", "call_remote", "unreliable")
func weapon_changed(weapon_id: String) -> void:
	var sender := multiplayer.get_remote_sender_id()
	var node := get_player_node(sender)
	if node != null and not bool(node.get("is_local")):
		node.call("set_weapon_visual", weapon_id)


## Local player released the grenade button. Every peer spawns a
## visual copy; the solo/host copy is authoritative for damage.
func throw_grenade(origin: Vector3, vel: Vector3) -> void:
	_spawn_grenade(origin, vel, _my_id())
	if mode == Mode.HOST or mode == Mode.CLIENT:
		rpc("grenade_thrown", origin, vel)


@rpc("any_peer", "call_remote", "reliable")
func grenade_thrown(origin: Vector3, vel: Vector3) -> void:
	_spawn_grenade(origin, vel, multiplayer.get_remote_sender_id())


func _spawn_grenade(origin: Vector3, vel: Vector3, attacker_id: int) -> void:
	var g: Node3D = GrenadeScript.new()
	g.name = "Grenade"
	# Authoritative only where damage lives: solo or host. A
	# client's own grenade still explodes visually there, but the
	# host's copy of the same throw owns the damage.
	var authoritative := mode == Mode.SOLO or mode == Mode.HOST
	g.call("setup", origin, vel, attacker_id, authoritative)
	get_parent().add_child(g)
	g.global_position = origin


## Solo/host: a grenade went off. Gem frag numbers: 115 center
## falling to 35 at the edge of a 5.5m radius, self-damage at
## 0.35x so grenade-jumping survives, plus knockback. Walls
## block the blast (world raycast).
func apply_explosion(center: Vector3, attacker_id: int) -> void:
	if mode != Mode.SOLO and mode != Mode.HOST:
		return
	# Players (including the thrower, at reduced damage).
	for pid in roster:
		if not bool(roster[pid].get("alive", false)):
			continue
		var node := get_player_node(int(pid))
		if node == null:
			continue
		var chest: Vector3 = node.global_position + Vector3(0, 1.0, 0)
		var dist := center.distance_to(chest)
		if dist > EXPLOSION_RADIUS:
			continue
		if not _blast_los(center, chest):
			continue
		var t := clampf(dist / EXPLOSION_RADIUS, 0.0, 1.0)
		var dmg := lerpf(float(EXPLOSION_DAMAGE_CENTER),
			float(EXPLOSION_DAMAGE_EDGE), t)
		if int(pid) == attacker_id:
			dmg *= EXPLOSION_SELF_MULT
		var dir := chest - center
		dir.y = 0.0
		if dir.length() < 0.05:
			dir = Vector3(0, 0, 1)
		var impulse := dir.normalized() * lerpf(16.0, 4.5, t) \
			+ Vector3(0, lerpf(10.5, 3.5, t), 0)
		_damage_player(int(pid), int(round(dmg)), attacker_id)
		if int(pid) == _my_id():
			(node as CharacterBody3D).velocity += impulse
		elif mode == Mode.HOST:
			rpc_id(int(pid), "knockback_rpc", impulse)
	# Bots.
	var results: Array = _bots.call("apply_explosion", center,
		EXPLOSION_RADIUS, EXPLOSION_DAMAGE_CENTER,
		EXPLOSION_DAMAGE_EDGE, attacker_id)
	for r in results:
		var bot_id := int(r[0])
		var hp := int(r[1])
		var alive := bool(r[2])
		if mode == Mode.HOST:
			rpc("bot_damaged", bot_id, hp, attacker_id)
			if not alive:
				rpc("bot_died", bot_id, attacker_id)
		else:
			bot_damaged(bot_id, hp, attacker_id)
			if not alive:
				bot_died(bot_id, attacker_id)


func _blast_los(center: Vector3, chest: Vector3) -> bool:
	# Blocked only if a wall sits clearly between blast and victim
	# (small tolerance so standing against a wall still hurts).
	var space: PhysicsDirectSpaceState3D = \
		get_parent().get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(center, chest, 2)
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return true
	return center.distance_to(hit["position"]) \
		>= center.distance_to(chest) - 0.35


@rpc("authority", "call_remote", "reliable")
func knockback_rpc(impulse: Vector3) -> void:
	var me := get_local_player()
	if me != null and bool(me.get("alive")):
		(me as CharacterBody3D).velocity += impulse


# -------------------------------------------------------------- pickups

## Local player took a pickup (already granted + hidden locally).
## Solo/host own the respawn timer; host broadcasts availability.
func notify_pickup_taken(pickup_id: int) -> void:
	if mode == Mode.CLIENT:
		rpc_id(1, "pickup_taken_rpc", pickup_id)
	else:
		if _pickups != null:
			_pickups.call("start_respawn_timer", pickup_id)
		if mode == Mode.HOST:
			rpc("pickup_state", pickup_id, false)


@rpc("any_peer", "call_remote", "reliable")
func pickup_taken_rpc(pickup_id: int) -> void:
	if mode != Mode.HOST or _pickups == null:
		return
	if bool(_pickups.call("is_available", pickup_id)):
		_pickups.call("set_available", pickup_id, false)
		_pickups.call("start_respawn_timer", pickup_id)
	rpc("pickup_state", pickup_id, false)


## Pickups manager: respawn timer finished (solo/host only run
## timers, so this never fires on a client).
func notify_pickup_respawned(pickup_id: int) -> void:
	if mode == Mode.HOST:
		rpc("pickup_state", pickup_id, true)


@rpc("authority", "call_remote", "reliable")
func pickup_state(pickup_id: int, available: bool) -> void:
	if _pickups != null:
		_pickups.call("set_available", pickup_id, available)


# ----------------------------------------------------------------- hud

func _hud() -> Node:
	return get_parent().get_node_or_null("HUD")


func _hud_message(text: String) -> void:
	var hud := _hud()
	if hud != null:
		hud.call("show_message", text, 3.0)


func _refresh_hud() -> void:
	var hud := _hud()
	if hud == null:
		return
	if mode == Mode.SOLO:
		hud.call("set_room_text", "")
		hud.call("set_online_button_text", "PLAY ONLINE")
	else:
		hud.call("set_room_text", "ROOM %s  •  %dP" % [room_code, roster.size()])
		hud.call("set_online_button_text", "ROOM %s" % room_code)
