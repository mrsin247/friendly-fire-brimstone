extends Node3D
## Friendly Fire & Brimstone — weapon arsenal (v0.6).
##
## Ben asked for different guns: a main, a secondary, a machine
## gun, and grenades. This node (Head/GunPivot) now carries three
## hitscan weapons with Gem's balance numbers plus a grenade count:
##   ar       assault rifle  24/38, 650 RPM auto, 30 mag (start)
##   handgun  secondary      28/45, 420 RPM semi, 15 mag (start,
##            fast draw, 1.15x move speed)
##   mg       machine gun    22/33, 750 RPM auto, 100 mag (arena
##            pickup, 0.82x move speed, spread grows while firing)
## Grenades are thrown by the player (scripts/grenade.gd physics,
## host-authoritative explosion in scripts/net.gd); the count and
## HUD live here. Melee is also player-driven; this node plays the
## swing animation.
##
## Shots fire along the player's shared aim ray (from the Head
## node) so they always go through the crosshair in FPS and TPS.
## Hip spread is small; ADS (player sets ads_amount) tightens it
## to near-zero. Feedback per gun: tracer color/width, muzzle
## flash, kick, synthesized shot sound, damage numbers, hit marker.

const Sfx := preload("res://scripts/sfx.gd")

const RANGE: float = 200.0
const TRACER_LIFE: float = 0.13
const MAX_GRENADES: int = 2 # Gem: 2 carried
const START_GRENADES: int = 2

# Gem's weapon table (100 HP baseline). dmg = body/head.
const WEAPONS := {
	"ar": {
		"name": "ASSAULT RIFLE", "dmg_body": 24, "dmg_head": 38,
		"interval": 0.1, "mag": 30, "reload": 1.4, "auto": true,
		"speed_mult": 1.0, "draw": 0.35, "kick": 0.055,
		"spread_deg": 0.55, "tracer": Color(1.0, 0.82, 0.2),
		"tracer_w": 0.09, "sound": "ar", "pitch": 1.0,
		"muzzle": Vector3(0, 0.02, -0.6),
		"ads_zoom": 1.35, "ads_move": 0.85, "ads_spread": 0.35,
	},
	"handgun": {
		"name": "HANDGUN", "dmg_body": 28, "dmg_head": 48,
		"interval": 0.1667, "mag": 12, "reload": 1.0, "auto": false,
		"speed_mult": 1.15, "draw": 0.22, "kick": 0.075,
		"spread_deg": 0.7, "tracer": Color(0.55, 0.95, 1.0),
		"tracer_w": 0.055, "sound": "handgun", "pitch": 1.15,
		"muzzle": Vector3(0, 0.03, -0.34),
		"ads_zoom": 1.20, "ads_move": 0.98, "ads_spread": 0.35,
	},
	"mg": {
		"name": "MACHINE GUN", "dmg_body": 22, "dmg_head": 33,
		"interval": 0.0833, "mag": 75, "reload": 2.6, "auto": true,
		"speed_mult": 0.82, "draw": 0.55, "kick": 0.04,
		"spread_deg": 0.5, "tracer": Color(1.0, 0.5, 0.2),
		"tracer_w": 0.11, "sound": "mg", "pitch": 0.85,
		"muzzle": Vector3(0, 0.02, -0.72),
		"ads_zoom": 1.25, "ads_move": 0.65, "ads_spread": 0.35,
	},
}
const ORDER: Array[String] = ["ar", "handgun", "mg"]

var current: String = "ar"
var owned: Dictionary = {"ar": true, "handgun": true, "mg": false}
var ammo: Dictionary = {"ar": 30, "handgun": 12, "mg": 75}
var grenades: int = START_GRENADES
var firing: bool = false
var ads_amount: float = 0.0 # 0 hip .. 1 aimed; player drives this
var ads_offset: Vector3 = Vector3.ZERO # gun raise into the sight line

var _cooldown: float = 0.0
var _reloading: bool = false
var _reload_timer: float = 0.0
var _draw_timer: float = 0.0
var _trigger_prev: bool = false
var _mg_bloom: float = 1.6 # reverse bloom: starts wide, tightens as you hold fire
var _muzzle: Marker3D = null
var _flash: MeshInstance3D = null
var _flash_timer: float = 0.0
var _kick: float = 0.0
var _swing_timer: float = 0.0
var _base_pos: Vector3 = Vector3.ZERO
var _shot_player: AudioStreamPlayer = null
var _ui_player: AudioStreamPlayer = null
var _gun_nodes: Dictionary = {} # weapon id -> Node3D viewmodel
var _viewmodel_on: bool = true


