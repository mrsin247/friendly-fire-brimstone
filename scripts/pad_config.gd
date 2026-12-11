extends Node
## Friendly Fire & Brimstone — gamepad bindings + calibration.
##
## One place owns everything about Ben's pad:
##  * Bindings: every game action can sit on any joypad button OR
##    any axis. Button bindings are written into the InputMap
##    (keyboard/mouse/touch events are never touched). Axis
##    bindings are polled here with per-pad calibration and
##    turned into synthesized InputEventActions, so the rest of
##    the game just reads Input.is_action_pressed() as always.
##  * Trigger calibration: Android Bluetooth pads report triggers
##    every which way (rest 0, rest -1, inverted rest +1, short
##    travel, unexpected axis numbers, a second device id). Rest
##    is learned per device+axis, press/release thresholds sit
##    relative to rest with hysteresis, and release ALWAYS
##    unlatches — the v0.5 "fire is a toggle" bug.
##  * v0.6.1 widened the net: Ben's R2/L2 registered on NEITHER
##    default spelling (RT 5/7, LT 4/6) though the pad works in
##    a checker and everywhere else. Now EVERY axis (0..11) and
##    button (0..20) on EVERY connected pad is polled every
##    frame, rest is learned for all of them, remap capture
##    catches a pull/press on any of them, and the CONTROLS
##    screen shows a live table of all of it — whatever his pad
##    speaks, it is visible and bindable.
##  * Stick calibration: per-stick center offset, deadzone, and
##    scale from the guided flow in controls_screen.gd, applied
##    to raw stick reads for move/look.
## Everything persists to user://pad_config.cfg and applies at
## startup. Defaults are Ben's layout.

const SAVE_PATH := "user://pad_config.cfg"

# The whole net: poll every axis/button Godot can report, on
# every pad, every frame. Cheap (a few dozen reads) and it
# means no trigger spelling can hide from capture or binding.
const MAX_AXIS := 11
const MAX_BUTTON := 20
# Travel (distance from learned rest) that counts as a press /
# release. Hysteresis gap so a held trigger can't chatter, and
# low enough to catch short-travel triggers.
const PRESS_TRAVEL := 0.32
const RELEASE_TRAVEL := 0.16
# Deviation from capture-start baseline that binds an axis.
const CAPTURE_TRAVEL := 0.32

# Remappable actions: id -> [InputMap action, display name].
const ACTIONS := {
	"shoot": ["fire", "SHOOT"],
	"ads": ["ads", "ADS (aim)"],
	"melee": ["melee", "MELEE"],
	"grenade": ["grenade", "GRENADE"],
	"jump": ["jump", "JUMP"],
	"crouch": ["crouch_toggle", "CROUCH"],
	"reload": ["reload", "RELOAD"],
	"camera": ["camera_toggle", "CAMERA"],
	"sprint": ["sprint", "RUN / SPRINT"],
	"interact": ["interact", "INTERACT / USE"],
	"weapon_prev": ["weapon_prev", "WEAPON PREV"],
	"weapon_next": ["weapon_next", "WEAPON NEXT"],
	"lobby": ["lobby_toggle", "LOBBY"],
}
const ACTION_ORDER: Array = [
	"shoot", "ads", "melee", "grenade", "jump", "crouch", "reload",
	"camera", "sprint", "interact", "weapon_prev", "weapon_next",
	"lobby",
]

# Ben's layout (PlayStation names in comments). Binding =
# {"kind": "button", "index": n} or {"kind": "axis", "axes": [..]}.
# Default triggers listen on BOTH axis spellings pads use
# (RT 5 or 7, LT 4 or 6) until Ben remaps them himself.
static func default_bindings() -> Dictionary:
	return {
		"shoot": {"kind": "axis", "axes": [5, 7]}, # R2 / RT
		"ads": {"kind": "axis", "axes": [4, 6]}, # L2 / LT
		"melee": {"kind": "button", "index": 8}, # R3
		"grenade": {"kind": "button", "index": 10}, # R1 / RB
		"jump": {"kind": "button", "index": 0}, # Cross / A
		"crouch": {"kind": "button", "index": 1}, # Circle / B
		"reload": {"kind": "button", "index": 2}, # Square / X
		"camera": {"kind": "button", "index": 3}, # Triangle / Y
		"sprint": {"kind": "button", "index": 7}, # L3
		"interact": {"kind": "button", "index": 9}, # L1 / LB
		"weapon_prev": {"kind": "button", "index": 13}, # d-pad left
		"weapon_next": {"kind": "button", "index": 14}, # d-pad right
		"lobby": {"kind": "button", "index": 6}, # Start
	}


