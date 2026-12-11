extends Node3D
## Suburbia Cul-de-Sac-ocalypse — greybox v0.1.
## A simplified ~195m playable blockout of Gem's ~400m concept map:
## floating asteroid-chunk ground pieces over a void, white picket
## fences, a strip-mall block, a central cul-de-sac, box houses with
## peaked roofs, trampolines, paired storm drains, and the Golden Lawn
## Flamingo on the cul-de-sac island. All primitives, all toon-shaded.
##
## Googie touches (Gem's spec): boomerang roofs, tilted carports,
## oversized TV antennas, chunky picket fences (thicker than real life
## so inverted-hull outlines don't shimmer at distance). Void edges:
## jagged crosshatched rock under the turf; floating mailboxes and
## fire hydrants drift off the perimeter.

const TrampolineScript := preload("res://scripts/trampoline.gd")
const DrainScript := preload("res://scripts/storm_drain.gd")
const TargetScript := preload("res://scripts/target.gd")

# Palette (Gem's specs)
const COL_MINT := Color(0.494, 0.839, 0.722) # #7ED6B8
const COL_BUTTER := Color(0.965, 0.886, 0.498) # #F6E27F
const COL_CORAL := Color(1.0, 0.435, 0.380) # #FF6F61
const COL_CHARCOAL := Color(0.169, 0.176, 0.208) # #2B2D35
const COL_INK_CHAR := Color(0.070, 0.063, 0.118) # #12101E deep indigo-black
const COL_INK_ARCH := Color(0.149, 0.110, 0.102) # #261C1A warm sepia-ink
const COL_TURF := Color(0.42, 0.72, 0.60)
const COL_ROCK := Color(0.16, 0.14, 0.20)
const COL_WHITE := Color(0.96, 0.95, 0.90)
const COL_WINDOW := Color(0.10, 0.14, 0.22)
const COL_CYAN := Color(0.0, 0.95, 1.0)

var _m_mint: ShaderMaterial
var _m_butter: ShaderMaterial
var _m_coral: ShaderMaterial
var _m_charcoal: ShaderMaterial
var _m_turf: ShaderMaterial
var _m_rock: ShaderMaterial
var _m_white: ShaderMaterial
var _m_window: ShaderMaterial
var _m_cyan: ShaderMaterial

var _floaters: Array = []
var _time := 0.0
var _flamingo: MeshInstance3D = null

func _ready() -> void:
	_m_mint = _toon(COL_MINT, COL_INK_ARCH)
	_m_butter = _toon(COL_BUTTER, COL_INK_ARCH)
	_m_coral = _toon(COL_CORAL, COL_INK_ARCH)
	_m_charcoal = _toon(COL_CHARCOAL, COL_INK_ARCH)
	_m_turf = _toon(COL_TURF, COL_INK_ARCH)
	_m_rock = _toon(COL_ROCK, COL_INK_ARCH, true)
	_m_white = _toon(COL_WHITE, COL_INK_ARCH)
	_m_window = _toon(COL_WINDOW, COL_INK_ARCH)
	_m_cyan = _toon(COL_CYAN, COL_INK_ARCH)
	_build_ground()
	_build_roads()
	_build_houses()
	_build_strip_mall()
	_build_fences()
	_build_trampolines()
	_build_drains()
	_build_targets()
	_build_flamingo()
	_build_floaters()
	_build_static_words()

func _process(delta: float) -> void:
	_time += delta
	for f in _floaters:
		var node: Node3D = f["node"]
		node.position.y = f["base_y"] + sin(_time * 0.5 + f["phase"]) * 0.8
		node.rotation.y += delta * 0.2
	if _flamingo != null:
		_flamingo.rotation.y += delta * 0.4

# ---------------------------------------------------------------- materials

