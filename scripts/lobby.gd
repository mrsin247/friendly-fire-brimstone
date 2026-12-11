extends CanvasLayer

const TouchButton := preload("res://scripts/touch_button.gd")
## Friendly Fire & Brimstone — multiplayer lobby (v0.3).
##
## Boot state is solo play, exactly like v0.2. This overlay opens
## from the HUD PLAY ONLINE button, TAB (keyboard), or START
## (gamepad): host a room (get a 4-letter code), join with a code,
## see who is in the room, leave back to solo. Hosting/joining drops
## you straight into the game — no ready-check gate in v0.3; reopen
## the lobby any time to see the code and player list.
##
## While open: local player input is locked (typing your name must
## not walk you off a cliff), touch controls hide, mouse is freed.
##
## Gamepad (v0.4.1): Godot's built-in ui_accept has NO joypad button
## (Enter/Space only), so a pad could move the focus selector over
## HOST ROOM but A did nothing — exactly what Ben hit. The lobby now
## handles A (activate) and B (close) itself, d-pad/left-stick move
## focus via explicit neighbors, and the focused control gets a
## bright outline so the selector is unmistakable. Hosting with the
## default name needs no keyboard.

var _net: Node = null
var _name_edit: LineEdit = null
var _code_edit: LineEdit = null
var _host_button: Button = null
var _join_button: Button = null
var _leave_button: Button = null
var _close_button: Button = null
var _join_row: HBoxContainer = null
var _room_info: Label = null
var _status_label: Label = null
var _was_connecting: bool = false
var _connecting_since: float = 0.0
var _connecting_text: String = ""


func _ready() -> void:
	visible = false
	_net = get_parent().get_node_or_null("Net")
	_build()
	if _net != null:
		_net.session_changed.connect(_on_session_changed)
		_net.status_message.connect(_on_status_message)


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.05, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.10, 0.16, 0.97)
	style.border_color = Color(0.494, 0.839, 0.722)
	style.set_border_width_all(3)
	style.set_corner_radius_all(14)
	style.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 14)
	vbox.custom_minimum_size = Vector2(460, 0)
	panel.add_child(vbox)

	var title := _label("FRIENDLY FIRE\n& BRIMSTONE", 34, Color(0.965, 0.886, 0.498))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	var sub := _label("Multiplayer — host a room, share the code", 17, Color(0.85, 0.88, 0.95))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(sub)

	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Your name"
	_name_edit.text = "Player"
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size = Vector2(0, 56)
	_name_edit.add_theme_font_size_override("font_size", 22)
	_name_edit.focus_mode = Control.FOCUS_ALL
	_add_focus_outline(_name_edit)
	vbox.add_child(_name_edit)

	_host_button = _button("HOST ROOM", 26)
	_host_button.pressed.connect(_on_host_pressed)
	vbox.add_child(_host_button)

	_join_row = HBoxContainer.new()
	_join_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_join_row.add_theme_constant_override("separation", 10)
	_code_edit = LineEdit.new()
	_code_edit.placeholder_text = "ROOM CODE"
	_code_edit.max_length = 8
	_code_edit.custom_minimum_size = Vector2(0, 64)
	_code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code_edit.add_theme_font_size_override("font_size", 26)
	_code_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_code_edit.focus_mode = Control.FOCUS_ALL
	_add_focus_outline(_code_edit)
	_join_row.add_child(_code_edit)
	_join_button = _button("JOIN", 26)
	_join_button.custom_minimum_size = Vector2(150, 64)
	_join_button.pressed.connect(_on_join_pressed)
	_join_row.add_child(_join_button)
	vbox.add_child(_join_row)

	_room_info = _label("", 20, Color(0.92, 0.94, 1.0))
	_room_info.visible = false
	vbox.add_child(_room_info)

	_status_label = _label("", 19, Color(0.85, 0.90, 1.0))
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size = Vector2(0, 52)
	vbox.add_child(_status_label)

	_leave_button = _button("LEAVE ROOM", 22)
	_leave_button.visible = false
	_leave_button.pressed.connect(_on_leave_pressed)
	vbox.add_child(_leave_button)

	var controls_button := _button("CONTROLS / GAMEPAD SETUP", 22)
	controls_button.pressed.connect(func() -> void:
		var controls := get_parent().get_node_or_null("ControlsScreen")
		if controls != null:
			controls.call("open"))
	vbox.add_child(controls_button)

	_close_button = _button("BACK TO GAME", 22)
	_close_button.pressed.connect(close)
	vbox.add_child(_close_button)
	_wire_focus_neighbors()


