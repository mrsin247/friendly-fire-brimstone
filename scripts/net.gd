extends Node
## Friendly Fire & Brimstone — multiplayer session manager (v0.3).
##
## Rooms + join codes over the Cloudflare relay (relay/worker.js).
## The room creator is Godot peer 1 (host); joiners are clients.
## Host owns the roster, HP, death, and respawn. Movement is
## client-authoritative (each player syncs its own transform at
## 20 Hz, remote copies lerp to it) — right-sized for friends with
## a room code; a modified client could cheat, and that is an
## accepted v0.3 tradeoff. Firebase profiles/XP/friends come later.
##
## Boot state is SOLO, exactly like v0.2: one local player, no
## network. Hosting/joining swaps the solo player for the room's
## roster; leaving (or the host leaving) swaps back to solo.
##
## RPC surface (all on this node, same path on every peer):
##   register_name   client -> host   (any_peer, reliable)
##   report_hit_rpc  client -> host   (any_peer, reliable)
##   sync_state      player -> all    (any_peer, unreliable)
##   shot_fired      player -> all    (any_peer, unreliable)
##   roster_updated  host -> all      (authority, call_local)
##   player_damaged  host -> all      (authority, call_local)
##   player_died     host -> all      (authority, call_local)
##   player_respawned host -> all     (authority, call_local)
##   join_rejected   host -> client   (authority, reliable)

const RelayPeer := preload("res://scripts/relay_peer.gd")
const PlayerScene := preload("res://player.tscn")

const RELAY_BASE := "wss://friendly-fire-relay.benmiller8291.workers.dev/room/"

## Overridable for headless tests (e.g. a local tunnel in the build VM,
## whose egress proxy Godot cannot use directly). Production uses the
## defaults: the deployed relay over wss with standard TLS.
var relay_base: String = RELAY_BASE
var tls_options: TLSOptions = null
const GAME_VERSION := "0.3"
const MAX_PLAYERS := 8
const SYNC_INTERVAL := 0.05 # 20 Hz transform sync
const RESPAWN_TIME := 3.0
const DAMAGE_BODY := 24 # Gem's assault-rifle body damage
const DAMAGE_HEAD := 38 # Gem's assault-rifle headshot damage
const CODE_ALPHABET := "ABCDEFGHJKMNPQRSTUVWXYZ23456789" # no 0/O/1/I/L

# Spawn points on the cross roads around the cul-de-sac, clear of
# houses. Index 0 is the v0.2 solo spawn.
const SPAWN_POINTS: Array[Vector3] = [
	Vector3(0, 2, 14), Vector3(0, 2, -14),
	Vector3(14, 2, 0), Vector3(-14, 2, 0),
	Vector3(0, 2, 44), Vector3(0, 2, -44),
	Vector3(44, 2, 0), Vector3(-44, 2, 0),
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
signal status_message(text: String)

var mode: int = Mode.SOLO
var room_code: String = ""
var local_name: String = "Player"
var roster: Dictionary = {} # peer_id -> {name, color, spawn, hp, alive}

var _peer: RelayPeer = null
var _pending_role: String = ""
var _pending_code: String = ""
var _host_attempts: int = 0
var _sync_timer: float = 0.0
var _register_resend_timer: float = -1.0
var _roster_resend_timer: float = -1.0
var _respawn_timers: Dictionary = {} # host only: peer_id -> seconds left

@onready var _players_root: Node3D = get_parent().get_node("Players")


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	_reset_roster_solo()
	_reconcile_players()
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
		status_message.emit("Enter the 4-letter room code first.")
		return
	_connect()


func leave_session() -> void:
	if mode == Mode.SOLO:
		return
	_cleanup_to_solo("Left the room. Solo play.")


func _connect() -> void:
	mode = Mode.CONNECTING
	_peer = RelayPeer.new()
	_peer.relay_connected.connect(_on_connected)
	_peer.relay_failed.connect(_on_connect_failed)
	_peer.relay_server_gone.connect(_on_server_disconnected)
	var url := relay_base + _pending_code + "?role=" + _pending_role
	status_message.emit("Connecting...")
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
		_refresh_hud()
		status_message.emit("Hosting room %s — share the code!" % room_code)
		_hud_message("Room %s — share the code!" % room_code)
	else:
		mode = Mode.CLIENT
		roster = {}
		rpc_id(1, "register_name", local_name, GAME_VERSION)
		# Insurance: SceneMultiplayer can drop the first packet from a
		# freshly joined peer; register_name is idempotent on the host.
		_register_resend_timer = 1.0
		status_message.emit("Connected — joining room %s..." % room_code)
	session_changed.emit()


func _on_connect_failed() -> void:
	var msg := _peer.last_error if _peer != null else "Connection failed."
	# Host code collision: quietly roll a new code and retry.
	if _pending_role == "host" and msg.contains("already taken") and _host_attempts < 5:
		_host_attempts += 1
		_pending_code = _generate_code()
		multiplayer.multiplayer_peer = null
		_peer = null
		_connect()
		return
	_cleanup_to_solo(msg)


func _on_server_disconnected() -> void:
	if mode == Mode.SOLO:
		return
	_cleanup_to_solo("The host left — back to solo play.")


func _cleanup_to_solo(msg: String) -> void:
	multiplayer.multiplayer_peer = null
	_peer = null
	mode = Mode.SOLO
	room_code = ""
	_respawn_timers.clear()
	_clear_players()
	_reset_roster_solo()
	_reconcile_players()
	_refresh_hud()
	if msg != "":
		status_message.emit(msg)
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
	status_message.emit("%s left the room." % gone_name)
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
		status_message.emit("%s joined the room." % roster[sender]["name"])
		_hud_message("%s joined!" % roster[sender]["name"])


@rpc("authority", "call_remote", "reliable")
func join_rejected(reason: String) -> void:
	_cleanup_to_solo(reason)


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
					me.call("get_pitch"), bool(me.get("crouching")))
	if mode == Mode.HOST and not _respawn_timers.is_empty():
		var done: Array = []
		for pid in _respawn_timers:
			_respawn_timers[pid] = float(_respawn_timers[pid]) - delta
			if float(_respawn_timers[pid]) <= 0.0:
				done.append(pid)
		for pid in done:
			_respawn_timers.erase(pid)
			_respawn_player(int(pid))


