extends Node3D
## Suburbia Cul-de-Sac-ocalypse — arena rework (v0.4).
##
## Ben's feedback on v0.3: the map was a T you run back and forth
## on, houses were solid boxes. v0.4 is a real arena on one big
## floating island: cross streets + a ring road, 8 enterable houses
## (open doorways front and back, window openings at shooting
## height on every side, divided interiors with cover, roof stairs
## on half of them), an enterable strip mall, alleys and side
## yards between houses, cover props (crates, low walls, cars,
## fences, flamingos), and four bottomless pit gaps breaking the
## roads — each with one narrow plank bridge, so routes loop but
## crossing is a risk. Falling in a pit (or off the edge) is death
## + respawn, for players and bots alike.
##
## The builder also emits the bot waypoint graph (waypoints +
## waypoint_edges): streets, bridges, and through every house
## interior, so bots use the buildings instead of hugging walls.
##
## All primitives, all toon-shaded, phone-friendly. Palette and
## Googie touches (boomerang accents, antennas, chunky fences,
## floating mailboxes) carry over from Gem's spec.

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

# Bot waypoint graph, filled by _build_waypoints() and house/mall
# builders. Bots manager reads these.
var waypoints: Array[Vector3] = []
var waypoint_edges: Array = [] # Array of Array[int]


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
	_build_cover()
	_build_fences()
	_build_trampolines()
	_build_drains()
	_build_targets()
	_build_flamingo()
	_build_floaters()
	_build_static_words()
	_build_waypoints()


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

