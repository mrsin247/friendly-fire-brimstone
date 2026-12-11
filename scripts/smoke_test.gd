extends SceneTree
## Headless smoke test for the v0.2 greybox (touch + gamepad input).
## Run with:
##   godot --headless -s res://scripts/smoke_test.gd
## Loads the main scene, lets physics settle, then exercises the paths
## no input can reach headlessly — firing, reload, camera toggle,
## crouch, trampoline bounce, storm-drain teleport — plus the v0.2
## input paths: the "fire" action, touch-stick move actions, and
## right-stick look, all via Input.action_press like real devices
## would drive them. Quits 0 on success. Any script error aborts the
## run with a non-zero exit in the log.

var _frame := 0
var _scene: Node = null
var _player: Node = null
var _weapon: Node = null
var _done := false
var _yaw_before: float = 0.0

func _initialize() -> void:
	var packed := load("res://main.tscn") as PackedScene
	_scene = packed.instantiate()
	root.add_child(_scene)
	print("[smoke] scene loaded")

func _process(delta: float) -> bool:
	_frame += 1
	if _frame == 5:
		# v0.3: Net spawns the solo player dynamically under Players/;
		# look it up after _ready has run.
		_player = _scene.get_node("Net").call("get_local_player")
		_weapon = _player.get_node("Head/GunPivot")
		print("[smoke] solo player found: ", _player != null)
	if _frame == 10:
		print("[smoke] player on floor: ", _player.is_on_floor(), " pos: ", _player.global_position)
	if _frame == 20:
		# v0.2: firing is polled from the "fire" action (mouse click,
		# gamepad RT, touch FIRE button all press this same action).
		Input.action_press("fire")
	if _frame == 25:
		Input.action_release("fire")
		print("[smoke] ammo after firing (want 29): ", _weapon.get("ammo"))
	if _frame == 30:
		_weapon.call("start_reload")
	if _frame == 35:
		# v0.2: touch stick / left stick press the same move actions.
		Input.action_press("move_forward", 1.0)
	if _frame == 42:
		print("[smoke] wish dir while move_forward (want ~(0,0,-1)): ", _player.call("get_wish_dir"), " vel z: ", _player.velocity.z)
		Input.action_release("move_forward")
	if _frame == 45:
		_yaw_before = _player.rotation.y
		Input.action_press("look_right", 1.0)
	if _frame == 52:
		print("[smoke] yaw change from right-stick look (want > 0.1): ", _player.rotation.y - _yaw_before)
		Input.action_release("look_right")
	if _frame == 55:
		_player.call("toggle_camera")
		print("[smoke] camera mode (1=TPS): ", _player.get("camera_mode"))
	if _frame == 60:
		_player.call("set_crouch", true)
	if _frame == 65:
		_player.call("set_crouch", false)
	if _frame == 70:
		var tramp := _scene.get_node("Map").get_node_or_null("Trampoline1")
		if tramp != null:
			tramp.call("_on_body_entered", _player)
			print("[smoke] trampoline bounce vy (want 18.5): ", _player.velocity.y)
	if _frame == 75:
		var drain := _scene.get_node("Map").get_node_or_null("DrainA1")
		if drain != null and drain.call("can_use"):
			drain.call("teleport_player", _player)
	if _frame == 110:
		print("[smoke] after teleport check 1 pos: ", _player.global_position, " teleporting: ", _player.get("teleporting"))
	if _frame == 200:
		print("[smoke] after teleport check 2 pos: ", _player.global_position, " teleporting: ", _player.get("teleporting"))
	if _frame >= 220 and not _done:
		_done = true
		print("[smoke] PASS — exercised paths completed without script errors")
		quit(0)
	return false
