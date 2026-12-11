extends Button
## Button that also answers real screen touches.
##
## Why this exists (v0.4.1): the project sets
## emulate_mouse_from_touch=false (so look-drags can't fire the
## gun), and Godot's Button only listens for mouse buttons — so
## every on-screen button (FIRE, PLAY ONLINE, HOST ROOM, ...) was
## dead to touch on Ben's phone while the joystick and drag-look,
## which handle InputEventScreenTouch directly, worked fine.
## This subclass translates screen touches into the same
## button_down / pressed / button_up signals a mouse click emits.
## Mouse and gamepad focus activation keep working as before.
##
## v0.6 anti-latch: Ben's buddy had fire stick on "like a toggle".
## A release that lands outside the button (finger slid off) may
## never reach _gui_input, so the release is ALSO caught in
## _input (global) by touch index — button_up always fires.
## Hiding the button mid-touch releases it too.

var _touch_id: int = -1


func _gui_input(event: InputEvent) -> void:
	if disabled:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and _touch_id == -1:
			_touch_id = st.index
			button_pressed = true
			emit_signal("button_down")
			emit_signal("pressed")
			accept_event()


func _input(event: InputEvent) -> void:
	# Global release catch: wherever the finger lifts, we let go.
	if _touch_id == -1:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if not st.pressed and st.index == _touch_id:
			_release_touch()


func _release_touch() -> void:
	if _touch_id == -1:
		return
	_touch_id = -1
	button_pressed = false
	emit_signal("button_up")


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not visible:
		_release_touch()
	elif what == NOTIFICATION_EXIT_TREE:
		_release_touch()
