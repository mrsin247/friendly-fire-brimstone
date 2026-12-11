extends Node3D
## Friendly Fire & Brimstone — roster character models (v0.5).
##
## Brick "The Intern" Vance and Mags "Scrapheap" Kowalski, built
## procedurally from primitives with limb pivots (no GLB): the
## pivots ARE the animation rig, so run/idle/aim/death are posed
## in code below. Silhouettes and palettes match Ben's concept
## sheets in concept-art/ (Brick = box/square, yellow helmet,
## navy vest, red tie, big tan backpack; Mags = inverted
## triangle, rust-orange apron, oversized brass mech LEFT arm,
## goggles up, ponytail). Toon shader + inverted-hull outlines,
## same as the rest of the comic look. Character faces -Z;
## right hand is +X, left hand is -X.
##
## Usage: var c = CharacterScript.new(); c.setup("brick"|"mags");
## add_child(c); then c.animate(delta, speed, aiming, crouch, pitch)
## every frame. Collision stays with the owner's capsule — this
## node is pure visuals.

const TOON := preload("res://shaders/toon.gdshader")
const OUTLINE := preload("res://shaders/outline.gdshader")
const INK := Color(0.07, 0.06, 0.12) # indigo-black #12101E

# Brick palette (concept sheet)
const B_HELMET := Color(1.0, 0.843, 0.0) # #FFD700
const B_VEST := Color(0.114, 0.169, 0.325) # #1D2B53
const B_TIE := Color(0.902, 0.349, 0.275) # #E65946
const B_PANTS := Color(0.239, 0.353, 0.502) # #3D5A80
const B_SHIRT := Color(0.96, 0.95, 0.92)
const B_PACK := Color(0.62, 0.48, 0.30)
const B_SHOE := Color(0.36, 0.22, 0.13)
# Mags palette (concept sheet)
const M_APRON := Color(0.851, 0.365, 0.224) # #D95D39
const M_JUMPSUIT := Color(0.239, 0.353, 0.502) # #3D5A80
const M_BRASS := Color(0.78, 0.58, 0.25)
const M_STEEL := Color(0.55, 0.56, 0.58)
const M_TEAL := Color(0.165, 0.620, 0.561) # #2A9D8F
const M_LEATHER := Color(0.35, 0.23, 0.15)
const M_BOOT := Color(0.42, 0.27, 0.16)
# Shared
const SKIN := Color(0.96, 0.76, 0.60)
const SKIN_MAGS := Color(0.93, 0.68, 0.50)
const HAIR := Color(0.32, 0.18, 0.10)
const DARK := Color(0.10, 0.10, 0.14)
const GUNMETAL := Color(0.169, 0.176, 0.208)

var kind: String = "brick"

var _root: Node3D = null # bob / crouch squash / death flop
var _torso: Node3D = null
var _head: Node3D = null
var _arm_l: Node3D = null
var _arm_r: Node3D = null
var _leg_l: Node3D = null
var _leg_r: Node3D = null
var _mats: Dictionary = {} # Color -> ShaderMaterial (unique per character, for hit flash)
var _flash_timer: float = 0.0
var _phase: float = 0.0
var _time: float = 0.0
var _run_amt: float = 0.0
var _aim_amt: float = 0.0
var _crouch_amt: float = 0.0
var _dead: bool = false
var _held_gun: Node3D = null # current gun in the right hand
var _hand_y: float = -0.65
var _weapon_id: String = "ar"
var _swing_timer: float = 0.0


func setup(p_kind: String) -> void:
	kind = p_kind


func _ready() -> void:
	_root = Node3D.new()
	_root.name = "Root"
	add_child(_root)
	if kind == "mags":
		_build_mags()
	else:
		_build_brick()


# ------------------------------------------------------------ materials

func _mat(color: Color) -> ShaderMaterial:
	if _mats.has(color):
		return _mats[color]
	var m := ShaderMaterial.new()
	m.shader = TOON
	m.set_shader_parameter("albedo", color)
	m.set_shader_parameter("ink_color", INK)
	_mats[color] = m
	return m


