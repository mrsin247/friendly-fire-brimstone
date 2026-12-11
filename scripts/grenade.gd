extends Node3D
## Friendly Fire & Brimstone — thrown grenade (v0.6 "boomers").
##
## Manual ballistics (gravity 22, same as everything else) with
## raycast bouncing off the world, Gem's 1.8s fuse that starts on
## the FIRST BOUNCE, and a comic
## KA-BOOM. Every peer simulates a visual copy; only the host's
## copy is authoritative for damage (Net.apply_explosion owns the
## falloff, self-damage, and knockback). In solo the local copy
## is authoritative. Manual physics instead of RigidBody3D keeps
## the arc identical everywhere and testable headless.

const Sfx := preload("res://scripts/sfx.gd")

const GRAVITY: float = 22.0
const FUSE_TIME: float = 1.8 # after first bounce (Gem)
const FUSE_FAILSAFE: float = 5.0 # never-bounced dud guard
const BOUNCE: float = 0.45 # restitution off walls/ground
const RADIUS: float = 0.09

var velocity: Vector3 = Vector3.ZERO
var attacker_id: int = 1
var authoritative: bool = false

var _fuse: float = -1.0 # -1 = not armed yet (no bounce)
var _age: float = 0.0
var _exploded: bool = false
var _visual: Node3D = null


func setup(origin: Vector3, vel: Vector3, p_attacker: int,
		p_authoritative: bool) -> void:
	global_position = origin
	velocity = vel
	attacker_id = p_attacker
	authoritative = p_authoritative


func _ready() -> void:
	_visual = Node3D.new()
	add_child(_visual)
	# Little dark pineapple with a coral band + pin ring.
	var body := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = RADIUS
	sm.height = RADIUS * 2.0
	sm.radial_segments = 12
	sm.rings = 8
	body.mesh = sm
	body.scale = Vector3(1.0, 1.15, 1.0)
	body.material_override = _toon(Color(0.20, 0.32, 0.20))
	_visual.add_child(body)
	var band := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.20, 0.05, 0.20)
	band.mesh = bm
	band.material_override = _toon(Color(1.0, 0.435, 0.380))
	_visual.add_child(band)
	var cap := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.035
	cm.bottom_radius = 0.035
	cm.height = 0.07
	cap.mesh = cm
	cap.position = Vector3(0, 0.13, 0)
	cap.material_override = _toon(Color(0.55, 0.56, 0.58))
	_visual.add_child(cap)


func _toon(color: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/toon.gdshader")
	m.set_shader_parameter("albedo", color)
	m.set_shader_parameter("ink_color", Color(0.07, 0.06, 0.12))
	return m


func _physics_process(delta: float) -> void:
	if _exploded:
		return
	_age += delta
	if _fuse >= 0.0:
		_fuse -= delta
		if _fuse <= 0.0:
			_explode()
			return
	elif _age > FUSE_FAILSAFE:
		_explode()
		return
	velocity.y -= GRAVITY * delta
	var step := velocity * delta
	var from := global_position
	var to := from + step
	# Bounce off the world (mask 2). Players/bots don't block it.
	var query := PhysicsRayQueryParameters3D.create(from, to, 2)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		if _fuse < 0.0:
			_fuse = FUSE_TIME # first bounce arms the fuse
		var normal: Vector3 = hit["normal"]
		global_position = (hit["position"] as Vector3) + normal * (RADIUS + 0.02)
		velocity = velocity.bounce(normal) * BOUNCE
		# Tangential friction so it settles instead of skating.
		var vn := normal * velocity.dot(normal)
		velocity = vn + (velocity - vn) * 0.75
		if velocity.length() < 0.8 and normal.y > 0.7:
			velocity = Vector3.ZERO
	else:
		global_position = to
	if _visual != null:
		_visual.rotate_x(delta * 7.0)
		_visual.rotate_z(delta * 4.0)
	if global_position.y < -25.0:
		# Into the pit: gone, no boom (fuse would be wasted anyway).
		queue_free()


func _explode() -> void:
	if _exploded:
		return
	_exploded = true
	var pos := global_position
	# Visuals on every peer: flash ball, word, puffs, boom, shake.
	var main := get_tree().root.get_node_or_null("Main")
	if main != null:
		var flash := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 2.0
		sm.radial_segments = 18
		sm.rings = 10
		flash.mesh = sm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(1.0, 0.62, 0.2, 0.9)
		flash.material_override = mat
		main.add_child(flash)
		flash.global_position = pos
		var tween := flash.create_tween()
		tween.set_parallel(true)
		tween.tween_property(flash, "scale", Vector3.ONE * 5.2, 0.28)
		tween.tween_property(mat, "albedo_color:a", 0.0, 0.34)
		tween.chain().tween_callback(flash.queue_free)
		var map := main.get_node_or_null("Map")
		if map != null:
			map.call("spawn_word", pos + Vector3(0, 1.2, 0),
				"KA-BOOM!", Color(1.0, 0.55, 0.2))
		var boom := AudioStreamPlayer3D.new()
		boom.stream = Sfx.stream("explosion")
		boom.volume_db = -4.0
		boom.max_distance = 95.0
		main.add_child(boom)
		boom.global_position = pos
		boom.play()
		boom.finished.connect(boom.queue_free)
		var local := get_tree().get_first_node_in_group("local_player")
		if local != null and local.has_method("add_shake"):
			var d: float = pos.distance_to((local as Node3D).global_position)
			if d < 16.0:
				local.call("add_shake", clampf(1.2 - d / 16.0, 0.0, 1.0))
	if authoritative:
		var net := main.get_node_or_null("Net") if main != null else null
		if net != null:
			net.call("apply_explosion", pos, attacker_id)
	queue_free()
