extends CanvasLayer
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

const HELP_KEYBOARD := "WASD move    SHIFT sprint    C crouch    SPACE jump    V camera    CLICK fire    R reload    E use drain    TAB lobby    ESC release mouse"
const HELP_TOUCH := "LEFT STICK move    DRAG right side to look    FIRE shoot    JUMP jump    CAM switch view    RUN sprint    CRCH crouch"
const HELP_GAMEPAD := "LEFT STICK move    RIGHT STICK look    RT fire    A jump    X use drain    B reload    Y camera    LB sprint    RB crouch    START lobby"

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
	set_ammo(30, 30, false)
	set_mode(0)
	set_speed(0.0)
	_build_online_ui()


func _build_online_ui() -> void:
	_room_label = Label.new()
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
	_online_button = Button.new()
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


func _on_online_pressed() -> void:
	var lobby := get_parent().get_node_or_null("Lobby")
	if lobby != null:
		lobby.call("open")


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

func set_ammo(mag: int, mag_size: int, reloading: bool) -> void:
	if ammo_label == null:
		return
	if reloading:
		ammo_label.text = "RELOADING..."
	else:
		ammo_label.text = "AMMO %d / ∞" % mag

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
