extends Area3D
## Friendly Fire & Brimstone — arena pickup (v0.6).
##
## Walk-over pickup: machine gun or grenade refill, floating and
## spinning over a glow ring with a label so it reads across the
## street. The Pickups manager (scripts/pickups.gd) owns placement,
## granting, and respawn; Net syncs availability in multiplayer
## (host decides, everyone sees it vanish/return).

var pickup_id: int = 0
var kind: String = "mg" # "mg" | "grenades"
var available: bool = true

var _visual: Node3D = null
var _label: Label3D = null
var _time: float = 0.0
var _manager: Node = null


func setup(p_id: int, p_kind: String, manager: Node) -> void:
	pickup_id = p_id
	kind = p_kind
	_manager = manager


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1 # players + bots live on layer 1
	monitoring = true
	var cs := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 1.35
	cs.shape = sphere
	cs.position = Vector3(0, 1.0, 0)
	add_child(cs)
	_visual = Node3D.new()
	_visual.position = Vector3(0, 1.05, 0)
	add_child(_visual)
	if kind == "mg":
		_build_mg_visual()
	else:
		_build_grenade_visual()
	# Glow ring on the ground.
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.85
	tm.outer_radius = 1.0
	tm.rings = 28
	tm.ring_segments = 8
	ring.mesh = tm
	ring.position = Vector3(0, 0.06, 0)
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.albedo_color = Color(1.0, 0.85, 0.25, 0.75)
	ring.material_override = rm
	add_child(ring)
	_label = Label3D.new()
	_label.text = "MACHINE GUN" if kind == "mg" else "GRENADES +2"
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.position = Vector3(0, 1.95, 0)
	_label.font_size = 56
	_label.pixel_size = 0.005
	_label.modulate = Color(1.0, 0.886, 0.498)
	_label.outline_size = 12
	_label.outline_modulate = Color(0.07, 0.06, 0.12)
	add_child(_label)
	body_entered.connect(_on_body_entered)


func _toon(color: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/toon.gdshader")
	m.set_shader_parameter("albedo", color)
	m.set_shader_parameter("ink_color", Color(0.07, 0.06, 0.12))
	return m


func _box(pos: Vector3, size: Vector3, color: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = _toon(color)
	_visual.add_child(mi)


func _build_mg_visual() -> void:
	var gunmetal := Color(0.169, 0.176, 0.208)
	_box(Vector3(0, 0, 0.02), Vector3(0.12, 0.18, 0.72), gunmetal)
	_box(Vector3(0, 0.02, -0.55), Vector3(0.07, 0.07, 0.36), gunmetal)
	_box(Vector3(0, -0.02, 0.44), Vector3(0.10, 0.15, 0.16), Color(0.45, 0.30, 0.18))
	_box(Vector3(0, 0.14, -0.02), Vector3(0.04, 0.06, 0.30), gunmetal)
	var drum := MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = 0.13
	dm.bottom_radius = 0.13
	dm.height = 0.09
	dm.radial_segments = 16
	drum.mesh = dm
	drum.position = Vector3(0, -0.17, -0.02)
	drum.rotation.z = PI * 0.5
	drum.material_override = _toon(Color(1.0, 0.435, 0.380))
	_visual.add_child(drum)


func _build_grenade_visual() -> void:
	for offset in [Vector3(-0.16, 0, 0), Vector3(0.16, 0.05, 0.08),
			Vector3(0, -0.05, -0.16)]:
		var body := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.13
		sm.height = 0.26
		sm.radial_segments = 12
		sm.rings = 8
		body.mesh = sm
		body.scale = Vector3(1.0, 1.15, 1.0)
		body.position = offset
		body.material_override = _toon(Color(0.20, 0.32, 0.20))
		_visual.add_child(body)
		_box(offset + Vector3(0, 0.02, 0), Vector3(0.28, 0.06, 0.28),
			Color(1.0, 0.435, 0.380))


func set_available(value: bool) -> void:
	available = value
	visible = value
	monitoring = value


func _process(delta: float) -> void:
	if not available or _visual == null:
		return
	_time += delta
	_visual.rotation.y += delta * 1.8
	_visual.position.y = 1.05 + sin(_time * 2.4) * 0.12


func _on_body_entered(body: Node3D) -> void:
	if not available or _manager == null:
		return
	if body.is_in_group("local_player"):
		_manager.call("on_local_pickup", self)
