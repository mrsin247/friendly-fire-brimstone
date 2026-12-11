extends CanvasLayer
## Friendly Fire & Brimstone — CONTROLS screen (v0.6, widened
## in v0.6.1).
##
## Gamepad setup in one place, reachable from the HUD button and
## the lobby:
##  * Detects the connected pad (name/id) and draws a standard-
##    schema diagram with every control labeled by its current
##    action, live stick dots, and live trigger bars.
##  * LIVE INPUT table: every axis (0..11) with live value and
##    bar, every button (0..20) lit while held, for every
##    connected pad. Ben's R2/L2 registered on neither default
##    spelling in v0.6 though the pad works everywhere else —
##    this table shows whatever his pad actually speaks.
##  * FIND MY TRIGGERS: guided "pull R2 now / pull L2 now"
##    capture that binds SHOOT/ADS to whatever axis or button
##    actually moves, on any device.
##  * Remap: pick an action, press any button or pull any
##    trigger (any axis, any pad). Conflicts swap. RESET
##    DEFAULTS restores Ben's layout; SHOULDER LAYOUT is the
##    one-tap fallback if triggers never reach the game.
##    Bindings persist via PadConfig (user://).
##  * Stick calibration: rest capture, then full circles, with
##    live dots; center/deadzone/scale saved via PadConfig.
## Usable by touch tap, mouse, and gamepad (d-pad/stick move,
## Cross/A select, Circle/B back). While open, gameplay input
## is locked and PadConfig synthesis is suspended, so capture
## pulls can never shoot the gun.

const TouchButton := preload("res://scripts/touch_button.gd")
const PadConfigScript := preload("res://scripts/pad_config.gd")

const SHORT_NAMES := {
	"shoot": "SHOOT", "ads": "ADS", "melee": "MELEE",
	"grenade": "GREN", "jump": "JUMP", "crouch": "CRCH",
	"reload": "RLD", "camera": "CAM", "sprint": "RUN",
	"interact": "USE", "weapon_prev": "WPN-",
	"weapon_next": "WPN+", "lobby": "LOBBY",
}
const CAPTURE_TIMEOUT := 10.0
const REST_TIME := 2.5

var is_open: bool = false

var _pad_config: Node = null
var _title_label: Label = null
var _pad_label: Label = null
var _status_label: Label = null
var _diagram: PadDiagram = null
var _live_table: LiveTable = null
var _rows_box: VBoxContainer = null
var _row_buttons: Dictionary = {} # action_id -> Button
var _bottom_box: HBoxContainer = null
var _calib_panel: VBoxContainer = null
var _calib_label: Label = null
var _calib_dots: CalibDots = null
var _calib_start: Button = null
var _calib_done: Button = null
var _calib_cancel: Button = null
var _capture_overlay: ColorRect = null
var _capture_label: Label = null

var _nav_items: Array = [] # Buttons in gamepad-nav order
var _nav_index: int = 0
var _stick_nav_cooldown: float = 0.0

var _capturing: String = "" # action id being rebound
var _capture_time: float = 0.0
var _capture_baseline: Dictionary = {} # flattened live snapshot
var _find_stage: int = 0 # 0 off, 1 finding SHOOT, 2 finding ADS

enum Calib { OFF, INTRO, REST, CIRCLES }
var _calib_state: int = Calib.OFF
var _calib_time: float = 0.0
var _rest_left: Array = []
var _rest_right: Array = []
var _range_left: Array = []
var _range_right: Array = []

var _opened_over_lobby: bool = false


func _ready() -> void:
	visible = false
	layer = 4 # above lobby (3) and touch controls (2)
	_pad_config = get_parent().get_node_or_null("PadConfig")
	_build()
	Input.joy_connection_changed.connect(
		func(_device: int, _connected: bool) -> void: _refresh_pad_label())


# ------------------------------------------------------------------ build