var _outline_mat: ShaderMaterial = null


func _outline(width: float) -> ShaderMaterial:
	# One material per width is plenty; outlines never flash.
	if _outline_mat == null or absf(float(_outline_mat.get_shader_parameter("outline_width")) - width) > 0.001:
		_outline_mat = ShaderMaterial.new()
		_outline_mat.shader = OUTLINE
		_outline_mat.set_shader_parameter("outline_color", INK)
		_outline_mat.set_shader_parameter("outline_width", width)
	return _outline_mat


func _part(parent: Node3D, mesh: Mesh, pos: Vector3, color: Color,
		rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE,
		outline: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	mi.material_override = _mat(color)
	parent.add_child(mi)
	if outline:
		var o := MeshInstance3D.new()
		o.mesh = mesh
		o.position = pos
		o.rotation = rot
		o.scale = scl
		o.material_override = _outline(0.014)
		parent.add_child(o)
	return mi


func _box(parent: Node3D, pos: Vector3, size: Vector3, color: Color,
		rot: Vector3 = Vector3.ZERO, outline: bool = true) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	return _part(parent, bm, pos, color, rot, Vector3.ONE, outline)


func _sphere(parent: Node3D, pos: Vector3, radius: float, color: Color,
		scl: Vector3 = Vector3.ONE, outline: bool = true) -> MeshInstance3D:
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 14
	sm.rings = 8
	return _part(parent, sm, pos, color, Vector3.ZERO, scl, outline)


func _capsule(parent: Node3D, pos: Vector3, radius: float, height: float,
		color: Color, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var cm := CapsuleMesh.new()
	cm.radius = radius
	cm.height = height
	cm.radial_segments = 10
	return _part(parent, cm, pos, color, rot)


func _cyl(parent: Node3D, pos: Vector3, radius: float, height: float,
		color: Color, rot: Vector3 = Vector3.ZERO, outline: bool = true) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 14
	return _part(parent, cm, pos, color, rot, Vector3.ONE, outline)


func _pivot(parent: Node3D, pos: Vector3, p_name: String) -> Node3D:
	var p := Node3D.new()
	p.name = p_name
	p.position = pos
	parent.add_child(p)
	return p


## Gun in the right hand (v0.6: rifle / handgun / machine gun
## variants so remote players and bots show what they're holding).
## Parent is the right-arm pivot; rotated so the barrel runs along
## the arm and points forward when the arm raises into the aim pose.
func _build_rifle(arm_r: Node3D, hand_y: float) -> void:
	_hand_y = hand_y
	_build_held_weapon(_weapon_id)


func set_weapon(id: String) -> void:
	_weapon_id = id
	if _arm_r != null:
		_build_held_weapon(id)


func _build_held_weapon(id: String) -> void:
	if _held_gun != null:
		_arm_r.remove_child(_held_gun)
		_held_gun.queue_free()
	var gun := Node3D.new()
	gun.name = "Rifle"
	gun.position = Vector3(0.0, _hand_y, -0.02)
	gun.rotation.x = -PI * 0.5
	_arm_r.add_child(gun)
	_held_gun = gun
	match id:
		"handgun":
			_box(gun, Vector3(0, 0.02, -0.04), Vector3(0.055, 0.09, 0.34), GUNMETAL)
			_box(gun, Vector3(0, -0.08, 0.08), Vector3(0.05, 0.15, 0.09),
				Color(0.45, 0.30, 0.18))
			_box(gun, Vector3(0, 0.085, -0.18), Vector3(0.02, 0.04, 0.03), B_TIE,
				Vector3.ZERO, false)
		"mg":
			_box(gun, Vector3(0, 0, 0.02), Vector3(0.12, 0.18, 0.72), GUNMETAL)
			_box(gun, Vector3(0, 0.02, -0.55), Vector3(0.07, 0.07, 0.36), GUNMETAL)
			_box(gun, Vector3(0, -0.02, 0.44), Vector3(0.10, 0.15, 0.16),
				Color(0.45, 0.30, 0.18))
			_box(gun, Vector3(0, 0.14, -0.02), Vector3(0.04, 0.06, 0.30), GUNMETAL)
			_cyl(gun, Vector3(0, -0.17, -0.02), 0.13, 0.09, B_TIE,
				Vector3(0, 0, PI * 0.5))
		_: # assault rifle
			_box(gun, Vector3(0, 0, 0), Vector3(0.09, 0.14, 0.55), GUNMETAL)
			_box(gun, Vector3(0, 0.02, -0.42), Vector3(0.05, 0.05, 0.32), GUNMETAL)
			_box(gun, Vector3(0, -0.13, 0.04), Vector3(0.06, 0.18, 0.10), GUNMETAL)
			_box(gun, Vector3(0, -0.02, 0.33), Vector3(0.08, 0.13, 0.14),
				Color(0.45, 0.30, 0.18))
			_box(gun, Vector3(0, 0.10, -0.05), Vector3(0.04, 0.06, 0.12), B_TIE,
				Vector3.ZERO, false)


## Melee swing: right arm chops across (damage lives in player.gd).
func melee_swing() -> void:
	_swing_timer = 0.28


# ------------------------------------------------------------ Brick

func _build_brick() -> void:
	# Legs: skinny navy pants, brown shoes.
	for side in [-1.0, 1.0]:
		var leg := _pivot(_root, Vector3(0.13 * side, 0.92, 0.0),
			"LegL" if side < 0.0 else "LegR")
		_capsule(leg, Vector3(0, -0.40, 0), 0.095, 0.82, B_PANTS)
		_box(leg, Vector3(0, -0.875, -0.05), Vector3(0.14, 0.09, 0.29), B_SHOE)
		if side < 0.0:
			_leg_l = leg
		else:
			_leg_r = leg
	# Hips + belt pouches.
	_box(_root, Vector3(0, 0.97, 0), Vector3(0.38, 0.24, 0.26), B_PANTS)
	_box(_root, Vector3(0, 1.08, 0), Vector3(0.40, 0.08, 0.28), B_SHOE, Vector3.ZERO, false)
	for side in [-1.0, 1.0]:
		_box(_root, Vector3(0.25 * side, 0.98, -0.02), Vector3(0.13, 0.20, 0.18), B_PACK)
	# Torso: white shirt under a boxy navy utility vest.
	_torso = _pivot(_root, Vector3(0, 1.04, 0), "Torso")
	_box(_torso, Vector3(0, 0.27, 0), Vector3(0.44, 0.56, 0.28), B_SHIRT)
	_box(_torso, Vector3(0, 0.24, -0.015), Vector3(0.50, 0.52, 0.33), B_VEST)
	# Shirt V + red tie showing above the vest zip.
	_box(_torso, Vector3(0, 0.50, -0.16), Vector3(0.20, 0.14, 0.04), B_SHIRT, Vector3.ZERO, false)
	_box(_torso, Vector3(0, 0.44, -0.185), Vector3(0.09, 0.10, 0.03), B_TIE, Vector3.ZERO, false)
	_box(_torso, Vector3(0, 0.24, -0.185), Vector3(0.085, 0.34, 0.03), B_TIE, Vector3.ZERO, false)
	# Vest pouches.
	for px in [-0.14, 0.14]:
		for py in [0.10, 0.34]:
			_box(_torso, Vector3(px, py, -0.20), Vector3(0.17, 0.17, 0.07),
				Color(0.16, 0.23, 0.42), Vector3.ZERO, false)
	# Big tan intern backpack + flap + pocket + shoulder straps.
	_box(_torso, Vector3(0, 0.30, 0.30), Vector3(0.48, 0.64, 0.27), B_PACK)
	_box(_torso, Vector3(0, 0.58, 0.30), Vector3(0.50, 0.14, 0.29), Color(0.52, 0.39, 0.23))
	_box(_torso, Vector3(0, 0.16, 0.46), Vector3(0.34, 0.28, 0.06), Color(0.55, 0.42, 0.26), Vector3.ZERO, false)
	for side in [-1.0, 1.0]:
		_box(_torso, Vector3(0.18 * side, 0.34, -0.17), Vector3(0.09, 0.44, 0.04),
			B_PACK, Vector3.ZERO, false)
	# Arms: white rolled sleeves, skin forearms and hands.
	for side in [-1.0, 1.0]:
		var arm := _pivot(_torso, Vector3(0.31 * side, 0.46, 0.0),
			"ArmL" if side < 0.0 else "ArmR")
		_capsule(arm, Vector3(0, -0.16, 0), 0.09, 0.36, B_SHIRT)
		_capsule(arm, Vector3(0, -0.44, 0), 0.072, 0.34, SKIN)
		_sphere(arm, Vector3(0, -0.65, 0), 0.078, SKIN)
		if side < 0.0:
			_arm_l = arm
		else:
			_arm_r = arm
	_build_rifle(_arm_r, -0.65)
	# Head: worried face, glasses, yellow safety helmet.
	_head = _pivot(_torso, Vector3(0, 0.58, 0), "Head")
	_sphere(_head, Vector3(0, 0.12, 0), 0.19, SKIN, Vector3(0.92, 1.05, 0.95))
	_box(_head, Vector3(0, 0.08, -0.185), Vector3(0.05, 0.07, 0.04), SKIN, Vector3.ZERO, false) # nose
	for side in [-1.0, 1.0]:
		# Glasses: dark rims + pale lenses + worried angled brows.
		_box(_head, Vector3(0.085 * side, 0.16, -0.175), Vector3(0.13, 0.13, 0.02),
			DARK, Vector3.ZERO, false)
		_box(_head, Vector3(0.085 * side, 0.16, -0.19), Vector3(0.10, 0.10, 0.012),
			Color(0.75, 0.92, 0.95), Vector3.ZERO, false)
		_sphere(_head, Vector3(0.085 * side, 0.16, -0.20), 0.022, DARK,
			Vector3.ONE, false)
		_box(_head, Vector3(0.085 * side, 0.255, -0.17), Vector3(0.11, 0.025, 0.02),
			HAIR, Vector3(0, 0, 0.55 * side), false)
	_box(_head, Vector3(0, 0.17, -0.18), Vector3(0.06, 0.025, 0.02), DARK, Vector3.ZERO, false)
	_box(_head, Vector3(0, -0.015, -0.175), Vector3(0.10, 0.025, 0.02),
		Color(0.45, 0.25, 0.20), Vector3.ZERO, false) # nervous mouth
	# Helmet dome + brim + ridge.
	_sphere(_head, Vector3(0, 0.24, 0.01), 0.235, B_HELMET, Vector3(1.0, 0.78, 1.05))
	_cyl(_head, Vector3(0, 0.20, 0), 0.27, 0.035, B_HELMET)
	_box(_head, Vector3(0, 0.40, 0), Vector3(0.07, 0.06, 0.34), B_HELMET, Vector3.ZERO, false)


# ------------------------------------------------------------ Mags

func _build_mags() -> void:
	# Legs: sturdy jumpsuit blue, knee pads, chunky boots.
	for side in [-1.0, 1.0]:
		var leg := _pivot(_root, Vector3(0.17 * side, 0.90, 0.0),
			"LegL" if side < 0.0 else "LegR")
		_capsule(leg, Vector3(0, -0.38, 0), 0.135, 0.80, M_JUMPSUIT)
		_sphere(leg, Vector3(0, -0.44, -0.11), 0.11, M_STEEL, Vector3(1.0, 1.1, 0.55))
		_box(leg, Vector3(0, -0.82, -0.04), Vector3(0.18, 0.17, 0.33), M_BOOT)
		if side < 0.0:
			_leg_l = leg
		else:
			_leg_r = leg
	# Hips + apron skirt + tool belt with wrench.
	_box(_root, Vector3(0, 0.95, 0), Vector3(0.50, 0.28, 0.34), M_JUMPSUIT)
	_box(_root, Vector3(0, 0.72, -0.20), Vector3(0.52, 0.58, 0.05), M_APRON,
		Vector3(0.06, 0, 0))
	_box(_root, Vector3(0.10, 0.66, -0.235), Vector3(0.24, 0.20, 0.03),
		Color(0.72, 0.29, 0.17), Vector3(0.06, 0, 0), false) # apron pocket
	_box(_root, Vector3(0, 1.06, 0), Vector3(0.54, 0.10, 0.38), M_LEATHER, Vector3.ZERO, false)
	_box(_root, Vector3(-0.30, 0.94, -0.05), Vector3(0.16, 0.22, 0.14), M_LEATHER) # pouch
	# Wrench hanging on the right hip.
	_box(_root, Vector3(0.30, 0.88, -0.10), Vector3(0.045, 0.30, 0.045), M_STEEL,
		Vector3(0, 0, 0.15), false)
	_cyl(_root, Vector3(0.325, 1.02, -0.10), 0.055, 0.04, M_STEEL,
		Vector3(PI * 0.5, 0, 0), false)
	# Torso: broad jumpsuit chest, apron bib, leather straps.
	_torso = _pivot(_root, Vector3(0, 1.02, 0), "Torso")
	_box(_torso, Vector3(0, 0.28, 0), Vector3(0.64, 0.58, 0.38), M_JUMPSUIT)
	_box(_torso, Vector3(0, 0.24, -0.205), Vector3(0.52, 0.54, 0.05), M_APRON)
	_box(_torso, Vector3(-0.12, 0.36, -0.24), Vector3(0.18, 0.14, 0.03),
		Color(0.72, 0.29, 0.17), Vector3.ZERO, false) # chest pocket
	for side in [-1.0, 1.0]:
		_box(_torso, Vector3(0.19 * side, 0.48, -0.20), Vector3(0.09, 0.30, 0.04),
			M_LEATHER, Vector3(0, 0, -0.18 * side), false)
	# Right arm (+X): muscular, bandage wrap, big work glove.
	_arm_r = _pivot(_torso, Vector3(0.40, 0.48, 0.0), "ArmR")
	_sphere(_arm_r, Vector3(0, -0.04, 0), 0.17, SKIN_MAGS, Vector3(1.0, 1.1, 1.0))
	_capsule(_arm_r, Vector3(0, -0.22, 0), 0.13, 0.40, SKIN_MAGS)
	_cyl(_arm_r, Vector3(0, -0.16, 0), 0.145, 0.10, Color(0.90, 0.87, 0.80),
		Vector3.ZERO, false) # bandage
	_capsule(_arm_r, Vector3(0, -0.50, 0), 0.11, 0.34, SKIN_MAGS)
	_box(_arm_r, Vector3(0, -0.72, 0), Vector3(0.16, 0.20, 0.17), M_LEATHER) # glove
	_build_rifle(_arm_r, -0.72)
	# Left arm (-X): the oversized brass-and-steel mech arm.
	_arm_l = _pivot(_torso, Vector3(-0.47, 0.50, 0.0), "ArmL")
	_sphere(_arm_l, Vector3(-0.04, -0.02, 0), 0.25, M_BRASS, Vector3(1.0, 1.05, 1.0)) # pauldron
	_cyl(_arm_l, Vector3(-0.02, -0.30, 0), 0.15, 0.34, M_BRASS)
	_sphere(_arm_l, Vector3(-0.02, -0.50, 0), 0.14, M_STEEL) # elbow joint
	_box(_arm_l, Vector3(-0.02, -0.74, 0), Vector3(0.27, 0.40, 0.27), M_BRASS) # forearm
	_box(_arm_l, Vector3(-0.02, -0.74, -0.15), Vector3(0.20, 0.30, 0.04), M_STEEL,
		Vector3.ZERO, false) # forearm plate
	_box(_arm_l, Vector3(-0.02, -1.02, 0), Vector3(0.20, 0.18, 0.20), M_STEEL) # mech hand
	for fx in [-0.07, 0.0, 0.07]:
		_box(_arm_l, Vector3(-0.02 + fx, -1.17, 0), Vector3(0.05, 0.14, 0.06),
			M_BRASS, Vector3.ZERO, false) # fingers
	# Head: hair, ponytail, goggles pushed up, grease smudge.
	_head = _pivot(_torso, Vector3(0, 0.60, 0), "Head")
	_sphere(_head, Vector3(0, 0.12, 0), 0.20, SKIN_MAGS, Vector3(0.94, 1.05, 0.96))
	_sphere(_head, Vector3(0, 0.20, 0.06), 0.215, HAIR, Vector3(0.98, 0.92, 1.0))
	_capsule(_head, Vector3(0, 0.02, 0.30), 0.085, 0.42, HAIR, Vector3(0.7, 0, 0)) # ponytail
	_box(_head, Vector3(0, 0.07, -0.19), Vector3(0.05, 0.08, 0.04), SKIN_MAGS, Vector3.ZERO, false)
	for side in [-1.0, 1.0]:
		_sphere(_head, Vector3(0.08 * side, 0.15, -0.185), 0.024, DARK, Vector3.ONE, false)
		_box(_head, Vector3(0.08 * side, 0.215, -0.18), Vector3(0.11, 0.03, 0.02),
			HAIR, Vector3(0, 0, -0.25 * side), false) # determined brows
	_box(_head, Vector3(0.02, 0.0, -0.185), Vector3(0.11, 0.025, 0.02),
		Color(0.45, 0.25, 0.20), Vector3(0, 0, 0.12), false) # smirk
	_sphere(_head, Vector3(0.13, 0.05, -0.15), 0.05, Color(0.25, 0.20, 0.16),
		Vector3(1.0, 0.8, 0.35), false) # grease smudge
	# Goggles on the forehead: strap band + brass rims + teal lenses.
	_cyl(_head, Vector3(0, 0.27, 0.01), 0.215, 0.09, M_LEATHER, Vector3(0.25, 0, 0), false)
	for side in [-1.0, 1.0]:
		_cyl(_head, Vector3(0.095 * side, 0.30, -0.17), 0.082, 0.07, M_BRASS,
			Vector3(PI * 0.5 - 0.25, 0, 0), false)
		_cyl(_head, Vector3(0.095 * side, 0.305, -0.20), 0.064, 0.03, M_TEAL,
			Vector3(PI * 0.5 - 0.25, 0, 0), false)


# ------------------------------------------------------------ animation

## Procedural pose. speed = horizontal m/s, aiming = gun up,
## pitch = look pitch (rad, +up), ads = 0..1 aim-down-sights.
## Call every frame.
func animate(delta: float, speed: float, aiming: bool, crouching: bool,
		pitch: float, ads: float = 0.0) -> void:
	if _root == null or _dead:
		return
	_time += delta
	var run_target := clampf(speed / 6.5, 0.0, 1.0)
	_run_amt = move_toward(_run_amt, run_target, delta * 6.0)
	# Sprint (L3 run, ~11 m/s): bigger strides, harder arm pump,
	# more forward lean — a jog/run cycle distinct from the walk.
	var sprint_amt := clampf((speed - 7.5) / 3.5, 0.0, 1.0)
	_aim_amt = move_toward(_aim_amt, 1.0 if aiming else 0.0, delta * 8.0)
	_crouch_amt = move_toward(_crouch_amt, 1.0 if crouching else 0.0, delta * 8.0)
	if speed > 0.3:
		_phase += delta * (3.0 + speed * 1.55)
	var swing := sin(_phase) * (0.78 + 0.35 * sprint_amt) * _run_amt
	var k := 1.0 - exp(-14.0 * delta)
	_leg_l.rotation.x = lerpf(_leg_l.rotation.x, swing, k)
	_leg_r.rotation.x = lerpf(_leg_r.rotation.x, -swing, k)
	# Arms: swing opposite the legs, or raise into the aim pose.
	# Mags' mech arm swings heavier, with a phase lag.
	var mech_lag := 0.6 if kind == "mags" else 0.0
	var mech_amp := 1.25 if kind == "mags" else 1.0
	var arm_l_swing := sin(_phase - mech_lag) * (0.62 + 0.38 * sprint_amt) * mech_amp * _run_amt
	var arm_r_swing := -sin(_phase) * (0.62 + 0.38 * sprint_amt) * _run_amt
	var idle_sway := sin(_time * 1.8) * 0.04
	var arm_l_x := lerpf(arm_l_swing + idle_sway, 1.02 + pitch * 0.8, _aim_amt)
	var arm_r_x := lerpf(arm_r_swing - idle_sway, 1.22 + pitch * 0.8, _aim_amt)
	# ADS: both arms come up to the sight line, head tucks in.
	arm_l_x = lerpf(arm_l_x, 1.30 + pitch * 0.85, ads)
	arm_r_x = lerpf(arm_r_x, 1.38 + pitch * 0.85, ads)
	# Melee swing chops the right arm across the body.
	var swing_arc := 0.0
	if _swing_timer > 0.0:
		_swing_timer -= delta
		swing_arc = sin((1.0 - clampf(_swing_timer / 0.28, 0.0, 1.0)) * PI)
		arm_r_x = lerpf(arm_r_x, 1.9, swing_arc)
	_arm_l.rotation.x = lerpf(_arm_l.rotation.x, arm_l_x, k)
	_arm_r.rotation.x = lerpf(_arm_r.rotation.x, arm_r_x, k)
	_arm_l.rotation.z = lerpf(_arm_l.rotation.z, lerpf(0.10, -0.15, _aim_amt), k)
	_arm_r.rotation.z = lerpf(_arm_r.rotation.z,
		lerpf(-0.10, 0.10, _aim_amt) + swing_arc * 0.9, k)
	# Bob, lean, crouch squash.
	var bob := absf(sin(_phase)) * (0.055 + 0.045 * sprint_amt) * _run_amt \
		+ sin(_time * 2.0) * 0.012 * (1.0 - _run_amt)
	_root.position.y = bob - _crouch_amt * 0.30
	# rotation.x positive leans the top backward (+Z); forward
	# lean and look-down are negative, look-up positive.
	_torso.rotation.x = lerpf(_torso.rotation.x,
		-(0.14 * _run_amt + 0.22 * sprint_amt + 0.38 * _crouch_amt), k)
	_head.rotation.x = lerpf(_head.rotation.x,
		pitch * 0.55 * _aim_amt + 0.10 * _run_amt, k)
	if kind == "brick":
		# Nervous tremble.
		_head.rotation.z = sin(_time * 13.0) * 0.012
	else:
		_head.rotation.z = sin(_phase) * 0.03 * _run_amt


## Hit flash: whole model pops white briefly (bots used to flash
## their capsule; same read, now on the character).
func flash() -> void:
	_flash_timer = 0.12
	for color in _mats:
		(_mats[color] as ShaderMaterial).set_shader_parameter("albedo", Color(1, 1, 1))
	scale = Vector3.ONE * 1.06


func _process(delta: float) -> void:
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0:
			for color in _mats:
				(_mats[color] as ShaderMaterial).set_shader_parameter("albedo", color)
			scale = Vector3.ONE


## Death flop for remote players (bots flop their whole body in
## bot.gd; the local player hides, FPS camera is inside Brick).
func set_dead_flop(dead: bool) -> void:
	_dead = dead
	if _root == null:
		return
	if dead:
		var tween := create_tween()
		tween.tween_property(_root, "rotation:x", -PI * 0.5, 0.35) \
			.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_property(_root, "position:y", 0.25, 0.35)
	else:
		_root.rotation = Vector3.ZERO
		_root.position = Vector3.ZERO
