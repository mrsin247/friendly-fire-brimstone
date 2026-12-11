extends CanvasLayer

const TouchButton := preload("res://scripts/touch_button.gd")
## Touch controls for the Android export (and any touchscreen).
## Only visible when a touchscreen is in use; desktop keeps
## mouse/keyboard and never sees this layer.
##
## Virtual joystick (left) + drag-to-look (right side) + action
## buttons for everything on Ben's gamepad layout (v0.6: FIRE,
## ADS hold, MELEE, SWAP, GRENADE hold-to-aim/release-to-throw,
## JUMP, CAM, RLD, USE, RUN hold, CRCH). Every control drives
## the SAME Input actions / player methods as keyboard and
## gamepad. Hold buttons release through touch_button.gd's
## global touch-index tracking, so sliding a finger off a
## button can never latch fire/ADS/sprint/grenade on.

var _is_touch: bool = false
var _joystick: TouchJoystick = null


## Players spawn dynamically now (solo / host / join), so resolve the
## local player lazily instead of caching a node at startup.
func _get_player() -> Node:
	return get_tree().get_first_node_in_group("local_player")


func _get_weapon() -> Node:
	var p := _get_player()
	if p == null:
		return null
	return p.get_node_or_null("Head/GunPivot")


## Lobby/controls screen hide the touch layer while open.
## Force-release every held action so nothing latches across.
func set_active(active: bool) -> void:
	visible = active and _is_touch
	if not active:
		for action in ["fire", "ads", "sprint", "grenade",
				"move_forward", "move_back", "move_left", "move_right"]:
			Input.action_release(action)
		if _joystick != null:
			_joystick.reset()


class TouchJoystick:
	extends Control
	## Fixed-center virtual stick. Dragging presses the four move
	## actions with analog strength; releasing lets go of all four.
	## Release is caught globally by touch index (slide-off safe).

	const RADIUS := 105.0

	var value: Vector2 = Vector2.ZERO
	var _drag_id: int = -1
	var _center: Vector2 = Vector2(140, 140)

	func reset() -> void:
		_drag_id = -1
		value = Vector2.ZERO
		_apply_actions()
		queue_redraw()

	func _input(event: InputEvent) -> void:
		# Global release: finger lifts anywhere, stick lets go.
		if event is InputEventScreenTouch and not event.pressed \
				and event.index == _drag_id:
			reset()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed and _drag_id == -1:
				if event.position.distance_to(_center) <= RADIUS + 35.0:
					_drag_id = event.index
					_update(event.position)
			elif not event.pressed and event.index == _drag_id:
				reset()
		elif event is InputEventScreenDrag and event.index == _drag_id:
			_update(event.position)

	func _update(pos: Vector2) -> void:
		var offset: Vector2 = pos - _center
		if offset.length() > RADIUS:
			offset = offset.normalized() * RADIUS
		value = offset / RADIUS
		_apply_actions()
		queue_redraw()

	func _apply_actions() -> void:
		_set_axis("move_forward", -value.y)
		_set_axis("move_back", value.y)
		_set_axis("move_left", -value.x)
		_set_axis("move_right", value.x)

	func _set_axis(action: String, strength: float) -> void:
		if strength > 0.02:
			Input.action_press(action, strength)
		else:
			Input.action_release(action)

	func _draw() -> void:
		draw_circle(_center, 110.0, Color(1, 1, 1, 0.10))
		draw_arc(_center, 110.0, 0.0, TAU, 48, Color(1, 1, 1, 0.35), 4.0)
		var knob: Vector2 = _center + value * 90.0
		draw_circle(knob, 52.0, Color(1, 1, 1, 0.30))
		draw_arc(knob, 52.0, 0.0, TAU, 32, Color(1, 1, 1, 0.5), 3.0)


class TouchLookArea:
	extends Control
	## Dragging anywhere here looks around, via the player's
	## apply_look() — the same yaw/pitch path as the mouse.
	## Release caught globally by touch index.

	var _drag_id: int = -1
	var _last: Vector2 = Vector2.ZERO

	func _input(event: InputEvent) -> void:
		if event is InputEventScreenTouch and not event.pressed \
				and event.index == _drag_id:
			_drag_id = -1

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed and _drag_id == -1:
				_drag_id = event.index
				_last = event.position
			elif not event.pressed and event.index == _drag_id:
				_drag_id = -1
		elif event is InputEventScreenDrag and event.index == _drag_id:
			var delta: Vector2 = event.position - _last
			_last = event.position
			var player := get_tree().get_first_node_in_group("local_player")
			if player != null:
				player.call("apply_look", delta.x, delta.y)


func _ready() -> void:
	_is_touch = DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")
	if not _is_touch:
		visible = false
		return
	_build()
	var hud := get_parent().get_node_or_null("HUD")
	if hud != null:
		hud.call("set_help_touch")


