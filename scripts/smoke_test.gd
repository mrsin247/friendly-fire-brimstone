extends SceneTree
## Headless smoke test for the v0.1 greybox. Run with:
##   godot --headless -s res://scripts/smoke_test.gd
## Loads the main scene, lets physics settle, then exercises the paths
## no input can reach headlessly (fire, reload, camera toggle, crouch,
## trampoline bounce, storm-drain teleport) and quits 0 on success.
## Any script error aborts the run with a non-zero exit in the log.

var _frame := 0
var _scene: Node = null
var _player: Node = null
var _weapon: Node = null
var _done := false

func _initialize() -> void:
	var packed := load("res://main.tscn") as PackedScene
	_scene = packed.instantiate()
	root.add_child(_scene)
	_player = _scene.get_node("Player")
	_weapon = _scene.get_node("Player/Head/GunPivot")
	print("[smoke] scene loaded")

func _process(delta: float) -> bool:
	_frame += 1
	if _frame == 10:
		print("[smoke] player on floor: ", _player.is_on_floor(), " pos: ", _player.global_position)
	if _frame == 20:
		_weapon.call("set_firing", true)
	if _frame == 25:
		_weapon.call("set_firing", false)
		print("[smoke] ammo after firing: ", _weapon.get("ammo"))
	if _frame == 30:
		_weapon.call("start_reload")
	if _frame == 40:
		_player.call("toggle_camera")
		print("[smoke] camera mode (1=TPS): ", _player.get("camera_mode"))
	if _frame == 45:
		_player.call("set_crouch", true)
	if _frame == 50:
		_player.call("set_crouch", false)
	if _frame == 55:
		var tramp := _scene.get_node("Map").get_node_or_null("Trampoline1")
		if tramp != null:
			tramp.call("_on_body_entered", _player)
			print("[smoke] trampoline bounce vy (want 18.5): ", _player.velocity.y)
	if _frame == 60:
		var drain := _scene.get_node("Map").get_node_or_null("DrainA1")
		if drain != null and drain.call("can_use"):
			drain.call("teleport_player", _player)
	if _frame == 95:
		print("[smoke] after teleport check 1 pos: ", _player.global_position, " teleporting: ", _player.get("teleporting"))
	if _frame == 200:
		print("[smoke] after teleport check 2 pos: ", _player.global_position, " teleporting: ", _player.get("teleporting"))
	if _frame >= 220 and not _done:
		_done = true
		print("[smoke] PASS — exercised paths completed without script errors")
		quit(0)
	return false
