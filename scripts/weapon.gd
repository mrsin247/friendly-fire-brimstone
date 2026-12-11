extends Node3D
## Friendly Fire & Brimstone — hitscan assault rifle.
## Fires along the player's shared aim ray (from the Head node, which
## this gun is a child of), so shots always go through the crosshair
## in both FPS and TPS. Full-auto, 30-round mag.
##
## v0.4 shooting feedback (Ben on v0.3: "no visible bullets"):
## fat bright tracer that fades, muzzle flash, gun kick, a
## synthesized rifle crack, impact puff + comic word, damage
## numbers on bots, bigger hit marker. If you pull the trigger,
## the phone makes sure you know.

const Sfx := preload("res://scripts/sfx.gd")

const FIRE_INTERVAL: float = 0.092 # ~650 RPM
const MAG_SIZE: int = 30
const RELOAD_TIME: float = 1.4
const RANGE: float = 200.0
const DAMAGE_BODY: int = 24 # Gem's assault-rifle numbers
const DAMAGE_HEAD: int = 38
# Rifle speed multiplier. Later weapons (Gem's spec):
# Knife / Handgun 1.15x, Machine Gun 0.82x.
const SPEED_MULT: float = 1.0
const TRACER_THICKNESS: float = 0.09
const TRACER_LIFE: float = 0.13

var ammo: int = MAG_SIZE
var firing: bool = false

var _cooldown: float = 0.0
var _reloading: bool = false
var _reload_timer: float = 0.0
var _muzzle: Marker3D = null
var _flash: MeshInstance3D = null
var _flash_timer: float = 0.0
var _kick: float = 0.0
var _base_pos: Vector3 = Vector3.ZERO
var _shot_player: AudioStreamPlayer = null
var _view_parts: Array[MeshInstance3D] = [] # gun boxes (not the flash)


func _ready() -> void:
	_base_pos = position
	_build_gun()
	_shot_player = AudioStreamPlayer.new()
	_shot_player.stream = Sfx.shot_stream()
	_shot_player.volume_db = -6.0
	add_child(_shot_player)


func get_speed_mult() -> float:
	return SPEED_MULT


func set_firing(value: bool) -> void:
	firing = value


## FPS shows the viewmodel gun; TPS / remote players hold the
## character model's rifle instead, so hide these boxes (the
## muzzle flash and tracer origin stay where they are).
func set_viewmodel_visible(value: bool) -> void:
	for part in _view_parts:
		part.visible = value


func start_reload() -> void:
	if _reloading or ammo == MAG_SIZE:
		return
	_reloading = true
	_reload_timer = RELOAD_TIME
	_update_hud()


func _main_scene() -> Node:
	# The main scene root is a child of the window; this works both in a
	# normal project run and in a -s smoke-test main loop, where
	# get_tree().current_scene is null.
	return get_tree().root.get_node_or_null("Main")


func _get_hud() -> Node:
	var main := _main_scene()
	if main == null:
		return null
	return main.get_node_or_null("HUD")


func _get_net() -> Node:
	var main := _main_scene()
	if main == null:
		return null
	return main.get_node_or_null("Net")


func _update_hud() -> void:
	var hud := _get_hud()
	if hud != null:
		hud.call("set_ammo", ammo, MAG_SIZE, _reloading)


func _word(pos: Vector3, text: String, color: Color) -> void:
	var main := _main_scene()
	if main == null:
		return
	var map := main.get_node_or_null("Map")
	if map != null:
		map.call("spawn_word", pos, text, color)


