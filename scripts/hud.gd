extends CanvasLayer
## Friendly Fire & Brimstone — v0.1 HUD: crosshair, health, ammo,
## camera mode, speed, help line, messages, hit marker, drain fade.

var _msg_timer := 0.0
var _hit_timer := 0.0

const HELP_KEYBOARD := "WASD move    SHIFT sprint    C crouch    SPACE jump    V camera    CLICK fire    R reload    E use drain    ESC release mouse"
const HELP_TOUCH := "LEFT STICK move    DRAG right side to look    FIRE shoot    JUMP jump    CAM switch view    SPRINT hold    CROUCH toggle"
const HELP_GAMEPAD := "LEFT STICK move    RIGHT STICK look    RT fire    A jump    X use drain    B reload    Y camera    LB sprint    RB crouch"

@onready var health_label: Label = $HealthLabel
@onready var ammo_label: Label = $AmmoLabel
@onready var mode_label: Label = $ModeLabel
@onready var speed_label: Label = $SpeedLabel
@onready var message_label: Label = $MessageLabel
@onready var hit_marker: Label = $HitMarker
@onready var fade_rect: ColorRect = $FadeRect
@onready var help_label: Label = $HelpLabel

func _ready() -> void:
	set_health(100)
	set_ammo(30, 30, false)
	set_mode(0)
	set_speed(0.0)

func set_health(value: int) -> void:
	health_label.text = "HP %d" % value

func set_ammo(mag: int, mag_size: int, reloading: bool) -> void:
	if reloading:
		ammo_label.text = "RELOADING..."
	else:
		ammo_label.text = "AMMO %d / ∞" % mag

func set_mode(mode: int) -> void:
	mode_label.text = "CAMERA: FPS" if mode == 0 else "CAMERA: TPS"

func set_speed(speed: float) -> void:
	speed_label.text = "SPEED %.1f m/s" % speed

func set_help_touch() -> void:
	help_label.text = HELP_TOUCH

func set_help_gamepad() -> void:
	help_label.text = HELP_GAMEPAD

func show_message(text: String, duration: float = 3.0) -> void:
	message_label.text = text
	_msg_timer = duration

func flash_hit() -> void:
	hit_marker.visible = true
	_hit_timer = 0.15

func play_transition(duration: float) -> void:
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
