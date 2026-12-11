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
		elif not st.pressed and st.index == _touch_id:
			_touch_id = -1
			button_pressed = false
			emit_signal("button_up")
			accept_event()
