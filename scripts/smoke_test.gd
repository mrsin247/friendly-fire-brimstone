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
## v0.6 adds: R3=melee (not fire), trigger calibration state
## machine, ADS toggle + TPS ADS convergence shot, handgun/MG
## damage, melee front/back, grenade hold-arc-release + explosion,
## pickups, touch FIRE slide-off release, sprint speed, remap
## capture + swap + save/load round-trip + reset, stick
## calibration math on synthetic samples. v0.6.1 adds: capture
## candidate from unusual axis 2 / button 17 on synthetic pad
## data, live input table formatting, axis-2-bound SHOOT fires
## + unlatches, shoulder fallback layout + reset.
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
var _flash_seen: bool = false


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
	if _frame >= 20 and _frame <= 27 and _weapon != null:
		var fl: Node = _weapon.get_node_or_null("MuzzleFlash")
		if fl != null and fl.visible:
			_flash_seen = true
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
			# Every joypad binding must accept ANY device. v0.6:
			# R3 is melee (Ben's layout), fire has NO joypad button
			# (RT axis via PadConfig calibration), melee sits on R3.
			var bad_device := 0
			var fire_has_pad_button := false
			var melee_has_r3 := false
			for action in InputMap.get_actions():
				for ev in InputMap.action_get_events(action):
					if ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
						if ev.device != -1:
							bad_device += 1
						if action == "fire" and ev is InputEventJoypadButton:
							fire_has_pad_button = true
						if action == "melee" and ev is InputEventJoypadButton \
								and (ev as InputEventJoypadButton).button_index == JOY_BUTTON_RIGHT_STICK:
							melee_has_r3 = true
			_check(bad_device == 0, "all joypad bindings device=-1 (%d bad)" % bad_device)
			_check(not fire_has_pad_button, "fire has no joypad button (RT axis only)")
			_check(melee_has_r3, "melee bound to R3")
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
			# R3 on a non-zero device id = melee now, NOT fire.
			var r3 := InputEventJoypadButton.new()
			r3.device = 7
			r3.button_index = JOY_BUTTON_RIGHT_STICK
			r3.pressed = true
			Input.parse_input_event(r3)
		18:
			_check(Input.is_action_pressed("melee")
					and not Input.is_action_pressed("fire"),
				"R3 on joypad device 7 presses melee, not fire")
			var r3_up := InputEventJoypadButton.new()
			r3_up.device = 7
			r3_up.button_index = JOY_BUTTON_RIGHT_STICK
			r3_up.pressed = false
			Input.parse_input_event(r3_up)
		30:
			_check(_player.is_on_floor(), "player on floor at %s" % _player.global_position)
			_weapon.call("start_reload")
		20:
			# R3 melee above left a swing timer that gates firing;
			# clear it so this check measures the gun, not the knife.
			_weapon.set("_swing_timer", 0.0)
			(_weapon.get("ammo") as Dictionary)["ar"] = 30
			Input.action_press("fire") # touch FIRE / mouse / RT path
		27:
			_check(_flash_seen, "muzzle flash visible while firing")
		25:
			Input.action_release("fire")
			_check(int((_weapon.get("ammo") as Dictionary)["ar"]) < 30,
				"ammo dropped after firing (now %d)" % int((_weapon.get("ammo") as Dictionary)["ar"]))
		35:
			Input.action_press("move_forward", 1.0)
		42:
			_check(_player.call("get_wish_dir").z < -0.9,
				"touch-stick move_forward wish dir %s" % _player.call("get_wish_dir"))
			Input.action_release("move_forward")
		45:
			# Sticks read raw through PadConfig calibration now;
			# verify the math on synthetic samples (offset center,
			# 0.8 reach): rest -> ~0, full deflection -> ~1.
			var pc_script := load("res://scripts/pad_config.gd")
			var rest_samples: Array = []
			var range_samples: Array = []
			for i in 40:
				rest_samples.append(Vector2(0.10, -0.05)
					+ Vector2(randf_range(-0.02, 0.02), randf_range(-0.02, 0.02)))
			for i in 64:
				var a := TAU * float(i) / 64.0
				range_samples.append(Vector2(0.10, -0.05)
					+ Vector2(cos(a), sin(a)) * 0.8)
			var calib: Dictionary = pc_script.compute_calibration(
				rest_samples, range_samples)
			var at_rest: Vector2 = pc_script.apply_calibration(
				Vector2(0.10, -0.05), calib)
			var at_full: Vector2 = pc_script.apply_calibration(
				Vector2(0.90, -0.05), calib)
			_check(at_rest.length() < 0.05,
				"calibration: rest reads ~0 (%.3f)" % at_rest.length())
			_check(at_full.length() > 0.9,
				"calibration: full deflection reads ~1 (%.3f)" % at_full.length())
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
			(_weapon.get("ammo") as Dictionary)["ar"] = 30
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
			(_weapon.get("ammo") as Dictionary)["ar"] = 30
		248:
			Input.action_press("fire")
		264:
			Input.action_release("fire")
		268:
			_check(not bool(_bot(1).get("alive")), "bot died from shooting")
		275:
			(_weapon.get("ammo") as Dictionary)["ar"] = 30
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
		1840:
			# ---- v0.6 checks. Reset the stage: full HP, bot 1 in
			# front of the player, AI still frozen. The lobby tests
			# above rebuilt the player node; re-fetch it.
			_player = _net.call("get_local_player")
			_weapon = _player.get_node("Head/GunPivot")
			_net.roster[1]["hp"] = 100
			_net.roster[1]["alive"] = true
			_player.call("set_hp", 100)
			_player.call("set_dead", false)
			_weapon.call("switch_to", "ar")
			(_weapon.get("ammo") as Dictionary)["ar"] = 30
			_teleport_player(Vector3(0, 1, 14), 0.0, -0.06)
			_bot(1).call("respawn_at", Vector3(0, 0, 6))
			_bot(1).rotation.y = PI
			# Trigger calibration state machine (PadConfig): rest 0,
			# rest -1, and inverted rest +1 all press + unlatch.
			var pc: Node = _scene.get_node("PadConfig")
			_check(not bool(pc.call("_axis_feed", 0, 5, 0.0, 0.016)),
				"trigger rest 0 learned, not pressed")
			_check(bool(pc.call("_axis_feed", 0, 5, 1.0, 0.016)),
				"trigger pull to 1.0 presses")
			_check(not bool(pc.call("_axis_feed", 0, 5, 0.0, 0.016)),
				"trigger release unlatches")
			_check(not bool(pc.call("_axis_feed", 1, 5, -1.0, 0.016)),
				"trigger rest -1 learned")
			_check(bool(pc.call("_axis_feed", 1, 5, 0.2, 0.016)),
				"rest -1 pad: travel to 0.2 presses")
			_check(not bool(pc.call("_axis_feed", 1, 5, -1.0, 0.016)),
				"rest -1 pad: release unlatches")
			pc.call("_axis_feed", 2, 5, 1.0, 0.8)
			_check(not bool(pc.call("_axis_feed", 2, 5, 1.0, 0.8)),
				"inverted pad: rest +1 learned after hold")
			_check(bool(pc.call("_axis_feed", 2, 5, 0.0, 0.016)),
				"inverted pad: pull toward 0 presses")
			_check(not bool(pc.call("_axis_feed", 2, 5, 1.0, 0.016)),
				"inverted pad: release unlatches")
		1850:
			# ADS toggle + TPS convergence shot (Gem's check: the
			# ray comes from the shared crosshair point in TPS too).
			_player.call("toggle_camera") # TPS
			Input.action_press("ads")
		1868:
			_check(float(_player.get("ads_amount")) > 0.8,
				"ADS amount rises on hold (%.2f)" % float(_player.get("ads_amount")))
			Input.action_press("fire")
		1880:
			Input.action_release("fire")
			Input.action_release("ads")
			_check(int(_bot(1).get("hp")) < 100,
				"TPS+ADS shot hit bot (hp %d)" % int(_bot(1).get("hp")))
		1896:
			_check(float(_player.get("ads_amount")) < 0.2,
				"ADS releases back to hip (%.2f)" % float(_player.get("ads_amount")))
			_player.call("toggle_camera") # FPS
			_bot(1).call("respawn_at", Vector3(0, 0, 6))
			_bot(1).rotation.y = PI
			# Handgun: cycle to it, one semi shot damages.
			_weapon.call("switch_to", "handgun")
		1912:
			_check(String(_weapon.get("current")) == "handgun",
				"switched to handgun")
			Input.action_press("fire")
		1916:
			Input.action_release("fire")
		1922:
			_check(int(_bot(1).get("hp")) <= 72,
				"handgun shot damaged bot (hp %d)" % int(_bot(1).get("hp")))
			# Machine gun via pickup: walk over the MG at (-8,-6).
			_check(not bool((_weapon.get("owned") as Dictionary).get("mg", false)),
				"MG not owned before pickup")
			_teleport_player(Vector3(-8, 1, -6), 0.0, 0.0)
		1942:
			_check(bool((_weapon.get("owned") as Dictionary).get("mg", false)),
				"MG pickup granted the machine gun")
			_check(String(_weapon.get("current")) == "mg",
				"MG auto-drawn on pickup")
			var pickups: Node = _scene.get_node("Pickups")
			_check(not bool(pickups.call("is_available", 0)),
				"MG pickup consumed (respawn pending)")
			_teleport_player(Vector3(0, 1, 14), 0.0, -0.06)
			_bot(1).call("respawn_at", Vector3(0, 0, 6))
			_bot(1).rotation.y = PI
		1962:
			Input.action_press("fire")
		1982:
			Input.action_release("fire")
			_check(int(_bot(1).get("hp")) < 100,
				"MG fire damaged bot (hp %d)" % int(_bot(1).get("hp")))
			_weapon.call("switch_to", "ar")
			# Melee front: 65 damage.
			_bot(1).call("respawn_at", Vector3(0, 0, 11.8))
			_bot(1).rotation.y = PI # facing the player
			_teleport_player(Vector3(0, 1, 14), 0.0, -0.4)
		1990:
			_player.call("try_melee")
			_check(int(_bot(1).get("hp")) == 35,
				"melee front hit 65 dmg (bot hp %d)" % int(_bot(1).get("hp")))
		2040:
			# Melee back: 150, kills. (Cooldown 0.65s = 39 frames.)
			_bot(1).call("respawn_at", Vector3(0, 0, 11.8))
			_bot(1).rotation.y = 0.0 # facing away
			_teleport_player(Vector3(0, 1, 14), 0.0, -0.4)
			_player.call("try_melee")
			_check(not bool(_bot(1).get("alive")),
				"melee backstab 150 killed the bot")
		2050:
			# Grenade: hold shows arc, release throws + consumes.
			_teleport_player(Vector3(0, 1, 14), 0.0, -0.3)
			_check(int(_weapon.get("grenades")) == 2, "carrying 2 grenades")
			Input.action_press("grenade")
		2058:
			_check(bool(_player.get("grenade_aiming")),
				"holding grenade aims (arc state)")
			var dots: Array = _player.get("_arc_dots")
			var any_dot := false
			for d in dots:
				if (d as Node3D).visible:
					any_dot = true
			_check(any_dot, "dotted trajectory arc visible while held")
			Input.action_release("grenade")
		2064:
			_check(int(_weapon.get("grenades")) == 1,
				"release threw the grenade (count %d)" % int(_weapon.get("grenades")))
			_check(_scene.get_node_or_null("Grenade") != null,
				"grenade in flight")
		2210:
			# Bounce arms 1.8s fuse; by now it has exploded.
			var gren: Node = _scene.get_node_or_null("Grenade")
			_check(gren == null,
				"grenade exploded after bounce + fuse")
			# Explosion authority: center blast kills a bot, self
			# damage is reduced (0.35x of 115 = ~40).
			_bot(1).call("respawn_at", Vector3(0, 0, 6))
			_net.call("apply_explosion", Vector3(0, 1, 6), 1)
			_check(not bool(_bot(1).get("alive")),
				"explosion center 115 killed bot")
			_net.roster[1]["hp"] = 100
			_player.call("set_hp", 100)
			_net.call("apply_explosion",
				_player.global_position + Vector3(0, 1, 0), 1)
			var php := int(_player.get("hp"))
			_check(php > 45 and php < 75,
				"explosion self-damage reduced (hp %d)" % php)
			_net.roster[1]["hp"] = 100
			_net.roster[1]["alive"] = true
			_player.call("set_hp", 100)
			_player.call("set_dead", false)
			# Grenade refill pickup at (20,-20).
			_teleport_player(Vector3(20, 1, -20), 0.0, 0.0)
		2230:
			_check(int(_weapon.get("grenades")) == 2,
				"grenade pickup refilled to 2 (count %d)" % int(_weapon.get("grenades")))
			# Sprint: L3/Shift speed ~11 m/s.
			_teleport_player(Vector3(0, 1, -30), PI, 0.0)
			Input.action_press("sprint")
			Input.action_press("move_forward", 1.0)
		2290:
			var hspeed := Vector2(_player.velocity.x, _player.velocity.z).length()
			_check(hspeed > 9.5, "sprint speed %.1f m/s" % hspeed)
			Input.action_release("sprint")
			Input.action_release("move_forward")
			# Touch FIRE slide-off: press on the button, release
			# far away — fire must still unlatch.
			var fire_btn := _find_button(_scene.get_node("TouchControls"), "FIRE")
			if fire_btn != null:
				_push_touch(fire_btn.get_global_rect().get_center(), true)
		2296:
			_check(Input.is_action_pressed("fire"),
				"touch FIRE pressed (slide-off setup)")
			_push_touch(Vector2(60, 60), false) # release far from button
		2302:
			_check(not Input.is_action_pressed("fire"),
				"touch FIRE slide-off release unlatches")
			# ---- Controls screen: remap capture + swap.
			var controls: Node = _scene.get_node("ControlsScreen")
			var pc2: Node = _scene.get_node("PadConfig")
			controls.call("open")
			_check(bool(controls.get("is_open")), "controls screen opens")
			_check(not bool(_player.get("input_enabled")),
				"gameplay input locked while controls open")
			_check(bool(pc2.get("suspended")),
				"pad synthesis suspended while controls open")
			controls.call("_start_capture", "melee")
			var jb := InputEventJoypadButton.new()
			jb.device = 0
			jb.button_index = 3 # Triangle, currently camera
			jb.pressed = true
			controls.call("_input", jb)
			var bindings: Dictionary = pc2.get("bindings")
			_check(int(bindings["melee"].get("index", -1)) == 3,
				"remap capture bound melee to Triangle")
			_check(int(bindings["camera"].get("index", -1)) == 8,
				"conflict swapped camera onto R3")
			var melee_map_ok := false
			for ev in InputMap.action_get_events("melee"):
				if ev is InputEventJoypadButton \
						and (ev as InputEventJoypadButton).button_index == 3:
					melee_map_ok = true
			_check(melee_map_ok, "InputMap rebuilt from bindings")
			# Save/load round-trip on a fresh PadConfig.
			pc2.call("rebind", "jump", {"kind": "button", "index": 5})
			var pc_fresh: Node = load("res://scripts/pad_config.gd").new()
			pc_fresh.call("load_config")
			var fresh_bindings: Dictionary = pc_fresh.get("bindings")
			_check(int(fresh_bindings["jump"].get("index", -1)) == 5,
				"bindings save/load round-trip")
			pc_fresh.free()
			# Reset restores Ben's layout.
			pc2.call("reset_bindings")
			var reset_bindings: Dictionary = pc2.get("bindings")
			_check(int(reset_bindings["melee"].get("index", -1)) == 8
					and int(reset_bindings["jump"].get("index", -1)) == 0
					and String(reset_bindings["shoot"].get("kind", "")) == "axis",
				"reset restores default layout")
			controls.call("close")
			_check(bool(_player.get("input_enabled")),
				"gameplay input restored after controls close")
			_check(not Input.is_action_pressed("fire"),
				"no latched fire after controls close")
		2320:
			# v0.6.1 widened net: capture candidate from an
			# unusual axis (2, normally R-stick X) and an unusual
			# button (17, paddle), on synthetic pad data.
			var pc_script2 := load("res://scripts/pad_config.gd")
			var base := {"axes": {"0:2": 0.0, "0:5": 0.0},
				"buttons": {"0:17": false, "0:0": true}}
			var cand_axis: Dictionary = pc_script2.capture_candidate(
				base, {"axes": {"0:2": 0.9, "0:5": 0.0},
					"buttons": {"0:17": false, "0:0": true}})
			_check(String(cand_axis.get("kind", "")) == "axis"
					and int((cand_axis.get("axes", [0]) as Array)[0]) == 2,
				"capture catches pull on unusual axis 2")
			var cand_btn: Dictionary = pc_script2.capture_candidate(
				base, {"axes": {"0:2": 0.0, "0:5": 0.0},
					"buttons": {"0:17": true, "0:0": true}})
			_check(String(cand_btn.get("kind", "")) == "button"
					and int(cand_btn.get("index", -1)) == 17,
				"capture catches press on unusual button 17")
			var cand_none: Dictionary = pc_script2.capture_candidate(
				base, {"axes": {"0:2": 0.05, "0:5": 0.0},
					"buttons": {"0:17": false, "0:0": true}})
			_check(cand_none.is_empty(),
				"capture ignores baseline-held button + drift")
			# Live table data: formatted lines carry axis values
			# and held buttons from a synthetic snapshot.
			var lines: Array = pc_script2.format_live_lines(
				{3: {"name": "Test Pad",
					"axes": {2: 0.9, 5: -1.0},
					"buttons": {17: true}}})
			var joined := "\n".join(lines)
			_check(joined.contains("axis 2 = +0.90")
					and joined.contains("axis 5 = -1.00")
					and joined.contains("buttons held: 17"),
				"live input table data updates from snapshot")
		2330:
			# Unusual button binds through the real capture path.
			var controls2: Node = _scene.get_node("ControlsScreen")
			var pc3: Node = _scene.get_node("PadConfig")
			controls2.call("open")
			controls2.call("_start_capture", "melee")
			var jb17 := InputEventJoypadButton.new()
			jb17.device = 4
			jb17.button_index = 17
			jb17.pressed = true
			controls2.call("_input", jb17)
			var b3: Dictionary = pc3.get("bindings")
			_check(int(b3["melee"].get("index", -1)) == 17,
				"capture bound melee to unusual button 17")
			controls2.call("close")
			pc3.call("reset_bindings")
		2340:
			# Unusual axis bound to SHOOT actually fires + unlatches.
			var pc4: Node = _scene.get_node("PadConfig")
			pc4.call("rebind", "shoot", {"kind": "axis", "axes": [2]})
			pc4.call("_axis_feed", 0, 2, 0.0, 0.016) # learn rest
			pc4.call("_axis_feed", 0, 2, 1.0, 0.016) # pull
			pc4.call("_update_axis_actions", [0])
			Input.flush_buffered_events()
			_check(bool(pc4.call("is_axis_pressed", "shoot")),
				"axis 2 pull presses SHOOT")
			_check(Input.is_action_pressed("fire"),
				"axis 2 pull fires the fire action")
			pc4.call("_axis_feed", 0, 2, 0.0, 0.016) # release
			pc4.call("_update_axis_actions", [0])
			Input.flush_buffered_events()
			_check(not bool(pc4.call("is_axis_pressed", "shoot"))
					and not Input.is_action_pressed("fire"),
				"axis 2 release unlatches fire")
			# Shoulder fallback layout + reset.
			pc4.call("apply_shoulder_layout")
			var b4: Dictionary = pc4.get("bindings")
			_check(int(b4["shoot"].get("index", -1)) == 10
					and int(b4["ads"].get("index", -1)) == 9
					and int(b4["grenade"].get("index", -1)) == 11
					and int(b4["interact"].get("index", -1)) == 12,
				"shoulder layout: shoot R1, ads L1, grenade/interact d-pad")
			var fire_on_r1 := false
			for ev in InputMap.action_get_events("fire"):
				if ev is InputEventJoypadButton \
						and (ev as InputEventJoypadButton).button_index == 10:
					fire_on_r1 = true
			_check(fire_on_r1, "shoulder layout puts fire on R1 in InputMap")
			pc4.call("reset_bindings")
			var b5: Dictionary = pc4.get("bindings")
			_check(String(b5["shoot"].get("kind", "")) == "axis",
				"reset after shoulder layout restores trigger SHOOT")
	if _frame >= 2450 and not _done:
		_done = true
		if _failures.is_empty():
			print("[smoke] PASS — all checks green")
			quit(0)
		else:
			print("[smoke] FAIL — ", _failures.size(), " check(s): ", _failures)
			quit(1)
	return false
