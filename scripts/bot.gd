extends CharacterBody3D
## Friendly Fire & Brimstone — bot fighter (v0.4).
##
## Toon capsule in crimson (a color no player palette entry uses)
## with a BOT-n name tag, a visor stripe and a chunky gun so it
## reads as a bad guy at distance. Two modes:
##   simulated — solo / host: full AI here (roam the road graph,
##     engage players in sight, strafe, burst-fire with human-ish
##     inaccuracy and reaction delay, die and respawn).
##   puppet — multiplayer client: no AI, no physics; the host's
##     bot_state broadcasts feed set_target_state() and _process
##     lerps, exactly like remote players.
##
## Damage numbers are Gem's assault rifle: 24 body / 38 head, both
## ways. HP/death/respawn authority lives with the simulator (solo
## or host); this node reports events up through the Bots manager.

const WeaponFx := preload("res://scripts/weapon.gd")
const Sfx := preload("res://scripts/sfx.gd")

# --- tuning (named constants, README table) ---
const MAX_HP: int = 100
const DAMAGE_BODY: int = 24
const DAMAGE_HEAD: int = 38
const ROAM_SPEED: float = 4.2
const ENGAGE_SPEED: float = 4.8
const SIGHT_RANGE: float = 60.0
const FIRE_RANGE: float = 55.0
const PREFERRED_RANGE: float = 16.0 # strafe orbit distance
const REACTION_TIME: float = 0.45 # s before first burst after spotting you
const BURST_MIN: int = 4
const BURST_MAX: int = 7
const BURST_INTERVAL: float = 0.14 # s between bot shots (player rifle: 0.092)
const BURST_PAUSE_MIN: float = 0.7
const BURST_PAUSE_MAX: float = 1.2
const SPREAD_DEGREES: float = 2.1 # aim cone half-angle; human, not aimbot
const RESPAWN_TIME: float = 4.0
const GRAVITY: float = 22.0 # same as the player (Gem's number)
const BOT_COLOR := Color(0.843, 0.149, 0.239) # crimson #D7263D
const TRACER_COLOR := Color(1.0, 0.35, 0.25)

var bot_id: int = 1
var display_name: String = "BOT-1"
var simulated: bool = true
var hp: int = MAX_HP
var alive: bool = true

var _manager: Node = null # scripts/bots.gd
var _body_mesh: MeshInstance3D = null
var _body_mat: ShaderMaterial = null
var _name_tag: Label3D = null
var _flash_timer: float = 0.0
var _shot_player: AudioStreamPlayer3D = null

# AI state (simulated only)
var _target: Node3D = null
var _scan_timer: float = 0.0
var _reaction_timer: float = 0.0
var _burst_left: int = 0
var _burst_pause: float = 0.0
var _fire_timer: float = 0.0
var _strafe_dir: float = 1.0
var _strafe_timer: float = 0.0
var _waypoint_idx: int = -1
var _prev_waypoint_idx: int = -1
var _waypoint_timer: float = 0.0
var _respawn_timer: float = 0.0
var _aggro_peer: int = 0 # peer who shot us; hunt them back
var _path: Array[Vector3] = [] # waypoint route when steering sticks
var _path_idx: int = 0
var _stuck_sample_timer: float = 0.0
var _stuck_last_pos: Vector3 = Vector3.ZERO
var _path_cooldown: float = 0.0
var _no_los_timer: float = 0.0

# Puppet interpolation targets (client only)
var _target_pos: Vector3 = Vector3.ZERO
var _target_yaw: float = 0.0
var _has_target: bool = false


func setup(p_bot_id: int, p_simulated: bool, manager: Node) -> void:
	bot_id = p_bot_id
	display_name = "BOT-%d" % p_bot_id
	simulated = p_simulated
	_manager = manager


