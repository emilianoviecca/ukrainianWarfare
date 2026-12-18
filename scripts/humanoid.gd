extends Node3D
# Soldato basato su Blocky Characters di Kenney (CC0) con divise ridipinte. Avanti = -Z.
# Posture: 0 in piedi, 1 in ginocchio, 2 sdraiato.
const Geo := preload("res://scripts/geo.gd")
const Mats := preload("res://scripts/mats.gd")
const GUN_Y := 1.2
static var cache := {}
static var scene: PackedScene
var rig: Node3D; var inst: Node3D; var ap: AnimationPlayer
var torso: Node3D; var head: Node3D; var arm_l: Node3D; var arm_r: Node3D; var leg_l: Node3D; var leg_r: Node3D
var gun_pivot: Node3D; var gun: MeshInstance3D; var muzzle: Node3D
var crouch_amt := 0.0; var prone_amt := 0.0; var air_amt := 0.0
var dead_flag := false; var cur_anim := ""; var kick := 0.0; var stab := 0.0
var hold_l := Quaternion.IDENTITY; var hold_r := Quaternion.IDENTITY
var gun_kind := ""

static func _faction_mat(faction: String) -> StandardMaterial3D:
	var key := "mat_" + faction
	if cache.has(key): return cache[key]
	var img := Image.new(); img.load_png_from_buffer(FileAccess.get_file_as_bytes("res://assets/soldier_%s.dat" % faction)); img.generate_mipmaps()
	var m := StandardMaterial3D.new(); m.albedo_texture = ImageTexture.create_from_image(img); m.roughness = 0.95; m.metallic_specular = 0.15
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	cache[key] = m; return m

static func _helmet_mesh(faction: String) -> ArrayMesh:
	var key := "helmet_" + faction
	if cache.has(key): return cache[key]
	var col := Color(0.40, 0.41, 0.42) if faction == "nato" else Color(0.25, 0.31, 0.19)
	var g = Geo.new()
	# Elmetto squadrato, coerente con la testa cubica del modello (coordinate del cubo testa: da -1 a 1).
	g.at("plain", Vector3(0, 0.66, 0), Vector3(2.16, 0.86, 2.16), col)
	g.at("plain", Vector3(0, 1.2, 0), Vector3(1.75, 0.3, 1.75), col.lightened(0.06))
	g.at("plain", Vector3(0, 0.25, -0.06), Vector3(2.32, 0.1, 2.46), col.darkened(0.2))
	var m: ArrayMesh = g.build(Mats.get_mat); cache[key] = m; return m