func _toon(color: Color, ink: Color, crosshatch := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/toon.gdshader")
	m.set_shader_parameter("albedo", color)
	m.set_shader_parameter("ink_color", ink)
	m.set_shader_parameter("crosshatch", crosshatch)
	return m

# ---------------------------------------------------------------- primitives

func _box(pos: Vector3, size: Vector3, mat: Material, collide := true, rot_y := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.rotation.y = rot_y
	if mat != null:
		mi.material_override = mat
	add_child(mi)
	if collide:
		var body := StaticBody3D.new()
		body.collision_layer = 2
		body.collision_mask = 1
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		cs.shape = shape
		body.add_child(cs)
		body.position = pos
		body.rotation.y = rot_y
		add_child(body)
	return mi

func _cyl(pos: Vector3, r_top: float, r_bottom: float, height: float, mat: Material, collide := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bottom
	cm.height = height
	mi.mesh = cm
	mi.position = pos
	if mat != null:
		mi.material_override = mat
	add_child(mi)
	if collide:
		var body := StaticBody3D.new()
		body.collision_layer = 2
		body.collision_mask = 1
		var cs := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = (r_top + r_bottom) * 0.5
		shape.height = height
		cs.shape = shape
		body.add_child(cs)
		body.position = pos
		add_child(body)
	return mi

func _sphere(pos: Vector3, radius: float, mat: Material, collide := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	mi.mesh = sm
	mi.position = pos
	if mat != null:
		mi.material_override = mat
	add_child(mi)
	if collide:
		var body := StaticBody3D.new()
		body.collision_layer = 2
		body.collision_mask = 1
		var cs := CollisionShape3D.new()
		var shape := SphereShape3D.new()
		shape.radius = radius
		cs.shape = shape
		body.add_child(cs)
		body.position = pos
		add_child(body)
	return mi

func _prism_points(w: float, h: float, d: float) -> Array:
	return [
		Vector3(-w / 2, 0, -d / 2), Vector3(w / 2, 0, -d / 2),
		Vector3(w / 2, 0, d / 2), Vector3(-w / 2, 0, d / 2),
		Vector3(0, h, -d / 2), Vector3(0, h, d / 2),
	]

func _prism_mesh(w: float, h: float, d: float) -> ArrayMesh:
	var p: Array = _prism_points(w, h, d)
	# Triangles (indices into p) with an outward direction each.
	var tris := [
		[0, 4, 1, Vector3(0, 0, -1)], [3, 2, 5, Vector3(0, 0, 1)],
		[0, 3, 5, Vector3(-1, 0.5, 0)], [0, 5, 4, Vector3(-1, 0.5, 0)],
		[1, 4, 5, Vector3(1, 0.5, 0)], [1, 5, 2, Vector3(1, 0.5, 0)],
		[0, 1, 2, Vector3(0, -1, 0)], [0, 2, 3, Vector3(0, -1, 0)],
	]
	var verts: Array[Vector3] = []
	var normals: Array[Vector3] = []
	for t in tris:
		var a: Vector3 = p[t[0]]
		var b: Vector3 = p[t[1]]
		var c: Vector3 = p[t[2]]
		var outward: Vector3 = t[3]
		var n: Vector3 = (b - a).cross(c - a)
		if n.length() < 0.0001:
			continue
		n = n.normalized()
		if n.dot(outward) < 0.0:
			var tmp := b
			b = c
			c = tmp
			n = -n
		verts.append_array([a, b, c])
		normals.append_array([n, n, n])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(verts)
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(normals)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _prism(pos: Vector3, w: float, h: float, d: float, mat: Material, rot_y := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _prism_mesh(w, h, d)
	mi.position = pos
	mi.rotation.y = rot_y
	if mat != null:
		mi.material_override = mat
	add_child(mi)
	var body := StaticBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 1
	var cs := CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	shape.points = PackedVector3Array(_prism_points(w, h, d))
	cs.shape = shape
	body.add_child(cs)
	body.position = pos
	body.rotation.y = rot_y
	add_child(body)
	return mi

func _outline_copy(mi: MeshInstance3D, width: float, color: Color) -> MeshInstance3D:
	var o := MeshInstance3D.new()
	o.mesh = mi.mesh
	o.transform = mi.transform
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/outline.gdshader")
	m.set_shader_parameter("outline_color", color)
	m.set_shader_parameter("outline_width", width)
	o.material_override = m
	add_child(o)
	return o

# ---------------------------------------------------------------- onomatopoeia

func spawn_word(pos: Vector3, text: String, color: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = 128
	label.modulate = color
	label.outline_size = 16
	label.outline_modulate = Color(0.07, 0.06, 0.12)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.position = pos
	add_child(label)
	label.scale = Vector3.ONE * 0.1
	var tween := label.create_tween()
	tween.tween_property(label, "scale", Vector3.ONE * 1.2, 0.08).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(0.6)
	tween.tween_property(label, "scale", Vector3.ONE * 0.01, 0.15)
	tween.tween_callback(label.queue_free)

func _static_word(pos: Vector3, text: String, color: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = 96
	label.modulate = color
	label.outline_size = 12
	label.outline_modulate = Color(0.07, 0.06, 0.12)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = pos
	add_child(label)

# ---------------------------------------------------------------- map pieces

func _build_ground() -> void:
	# Central cul-de-sac island chunk.
	_cyl(Vector3(0, -3, 0), 26.0, 24.0, 6.0, _m_turf)
	# Four surrounding asteroid chunks (70m each, inner edge at 27m).
	for cx in [-62.0, 62.0]:
		for cz in [-62.0, 62.0]:
			_box(Vector3(cx, -3, cz), Vector3(70, 6, 70), _m_turf)
			# Jagged crosshatched rock under the turf at the chunk edges.
			var rock_spots := [
				[Vector3(cx - 30, -8, cz - 20), Vector3(10, 8, 8), 0.4],
				[Vector3(cx + 28, -9, cz + 10), Vector3(8, 10, 12), -0.3],
				[Vector3(cx - 10, -10, cz + 30), Vector3(12, 9, 8), 0.7],
				[Vector3(cx + 15, -8, cz - 30), Vector3(9, 7, 10), -0.6],
				[Vector3(cx, -12, cz), Vector3(16, 8, 16), 0.2],
			]
			for r in rock_spots:
				_box(r[0], r[1], _m_rock, false, r[2])

func _build_roads() -> void:
	# Cross-shaped asphalt roads through the cul-de-sac.
	_box(Vector3(0, 0, 0), Vector3(194, 0.12, 10), _m_charcoal)
	_box(Vector3(0, 0, 0), Vector3(10, 0.12, 194), _m_charcoal)

func _house_at(pos: Vector3, rot_y: float, wall_mat: Material, roof_mat: Material, roof_type: String, antenna: bool, carport: bool) -> void:
	# Body (9 x 4.5 x 7) and roof, rotated as a group around the house centre.
	var cx := pos.x
	var cz := pos.z
	var cos_r := cos(rot_y)
	var sin_r := sin(rot_y)
	var xform := func(local: Vector3) -> Vector3:
		return Vector3(cx + local.x * cos_r + local.z * sin_r, local.y, cz - local.x * sin_r + local.z * cos_r)
	_box(xform.call(Vector3(0, 2.25, 0)), Vector3(9, 4.5, 7), wall_mat, true, rot_y)
	if roof_type == "boomerang":
		# Flat slab + two shallow-V boomerang slabs.
		_box(xform.call(Vector3(0, 4.7, 0)), Vector3(9.5, 0.4, 7.5), roof_mat, true, rot_y)
		var b1 := _box(xform.call(Vector3(-2.4, 5.6, 0)), Vector3(5.4, 0.3, 8.0), roof_mat, false, rot_y)
		b1.rotation.z = 0.18
		var b2 := _box(xform.call(Vector3(2.4, 5.6, 0)), Vector3(5.4, 0.3, 8.0), roof_mat, false, rot_y)
		b2.rotation.z = -0.18
	else:
		_prism(xform.call(Vector3(0, 4.5, 0)), 10.0, 2.5, 8.0, roof_mat, rot_y)
	# Coral door + dark windows.
	_box(xform.call(Vector3(-1.5, 1.1, 3.55)), Vector3(1.2, 2.2, 0.15), _m_coral, false, rot_y)
	_box(xform.call(Vector3(2.0, 2.4, 3.55)), Vector3(1.6, 1.2, 0.15), _m_window, false, rot_y)
	_box(xform.call(Vector3(-3.0, 2.4, 3.55)), Vector3(1.2, 1.2, 0.15), _m_window, false, rot_y)
	_box(xform.call(Vector3(4.55, 2.4, 0)), Vector3(0.15, 1.2, 1.6), _m_window, false, rot_y)
	if antenna:
		# Oversized TV antenna on the roof.
		_box(xform.call(Vector3(2.5, 7.2, -1.0)), Vector3(0.12, 3.0, 0.12), _m_charcoal, false, rot_y)
		_box(xform.call(Vector3(2.5, 8.2, -1.0)), Vector3(2.2, 0.1, 0.1), _m_charcoal, false, rot_y)
		_box(xform.call(Vector3(2.5, 7.7, -1.0)), Vector3(1.4, 0.1, 0.1), _m_charcoal, false, rot_y)
	if carport:
		# Tilted carport slab on four poles, beside the house.
		for px in [-1.8, 1.8]:
			for pz in [-1.5, 1.5]:
				_box(xform.call(Vector3(7.5 + px, 1.3, pz)), Vector3(0.18, 2.6, 0.18), _m_white, false, rot_y)
		var slab := _box(xform.call(Vector3(7.5, 2.8, 0)), Vector3(5.0, 0.25, 4.5), _m_butter, false, rot_y)
		slab.rotation.z = 0.14

func _build_houses() -> void:
	_house_at(Vector3(45, 0, -45), 0.3, _m_mint, _m_coral, "prism", true, false)
	_house_at(Vector3(80, 0, -50), -0.2, _m_butter, _m_mint, "prism", false, true)
	_house_at(Vector3(-45, 0, -45), -0.4, _m_coral, _m_butter, "prism", true, false)
	_house_at(Vector3(-80, 0, -55), 0.2, _m_mint, _m_butter, "boomerang", false, false)
	_house_at(Vector3(45, 0, 45), 0.1, _m_butter, _m_coral, "prism", true, false)
	_house_at(Vector3(80, 0, 55), -0.3, _m_mint, _m_coral, "prism", false, true)
	_house_at(Vector3(-45, 0, 45), 0.4, _m_coral, _m_mint, "prism", false, false)
	_house_at(Vector3(-80, 0, 60), -0.1, _m_butter, _m_mint, "prism", true, false)

func _build_strip_mall() -> void:
	# Long low block on the north side, buttercream with a coral awning.
	_box(Vector3(0, 3, -88), Vector3(34, 6, 12), _m_butter)
	_box(Vector3(0, 6.3, -88), Vector3(36, 0.5, 13), _m_coral)
	var awn := _box(Vector3(0, 3.4, -81.2), Vector3(34, 0.25, 3.5), _m_coral, false)
	awn.rotation.x = 0.35
	# Shopfront windows + a sign block.
	_box(Vector3(-10, 2.2, -81.9), Vector3(6, 2.4, 0.15), _m_window, false)
	_box(Vector3(0, 2.2, -81.9), Vector3(6, 2.4, 0.15), _m_window, false)
	_box(Vector3(10, 2.2, -81.9), Vector3(6, 2.4, 0.15), _m_window, false)
	_box(Vector3(0, 7.4, -88), Vector3(14, 2.0, 1.0), _m_mint)
	# Transformer box (the "BUZZZ" lives above it).
	_box(Vector3(18, 1.0, -80), Vector3(1.5, 2.0, 1.0), _m_charcoal)

func _fence_line(from: Vector3, to: Vector3) -> void:
	var length: float = from.distance_to(to)
	var dir: Vector3 = (to - from).normalized()
	var mid: Vector3 = (from + to) * 0.5
	var angle := atan2(dir.x, dir.z)
	# Two chunky rails.
	_box(mid + Vector3(0, 0.45, 0), Vector3(0.18, 0.18, length), _m_white, false, angle)
	_box(mid + Vector3(0, 0.9, 0), Vector3(0.18, 0.18, length), _m_white, false, angle)
	# Posts every 1.5m.
	var count := int(length / 1.5)
	for i in range(count + 1):
		var p: Vector3 = from + dir * (1.5 * i)
		_box(p + Vector3(0, 0.55, 0), Vector3(0.3, 1.1, 0.3), _m_white, false)

func _build_fences() -> void:
	# Yard around the mint house at (45, -45), open on the road side.
	_fence_line(Vector3(36, 0, -54), Vector3(36, 0, -36))
	_fence_line(Vector3(36, 0, -54), Vector3(54, 0, -54))
	_fence_line(Vector3(54, 0, -54), Vector3(54, 0, -36))
	# Yard around the coral house at (-45, 45).
	_fence_line(Vector3(-54, 0, 36), Vector3(-54, 0, 54))
	_fence_line(Vector3(-54, 0, 54), Vector3(-36, 0, 54))
	_fence_line(Vector3(-36, 0, 36), Vector3(-36, 0, 54))

func _build_trampolines() -> void:
	_add_trampoline(Vector3(40, 0, -80), "Trampoline1")
	_add_trampoline(Vector3(-80, 0, 40), "Trampoline2")
	_add_trampoline(Vector3(80, 0, 45), "Trampoline3")

func _add_trampoline(pos: Vector3, node_name: String) -> void:
	# Mat + rim + legs.
	_cyl(pos + Vector3(0, 0.25, 0), 2.2, 2.2, 0.3, _m_charcoal, false)
	_cyl(pos + Vector3(0, 0.45, 0), 2.3, 2.3, 0.12, _m_cyan, false)
	for a in [0.0, 1.5708, 3.14159, 4.71239]:
		_box(pos + Vector3(cos(a) * 1.8, 0.15, sin(a) * 1.8), Vector3(0.15, 0.3, 0.15), _m_charcoal, false)
	var area := Area3D.new()
	area.name = node_name
	area.set_script(TrampolineScript)
	area.collision_layer = 0
	area.collision_mask = 1
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 2.4
	shape.height = 3.0
	cs.shape = shape
	cs.position = Vector3(0, 1.5, 0)
	area.add_child(cs)
	area.position = pos
	add_child(area)

func _build_drains() -> void:
	# Pair A: west road <-> east road. Pair B: north road <-> south road.
	var a1 := _add_drain(Vector3(-30, 0, 0), "DrainA1")
	var a2 := _add_drain(Vector3(30, 0, 0), "DrainA2")
	a1.paired = a2
	a2.paired = a1
	var b1 := _add_drain(Vector3(0, 0, -40), "DrainB1")
	var b2 := _add_drain(Vector3(0, 0, 45), "DrainB2")
	b1.paired = b2
	b2.paired = b1

func _add_drain(pos: Vector3, node_name: String) -> DrainScript:
	# Grate + slats.
	_box(pos + Vector3(0, 0.08, 0), Vector3(2.5, 0.15, 1.5), _m_charcoal, false)
	for i in range(3):
		_box(pos + Vector3(0, 0.18, -0.5 + 0.5 * i), Vector3(2.3, 0.08, 0.18), _m_window, false)
	var area := Area3D.new()
	area.name = node_name
	area.set_script(DrainScript)
	area.collision_layer = 0
	area.collision_mask = 1
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(3.0, 2.5, 2.0)
	cs.shape = shape
	cs.position = Vector3(0, 1.2, 0)
	area.add_child(cs)
	area.position = pos
	add_child(area)
	return area as DrainScript

func _build_targets() -> void:
	_add_target(Vector3(0, 0, -14))
	_add_target(Vector3(-10, 0, -20))
	_add_target(Vector3(10, 0, -22))

func _add_target(pos: Vector3) -> void:
	var body := StaticBody3D.new()
	body.set_script(TargetScript)
	body.position = pos
	add_child(body)
	# Pole.
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.08
	pm.bottom_radius = 0.08
	pm.height = 1.6
	pole.mesh = pm
	pole.position = Vector3(0, 0.8, 0)
	pole.material_override = _m_charcoal
	body.add_child(pole)
	var pcs := CollisionShape3D.new()
	var pshape := CylinderShape3D.new()
	pshape.radius = 0.08
	pshape.height = 1.6
	pcs.shape = pshape
	pcs.position = Vector3(0, 0.8, 0)
	body.add_child(pcs)
	# Board (the part that tips over when shot).
	var board := MeshInstance3D.new()
	board.name = "Board"
	var bm := BoxMesh.new()
	bm.size = Vector3(1.2, 1.2, 0.1)
	board.mesh = bm
	board.position = Vector3(0, 2.2, 0)
	board.material_override = _m_coral
	body.add_child(board)
	var bcs := CollisionShape3D.new()
	var bshape := BoxShape3D.new()
	bshape.size = Vector3(1.2, 1.2, 0.1)
	bcs.shape = bshape
	bcs.position = Vector3(0, 2.2, 0)
	body.add_child(bcs)

func _build_flamingo() -> void:
	# Cul-de-sac island + the Golden Lawn Flamingo (the CTF flag stand-in).
	_cyl(Vector3(0, 0.3, 0), 4.0, 4.0, 0.6, _m_butter)
	_cyl(Vector3(0, 1.0, 0), 0.08, 0.08, 1.0, _m_charcoal, false)
	_flamingo = _sphere(Vector3(0, 1.7, 0), 0.45, _m_coral, false)
	_outline_copy(_flamingo, 0.04, COL_INK_CHAR)
	var neck := _cyl(Vector3(0.3, 2.1, 0), 0.09, 0.09, 0.7, _m_coral, false)
	neck.rotation.z = -0.5
	_sphere(Vector3(0.45, 2.4, 0), 0.18, _m_coral, false)

func _build_floaters() -> void:
	# Mailboxes + fire hydrants drifting in zero-G off the perimeter.
	_add_floater(_mailbox(), Vector3(-115, 6, -20), 0.0)
	_add_floater(_mailbox(), Vector3(118, 9, 30), 1.3)
	_add_floater(_mailbox(), Vector3(-30, 12, -118), 2.6)
	_add_floater(_hydrant(), Vector3(110, 4, -70), 0.7)
	_add_floater(_hydrant(), Vector3(-105, 8, 80), 2.0)

func _mailbox() -> Node3D:
	var g := Node3D.new()
	var post := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.15, 1.0, 0.15)
	post.mesh = pm
	post.position = Vector3(0, -0.5, 0)
	post.material_override = _m_charcoal
	g.add_child(post)
	var box_mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.5, 0.4, 0.8)
	box_mi.mesh = bm
	box_mi.material_override = _m_coral
	g.add_child(box_mi)
	return g

func _hydrant() -> Node3D:
	var g := Node3D.new()
	var body_mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.35
	cm.bottom_radius = 0.35
	cm.height = 1.1
	body_mi.mesh = cm
	body_mi.material_override = _m_coral
	g.add_child(body_mi)
	var top := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.25
	sm.height = 0.5
	top.mesh = sm
	top.position = Vector3(0, 0.65, 0)
	top.material_override = _m_butter
	g.add_child(top)
	return g

func _add_floater(node: Node3D, pos: Vector3, phase: float) -> void:
	node.position = pos
	add_child(node)
	_floaters.append({"node": node, "base_y": pos.y, "phase": phase})

func _build_static_words() -> void:
	# Environmental onomatopoeia (Gem's spec): storytelling spots.
	_static_word(Vector3(50, 1.2, -38), "DRIP...", Color(0.6, 0.85, 1.0))
	_static_word(Vector3(18, 3.6, -80), "BUZZZ", Color(1.0, 0.9, 0.3))