func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _button(text: String, size: int) -> Button:
	var b := TouchButton.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE # we run our own gamepad nav
	b.custom_minimum_size = Vector2(0, 48)
	b.add_theme_font_size_override("font_size", size)
	return b


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.05, 0.92)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)

	var root := VBoxContainer.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)

	_title_label = _label("CONTROLS — GAMEPAD SETUP", 28,
		Color(0.965, 0.886, 0.498))
	root.add_child(_title_label)
	_pad_label = _label("", 18, Color(0.75, 0.95, 0.85))
	root.add_child(_pad_label)

	var middle := HBoxContainer.new()
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	middle.add_theme_constant_override("separation", 20)
	middle.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(middle)

	_diagram = PadDiagram.new()
	_diagram.custom_minimum_size = Vector2(600, 420)
	_diagram.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_diagram.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_diagram.screen = self
	middle.add_child(_diagram)

	# Live input table swaps in over the diagram side.
	_live_table = LiveTable.new()
	_live_table.visible = false
	_live_table.custom_minimum_size = Vector2(600, 420)
	_live_table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_live_table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_live_table.screen = self
	middle.add_child(_live_table)

	_rows_box = VBoxContainer.new()
	_rows_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows_box.add_theme_constant_override("separation", 3)
	_rows_box.custom_minimum_size = Vector2(430, 0)
	middle.add_child(_rows_box)
	if _pad_config != null:
		for action_id in PadConfigScript.ACTION_ORDER:
			var b := _button("", 19)
			b.custom_minimum_size = Vector2(430, 35)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			var aid: String = action_id
			b.pressed.connect(func() -> void: _start_capture(aid))
			_rows_box.add_child(b)
			_row_buttons[action_id] = b

	# Calibration panel swaps in over the diagram side.
	_calib_panel = VBoxContainer.new()
	_calib_panel.visible = false
	_calib_panel.add_theme_constant_override("separation", 10)
	_calib_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	middle.add_child(_calib_panel)
	_calib_label = _label("", 22, Color(0.92, 0.94, 1.0))
	_calib_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_calib_panel.add_child(_calib_label)
	_calib_dots = CalibDots.new()
	_calib_dots.custom_minimum_size = Vector2(600, 300)
	_calib_dots.screen = self
	_calib_panel.add_child(_calib_dots)
	var calib_buttons := HBoxContainer.new()
	calib_buttons.add_theme_constant_override("separation", 10)
	_calib_panel.add_child(calib_buttons)
	_calib_start = _button("START", 24)
	_calib_start.pressed.connect(_calib_begin_rest)
	calib_buttons.add_child(_calib_start)
	_calib_done = _button("DONE", 24)
	_calib_done.pressed.connect(_calib_finish)
	calib_buttons.add_child(_calib_done)
	_calib_cancel = _button("CANCEL", 24)
	_calib_cancel.pressed.connect(_calib_exit)
	calib_buttons.add_child(_calib_cancel)

	_status_label = _label(
		"Tap an action, then press a button or pull a trigger to bind it. "
		+ "D-pad + Cross/A select, Circle/B back.",
		16, Color(0.85, 0.88, 0.95))
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_status_label)

	_bottom_box = HBoxContainer.new()
	_bottom_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bottom_box.add_theme_constant_override("separation", 8)
	root.add_child(_bottom_box)
	var find_b := _button("FIND MY TRIGGERS", 20)
	find_b.pressed.connect(_find_triggers_start)
	_bottom_box.add_child(find_b)
	var live_b := _button("LIVE INPUT", 20)
	live_b.pressed.connect(_toggle_live_table)
	_bottom_box.add_child(live_b)
	var shoulder_b := _button("SHOULDER LAYOUT", 20)
	shoulder_b.pressed.connect(func() -> void:
		if _pad_config != null:
			_pad_config.call("apply_shoulder_layout")
		_refresh_rows()
		_set_status("Shoulder layout on: SHOOT = R1/RB, ADS = L1/LB hold, "
			+ "GRENADE = D-pad Up, INTERACT = D-pad Down. "
			+ "RESET DEFAULTS undoes it."))
	_bottom_box.add_child(shoulder_b)
	var calib_b := _button("CALIBRATE STICKS", 20)
	calib_b.pressed.connect(_calib_enter)
	_bottom_box.add_child(calib_b)
	var reset_b := _button("RESET DEFAULTS", 20)
	reset_b.pressed.connect(func() -> void:
		if _pad_config != null:
			_pad_config.call("reset_bindings")
		_refresh_rows()
		_set_status("Defaults restored — Ben's layout is back."))
	_bottom_box.add_child(reset_b)
	var reset_cal_b := _button("RESET CALIB", 20)
	reset_cal_b.pressed.connect(func() -> void:
		if _pad_config != null:
			_pad_config.call("reset_calibration")
		_set_status("Stick calibration reset."))
	_bottom_box.add_child(reset_cal_b)
	var close_b := _button("CLOSE", 20)
	close_b.pressed.connect(close)
	_bottom_box.add_child(close_b)
	for b in _bottom_box.get_children():
		(b as Button).size_flags_horizontal = Control.SIZE_EXPAND_FILL

	# Capture overlay (topmost): tap / click / Esc cancels.
	_capture_overlay = ColorRect.new()
	_capture_overlay.color = Color(0.02, 0.02, 0.05, 0.78)
	_capture_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_capture_overlay.visible = false
	_capture_overlay.gui_input.connect(_on_capture_overlay_input)
	add_child(_capture_overlay)
	_capture_label = _label("", 34, Color(0.965, 0.886, 0.498))
	_capture_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_capture_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_capture_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_capture_overlay.add_child(_capture_label)

	_refresh_rows()
	_refresh_pad_label()


