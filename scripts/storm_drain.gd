extends Area3D
## Storm drain teleporter (Gem's spec): interact (E) or crouch-slide
## in; 0.45s transition; exit the paired drain with 12.0 m/s forward
## impulse + 4.5 m/s upward pop; 2.0s cooldown per drain pair.

const PlayerScript := preload("res://scripts/player.gd")

const TRANSITION_TIME: float = 0.45
const COOLDOWN: float = 2.0

var paired: Area3D = null
var cooldown_until: float = 0.0
var _player_inside: Node3D = null

func _ready() -> void:
	add_to_group("storm_drain")
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node3D) -> void:
	# Only the local player uses drains; remote players teleport on
	# their own machine and position sync carries the result.
	if body is PlayerScript and (body as PlayerScript).is_local:
		_player_inside = body

func _on_body_exited(body: Node3D) -> void:
	if body == _player_inside:
		_player_inside = null

func player_inside(p: Node3D) -> bool:
	return _player_inside == p

func can_use() -> bool:
	return Time.get_ticks_msec() / 1000.0 >= cooldown_until

func teleport_player(p: PlayerScript) -> void:
	if paired == null or not can_use():
		return
	var now := Time.get_ticks_msec() / 1000.0
	cooldown_until = now + COOLDOWN
	paired.set("cooldown_until", now + COOLDOWN)
	p.start_teleport(self, paired)
