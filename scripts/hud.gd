extends CanvasLayer

const TouchButton := preload("res://scripts/touch_button.gd")
## Friendly Fire & Brimstone — HUD: crosshair, health, ammo,
## camera mode, speed, help line, messages, hit marker, drain fade.
## v0.3 adds a room label and a PLAY ONLINE / ROOM button that opens
## the lobby (built in code below so main.tscn stays small).

var _msg_timer := 0.0
var _hit_timer := 0.0
var _hurt_timer := 0.0
var _last_hp := 100
var _hurt_rect: ColorRect = null
var _room_label: Label = null
var _online_button: Button = null
var _debug_label: Label = null
var _last_input_kind: String = "none yet"
var _last_pad_device: int = -1
var _last_pad_event: String = "pad: -"
var _debug_timer: float = 0.0

const HELP_KEYBOARD := "WASD move  SHIFT sprint  C crouch  SPACE jump  V camera  CLICK fire  RMB ADS  F melee  G grenade  1/2/3+Q guns  R reload  E drain  TAB lobby"
const HELP_TOUCH := "LEFT STICK move  DRAG look  FIRE shoot  ADS aim  MELEE hit  SWAP gun  GRENADE hold+release  JUMP  CAM view  RUN sprint  CRCH crouch"
const HELP_GAMEPAD := "STICKS move/look  L3 run  R2 shoot  L2 ADS  R3 melee  hold R1 grenade  L1 use  TRIANGLE camera  SQUARE reload  CIRCLE crouch  CROSS jump  D-PAD guns  START lobby"

@onready var health_label: Label = $HealthLabel
@onready var ammo_label: Label = $AmmoLabel
@onready var mode_label: Label = $ModeLabel
@onready var speed_label: Label = $SpeedLabel
@onready var message_label: Label = $MessageLabel
@onready var hit_marker: Label = $HitMarker
@onready var fade_rect: ColorRect = $FadeRect
@onready var help_label: Label = $HelpLabel

func _ready() -> void:
	# HUD labels must never eat touches meant for look/buttons.
	for child in get_children():
		if child is Label:
			(child as Label).mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Red hurt flash when HP drops (bot fire included).
	_hurt_rect = ColorRect.new()
	_hurt_rect.color = Color(0.85, 0.1, 0.1, 0.0)
	_hurt_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hurt_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hurt_rect)
	move_child(_hurt_rect, 0)
	set_health(100)
	set_weapon("ASSAULT RIFLE", 30, 30, false, 2)
	set_mode(0)
	set_speed(0.0)
	_build_online_ui()


func _build_online_ui() -> void:
	_room_label = Label.new()
	_room_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_room_label.anchor_left = 0.5
	_room_label.anchor_right = 0.5
	_room_label.offset_left = -200.0
	_room_label.offset_top = 44.0
	_room_label.offset_right = 200.0
	_room_label.offset_bottom = 72.0
	_room_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_room_label.add_theme_font_size_override("font_size", 18)
	_room_label.add_theme_color_override("font_color", Color(0.965, 0.886, 0.498))
	add_child(_room_label)
	_online_button = TouchButton.new()
	_online_button.text = "PLAY ONLINE"
	_online_button.focus_mode = Control.FOCUS_NONE # SPACE is jump, never UI
	_online_button.anchor_left = 1.0
	_online_button.anchor_right = 1.0
	_online_button.offset_left = -216.0
	_online_button.offset_top = 52.0
	_online_button.offset_right = -16.0
	_online_button.offset_bottom = 104.0
	_online_button.add_theme_font_size_override("font_size", 20)
	_online_button.pressed.connect(_on_online_pressed)
	add_child(_online_button)
	var controls_button := TouchButton.new()
	controls_button.text = "CONTROLS"
	controls_button.focus_mode = Control.FOCUS_NONE
	controls_button.anchor_left = 1.0
	controls_button.anchor_right = 1.0
	controls_button.offset_left = -216.0
	controls_button.offset_top = 112.0
	controls_button.offset_right = -16.0
	controls_button.offset_bottom = 164.0
	controls_button.add_theme_font_size_override("font_size", 20)
	controls_button.pressed.connect(_on_controls_pressed)
	add_child(controls_button)
	_build_debug_readout()


## v0.4.1 input readout: last input device the game actually saw,
## connected pad name/id, live fire-action state. If input still
## fails on a real phone, this line names what the game sees.
func _build_debug_readout() -> void:
	_debug_label = Label.new()
	_debug_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debug_label.offset_left = 16.0
	_debug_label.offset_top = 46.0
	_debug_label.offset_right = 1150.0
	_debug_label.offset_bottom = 100.0
	_debug_label.add_theme_font_size_override("font_size", 19)
	_debug_label.add_theme_color_override("font_color", Color(0.75, 0.95, 0.85, 0.9))
	_debug_label.add_theme_color_override("font_outline_color", Color(0.07, 0.06, 0.12))
	_debug_label.add_theme_constant_override("outline_size", 5)
	add_child(_debug_label)
	_refresh_debug_readout()


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_last_input_kind = "touch"
	elif event is InputEventJoypadButton:
		var jb := event as InputEventJoypadButton
		_last_input_kind = "gamepad"
		_last_pad_device = jb.device
		_last_pad_event = "btn %d %s" % [jb.button_index,
			"dn" if jb.pressed else "up"]
	elif event is InputEventJoypadMotion:
		var jm := event as InputEventJoypadMotion
		# Any axis travelling counts (v0.6.1: Ben's triggers may
		# live on an axis we never guessed); small values are
		# stick drift noise.
		if absf(jm.axis_value) > 0.32:
			_last_input_kind = "gamepad"
			_last_pad_device = jm.device
			_last_pad_event = "axis %d = %.2f" % [jm.axis, jm.axis_value]
	elif event is InputEventKey:
		_last_input_kind = "keyboard"
	elif event is InputEventMouseButton:
		_last_input_kind = "mouse"


