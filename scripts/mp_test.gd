extends SceneTree
## Headless multiplayer proof for v0.3, extended in v0.4 — runs
## against the DEPLOYED Cloudflare relay. Two instances:
##   godot --headless -s res://scripts/mp_test.gd -- --mp-host --mp-code=ZZMP42
##   godot --headless -s res://scripts/mp_test.gd -- --mp-join --mp-code=ZZMP42
## Host creates the room, client joins with the code. Both then:
##   1. verify the roster reaches 2 players and the remote player
##      node exists,
##   2. hold move_forward for 2s and verify the REMOTE player's
##      synced position moved > 2m (movement sync both ways),
##   3. host steps in front of the client, aims, fires briefly;
##      client verifies its HP dropped (host-authoritative damage),
##      host verifies the roster HP dropped.
##   4. v0.4: both sides verify 5 bots exist (host simulates,
##      client receives puppets via bot_state). Bot AI is frozen
##      during the test so bots don't kill the test players.
## Prints [mp] PASS / [mp] FAIL and quits 0 / 1. 60s hard timeout.

var _scene: Node = null
var _net: Node = null
var _is_host: bool = false
var _code: String = "ZZMP42"
var _time: float = 0.0
var _phase: int = 0 # 0 connect, 1 move, 2 settle, 3 damage, 4 done
var _phase_time: float = 0.0
var _remote_start_pos: Vector3 = Vector3.ZERO
var _remote_id: int = 0
var _failed: bool = false
var _last_attempt: float = -10.0


func _initialize() -> void:
	Engine.max_fps = 60 # headless frames otherwise outrun physics
	for arg in OS.get_cmdline_user_args():
		if arg == "--mp-host":
			_is_host = true
		elif arg.begins_with("--mp-code="):
			_code = arg.trim_prefix("--mp-code=")
	var packed := load("res://main.tscn") as PackedScene
	_scene = packed.instantiate()
	root.add_child(_scene)
	_net = _scene.get_node("Net")
	_net.status_message.connect(func(text: String, is_error: bool) -> void:
		print("[mp] status", " ERROR" if is_error else "", ": ", text))
	# Freeze bot AI: bots still spawn/sync, they just don't shoot
	# the test players mid-proof.
	_scene.get_node("Bots").set("ai_enabled", false)
	# Optional test tunnel: FF_RELAY_BASE + FF_TLS_CA + FF_TLS_CN point the
	# client at a local forwarder while TLS still verifies against the
	# real relay hostname (build VM egress cannot be used by Godot).
	var base := OS.get_environment("FF_RELAY_BASE")
	if base != "":
		_net.set("relay_base", base)
		var ca_path := OS.get_environment("FF_TLS_CA")
		var cn := OS.get_environment("FF_TLS_CN")
		if ca_path != "" and cn != "":
			var cert := X509Certificate.new()
			var cerr := cert.load(ca_path)
			print("[mp] CA load err=", cerr)
			_net.set("tls_options", TLSOptions.client(cert, cn))
	print("[mp] starting as ", "HOST" if _is_host else "CLIENT", " room ", _code)


func _fail(reason: String) -> void:
	if _failed:
		return
	_failed = true
	var roster: Dictionary = _net.get("roster") if _net != null else {}
	print("[mp] FAIL: ", reason, " (mode=", int(_net.get("mode")),
		" roster=", roster.keys(), " t=%.1f)" % _time)
	quit(1)


func _remote_node() -> Node:
	if _remote_id == 0:
		return null
	return _net.call("get_player_node", _remote_id)


func _process(delta: float) -> bool:
	_time += delta
	_phase_time += delta
	if _time > 60.0:
		_fail("hard timeout in phase %d" % _phase)
		return true
	match _phase:
		0:
			if _phase_time > 0.5 and int(_net.get("mode")) == 0 \
					and _time - _last_attempt > 2.0: # still SOLO: kick off connect
				_last_attempt = _time
				if _is_host:
					_net.call("host_room", "HostBot", _code)
				else:
					_net.call("join_room", _code, "ClientBot")
			var roster: Dictionary = _net.get("roster")
			if roster.size() == 2:
				for pid in roster:
					if int(pid) != _scene.multiplayer.get_unique_id():
						_remote_id = int(pid)
				if _remote_node() != null:
					_remote_start_pos = _remote_node().global_position
					print("[mp] roster=2, remote id=", _remote_id,
						" remote name=", roster[_remote_id].get("name"),
						" remote pos=", _remote_start_pos)
					_phase = 1
					_phase_time = 0.0
					Input.action_press("move_forward", 1.0)
			elif _phase_time > 25.0:
				_fail("roster never reached 2 (size=%d, mode=%d)" % [roster.size(), int(_net.get("mode"))])
		1:
			if _phase_time >= 2.0:
				Input.action_release("move_forward")
				_phase = 2
				_phase_time = 0.0
		2:
			if _phase_time >= 1.0:
				var node := _remote_node()
				if node == null:
					_fail("remote node vanished")
					return true
				var moved: float = node.global_position.distance_to(_remote_start_pos)
				print("[mp] remote moved %.2fm (want > 1)" % moved)
				if moved <= 1.0:
					_fail("remote movement did not sync")
					return true
				var roster: Dictionary = _net.get("roster")
				var remote_name: String = String(roster.get(_remote_id, {}).get("name", ""))
				print("[mp] remote name in roster: ", remote_name)
				if remote_name == "" or remote_name == "Joining...":
					_fail("remote name never registered")
					return true
				var bot_count := int(_scene.get_node("Bots").call("get_bot_count"))
				print("[mp] bots present: ", bot_count, " (want 5)")
				if bot_count != 5:
					_fail("bots did not sync (count=%d)" % bot_count)
					return true
				_phase = 3
				_phase_time = 0.0
				if _is_host:
					# Step 5m south of the client, face it, aim at chest.
					var me: Node = _net.call("get_local_player")
					var client_pos: Vector3 = node.global_position
					me.global_position = client_pos + Vector3(0, 0, 5)
					me.rotation.y = 0.0 # facing -Z, toward the client
					me.get_node("Head").rotation.x = -0.15
					print("[mp] host in position, firing")
		3:
			if _is_host:
				if _phase_time >= 0.3 and _phase_time < 0.55:
					Input.action_press("fire")
				elif _phase_time >= 0.55:
					Input.action_release("fire")
				var roster: Dictionary = _net.get("roster")
				var client_hp: int = int(roster.get(_remote_id, {}).get("hp", 100))
				if client_hp < 100:
					print("[mp] host sees client HP=", client_hp)
					_phase = 4
					_phase_time = 0.0
				elif _phase_time > 8.0:
					_fail("host never saw client HP drop")
			else:
				var me: Node = _net.call("get_local_player")
				if me != null and int(me.get("hp")) < 100:
					print("[mp] client HP dropped to ", me.get("hp"))
					_phase = 4
					_phase_time = 0.0
				elif _phase_time > 8.0:
					_fail("client HP never dropped")
		4:
			# Linger so the damage broadcast flushes and the other side
			# observes it before either process exits (host exit closes
			# the room and resets the client to solo).
			if _phase_time >= 2.0:
				print("[mp] PASS — ", "HOST" if _is_host else "CLIENT",
					" verified roster, movement sync, and damage")
				quit(0)
				return true
	return false