# Armi in scala reale; la canna punta verso -Z.
static func gun_mesh(kind: String) -> ArrayMesh:
	var key := "gun_" + kind
	if cache.has(key): return cache[key]
	var g = Geo.new()
	var bl := Color(0.10, 0.10, 0.10); var gr := Color(0.22, 0.24, 0.22); var tan := Color(0.55, 0.48, 0.36)
	match kind:
		"sudden_death":
			g.at("metal", Vector3(0, 0, -0.05), Vector3(0.06, 0.09, 0.55), gr)
			g.at("metal", Vector3(0, 0.012, -0.72), Vector3(0.026, 0.026, 0.8), bl)
			g.at("metal", Vector3(0, -0.01, 0.38), Vector3(0.055, 0.13, 0.36), gr)
			g.at("metal", Vector3(0, -0.1, -0.02), Vector3(0.045, 0.14, 0.07), bl)
			g.cyl("metal", Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(0, 0.1, 0.14)), 0.03, 0.03, 0.42, 8, bl)
			g.cyl("metal", Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(0, 0.1, -0.28)), 0.042, 0.042, 0.08, 8, bl)
			g.at("metal", Vector3(0, -0.12, -0.36), Vector3(0.02, 0.18, 0.02), bl)
		"terminator":
			g.at("metal", Vector3(0, 0, -0.08), Vector3(0.08, 0.12, 0.62), bl)
			g.at("metal", Vector3(0, 0.01, -0.64), Vector3(0.05, 0.05, 0.5), gr)
			g.at("metal", Vector3(0, -0.01, 0.36), Vector3(0.06, 0.13, 0.34), tan)
			g.at("metal", Vector3(0, -0.14, -0.06), Vector3(0.1, 0.16, 0.14), Color(0.22, 0.25, 0.16))
			g.at("metal", Vector3(0, -0.11, 0.1), Vector3(0.045, 0.13, 0.06), bl)
			g.at("metal", Vector3(0, 0.09, -0.12), Vector3(0.05, 0.05, 0.14), bl)
			for s in [-1.0, 1.0]:
				g.box("metal", Transform3D(Basis(Vector3.FORWARD, s * 0.35), Vector3(s * 0.05, -0.12, -0.76)), Vector3(0.018, 0.22, 0.018), bl)
		"wasp":
			g.at("metal", Vector3(0, 0, -0.06), Vector3(0.06, 0.1, 0.42), bl)
			g.at("metal", Vector3(0, 0.01, -0.36), Vector3(0.035, 0.035, 0.2), gr)
			g.at("metal", Vector3(0, -0.02, 0.24), Vector3(0.04, 0.08, 0.26), gr)
			g.box("metal", Transform3D(Basis(Vector3.RIGHT, -0.2), Vector3(0, -0.17, -0.12)), Vector3(0.04, 0.26, 0.06), bl)
			g.at("metal", Vector3(0, -0.1, 0.03), Vector3(0.04, 0.12, 0.05), bl)
			g.at("metal", Vector3(0, 0.08, -0.08), Vector3(0.04, 0.04, 0.09), Color(0.3, 0.1, 0.1))
		"desert_eagle":
			g.at("metal", Vector3(0, 0, -0.1), Vector3(0.05, 0.07, 0.27), Color(0.55, 0.55, 0.55))
			g.at("metal", Vector3(0, -0.09, -0.01), Vector3(0.045, 0.13, 0.06), bl)
		"knife":
			g.at("metal", Vector3(0, 0, -0.14), Vector3(0.012, 0.045, 0.2), Color(0.78, 0.8, 0.82))
			g.at("metal", Vector3(0, -0.005, 0.0), Vector3(0.03, 0.04, 0.12), bl)
			g.at("metal", Vector3(0, -0.005, -0.045), Vector3(0.05, 0.06, 0.015), bl)
	var m: ArrayMesh = g.build(Mats.get_mat); cache[key] = m; return m

func _find(n: String) -> Node3D:
	return inst.find_child(n, true, false) as Node3D

func setup(faction: String) -> void:
	if scene == null: scene = load("res://assets/models/soldier.glb")
	rig = Node3D.new(); add_child(rig)
	inst = scene.instantiate(); rig.add_child(inst)
	inst.rotation.y = PI
	var fm := _faction_mat(faction)
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		mi.material_override = fm
	torso = _find("torso"); head = _find("head"); arm_l = _find("arm-left"); arm_r = _find("arm-right"); leg_l = _find("leg-left"); leg_r = _find("leg-right")
	inst.scale = Vector3.ONE * 0.72
	ap = inst.find_children("*", "AnimationPlayer", true, false)[0]
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for a in ["idle", "walk", "sprint"]:
		ap.get_animation(a).loop_mode = Animation.LOOP_LINEAR
	ap.get_animation("die").loop_mode = Animation.LOOP_NONE
	ap.play("holding-both"); ap.seek(ap.get_animation("holding-both").length * 0.5, true)
	arm_l.position.x = 0.3; arm_r.position.x = -0.3
	hold_l = Quaternion(Vector3.UP, -0.52) * arm_l.quaternion
	hold_r = Quaternion(Vector3.UP, 0.1) * arm_r.quaternion
	head.scale *= 0.78
	_play("idle")
	var hm := MeshInstance3D.new(); hm.mesh = _helmet_mesh(faction)
	head.get_child(0).add_child(hm)
	gun_pivot = Node3D.new(); gun_pivot.position = Vector3(0, GUN_Y, -0.1); add_child(gun_pivot)
	gun = MeshInstance3D.new(); gun_pivot.add_child(gun)
	muzzle = Node3D.new(); gun.add_child(muzzle)
	set_gun("")

