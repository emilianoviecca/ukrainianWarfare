extends Node3D
# Soldato costruito via codice, in scala reale (1,80 m): arti arrotondati, mimetica, giubbotto ed elmetto.
# Le braccia impugnano l'arma con una cinematica inversa a due segmenti; le posture sono animate via codice.
# Avanti = -Z. Posture: 0 in piedi, 1 in ginocchio, 2 sdraiato.
const Geo := preload("res://scripts/geo.gd")
const Mats := preload("res://scripts/mats.gd")
static var cache := {}
const UPPER := 0.31; const FORE := 0.27 # braccio e avambraccio
const THIGH := 0.44; const SHIN := 0.43
const HIP_Y := 0.95
# Punti dell'arma nel suo sistema locale: fine del calcio, impugnatura, appoggio della mano sinistra, volata.
const GRIPS := {
	"sudden_death": {"stock": 0.56, "grip": Vector3(0, -0.09, -0.02), "fore": Vector3(0, -0.03, -0.24), "muzzle": Vector3(0, 0.012, -1.12)},
	"terminator": {"stock": 0.53, "grip": Vector3(0, -0.1, 0.1), "fore": Vector3(0, -0.06, -0.28), "muzzle": Vector3(0, 0.01, -0.89)},
	"wasp": {"stock": 0.37, "grip": Vector3(0, -0.1, 0.03), "fore": Vector3(0, -0.12, -0.12), "muzzle": Vector3(0, 0.01, -0.46)},
	"desert_eagle": {"stock": 0.0, "grip": Vector3(0, -0.08, 0.0), "fore": Vector3(0, -0.08, 0.0), "muzzle": Vector3(0, 0.0, -0.24)},
}
var hips: Node3D; var spine: Node3D; var head: Node3D
var sh_l: Node3D; var el_l: Node3D; var sh_r: Node3D; var el_r: Node3D
var hip_l: Node3D; var knee_l: Node3D; var hip_r: Node3D; var knee_r: Node3D; var foot_l: Node3D; var foot_r: Node3D
var gun_pivot: Node3D; var gun: MeshInstance3D; var muzzle: Node3D; var knife_hand: Node3D
var crouch_amt := 0.0; var prone_amt := 0.0; var air_amt := 0.0; var dead_amt := 0.0
var dead_flag := false; var kick := 0.0; var stab := 0.0; var phase := 0.0; var t := 0.0
var gun_kind := ""