func _ready() -> void:
	_base_pos = position
	_build_viewmodels()
	_shot_player = AudioStreamPlayer.new()
	_shot_player.volume_db = -6.0
	add_child(_shot_player)
	_ui_player = AudioStreamPlayer.new()
	_ui_player.volume_db = -10.0
	add_child(_ui_player)
	_apply_current()


func def() -> Dictionary:
	return WEAPONS[current]


func current_ammo() -> int:
	return int(ammo[current])


func get_speed_mult() -> float:
	return float(def()["speed_mult"])


func set_firing(value: bool) -> void:
	firing = value


## FPS shows the viewmodel gun; TPS / remote players hold the
## character model's gun instead, so hide these boxes (the muzzle
## flash and tracer origin stay where they are).
func set_viewmodel_visible(value: bool) -> void:
	_viewmodel_on = value
	_apply_current()


func start_reload() -> void:
	if _reloading or current_ammo() >= int(def()["mag"]):
		return
	_reloading = true
	_reload_timer = float(def()["reload"])
	_update_hud()


## Cycle to the next/previous owned weapon (d-pad, Q, SWAP button).
func cycle(dir: int) -> void:
	var idx := ORDER.find(current)
	for step in range(1, ORDER.size() + 1):
		var cand: String = ORDER[(idx + dir * step) % ORDER.size()]
		if bool(owned[cand]):
			switch_to(cand)
			return


func switch_to(id: String) -> void:
	if id == current or not bool(owned.get(id, false)):
		return
	current = id
	_reloading = false
	_cooldown = 0.0
	_mg_bloom = 1.6
	_draw_timer = float(def()["draw"])
	_apply_current()
	_play_ui("swap")
	_update_hud()
	# Tell Net so remote copies of us hold the right gun.
	var net := _get_net()
	if net != null:
		net.call("notify_weapon_changed", current)


## Arena pickup: grant a weapon (full mag) and draw it.
func grant(id: String) -> void:
	owned[id] = true
	ammo[id] = int(WEAPONS[id]["mag"])
	if current != id:
		switch_to(id)
	else:
		_update_hud()
	_play_ui("pickup")


func add_grenades(n: int) -> void:
	grenades = mini(MAX_GRENADES, grenades + n)
	_play_ui("pickup")
	_update_hud()


func try_use_grenade() -> bool:
	if grenades <= 0:
		return false
	grenades -= 1
	_update_hud()
	return true


## Respawn: mags refilled, grenades topped back up to the start
## count (never taken away), MG ownership kept.
func refill_on_respawn() -> void:
	for id in ORDER:
		ammo[id] = int(WEAPONS[id]["mag"])
	grenades = maxi(grenades, START_GRENADES)
	_reloading = false
	_update_hud()


## Melee swing animation (damage/range live in player.gd).
func melee_swing() -> void:
	_swing_timer = 0.28


func _play_ui(kind: String) -> void:
	if _ui_player != null:
		_ui_player.stream = Sfx.stream(kind)
		_ui_player.play()


func _apply_current() -> void:
	for id in _gun_nodes:
		(_gun_nodes[id] as Node3D).visible = _viewmodel_on and id == current
	if _muzzle != null:
		_muzzle.position = def()["muzzle"]
	if _flash != null:
		_flash.position = def()["muzzle"] + Vector3(0, 0, -0.12)


func _main_scene() -> Node:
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
		hud.call("set_weapon", String(def()["name"]), current_ammo(),
			int(def()["mag"]), _reloading, grenades)


func refresh_hud() -> void:
	_update_hud()


func _word(pos: Vector3, text: String, color: Color) -> void:
	var main := _main_scene()
	if main == null:
		return
	var map := main.get_node_or_null("Map")
	if map != null:
		map.call("spawn_word", pos, text, color)


# ------------------------------------------------------------ viewmodels