@rpc("any_peer", "call_remote", "unreliable")
func sync_state(pos: Vector3, yaw: float, pitch: float, p_crouching: bool) -> void:
	var sender := multiplayer.get_remote_sender_id()
	var node := get_player_node(sender)
	if node != null and not bool(node.get("is_local")):
		node.call("set_target_state", pos, yaw, pitch, p_crouching)


## Called by the local weapon when its ray hits another player.
func report_player_hit(victim_id: int, headshot: bool) -> void:
	if mode == Mode.HOST:
		_apply_hit(1, victim_id, headshot)
	elif mode == Mode.CLIENT:
		rpc_id(1, "report_hit_rpc", victim_id, headshot)


@rpc("any_peer", "call_remote", "reliable")
func report_hit_rpc(victim_id: int, headshot: bool) -> void:
	if mode != Mode.HOST:
		return
	_apply_hit(multiplayer.get_remote_sender_id(), victim_id, headshot)


func _apply_hit(attacker_id: int, victim_id: int, headshot: bool) -> void:
	if not roster.has(attacker_id) or not roster.has(victim_id):
		return
	if attacker_id == victim_id:
		return
	if not bool(roster[attacker_id].get("alive", false)):
		return
	if not bool(roster[victim_id].get("alive", false)):
		return
	var dmg := DAMAGE_HEAD if headshot else DAMAGE_BODY
	var hp: int = maxi(0, int(roster[victim_id].get("hp", 100)) - dmg)
	roster[victim_id]["hp"] = hp
	rpc("player_damaged", victim_id, hp, attacker_id)
	if hp <= 0:
		roster[victim_id]["alive"] = false
		_respawn_timers[victim_id] = RESPAWN_TIME
		rpc("player_died", victim_id, attacker_id)
		_broadcast_roster()


@rpc("authority", "call_local", "reliable")
func player_damaged(victim_id: int, hp: int, _attacker_id: int) -> void:
	if roster.has(victim_id):
		roster[victim_id]["hp"] = hp
	var node := get_player_node(victim_id)
	if node != null:
		node.call("set_hp", hp)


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
	var attacker_name := String(roster.get(attacker_id, {}).get("name", "Player"))
	if victim_id == _my_id():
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
	rpc("player_respawned", peer_id, SPAWN_POINTS[spawn_idx])
	_broadcast_roster()


func _pick_respawn_index(peer_id: int) -> int:
	# Spawn farthest from the nearest living enemy.
	var best_idx := 0
	var best_dist := -1.0
	for i in SPAWN_POINTS.size():
		var nearest := INF
		for pid in roster:
			if int(pid) == peer_id or not bool(roster[pid].get("alive", false)):
				continue
			var node := get_player_node(int(pid))
			if node != null:
				nearest = minf(nearest, SPAWN_POINTS[i].distance_to(node.global_position))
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
## tracer and impact word.
func notify_shot(from: Vector3, to: Vector3, hit_player: bool) -> void:
	if mode == Mode.HOST or mode == Mode.CLIENT:
		rpc("shot_fired", from, to, hit_player)


@rpc("any_peer", "call_remote", "unreliable")
func shot_fired(from: Vector3, to: Vector3, hit_player: bool) -> void:
	var me := get_local_player()
	if me != null:
		var gun: Node = me.get_node_or_null("Head/GunPivot")
		if gun != null:
			gun.call("_spawn_tracer", from, to)
	var map: Node = get_parent().get_node_or_null("Map")
	if map != null:
		if hit_player:
			map.call("spawn_word", to, "OW!", Color(1.0, 0.435, 0.38))
		else:
			map.call("spawn_word", to, "PING!", Color(0.4, 0.95, 1.0))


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
