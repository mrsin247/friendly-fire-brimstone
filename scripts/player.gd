extends CharacterBody3D
## Friendly Fire & Brimstone — v0.1 greybox player, v0.2 input rework.
##
## FPS/TPS camera rig with ONE shared crosshair convergence point.
## The aim ray always starts at the FPS eye (Head) and runs along the
## head's forward axis. In TPS the shoulder camera is placed behind the
## head and look_at()s the exact same aim point, so the crosshair in
## both views sits on the same world point and the gun fires along the
## same ray. No smoothing lag on the aim: the TPS camera position is
## recomputed from the head every frame.
##
## Input: keyboard/mouse, touch, and gamepad ALL drive the same Input
## actions (project.godot [input] section) and the same code paths.
## Touch buttons press/release those actions or call the same public
## methods (queue_jump, toggle_crouch, try_use_drain, toggle_camera)
## that keyboard events call. No parallel movement logic anywhere.
##
## Controls — keyboard/mouse: WASD move, SHIFT sprint, C toggle crouch
## (or hold CTRL), SPACE jump, MOUSE look, CLICK fire, R reload,
## V switch FPS/TPS, E use storm drain, ESC release mouse.
## Gamepad: left stick move, right stick look, RT fire, A jump,
## X use drain, B reload, Y camera, LB sprint, RB crouch (hold).
## Touch: left virtual stick, drag right side to look, on-screen
## buttons (see scripts/touch_controls.gd).

const WeaponScript := preload("res://scripts/weapon.gd")

# --- Gem's physics numbers (tuning table in README.md) ---
const GRAVITY: float = 22.0
const WALK_SPEED: float = 6.5
const SPRINT_SPEED: float = 9.5
const CROUCH_SPEED: float = 3.2
const JUMP_VELOCITY: float = 9.2
const GROUND_ACCEL: float = 65.0
const GROUND_FRICTION: float = 55.0
const AIR_ACCEL: float = 18.0
const MOUSE_SENS: float = 0.0022
const JOYPAD_LOOK_SPEED: float = 2.6 # rad/s at full right-stick deflection
const TOUCH_LOOK_SENS: float = 0.0042 # rad per pixel of look drag
const EYE_STAND: float = 1.6
const EYE_CROUCH: float = 0.85 # 1.6 - 0.75
const CROUCH_LERP_RATE: float = 6.25 # 0.75m over 0.12s
const AIM_DISTANCE: float = 100.0
const TPS_BACK: float = 3.4
const TPS_RIGHT: float = 0.7
const TPS_UP: float = 0.55
const SPAWN_POINT: Vector3 = Vector3(0.0, 2.0, 14.0)

var camera_mode: int = 0 # 0 = FPS, 1 = TPS
var crouching: bool = false
var teleporting: bool = false
var trampoline_arc: bool = false # set by trampolines; no fall damage exists, flag kept for later landing logic

var _pitch: float = 0.0
var _wish_dir: Vector3 = Vector3.ZERO
var _crouch_toggle: bool = false
var _jump_queued: bool = false
var _teleport_timer: float = -1.0
var _teleport_dest: Node = null
var _just_captured: bool = false # the click that grabs the mouse must not fire the gun; cleared on button release
var _gamepad_noted: bool = false

@onready var head: Node3D = $Head
@onready var cam_fps: Camera3D = $Head/CameraFPS
@onready var cam_tps: Camera3D = $Head/CameraTPS
@onready var weapon: WeaponScript = $Head/GunPivot

var body_mesh: MeshInstance3D = null

func _is_touch_device() -> bool:
	return DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")

func _ready() -> void:
	add_to_group("player")
	collision_layer = 1
	collision_mask = 2
	floor_snap_length = 0.3
	# Touch devices have no mouse to capture; desktop grabs it.
	if not _is_touch_device():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	# Greybox body, visible only in TPS (the FPS camera sits inside it).
	body_mesh = MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.4
	cap.height = 1.7
	body_mesh.mesh = cap
	body_mesh.position = Vector3(0.0, 0.85, 0.0)
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/toon.gdshader")
	m.set_shader_parameter("albedo", Color(0.494, 0.839, 0.722))
	m.set_shader_parameter("ink_color", Color(0.07, 0.06, 0.12))
	body_mesh.material_override = m
	body_mesh.visible = false
	add_child(body_mesh)