# ---------------- mesh ----------------
static func _mat(faction: String) -> Material:
	var key := "soldier_" + faction
	if cache.has(key): return cache[key]
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
uniform sampler2D camo : source_color, filter_linear_mipmap, repeat_enable;
void fragment() {
	vec3 c = COLOR.rgb;
	if (COLOR.a > 0.5) c *= texture(camo, UV).rgb * 1.2;
	ALBEDO = c;
	ROUGHNESS = 0.88;
	SPECULAR = 0.25;
}
"""
	var m := ShaderMaterial.new(); m.shader = sh
	m.set_shader_parameter("camo", Mats.tex("camo_" + faction))
	cache[key] = m
	return m

# Aggiunge una primitiva (capsula, sfera, scatola) trasformata; camo=true usa la mimetica.
static func _add(g, prim: PrimitiveMesh, xf: Transform3D, c: Color, camo: bool) -> void:
	var arr: Array = prim.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var vv := PackedVector3Array(); var nn := PackedVector3Array(); var uu := PackedVector2Array(); var cc := PackedColorArray()
	var nb := xf.basis.inverse().transposed()
	var col := Color(c.r, c.g, c.b, 1.0 if camo else 0.0)
	# Gli indici delle primitive sono già in senso orario per Godot.
	for i in idx:
		var p: Vector3 = xf * v[i]
		vv.append(p); nn.append((nb * n[i]).normalized())
		uu.append(Vector2(p.x * 1.7 + p.z * 1.1, -p.y * 1.7)); cc.append(col)
	g.add_arrays("s", vv, nn, uu, cc)

static func _cap(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new(); c.radius = r; c.height = maxf(h, r * 2.0); c.radial_segments = 10; c.rings = 3
	return c

static func _box(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new(); b.size = s; return b

static func _sph(r: float, h: float) -> SphereMesh:
	var s := SphereMesh.new(); s.radius = r; s.height = h; s.radial_segments = 12; s.rings = 7
	return s

static func _part(faction: String, part: String) -> ArrayMesh:
	var key := "part_%s_%s" % [faction, part]
	if cache.has(key): return cache[key]
	var nato := faction == "nato"
	var g = Geo.new()
	var U := Color(1, 1, 1) # mimetica
	var skin := Color(0.86, 0.66, 0.52)
	var gear := Color(0.33, 0.32, 0.30) if nato else Color(0.30, 0.34, 0.22)
	var dark := Color(0.12, 0.11, 0.10)
	var I := Basis()
	match part:
		"hips":
			_add(g, _cap(0.15, 0.34), Transform3D(Basis(Vector3.FORWARD, PI / 2).scaled(Vector3(1, 1, 0.85)), Vector3(0, -0.02, 0)), U, true)
			_add(g, _box(Vector3(0.34, 0.05, 0.22)), Transform3D(I, Vector3(0, 0.08, 0)), dark, false) # cinturone
		"spine":
			_add(g, _cap(0.17, 0.56), Transform3D(I.scaled(Vector3(1.12, 1, 0.72)), Vector3(0, 0.28, 0)), U, true)
			# Giubbotto con tasche e zaino.
			_add(g, _box(Vector3(0.36, 0.34, 0.27)), Transform3D(I, Vector3(0, 0.3, 0)), gear, false)
			for x in [-0.1, 0.0, 0.1]:
				_add(g, _box(Vector3(0.08, 0.11, 0.05)), Transform3D(I, Vector3(x, 0.2, -0.155)), gear.darkened(0.2), false)
			_add(g, _box(Vector3(0.25, 0.3, 0.1)), Transform3D(I, Vector3(0, 0.34, 0.175)), gear.darkened(0.12), false)
			_add(g, _cap(0.065, 0.12), Transform3D(I, Vector3(0, 0.55, 0)), skin, false) # collo
			if nato: _add(g, _box(Vector3(0.07, 0.05, 0.01)), Transform3D(I, Vector3(0.1, 0.4, -0.137)), Color(0.15, 0.25, 0.5), false)
			else: _add(g, _box(Vector3(0.07, 0.05, 0.01)), Transform3D(I, Vector3(0.1, 0.4, -0.137)), Color(0.55, 0.15, 0.12), false)
		"head":
			_add(g, _sph(0.1, 0.23), Transform3D(I, Vector3(0, 0.1, 0)), skin, false)
			_add(g, _sph(0.101, 0.225), Transform3D(I, Vector3(0, 0.112, 0.018)), Color(0.2, 0.15, 0.11), false) # capelli sulla nuca
			_add(g, _box(Vector3(0.03, 0.045, 0.04)), Transform3D(I, Vector3(0, 0.08, -0.1)), skin.darkened(0.08), false) # naso
			for x in [-0.038, 0.038]:
				_add(g, _box(Vector3(0.028, 0.014, 0.01)), Transform3D(I, Vector3(x, 0.115, -0.093)), dark, false) # occhi
			_add(g, _box(Vector3(0.1, 0.012, 0.01)), Transform3D(I, Vector3(0, 0.04, -0.092)), skin.darkened(0.3), false) # bocca
			# Elmetto: calotta con bordo e cinghietta.
			_add(g, _sph(0.135, 0.17), Transform3D(I.scaled(Vector3(1, 1, 1.08)), Vector3(0, 0.17, 0.005)), U, true)
			_add(g, _cap(0.012, 0.2), Transform3D(I, Vector3(0.1, 0.06, 0)), dark, false)
			_add(g, _cap(0.012, 0.2), Transform3D(I, Vector3(-0.1, 0.06, 0)), dark, false)
		"upper":
			_add(g, _cap(0.058, UPPER + 0.06), Transform3D(I, Vector3(0, -UPPER * 0.5, 0)), U, true)
			_add(g, _sph(0.075, 0.13), Transform3D(I, Vector3(0, -0.02, 0)), U, true) # spalla
		"fore":
			_add(g, _cap(0.05, FORE + 0.04), Transform3D(I, Vector3(0, -FORE * 0.5, 0)), U, true)
			_add(g, _box(Vector3(0.075, 0.1, 0.045)), Transform3D(I, Vector3(0, -FORE - 0.04, 0)), dark, false) # guanto
		"thigh":
			_add(g, _cap(0.082, THIGH + 0.08), Transform3D(I, Vector3(0, -THIGH * 0.5, 0)), U, true)
			_add(g, _box(Vector3(0.06, 0.14, 0.12)), Transform3D(I, Vector3(0.075, -THIGH * 0.45, 0)), U, true) # tascone
		"shin":
			_add(g, _cap(0.065, SHIN + 0.04), Transform3D(I, Vector3(0, -SHIN * 0.5, 0)), U, true)
			_add(g, _box(Vector3(0.12, 0.16, 0.14)), Transform3D(I, Vector3(0, -SHIN + 0.02, 0)), dark, false) # anfibio
		"foot":
			_add(g, _box(Vector3(0.11, 0.08, 0.28)), Transform3D(I, Vector3(0, -0.02, -0.06)), dark, false) # scarpa
	var m: ArrayMesh = g.build(func(_k): return _mat(faction))
	cache[key] = m
	return m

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

func _node(parent: Node3D, pos: Vector3, mesh_part: String, faction: String) -> Node3D:
	var n := Node3D.new(); n.position = pos; parent.add_child(n)
	if mesh_part != "":
		var mi := MeshInstance3D.new(); mi.mesh = _part(faction, mesh_part); n.add_child(mi)
	return n

func setup(faction: String) -> void:
	hips = _node(self, Vector3(0, HIP_Y, 0), "hips", faction)
	spine = _node(hips, Vector3(0, 0.08, 0), "spine", faction)
	head = _node(spine, Vector3(0, 0.6, 0), "head", faction)
	sh_l = _node(spine, Vector3(-0.2, 0.47, 0), "upper", faction); el_l = _node(sh_l, Vector3(0, -UPPER, 0), "fore", faction)
	sh_r = _node(spine, Vector3(0.2, 0.47, 0), "upper", faction); el_r = _node(sh_r, Vector3(0, -UPPER, 0), "fore", faction)
	hip_l = _node(hips, Vector3(-0.1, -0.06, 0), "thigh", faction); knee_l = _node(hip_l, Vector3(0, -THIGH, 0), "shin", faction)
	hip_r = _node(hips, Vector3(0.1, -0.06, 0), "thigh", faction); knee_r = _node(hip_r, Vector3(0, -THIGH, 0), "shin", faction)
	foot_l = _node(knee_l, Vector3(0, -SHIN, 0), "foot", faction); foot_r = _node(knee_r, Vector3(0, -SHIN, 0), "foot", faction)
	gun_pivot = Node3D.new(); gun_pivot.position = Vector3(0.11, 0.42, -0.06); spine.add_child(gun_pivot)
	gun = MeshInstance3D.new(); gun_pivot.add_child(gun)
	muzzle = Node3D.new(); gun.add_child(muzzle)
	knife_hand = Node3D.new(); knife_hand.position = Vector3(0, -FORE - 0.05, 0); el_r.add_child(knife_hand)
	set_gun("")

func set_gun(kind: String) -> void:
	if kind == gun_kind and (gun.mesh != null or kind == "" or kind == "fists"): return
	gun_kind = kind
	if kind == "" or kind == "fists":
		gun.visible = false; return
	gun.visible = true
	gun.mesh = gun_mesh(kind)
	if kind == "knife":
		# Il coltello sta nella mano destra, con la lama in avanti.
		if gun.get_parent() != knife_hand: gun.reparent(knife_hand, false)
		gun.transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2), Vector3.ZERO)
		muzzle.position = Vector3(0, 0, -0.24)
		return
	if gun.get_parent() != gun_pivot: gun.reparent(gun_pivot, false)
	var gp: Dictionary = GRIPS[kind]
	gun.transform = Transform3D(Basis(), Vector3(0, 0, -gp.stock + 0.03))
	muzzle.position = gp.muzzle

# Base con l'asse -Y lungo la direzione d (gli arti pendono verso -Y dal loro perno).
static func _point(d: Vector3) -> Basis:
	var y := -d.normalized()
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)

# Cinematica inversa: la mano raggiunge `target` (coordinate del busto), il gomito va verso `pole`.
func _arm(sh: Node3D, el: Node3D, target: Vector3, pole: Vector3) -> void:
	var s := sh.position
	var to := target - s
	var d := clampf(to.length(), 0.08, UPPER + FORE - 0.005)
	var dir := to.normalized()
	var ca := clampf((UPPER * UPPER + d * d - FORE * FORE) / (2.0 * UPPER * d), -1.0, 1.0)
	var axis := dir.cross(pole)
	if axis.length() < 0.001: axis = Vector3.RIGHT
	var up_dir := dir.rotated(axis.normalized(), acos(ca))
	var elbow := s + up_dir * UPPER
	var tip := s + dir * d
	var bs := _point(up_dir)
	sh.basis = bs
	el.basis = bs.inverse() * _point(tip - elbow)

func animate(dt: float, speed: float, stance: int, pitch := 0.0, airborne := false) -> void:
	t += dt
	var k: float = min(dt * 7.0, 1.0)
	crouch_amt = lerpf(crouch_amt, 1.0 if stance == 1 else 0.0, k)
	prone_amt = lerpf(prone_amt, 1.0 if stance == 2 else 0.0, k)
	air_amt = lerpf(air_amt, 1.0 if airborne else 0.0, min(dt * 12.0, 1.0))
	kick = max(kick - dt * 9.0, 0.0)
	stab = max(stab - dt * 4.5, 0.0)
	if dead_flag:
		dead_amt = minf(dead_amt + dt * 2.2, 1.0)
	var moving := speed > 0.2 and not dead_flag
	if moving: phase += dt * speed * (2.6 if stance == 0 else (3.6 if stance == 1 else 7.0))
	var stride := clampf(speed / 5.0, 0.0, 1.0)
	var sw := sin(phase) * (0.25 + 0.4 * stride) if moving else 0.0
	var sw2 := sin(phase + PI) * (0.25 + 0.4 * stride) if moving else 0.0
	var bob := absf(cos(phase)) * 0.04 * stride if moving else sin(t * 1.6) * 0.006
	# --- gambe ---
	var stand_l := Vector2(sw, -maxf(0.0, sin(phase + 1.3)) * 0.9 * stride - 0.05)
	var stand_r := Vector2(sw2, -maxf(0.0, sin(phase + PI + 1.3)) * 0.9 * stride - 0.05)
	# In ginocchio: gamba sinistra avanti col piede a terra, destra col ginocchio a terra.
	var kneel_l := Vector2(1.35 + sw * 0.3, -1.45 - maxf(0.0, sw) * 0.3)
	var kneel_r := Vector2(0.12 + sw2 * 0.3, -1.6)
	var prone_l := Vector2(0.05 + sw * 0.25, -0.15 - maxf(0.0, sw) * 0.7)
	var prone_r := Vector2(0.05 + sw2 * 0.25, -0.15 - maxf(0.0, sw2) * 0.7)
	var ll: Vector2 = stand_l.lerp(kneel_l, crouch_amt).lerp(prone_l, prone_amt)
	var lr: Vector2 = stand_r.lerp(kneel_r, crouch_amt).lerp(prone_r, prone_amt)
	if air_amt > 0.01:
		ll = ll.lerp(Vector2(0.9, -1.3), air_amt * 0.7); lr = lr.lerp(Vector2(0.4, -1.0), air_amt * 0.7)
	hip_l.rotation = Vector3(ll.x, 0, -0.05); knee_l.rotation = Vector3(ll.y, 0, 0)
	hip_r.rotation = Vector3(lr.x, 0, 0.05); knee_r.rotation = Vector3(lr.y, 0, 0)
	# Caviglie: da sdraiato le punte vanno indietro, in ginocchio il piede dietro poggia sulla punta.
	foot_l.rotation.x = -1.2 * prone_amt - (ll.x + ll.y) * crouch_amt * 0.9
	foot_r.rotation.x = -1.2 * prone_amt - (lr.x + lr.y) * crouch_amt * 0.5
	# --- bacino e busto ---
	var hy: float = lerpf(HIP_Y - bob - 0.02 * stride, 0.52, crouch_amt)
	hy = lerpf(hy, 0.17, prone_amt)
	var hz: float = lerpf(0.0, 0.12, prone_amt)
	hips.position = Vector3(0, hy, hz)
	hips.rotation = Vector3(-PI * 0.5 * prone_amt, 0, 0)
	var aim_pitch := pitch * (1.0 - prone_amt * 0.5)
	var lean := 0.08 * stride * (1.0 - prone_amt) + 0.06 * crouch_amt
	var twist := 0.0
	if gun_kind in ["sudden_death", "terminator", "wasp"]: twist = -0.28 * (1.0 - prone_amt)
	spine.rotation = Vector3(aim_pitch * 0.5 - lean + prone_amt * 0.25, twist, 0)
	head.rotation = Vector3(aim_pitch * 0.35 + prone_amt * 1.1, -twist * 0.8, 0)
	gun_pivot.rotation = Vector3(aim_pitch * 0.5 + kick * 0.05 + prone_amt * 1.3, -twist, 0)
	gun_pivot.position = Vector3(0.11, 0.42, -0.06 + kick * 0.04)
	# --- braccia ---
	var pole_r := Vector3(0.7, -1.0, 0.4); var pole_l := Vector3(-0.9, -1.0, 0.2)
	var tl: Vector3; var tr: Vector3
	match gun_kind:
		"sudden_death", "terminator", "wasp":
			var gp: Dictionary = GRIPS[gun_kind]
			var gx: Transform3D = gun_pivot.transform * gun.transform
			tr = gx * gp.grip; tl = gx * gp.fore
		"desert_eagle":
			gun_pivot.position = Vector3(0.0, 0.42, -0.42)
			var gx2: Transform3D = gun_pivot.transform * gun.transform
			tr = gx2 * (GRIPS.desert_eagle.grip + Vector3(0.02, 0, 0.03)); tl = gx2 * (GRIPS.desert_eagle.grip + Vector3(-0.03, -0.01, 0.04))
			pole_l = Vector3(-1.0, -0.8, 0.3)
		"knife":
			tr = Vector3(0.16, 0.24 + stab * 0.1, -0.28 - stab * 0.32); tl = Vector3(-0.12, 0.32, -0.22)
		_:
			# Pugni in guardia; il destro parte in avanti nel colpo.
			tr = Vector3(0.09, 0.44, -0.26 - stab * 0.32); tl = Vector3(-0.09, 0.45, -0.24)
			pole_l = Vector3(-1.0, -1.0, 0.0); pole_r = Vector3(1.0, -1.0, 0.0)
	if dead_flag:
		tl = Vector3(-0.32, 0.15, -0.05); tr = Vector3(0.32, 0.15, -0.05)
	_arm(sh_l, el_l, tl, pole_l)
	_arm(sh_r, el_r, tr, pole_r)
	if dead_amt > 0.0:
		# Caduta all'indietro, a terra supino (o resta prono se era sdraiato).
		var e := dead_amt * dead_amt * (3.0 - 2.0 * dead_amt)
		if prone_amt < 0.5:
			hips.rotation.x = lerpf(hips.rotation.x, PI * 0.5, e)
			hips.position = hips.position.lerp(Vector3(0, 0.15, 0.35), e)
			hip_l.rotation.x = lerpf(hip_l.rotation.x, 0.25, e); knee_l.rotation.x = lerpf(knee_l.rotation.x, -0.4, e)
			hip_r.rotation.x = lerpf(hip_r.rotation.x, -0.1, e); knee_r.rotation.x = lerpf(knee_r.rotation.x, -0.1, e)
		gun_pivot.visible = false; gun.visible = false

func recoil() -> void:
	kick = 1.0

func melee() -> void:
	stab = 1.0

func die() -> void:
	if dead_flag: return
	dead_flag = true