func _build_viewmodels() -> void:
	var gun_mat := ShaderMaterial.new()
	gun_mat.shader = preload("res://shaders/toon.gdshader")
	gun_mat.set_shader_parameter("albedo", Color(0.169, 0.176, 0.208))
	gun_mat.set_shader_parameter("ink_color", Color(0.07, 0.06, 0.12))
	var accent_mat := ShaderMaterial.new()
	accent_mat.shader = preload("res://shaders/toon.gdshader")
	accent_mat.set_shader_parameter("albedo", Color(1.0, 0.435, 0.380))
	accent_mat.set_shader_parameter("ink_color", Color(0.07, 0.06, 0.12))
	var wood_mat := ShaderMaterial.new()
	wood_mat.shader = preload("res://shaders/toon.gdshader")
	wood_mat.set_shader_parameter("albedo", Color(0.45, 0.30, 0.18))
	wood_mat.set_shader_parameter("ink_color", Color(0.07, 0.06, 0.12))

	# Assault rifle: receiver, barrel, magazine, stock, coral sight.
	var ar := Node3D.new()
	ar.name = "GunAR"
	add_child(ar)
	_add_box(ar, Vector3(0, 0, 0), Vector3(0.09, 0.14, 0.55), gun_mat, 0.03)
	_add_box(ar, Vector3(0, 0.02, -0.42), Vector3(0.05, 0.05, 0.3), gun_mat, 0.02)
	_add_box(ar, Vector3(0, -0.12, 0.05), Vector3(0.06, 0.16, 0.1), gun_mat, 0.02)
	_add_box(ar, Vector3(0, -0.02, 0.32), Vector3(0.08, 0.12, 0.12), wood_mat, 0.02)
	_add_box(ar, Vector3(0, 0.09, -0.05), Vector3(0.04, 0.05, 0.12), accent_mat, 0.015)
	_gun_nodes["ar"] = ar

	# Handgun: stubby slide, grip, tiny sight.
	var hg := Node3D.new()
	hg.name = "GunHandgun"
	add_child(hg)
	_add_box(hg, Vector3(0, 0.02, -0.06), Vector3(0.055, 0.09, 0.34), gun_mat, 0.02)
	_add_box(hg, Vector3(0, -0.09, 0.06), Vector3(0.05, 0.16, 0.09), wood_mat, 0.02)
	_add_box(hg, Vector3(0, 0.085, -0.20), Vector3(0.02, 0.04, 0.03), accent_mat, 0.01)
	_add_box(hg, Vector3(0, 0.085, 0.08), Vector3(0.045, 0.035, 0.03), gun_mat, 0.01)
	_gun_nodes["handgun"] = hg

	# Machine gun: long fat receiver, drum magazine, carry handle,
	# chunky barrel — reads heavy at a glance.
	var mg := Node3D.new()
	mg.name = "GunMG"
	add_child(mg)
	_add_box(mg, Vector3(0, 0, 0.02), Vector3(0.12, 0.18, 0.72), gun_mat, 0.035)
	_add_box(mg, Vector3(0, 0.02, -0.55), Vector3(0.07, 0.07, 0.36), gun_mat, 0.02)
	_add_box(mg, Vector3(0, -0.02, 0.44), Vector3(0.10, 0.15, 0.16), wood_mat, 0.02)
	_add_box(mg, Vector3(0, 0.14, -0.02), Vector3(0.04, 0.06, 0.30), gun_mat, 0.015)
	var drum := MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = 0.13
	dm.bottom_radius = 0.13
	dm.height = 0.09
	dm.radial_segments = 16
	drum.mesh = dm
	drum.position = Vector3(0, -0.17, -0.02)
	drum.rotation.z = PI * 0.5
	drum.material_override = accent_mat
	mg.add_child(drum)
	_gun_nodes["mg"] = mg

	_muzzle = Marker3D.new()
	add_child(_muzzle)
	# Muzzle flash: unshaded star ball, shown a few frames per shot.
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
	_flash.visible = false
	add_child(_flash)


func _add_box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material,
		outline_width: float) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	var o := MeshInstance3D.new()
	o.mesh = bm
	o.position = pos
	var om := ShaderMaterial.new()
	om.shader = preload("res://shaders/outline.gdshader")
	om.set_shader_parameter("outline_color", Color(0.07, 0.06, 0.12))
	om.set_shader_parameter("outline_width", outline_width)
	o.material_override = om
	parent.add_child(o)


# ---------------------------------------------------------------- firing

func _process(delta: float) -> void:
	# Kick recovery, draw raise, melee swing, flash lifetime.
	var draw_dip := 0.0
	if _draw_timer > 0.0:
		_draw_timer -= delta
		draw_dip = -0.22 * clampf(_draw_timer / float(def()["draw"]), 0.0, 1.0)
	if _kick > 0.001:
		_kick = move_toward(_kick, 0.0, delta * 1.6)
	var swing_rot := 0.0
	var swing_pos := Vector3.ZERO
	if _swing_timer > 0.0:
		_swing_timer -= delta
		var t := 1.0 - clampf(_swing_timer / 0.28, 0.0, 1.0)
		var arc := sin(t * PI)
		swing_rot = -1.1 * arc
		swing_pos = Vector3(-0.18 * arc, 0.10 * arc, -0.25 * arc)
	position = _base_pos + ads_offset + Vector3(0, _kick * 0.35 + draw_dip, _kick) + swing_pos
	rotation.x = _kick * 0.55 + swing_rot
	rotation.z = swing_rot * 0.4
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0 and _flash != null:
			_flash.visible = false
	# Reverse bloom recovers (widens) when not firing.
	if not firing:
		_mg_bloom = minf(1.6, _mg_bloom + delta * 2.2)
	if _reloading:
		_reload_timer -= delta
		if _reload_timer <= 0.0:
			_reloading = false
			ammo[current] = int(def()["mag"])
			_update_hud()
		_trigger_prev = firing
		return
	_cooldown -= delta
	var want_shot := false
	if firing and _draw_timer <= 0.0 and _swing_timer <= 0.0:
		if bool(def()["auto"]):
			want_shot = _cooldown <= 0.0
		else:
			# Semi-auto: one shot per trigger pull.
			want_shot = not _trigger_prev and _cooldown <= 0.0
	if want_shot:
		_shoot()
		_cooldown = float(def()["interval"])
	_trigger_prev = firing