# ------------------------------------------------------------- open/close

func open() -> void:
	if is_open:
		return
	is_open = true
	visible = true
	var lobby := get_parent().get_node_or_null("Lobby")
	_opened_over_lobby = lobby != null and bool(lobby.get("visible"))
	_set_gameplay_locked(true)
	if _pad_config != null:
		_pad_config.call("set_suspended", true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_refresh_rows()
	_refresh_pad_label()
	_rebuild_nav()
	_set_status("Tap an action, then press a button or pull a trigger "
		+ "to bind it. Triggers not registering? FIND MY TRIGGERS, "
		+ "or LIVE INPUT to see everything your pad sends.")


func close() -> void:
	if not is_open:
		return
	_find_stage = 0
	_cancel_capture()
	if _calib_state != Calib.OFF:
		_calib_exit()
	_live_table.visible = false
	_diagram.visible = true
	is_open = false
	visible = false
	if _pad_config != null:
		_pad_config.call("set_suspended", false)
	# Never hand gameplay a latched action.
	for action in ["fire", "ads", "sprint", "grenade"]:
		Input.action_release(action)
	if not _opened_over_lobby:
		_set_gameplay_locked(false)
		var player := get_tree().get_first_node_in_group("local_player")
		if player != null and not bool(player.call("_is_touch_device")):
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _set_gameplay_locked(locked: bool) -> void:
	var player := get_tree().get_first_node_in_group("local_player")
	if player != null:
		player.set("input_enabled", not locked)
	var touch := get_parent().get_node_or_null("TouchControls")
	if touch != null:
		touch.call("set_active", not locked)


func _set_status(text: String) -> void:
	_status_label.text = text


func _refresh_pad_label() -> void:
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		_pad_label.text = "No gamepad detected — connect one and it will appear here."
	else:
		var device: int = pads[0]
		var pad_name := Input.get_joy_name(device)
		if pad_name == "":
			pad_name = "(unnamed pad)"
		var extra := ""
		if pads.size() > 1:
			extra = "  (+%d more)" % (pads.size() - 1)
		_pad_label.text = "Gamepad: %s  [id %d]%s" % [pad_name, device, extra]


func _refresh_rows() -> void:
	if _pad_config == null:
		return
	for action_id in _row_buttons:
		var display: String = PadConfigScript.ACTIONS[action_id][1]
		var binding: String = _pad_config.call("binding_label", action_id)
		(_row_buttons[action_id] as Button).text = "  %s — %s" % [
			display, binding]
	if _diagram != null:
		_diagram.queue_redraw()


# ---------------------------------------------------------------- capture

## Start capture for an action. Baseline is a flattened live
## snapshot of EVERY axis/button on EVERY pad, so a pull or
## press anywhere — any axis number, any device — can bind.
func _start_capture(action_id: String, prompt: String = "") -> void:
	if _calib_state != Calib.OFF:
		return
	_capturing = action_id
	_capture_time = CAPTURE_TIMEOUT
	_capture_baseline = {}
	if _pad_config != null:
		_capture_baseline = PadConfigScript.flatten_snapshot(
			_pad_config.call("live_snapshot"))
	var display: String = PadConfigScript.ACTIONS[action_id][1]
	if prompt == "":
		prompt = "Press a button or pull a trigger for %s" % display
	_capture_label.text = prompt + "\n\n" \
		+ "(tap screen or Esc to cancel — Circle/B will bind, not cancel)"
	_capture_overlay.visible = true


## Guided trigger hunt: pull R2 binds SHOOT, pull L2 binds ADS,
## to whatever axis/button/device actually moves.
func _find_triggers_start() -> void:
	if _calib_state != Calib.OFF or _capturing != "":
		return
	_find_stage = 1
	_start_capture("shoot",
		"FIND MY TRIGGERS\n\nPull R2 / RT (right trigger) all the way now")


func _toggle_live_table() -> void:
	if _calib_state != Calib.OFF:
		return
	var show_live := not _live_table.visible
	_live_table.visible = show_live
	_diagram.visible = not show_live
	_set_status("LIVE INPUT: every axis and button your pad reports. "
		+ "Pull R2 — whatever moves is what your pad calls it."
		if show_live else
		"Tap an action, then press a button or pull a trigger to bind it.")


func _cancel_capture() -> void:
	_capturing = ""
	_find_stage = 0
	_capture_overlay.visible = false


func _on_capture_overlay_input(event: InputEvent) -> void:
	if _capturing == "":
		return
	if (event is InputEventScreenTouch and event.pressed) \
			or (event is InputEventMouseButton and event.pressed):
		_cancel_capture()
		_set_status("Rebind cancelled.")


func _finish_capture(control: Dictionary) -> void:
	var action_id := _capturing
	var stage := _find_stage
	_cancel_capture()
	var swapped: String = _pad_config.call("rebind", action_id, control)
	_refresh_rows()
	var display: String = PadConfigScript.ACTIONS[action_id][1]
	var binding: String = _pad_config.call("binding_label", action_id)
	if stage == 1:
		# SHOOT found; hunt ADS next with a fresh baseline.
		_find_stage = 2
		_set_status("SHOOT bound to %s. Now the left trigger." % binding)
		_start_capture("ads",
			"FIND MY TRIGGERS\n\nPull L2 / LT (left trigger) all the way now")
		return
	if stage == 2:
		var shoot_binding: String = _pad_config.call(
			"binding_label", "shoot")
		_set_status("Triggers found: SHOOT = %s, ADS = %s. "
			% [shoot_binding, binding]
			+ "Close this screen and pull R2 — it should fire.")
		return
	if swapped != "":
		var other: String = PadConfigScript.ACTIONS[swapped][1]
		_set_status("%s is now %s. %s took the old binding (swap)."
			% [display, binding, other])
	else:
		_set_status("%s is now %s." % [display, binding])


# ------------------------------------------------------------- calibration

func _calib_enter() -> void:
	_calib_state = Calib.INTRO
	_diagram.visible = false
	_live_table.visible = false
	_calib_panel.visible = true
	_calib_start.visible = true
	_calib_done.visible = false
	_calib_label.text = "Stick calibration.\n\n1. Tap START, then leave BOTH sticks " \
		+ "alone for a few seconds (captures center).\n" \
		+ "2. Rotate BOTH sticks in full circles, several times.\n" \
		+ "3. Tap DONE. The dots show exactly what your pad reports."
	_rebuild_nav()


func _calib_begin_rest() -> void:
	_calib_state = Calib.REST
	_calib_time = REST_TIME
	_rest_left.clear()
	_rest_right.clear()
	_range_left.clear()
	_range_right.clear()
	_calib_start.visible = false
	_calib_done.visible = false
	_rebuild_nav()


func _calib_finish() -> void:
	if _calib_state != Calib.CIRCLES:
		return
	var left: Dictionary = _pad_config.call("compute_calibration",
		_rest_left, _range_left)
	var right: Dictionary = _pad_config.call("compute_calibration",
		_rest_right, _range_right)
	_pad_config.call("set_calibration", "left", left)
	_pad_config.call("set_calibration", "right", right)
	_calib_exit()
	_set_status("Calibration saved. Left deadzone %.2f, right deadzone %.2f."
		% [float(left["deadzone"]), float(right["deadzone"])])


func _calib_exit() -> void:
	_calib_state = Calib.OFF
	_calib_panel.visible = false
	_diagram.visible = true
	_rebuild_nav()


# ------------------------------------------------------------ nav + input

func _rebuild_nav() -> void:
	_nav_items.clear()
	if _calib_state != Calib.OFF:
		for b in [_calib_start, _calib_done, _calib_cancel]:
			if (b as Button).visible:
				_nav_items.append(b)
	else:
		for action_id in PadConfigScript.ACTION_ORDER:
			_nav_items.append(_row_buttons[action_id])
		for b in _bottom_box.get_children():
			_nav_items.append(b)
	_nav_index = clampi(_nav_index, 0, maxi(_nav_items.size() - 1, 0))
	_refresh_nav_highlight()


func _refresh_nav_highlight() -> void:
	for i in _nav_items.size():
		var b := _nav_items[i] as Button
		b.modulate = Color(1.35, 1.25, 0.75) if i == _nav_index \
			else Color.WHITE


func _nav_move(step: int) -> void:
	if _nav_items.is_empty():
		return
	_nav_index = wrapi(_nav_index + step, 0, _nav_items.size())
	_refresh_nav_highlight()


func _input(event: InputEvent) -> void:
	if not is_open:
		return
	# The controls screen owns pad input while open; nothing
	# leaks into gameplay or the lobby underneath.
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		get_viewport().set_input_as_handled()
	if _capturing != "":
		if event is InputEventJoypadButton and event.pressed:
			var jb := event as InputEventJoypadButton
			_finish_capture({"kind": "button", "index": jb.button_index})
		elif event is InputEventKey and event.pressed \
				and event.keycode == KEY_ESCAPE:
			_cancel_capture()
			_set_status("Rebind cancelled.")
		return
	if event is InputEventJoypadButton and event.pressed:
		var jb := event as InputEventJoypadButton
		match jb.button_index:
			11: # d-pad up
				_nav_move(-1)
			12: # d-pad down
				_nav_move(1)
			0: # Cross/A select
				if not _nav_items.is_empty():
					(_nav_items[_nav_index] as Button).emit_signal("pressed")
			1: # Circle/B back
				if _calib_state != Calib.OFF:
					_calib_exit()
				else:
					close()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				if _calib_state != Calib.OFF:
					_calib_exit()
				else:
					close()
			KEY_UP:
				_nav_move(-1)
			KEY_DOWN:
				_nav_move(1)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				if not _nav_items.is_empty():
					(_nav_items[_nav_index] as Button).emit_signal("pressed")


func _process(delta: float) -> void:
	if not is_open:
		return
	_refresh_pad_label()
	if _diagram.visible:
		_diagram.queue_redraw() # live stick dots + trigger bars
	if _live_table.visible:
		_live_table.queue_redraw() # every axis/button, live
	if _calib_panel.visible:
		_calib_dots.queue_redraw()
	# Left-stick nav (edge-triggered with cooldown).
	_stick_nav_cooldown = maxf(0.0, _stick_nav_cooldown - delta)
	if _capturing == "" and _stick_nav_cooldown <= 0.0 \
			and _pad_config != null:
		var raw: Vector2 = _pad_config.call("raw_stick", "left")
		if raw.y < -0.6:
			_nav_move(-1)
			_stick_nav_cooldown = 0.28
		elif raw.y > 0.6:
			_nav_move(1)
			_stick_nav_cooldown = 0.28
	# Capture: poll EVERY axis/button on EVERY pad against the
	# baseline (motion events can be sparse, and Ben's triggers
	# may live on an axis/device we never guessed), count down.
	if _capturing != "":
		_capture_time -= delta
		if _capture_time <= 0.0:
			var was_finding := _find_stage != 0
			_cancel_capture()
			_set_status("Nothing moved that the game can hear. "
				+ "Open LIVE INPUT and pull R2 — if nothing moves "
				+ "there either, SHOULDER LAYOUT puts SHOOT on R1."
				if was_finding else
				"Rebind timed out — nothing changed.")
		elif _pad_config != null:
			var current: Dictionary = PadConfigScript.flatten_snapshot(
				_pad_config.call("live_snapshot"))
			var candidate: Dictionary = \
				PadConfigScript.capture_candidate(
					_capture_baseline, current)
			if not candidate.is_empty():
				_finish_capture(candidate)
	# Calibration sampling.
	if _calib_state == Calib.REST:
		_rest_left.append(_pad_config.call("raw_stick", "left"))
		_rest_right.append(_pad_config.call("raw_stick", "right"))
		_calib_time -= delta
		_calib_label.text = "Leave both sticks alone... %.1f" \
			% maxf(_calib_time, 0.0)
		if _calib_time <= 0.0:
			_calib_state = Calib.CIRCLES
			_calib_done.visible = true
			_calib_label.text = "Now rotate BOTH sticks in full circles, " \
				+ "several times each way. Then tap DONE."
			_rebuild_nav()
	elif _calib_state == Calib.CIRCLES:
		_range_left.append(_pad_config.call("raw_stick", "left"))
		_range_right.append(_pad_config.call("raw_stick", "right"))


## Which action label sits on a standard control, for the diagram.
func action_short_for(control: Dictionary) -> String:
	if _pad_config == null:
		return ""
	var action_id: String = _pad_config.call("action_for_control", control)
	# Default triggers listen on two axes; label both spellings.
	if action_id == "" and String(control.get("kind", "")) == "axis":
		var axis := int(control.get("axes", [0])[0])
		for aid in _pad_config.get("bindings"):
			var b: Dictionary = (_pad_config.get("bindings") as Dictionary)[aid]
			if String(b.get("kind", "")) == "axis" \
					and (b.get("axes", []) as Array).has(axis):
				action_id = aid
				break
	return String(SHORT_NAMES.get(action_id, ""))


# ------------------------------------------------------------- diagram

class PadDiagram:
	extends Control
	## Procedural standard-schema pad: body, sticks (live dots),
	## d-pad, face buttons, shoulders, triggers (live bars),
	## stick clicks, Start/Select. Each control labeled with the
	## action currently bound to it.

	var screen: Node = null

	func _font() -> Font:
		return ThemeDB.fallback_font

	func _text(pos: Vector2, text: String, size: int, color: Color,
			center: bool = true) -> void:
		if text == "":
			return
		var w := _font().get_string_size(text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var p := pos - Vector2(w * 0.5, 0) if center else pos
		draw_string(_font(), p, text, HORIZONTAL_ALIGNMENT_LEFT,
			-1, size, color)

	func _control_label(pos: Vector2, control: Dictionary,
			fallback: String) -> void:
		var action := ""
		if screen != null:
			action = screen.call("action_short_for", control)
		_text(pos, fallback, 14, Color(0.65, 0.70, 0.82))
		if action != "":
			_text(pos + Vector2(0, 19), action, 16,
				Color(0.965, 0.886, 0.498))

	func _draw() -> void:
		var s := size
		var ink := Color(0.45, 0.85, 0.75)
		var fill := Color(0.13, 0.14, 0.22, 0.95)
		# Triggers + shoulders (top edge).
		_trigger(Rect2(s.x * 0.16, 4, s.x * 0.20, 42), 4, "L2/LT")
		_trigger(Rect2(s.x * 0.64, 4, s.x * 0.20, 42), 5, "R2/RT")
		_shoulder(Rect2(s.x * 0.16, 50, s.x * 0.20, 42), 9, "L1/LB")
		_shoulder(Rect2(s.x * 0.64, 50, s.x * 0.20, 42), 10, "R1/RB")
		# Body.
		var body := Rect2(s.x * 0.06, 100, s.x * 0.88, s.y - 124)
		draw_rect(body, fill)
		draw_rect(body, ink, false, 3.0)
		# D-pad (left).
		var dp := Vector2(s.x * 0.24, 100 + (s.y - 124) * 0.34)
		var arm := 26.0
		draw_rect(Rect2(dp - Vector2(arm * 0.36, arm),
			Vector2(arm * 0.72, arm * 2)), Color(0.2, 0.22, 0.32))
		draw_rect(Rect2(dp - Vector2(arm, arm * 0.36),
			Vector2(arm * 2, arm * 0.72)), Color(0.2, 0.22, 0.32))
		_control_label(dp + Vector2(0, -arm - 26),
			{"kind": "button", "index": 11}, "D-Up")
		_control_label(dp + Vector2(0, arm + 44),
			{"kind": "button", "index": 12}, "D-Down")
		_control_label(dp + Vector2(-arm - 34, 4),
			{"kind": "button", "index": 13}, "D-Left")
		_control_label(dp + Vector2(arm + 38, 4),
			{"kind": "button", "index": 14}, "D-Right")
		# Face buttons (right diamond).
		var fc := Vector2(s.x * 0.76, 100 + (s.y - 124) * 0.34)
		_face(fc + Vector2(0, -52), 3, "Tri/Y")
		_face(fc + Vector2(52, 0), 1, "Cir/B")
		_face(fc + Vector2(0, 52), 0, "Cross/A")
		_face(fc + Vector2(-52, 0), 2, "Sq/X")
		# Select / Start.
		var mid_y := 100 + (s.y - 124) * 0.30
		_small(Vector2(s.x * 0.42, mid_y), 4, "Select")
		_small(Vector2(s.x * 0.58, mid_y), 6, "Start")
		# Sticks (bottom) with live dots + click labels.
		var stick_y := 100 + (s.y - 124) * 0.71
		_stick(Vector2(s.x * 0.34, stick_y), "left", 7, "L3")
		_stick(Vector2(s.x * 0.66, stick_y), "right", 8, "R3")

	func _trigger(rect: Rect2, axis: int, name: String) -> void:
		draw_rect(rect, Color(0.16, 0.18, 0.28))
		# Live bar: how far the pad says this trigger is pulled.
		var pads := Input.get_connected_joypads()
		if not pads.is_empty():
			var v := clampf(absf(Input.get_joy_axis(pads[0], axis)), 0.0, 1.0)
			draw_rect(Rect2(rect.position,
				Vector2(rect.size.x * v, rect.size.y)),
				Color(1.0, 0.55, 0.25, 0.85))
		draw_rect(rect, Color(0.45, 0.85, 0.75), false, 2.0)
		_control_label(rect.get_center() + Vector2(0, -8),
			{"kind": "axis", "axes": [axis]}, name)

	func _shoulder(rect: Rect2, index: int, name: String) -> void:
		draw_rect(rect, Color(0.16, 0.18, 0.28))
		draw_rect(rect, Color(0.45, 0.85, 0.75), false, 2.0)
		_control_label(rect.get_center() + Vector2(0, -8),
			{"kind": "button", "index": index}, name)

	func _face(center: Vector2, index: int, name: String) -> void:
		draw_circle(center, 23.0, Color(0.2, 0.22, 0.32))
		draw_arc(center, 23.0, 0, TAU, 32, Color(0.45, 0.85, 0.75), 2.0)
		_control_label(center + Vector2(0, -8),
			{"kind": "button", "index": index}, name)

	func _small(center: Vector2, index: int, name: String) -> void:
		draw_circle(center, 13.0, Color(0.2, 0.22, 0.32))
		draw_arc(center, 13.0, 0, TAU, 24, Color(0.45, 0.85, 0.75), 2.0)
		_control_label(center + Vector2(0, 32),
			{"kind": "button", "index": index}, name)

	func _stick(center: Vector2, stick_name: String, index: int,
			name: String) -> void:
		var r := 52.0
		draw_circle(center, r, Color(0.10, 0.11, 0.18))
		draw_arc(center, r, 0, TAU, 40, Color(0.45, 0.85, 0.75), 2.5)
		draw_line(center - Vector2(r, 0), center + Vector2(r, 0),
			Color(1, 1, 1, 0.15), 1.5)
		draw_line(center - Vector2(0, r), center + Vector2(0, r),
			Color(1, 1, 1, 0.15), 1.5)
		var raw := Vector2.ZERO
		if screen != null and screen.get("_pad_config") != null:
			raw = screen.get("_pad_config").call("raw_stick", stick_name)
		draw_circle(center + raw * (r - 10.0), 16.0,
			Color(0.965, 0.886, 0.498))
		_control_label(center + Vector2(0, r + 24),
			{"kind": "button", "index": index}, name)


class CalibDots:
	extends Control
	## Two stick boxes with live raw dots + center cross, so Ben
	## sees exactly what the pad reports during calibration.

	var screen: Node = null

	func _draw() -> void:
		var box := minf(size.x * 0.42, size.y - 40.0)
		_stick_box(Rect2(Vector2(size.x * 0.04, 10), Vector2(box, box)),
			"left", "LEFT STICK")
		_stick_box(Rect2(Vector2(size.x * 0.54, 10), Vector2(box, box)),
			"right", "RIGHT STICK")

	func _stick_box(rect: Rect2, stick_name: String, title: String) -> void:
		draw_rect(rect, Color(0.10, 0.11, 0.18))
		draw_rect(rect, Color(0.45, 0.85, 0.75), false, 2.5)
		var c := rect.get_center()
		draw_line(Vector2(rect.position.x, c.y),
			Vector2(rect.position.x + rect.size.x, c.y),
			Color(1, 1, 1, 0.18), 1.5)
		draw_line(Vector2(c.x, rect.position.y),
			Vector2(c.x, rect.position.y + rect.size.y),
			Color(1, 1, 1, 0.18), 1.5)
		# Saved center marker.
		if screen != null and screen.get("_pad_config") != null:
			var calib: Dictionary = screen.get("_pad_config") \
				.get("calibration").get(stick_name, {})
			var center: Vector2 = calib.get("center", Vector2.ZERO)
			var cp := c + center * rect.size * 0.5
			draw_arc(cp, 7.0, 0, TAU, 20, Color(0.5, 0.95, 0.6), 2.0)
			var raw: Vector2 = screen.get("_pad_config") \
				.call("raw_stick", stick_name)
			draw_circle(c + raw * rect.size * 0.5, 13.0,
				Color(0.965, 0.886, 0.498))
		draw_string(ThemeDB.fallback_font,
			rect.position + Vector2(8, rect.size.y + 26), title,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.85, 0.88, 0.95))


class LiveTable:
	extends Control
	## Full live input table: every axis (0..11) with value +
	## center-zero bar, every button (0..20) lit while held, for
	## every connected pad. If Ben pulls R2 and anything anywhere
	## moves, it moves here — axis number, device, and all.

	var screen: Node = null

	func _font() -> Font:
		return ThemeDB.fallback_font

	func _text(pos: Vector2, text: String, size: int, color: Color) -> void:
		draw_string(_font(), pos, text, HORIZONTAL_ALIGNMENT_LEFT,
			-1, size, color)

	func _draw() -> void:
		var pc: Node = null
		if screen != null:
			pc = screen.get("_pad_config")
		if pc == null:
			return
		var snap: Dictionary = pc.call("live_snapshot")
		if snap.is_empty():
			_text(Vector2(10, 40),
				"No gamepad detected — connect one and pull R2.",
				22, Color(0.92, 0.94, 1.0))
			return
		var devices: Array = snap.keys()
		devices.sort()
		var shown: int = mini(devices.size(), 2)
		var block_h := size.y / float(shown)
		for i in shown:
			_draw_pad(int(devices[i]), snap[devices[i]],
				Rect2(0, block_h * i, size.x, block_h), pc)
		if devices.size() > shown:
			_text(Vector2(10, size.y - 6),
				"(+%d more pads not shown)" % (devices.size() - shown),
				15, Color(0.75, 0.80, 0.90))

	func _draw_pad(device: int, entry: Dictionary, rect: Rect2,
			pc: Node) -> void:
		var ink := Color(0.45, 0.85, 0.75)
		var dim := Color(0.65, 0.70, 0.82)
		var hot := Color(1.0, 0.55, 0.25)
		var y := rect.position.y
		_text(Vector2(rect.position.x + 4, y + 22),
			"pad #%d  %s" % [device, String(entry["name"])],
			20, Color(0.75, 0.95, 0.85))
		# Axes: 3 columns x 4 rows (0-3 / 4-7 / 8-11 down each
		# column), value + center-zero bar, hot when travelling.
		var axes_top := y + 32.0
		var row_h := (rect.size.y - 32.0 - 76.0) / 4.0
		var col_w := rect.size.x / 3.0
		var bindings: Dictionary = pc.get("bindings")
		for axis in range(PadConfigScript.MAX_AXIS + 1):
			var col := axis / 4
			var row := axis % 4
			var cell := Vector2(rect.position.x + col * col_w,
				axes_top + row * row_h)
			var value := float(entry.get("axes", {}).get(axis, 0.0))
			var rest := float(pc.call("axis_rest", device, axis))
			var travel := absf(value) if rest > 900.0 \
				else absf(value - rest)
			var is_hot := travel > PadConfigScript.PRESS_TRAVEL
			var tag := ""
			for action_id in bindings:
				var b: Dictionary = bindings[action_id]
				if String(b.get("kind", "")) == "axis" \
						and (b.get("axes", []) as Array).has(axis):
					tag = " " + String(
						PadConfigScript.ACTIONS[action_id][1])
					break
			_text(cell + Vector2(6, 17),
				"ax %-2d %+.2f%s" % [axis, value, tag], 16,
				hot if is_hot else Color(0.92, 0.94, 1.0))
			# Center-zero bar directly under the text.
			var bar := Rect2(cell + Vector2(6, 24.0),
				Vector2(col_w - 18.0, 6.0))
			draw_rect(bar, Color(0.16, 0.18, 0.28))
			var mid := bar.position.x + bar.size.x * 0.5
			var tip := mid + clampf(value, -1.0, 1.0) * bar.size.x * 0.5
			draw_rect(Rect2(minf(mid, tip), bar.position.y,
				absf(tip - mid), bar.size.y),
				hot if is_hot else ink)
			draw_line(Vector2(mid, bar.position.y - 2),
				Vector2(mid, bar.position.y + bar.size.y + 2),
				dim, 1.5)
		# Buttons: chips 0..20 in two rows, lit while held.
		var btn_top := axes_top + row_h * 4.0 + 6.0
		var chip_w := rect.size.x / 11.0
		for button in range(PadConfigScript.MAX_BUTTON + 1):
			var col := button % 11
			var row := button / 11
			var chip := Rect2(rect.position.x + col * chip_w + 2,
				btn_top + row * 34.0, chip_w - 4.0, 30.0)
			var held := bool(entry.get("buttons", {}).get(button, false))
			draw_rect(chip, Color(1.0, 0.45, 0.30) if held
				else Color(0.16, 0.18, 0.28))
			draw_rect(chip, ink, false, 1.5)
			var label := str(button)
			var w := _font().get_string_size(label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
			_text(chip.get_center() + Vector2(-w * 0.5, 6), label, 16,
				Color(0.05, 0.05, 0.10) if held
				else Color(0.85, 0.88, 0.95))