static func default_calibration() -> Dictionary:
	return {
		"left": {"center": Vector2.ZERO, "scale": Vector2.ONE,
			"deadzone": 0.18},
		"right": {"center": Vector2.ZERO, "scale": Vector2.ONE,
			"deadzone": 0.18},
	}


# Standard-schema names for the diagram / binding labels.
const BUTTON_NAMES := {
	0: "Cross/A", 1: "Circle/B", 2: "Square/X", 3: "Triangle/Y",
	4: "Select/Back", 5: "Home/Guide", 6: "Start",
	7: "L3", 8: "R3", 9: "L1/LB", 10: "R1/RB",
	11: "D-pad Up", 12: "D-pad Down", 13: "D-pad Left",
	14: "D-pad Right", 15: "Share/Misc", 16: "Paddle 1",
	17: "Paddle 2", 18: "Paddle 3", 19: "Paddle 4",
	20: "Touchpad",
}
const AXIS_NAMES := {
	0: "axis 0 (L-stick X)", 1: "axis 1 (L-stick Y)",
	2: "axis 2 (R-stick X)", 3: "axis 3 (R-stick Y)",
	4: "L2/LT axis 4", 5: "R2/RT axis 5", 6: "axis 6",
	7: "axis 7", 8: "axis 8", 9: "axis 9", 10: "axis 10",
	11: "axis 11",
}

var bindings: Dictionary = default_bindings()
var calibration: Dictionary = default_calibration()
var suspended: bool = false # controls screen open: no synthesis

var _axis_state: Dictionary = {} # "device:axis" -> {rest, pressed, high_t}
var _action_axis_pressed: Dictionary = {} # action id -> bool


func _ready() -> void:
	load_config()
	apply_bindings()


# ------------------------------------------------------------ bindings

func binding_label(action_id: String) -> String:
	var b: Dictionary = bindings.get(action_id, {})
	if b.is_empty():
		return "—"
	if String(b.get("kind", "")) == "button":
		var idx := int(b.get("index", -1))
		return String(BUTTON_NAMES.get(idx, "button %d" % idx))
	var axes: Array = b.get("axes", [])
	if axes.size() == 1:
		return String(AXIS_NAMES.get(int(axes[0]),
			"axis %d" % int(axes[0])))
	var names: Array = []
	for a in axes:
		names.append(String(AXIS_NAMES.get(int(a), "axis %d" % int(a))))
	return " / ".join(names)


## Which action (if any) currently owns this exact control.
func action_for_control(control: Dictionary) -> String:
	for action_id in bindings:
		if _controls_equal(bindings[action_id], control):
			return action_id
	return ""


func _controls_equal(a: Dictionary, b: Dictionary) -> bool:
	if String(a.get("kind", "")) != String(b.get("kind", "")):
		return false
	if String(a.get("kind", "")) == "button":
		return int(a.get("index", -1)) == int(b.get("index", -2))
	var aa: Array = a.get("axes", [])
	var bb: Array = b.get("axes", [])
	if aa.size() != bb.size():
		return false
	for x in aa:
		if not bb.has(x):
			return false
	return true


## Bind action to control. If another action owns that control,
## the two SWAP (the other action inherits this one's old
## binding) so nothing is ever left unbound by accident.
## Returns the other action id involved in a swap, or "".
func rebind(action_id: String, control: Dictionary) -> String:
	var other := action_for_control(control)
	var old: Dictionary = bindings[action_id].duplicate(true)
	bindings[action_id] = control.duplicate(true)
	var swapped := ""
	if other != "" and other != action_id:
		bindings[other] = old
		swapped = other
	apply_bindings()
	save_config()
	return swapped


func reset_bindings() -> void:
	bindings = default_bindings()
	apply_bindings()
	save_config()


## Fallback for a pad whose triggers never reach the game at
## all: SHOOT/ADS move to the shoulder buttons (which always
## report), grenade/interact drop to d-pad up/down. One tap in
## CONTROLS; RESET DEFAULTS undoes it.
func apply_shoulder_layout() -> void:
	bindings["shoot"] = {"kind": "button", "index": 10} # R1/RB
	bindings["ads"] = {"kind": "button", "index": 9} # L1/LB hold
	bindings["grenade"] = {"kind": "button", "index": 11} # d-pad up
	bindings["interact"] = {"kind": "button", "index": 12} # d-pad down
	apply_bindings()
	save_config()


