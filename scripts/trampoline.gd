extends Area3D
## Trampoline (Gem's spec): Area3D cylinder over the mat.
## velocity.y = 18.5 m/s (~7.8m apex, clears two-story roofs) +
## 1.25x horizontal boost in the player's input direction.
## No fall damage / landing slowdown for that arc (none exists in v0.1).

const PlayerScript := preload("res://scripts/player.gd")

const BOUNCE_VELOCITY: float = 18.5
const HORIZONTAL_BOOST: float = 1.25

func _ready() -> void:
	body_entered.connect(_on_body_entered)

func _word(pos: Vector3, text: String, color: Color) -> void:
	var main := get_tree().root.get_node_or_null("Main")
	if main == null:
		return
	var map := main.get_node_or_null("Map")
	if map != null:
		map.call("spawn_word", pos, text, color)

func _on_body_entered(body: Node3D) -> void:
	if not body is PlayerScript:
		return
	var player := body as PlayerScript
	if not player.is_local:
		return # remote players bounce on their own machine; sync carries it
	if player.velocity.y > 1.0:
		return # moving up through the cylinder — don't re-bounce mid-air
	var hv := Vector3(player.velocity.x, 0.0, player.velocity.z) * HORIZONTAL_BOOST
	var wish: Vector3 = player.get_wish_dir()
	if wish.length() > 0.01:
		hv = wish * maxf(hv.length(), 6.5)
	player.velocity.x = hv.x
	player.velocity.z = hv.z
	player.velocity.y = BOUNCE_VELOCITY
	player.trampoline_arc = true
	_word(global_position + Vector3(0.0, 1.5, 0.0), "BOING!", Color(1.0, 0.85, 0.2))