func _build_gun() -> void:
	var gun_mat := ShaderMaterial.new()
	gun_mat.shader = preload("res://shaders/toon.gdshader")
	gun_mat.set_shader_parameter("albedo", Color(0.169, 0.176, 0.208))
	gun_mat.set_shader_parameter("ink_color", Color(0.07, 0.06, 0.12))
	var accent_mat := ShaderMaterial.new()
	accent_mat.shader = preload("res://shaders/toon.gdshader")
	accent_mat.set_shader_parameter("albedo", Color(1.0, 0.435, 0.380))
	accent_mat.set_shader_parameter("ink_color", Color(0.07, 0.06, 0.12))
	# Receiver, barrel, magazine, stock, sight — chunky greybox gun.
	_add_box(Vector3(0, 0, 0), Vector3(0.09, 0.14, 0.55), gun_mat, 0.03)
	_add_box(Vector3(0, 0.02, -0.42), Vector3(0.05, 0.05, 0.3), gun_mat, 0.02)
	_add_box(Vector3(0, -0.12, 0.05), Vector3(0.06, 0.16, 0.1), gun_mat, 0.02)
	_add_box(Vector3(0, -0.02, 0.32), Vector3(0.08, 0.12, 0.12), gun_mat, 0.02)
	_add_box(Vector3(0, 0.09, -0.05), Vector3(0.04, 0.05, 0.12), accent_mat, 0.015)
	_muzzle = Marker3D.new()
	_muzzle.position = Vector3(0, 0.02, -0.6)
	add_child(_muzzle)
	# Muzzle flash: unshaded star ball at the muzzle, shown for a
	# few frames per shot with random spin/scale.
	_flash = MeshInstance3D.new()
	_flash.name = "MuzzleFlash"
	var sm := SphereMesh.new()
	sm.radius = 0.16
	sm.height = 0.32
	_flash.mesh = sm
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = Color(1.0, 0.8, 0.25)
	_flash.material_override = fm
	_flash.position = _muzzle.position + Vector3(0, 0, -0.12)
	_flash.visible = false
	add_child(_flash)


func _add_box(pos: Vector3, size: Vector3, mat: Material, outline_width: float) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	add_child(mi)
	_view_parts.append(mi)
	var o := MeshInstance3D.new()
	o.mesh = bm
	o.position = pos
	var om := ShaderMaterial.new()
	om.shader = preload("res://shaders/outline.gdshader")
	om.set_shader_parameter("outline_color", Color(0.07, 0.06, 0.12))
	om.set_shader_parameter("outline_width", outline_width)
	o.material_override = om
	add_child(o)
	_view_parts.append(o)


func _process(delta: float) -> void:
	# Gun kick recovery + muzzle flash lifetime.
	if _kick > 0.001:
		_kick = move_toward(_kick, 0.0, delta * 1.6)
		position = _base_pos + Vector3(0, _kick * 0.35, _kick)
		rotation.x = _kick * 0.55
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0 and _flash != null:
			_flash.visible = false
	if _reloading:
		_reload_timer -= delta
		if _reload_timer <= 0.0:
			_reloading = false
			ammo = MAG_SIZE
			_update_hud()
		return
	if firing and _cooldown <= 0.0:
		_shoot()
		_cooldown = FIRE_INTERVAL
	_cooldown -= delta