## Rewrite the joypad-button events in the InputMap from the
## current bindings. Keyboard/mouse events are left exactly as
## project.godot defines them; touch presses actions directly.
func apply_bindings() -> void:
	for action_id in ACTIONS:
		var input_action: String = ACTIONS[action_id][0]
		if not InputMap.has_action(input_action):
			continue
		for event in InputMap.action_get_events(input_action):
			if event is InputEventJoypadButton:
				InputMap.action_erase_event(input_action, event)
		var b: Dictionary = bindings.get(action_id, {})
		if String(b.get("kind", "")) == "button":
			var ev := InputEventJoypadButton.new()
			ev.device = -1 # any pad slot
			ev.button_index = int(b.get("index", 0))
			InputMap.action_add_event(input_action, ev)
	# Sticks are read raw + calibrated (stick()), so the
	# InputMap joypad-motion events on move/look come out —
	# otherwise the uncalibrated stick would double-drive.
	for stick_action in ["move_forward", "move_back", "move_left",
			"move_right", "look_left", "look_right", "look_up",
			"look_down"]:
		if InputMap.has_action(stick_action):
			for event in InputMap.action_get_events(stick_action):
				if event is InputEventJoypadMotion:
					InputMap.action_erase_event(stick_action, event)
	# Axis-pressed bookkeeping resets with the bindings so a
	# remap mid-press can never latch an action on.
	for action_id in _action_axis_pressed:
		if bool(_action_axis_pressed[action_id]):
			_send_action(action_id, false)
	_action_axis_pressed.clear()


# ------------------------------------------------- axis action polling

func set_suspended(value: bool) -> void:
	suspended = value
	if value:
		# Entering the controls screen: release anything an axis
		# was holding so capture pulls can't shoot the gun.
		for action_id in _action_axis_pressed:
			if bool(_action_axis_pressed[action_id]):
				_send_action(action_id, false)
		_action_axis_pressed.clear()


func is_axis_pressed(action_id: String) -> bool:
	return bool(_action_axis_pressed.get(action_id, false))


## Is the pad itself (button or axis binding) holding this
## action right now? For the HUD debug readout.
func is_pad_pressed(action_id: String) -> bool:
	if is_axis_pressed(action_id):
		return true
	var b: Dictionary = bindings.get(action_id, {})
	if String(b.get("kind", "")) == "button":
		for device in Input.get_connected_joypads():
			if Input.is_joy_button_pressed(device, int(b.get("index", -1))):
				return true
	return false


func _process(delta: float) -> void:
	if suspended:
		return
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		if not _axis_state.is_empty():
			_axis_state.clear()
			for action_id in _action_axis_pressed:
				if bool(_action_axis_pressed[action_id]):
					_send_action(action_id, false)
			_action_axis_pressed.clear()
		return
	# Feed EVERY axis on EVERY pad, not just bound ones: rest is
	# learned everywhere up front, so an axis bound later (or a
	# trigger living on an unexpected axis/device) presses
	# correctly from the first pull.
	for device in pads:
		for axis in range(MAX_AXIS + 1):
			_axis_feed(device, axis,
				Input.get_joy_axis(device, axis), delta)
	_update_axis_actions(pads)


## Recompute axis-bound action states from the per-axis pressed
## flags and synthesize press/release edges. Split out of
## _process so the smoke test can drive it with fed values.
func _update_axis_actions(pads: Array) -> void:
	for action_id in bindings:
		var b: Dictionary = bindings[action_id]
		if String(b.get("kind", "")) != "axis":
			continue
		var pressed := false
		for device in pads:
			for axis in b.get("axes", []):
				if axis_is_pressed(int(device), int(axis)):
					pressed = true
		var was := bool(_action_axis_pressed.get(action_id, false))
		if pressed != was:
			_action_axis_pressed[action_id] = pressed
			_send_action(action_id, pressed)


## Calibrated pressed state for one device+axis (false until
## rest is learned and travel crosses PRESS_TRAVEL).
func axis_is_pressed(device: int, axis: int) -> bool:
	var st: Dictionary = _axis_state.get("%d:%d" % [device, axis], {})
	return bool(st.get("pressed", false))