func _refresh_debug_readout() -> void:
	if _debug_label == null:
		return
	var pads := Input.get_connected_joypads()
	var pad_text := "no pad"
	if not pads.is_empty():
		var pid: int = _last_pad_device if _last_pad_device in pads else pads[0]
		pad_text = "pad #%d %s" % [pid, Input.get_joy_name(pid)]
		if pads.size() > 1:
			pad_text += " (+%d more)" % (pads.size() - 1)
	# Live shoot/ADS pad state (whatever control they're bound
	# to), so Ben can pull R2 and read what the game makes of it.
	var rt := false
	var lt := false
	var local := get_tree().get_first_node_in_group("local_player")
	if local != null:
		rt = bool(local.get("rt_pressed"))
		lt = bool(local.get("lt_pressed"))
	var firing := Input.is_action_pressed("fire") or rt
	_debug_label.text = "INPUT %s | %s | last %s | RT %s LT %s | FIRE %s" % [
		_last_input_kind, pad_text, _last_pad_event,
		"ON" if rt else "off", "ON" if lt else "off",
		"ON" if firing else "off"]


func _on_online_pressed() -> void:
	var lobby := get_parent().get_node_or_null("Lobby")
	if lobby != null:
		lobby.call("open")


func _on_controls_pressed() -> void:
	var controls := get_parent().get_node_or_null("ControlsScreen")
	if controls != null:
		controls.call("open")


func set_room_text(text: String) -> void:
	if _room_label != null:
		_room_label.text = text


func set_online_button_text(text: String) -> void:
	if _online_button != null:
		_online_button.text = text

func set_health(value: int) -> void:
	if health_label != null:
		health_label.text = "HP %d" % value
	if value < _last_hp:
		_hurt_timer = 0.35
	_last_hp = value

func set_weapon(weapon_name: String, mag: int, _mag_size: int,
		reloading: bool, grenades: int) -> void:
	if ammo_label == null:
		return
	if reloading:
		ammo_label.text = "%s  RELOADING...  GREN %d" % [weapon_name, grenades]
	else:
		ammo_label.text = "%s  %d  GREN %d" % [weapon_name, mag, grenades]


func set_ammo(mag: int, mag_size: int, reloading: bool) -> void:
	set_weapon("ASSAULT RIFLE", mag, mag_size, reloading, 0)

func set_mode(mode: int) -> void:
	if mode_label == null:
		return
	mode_label.text = "CAMERA: FPS" if mode == 0 else "CAMERA: TPS"

func set_speed(speed: float) -> void:
	if speed_label != null:
		speed_label.text = "SPEED %.1f m/s" % speed

func set_help_touch() -> void:
	if help_label != null:
		help_label.text = HELP_TOUCH

func set_help_gamepad() -> void:
	if help_label != null:
		help_label.text = HELP_GAMEPAD

func show_message(text: String, duration: float = 3.0) -> void:
	if message_label == null:
		return
	message_label.text = text
	_msg_timer = duration

func flash_hit(headshot: bool = false) -> void:
	if hit_marker == null:
		return
	hit_marker.visible = true
	hit_marker.add_theme_font_size_override("font_size", 44 if headshot else 36)
	hit_marker.add_theme_color_override("font_color",
		Color(1.0, 0.85, 0.25) if headshot else Color(1.0, 0.435, 0.38))
	_hit_timer = 0.28

func play_transition(duration: float) -> void:
	if fade_rect == null:
		return
	var tween := create_tween()
	tween.tween_property(fade_rect, "modulate:a", 0.85, duration * 0.5)
	tween.tween_property(fade_rect, "modulate:a", 0.0, duration * 0.5)

func _process(delta: float) -> void:
	_debug_timer -= delta
	if _debug_timer <= 0.0:
		_debug_timer = 0.15
		_refresh_debug_readout()
	if _msg_timer > 0.0:
		_msg_timer -= delta
		if _msg_timer <= 0.0:
			message_label.text = ""
	if _hit_timer > 0.0:
		_hit_timer -= delta
		if _hit_timer <= 0.0:
			hit_marker.visible = false
	if _hurt_rect != null:
		if _hurt_timer > 0.0:
			_hurt_timer -= delta
			_hurt_rect.color.a = 0.32 * clampf(_hurt_timer / 0.35, 0.0, 1.0)
		else:
			_hurt_rect.color.a = 0.0