func _get_hud() -> Node:
	return get_parent().get_node_or_null("HUD")

## The one aim ray both cameras and the gun share.
func aim_origin() -> Vector3:
	return head.global_position

func aim_dir() -> Vector3:
	return -head.global_transform.basis.z

func aim_point() -> Vector3:
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(
		aim_origin(), aim_origin() + aim_dir() * AIM_DISTANCE, 2, [get_rid()])
	var hit := space.intersect_ray(query)
	if hit:
		return hit["position"]
	return aim_origin() + aim_dir() * AIM_DISTANCE

func get_wish_dir() -> Vector3:
	return _wish_dir

func set_crouch(value: bool) -> void:
	_crouch_toggle = value

## Public entry points shared by keyboard, touch buttons, and gamepad.
func queue_jump() -> void:
	_jump_queued = true

func toggle_crouch() -> void:
	_crouch_toggle = not _crouch_toggle

func apply_look(dx: float, dy: float) -> void:
	# Touch drag look: same yaw/pitch clamp as the mouse path.
	rotate_y(-dx * TOUCH_LOOK_SENS)
	_pitch = clampf(_pitch - dy * TOUCH_LOOK_SENS, -1.45, 1.45)
	head.rotation.x = _pitch

func toggle_camera() -> void:
	camera_mode = 1 - camera_mode
	cam_fps.current = camera_mode == 0
	cam_tps.current = camera_mode == 1
	if body_mesh != null:
		body_mesh.visible = camera_mode == 1
	var hud := _get_hud()
	if hud != null:
		hud.call("set_mode", camera_mode)

func _update_tps_camera() -> void:
	var origin := aim_origin()
	var yaw_basis := Basis(Vector3.UP, rotation.y)
	var desired: Vector3 = origin + yaw_basis * Vector3(TPS_RIGHT, TPS_UP, TPS_BACK)
	# Pull the camera in if a wall is behind the player.
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(origin, desired, 2, [get_rid()])
	var hit := space.intersect_ray(query)
	var cam_pos := desired
	if hit:
		var d: Vector3 = hit["position"] - origin
		cam_pos = origin + d.normalized() * maxf(d.length() - 0.3, 0.3)
	cam_tps.global_position = cam_pos
	var target := aim_point()
	if cam_pos.distance_to(target) > 0.1:
		cam_tps.look_at(target, Vector3.UP)

func _note_gamepad() -> void:
	if _gamepad_noted:
		return
	_gamepad_noted = true
	var hud := _get_hud()
	if hud != null:
		hud.call("set_help_gamepad")

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * MOUSE_SENS)
		_pitch = clampf(_pitch - event.relative.y * MOUSE_SENS, -1.45, 1.45)
		head.rotation.x = _pitch
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		# Firing is polled from the "fire" action in _process; the click
		# itself only grabs the mouse when it is not captured yet, and
		# that click must not fire — it is suppressed until released.
		if event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			_just_captured = true
		elif not event.pressed:
			_just_captured = false
		return
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		_note_gamepad()
	# Edge-triggered actions: keyboard keys and gamepad buttons alike.
	if event.is_action_pressed("camera_toggle"):
		toggle_camera()
	elif event.is_action_pressed("crouch_toggle"):
		_crouch_toggle = not _crouch_toggle
	elif event.is_action_pressed("interact"):
		try_use_drain()
	elif event.is_action_pressed("reload"):
		weapon.start_reload()
	elif event.is_action_pressed("jump"):
		_jump_queued = true
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func try_use_drain() -> void:
	if teleporting:
		return
	for drain in get_tree().get_nodes_in_group("storm_drain"):
		if drain.has_method("player_inside") and drain.has_method("can_use"):
			if drain.player_inside(self) and drain.can_use():
				drain.teleport_player(self)
				return