## Learned rest for one device+axis (999 = not learned yet).
func axis_rest(device: int, axis: int) -> float:
	var st: Dictionary = _axis_state.get("%d:%d" % [device, axis], {})
	return float(st.get("rest", 999.0))


func _send_action(action_id: String, pressed: bool) -> void:
	var input_action: String = ACTIONS[action_id][0]
	var ev := InputEventAction.new()
	ev.action = input_action
	ev.pressed = pressed
	ev.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(ev)


## Calibrated trigger read. Returns the pressed state for this
## device+axis after feeding the newest raw value.
func _axis_feed(device: int, axis: int, value: float,
		delta: float) -> bool:
	var key := "%d:%d" % [device, axis]
	var st: Dictionary = _axis_state.get(key, {})
	if st.is_empty():
		st = {"rest": 999.0, "pressed": false, "high_t": 0.0}
		_axis_state[key] = st
	var rest := float(st["rest"])
	if rest > 900.0:
		# First sighting: learn rest unless it looks like a full
		# press (could be an inverted pad resting at +1 — give it
		# a moment to prove it stays there).
		if value < 0.3:
			st["rest"] = value
			rest = value
		else:
			st["high_t"] = float(st["high_t"]) + delta
			if float(st["high_t"]) > 1.5:
				st["rest"] = 1.0
				rest = 1.0
			else:
				return false # not learned yet; don't fire on a guess
	var pressed := bool(st["pressed"])
	var travel := absf(value - rest)
	if pressed:
		if travel < RELEASE_TRAVEL:
			pressed = false
			st["rest"] = value # rest is wherever it settles
	else:
		if travel > PRESS_TRAVEL:
			pressed = true
	st["pressed"] = pressed
	return pressed


# ------------------------------------------- live table + capture net

## Everything every connected pad is reporting right now:
## {device: {"name": String, "axes": {axis: value},
##           "buttons": {button: bool}}}
## Feeds the CONTROLS live input table — if Ben pulls R2 and
## anything anywhere moves, this is where it shows.
func live_snapshot() -> Dictionary:
	var snap := {}
	for device in Input.get_connected_joypads():
		var axes := {}
		for axis in range(MAX_AXIS + 1):
			axes[axis] = Input.get_joy_axis(device, axis)
		var buttons := {}
		for button in range(MAX_BUTTON + 1):
			buttons[button] = Input.is_joy_button_pressed(device, button)
		var pad_name := Input.get_joy_name(device)
		snap[device] = {
			"name": pad_name if pad_name != "" else "(unnamed pad)",
			"axes": axes, "buttons": buttons,
		}
	return snap


## Flat "dev:axis" / "dev:button" view of a snapshot, the shape
## capture baselines and candidates are compared in.
static func flatten_snapshot(snap: Dictionary) -> Dictionary:
	var axes := {}
	var buttons := {}
	for device in snap:
		var entry: Dictionary = snap[device]
		for axis in entry.get("axes", {}):
			axes["%d:%d" % [int(device), int(axis)]] = \
				float(entry["axes"][axis])
		for button in entry.get("buttons", {}):
			buttons["%d:%d" % [int(device), int(button)]] = \
				bool(entry["buttons"][button])
	return {"axes": axes, "buttons": buttons}


## Remap capture decision, pure + static so the smoke test can
## feed synthetic pads: given flattened baseline (at capture
## start) and current values, return the control to bind —
## the axis with the largest deviation past CAPTURE_TRAVEL, or
## a newly pressed button — or {} for "nothing yet". Buttons
## already held at baseline never count, so the press that
## opened capture can't bind itself.
static func capture_candidate(baseline: Dictionary,
		current: Dictionary) -> Dictionary:
	var best_axis := -1
	var best_dev := CAPTURE_TRAVEL
	var base_axes: Dictionary = baseline.get("axes", {})
	for key in current.get("axes", {}):
		var dev := absf(float(current["axes"][key])
			- float(base_axes.get(key, 0.0)))
		if dev > best_dev:
			best_dev = dev
			best_axis = int(String(key).split(":")[1])
	if best_axis >= 0:
		return {"kind": "axis", "axes": [best_axis]}
	var base_buttons: Dictionary = baseline.get("buttons", {})
	for key in current.get("buttons", {}):
		if bool(current["buttons"][key]) \
				and not bool(base_buttons.get(key, false)):
			return {"kind": "button",
				"index": int(String(key).split(":")[1])}
	return {}


