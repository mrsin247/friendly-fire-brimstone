extends Node3D
## Friendly Fire & Brimstone — placeholder hitscan assault rifle.
## Fires along the player's shared aim ray (from the Head node, which
## this gun is a child of), so shots always go through the crosshair in
## both FPS and TPS. Full-auto, 30-round mag, tracer + hit marker.

const FIRE_INTERVAL: float = 0.092 # ~650 RPM
const MAG_SIZE: int = 30
const RELOAD_TIME: float = 1.4
const RANGE: float = 200.0
# Rifle speed multiplier. Later weapons (Gem's spec):
# Knife / Handgun 1.15x, Machine Gun 0.82x.
const SPEED_MULT: float = 1.0

var ammo: int = MAG_SIZE
var firing: bool = false

var _cooldown: float = 0.0
var _reloading: bool = false
var _reload_timer: float = 0.0
var _muzzle: Marker3D = null
var _tracer_mat: StandardMaterial3D = null

func _ready() -> void:
	_build_gun()
	_tracer_mat = StandardMaterial3D.new()
	_tracer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tracer_mat.albedo_color = Color(1.0, 0.95, 0.5)

func get_speed_mult() -> float:
	return SPEED_MULT

func set_firing(value: bool) -> void:
	firing = value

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

func _add_box(pos: Vector3, size: Vector3, mat: Material, outline_width: float) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	add_child(mi)
	# Inverted-hull outline copy.
	var o := MeshInstance3D.new()
	o.mesh = bm
	o.position = pos
	var om := ShaderMaterial.new()
	om.shader = preload("res://shaders/outline.gdshader")
	om.set_shader_parameter("outline_color", Color(0.07, 0.06, 0.12))
	om.set_shader_parameter("outline_width", outline_width)
	o.material_override = om
	add_child(o)

func _process(delta: float) -> void:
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
	var head := get_parent() as Node3D
	var origin: Vector3 = head.global_position
	var dir: Vector3 = -head.global_transform.basis.z
	var space := get_world_3d().direct_space_state
	var player := get_parent().get_parent() as CollisionObject3D
	# Mask 1|2: players (layer 1) + world/targets (layer 2). Own body
	# excluded by RID so you can't shoot yourself.
	var query := PhysicsRayQueryParameters3D.create(
		origin, origin + dir * RANGE, 1 | 2, [player.get_rid()])
	var hit := space.intersect_ray(query)
	var end: Vector3 = origin + dir * RANGE
	var hit_player := false
	if hit:
		end = hit["position"]
		var collider: Object = hit["collider"]
		var hud := _get_hud()
		if collider is Node and (collider as Node).is_in_group("target"):
			(collider as Node).call("on_shot")
			if hud != null:
				hud.call("flash_hit")
			_word(end, "PING!", Color(0.4, 0.95, 1.0))
		elif collider is Node and (collider as Node).is_in_group("player"):
			hit_player = true
			# Multiplayer hit: Net routes it to the host, which owns HP.
			# Headshot = hit in the top slice of the capsule.
			var victim := collider as Node3D
			var headshot: bool = end.y - victim.global_position.y > 1.35
			var net := _get_net()
			if net != null:
				net.call("report_player_hit", int(victim.get("peer_id")), headshot)
			if hud != null:
				hud.call("flash_hit")
			_word(end, "OW!", Color(1.0, 0.435, 0.38))
		else:
			if hud != null:
				hud.call("flash_hit")
			_word(end, "PING!", Color(0.4, 0.95, 1.0))
	_spawn_tracer(_muzzle.global_position, end)
	var net2 := _get_net()
	if net2 != null:
		net2.call("notify_shot", _muzzle.global_position, end, hit_player)
	_update_hud()


func _get_net() -> Node:
	var main := _main_scene()
	if main == null:
		return null
	return main.get_node_or_null("Net")

func _spawn_tracer(from: Vector3, to: Vector3) -> void:
	var dist: float = from.distance_to(to)
	if dist < 0.5:
		return
	var tracer := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.03, 0.03, 1.0)
	tracer.mesh = bm
	tracer.material_override = _tracer_mat
	tracer.position = (from + to) * 0.5
	var main := _main_scene()
	if main != null:
		main.add_child(tracer)
	tracer.look_at_from_position(tracer.position, to, Vector3.UP)
	tracer.scale = Vector3(1.0, 1.0, dist)
	var t := get_tree().create_timer(0.07)
	t.timeout.connect(_free_node.bind(tracer))

func _free_node(n: Node) -> void:
	if is_instance_valid(n):
		n.queue_free()