func _play(a: String) -> void:
	if a == cur_anim: return
	cur_anim = a; ap.play(a, 0.14)

func set_gun(kind: String) -> void:
	if kind == gun_kind and gun.mesh != null: return
	gun_kind = kind
	if kind == "" or kind == "fists":
		gun.visible = false; return
	gun.visible = true
	gun.mesh = gun_mesh(kind)
	match kind:
		"desert_eagle": gun.position = Vector3(0.1, 0.03, -0.62); muzzle.position = Vector3(0, 0.0, -0.24)
		"knife": gun.position = Vector3(0.1, 0.0, -0.58); muzzle.position = Vector3(0, 0, -0.24)
		"sudden_death": gun.position = Vector3(0.14, 0.03, -0.34); muzzle.position = Vector3(0, 0.012, -1.12)
		"terminator": gun.position = Vector3(0.14, 0.03, -0.3); muzzle.position = Vector3(0, 0.01, -0.9)
		_: gun.position = Vector3(0.14, 0.03, -0.36); muzzle.position = Vector3(0, 0.01, -0.47)

func animate(dt: float, speed: float, stance: int, pitch := 0.0, airborne := false) -> void:
	if dead_flag:
		ap.advance(dt); return
	var k: float = min(dt * 8.0, 1.0)
	crouch_amt = lerpf(crouch_amt, 1.0 if stance == 1 else 0.0, k)
	prone_amt = lerpf(prone_amt, 1.0 if stance == 2 else 0.0, k)
	air_amt = lerpf(air_amt, 1.0 if airborne else 0.0, min(dt * 12.0, 1.0))
	var a := "idle"
	if stance == 2:
		if speed > 0.2: a = "walk"
	elif speed > 4.3: a = "sprint"
	elif speed > 0.3: a = "walk"
	_play(a)
	if a == "walk": ap.speed_scale = clampf(speed / (1.0 if stance == 2 else 3.0), 0.6, 1.6)
	else: ap.speed_scale = 1.0
	ap.advance(dt)
	kick = max(kick - dt * 9.0, 0.0)
	stab = max(stab - dt * 4.5, 0.0)
	# Braccia ferme sull'arma, inclinate con la mira; da sdraiato puntano avanti sopra la testa.
	var aim := pitch * -1.0 + kick * 0.12
	var pq := Quaternion(Vector3.RIGHT, aim - prone_amt * 1.45 - stab * 0.9)
	arm_l.quaternion = pq * hold_l
	arm_r.quaternion = pq * hold_r
	if crouch_amt > 0.01:
		leg_l.rotation.x += 1.05 * crouch_amt
		leg_r.rotation.x -= 0.5 * crouch_amt
	if air_amt > 0.01:
		leg_l.rotation.x += 0.7 * air_amt; leg_r.rotation.x += 0.35 * air_amt
	# Da sdraiato tutto il corpo ruota in avanti attorno ai piedi e si centra sul punto di appoggio.
	rig.rotation.x = -PI * 0.5 * prone_amt
	rig.position = Vector3(0, -0.42 * crouch_amt + 0.2 * prone_amt, 0.82 * prone_amt)
	var gy := GUN_Y - 0.42 * crouch_amt
	gun_pivot.position = Vector3(0, lerpf(gy, 0.3, prone_amt), lerpf(-0.1, -0.75, prone_amt) + kick * 0.04 - stab * 0.35)
	gun_pivot.rotation.x = pitch * (1.0 - prone_amt * 0.6)

func recoil() -> void:
	kick = 1.0

func melee() -> void:
	stab = 1.0

func die() -> void:
	if dead_flag: return
	dead_flag = true
	gun_pivot.visible = false
	ap.speed_scale = 1.0
	if prone_amt > 0.5:
		ap.stop(); return
	cur_anim = "die"; ap.play("die", 0.08)