func _build() -> void:
	_joystick = TouchJoystick.new()
	_joystick.mouse_filter = Control.MOUSE_FILTER_STOP # intended: stick area
	_joystick.anchor_top = 1.0
	_joystick.anchor_bottom = 1.0
	_joystick.offset_left = 24.0
	_joystick.offset_top = -304.0
	_joystick.offset_right = 304.0
	_joystick.offset_bottom = -24.0
	add_child(_joystick)

	var look := TouchLookArea.new()
	look.mouse_filter = Control.MOUSE_FILTER_STOP # intended: drag-look area
	look.anchor_left = 0.42
	look.anchor_right = 1.0
	look.anchor_bottom = 0.58
	# Start below the HUD PLAY ONLINE button (top-right): in v0.3
	# this area covered it and ate the taps meant for the lobby.
	look.offset_top = 130.0
	add_child(look)

	# Bottom-right cluster. Offsets are from the bottom-right
	# corner; grid pitch 120px, buttons 104px (FIRE 152px).
	#   row y=-448: CRCH  RUN   USE        CAM
	#   row y=-324: GREN  SWAP  MELEE      RLD
	#   row y=-164:       ADS   JUMP  FIRE(big, spans up)
	var fire := _make_button("FIRE", Vector2(-176, -196), Vector2(152, 152), 32)
	fire.add_theme_color_override("font_color", Color(1.0, 0.435, 0.38))
	# Obvious pressed state so a thumb knows the button registered.
	_hold(fire, "fire", Color(1.6, 0.7, 0.6))

	var jump := _make_button("JUMP", Vector2(-324, -164), Vector2(104, 104), 26)
	jump.button_down.connect(func() -> void:
		var p := _get_player()
		if p != null:
			p.call("queue_jump"))

	var ads := _make_button("ADS", Vector2(-448, -164), Vector2(104, 104), 26)
	_hold(ads, "ads", Color(0.7, 1.3, 1.6))

	var reload_b := _make_button("RLD", Vector2(-164, -344), Vector2(104, 104), 26)
	reload_b.button_down.connect(func() -> void:
		var w := _get_weapon()
		if w != null:
			w.call("start_reload"))

	var melee := _make_button("MELEE", Vector2(-324, -324), Vector2(104, 104), 24)
	melee.button_down.connect(func() -> void:
		var p := _get_player()
		if p != null:
			p.call("try_melee"))

	var swap := _make_button("SWAP", Vector2(-448, -324), Vector2(104, 104), 26)
	swap.button_down.connect(func() -> void:
		var w := _get_weapon()
		if w != null:
			w.call("cycle", 1))

	# Hold shows the dotted arc, release throws (player polls the
	# "grenade" action — same path as R1 / G).
	var grenade := _make_button("GREN", Vector2(-572, -324), Vector2(104, 104), 26)
	_hold(grenade, "grenade", Color(1.6, 1.2, 0.5))

	var use_b := _make_button("USE", Vector2(-324, -448), Vector2(104, 104), 26)
	use_b.button_down.connect(func() -> void:
		var p := _get_player()
		if p != null:
			p.call("try_use_drain"))

	var sprint := _make_button("RUN", Vector2(-448, -448), Vector2(104, 104), 26)
	_hold(sprint, "sprint", Color(0.8, 1.6, 0.8))

	var crouch := _make_button("CRCH", Vector2(-572, -448), Vector2(104, 104), 26)
	crouch.button_down.connect(func() -> void:
		var p := _get_player()
		if p != null:
			p.call("toggle_crouch"))

	var cam := _make_button("CAM", Vector2(-164, -468), Vector2(104, 104), 26)
	cam.button_down.connect(func() -> void:
		var p := _get_player()
		if p != null:
			p.call("toggle_camera"))


## Hold-to-press an Input action with a visible pressed tint.
## touch_button.gd guarantees button_up fires on slide-off,
## hide, and tree exit, so the action can never latch.
func _hold(b: Button, action: String, tint: Color) -> void:
	b.button_down.connect(func() -> void:
		Input.action_press(action)
		b.modulate = tint)
	b.button_up.connect(func() -> void:
		Input.action_release(action)
		b.modulate = Color.WHITE)


func _make_button(text: String, offset: Vector2, size: Vector2, font_size: int) -> Button:
	var b := TouchButton.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.anchor_left = 1.0
	b.anchor_top = 1.0
	b.anchor_right = 1.0
	b.anchor_bottom = 1.0
	b.offset_left = offset.x
	b.offset_top = offset.y
	b.offset_right = offset.x + size.x
	b.offset_bottom = offset.y + size.y
	b.add_theme_font_size_override("font_size", font_size)
	add_child(b)
	return b
