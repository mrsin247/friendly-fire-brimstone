extends SceneTree
## Headless smoke test (v0.4: bots + arena).
## Run with:
##   godot --headless -s res://scripts/smoke_test.gd
## Exercises: solo spawn, fire action + muzzle flash, reload,
## touch-stick move, right-stick look, camera toggle, crouch,
## trampoline, storm drain, bots spawn + roam, shooting a bot
## through the touch fire path (HP drops), bot death + respawn,
## tip-over target, player entering a house through a doorway,
## bot pathing through doorways into a house interior, falling
## into a pit (death + respawn), and lobby connect-failure error
## surfacing. Prints [smoke] PASS/FAIL, quits 0/1.

var _frame := 0
var _scene: Node = null
var _net: Node = null
var _bots: Node = null
var _player: Node = null
var _weapon: Node = null
var _done := false
var _failures: Array[String] = []
var _yaw_before: float = 0.0
var _bot_start: Dictionary = {}
var _last_status: String = ""
var _last_status_error: bool = false
var _heal_player: bool = true


func _check(cond: bool, label: String) -> void:
	print("[smoke] ", "ok  " if cond else "FAIL", " ", label)
	if not cond:
		_failures.append(label)


func _initialize() -> void:
	# Headless frames run uncapped and outrun physics; cap at 60 so
	# frame counts below match simulated seconds.
	Engine.max_fps = 60
	var packed := load("res://main.tscn") as PackedScene
	_scene = packed.instantiate()
	root.add_child(_scene)
	print("[smoke] scene loaded")


func _bot(bot_id: int) -> Node:
	return _bots.call("get_bot", bot_id)


func _teleport_player(pos: Vector3, yaw: float, pitch: float) -> void:
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation.y = yaw
	_player.set("_pitch", pitch)
	_player.get_node("Head").rotation.x = pitch