## Explicit focus chain so d-pad / left stick walk the whole lobby:
## name -> HOST -> code <-> JOIN -> LEAVE/CANCEL -> BACK -> name.
func _wire_focus_neighbors() -> void:
	_name_edit.focus_neighbor_bottom = _name_edit.get_path_to(_host_button)
	_name_edit.focus_neighbor_top = _name_edit.get_path_to(_close_button)
	_host_button.focus_neighbor_top = _host_button.get_path_to(_name_edit)
	_host_button.focus_neighbor_bottom = _host_button.get_path_to(_code_edit)
	_code_edit.focus_neighbor_top = _code_edit.get_path_to(_host_button)
	_code_edit.focus_neighbor_bottom = _code_edit.get_path_to(_leave_button)
	_code_edit.focus_neighbor_right = _code_edit.get_path_to(_join_button)
	_join_button.focus_neighbor_top = _join_button.get_path_to(_host_button)
	_join_button.focus_neighbor_bottom = _join_button.get_path_to(_leave_button)
	_join_button.focus_neighbor_left = _join_button.get_path_to(_code_edit)
	_leave_button.focus_neighbor_top = _leave_button.get_path_to(_join_button)
	_leave_button.focus_neighbor_bottom = _leave_button.get_path_to(_close_button)
	_close_button.focus_neighbor_top = _close_button.get_path_to(_leave_button)
	_close_button.focus_neighbor_bottom = _close_button.get_path_to(_name_edit)


func _label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE # labels never eat taps
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


func _button(text: String, font_size: int) -> Button:
	var b := TouchButton.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 64)
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override("font_size", font_size)
	_add_focus_outline(b)
	return b


## Bright coral outline on the focused control — the gamepad
## selector must be obvious across the room.
func _add_focus_outline(c: Control) -> void:
	var style := StyleBoxFlat.new()
	style.draw_center = false
	style.border_color = Color(1.0, 0.435, 0.38)
	style.set_border_width_all(4)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(6)
	c.add_theme_stylebox_override("focus", style)


# ------------------------------------------------------------ open/close

func toggle() -> void:
	if visible:
		close()
	else:
		open()


func open() -> void:
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_set_local_input(false)
	_set_touch_active(false)
	_refresh()
	_focus_sensible.call_deferred()


## Focus HOST when it's available; CANCEL/LEAVE while connecting or
## in a room; never a hidden or disabled control.
func _focus_sensible() -> void:
	if not visible:
		return
	if _host_button.visible and not _host_button.disabled:
		_host_button.grab_focus()
	elif _leave_button.visible:
		_leave_button.grab_focus()
	else:
		_close_button.grab_focus()