func _shoot() -> void:
	if ammo <= 0:
		start_reload()
		return
	ammo -= 1
	# Feedback first: flash, kick, crack — even if the ray hits sky.
	if _flash != null:
		_flash.visible = true
		_flash.rotation.z = randf() * TAU
		var s := randf_range(0.85, 1.5)
		_flash.scale = Vector3(s, s, s * 1.8)
		_flash_timer = 0.045
	_kick = minf(_kick + 0.055, 0.11)
	if _shot_player != null:
		_shot_player.pitch_scale = randf_range(0.95, 1.06)
		_shot_player.play()
	var head := get_parent() as Node3D
	var origin: Vector3 = head.global_position
	var dir: Vector3 = -head.global_transform.basis.z
	var space := get_world_3d().direct_space_state
	var player := get_parent().get_parent() as CollisionObject3D
	# Mask 1|2: players/bots (layer 1) + world/targets (layer 2).
	# Own body excluded by RID so you can't shoot yourself.
	var query := PhysicsRayQueryParameters3D.create(
		origin, origin + dir * RANGE, 1 | 2, [player.get_rid()])
	var hit := space.intersect_ray(query)
	var end: Vector3 = origin + dir * RANGE
	var hit_player := false
	var hud := _get_hud()
	if hit:
		end = hit["position"]
		var collider: Object = hit["collider"]
		if collider is Node and (collider as Node).is_in_group("target"):
			(collider as Node).call("on_shot")
			if hud != null:
				hud.call("flash_hit")
		elif collider is Node and (collider as Node).is_in_group("bot"):
			hit_player = true
			var victim := collider as Node3D
			var headshot: bool = end.y - victim.global_position.y > 1.35
			var net := _get_net()
			if net != null:
				net.call("report_bot_hit", int(victim.get("bot_id")), headshot)
			if hud != null:
				hud.call("flash_hit", headshot)
			_word(end + Vector3(0, 0.35, 0),
				"%d!" % (DAMAGE_HEAD if headshot else DAMAGE_BODY),
				Color(1.0, 0.85, 0.25) if headshot else Color(1.0, 0.55, 0.4))
			spawn_impact(self, end, Color(1.0, 0.45, 0.35))
		elif collider is Node and (collider as Node).is_in_group("player"):
			hit_player = true
			# Multiplayer hit: Net routes it to the host, which owns HP.
			var victim2 := collider as Node3D
			var headshot2: bool = end.y - victim2.global_position.y > 1.35
			var net2 := _get_net()
			if net2 != null:
				net2.call("report_player_hit", int(victim2.get("peer_id")), headshot2)
			if hud != null:
				hud.call("flash_hit", headshot2)
			_word(end, "OW!", Color(1.0, 0.435, 0.38))
			spawn_impact(self, end, Color(1.0, 0.45, 0.35))
		else:
			_word(end, "PING!", Color(0.4, 0.95, 1.0))
			spawn_impact(self, end, Color(0.95, 0.9, 0.7))
	spawn_tracer(_main_scene(), _muzzle.global_position, end,
		Color(1.0, 0.82, 0.2), TRACER_THICKNESS)
	var net3 := _get_net()
	if net3 != null:
		net3.call("notify_shot", _muzzle.global_position, end, hit_player)
	_update_hud()


## Fat bright tracer that fades out. Static so bots and remote-shot
## rendering share the exact same look. `parent` is any node in the
## tree (tracers live in world space under it).
static func spawn_tracer(parent: Node, from: Vector3, to: Vector3,
		color: Color, thickness: float) -> void:
	if parent == null:
		return
	var dist: float = from.distance_to(to)
	if dist < 0.5:
		return
	var tracer := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(thickness, thickness, 1.0)
	tracer.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	tracer.material_override = mat
	parent.add_child(tracer)
	tracer.global_position = (from + to) * 0.5
	if tracer.global_position.distance_to(to) > 0.01:
		tracer.look_at(to, Vector3.UP)
	tracer.scale = Vector3(1.0, 1.0, dist)
	var tween := tracer.create_tween()
	tween.tween_property(mat, "albedo_color:a", 0.0, TRACER_LIFE)
	tween.tween_callback(tracer.queue_free)


## Impact puff: small ball that pops and fades at the hit point.
static func spawn_impact(any_node: Node, pos: Vector3, color: Color) -> void:
	if any_node == null:
		return
	var main := any_node.get_tree().root.get_node_or_null("Main")
	if main == null:
		return
	var puff := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.14
	sm.height = 0.28
	puff.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	puff.material_override = mat
	main.add_child(puff)
	puff.global_position = pos
	var tween := puff.create_tween()
	tween.set_parallel(true)
	tween.tween_property(puff, "scale", Vector3.ONE * 2.6, 0.16)
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.16)
	tween.chain().tween_callback(puff.queue_free)