func _ready() -> void:
	add_to_group("bot")
	collision_layer = 1 # same layer as players: hitscan rays find us
	collision_mask = 2 # world only; we pass through players/bots
	floor_snap_length = 0.3
	var cs := CollisionShape3D.new()
	var cap_shape := CapsuleShape3D.new()
	cap_shape.radius = 0.4
	cap_shape.height = 1.7
	cs.shape = cap_shape
	cs.position = Vector3(0.0, 0.85, 0.0)
	add_child(cs)
	# Body: crimson toon capsule.
	_body_mesh = MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.4
	cap.height = 1.7
	_body_mesh.mesh = cap
	_body_mesh.position = Vector3(0.0, 0.85, 0.0)
	_body_mat = ShaderMaterial.new()
	_body_mat.shader = preload("res://shaders/toon.gdshader")
	_body_mat.set_shader_parameter("albedo", BOT_COLOR)
	_body_mat.set_shader_parameter("ink_color", Color(0.07, 0.06, 0.12))
	_body_mesh.material_override = _body_mat
	add_child(_body_mesh)
	# Visor stripe + chunky gun so facing reads at distance.
	var dark := ShaderMaterial.new()
	dark.shader = preload("res://shaders/toon.gdshader")
	dark.set_shader_parameter("albedo", Color(0.10, 0.10, 0.14))
	dark.set_shader_parameter("ink_color", Color(0.07, 0.06, 0.12))
	var visor := MeshInstance3D.new()
	var vb := BoxMesh.new()
	vb.size = Vector3(0.55, 0.16, 0.2)
	visor.mesh = vb
	visor.position = Vector3(0.0, 1.42, -0.32)
	visor.material_override = dark
	add_child(visor)
	var gun := MeshInstance3D.new()
	var gb := BoxMesh.new()
	gb.size = Vector3(0.12, 0.16, 0.85)
	gun.mesh = gb
	gun.position = Vector3(0.28, 1.15, -0.55)
	gun.material_override = dark
	add_child(gun)
	# Antenna ball: silly silhouette, easy to spot.
	var ant := MeshInstance3D.new()
	var ab := BoxMesh.new()
	ab.size = Vector3(0.05, 0.45, 0.05)
	ant.mesh = ab
	ant.position = Vector3(0.0, 1.9, 0.0)
	ant.material_override = dark
	add_child(ant)
	var ball := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.13
	sm.height = 0.26
	ball.mesh = sm
	ball.position = Vector3(0.0, 2.18, 0.0)
	var ball_mat := StandardMaterial3D.new()
	ball_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ball_mat.albedo_color = Color(0.965, 0.886, 0.498)
	ball.material_override = ball_mat
	add_child(ball)
	# Name tag with live HP.
	_name_tag = Label3D.new()
	_name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_tag.position = Vector3(0.0, 2.55, 0.0)
	_name_tag.font_size = 64
	_name_tag.pixel_size = 0.006
	_name_tag.modulate = Color(1.0, 0.55, 0.45)
	_name_tag.outline_size = 12
	_name_tag.outline_modulate = Color(0.07, 0.06, 0.12)
	add_child(_name_tag)
	_update_tag()
	_shot_player = AudioStreamPlayer3D.new()
	_shot_player.stream = Sfx.shot_stream()
	_shot_player.volume_db = -14.0
	_shot_player.max_distance = 70.0
	_shot_player.position = Vector3(0.0, 1.3, 0.0)
	add_child(_shot_player)
	if not simulated:
		set_physics_process(false)
		_target_pos = global_position
		_target_yaw = rotation.y


func _update_tag() -> void:
	if _name_tag == null:
		return
	_name_tag.text = "%s  %d" % [display_name, hp] if alive else "%s DOWN" % display_name


func eye_pos() -> Vector3:
	return global_position + Vector3(0.0, 1.5, 0.0)


func muzzle_pos() -> Vector3:
	return global_position + Vector3(0.0, 1.2, 0.0) - global_transform.basis.z * 0.9


# ------------------------------------------------------------ damage

## Simulated side only. Returns true if this hit killed the bot.
func take_damage(dmg: int, attacker_peer: int) -> bool:
	if not alive:
		return false
	hp = maxi(0, hp - dmg)
	_flash()
	_update_tag()
	if attacker_peer != 0:
		_aggro_peer = attacker_peer
		# Getting shot snaps attention to the shooter, fast.
		if _manager != null:
			var shooter: Node = _manager.call("player_node", attacker_peer)
			if shooter != null and shooter is Node3D and bool(shooter.get("alive")):
				_target = shooter as Node3D
				_reaction_timer = minf(_reaction_timer, 0.2)
	if hp <= 0:
		_die()
		return true
	return false


