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
## surfacing. v0.4.1 adds: InputMap joypad-device audit, simulated
## screen touches on the FIRE and HOST ROOM buttons, and gamepad
## A-activate / B-close in the lobby on a non-zero device id.
## Prints [smoke] PASS/FAIL, quits 0/1.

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
var _status_history: Array[String] = []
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


func _find_button(node: Node, text: String) -> Button:
	if node is Button and (node as Button).text == text:
		return node as Button
	for child in node.get_children():
		var found := _find_button(child, text)
		if found != null:
			return found
	return null


func _push_touch(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.position = pos
	ev.pressed = pressed
	root.push_input(ev, true) # local coords: headless window is 64x64, viewport stretched


func _push_pad_button(device: int, button: int, pressed: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = device
	ev.button_index = button
	ev.pressed = pressed
	root.push_input(ev, true) # local coords: headless window is 64x64, viewport stretched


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
				_last_status_error = is_error
				_status_history.append(text))
			_check(_player != null, "solo player spawned")
			_check(int(_bots.call("get_bot_count")) == 5,
				"5 bots spawned (got %d)" % int(_bots.call("get_bot_count")))
			var map := _scene.get_node("Map")
			_check((map.get("waypoints") as Array).size() > 60,
				"waypoint graph built (%d nodes)" % (map.get("waypoints") as Array).size())
			for i in range(1, 6):
				_bot_start[i] = _bot(i).global_position
			# v0.5: roster models — player is Brick, bots mix
			# Mags (odd) and Brick (even), each with limb pivots.
			var pchar: Node = _player.get("character")
			_check(pchar != null and String(pchar.get("kind")) == "brick",
				"local player model is Brick")
			_check(pchar != null and pchar.get_node_or_null("Root/Torso/ArmR/Rifle") != null,
				"Brick holds a rifle")
			var kinds_ok := true
			for i in range(1, 6):
				var bchar: Node = _bot(i).get("_character")
				var want := "mags" if i % 2 == 1 else "brick"
				if bchar == null or String(bchar.get("kind")) != want:
					kinds_ok = false
			_check(kinds_ok, "bots wear Mags/Brick models in a mix")
		8:
			# v0.4.1: every joypad binding must accept ANY device,
			# and fire must have the R3 button fallback beside RT.
			var bad_device := 0
			var fire_has_r3 := false
			for action in InputMap.get_actions():
				for ev in InputMap.action_get_events(action):
					if ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
						if ev.device != -1:
							bad_device += 1
						if action == "fire" and ev is InputEventJoypadButton \
								and (ev as InputEventJoypadButton).button_index == JOY_BUTTON_RIGHT_STICK:
							fire_has_r3 = true
			_check(bad_device == 0, "all joypad bindings device=-1 (%d bad)" % bad_device)
			_check(fire_has_r3, "fire has R3 button fallback")
			# Force-build the touch layer (headless has no touchscreen).
			var touch := _scene.get_node("TouchControls")
			touch.set("_is_touch", true)
			touch.call("_build")
			touch.call("set_active", true)
		10:
			var fire_btn := _find_button(_scene.get_node("TouchControls"), "FIRE")
			_check(fire_btn != null, "touch FIRE button exists")
			if fire_btn != null:
				_push_touch(fire_btn.get_global_rect().get_center(), true)
		13:
			_check(Input.is_action_pressed("fire"),
				"simulated touch on FIRE presses fire action")
			var fire_btn2 := _find_button(_scene.get_node("TouchControls"), "FIRE")
			if fire_btn2 != null:
				_push_touch(fire_btn2.get_global_rect().get_center(), false)
		16:
			_check(not Input.is_action_pressed("fire"),
				"releasing touch FIRE releases fire action")
			# R3 on a non-zero device id must fire too.
			var r3 := InputEventJoypadButton.new()
			r3.device = 7
			r3.button_index = JOY_BUTTON_RIGHT_STICK
			r3.pressed = true
			Input.parse_input_event(r3)
		18:
			_check(Input.is_action_pressed("fire"),
				"R3 on joypad device 7 presses fire action")
			var r3_up := InputEventJoypadButton.new()
			r3_up.device = 7
			r3_up.button_index = JOY_BUTTON_RIGHT_STICK
			r3_up.pressed = false
			Input.parse_input_event(r3_up)
		30:
			_check(_player.is_on_floor(), "player on floor at %s" % _player.global_position)
			_weapon.call("start_reload")
		20:
			Input.action_press("fire") # touch FIRE / mouse / RT path
		24:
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
		1760:
			# Simulated touch on HOST ROOM: point at an unroutable
			# address with a long timeout so CONNECTING persists
			# long enough to assert, then CANCEL returns to solo.
			_net.set("relay_base", "wss://10.255.255.1:9/room/")
			_net.set("connect_timeout", 30.0)
			_status_history.clear()
			_scene.get_node("Lobby").call("open")
		1772:
			var host_btn := _find_button(_scene.get_node("Lobby"), "HOST ROOM")
			_check(host_btn != null and host_btn.is_visible_in_tree(),
				"lobby HOST ROOM button visible")
			if host_btn != null:
				_push_touch(host_btn.get_global_rect().get_center(), true)
		1774:
			var host_btn2 := _find_button(_scene.get_node("Lobby"), "HOST ROOM")
			if host_btn2 != null:
				_push_touch(host_btn2.get_global_rect().get_center(), false)
		1778:
			_check(int(_net.get("mode")) == 1 or _status_history.any(
					func(t: String) -> bool: return t.contains("Hosting")),
				"touch HOST ROOM initiates hosting (mode=%d, status=%s)" % [
					int(_net.get("mode")), _status_history])
			var cancel_btn := _find_button(_scene.get_node("Lobby"), "CANCEL")
			if cancel_btn != null:
				_push_touch(cancel_btn.get_global_rect().get_center(), true)
		1782:
			var cancel_btn2 := _find_button(_scene.get_node("Lobby"), "CANCEL")
			if cancel_btn2 != null:
				_push_touch(cancel_btn2.get_global_rect().get_center(), false)
		1788:
			_check(int(_net.get("mode")) == 0,
				"touch CANCEL returns to solo (mode=%d)" % int(_net.get("mode")))
			_scene.get_node("Lobby").call("close")
		1796:
			# Gamepad: A activates focused HOST (device 3), B closes.
			_status_history.clear()
			_scene.get_node("Lobby").call("open")
		1808:
			_push_pad_button(3, JOY_BUTTON_A, true)
		1810:
			_push_pad_button(3, JOY_BUTTON_A, false)
		1814:
			_check(int(_net.get("mode")) == 1 or _status_history.any(
					func(t: String) -> bool: return t.contains("Hosting")),
				"gamepad A on HOST initiates hosting (mode=%d, status=%s)" % [
					int(_net.get("mode")), _status_history])
			var cancel_btn3 := _find_button(_scene.get_node("Lobby"), "CANCEL")
			if cancel_btn3 != null:
				_push_touch(cancel_btn3.get_global_rect().get_center(), true)
		1818:
			var cancel_btn4 := _find_button(_scene.get_node("Lobby"), "CANCEL")
			if cancel_btn4 != null:
				_push_touch(cancel_btn4.get_global_rect().get_center(), false)
		1824:
			_check(int(_net.get("mode")) == 0,
				"cancel after gamepad host returns to solo (mode=%d)" % int(_net.get("mode")))
			_push_pad_button(3, JOY_BUTTON_B, true)
		1828:
			_push_pad_button(3, JOY_BUTTON_B, false)
			_check(not _scene.get_node("Lobby").visible,
				"gamepad B closes the lobby")
			var hud := _scene.get_node("HUD")
			var dbg: Label = hud.get("_debug_label")
			_check(dbg != null and dbg.text.contains("INPUT") and dbg.text.contains("FIRE"),
				"input debug readout live: '%s'" % (dbg.text if dbg != null else "missing"))
	if _frame >= 1860 and not _done:
		_done = true
		if _failures.is_empty():
			print("[smoke] PASS — all checks green")
			quit(0)
		else:
			print("[smoke] FAIL — ", _failures.size(), " check(s): ", _failures)
			quit(1)
	return false