## One text line per axis/button that is doing something, for
## the smoke test and any future text readout of the table.
static func format_live_lines(snap: Dictionary) -> Array:
	var lines: Array = []
	for device in snap:
		var entry: Dictionary = snap[device]
		lines.append("pad #%d %s" % [int(device), String(entry["name"])])
		for axis in range(MAX_AXIS + 1):
			var value := float(entry.get("axes", {}).get(axis, 0.0))
			lines.append("axis %d = %+.2f" % [axis, value])
		var held: Array = []
		for button in range(MAX_BUTTON + 1):
			if bool(entry.get("buttons", {}).get(button, false)):
				held.append(str(button))
		lines.append("buttons held: %s" % (
			", ".join(held) if not held.is_empty() else "none"))
	return lines


# ----------------------------------------------------- stick calibration

## Raw stick (uncorrected) from the pad deflecting most, for the
## calibration screen's live dots. stick: "left" (axes 0/1) or
## "right" (axes 2/3).
func raw_stick(stick: String) -> Vector2:
	var ax := 0 if stick == "left" else 2
	var best := Vector2.ZERO
	for device in Input.get_connected_joypads():
		var v := Vector2(Input.get_joy_axis(device, ax),
			Input.get_joy_axis(device, ax + 1))
		if v.length() > best.length():
			best = v
	return best


## Calibrated stick for gameplay: center removed, scale applied,
## radial deadzone with rescale so full deflection still = 1.
func stick(stick_name: String) -> Vector2:
	return apply_calibration(raw_stick(stick_name),
		calibration.get(stick_name, default_calibration()[stick_name]))


static func apply_calibration(raw: Vector2, calib: Dictionary) -> Vector2:
	var center: Vector2 = calib.get("center", Vector2.ZERO)
	var scale: Vector2 = calib.get("scale", Vector2.ONE)
	var deadzone := float(calib.get("deadzone", 0.18))
	var v := Vector2((raw.x - center.x) * scale.x,
		(raw.y - center.y) * scale.y)
	var len := v.length()
	if len <= deadzone:
		return Vector2.ZERO
	var rescaled := clampf((len - deadzone) / maxf(1.0 - deadzone, 0.01),
		0.0, 1.0)
	return v.normalized() * rescaled


## Guided-flow math: rest samples (sticks untouched) give center
## + noise; circle samples give reach. Pure + static so the
## smoke test can feed synthetic samples.
static func compute_calibration(rest_samples: Array,
		range_samples: Array) -> Dictionary:
	var center := Vector2.ZERO
	if not rest_samples.is_empty():
		for s in rest_samples:
			center += s
		center /= float(rest_samples.size())
	var noise := 0.0
	for s in rest_samples:
		noise = maxf(noise, (s - center).length())
	var deadzone := clampf(noise + 0.06, 0.08, 0.35)
	var reach := Vector2(0.0, 0.0)
	for s in range_samples:
		reach.x = maxf(reach.x, absf(s.x - center.x))
		reach.y = maxf(reach.y, absf(s.y - center.y))
	# A stick that only reaches 0.8 gets scaled up to full; one
	# that reaches past 1 (or was barely moved) keeps scale 1.
	var scale := Vector2(
		1.0 / clampf(reach.x, 0.55, 1.0) if reach.x > 0.3 else 1.0,
		1.0 / clampf(reach.y, 0.55, 1.0) if reach.y > 0.3 else 1.0)
	return {"center": center, "scale": scale, "deadzone": deadzone}


func set_calibration(stick_name: String, calib: Dictionary) -> void:
	calibration[stick_name] = calib
	save_config()


func reset_calibration() -> void:
	calibration = default_calibration()
	save_config()


# ------------------------------------------------------------ persistence

func save_config() -> void:
	var cfg := ConfigFile.new()
	for action_id in bindings:
		cfg.set_value("bindings", action_id, bindings[action_id])
	for stick_name in calibration:
		cfg.set_value("calibration", stick_name, calibration[stick_name])
	cfg.save(SAVE_PATH)


func load_config() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return # first run: defaults stand
	for action_id in ACTIONS:
		var b: Variant = cfg.get_value("bindings", action_id, null)
		if b is Dictionary and not (b as Dictionary).is_empty():
			bindings[action_id] = b
	for stick_name in ["left", "right"]:
		var c: Variant = cfg.get_value("calibration", stick_name, null)
		if c is Dictionary and not (c as Dictionary).is_empty():
			calibration[stick_name] = c
