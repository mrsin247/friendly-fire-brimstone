extends MultiplayerPeerExtension
## Friendly Fire & Brimstone — relay multiplayer peer (v0.3).
##
## Why not WebSocketMultiplayerPeer? Its create_server() binds a
## listening port, and a phone behind NAT cannot accept incoming
## connections through a relay. The standard Godot pattern for
## relay-based multiplayer is a MultiplayerPeerExtension wrapping ONE
## WebSocketPeer connection to the relay: the room creator is peer 1
## (Godot "server"), joiners are clients, and the Cloudflare Durable
## Object forwards packets between peers. SceneMultiplayer RPCs work
## unchanged on top of this.
##
## Wire protocol (all frames binary, see relay/worker.js):
##   byte 0 = 0  game packet
##     out: [0][target peer id i32 LE][channel u8][mode u8][payload]
##          target 0 = broadcast to everyone else
##     in:  [0][source peer id i32 LE][channel u8][mode u8][payload]
##   byte 0 = 1  control message, rest is UTF-8 JSON
##     in:  welcome {id, peers} / peer_joined {id} / peer_left {id}
##          / error {message}
##     out: ping (keepalive) / kick {id} (host only)
##
## Transport is TCP (WebSocket), so every transfer mode arrives
## reliable + ordered regardless of the mode byte, which is passed
## through only so _get_packet_mode() reports what the sender asked.

const KEEPALIVE_INTERVAL: float = 20.0
## v0.4: a connect attempt that never completes (no WiFi, DNS/TLS
## hang) must surface a plain-words error instead of spinning
## forever — Ben's HOST ROOM died silently this way on v0.3.
const DEFAULT_CONNECT_TIMEOUT: float = 12.0

# MultiplayerPeer itself only carries peer_connected/peer_disconnected;
# connection lifecycle for the relay handshake is reported on these.
signal relay_connected
signal relay_failed
signal relay_server_gone

var last_error: String = ""
var connect_timeout: float = DEFAULT_CONNECT_TIMEOUT

var _ws: WebSocketPeer = null
var _unique_id: int = 0
var _welcomed: bool = false
var _intentional_close: bool = false
var _terminal_emitted: bool = false # connection_failed / server_disconnected sent once
var _queue: Array = [] # {data: PackedByteArray, peer: int, channel: int, mode: int}
var _last_packet_peer: int = 0
var _last_packet_channel: int = 0
var _last_packet_mode: int = MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _target_peer: int = 0
var _transfer_channel: int = 0
var _transfer_mode: int = MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _refuse_new: bool = false
var _last_ping_msec: int = 0
var _connect_started_msec: int = 0


## Connect to a room on the relay. role is "host" or "join".
## relay_connected fires when the relay's welcome arrives (that
## is when our peer id is known); relay_failed fires with
## last_error set if the relay rejects us or the socket dies first.
func connect_to_room(url: String, tls_options: TLSOptions = null) -> Error:
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 1 << 20
	_ws.outbound_buffer_size = 1 << 20
	_ws.max_queued_packets = 4096
	_connect_started_msec = Time.get_ticks_msec()
	var err := _ws.connect_to_url(url, tls_options)
	if err != OK:
		last_error = "Could not start the connection (error %d). Check your internet/WiFi and try again." % err
	return err


func _send_control(obj: Dictionary) -> void:
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	var json := JSON.stringify(obj).to_utf8_buffer()
	var frame := PackedByteArray()
	frame.resize(1 + json.size())
	frame[0] = 1
	for i in json.size():
		frame[i + 1] = json[i]
	_ws.send(frame, WebSocketPeer.WRITE_MODE_BINARY)


func _handle_control(obj: Dictionary) -> void:
	match String(obj.get("t", "")):
		"welcome":
			_unique_id = int(obj.get("id", 0))
			_welcomed = true
			# Register existing peers with SceneMultiplayer BEFORE
			# relay_connected, so handlers can immediately RPC them
			# (e.g. the client's register_name to peer 1).
			for pid in obj.get("peers", []):
				emit_signal("peer_connected", int(pid))
			emit_signal("relay_connected")
		"peer_joined":
			emit_signal("peer_connected", int(obj.get("id", 0)))
		"peer_left":
			var pid := int(obj.get("id", 0))
			emit_signal("peer_disconnected", pid)
			if pid == 1 and _unique_id != 1:
				_emit_server_disconnected()
		"error":
			last_error = String(obj.get("message", "The relay rejected the connection."))
			if not _terminal_emitted:
				_terminal_emitted = true
				emit_signal("relay_failed")
			_intentional_close = true
			if _ws != null:
				_ws.close()


func _emit_server_disconnected() -> void:
	if _terminal_emitted or _intentional_close:
		return
	_terminal_emitted = true
	emit_signal("relay_server_gone")