func _shoot() -> void:
	if current_ammo() <= 0:
		start_reload()
		return
	ammo[current] = current_ammo() - 1
	var d := def()
	# Feedback first: flash, kick, crack — even if the ray hits sky.
	if _flash != null:
		_flash.visible = true
		_flash.rotation.z = randf() * TAU
		var s := randf_range(0.85, 1.5)
		_flash.scale = Vector3(s, s, s * 1.8)
		_flash_timer = 0.045
	_kick = minf(_kick + float(d["kick"]), 0.13)
	if current == "mg":
		# Reverse bloom (Gem): each shot tightens the cone.
		_mg_bloom = maxf(0.0, _mg_bloom - 0.22)
	if _shot_player != null:
		_shot_player.stream = Sfx.stream(String(d["sound"]))
		_shot_player.pitch_scale = float(d["pitch"]) * randf_range(0.95, 1.06)
		_shot_player.play()
	var head := get_parent() as Node3D
	var origin: Vector3 = head.global_position
	var dir: Vector3 = -head.global_transform.basis.z
	# Hip spread, tightened to near-zero by ADS. MG heat adds more.
	var ads_spread_mult := lerpf(1.0, float(d["ads_spread"]), ads_amount)
	var spread_deg := float(d["spread_deg"]) * ads_spread_mult
	if current == "mg":
		spread_deg += _mg_bloom * ads_spread_mult
	if spread_deg > 0.01:
		var right := head.global_transform.basis.x
		var up := head.global_transform.basis.y
		var a := deg_to_rad(randf_range(-spread_deg, spread_deg))
		var b := deg_to_rad(randf_range(-spread_deg, spread_deg))
		dir = (dir + right * tan(a) + up * tan(b)).normalized()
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
			var dmg := int(d["dmg_head"] if headshot else d["dmg_body"])
			var net := _get_net()
			if net != null:
				net.call("report_bot_hit", int(victim.get("bot_id")), headshot, dmg)
			if hud != null:
				hud.call("flash_hit", headshot)
			_word(end + Vector3(0, 0.35, 0), "%d!" % dmg,
				Color(1.0, 0.85, 0.25) if headshot else Color(1.0, 0.55, 0.4))
			spawn_impact(self, end, Color(1.0, 0.45, 0.35))
		elif collider is Node and (collider as Node).is_in_group("player"):
			hit_player = true
			# Multiplayer hit: Net routes it to the host, which owns HP.
			var victim2 := collider as Node3D
			var headshot2: bool = end.y - victim2.global_position.y > 1.35
			var dmg2 := int(d["dmg_head"] if headshot2 else d["dmg_body"])
			var net2 := _get_net()
			if net2 != null:
				net2.call("report_player_hit", int(victim2.get("peer_id")), headshot2, dmg2)
			if hud != null:
				hud.call("flash_hit", headshot2)
			_word(end, "OW!", Color(1.0, 0.435, 0.38))
			spawn_impact(self, end, Color(1.0, 0.45, 0.35))
		else:
			_word(end, "PING!", Color(0.4, 0.95, 1.0))
			spawn_impact(self, end, Color(0.95, 0.9, 0.7))
	spawn_tracer(_main_scene(), _muzzle.global_position, end,
		d["tracer"], float(d["tracer_w"]))
	var net3 := _get_net()
	if net3 != null:
		net3.call("notify_shot", _muzzle.global_position, end, hit_player, current)
	_update_hud()


## Tracer look per weapon id (remote-shot rendering shares it).
static func tracer_style(weapon_id: String) -> Array:
	var d: Dictionary = WEAPONS.get(weapon_id, WEAPONS["ar"])
	return [d["tracer"], float(d["tracer_w"])]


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