func _process(_delta: float) -> bool:
	_frame += 1
	# Keep the player alive while bots roam free in the early checks.
	if _heal_player and _player != null and _net != null:
		if int(_player.get("hp")) < 100:
			_net.roster[1]["hp"] = 100
			_net.roster[1]["alive"] = true
			_player.call("set_hp", 100)
			_player.call("set_dead", false)
	match _frame:
		5:
			_net = _scene.get_node("Net")
			_bots = _scene.get_node("Bots")
			_player = _net.call("get_local_player")
			_weapon = _player.get_node("Head/GunPivot")
			_net.status_message.connect(func(text: String, is_error: bool) -> void:
				_last_status = text
				_last_status_error = is_error)
			_check(_player != null, "solo player spawned")
			_check(int(_bots.call("get_bot_count")) == 5,
				"5 bots spawned (got %d)" % int(_bots.call("get_bot_count")))
			var map := _scene.get_node("Map")
			_check((map.get("waypoints") as Array).size() > 60,
				"waypoint graph built (%d nodes)" % (map.get("waypoints") as Array).size())
			for i in range(1, 6):
				_bot_start[i] = _bot(i).global_position
		30:
			_check(_player.is_on_floor(), "player on floor at %s" % _player.global_position)
			_weapon.call("start_reload")
		20:
			Input.action_press("fire") # touch FIRE / mouse / RT path
		22:
			var flash: Node = _weapon.get_node_or_null("MuzzleFlash")
			_check(flash != null and flash.visible, "muzzle flash visible while firing")
		25:
			Input.action_release("fire")
			_check(int(_weapon.get("ammo")) < 30,
				"ammo dropped after firing (now %d)" % int(_weapon.get("ammo")))
		35:
			Input.action_press("move_forward", 1.0)
		42:
			_check(_player.call("get_wish_dir").z < -0.9,
				"touch-stick move_forward wish dir %s" % _player.call("get_wish_dir"))
			Input.action_release("move_forward")
		45:
			_yaw_before = _player.rotation.y
			Input.action_press("look_right", 1.0)
		52:
			_check(absf(_player.rotation.y - _yaw_before) > 0.1,
				"right-stick look yaw change %.3f" % (_player.rotation.y - _yaw_before))
			Input.action_release("look_right")
		55:
			_player.call("toggle_camera")
			_check(int(_player.get("camera_mode")) == 1, "camera toggled to TPS")
			_player.call("toggle_camera")
		60:
			_player.call("set_crouch", true)
		65:
			_player.call("set_crouch", false)
		70:
			var tramp := _scene.get_node("Map").get_node_or_null("Trampoline1")
			if tramp != null:
				tramp.call("_on_body_entered", _player)
				_check(absf(_player.velocity.y - 18.5) < 0.01,
					"trampoline bounce vy=%.2f" % _player.velocity.y)
		75:
			var drain := _scene.get_node("Map").get_node_or_null("DrainA1")
			if drain != null and drain.call("can_use"):
				drain.call("teleport_player", _player)
		140:
			_check(_player.global_position.x > 20.0,
				"storm drain exit at paired drain, pos %s" % _player.global_position)
		210:
			var max_moved := 0.0
			for i in range(1, 6):
				max_moved = maxf(max_moved,
					_bot(i).global_position.distance_to(_bot_start[i]))
			_check(max_moved > 2.0, "bots roam (max moved %.1fm)" % max_moved)
			# Freeze AI for deterministic shooting checks.
			_heal_player = false
			_bots.set("ai_enabled", false)
			_net.roster[1]["hp"] = 100
			_net.roster[1]["alive"] = true
			_player.call("set_hp", 100)
			_player.call("set_dead", false)
			_weapon.set("ammo", 30)
			_teleport_player(Vector3(0, 1, 14), 0.0, -0.06)
			_bot(1).call("respawn_at", Vector3(0, 0, 6))
			for i in range(2, 6):
				_bot(i).call("respawn_at", Vector3(70, 0, -44 + i * 4))
		220:
			Input.action_press("fire")
		238:
			Input.action_release("fire")
		242:
			_check(int(_bot(1).get("hp")) < 100,
				"shooting bot via fire action dropped HP to %d" % int(_bot(1).get("hp")))
			if not bool(_bot(1).get("alive")):
				_bot(1).call("respawn_at", Vector3(0, 0, 6))
			_bot(1).set("hp", 10)
			_weapon.set("ammo", 30)
		248:
			Input.action_press("fire")
		264:
			Input.action_release("fire")
		268:
			_check(not bool(_bot(1).get("alive")), "bot died from shooting")
		275:
			_weapon.set("ammo", 30)
			_teleport_player(Vector3(0, 1, -6), 0.0, 0.075)
		282:
			Input.action_press("fire")
		298:
			Input.action_release("fire")
		302:
			var target: Node = null
			for t in get_nodes_in_group("target"):
				if (t as Node3D).global_position.distance_to(Vector3(0, 0, -14)) < 1.0:
					target = t
			_check(target != null and bool(target.get("_down")),
				"tip-over target fell when shot")
		312:
			# Enter house H1 (42,-42) through its front doorway
			# (door at x=39.5, wall z=-37).
			_teleport_player(Vector3(39.5, 1, -32), 0.0, 0.0)
			Input.action_press("move_forward", 1.0)
		432:
			Input.action_release("move_forward")
			var p: Vector3 = _player.global_position
			_check(p.z < -38.0 and p.z > -47.0 and p.x > 36.0 and p.x < 48.0,
				"player entered house interior, pos %s" % p)
		442:
			# Bot pathing: outside H1 -> room B through doorways.
			_bot(2).call("respawn_at", Vector3(39.5, 0, -29))
			var path: Array = _bots.call("find_path",
				Vector3(39.5, 0, -29), Vector3(45.2, 0, -43.5))
			_check(path.size() >= 4, "waypoint path into house (%d points)" % path.size())
			_bot(2).call("follow_path", path)
		540:
			_check(bool(_bot(1).get("alive")) and int(_bot(1).get("hp")) == 100,
				"bot respawned at full HP")
		1060:
			var bp: Vector3 = _bot(2).global_position
			_check(bp.distance_to(Vector3(45.2, 0, -43.5)) < 3.5,
				"bot pathed through doorways to room B, pos %s" % bp)
			# Pit fall: drop the player over pit P4.
			_teleport_player(Vector3(6, 1, 38), 0.0, 0.0)
		1200:
			_check(not bool(_player.get("alive")),
				"pit fall killed the player (hp=%d)" % int(_player.get("hp")))
		1450:
			_check(bool(_player.get("alive")) and int(_player.get("hp")) == 100,
				"player respawned after pit fall, pos %s" % _player.global_position)
			# Lobby error surfacing: unreachable relay must produce
			# a plain-words error and return to solo, never spin.
			_net.set("relay_base", "wss://127.0.0.1:9/room/")
			_net.set("connect_timeout", 2.0)
			_last_status = ""
			_last_status_error = false
			_net.call("host_room", "Smoke")
		1750:
			_check(int(_net.get("mode")) == 0,
				"failed connect returned to solo (mode=%d)" % int(_net.get("mode")))
			_check(_last_status_error and _last_status.contains("relay"),
				"plain-words lobby error surfaced: '%s'" % _last_status)
	if _frame >= 1780 and not _done:
		_done = true
		if _failures.is_empty():
			print("[smoke] PASS — all checks green")
			quit(0)
		else:
			print("[smoke] FAIL — ", _failures.size(), " check(s): ", _failures)
			quit(1)
	return false