func _poll() -> void:
	if _ws == null:
		return
	_ws.poll()
	# Connect timeout: socket stuck CONNECTING (or open with no
	# welcome) past the deadline = plain-words failure, never a
	# silent spin.
	if not _welcomed and not _terminal_emitted and not _intentional_close \
			and _connect_started_msec > 0 \
			and Time.get_ticks_msec() - _connect_started_msec > int(connect_timeout * 1000.0):
		_terminal_emitted = true
		last_error = "Timed out reaching the relay. Check your internet/WiFi and try again."
		_intentional_close = true
		_ws.close()
		emit_signal("relay_failed")
		return
	var state := _ws.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		while _ws.get_available_packet_count() > 0:
			var packet := _ws.get_packet()
			if packet.size() == 0:
				continue
			if packet[0] == 1:
				var parsed: Variant = JSON.parse_string(packet.slice(1).get_string_from_utf8())
				if parsed is Dictionary:
					_handle_control(parsed)
			elif packet[0] == 0 and packet.size() >= 7:
				var source := packet.decode_s32(1)
				_queue.append({
					"data": packet.slice(7),
					"peer": source,
					"channel": packet[5],
					"mode": packet[6],
				})
		var now := Time.get_ticks_msec()
		if now - _last_ping_msec >= int(KEEPALIVE_INTERVAL * 1000.0):
			_last_ping_msec = now
			_send_control({"t": "ping"})
	elif state == WebSocketPeer.STATE_CLOSED:
		if _intentional_close:
			return
		if _welcomed:
			# Socket died mid-session. For a client that means the
			# session is over; the host losing its relay socket also
			# ends the session (room dies with it).
			if _unique_id != 1:
				_emit_server_disconnected()
			elif not _terminal_emitted:
				_terminal_emitted = true
				emit_signal("relay_server_gone")
		elif not _terminal_emitted:
			_terminal_emitted = true
			if last_error == "":
				var reason := _ws.get_close_reason()
				if reason != "":
					last_error = reason
				else:
					last_error = "Could not reach the relay. Check your internet/WiFi and try again."
			emit_signal("relay_failed")


func _put_packet_script(p_buffer: PackedByteArray) -> Error:
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN or not _welcomed:
		return ERR_UNAVAILABLE
	var frame := PackedByteArray()
	frame.resize(7 + p_buffer.size())
	frame[0] = 0
	frame.encode_s32(1, _target_peer)
	frame[5] = _transfer_channel & 0xFF
	frame[6] = _transfer_mode & 0xFF
	for i in p_buffer.size():
		frame[i + 7] = p_buffer[i]
	return _ws.send(frame, WebSocketPeer.WRITE_MODE_BINARY)


func _get_packet_script() -> PackedByteArray:
	if _queue.is_empty():
		return PackedByteArray()
	var item: Dictionary = _queue.pop_front()
	_last_packet_peer = int(item["peer"])
	_last_packet_channel = int(item["channel"])
	_last_packet_mode = int(item["mode"])
	return item["data"]


func _get_available_packet_count() -> int:
	return _queue.size()


func _get_packet_peer() -> int:
	return _last_packet_peer


func _get_packet_channel() -> int:
	return _last_packet_channel


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return _last_packet_mode as MultiplayerPeer.TransferMode


func _get_max_packet_size() -> int:
	return 1 << 20


func _get_unique_id() -> int:
	return _unique_id


func _is_server() -> bool:
	return _unique_id == 1


func _is_server_relay_supported() -> bool:
	# False: clients reach each other directly through the Cloudflare
	# relay, so SceneMultiplayer must not route client->client packets
	# via the host peer.
	return false


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	if _ws == null:
		return MultiplayerPeer.CONNECTION_DISCONNECTED
	match _ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			return MultiplayerPeer.CONNECTION_CONNECTED if _welcomed else MultiplayerPeer.CONNECTION_CONNECTING
		WebSocketPeer.STATE_CONNECTING:
			return MultiplayerPeer.CONNECTION_CONNECTING
		_:
			return MultiplayerPeer.CONNECTION_DISCONNECTED


func _close() -> void:
	_intentional_close = true
	if _ws != null:
		_ws.close()
		_ws = null
	_queue.clear()
	_welcomed = false


func _disconnect_peer(p_peer: int, _p_force: bool = false) -> void:
	# Only the host can remove someone; the relay enforces that too.
	if _is_server():
		_send_control({"t": "kick", "id": p_peer})


func _set_target_peer(p_peer: int) -> void:
	_target_peer = p_peer




func _set_transfer_channel(p_channel: int) -> void:
	_transfer_channel = p_channel


func _get_transfer_channel() -> int:
	return _transfer_channel


func _set_transfer_mode(p_mode: MultiplayerPeer.TransferMode) -> void:
	_transfer_mode = p_mode


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _transfer_mode as MultiplayerPeer.TransferMode


func _set_refuse_new_connections(p_enable: bool) -> void:
	_refuse_new = p_enable


func _is_refusing_new_connections() -> bool:
	return _refuse_new