func _box(pos: Vector3, size: Vector3, mat: Material, collide := true,
		rot_y := 0.0, parent: Node = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.rotation.y = rot_y
	if mat != null:
		mi.material_override = mat
	var host: Node = parent if parent != null else self
	host.add_child(mi)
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
		host.add_child(body)
	return mi


func _cyl(pos: Vector3, r_top: float, r_bottom: float, height: float,
		mat: Material, collide := true, parent: Node = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bottom
	cm.height = height
	mi.mesh = cm
	mi.position = pos
	if mat != null:
		mi.material_override = mat
	var host: Node = parent if parent != null else self
	host.add_child(mi)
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
		host.add_child(body)
	return mi


func _sphere(pos: Vector3, radius: float, mat: Material, collide := false,
		parent: Node = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	mi.mesh = sm
	mi.position = pos
	if mat != null:
		mi.material_override = mat
	var host: Node = parent if parent != null else self
	host.add_child(mi)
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
		host.add_child(body)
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


## A wall in a house group's local space, from `from` to `to`
## (Vector2 x/z, axis-aligned), with rectangular openings.
## Each opening: [center_distance_from_start, width, y_bottom, y_top].
## Door = y_bottom 0; window = sill at y_bottom, lintel above y_top.
func _wall(parent: Node, from: Vector2, to: Vector2, height: float,
		thickness: float, mat: Material, openings: Array = []) -> void:
	var dir := (to - from).normalized()
	var length := from.distance_to(to)
	var sorted := openings.duplicate()
	sorted.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var cursor := 0.0
	for op in sorted:
		var c := float(op[0])
		var w := float(op[1])
		var y0 := float(op[2])
		var y1 := float(op[3])
		_wall_segment(parent, from, dir, cursor, c - w * 0.5, 0.0, height, thickness, mat)
		if y0 > 0.01:
			_wall_segment(parent, from, dir, c - w * 0.5, c + w * 0.5, 0.0, y0, thickness, mat)
		if y1 < height - 0.01:
			_wall_segment(parent, from, dir, c - w * 0.5, c + w * 0.5, y1, height, thickness, mat)
		cursor = c + w * 0.5
	_wall_segment(parent, from, dir, cursor, length, 0.0, height, thickness, mat)


func _wall_segment(parent: Node, from: Vector2, dir: Vector2,
		d0: float, d1: float, y0: float, y1: float,
		thickness: float, mat: Material) -> void:
	var len := d1 - d0
	if len < 0.05 or y1 - y0 < 0.05:
		return
	var mid := from + dir * ((d0 + d1) * 0.5)
	var size: Vector3
	if absf(dir.x) > 0.5:
		size = Vector3(len, y1 - y0, thickness)
	else:
		size = Vector3(thickness, y1 - y0, len)
	_box(Vector3(mid.x, (y0 + y1) * 0.5, mid.y), size, mat, true, 0.0, parent)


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


# ---------------------------------------------------------------- ground & pits

func _build_ground() -> void:
	# One island, 156x156, composed of slabs around four pit gaps:
	#   P1 x[-14,2]   z[-46,-30]  (breaks the north road)
	#   P2 x[46,62]   z[-8,8]     (breaks the east road + ring)
	#   P3 x[-62,-46] z[8,24]     (breaks the west ring)
	#   P4 x[-2,14]   z[30,46]    (breaks the south road)
	# Each pit gets one narrow plank bridge (see below).
	var slabs := [
		[Vector2(0, -62), Vector2(156, 32)],
		[Vector2(-46, -38), Vector2(64, 16)],
		[Vector2(40, -38), Vector2(76, 16)],
		[Vector2(0, -19), Vector2(156, 22)],
		[Vector2(-16, 0), Vector2(124, 16)],
		[Vector2(70, 0), Vector2(16, 16)],
		[Vector2(-70, 16), Vector2(16, 16)],
		[Vector2(16, 16), Vector2(124, 16)],
		[Vector2(0, 27), Vector2(156, 6)],
		[Vector2(-40, 38), Vector2(76, 16)],
		[Vector2(46, 38), Vector2(64, 16)],
		[Vector2(0, 62), Vector2(156, 32)],
	]
	for s in slabs:
		var c: Vector2 = s[0]
		var sz: Vector2 = s[1]
		_box(Vector3(c.x, -3, c.y), Vector3(sz.x, 6, sz.y), _m_turf)
	# Jagged crosshatched rock under the island rim and pit edges.
	var rocks := [
		[Vector3(-70, -8, -70), Vector3(18, 9, 14), 0.4],
		[Vector3(66, -9, -64), Vector3(14, 10, 18), -0.3],
		[Vector3(-64, -10, 66), Vector3(16, 9, 12), 0.7],
		[Vector3(70, -8, 68), Vector3(12, 8, 16), -0.6],
		[Vector3(0, -11, -72), Vector3(24, 8, 10), 0.2],
		[Vector3(-6, -9, -38), Vector3(10, 7, 10), 0.5], # under P1
		[Vector3(54, -10, 0), Vector3(10, 8, 10), -0.4], # under P2
		[Vector3(-54, -9, 16), Vector3(10, 7, 10), 0.3], # under P3
		[Vector3(6, -10, 38), Vector3(10, 8, 10), -0.2], # under P4
		[Vector3(-72, -9, 0), Vector3(10, 9, 22), 0.1],
		[Vector3(72, -9, -40), Vector3(10, 9, 18), -0.5],
	]
	for r in rocks:
		_box(r[0], r[1], _m_rock, false, r[2])
	# Plank bridges over the pits: narrow, risky, the loop routes.
	_bridge(Vector3(-12, 0, -38), Vector3(3, 0.3, 17)) # P1
	_bridge(Vector3(54, 0, 6), Vector3(17, 0.3, 3)) # P2
	_bridge(Vector3(-54, 0, 10), Vector3(17, 0.3, 3)) # P3
	_bridge(Vector3(10, 0, 38), Vector3(3, 0.3, 17)) # P4


func _bridge(pos: Vector3, size: Vector3) -> void:
	_box(pos + Vector3(0, -0.1, 0), size, _m_butter)
	# Coral edge stripes so the plank reads over the void.
	var along_x := size.x > size.z
	for side in [-1.0, 1.0]:
		if along_x:
			_box(pos + Vector3(0, 0.08, side * (size.z * 0.5 - 0.15)),
				Vector3(size.x, 0.08, 0.3), _m_coral, false)
		else:
			_box(pos + Vector3(side * (size.x * 0.5 - 0.15), 0.08, 0),
				Vector3(0.3, 0.08, size.z), _m_coral, false)


func _build_roads() -> void:
	# Cross streets (broken by pits) + ring road (broken east/west).
	var roads := [
		# North-south street x[-5,5]
		[Vector2(0, -62), Vector2(10, 32)],
		[Vector2(0, 0), Vector2(10, 60)],
		[Vector2(0, 62), Vector2(10, 32)],
		# East-west street z[-5,5]
		[Vector2(-16, 0), Vector2(124, 10)],
		[Vector2(70, 0), Vector2(16, 10)],
		# Ring road
		[Vector2(0, -56), Vector2(120, 8)],
		[Vector2(0, 56), Vector2(120, 8)],
		[Vector2(56, -30), Vector2(8, 44)],
		[Vector2(56, 30), Vector2(8, 44)],
		[Vector2(-56, -22), Vector2(8, 60)],
		[Vector2(-56, 38), Vector2(8, 28)],
	]
	for r in roads:
		var c: Vector2 = r[0]
		var sz: Vector2 = r[1]
		_box(Vector3(c.x, 0.03, c.y), Vector3(sz.x, 0.12, sz.y), _m_charcoal)


# ---------------------------------------------------------------- houses

# House waypoint chains collected during build, linked to streets
# in _build_waypoints. Each entry: {points: Array[Vector3] chain,
# front_link: Vector3 street point, back_link: Vector3}
var _house_chains: Array = []


func _build_houses() -> void:
	# 8 enterable houses. rot 0 = front door faces +Z (south),
	# PI = north, -PI/2 = west, PI/2 = east.
	_house(Vector3(42, 0, -42), 0.0, _m_mint, _m_coral, true, true,
		Vector3(34, 0, -24), Vector3(56, 0, -56))
	_house(Vector3(-42, 0, -42), 0.0, _m_coral, _m_butter, true, false,
		Vector3(-34, 0, -24), Vector3(-30, 0, -56))
	_house(Vector3(42, 0, 42), PI, _m_butter, _m_coral, false, true,
		Vector3(34, 0, 24), Vector3(56, 0, 56))
	_house(Vector3(-42, 0, 42), PI, _m_mint, _m_butter, false, false,
		Vector3(-34, 0, 24), Vector3(-24, 0, 56))
	_house(Vector3(66, 0, 26), -PI / 2, _m_coral, _m_mint, true, true,
		Vector3(56, 0, 30), Vector3(70, 0, 0))
	_house(Vector3(-66, 0, -26), PI / 2, _m_butter, _m_mint, true, false,
		Vector3(-56, 0, -30), Vector3(-56, 0, -56))
	_house(Vector3(24, 0, -66), 0.0, _m_mint, _m_butter, false, true,
		Vector3(24, 0, -56), Vector3(-30, 0, -75))
	_house(Vector3(-24, 0, 66), PI, _m_coral, _m_coral, false, false,
		Vector3(-24, 0, 56), Vector3(-56, 0, 56))


## One enterable house: 12x10 footprint, 3.2m walls.
## Front + back open doorways (through-route), 6 window openings
## (sill 1.0m: shoot over standing, covered crouched), interior
## divider wall with doorway, interior cover, flat roof with
## parapet, optional exterior stairs to the roof.
func _house(pos: Vector3, rot_y: float, wall_mat: Material,
		roof_mat: Material, antenna: bool, stairs: bool,
		front_link: Vector3, back_link: Vector3) -> void:
	var g := Node3D.new()
	g.position = pos
	g.rotation.y = rot_y
	add_child(g)
	var h := 3.2
	var t := 0.35
	# Front wall (z=+5): door at x=-2.5, window at x=2.8.
	_wall(g, Vector2(-6, 5), Vector2(6, 5), h, t, wall_mat,
		[[3.5, 1.8, 0.0, 2.4], [8.8, 2.2, 1.0, 2.2]])
	# Back wall (z=-5): door at x=2.5, window at x=-2.8.
	_wall(g, Vector2(-6, -5), Vector2(6, -5), h, t, wall_mat,
		[[3.2, 2.2, 1.0, 2.2], [8.5, 1.8, 0.0, 2.4]])
	# Side walls (x=+-6): two windows each.
	_wall(g, Vector2(-6, -5), Vector2(-6, 5), h, t, wall_mat,
		[[2.2, 1.8, 1.0, 2.2], [7.8, 1.8, 1.0, 2.2]])
	_wall(g, Vector2(6, -5), Vector2(6, 5), h, t, wall_mat,
		[[2.2, 1.8, 1.0, 2.2], [7.8, 1.8, 1.0, 2.2]])
	# Interior divider (x=0.5) with a doorway: two rooms to duck
	# around, front door -> room A -> divider -> room B -> back door.
	_wall(g, Vector2(0.5, -5), Vector2(0.5, 5), h, 0.3, _m_white,
		[[6.2, 1.8, 0.0, 2.4]])
	# Interior cover: crate stack in room A, low wall + table in B.
	# Kept clear of the waypoint chain (door -> room A -> divider
	# -> room B -> back door) so bots never wedge on furniture.
	_box(Vector3(-4.4, 0.6, -3.2), Vector3(1.3, 1.2, 1.3), _m_butter, true, 0.0, g)
	_box(Vector3(-4.3, 1.7, -3.1), Vector3(1.0, 1.0, 1.0), _m_coral, true, 0.4, g)
	_box(Vector3(3.4, 0.55, 2.6), Vector3(3.2, 1.1, 0.35), _m_white, true, 0.0, g)
	_box(Vector3(4.2, 0.45, -3.4), Vector3(2.0, 0.9, 1.0), _m_charcoal, true, 0.0, g)
	_box(Vector3(-4.6, 0.55, 3.2), Vector3(2.2, 1.1, 0.35), _m_white, true, 0.0, g)
	# Roof slab + parapet (gap on the stair side).
	_box(Vector3(0, 3.38, 0), Vector3(12.8, 0.36, 10.8), roof_mat, true, 0.0, g)
	_box(Vector3(0, 3.85, 5.2), Vector3(12.8, 0.6, 0.3), roof_mat, true, 0.0, g)
	_box(Vector3(0, 3.85, -5.2), Vector3(12.8, 0.6, 0.3), roof_mat, true, 0.0, g)
	_box(Vector3(-6.25, 3.85, 0), Vector3(0.3, 0.6, 10.8), roof_mat, true, 0.0, g)
	if not stairs:
		_box(Vector3(6.25, 3.85, 0), Vector3(0.3, 0.6, 10.8), roof_mat, true, 0.0, g)
	if stairs:
		# Exterior stairs up the east side to the roof.
		for i in 8:
			var step_y := 0.4 * float(i + 1)
			_box(Vector3(7.3, step_y * 0.5, 4.2 - 1.15 * i),
				Vector3(1.7, step_y, 1.15), _m_white, true, 0.0, g)
	if antenna:
		_box(Vector3(3.5, 5.0, -2.0), Vector3(0.12, 3.0, 0.12), _m_charcoal, false, 0.0, g)
		_box(Vector3(3.5, 6.0, -2.0), Vector3(2.4, 0.1, 0.1), _m_charcoal, false, 0.0, g)
		_box(Vector3(3.5, 5.5, -2.0), Vector3(1.5, 0.1, 0.1), _m_charcoal, false, 0.0, g)
	# Doorstep slabs so doorways read from the street.
	_box(Vector3(-2.5, 0.06, 5.8), Vector3(2.4, 0.12, 1.4), _m_butter, true, 0.0, g)
	_box(Vector3(2.5, 0.06, -5.8), Vector3(2.4, 0.12, 1.4), _m_butter, true, 0.0, g)
	# Waypoint chain through the house (world space).
	var basis := Basis(Vector3.UP, rot_y)
	var local_chain := [
		Vector3(-2.5, 0, 8.5), # front yard
		Vector3(-2.5, 0, 5.0), # front doorway
		Vector3(-3.0, 0, 1.0), # room A
		Vector3(0.5, 0, 1.2), # divider doorway
		Vector3(3.2, 0, -1.5), # room B
		Vector3(2.5, 0, -5.0), # back doorway
		Vector3(2.5, 0, -8.5), # back yard
	]
	var chain: Array[Vector3] = []
	for p in local_chain:
		chain.append(pos + basis * p)
	_house_chains.append({
		"points": chain, "front_link": front_link, "back_link": back_link})


func _build_strip_mall() -> void:
	# Enterable strip mall, north side: 36x12, three open shopfronts,
	# divided interior, back door, roof sign + awning.
	var g := Node3D.new()
	g.position = Vector3(-30, 0, -66)
	add_child(g)
	var h := 3.6
	# Front wall (z=+6 local): three 4m shopfront openings.
	_wall(g, Vector2(-18, 6), Vector2(18, 6), h, 0.4, _m_butter,
		[[6, 4.0, 0.0, 2.6], [18, 4.0, 0.0, 2.6], [30, 4.0, 0.0, 2.6]])
	# Back wall: door + two windows.
	_wall(g, Vector2(-18, -6), Vector2(18, -6), h, 0.4, _m_butter,
		[[6, 2.4, 1.0, 2.2], [18, 1.8, 0.0, 2.4], [30, 2.4, 1.0, 2.2]])
	# Side walls with a window each.
	_wall(g, Vector2(-18, -6), Vector2(-18, 6), h, 0.4, _m_butter,
		[[6, 2.4, 1.0, 2.2]])
	_wall(g, Vector2(18, -6), Vector2(18, 6), h, 0.4, _m_butter,
		[[6, 2.4, 1.0, 2.2]])
	# Interior dividers (partial: front lane stays open).
	_wall(g, Vector2(-6, -6), Vector2(-6, 2), h, 0.3, _m_white,
		[[4, 1.8, 0.0, 2.4]])
	_wall(g, Vector2(6, -6), Vector2(6, 2), h, 0.3, _m_white,
		[[4, 1.8, 0.0, 2.4]])
	# Interior cover: counters + crates (clear of the lane nodes).
	_box(Vector3(-13, 0.55, -2), Vector3(4.5, 1.1, 0.8), _m_coral, true, 0.0, g)
	_box(Vector3(3.8, 0.55, -3), Vector3(3.6, 1.1, 0.8), _m_mint, true, 0.0, g)
	_box(Vector3(13, 0.55, -2), Vector3(4.5, 1.1, 0.8), _m_coral, true, 0.0, g)
	_box(Vector3(-14, 0.6, 3), Vector3(1.3, 1.2, 1.3), _m_butter, true, 0.0, g)
	_box(Vector3(14, 0.6, 3), Vector3(1.3, 1.2, 1.3), _m_butter, true, 0.0, g)
	# Roof + sign + awning.
	_box(Vector3(0, 3.78, 0), Vector3(37, 0.36, 13), _m_coral, true, 0.0, g)
	_box(Vector3(0, 4.9, 0), Vector3(14, 1.8, 1.0), _m_mint, true, 0.0, g)
	var awn := _box(Vector3(0, 3.0, 7.6), Vector3(36, 0.22, 3.4), _m_coral, false, 0.0, g)
	awn.rotation.x = 0.32
	# Transformer box (the "BUZZZ" lives above it), east of the mall.
	_box(Vector3(10, 1.0, -62), Vector3(1.5, 2.0, 1.0), _m_charcoal)


# ---------------------------------------------------------------- cover props

func _build_cover() -> void:
	# Crate clusters at lane corners.
	for c in [Vector3(18, 0, 18), Vector3(-18, 0, -18),
			Vector3(18, 0, -18), Vector3(-18, 0, 18),
			Vector3(58, 0, -44), Vector3(-58, 0, 44)]:
		_box(c + Vector3(0, 0.65, 0), Vector3(1.3, 1.3, 1.3), _m_butter)
		_box(c + Vector3(1.5, 0.5, 0.4), Vector3(1.0, 1.0, 1.0), _m_coral, true, 0.3)
		_box(c + Vector3(0.2, 1.75, -0.1), Vector3(0.9, 0.9, 0.9), _m_mint, true, -0.2)
	# Low walls across lanes (crouch cover, jumpable).
	_box(Vector3(12, 0.55, -12), Vector3(6, 1.1, 0.4), _m_white)
	_box(Vector3(-12, 0.55, 12), Vector3(6, 1.1, 0.4), _m_white)
	_box(Vector3(34, 0.55, 8), Vector3(0.4, 1.1, 6), _m_white)
	_box(Vector3(-34, 0.55, -8), Vector3(0.4, 1.1, 6), _m_white)
	_box(Vector3(8, 0.55, 58), Vector3(6, 1.1, 0.4), _m_white)
	_box(Vector3(-8, 0.55, -58), Vector3(6, 1.1, 0.4), _m_white)
	_box(Vector3(48, 0.55, -20), Vector3(6, 1.1, 0.4), _m_white)
	_box(Vector3(-48, 0.55, 30), Vector3(6, 1.1, 0.4), _m_white)
	# Greybox cars on the streets.
	_car(Vector3(0, 0, 24), 0.0, _m_coral)
	_car(Vector3(24, 0, 0), PI / 2, _m_mint)
	_car(Vector3(-38, 0, 56), PI / 2, _m_butter)
	_car(Vector3(56, 0, -38), 0.0, _m_cyan)
	# Yard flamingos (cover you can crouch behind, comedy included).
	for p in [Vector3(34, 0, -34), Vector3(-34, 0, 34),
			Vector3(58, 0, 40), Vector3(-58, 0, -40)]:
		_flamingo_at(p, 1.0)


func _car(pos: Vector3, rot_y: float, mat: Material) -> void:
	var g := Node3D.new()
	g.position = pos
	g.rotation.y = rot_y
	add_child(g)
	_box(Vector3(0, 0.55, 0), Vector3(1.9, 0.7, 4.4), mat, true, 0.0, g)
	_box(Vector3(0, 1.2, -0.2), Vector3(1.7, 0.65, 2.2), _m_window, true, 0.0, g)
	for wx in [-0.85, 0.85]:
		for wz in [-1.5, 1.5]:
			_box(Vector3(wx, 0.35, wz), Vector3(0.35, 0.7, 0.7), _m_charcoal, false, 0.0, g)


func _flamingo_at(pos: Vector3, s: float) -> MeshInstance3D:
	_cyl(pos + Vector3(0, 0.5 * s, 0), 0.06 * s, 0.06 * s, 1.0 * s, _m_charcoal, false)
	var body := _sphere(pos + Vector3(0, 1.25 * s, 0), 0.42 * s, _m_coral, false)
	var neck := _cyl(pos + Vector3(0.28 * s, 1.6 * s, 0), 0.08 * s, 0.08 * s, 0.7 * s, _m_coral, false)
	neck.rotation.z = -0.5
	_sphere(pos + Vector3(0.42 * s, 1.9 * s, 0), 0.17 * s, _m_coral, false)
	return body


func _fence_line(from: Vector3, to: Vector3) -> void:
	var length: float = from.distance_to(to)
	var dir: Vector3 = (to - from).normalized()
	var mid: Vector3 = (from + to) * 0.5
	var angle := atan2(dir.x, dir.z)
	_box(mid + Vector3(0, 0.45, 0), Vector3(0.18, 0.18, length), _m_white, false, angle)
	_box(mid + Vector3(0, 0.9, 0), Vector3(0.18, 0.18, length), _m_white, false, angle)
	var count := int(length / 1.5)
	for i in range(count + 1):
		var p: Vector3 = from + dir * (1.5 * i)
		_box(p + Vector3(0, 0.55, 0), Vector3(0.3, 1.1, 0.3), _m_white, false)


func _build_fences() -> void:
	# Yard fences with gaps (visual; chunky pickets per Gem's spec).
	_fence_line(Vector3(34, 0, -50), Vector3(34, 0, -38))
	_fence_line(Vector3(34, 0, -50), Vector3(50, 0, -50))
	_fence_line(Vector3(-50, 0, 34), Vector3(-50, 0, 50))
	_fence_line(Vector3(-50, 0, 50), Vector3(-38, 0, 50))
	_fence_line(Vector3(14, 0, 60), Vector3(34, 0, 60))
	_fence_line(Vector3(-34, 0, -60), Vector3(-14, 0, -60))


func _build_trampolines() -> void:
	_add_trampoline(Vector3(24, 0, -24), "Trampoline1")
	_add_trampoline(Vector3(-24, 0, 24), "Trampoline2")
	_add_trampoline(Vector3(58, 0, -34), "Trampoline3")


func _add_trampoline(pos: Vector3, node_name: String) -> void:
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
	# Pair A: west street <-> east street. Pair B: NW <-> SE.
	var a1 := _add_drain(Vector3(-30, 0, 0), "DrainA1")
	var a2 := _add_drain(Vector3(30, 0, 0), "DrainA2")
	a1.paired = a2
	a2.paired = a1
	var b1 := _add_drain(Vector3(-24, 0, -38), "DrainB1")
	var b2 := _add_drain(Vector3(24, 0, 38), "DrainB2")
	b1.paired = b2
	b2.paired = b1


func _add_drain(pos: Vector3, node_name: String) -> DrainScript:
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
	# Cul-de-sac island + the Golden Lawn Flamingo (CTF flag stand-in).
	_cyl(Vector3(0, 0.18, 0), 4.5, 4.5, 0.36, _m_butter)
	_flamingo = _flamingo_at(Vector3(0, 0.36, 0), 1.4)
	_outline_copy(_flamingo, 0.04, COL_INK_CHAR)


func _build_floaters() -> void:
	_add_floater(_mailbox(), Vector3(-100, 6, -20), 0.0)
	_add_floater(_mailbox(), Vector3(102, 9, 30), 1.3)
	_add_floater(_mailbox(), Vector3(-30, 12, -102), 2.6)
	_add_floater(_hydrant(), Vector3(96, 4, -70), 0.7)
	_add_floater(_hydrant(), Vector3(-92, 8, 80), 2.0)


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
	_static_word(Vector3(36, 1.2, -33), "DRIP...", Color(0.6, 0.85, 1.0))
	_static_word(Vector3(10, 3.2, -62), "BUZZZ", Color(1.0, 0.9, 0.3))


# ---------------------------------------------------------------- waypoints

func _wp(x: float, z: float) -> int:
	waypoints.append(Vector3(x, 0, z))
	waypoint_edges.append([])
	return waypoints.size() - 1


func _link(a: int, b: int) -> void:
	if a < 0 or b < 0 or a == b:
		return
	if not (waypoint_edges[a] as Array).has(b):
		(waypoint_edges[a] as Array).append(b)
	if not (waypoint_edges[b] as Array).has(a):
		(waypoint_edges[b] as Array).append(a)


func _wp_at(p: Vector3) -> int:
	# Reuse an existing node at (nearly) this spot, else create.
	for i in waypoints.size():
		if waypoints[i].distance_squared_to(p) < 4.0:
			return i
	return _wp(p.x, p.z)


func _build_waypoints() -> void:
	# Center ring around the flamingo island.
	var c := [
		_wp(16, -16), _wp(20, 0), _wp(16, 16), _wp(0, 20),
		_wp(-16, 16), _wp(-20, 0), _wp(-16, -16), _wp(0, -20),
	]
	for i in c.size():
		_link(c[i], c[(i + 1) % c.size()])
	# Quadrant lane nodes (alleys between center and houses).
	var q_ne := _wp(34, -24)
	var q_nw := _wp(-34, -24)
	var q_se := _wp(34, 24)
	var q_sw := _wp(-34, 24)
	_link(q_ne, c[0])
	_link(q_nw, c[6])
	_link(q_se, c[2])
	_link(q_sw, c[4])
	# North: pit P1 bridge + mall front + north ring.
	var n_west := _wp(-20, -38)
	_link(n_west, c[6])
	_link(n_west, q_nw)
	var b1a := _wp(-12, -28)
	var b1b := _wp(-12, -38)
	var b1c := _wp(-12, -48)
	_link(b1a, c[7])
	_link(b1a, b1b)
	_link(b1b, b1c)
	var n_east := _wp(8, -38)
	_link(n_east, c[0])
	_link(n_east, _wp(8, -52))
	var ring_nw := _wp(-56, -56)
	var mall_front := _wp(-30, -56)
	var ring_n := _wp(0, -56)
	var ring_ne := _wp(56, -56)
	_link(ring_nw, mall_front)
	_link(mall_front, ring_n)
	_link(ring_n, _wp(24, -56))
	_link(_wp_at(Vector3(24, 0, -56)), ring_ne)
	_link(b1c, mall_front)
	_link(n_west, mall_front)
	# Strip mall interior chain.
	var mall_back := _wp(-30, -75)
	var mall_backdoor := _wp(-30, -72)
	var mall_center := _wp(-30, -69)
	var lane_c := _wp(-30, -62)
	var lane_w := _wp(-42, -62)
	var lane_e := _wp(-18, -62)
	_link(mall_front, lane_c)
	_link(lane_c, lane_w)
	_link(lane_c, lane_e)
	_link(lane_c, mall_center)
	_link(mall_center, mall_backdoor)
	_link(mall_backdoor, mall_back)
	var north_edge := _wp(-56, -75)
	_link(mall_back, north_edge)
	_link(north_edge, ring_nw)
	# East: pit P2 bridge + east ring.
	var e_mid := _wp(44, 0)
	_link(e_mid, c[1])
	_link(e_mid, q_ne)
	_link(e_mid, q_se)
	var e_north := _wp(44, -16)
	_link(e_north, e_mid)
	var ring_e_n := _wp(56, -30)
	_link(ring_e_n, e_north)
	_link(ring_e_n, ring_ne)
	var b2a := _wp(44, 6)
	var b2b := _wp(54, 6)
	var b2c := _wp(64, 6)
	_link(b2a, e_mid)
	_link(b2a, b2b)
	_link(b2b, b2c)
	var e_far := _wp(70, 0)
	_link(e_far, b2c)
	var ring_e_s := _wp(56, 30)
	_link(ring_e_s, b2c)
	var ring_se := _wp(56, 56)
	_link(ring_e_s, ring_se)
	# South: pit P4 bridge + south ring.
	var s_west := _wp(-8, 38)
	_link(s_west, c[3])
	_link(s_west, q_sw)
	var b4a := _wp(10, 28)
	var b4b := _wp(10, 38)
	var b4c := _wp(10, 48)
	_link(b4a, c[2])
	_link(b4a, b4b)
	_link(b4b, b4c)
	var ring_s := _wp(0, 56)
	_link(ring_s, b4c)
	_link(ring_s, _wp(24, 56))
	_link(_wp_at(Vector3(24, 0, 56)), ring_se)
	_link(ring_s, _wp(-24, 56))
	var ring_sw := _wp(-56, 56)
	_link(_wp_at(Vector3(-24, 0, 56)), ring_sw)
	_link(s_west, ring_s)
	# West: pit P3 bridge + west ring.
	var w_mid := _wp(-44, 0)
	_link(w_mid, c[5])
	_link(w_mid, q_nw)
	_link(w_mid, q_sw)
	var ring_w_n := _wp(-56, -30)
	_link(ring_w_n, w_mid)
	_link(ring_w_n, ring_nw)
	var b3a := _wp(-44, 10)
	var b3b := _wp(-54, 10)
	var b3c := _wp(-64, 10)
	_link(b3a, w_mid)
	_link(b3a, b3b)
	_link(b3b, b3c)
	var w_far := _wp(-70, 16)
	_link(w_far, b3c)
	var w_south := _wp(-70, 38)
	_link(w_south, w_far)
	var ring_w_s := _wp(-56, 38)
	_link(ring_w_s, w_south)
	_link(ring_w_s, ring_sw)
	# House chains: through every interior, linked to the streets.
	for entry in _house_chains:
		var points: Array = entry["points"]
		var prev := -1
		for p in points:
			var idx := _wp(p.x, p.z)
			if prev >= 0:
				_link(prev, idx)
			prev = idx
		_link(_wp_at(points[0]), _wp_at(entry["front_link"]))
		_link(_wp_at(points[points.size() - 1]), _wp_at(entry["back_link"]))
