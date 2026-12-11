extends Node3D
## Friendly Fire & Brimstone — pickup manager (v0.6).
##
## Places the arena pickups (machine guns + grenade refills),
## grants them to the local player on walk-over, and runs the
## respawn timers. Solo: all local. Multiplayer: the taker tells
## Net, the host broadcasts availability and owns the respawn
## timer, so a pickup vanishes/returns for everyone together.
## Bots don't pick things up (they have their own guns).

const PickupScript := preload("res://scripts/pickup.gd")

const RESPAWN_TIME: float = 20.0
# [kind, position] — streets and the mall, clear of pits/houses.
const PLACEMENTS: Array = [
	["mg", Vector3(-8, 0, -6)], # cul-de-sac north road, center stage
	["mg", Vector3(-30, 0, -64)], # inside the strip mall
	["grenades", Vector3(20, 0, -20)],
	["grenades", Vector3(-20, 0, 20)],
	["grenades", Vector3(52, 0, 14)],
]

var _pickups: Dictionary = {} # id -> pickup node
var _timers: Dictionary = {} # id -> seconds until respawn (solo/host)


func _ready() -> void:
	for i in PLACEMENTS.size():
		var kind: String = PLACEMENTS[i][0]
		var pos: Vector3 = PLACEMENTS[i][1]
		var p: Area3D = PickupScript.new()
		p.setup(i, kind, self)
		p.name = "Pickup%d" % i
		add_child(p)
		p.global_position = pos
		_pickups[i] = p


func _net() -> Node:
	return get_parent().get_node_or_null("Net")


func _hud() -> Node:
	return get_parent().get_node_or_null("HUD")


func get_pickup(pickup_id: int) -> Node:
	return _pickups.get(pickup_id, null)


## Local player walked over a pickup. Grant first (only consume
## if it actually helps), then tell Net for sync/respawn.
func on_local_pickup(pickup: Node) -> void:
	var player := get_tree().get_first_node_in_group("local_player")
	if player == null or not bool(player.get("alive")):
		return
	var weapon: Node = player.get_node_or_null("Head/GunPivot")
	if weapon == null:
		return
	var kind := String(pickup.get("kind"))
	var hud := _hud()
	if kind == "mg":
		if bool(weapon.get("owned").get("mg", false)) \
				and int(weapon.get("ammo").get("mg", 0)) >= 75:
			return # already carrying a full machine gun
		weapon.call("grant", "mg")
		if hud != null:
			hud.call("show_message", "MACHINE GUN! D-pad / SWAP to switch", 3.0)
	else:
		if int(weapon.get("grenades")) >= 2:
			return # pockets full (Gem: 2 carried)
		weapon.call("add_grenades", 2)
		if hud != null:
			hud.call("show_message",
				"GRENADES refilled (hold R1 / G, release to throw)", 3.0)
	var pid := int(pickup.get("pickup_id"))
	set_available(pid, false)
	var net := _net()
	if net != null:
		net.call("notify_pickup_taken", pid)
	else:
		_timers[pid] = RESPAWN_TIME


func is_available(pickup_id: int) -> bool:
	var p: Node = _pickups.get(pickup_id, null)
	return p != null and bool(p.get("available"))


func set_available(pickup_id: int, value: bool) -> void:
	var p: Node = _pickups.get(pickup_id, null)
	if p != null:
		p.call("set_available", value)
	if value:
		_timers.erase(pickup_id)


## Host/solo: start the respawn clock for a taken pickup.
func start_respawn_timer(pickup_id: int) -> void:
	_timers[pickup_id] = RESPAWN_TIME


func _process(delta: float) -> void:
	if _timers.is_empty():
		return
	var done: Array = []
	for pid in _timers:
		_timers[pid] = float(_timers[pid]) - delta
		if float(_timers[pid]) <= 0.0:
			done.append(pid)
	for pid in done:
		_timers.erase(pid)
		set_available(int(pid), true)
		var net := _net()
		if net != null:
			net.call("notify_pickup_respawned", int(pid))