func start_teleport(from_drain: Node, to_drain: Node) -> void:
	if teleporting:
		return
	teleporting = true
	_teleport_timer = 0.45
	_teleport_dest = to_drain
	velocity = Vector3.ZERO
	var hud := _get_hud()
	if hud != null:
		hud.call("play_transition", 0.45)
		hud.call("show_message", "Storm drain!", 2.0)

func _finish_teleport() -> void:
	global_position = _teleport_dest.global_position + Vector3(0.0, 1.5, 0.0)
	var fwd: Vector3 = -global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	# Gem's spec: exit with 12.0 m/s forward impulse + 4.5 m/s upward pop.
	velocity = fwd * 12.0 + Vector3(0.0, 4.5, 0.0)
	teleporting = false
	_teleport_dest = null

func _physics_process(delta: float) -> void:
	if teleporting:
		velocity = Vector3.ZERO
		_teleport_timer -= delta
		if _teleport_timer <= 0.0:
			_finish_teleport()
		move_and_slide()
		return
	var want_crouch: bool = _crouch_toggle or Input.is_action_pressed("crouch_hold")
	crouching = want_crouch
	var speed: float = WALK_SPEED
	if crouching:
		speed = CROUCH_SPEED
	elif Input.is_action_pressed("sprint"):
		speed = SPRINT_SPEED
	speed *= weapon.get_speed_mult()
	# One vector for every scheme: WASD keys, left stick, touch stick
	# (the touch stick presses these same actions).
	var move_vec: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	_wish_dir = transform.basis * Vector3(move_vec.x, 0.0, move_vec.y)
	if _wish_dir.length() > 1.0:
		_wish_dir = _wish_dir.normalized()
	var target_h: Vector3 = _wish_dir * speed
	if is_on_floor():
		if _wish_dir.length() > 0.01:
			velocity.x = move_toward(velocity.x, target_h.x, GROUND_ACCEL * delta)
			velocity.z = move_toward(velocity.z, target_h.z, GROUND_ACCEL * delta)
		else:
			velocity.x = move_toward(velocity.x, 0.0, GROUND_FRICTION * delta)
			velocity.z = move_toward(velocity.z, 0.0, GROUND_FRICTION * delta)
		if _jump_queued:
			velocity.y = JUMP_VELOCITY
		else:
			velocity.y = -0.5
		if trampoline_arc:
			trampoline_arc = false
	else:
		velocity.x = move_toward(velocity.x, target_h.x, AIR_ACCEL * delta)
		velocity.z = move_toward(velocity.z, target_h.z, AIR_ACCEL * delta)
		velocity.y -= GRAVITY * delta
	_jump_queued = false
	move_and_slide()
	# Crouch-slide into a storm drain teleports you (Gem's spec).
	if crouching:
		try_use_drain()
	if global_position.y < -20.0:
		global_position = SPAWN_POINT
		velocity = Vector3.ZERO
		var hud := _get_hud()
		if hud != null:
			hud.call("show_message", "Back from the void!", 2.0)

func _process(delta: float) -> void:
	# Firing is polled here so mouse, gamepad RT (axis 5), and the touch
	# FIRE button (which presses the same action) all take one path.
	# The click that grabs the mouse is suppressed until it is released.
	weapon.set_firing(not _just_captured and Input.is_action_pressed("fire"))
	# Right-stick look, polled: same yaw/pitch as the mouse path.
	var look_vec: Vector2 = Input.get_vector("look_left", "look_right", "look_up", "look_down")
	if look_vec.length() > 0.01:
		rotate_y(-look_vec.x * JOYPAD_LOOK_SPEED * delta)
		_pitch = clampf(_pitch - look_vec.y * JOYPAD_LOOK_SPEED * delta, -1.45, 1.45)
		head.rotation.x = _pitch
	# Crouch camera lerp: 0.75m over 0.12s.
	var target_y: float = EYE_CROUCH if crouching else EYE_STAND
	head.position.y = move_toward(head.position.y, target_y, CROUCH_LERP_RATE * delta)
	if camera_mode == 1:
		_update_tps_camera()
	var hud := _get_hud()
	if hud != null:
		var h_speed: float = Vector3(velocity.x, 0.0, velocity.z).length()
		hud.call("set_speed", h_speed)