func _die() -> void:
	alive = false
	hp = 0
	velocity = Vector3.ZERO
	_target = null
	_respawn_timer = RESPAWN_TIME
	_set_collision_enabled(false)
	_update_tag()
	# Comic flop: tip over backwards.
	var tween := create_tween()
	tween.tween_property(self, "rotation:x", -PI * 0.5, 0.35) \
		.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	var main := get_tree().root.get_node_or_null("Main")
	if main != null:
		var map := main.get_node_or_null("Map")
		if map != null:
			map.call("spawn_word", global_position + Vector3(0.0, 2.0, 0.0),
				"DOWN!", Color(1.0, 0.435, 0.38))


func respawn_at(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	rotation = Vector3(0.0, rotation.y, 0.0)
	hp = MAX_HP
	alive = true
	_target = null
	_aggro_peer = 0
	_path.clear()
	_path_idx = 0
	_waypoint_idx = -1
	_target_pos = pos
	_has_target = true
	_set_collision_enabled(true)
	_update_tag()


func _set_collision_enabled(enabled: bool) -> void:
	for child in get_children():
		if child is CollisionShape3D:
			(child as CollisionShape3D).disabled = not enabled


func _flash() -> void:
	# Visible hit reaction: white flash + scale pop.
	_flash_timer = 0.12
	if _body_mat != null:
		_body_mat.set_shader_parameter("albedo", Color(1, 1, 1))
	scale = Vector3.ONE * 1.1


# ------------------------------------------------------------ puppet

func set_target_state(pos: Vector3, yaw: float, p_hp: int, p_alive: bool) -> void:
	_target_pos = pos
	_target_yaw = yaw
	if p_hp < hp and p_alive:
		_flash()
	if p_alive and not alive:
		respawn_at(pos)
	elif not p_alive and alive:
		hp = 0
		_die()
	hp = p_hp
	_update_tag()
	if not _has_target:
		_has_target = true
		global_position = pos
		rotation.y = yaw


func _process(delta: float) -> void:
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0:
			if _body_mat != null:
				_body_mat.set_shader_parameter("albedo", BOT_COLOR)
			scale = Vector3.ONE
	if simulated:
		return
	if _has_target and alive:
		var t := 1.0 - exp(-14.0 * delta)
		global_position = global_position.lerp(_target_pos, t)
		rotation.y = lerp_angle(rotation.y, _target_yaw, t)


# ---------------------------------------------------------------- AI

func _physics_process(delta: float) -> void:
	if not simulated:
		return
	if not alive:
		_respawn_timer -= delta
		if _respawn_timer <= 0.0 and _manager != null:
			_manager.call("respawn_bot", self)
		return
	if global_position.y < -20.0:
		# Fell into a pit / off the chunk: death + respawn, same
		# as a player.
		if _manager != null:
			_manager.call("on_bot_fell", self)
		return
	var ai_on: bool = _manager == null or bool(_manager.get("ai_enabled"))
	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = 0.2
		if ai_on:
			_acquire_target()
	_path_cooldown -= delta
	var wish := Vector3.ZERO
	var speed := ROAM_SPEED
	var face_dir := Vector3.ZERO
	var has_target: bool = ai_on and _target != null and is_instance_valid(_target) \
			and bool(_target.get("alive"))
	if has_target:
		var to_t: Vector3 = _target.global_position - global_position
		to_t.y = 0.0
		var dist := to_t.length()
		_update_firing(delta, dist)
		if _has_los(_target):
			_no_los_timer = 0.0
		else:
			_no_los_timer += delta
			# Target ducked into a house: route through the
			# waypoint graph (doorways) instead of hugging the wall.
			if _no_los_timer > 2.5 and _path.is_empty() and _path_cooldown <= 0.0:
				_start_path_to(_target.global_position)
	if not _path.is_empty():
		# Following a waypoint route (doorways, bridges, interiors).
		var goal: Vector3 = _path[_path_idx]
		var to_goal := goal - global_position
		to_goal.y = 0.0
		if to_goal.length() < 1.4:
			_path_idx += 1
			if _path_idx >= _path.size():
				_path.clear()
				_path_idx = 0
			else:
				to_goal = _path[_path_idx] - global_position
				to_goal.y = 0.0
		if not _path.is_empty():
			wish = to_goal.normalized()
			speed = ENGAGE_SPEED
	elif has_target:
		var to_t2: Vector3 = _target.global_position - global_position
		to_t2.y = 0.0
		var dist2 := to_t2.length()
		face_dir = to_t2.normalized()
		# Strafe orbit at preferred range.
		_strafe_timer -= delta
		if _strafe_timer <= 0.0:
			_strafe_timer = randf_range(1.4, 2.8)
			_strafe_dir = -_strafe_dir if randf() < 0.7 else _strafe_dir
		var radial := clampf((dist2 - PREFERRED_RANGE) / 9.0, -1.0, 1.0)
		var tangent := Vector3(-face_dir.z, 0.0, face_dir.x) * _strafe_dir
		wish = face_dir * radial + tangent * 0.85
		speed = ENGAGE_SPEED
	elif ai_on:
		wish = _roam_wish(delta)
	# Stuck detection: trying to move but going nowhere (wall,
	# crate, house corner) -> route via waypoints.
	_stuck_sample_timer -= delta
	if _stuck_sample_timer <= 0.0:
		var moved := global_position.distance_to(_stuck_last_pos)
		_stuck_last_pos = global_position
		_stuck_sample_timer = 1.0
		if wish.length() > 0.01 and moved < 0.6 and (ai_on or not _path.is_empty()):
			if not _path.is_empty():
				# Wedged on furniture mid-route: skip to the next
				# waypoint instead of pushing forever.
				_path_idx += 1
				if _path_idx >= _path.size():
					_path.clear()
					_path_idx = 0
			elif _path_cooldown <= 0.0:
				if has_target:
					_start_path_to(_target.global_position)
				elif _manager != null:
					_waypoint_idx = -1
					_start_path_to(_manager.call("waypoint_pos",
						_manager.call("next_waypoint", -1, -1, global_position)))
	if wish.length() > 0.01:
		wish = wish.normalized()
		if not _ground_ahead(wish):
			# Void edge ahead: slide along it instead of falling in.
			var side := Vector3(-wish.z, 0.0, wish.x)
			wish = side if _ground_ahead(side) else -side
			if not _ground_ahead(wish):
				wish = Vector3.ZERO
	if face_dir == Vector3.ZERO and wish.length() > 0.01:
		face_dir = wish
	if face_dir.length() > 0.01:
		var want_yaw := atan2(-face_dir.x, -face_dir.z)
		rotation.y = lerp_angle(rotation.y, want_yaw, 1.0 - exp(-8.0 * delta))
	if is_on_floor():
		velocity.x = move_toward(velocity.x, wish.x * speed, 40.0 * delta)
		velocity.z = move_toward(velocity.z, wish.z * speed, 40.0 * delta)
		velocity.y = -0.5
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()


func _start_path_to(dest: Vector3) -> void:
	if _manager == null:
		return
	var pts: Array = _manager.call("find_path", global_position, dest)
	if pts.size() < 2:
		_path_cooldown = 3.0
		return
	follow_path(pts)


## Walk a list of world points (waypoint route). Public so the
## smoke test can prove doorway pathing directly.
func follow_path(points: Array) -> void:
	_path.clear()
	for p in points:
		_path.append(p)
	_path_idx = 0
	_path_cooldown = 6.0


func _ground_ahead(dir: Vector3) -> bool:
	var from := global_position + dir * 1.6 + Vector3(0.0, 2.0, 0.0)
	var query := PhysicsRayQueryParameters3D.create(
		from, from + Vector3(0.0, -5.0, 0.0), 2, [get_rid()])
	return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _has_los(to_node: Node3D) -> bool:
	var from := eye_pos()
	var to := to_node.global_position + Vector3(0.0, 1.2, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, to, 2, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return true
	# A wall well short of the player blocks sight.
	return (hit["position"] as Vector3).distance_to(from) >= from.distance_to(to) - 0.6


func _acquire_target() -> void:
	var best: Node3D = null
	var best_dist := SIGHT_RANGE
	for p in get_tree().get_nodes_in_group("player"):
		if not bool(p.get("alive")):
			continue
		var pn := p as Node3D
		var d := global_position.distance_to(pn.global_position)
		var limit := SIGHT_RANGE
		if int(p.get("peer_id")) == _aggro_peer:
			limit = SIGHT_RANGE * 1.6 # hunt whoever shot us
		if d < best_dist or (d < limit and best == null):
			if _has_los(pn):
				best = pn
				best_dist = d
	if best != _target:
		_target = best
		if best != null:
			_reaction_timer = REACTION_TIME
			_burst_left = 0
			_burst_pause = 0.0


func _roam_wish(delta: float) -> Vector3:
	if _manager == null:
		return Vector3.ZERO
	_waypoint_timer -= delta
	if _waypoint_idx < 0 or _waypoint_timer <= 0.0:
		_pick_waypoint()
	var wp: Vector3 = _manager.call("waypoint_pos", _waypoint_idx)
	var to_wp := wp - global_position
	to_wp.y = 0.0
	if to_wp.length() < 2.0:
		_pick_waypoint()
		wp = _manager.call("waypoint_pos", _waypoint_idx)
		to_wp = wp - global_position
		to_wp.y = 0.0
	return to_wp.normalized()


func _pick_waypoint() -> void:
	var next_idx: int = _manager.call("next_waypoint", _waypoint_idx, _prev_waypoint_idx, global_position)
	_prev_waypoint_idx = _waypoint_idx
	_waypoint_idx = next_idx
	_waypoint_timer = 14.0


func _update_firing(delta: float, dist: float) -> void:
	if dist > FIRE_RANGE or not _has_los(_target):
		_reaction_timer = maxf(_reaction_timer, 0.25)
		return
	if _reaction_timer > 0.0:
		_reaction_timer -= delta
		return
	if _burst_pause > 0.0:
		_burst_pause -= delta
		return
	_fire_timer -= delta
	if _fire_timer > 0.0:
		return
	_fire_timer = BURST_INTERVAL
	if _burst_left <= 0:
		_burst_left = randi_range(BURST_MIN, BURST_MAX)
	_burst_left -= 1
	_shoot_at_target(dist)
	if _burst_left <= 0:
		_burst_pause = randf_range(BURST_PAUSE_MIN, BURST_PAUSE_MAX)


func _shoot_at_target(dist: float) -> void:
	var from := muzzle_pos()
	var aim := _target.global_position + Vector3(0.0, 1.25, 0.0)
	# Slight lead, imperfect — human-ish tracking.
	if _target is CharacterBody3D:
		aim += (_target as CharacterBody3D).velocity * randf_range(0.05, 0.16)
	# Spread cone: offset grows with distance; sprinting targets are
	# harder to hit.
	var spread := dist * tan(deg_to_rad(SPREAD_DEGREES))
	if _target is CharacterBody3D:
		var tv: Vector3 = (_target as CharacterBody3D).velocity
		if Vector3(tv.x, 0.0, tv.z).length() > 7.0:
			spread *= 1.45
	var right := global_transform.basis.x
	aim += right * randf_range(-spread, spread)
	aim += Vector3.UP * randf_range(-spread, spread) * 0.7
	var dir := (aim - from).normalized()
	var query := PhysicsRayQueryParameters3D.create(
		from, from + dir * 120.0, 1 | 2, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var end := from + dir * 120.0
	var hit_player := false
	if not hit.is_empty():
		end = hit["position"]
		var collider: Object = hit["collider"]
		if collider is Node and (collider as Node).is_in_group("player"):
			hit_player = true
			var victim := collider as Node3D
			var headshot: bool = end.y - victim.global_position.y > 1.35
			if _manager != null:
				_manager.call("on_bot_hit_player", bot_id,
					int(victim.get("peer_id")), DAMAGE_HEAD if headshot else DAMAGE_BODY)
	WeaponFx.spawn_tracer(get_parent(), from, end, TRACER_COLOR, 0.07)
	if _shot_player != null:
		_shot_player.pitch_scale = randf_range(0.92, 1.05)
		_shot_player.play()
	if _manager != null:
		_manager.call("on_bot_shot", from, end, hit_player)
