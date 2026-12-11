extends StaticBody3D
## Greybox shooting target. Falls flat when shot, pops back up after
## 2.5s. Lets the player prove the hitscan rifle in both camera views.

var _down := false
var _timer := 0.0

func _ready() -> void:
	add_to_group("target")
	collision_layer = 2
	collision_mask = 1

func on_shot() -> void:
	if _down:
		return
	_down = true
	_timer = 2.5
	var board := get_node_or_null("Board")
	if board != null:
		board.rotation.x = -1.5
	var main := get_tree().root.get_node_or_null("Main")
	if main != null:
		var map := main.get_node_or_null("Map")
		if map != null:
			map.call("spawn_word", global_position + Vector3(0.0, 2.2, 0.0), "THWACK!", Color(0.4, 0.95, 1.0))

func _process(delta: float) -> void:
	if _down:
		_timer -= delta
		if _timer <= 0.0:
			_down = false
			var board := get_node_or_null("Board")
			if board != null:
				board.rotation.x = 0.0