func close() -> void:
	visible = false
	_set_local_input(true)
	_set_touch_active(true)
	get_viewport().gui_release_focus()
	if not (DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _set_local_input(enabled: bool) -> void:
	var me := get_tree().get_first_node_in_group("local_player")
	if me != null:
		me.set("input_enabled", enabled)


func _set_touch_active(active: bool) -> void:
	var touch := get_parent().get_node_or_null("TouchControls")
	if touch != null and touch.has_method("set_active"):
		touch.call("set_active", active)


# ---------------------------------------------------------------- events

## Gamepad A activates, B closes. Handled here because Godot's
## built-in ui_accept/ui_cancel carry no joypad buttons at all.
## A on a text field just moves the selector onward (name -> HOST,
## code -> JOIN) so a pad user is never trapped needing a keyboard;
## hosting/joining with the default name works pad-only.
func _input(event: InputEvent) -> void:
	if not visible:
		return
	# Controls screen sits above the lobby and owns pad input.
	var controls := get_parent().get_node_or_null("ControlsScreen")
	if controls != null and bool(controls.get("is_open")):
		return
	# LineEdit, like Button, only listens for mouse — with mouse
	# emulation off, taps never focus the name/code fields. Focus
	# them by hand so the phone keyboard opens for the room code.
	if event is InputEventScreenTouch and event.pressed:
		var pos := (event as InputEventScreenTouch).position
		if _name_edit.is_visible_in_tree() and _name_edit.get_global_rect().has_point(pos):
			_name_edit.grab_focus()
		elif _code_edit.is_visible_in_tree() and _code_edit.get_global_rect().has_point(pos):
			_code_edit.grab_focus()
	if event is InputEventJoypadButton and event.pressed:
		var jb := event as InputEventJoypadButton
		if jb.button_index == JOY_BUTTON_B:
			close()
			get_viewport().set_input_as_handled()
		elif jb.button_index == JOY_BUTTON_A:
			var focused := get_viewport().gui_get_focus_owner()
			if focused == _name_edit:
				_host_button.grab_focus()
			elif focused == _code_edit:
				_join_button.grab_focus()
			elif focused is Button and not (focused as Button).disabled:
				(focused as Button).emit_signal("pressed")
			else:
				_focus_sensible()
			get_viewport().set_input_as_handled()

func _on_host_pressed() -> void:
	if _net != null:
		_net.call("host_room", _name_edit.text)


func _on_join_pressed() -> void:
	if _net != null:
		_net.call("join_room", _code_edit.text, _name_edit.text)


func _on_leave_pressed() -> void:
	if _net != null:
		_net.call("leave_session")


func _on_status_message(text: String, is_error: bool = false) -> void:
	if _status_label == null:
		return
	# Errors stay on screen in coral until the next attempt —
	# plain words, never a silent spin (v0.4).
	_status_label.add_theme_color_override("font_color",
		Color(1.0, 0.55, 0.45) if is_error else Color(0.85, 0.90, 1.0))
	_status_label.text = text
	if _net != null and int(_net.get("mode")) == 1: # CONNECTING
		_connecting_text = text
		_connecting_since = Time.get_ticks_msec() / 1000.0


func _process(_delta: float) -> void:
	# Visible connecting state with elapsed seconds, so a hung
	# connection is obviously hung (and CANCEL is right there).
	if not visible or _net == null or _status_label == null:
		return
	if int(_net.get("mode")) != 1: # not CONNECTING
		return
	var elapsed := Time.get_ticks_msec() / 1000.0 - _connecting_since
	var dots := ".".repeat(1 + int(elapsed * 2.0) % 3)
	var base := _connecting_text if _connecting_text != "" else "Connecting to the relay"
	_status_label.text = "%s%s  (%ds)" % [base.trim_suffix("..."), dots, int(elapsed)]


func _on_session_changed() -> void:
	if _net == null:
		return
	var mode: int = int(_net.get("mode"))
	# Drop-in flow: once a connect attempt lands in a room, close the
	# lobby and put the player in the game.
	if visible and _was_connecting and (mode == 2 or mode == 3): # HOST or CLIENT
		_was_connecting = false
		close()
		return
	_was_connecting = mode == 1 # CONNECTING
	if visible:
		_refresh()


func _refresh() -> void:
	if _net == null:
		return
	var mode: int = int(_net.get("mode"))
	var in_session: bool = mode == 2 or mode == 3
	var connecting: bool = mode == 1
	_host_button.visible = not in_session
	_join_row.visible = not in_session
	_name_edit.editable = not in_session and not connecting
	_host_button.disabled = connecting
	_join_button.disabled = connecting
	_code_edit.editable = not connecting
	# While connecting, LEAVE becomes CANCEL so a hung attempt can
	# be backed out of immediately.
	_leave_button.visible = in_session or connecting
	_leave_button.text = "CANCEL" if connecting else "LEAVE ROOM"
	_room_info.visible = in_session
	if in_session:
		var lines: Array[String] = []
		lines.append("ROOM CODE:  %s" % String(_net.get("room_code")))
		lines.append("")
		var roster: Dictionary = _net.get("roster")
		var my_id: int = multiplayer.get_unique_id()
		var ids := roster.keys()
		ids.sort()
		for pid in ids:
			var entry: Dictionary = roster[pid]
			var line := "• %s" % String(entry.get("name", "Player"))
			if int(pid) == 1:
				line += " (host)"
			if int(pid) == my_id:
				line += " (you)"
			if bool(entry.get("alive", true)):
				line += " — HP %d" % int(entry.get("hp", 100))
			else:
				line += " — down"
			lines.append(line)
		_room_info.text = "\n".join(lines)
	# If the focused control just hid or disabled itself (hosting
	# started, room joined), move the selector somewhere sensible.
	if visible:
		var focused := get_viewport().gui_get_focus_owner()
		if focused == null or not focused.is_visible_in_tree() \
				or (focused is Button and (focused as Button).disabled):
			_focus_sensible.call_deferred()
