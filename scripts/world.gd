extends Node3D
# Villaggio di casette circondato da un bosco, con canali, ponti e rocce.
# Tutto è generato con un seme fisso: i due telefoni costruiscono la stessa identica mappa.
const Geo := preload("res://scripts/geo.gd")
const Mats := preload("res://scripts/mats.gd")
const Door := preload("res://scripts/door.gd")
const HALF := 150.0
const EDGE := 144.0 # oltre questo limite non si va
const WATER_Y := -0.72
const STEP := 1.625
const FH := 3.2 # altezza di un piano
const T := 0.24 # spessore dei muri
const CANALS := [
	[Vector2(88, -165), Vector2(80, -100), Vector2(74, -40), Vector2(80, 15), Vector2(77, 75), Vector2(92, 165)],
	[Vector2(-165, 98), Vector2(-100, 90), Vector2(-30, 100), Vector2(30, 94), Vector2(77, 75)],
]
const ROADS := [
	[Vector2(-165, -9), Vector2(-90, -6), Vector2(0, 0), Vector2(80, 3), Vector2(165, 8)],
	[Vector2(-10, -165), Vector2(-7, -75), Vector2(0, 0), Vector2(-5, 75), Vector2(-3, 165)],
]
# x, z, rotazione (il fronte guarda la strada), larghezza, profondità, piani
const HOUSES := [
	[-67.6, -19.5, 0.0, 12.6, 10.8, 1], [-46.8, -20.8, 0.0, 11.2, 9.5, 2], [-26.0, -19.5, 0.0, 9.8, 9.5, 1], [23.4, -18.2, 0.0, 12.6, 10.8, 2], [46.8, -19.5, 0.0, 11.2, 9.5, 1],
	[-62.4, 18.2, PI, 11.2, 10.8, 2], [-39.0, 18.2, PI, 12.6, 9.5, 1], [26.0, 19.5, PI, 11.2, 10.8, 1], [52.0, 19.5, PI, 14.0, 10.8, 2],
	[-20.8, -49.4, PI / 2, 11.2, 9.5, 1], [15.6, -49.4, -PI / 2, 11.2, 10.8, 2], [-22.1, 46.8, PI / 2, 12.6, 10.8, 2], [15.6, 49.4, -PI / 2, 11.2, 9.5, 1],
	[-40.3, -53.3, 0.0, 14.0, 12.2, 2], [44.2, -49.4, 0.0, 12.6, 10.8, 1], [44.2, 49.4, PI, 12.6, 10.8, 1], [-67.6, 46.8, PI / 2, 11.2, 9.5, 1],
]
const TINTS := [Color(0.96, 0.93, 0.86), Color(0.93, 0.84, 0.64), Color(0.97, 0.90, 0.72), Color(0.92, 0.80, 0.76), Color(0.82, 0.86, 0.88), Color(0.95, 0.95, 0.92), Color(0.86, 0.80, 0.70)]

var geo = Geo.new()
var body: StaticBody3D
var noise := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()
var nav_faces := PackedVector3Array()
var heights := PackedFloat32Array(); var grid_n := 0
var doors := []
var houses := [] # {"c": Vector2, "poly": PackedVector2Array, "floors": int, "in": punti interni da esplorare}
var loot_spots := [] # Vector3
var spawn_players := []
var spawn_bots := []
var patrol_points := []
var bridges := [] # {"p": Vector2, "dir": Vector2}
var avoid := [] # [Vector2 centro, raggio] dove non mettere alberi e rocce
var trunks := [] # [Vector2, raggio] per la copertura del bosco
var nav_region: NavigationRegion3D
var nav_ready := false
var _bake_thread: Thread

func build() -> void:
	rng.seed = 7311
	noise.seed = 1946; noise.frequency = 0.011; noise.fractal_octaves = 3
	body = StaticBody3D.new(); body.collision_layer = 1; body.collision_mask = 0; add_child(body)
	_terrain()
	_water()
	_bounds()
	_find_bridges()
	for b in bridges: _bridge(b)
	for i in HOUSES.size(): _house(i, HOUSES[i])
	_village_props()
	_rocks()
	_forest()
	_grass()
	var mi := MeshInstance3D.new(); mi.mesh = geo.build(Mats.get_mat); add_child(mi)
	geo = null
	_spawns()

# ---------------- altezze e distanze ----------------
static func _dseg(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)

static func dist_lines(p: Vector2, lines: Array) -> float:
	var best := 1e9
	for l in lines:
		for i in l.size() - 1:
			best = minf(best, _dseg(p, l[i], l[i + 1]))
	return best

func canal_dist(p: Vector2) -> float: return dist_lines(p, CANALS)

# Posizione della strada principale est-ovest a una certa x, e di quella nord-sud a una certa z.
static func _road_z(x: float) -> float:
	var r: Array = ROADS[0]
	for i in r.size() - 1:
		if x >= r[i].x and x <= r[i + 1].x: return lerpf(r[i].y, r[i + 1].y, (x - r[i].x) / (r[i + 1].x - r[i].x))
	return 0.0

static func _road_x(z: float) -> float:
	var r: Array = ROADS[1]
	for i in r.size() - 1:
		if z >= r[i].y and z <= r[i + 1].y: return lerpf(r[i].x, r[i + 1].x, (z - r[i].y) / (r[i + 1].y - r[i].y))
	return 0.0
func road_dist(p: Vector2) -> float: return dist_lines(p, ROADS)

func base_h(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var h := 1.1 + noise.get_noise_2d(x, z) * 2.0
	h = maxf(h, 0.12)
	h = lerpf(0.3, h, smoothstep(66.0, 94.0, p.length()))
	var edge := maxf(absf(x), absf(z))
	h += smoothstep(132.0, 152.0, edge) * 4.0
	var cd := canal_dist(p)
	h = lerpf(0.25, h, smoothstep(6.0, 18.0, cd))
	if cd < 5.6:
		var t := clampf((cd - 1.5) / 4.1, 0.0, 1.0)
		h = lerpf(-1.55, h, t * t * (3.0 - 2.0 * t))
	return h

# Altezza del terreno interpolata sulla griglia (uguale a ciò che si vede e si calpesta).
func ground_y(x: float, z: float) -> float:
	var fx := clampf((x + HALF) / STEP, 0.0, grid_n - 1.001); var fz := clampf((z + HALF) / STEP, 0.0, grid_n - 1.001)
	var ix := int(fx); var iz := int(fz); var tx := fx - ix; var tz := fz - iz
	var h00 := heights[iz * grid_n + ix]; var h10 := heights[iz * grid_n + ix + 1]
	var h01 := heights[(iz + 1) * grid_n + ix]; var h11 := heights[(iz + 1) * grid_n + ix + 1]
	# Stessa diagonale dei triangoli della mesh.
	if tx + tz <= 1.0: return h00 + (h10 - h00) * tx + (h01 - h00) * tz
	return h11 + (h01 - h11) * (1.0 - tx) + (h10 - h11) * (1.0 - tz)

func in_water(p: Vector3) -> bool:
	return p.y < WATER_Y - 0.15 and canal_dist(Vector2(p.x, p.z)) < 5.6

# ---------------- terreno ----------------
func _terrain() -> void:
	grid_n = int(HALF * 2.0 / STEP) + 1
	heights.resize(grid_n * grid_n)
	var verts := PackedVector3Array(); verts.resize(grid_n * grid_n)
	var cols := PackedColorArray(); cols.resize(grid_n * grid_n)
	for iz in grid_n:
		for ix in grid_n:
			var x := -HALF + ix * STEP; var z := -HALF + iz * STEP
			var h := base_h(x, z)
			heights[iz * grid_n + ix] = h
			verts[iz * grid_n + ix] = Vector3(x, h, z)
			var p := Vector2(x, z)
			var road := 1.0 - smoothstep(1.9, 3.4, road_dist(p))
			road = maxf(road, 1.0 - smoothstep(8.0, 11.0, p.length()))
			var mud := 1.0 - smoothstep(4.6, 7.4, canal_dist(p))
			cols[iz * grid_n + ix] = Color(road, mud, 0)
	# Le case hanno un'aia di terra battuta davanti alla porta.
	for hd in HOUSES:
		var c := Vector2(hd[0], hd[1]); var fwd := Vector2(sin(hd[2]), cos(hd[2]))
		var yard: Vector2 = c + fwd * (hd[4] * 0.5 + 2.2)
		for iz in range(int((yard.y - 6 + HALF) / STEP), int((yard.y + 6 + HALF) / STEP) + 1):
			for ix in range(int((yard.x - 6 + HALF) / STEP), int((yard.x + 6 + HALF) / STEP) + 1):
				if ix < 0 or iz < 0 or ix >= grid_n or iz >= grid_n: continue
				var q := Vector2(-HALF + ix * STEP, -HALF + iz * STEP)
				var k := 0.75 * (1.0 - smoothstep(2.5, 5.5, q.distance_to(yard)))
				var cc := cols[iz * grid_n + ix]; cc.r = maxf(cc.r, k); cols[iz * grid_n + ix] = cc
	var norms := PackedVector3Array(); norms.resize(verts.size())
	for iz in grid_n:
		for ix in grid_n:
			var hl := heights[iz * grid_n + maxi(ix - 1, 0)]; var hr := heights[iz * grid_n + mini(ix + 1, grid_n - 1)]
			var hd := heights[maxi(iz - 1, 0) * grid_n + ix]; var hu := heights[mini(iz + 1, grid_n - 1) * grid_n + ix]
			norms[iz * grid_n + ix] = Vector3(hl - hr, 2.0 * STEP, hd - hu).normalized()
	var idx := PackedInt32Array()
	var faces := PackedVector3Array()
	for iz in grid_n - 1:
		for ix in grid_n - 1:
			var a := iz * grid_n + ix; var b := a + 1; var c := a + grid_n; var d := c + 1
			# Triangoli in senso orario visti dall'alto (fronte per Godot).
			idx.append_array([a, b, c, b, d, c])
			faces.append_array([verts[a], verts[b], verts[c], verts[b], verts[d], verts[c]])
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts; arr[Mesh.ARRAY_NORMAL] = norms; arr[Mesh.ARRAY_COLOR] = cols; arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, Mats.get_mat("terrain"))
	var mi := MeshInstance3D.new(); mi.mesh = m; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi)
	var cs := CollisionShape3D.new(); var sh := ConcavePolygonShape3D.new(); sh.set_faces(faces); sh.backface_collision = true; cs.shape = sh; body.add_child(cs)
	nav_faces.append_array(faces)

func _water() -> void:
	var pm := PlaneMesh.new(); pm.size = Vector2(HALF * 2, HALF * 2); pm.subdivide_depth = 0
	var mi := MeshInstance3D.new(); mi.mesh = pm; mi.position = Vector3(0, WATER_Y, 0)
	mi.material_override = Mats.get_mat("water"); mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

func _bounds() -> void:
	for s in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var cs := CollisionShape3D.new(); var b := BoxShape3D.new()
		b.size = Vector3(2, 40, EDGE * 2 + 4) if s.x != 0 else Vector3(EDGE * 2 + 4, 40, 2)
		cs.shape = b; cs.position = s * (EDGE + 1) + Vector3(0, 15, 0); body.add_child(cs)

# ---------------- elementi solidi ----------------
func solid(k: String, xf: Transform3D, size: Vector3, col := Color.WHITE, frame := Transform3D.IDENTITY, visible_mesh := true) -> void:
	var cs := CollisionShape3D.new(); var b := BoxShape3D.new(); b.size = size; cs.shape = b
	cs.transform = Transform3D(xf.basis.orthonormalized(), xf.origin); body.add_child(cs)
	if visible_mesh: geo.box(k, xf, size, col, frame)
	# La navigazione dei nemici usa solo ciò che ha una collisione, non i dettagli grafici.
	_nav_box(xf, size)

func _nav_box(xf: Transform3D, size: Vector3) -> void:
	var tmp = Geo.new(); tmp.box("x", xf, size); nav_faces.append_array(tmp.all_faces())

func deco(k: String, xf: Transform3D, size: Vector3, col := Color.WHITE, frame := Transform3D.IDENTITY) -> void:
	# Solo grafica, nessuna collisione (cornici, ringhiere sottili, dettagli).
	var g = Geo.new(); g.box(k, xf, size, col, frame)
	geo.add_arrays(k, g.surf[k].v, g.surf[k].n, g.surf[k].u, g.surf[k].c)

# ---------------- ponti ----------------
static func _seg_x(a: Vector2, b: Vector2, c: Vector2, d: Vector2):
	var r := b - a; var s := d - c; var den := r.cross(s)
	if absf(den) < 1e-6: return null
	var t := (c - a).cross(s) / den; var u := (c - a).cross(r) / den
	if t >= 0 and t <= 1 and u >= 0 and u <= 1: return a + r * t
	return null

func _find_bridges() -> void:
	for road in ROADS:
		for i in road.size() - 1:
			for cn in CANALS:
				for j in cn.size() - 1:
					var p = _seg_x(road[i], road[i + 1], cn[j], cn[j + 1])
					if p != null: bridges.append({"p": p, "dir": (road[i + 1] - road[i]).normalized()})

func _bridge(b: Dictionary) -> void:
	var p: Vector2 = b.p; var dir: Vector2 = b.dir
	var rot := atan2(dir.x, dir.y) # +Z locale lungo la strada
	var bs := Basis(Vector3.UP, rot)
	var o := Vector3(p.x, 0, p.y)
	var L := 15.0; var W := 4.4; var top := 0.42
	var xf := Transform3D(bs, o)
	solid("wood", xf * Transform3D(Basis(), Vector3(0, top - 0.15, 0)), Vector3(W, 0.3, L), Color(0.92, 0.88, 0.82), xf)
	# Rampe alle due estremità.
	for s in [-1.0, 1.0]:
		var gy := ground_y(o.x + dir.x * s * (L * 0.5 + 1.6), o.z + dir.y * s * (L * 0.5 + 1.6))
		var dh := top - gy; var run := 2.2
		var ang := atan2(dh, run)
		var rx := Transform3D(Basis(Vector3.RIGHT, ang * s), Vector3(0, gy + dh * 0.5 - 0.14, s * (L * 0.5 + run * 0.5 - 0.05)))
		solid("wood", xf * rx, Vector3(W, 0.28, sqrt(run * run + dh * dh) + 0.1), Color(0.85, 0.8, 0.74), xf)
	for sx in [-1.0, 1.0]:
		for i in 5:
			var z := -L * 0.5 + 0.4 + i * (L - 0.8) / 4.0
			deco("wood", xf * Transform3D(Basis(), Vector3(sx * (W * 0.5 - 0.08), top + 0.5, z)), Vector3(0.14, 1.0, 0.14), Color(0.7, 0.62, 0.55), xf)
			deco("wood", xf * Transform3D(Basis(), Vector3(sx * (W * 0.5 - 0.6), -0.7, z)), Vector3(0.3, 2.4, 0.3), Color(0.55, 0.5, 0.45), xf)
		solid("wood", xf * Transform3D(Basis(), Vector3(sx * (W * 0.5 - 0.08), top + 0.95, 0)), Vector3(0.12, 0.12, L - 0.4), Color(0.8, 0.72, 0.62), xf)
		deco("wood", xf * Transform3D(Basis(), Vector3(sx * (W * 0.5 - 0.08), top + 0.5, 0)), Vector3(0.08, 0.1, L - 0.4), Color(0.8, 0.72, 0.62), xf)
		# Ringhiera solida per i bot: sotto al corrimano c'è una barriera invisibile.
		solid("wood", xf * Transform3D(Basis(), Vector3(sx * (W * 0.5 - 0.08), top + 0.45, 0)), Vector3(0.06, 0.9, L - 0.4), Color.WHITE, xf, false)
	avoid.append([p, 9.0])
	patrol_points.append(Vector3(p.x, top, p.y))
	loot_spots.append(o + bs * Vector3(1.2, top + 0.05, -L * 0.5 - 4.0) + Vector3(0, ground_y(o.x, o.z) * 0, 0))

# ---------------- case ----------------
func _house(hi: int, hd: Array) -> void:
	var c := Vector2(hd[0], hd[1]); var rot: float = hd[2]; var w: float = hd[3]; var d: float = hd[4]; var floors: int = hd[5]
	var tint: Color = TINTS[hi % TINTS.size()]
	var bs := Basis(Vector3.UP, rot)
	# Il pavimento sta appena sopra il punto più alto del terreno sotto la casa.
	var gmax := -99.0; var gmin := 99.0
	for sx in [-0.5, 0.0, 0.5]:
		for sz in [-0.5, 0.0, 0.5]:
			var q := Vector3(c.x, 0, c.y) + bs * Vector3(w * sx, 0, d * sz)
			var g := ground_y(q.x, q.z); gmax = maxf(gmax, g); gmin = minf(gmin, g)
	var fy := gmax + 0.06
	var H := Transform3D(bs, Vector3(c.x, fy, c.y)) # riferimento della casa: pavimento a y=0, fronte verso +Z
	var hw := w * 0.5; var hdp := d * 0.5
	# Basamento in pietra: fa anche da pavimento del piano terra.
	var base_h := 0.9 + (gmax - gmin)
	solid("stone", H * Transform3D(Basis(), Vector3(0, -base_h * 0.5, 0)), Vector3(w + 0.12, base_h, d + 0.12), Color(0.8, 0.78, 0.74), H)
	deco("floor", H * Transform3D(Basis(), Vector3(0, 0.012, 0)), Vector3(w - 2 * T, 0.02, d - 2 * T), Color(0.95, 0.92, 0.88), H)
	var door_x := -hw + 2.6
	var back_x := hw - 2.0
	var stairs := floors > 1
	var st_x0 := -hw + T; var st_w := 1.65
	var st_z0 := -hdp + T + 1.4; var st_run := 4.7
	var st_z1 := st_z0 + st_run
	for f in floors:
		var y0 := f * FH
		var y1 := y0 + FH
		var front := []; var back := []; var left := []; var right := []
		var win := func(cx: float) -> Dictionary: return {"c": cx, "w": 1.25, "b": 0.95, "t": 2.3, "win": true}
		if f == 0:
			front.append({"c": door_x, "w": 1.3, "b": 0.0, "t": 2.25, "door": 1})
			front.append(win.call(hw - 2.0))
			if w >= 9: front.append(win.call(0.9))
			back.append({"c": back_x, "w": 1.3, "b": 0.0, "t": 2.25, "door": -1})
			back.append(win.call(-hw + 2.4))
			if not stairs: left.append(win.call(0.0))
			else: left.append(win.call(hdp - 1.0))
			right.append(win.call(-0.4))
		else:
			front.append(win.call(-hw + 2.0)); front.append(win.call(hw - 2.0))
			back.append(win.call(-hw + 2.4)); back.append(win.call(hw - 2.0))
			left.append(win.call(0.6)); right.append(win.call(0.0))
		_wall(H, tint, "x", hdp - T * 0.5, -hw, hw, y0, FH, front, Vector3(0, 0, 1))
		_wall(H, tint, "x", -hdp + T * 0.5, -hw, hw, y0, FH, back, Vector3(0, 0, -1))
		_wall(H, tint, "z", -hw + T * 0.5, -hdp + T, hdp - T, y0, FH, left, Vector3(-1, 0, 0))
		_wall(H, tint, "z", hw - T * 0.5, -hdp + T, hdp - T, y0, FH, right, Vector3(1, 0, 0))
		# Solaio superiore (soffitto di questo piano / pavimento del successivo).
		var sy := y1 - 0.1
		if f < floors - 1:
			# Buco per la scala lungo il muro sinistro.
			var hx1 := st_x0 + st_w + 0.05
			solid("plaster", H * Transform3D(Basis(), Vector3((hx1 + hw - T) * 0.5, sy, 0)), Vector3(hw - T - hx1, 0.2, d - 2 * T), Color(0.9, 0.9, 0.88), H)
			solid("plaster", H * Transform3D(Basis(), Vector3((st_x0 + hx1) * 0.5, sy, (st_z1 + hdp - T) * 0.5)), Vector3(hx1 - st_x0, 0.2, hdp - T - st_z1), Color(0.9, 0.9, 0.88), H)
			deco("floor", H * Transform3D(Basis(), Vector3((hx1 + hw - T) * 0.5, y1 + 0.011, 0)), Vector3(hw - T - hx1, 0.02, d - 2 * T), Color(0.9, 0.86, 0.8), H)
			# Ringhiera lungo il bordo del vano scala.
			solid("wood", H * Transform3D(Basis(), Vector3(hx1 + 0.03, y1 + 0.5, (st_z0 + st_z1) * 0.5 - 0.3)), Vector3(0.06, 1.0, st_run - 0.6), Color(0.7, 0.6, 0.5), H)
		else:
			solid("plaster", H * Transform3D(Basis(), Vector3(0, sy, 0)), Vector3(w, 0.2, d), Color(0.9, 0.9, 0.88), H)
	if stairs:
		_stairs(H, st_x0, st_w, st_z0, st_run)
		# Parete sotto la scala sul lato aperto: si sale solo dal fondo, come in una casa vera.
		var px := st_x0 + st_w + 0.07
		var z_a := st_z0 + 0.35
		solid("plaster", H * Transform3D(Basis(), Vector3(px, (FH - 0.2) * 0.5, (z_a + st_z1) * 0.5)), Vector3(0.12, FH - 0.2, st_z1 - z_a), tint, H)
	_furniture(H, w, d, floors, stairs, st_x0 + st_w)
	_roof(H, w, d, floors * FH, tint)
	# Rampette davanti alle porte se il terreno è più basso del pavimento.
	for dz in [hdp + 0.75, -hdp - 0.75]:
		var px := door_x if dz > 0 else back_x
		var q := H * Vector3(px, 0, dz)
		var dh := fy - ground_y(q.x, q.z)
		if dh > 0.04:
			var s := signf(dz)
			solid("stone", H * Transform3D(Basis(Vector3.RIGHT, atan2(dh, 1.3) * s), Vector3(px, -dh * 0.5 - 0.035, s * (hdp + 0.5))), Vector3(2.4, 0.12, sqrt(1.69 + dh * dh) + 0.35), Color(0.78, 0.76, 0.72), H)
	# Dati per minimappa, bot e oggetti.
	var poly := PackedVector2Array()
	for k in [Vector3(-hw, 0, -hdp), Vector3(hw, 0, -hdp), Vector3(hw, 0, hdp), Vector3(-hw, 0, hdp)]:
		var q: Vector3 = H * k; poly.append(Vector2(q.x, q.z))
	var inside := [H * Vector3(-hw * 0.15, 0.1, hdp * 0.15)]
	if floors > 1: inside.append(H * Vector3(hw * 0.1, FH + 0.1, hdp * 0.3))
	houses.append({"c": c, "poly": poly, "floors": floors, "h": fy, "in": inside})
	avoid.append([c, Vector2(w, d).length() * 0.5 + 2.5])
	# Oggetti in punti liberi dall'arredo, raggiungibili anche dai nemici.
	loot_spots.append(H * Vector3(-hw * 0.25, 0.05, hdp * 0.4))
	loot_spots.append(H * Vector3(hw * 0.55, 0.05, -hdp * 0.15))
	if floors > 1:
		loot_spots.append(H * Vector3(0.0, FH + 0.05, hdp * 0.35))
		loot_spots.append(H * Vector3(hw * 0.3, FH + 0.05, -hdp * 0.1))
	patrol_points.append(H * Vector3(door_x, 0.0, hdp + 2.5))
	patrol_points.append(H * Vector3(0.6, 0.05, 0.2))

# Muro con aperture. axis "x": muro parallelo all'asse X locale (fronte/retro) a z = fixed.
func _wall(H: Transform3D, tint: Color, axis: String, fixed: float, from: float, to: float, y0: float, h: float, ops: Array, outn: Vector3) -> void:
	ops.sort_custom(func(a, b): return a.c < b.c)
	var cur := from
	var piece := func(a: float, b: float, ya: float, yb: float) -> void:
		if b - a < 0.02 or yb - ya < 0.02: return
		var mid := (a + b) * 0.5; var ym := y0 + (ya + yb) * 0.5
		var pos := Vector3(mid, ym, fixed) if axis == "x" else Vector3(fixed, ym, mid)
		var size := Vector3(b - a, yb - ya, T) if axis == "x" else Vector3(T, yb - ya, b - a)
		solid("plaster", H * Transform3D(Basis(), pos), size, tint, H)
	for op in ops:
		var l: float = op.c - op.w * 0.5; var r: float = op.c + op.w * 0.5
		piece.call(cur, l, 0.0, h)
		piece.call(l, r, 0.0, op.b)
		piece.call(l, r, op.t, h)
		cur = r
		_frame(H, axis, fixed, op, y0, outn)
		if op.has("door"): _door(H, axis, fixed, op, y0, outn)
	piece.call(cur, to, 0.0, h)
	# Zoccolo e cornice sotto il tetto, per dare spessore.
	if y0 == 0.0:
		var pieces := []
		var cur2 := from
		for op in ops:
			if op.b < 0.5:
				pieces.append([cur2, op.c - op.w * 0.5]); cur2 = op.c + op.w * 0.5
		pieces.append([cur2, to])
		for pc in pieces:
			var m: float = (pc[0] + pc[1]) * 0.5; var ln: float = pc[1] - pc[0]
			if ln < 0.05: continue
			var pp := (Vector3(m, 0.25, fixed) if axis == "x" else Vector3(fixed, 0.25, m)) + outn * (T * 0.5 + 0.02)
			var ss := Vector3(ln, 0.5, 0.04) if axis == "x" else Vector3(0.04, 0.5, ln)
			deco("stone", H * Transform3D(Basis(), pp), ss, Color(0.62, 0.6, 0.57), H)

func _frame(H: Transform3D, axis: String, fixed: float, op: Dictionary, y0: float, outn: Vector3) -> void:
	var fw := 0.08; var depth := T + 0.06
	var l: float = op.c - op.w * 0.5; var r: float = op.c + op.w * 0.5
	var col := Color(0.55, 0.42, 0.32) if op.has("door") else Color(0.92, 0.92, 0.9)
	var parts := [
		[Vector3(l + fw * 0.5, (op.b + op.t) * 0.5, 0), Vector3(fw, op.t - op.b, depth)],
		[Vector3(r - fw * 0.5, (op.b + op.t) * 0.5, 0), Vector3(fw, op.t - op.b, depth)],
		[Vector3(op.c, op.t - fw * 0.5, 0), Vector3(op.w, fw, depth)],
	]
	if op.b > 0.0: parts.append([Vector3(op.c, op.b + 0.03, 0), Vector3(op.w + 0.2, 0.06, depth + 0.1)])
	for pr in parts:
		var p: Vector3 = pr[0]; var s: Vector3 = pr[1]
		var pos := Vector3(p.x, y0 + p.y, fixed) if axis == "x" else Vector3(fixed, y0 + p.y, p.x)
		var size := s if axis == "x" else Vector3(s.z, s.y, s.x)
		deco("plain", H * Transform3D(Basis(), pos), size, col, H)
	# Persiane aperte ai lati delle finestre (solo esterno).
	if op.has("win") and int(op.c * 7.0 + fixed * 3.0) % 3 != 0:
		var sc := Color(0.30, 0.40, 0.30) if int(fixed * 10) % 2 == 0 else Color(0.45, 0.30, 0.22)
		for sx in [-1.0, 1.0]:
			var px: float = op.c + sx * (op.w * 0.5 + 0.3)
			var pos := Vector3(px, y0 + (op.b + op.t) * 0.5, fixed) + outn * (T * 0.5 + 0.05)
			var size := Vector3(0.55, op.t - op.b, 0.04) if axis == "x" else Vector3(0.04, op.t - op.b, 0.55)
			deco("wood", H * Transform3D(Basis(), pos), size, sc, H)

func _door(H: Transform3D, axis: String, fixed: float, op: Dictionary, y0: float, outn: Vector3) -> void:
	var w: float = op.w - 0.06; var h: float = op.t - 0.04
	var g = Geo.new()
	var dcol := Color(0.62, 0.46, 0.34) if doors.size() % 2 == 0 else Color(0.42, 0.48, 0.40)
	g.box("wood", Transform3D(Basis(), Vector3(w * 0.5, h * 0.5, 0)), Vector3(w - 0.04, h, 0.06), dcol)
	for yy in [0.45, 1.25]:
		g.box("wood", Transform3D(Basis(), Vector3(w * 0.5, yy + 0.25, 0)), Vector3(w - 0.3, 0.5, 0.08), dcol.darkened(0.12))
	g.box("wood", Transform3D(Basis(), Vector3(w - 0.12, 1.0, 0)), Vector3(0.05, 0.05, 0.16), Color(1.6, 1.4, 0.7))
	var m: ArrayMesh = g.build(Mats.get_mat)
	var dn := Door.new()
	# Cardine sul lato sinistro del vano; l'anta si apre verso l'interno.
	var l: float = op.c - op.w * 0.5 + 0.03
	var hinge := Vector3(l, y0, fixed) if axis == "x" else Vector3(fixed, y0, l)
	var local_rot := 0.0 if axis == "x" else -PI / 2
	var xf := H * Transform3D(Basis(Vector3.UP, local_rot), hinge)
	add_child(dn)
	dn.global_transform = xf
	dn.setup(doors.size(), w, h, m)
	# Verso di apertura: l'anta deve ruotare dentro la casa (opposto alla normale esterna).
	var inward: Vector3 = H.basis * (-outn)
	var test := Basis(Vector3.UP, dn.base_rot + 1.0) * Vector3(w * 0.5, 0, 0)
	dn.swing = 1.0 if test.dot(inward) > 0.0 else -1.0
	dn.doorway = H * (Vector3(op.c, y0 + 1.0, fixed) if axis == "x" else Vector3(fixed, y0 + 1.0, op.c))
	doors.append(dn)

func _stairs(H: Transform3D, x0: float, sw: float, z0: float, run: float) -> void:
	var n := 17
	var rise := FH / n; var tread := run / n
	for i in n:
		var zc := z0 + tread * (i + 0.5)
		var top := rise * (i + 1)
		deco("wood", H * Transform3D(Basis(), Vector3(x0 + sw * 0.5, top - 0.04, zc)), Vector3(sw, 0.08, tread + 0.02), Color(0.8, 0.66, 0.52), H)
		deco("plain", H * Transform3D(Basis(), Vector3(x0 + sw * 0.5, top * 0.5, zc)), Vector3(sw - 0.02, top - 0.06, tread), Color(0.78, 0.74, 0.7), H)
	# Collisione: una rampa liscia sotto i gradini.
	var ang := atan2(FH, run)
	var len := sqrt(FH * FH + run * run)
	solid("wood", H * Transform3D(Basis(Vector3.RIGHT, -ang), Vector3(x0 + sw * 0.5, FH * 0.5 - 0.1, z0 + run * 0.5)), Vector3(sw, 0.12, len), Color.WHITE, H, false)

func _furniture(H: Transform3D, w: float, d: float, floors: int, stairs: bool, sx1: float) -> void:
	var hw := w * 0.5; var hdp := d * 0.5
	var wc := Color(0.78, 0.66, 0.54)
	# Tavolo con piano e gambe (collisione solo sul piano, così si spara sotto).
	var tp := Vector3(hw * 0.2 + 0.4, 0, 0.3)
	solid("wood", H * Transform3D(Basis(), tp + Vector3(0, 0.76, 0)), Vector3(1.5, 0.06, 0.85), wc, H)
	for lx in [-0.65, 0.65]:
		for lz in [-0.35, 0.35]:
			deco("wood", H * Transform3D(Basis(), tp + Vector3(lx, 0.37, lz)), Vector3(0.07, 0.74, 0.07), wc.darkened(0.2), H)
	_nav_box(H * Transform3D(Basis(), tp + Vector3(0, 0.4, 0)), Vector3(1.5, 0.8, 0.85))
	for sx in [-1.0, 1.0]:
		var cp := tp + Vector3(sx * 0.35, 0, sx * 0.75)
		solid("wood", H * Transform3D(Basis(), cp + Vector3(0, 0.45, 0)), Vector3(0.45, 0.06, 0.45), wc.darkened(0.1), H)
		deco("wood", H * Transform3D(Basis(), cp + Vector3(0, 0.7, sx * 0.2)), Vector3(0.45, 0.5, 0.05), wc.darkened(0.1), H)
	# Stufa in mattoni nell'angolo posteriore destro e mensole sul muro di fondo.
	solid("brick", H * Transform3D(Basis(), Vector3(hw - T - 0.45, 0.6, -hdp * 0.55)), Vector3(0.9, 1.2, 0.9), Color.WHITE, H)
	deco("wood", H * Transform3D(Basis(), Vector3(-hw * 0.1, 1.55, -hdp + T + 0.13)), Vector3(1.6, 0.05, 0.25), wc, H)
	deco("wood", H * Transform3D(Basis(), Vector3(-hw * 0.1, 1.95, -hdp + T + 0.13)), Vector3(1.6, 0.05, 0.25), wc, H)
	# Credenza contro il muro destro, verso il fronte.
	solid("wood", H * Transform3D(Basis(), Vector3(hw - T - 0.3, 0.95, hdp - 1.5)), Vector3(0.55, 1.9, 1.2), Color(0.6, 0.45, 0.33), H)
	if floors > 1:
		var y := FH
		# Letto e armadio al piano di sopra.
		solid("plain", H * Transform3D(Basis(), Vector3(hw - T - 0.65, y + 0.28, -hdp + T + 1.15)), Vector3(1.2, 0.56, 2.1), Color(0.85, 0.82, 0.74), H)
		deco("wood", H * Transform3D(Basis(), Vector3(hw - T - 0.65, y + 0.55, -hdp + T + 0.08)), Vector3(1.24, 1.1, 0.1), wc.darkened(0.15), H)
		solid("wood", H * Transform3D(Basis(), Vector3(hw - T - 0.3, y + 1.0, hdp - 1.4)), Vector3(0.55, 2.0, 1.3), Color(0.55, 0.4, 0.3), H)
	else:
		solid("plain", H * Transform3D(Basis(), Vector3(-hw + T + 0.65, 0.28, -hdp + T + 1.15)), Vector3(1.2, 0.56, 2.1), Color(0.82, 0.8, 0.72), H)

func _roof(H: Transform3D, w: float, d: float, ytop: float, tint: Color) -> void:
	var hdp := d * 0.5; var o := 0.45
	var R := d * 0.36
	var yt := ytop
	var slope := R / hdp
	var run := hdp + o
	var drop := o * slope
	var len := sqrt(run * run + (R + drop) * (R + drop))
	var ang := atan2(R + drop, run)
	for s in [-1.0, 1.0]:
		var mid_z: float = s * (hdp + o) * 0.5
		var mid_y := yt + (R - drop) * 0.5 + 0.08
		var xf := H * Transform3D(Basis(Vector3.RIGHT, ang * s), Vector3(0, mid_y, mid_z))
		solid("roof", xf, Vector3(w + 2 * o, 0.14, len), Color(1, 1, 1), xf)
	deco("roof", H * Transform3D(Basis(), Vector3(0, yt + R + 0.12, 0)), Vector3(w + 2 * o, 0.12, 0.3), Color(0.8, 0.8, 0.8))
	# Timpani: triangoli pieni ai due lati.
	for sx in [-1.0, 1.0]:
		var x: float = sx * w * 0.5
		var a := H * Vector3(x, yt, -hdp); var b := H * Vector3(x, yt, hdp); var c := H * Vector3(x, yt + R, 0)
		var nor := (H.basis * Vector3(sx, 0, 0)).normalized()
		var g = geo
		g.tri("plaster", a, b, c, Vector2(-hdp, 0), Vector2(hdp, 0), Vector2(0, -R), nor, tint)
		g.tri("plaster", a, b, c, Vector2(-hdp, 0), Vector2(hdp, 0), Vector2(0, -R), -nor, tint)
	# Comignolo.
	solid("brick", H * Transform3D(Basis(), Vector3(w * 0.25, yt + R * 0.75, -0.6)), Vector3(0.6, R * 1.3, 0.6), Color.WHITE, H)

# ---------------- arredo del villaggio ----------------
func _village_props() -> void:
	# Pozzo in piazza.
	var wp := Vector3(9.5, ground_y(9.5, 9.5), 9.5)
	geo.cyl("stone", Transform3D(Basis(), wp), 1.1, 1.1, 0.9, 12, Color(0.85, 0.83, 0.8))
	_cyl_col(wp + Vector3(0, 0.45, 0), 1.1, 0.9)
	for s in [-1.0, 1.0]:
		deco("wood", Transform3D(Basis(), wp + Vector3(s * 0.95, 1.4, 0)), Vector3(0.12, 1.1, 0.12), Color(0.6, 0.5, 0.4))
	deco("roof", Transform3D(Basis(Vector3.RIGHT, 0.5), wp + Vector3(0, 2.1, -0.4)), Vector3(2.4, 0.08, 1.1), Color.WHITE)
	deco("roof", Transform3D(Basis(Vector3.RIGHT, -0.5), wp + Vector3(0, 2.1, 0.4)), Vector3(2.4, 0.08, 1.1), Color.WHITE)
	avoid.append([Vector2(9.5, 9.5), 3.0])
	# Recinti, cataste, balle di fieno e casse vicino alle case: ripari per lo scontro.
	for i in HOUSES.size():
		var hd: Array = HOUSES[i]
		var c := Vector2(hd[0], hd[1]); var bs := Basis(Vector3.UP, hd[2])
		var w: float = hd[3]; var d: float = hd[4]
		var base := Vector3(c.x, 0, c.y)
		if i % 3 != 2:
			# Recinto di legno dietro la casa (tre lati, con un varco).
			var bz := -d * 0.5 - 6.5; var hx := w * 0.5 + 1.0
			_fence(base, bs, Vector3(-hx, 0, bz), Vector3(hx, 0, bz), 2.6)
			_fence(base, bs, Vector3(-hx, 0, bz), Vector3(-hx, 0, -d * 0.5 - 0.5), -1.0)
			_fence(base, bs, Vector3(hx, 0, bz), Vector3(hx, 0, -d * 0.5 - 0.5), -1.0)
		var side := 1.0 if i % 2 == 0 else -1.0
		var pp: Vector3 = base + bs * Vector3(side * (w * 0.5 + 1.6), 0, 0.8)
		match i % 4:
			0: _woodpile(pp, hd[2])
			1: _hay(pp, hd[2])
			2: _crates(pp, hd[2])
			3: _woodpile(pp, hd[2] + PI / 2)
		loot_spots.append(pp + bs * Vector3(side * 1.6, 0, 0))
		loot_spots[-1].y = ground_y(loot_spots[-1].x, loot_spots[-1].z) + 0.05
	# Muretti in pietra lungo le strade del villaggio.
	# A lato delle strade, fuori dal villaggio: ripari lungo le vie d'accesso.
	for seg in [[-112.0, -96.0, -4.6], [-108.0, -94.0, 4.6], [96.0, 112.0, -4.6], [100.0, 116.0, 4.6]]:
		_stone_wall(Vector2(seg[0], _road_z(seg[0]) + seg[2]), Vector2(seg[1], _road_z(seg[1]) + seg[2]))
	for seg in [[-112.0, -96.0, 4.6], [96.0, 110.0, -4.6]]:
		_stone_wall(Vector2(_road_x(seg[0]) + seg[2], seg[0]), Vector2(_road_x(seg[1]) + seg[2], seg[1]))

func _cyl_col(center: Vector3, r: float, h: float) -> void:
	var cs := CollisionShape3D.new(); var c := CylinderShape3D.new(); c.radius = r; c.height = h; cs.shape = c; cs.position = center; body.add_child(cs)
	_nav_box(Transform3D(Basis(), center), Vector3(r * 1.6, h, r * 1.6))

func _fence(base: Vector3, bs: Basis, a: Vector3, b: Vector3, gap_at: float) -> void:
	var len := a.distance_to(b); var dir := (b - a).normalized()
	var n := int(len / 2.0)
	var rot := atan2(dir.x, dir.z)
	for i in n:
		var t0 := i * len / n; var t1 := (i + 1) * len / n
		var mid := (t0 + t1) * 0.5
		if gap_at > 0 and absf(mid - len * 0.5) < gap_at * 0.5: continue
		var p: Vector3 = base + bs * (a + dir * mid)
		p.y = ground_y(p.x, p.z)
		var xf := Transform3D(bs * Basis(Vector3.UP, rot), p)
		var seg := t1 - t0
		deco("wood", xf * Transform3D(Basis(), Vector3(0, 0.55, -seg * 0.5)), Vector3(0.12, 1.15, 0.12), Color(0.62, 0.55, 0.48))
		deco("wood", xf * Transform3D(Basis(), Vector3(0, 0.85, 0)), Vector3(0.05, 0.12, seg), Color(0.7, 0.62, 0.52))
		deco("wood", xf * Transform3D(Basis(), Vector3(0, 0.4, 0)), Vector3(0.05, 0.12, seg), Color(0.7, 0.62, 0.52))
		solid("wood", xf * Transform3D(Basis(), Vector3(0, 0.55, 0)), Vector3(0.06, 1.1, seg), Color.WHITE, Transform3D.IDENTITY, false)

func _stone_wall(a: Vector2, b: Vector2) -> void:
	var dir := (b - a); var len := dir.length(); dir /= len
	var n := int(len / 1.6) + 1
	for i in n:
		var t := (i + 0.5) * len / n
		var p := a + dir * t
		var y := ground_y(p.x, p.y)
		var xf := Transform3D(Basis(Vector3.UP, atan2(dir.x, dir.y)), Vector3(p.x, y + 0.5, p.y))
		solid("stone", xf, Vector3(0.6, 1.1 + rng.randf_range(-0.08, 0.08), len / n + 0.02), Color(0.86, 0.84, 0.8))
	avoid.append([(a + b) * 0.5, len * 0.5 + 1.5])

func _woodpile(p: Vector3, rot: float) -> void:
	p.y = ground_y(p.x, p.z)
	var bs := Basis(Vector3.UP, rot)
	for row in 4:
		for k in 6 - row:
			var lp := Vector3(-1.1 + k * 0.42 + row * 0.21, 0.2 + row * 0.36, 0)
			geo.cyl("bark", Transform3D(bs * Basis(Vector3.RIGHT, PI / 2), p + bs * (lp + Vector3(0, 0, -0.9))), 0.19, 0.19, 1.8, 7, Color(0.9, 0.85, 0.8))
	solid("bark", Transform3D(bs, p + Vector3(0, 0.75, 0)), Vector3(2.4, 1.5, 1.8), Color.WHITE, Transform3D.IDENTITY, false)

func _hay(p: Vector3, rot: float) -> void:
	for k in 3:
		var q := p + Basis(Vector3.UP, rot) * Vector3(-1.4 + k * 1.4, 0, 0)
		q.y = ground_y(q.x, q.z)
		geo.cyl("dirt", Transform3D(Basis(Vector3.UP, rot) * Basis(Vector3.RIGHT, PI / 2), q + Vector3(0, 0.62, 0) + Basis(Vector3.UP, rot) * Vector3(0, 0, -0.6)), 0.62, 0.62, 1.2, 12, Color(1.35, 1.2, 0.7))
		_cyl_col(q + Vector3(0, 0.62, 0), 0.62, 1.24)

func _crates(p: Vector3, rot: float) -> void:
	p.y = ground_y(p.x, p.z)
	var bs := Basis(Vector3.UP, rot)
	solid("wood", Transform3D(bs, p + Vector3(0, 0.5, 0)), Vector3(1.0, 1.0, 1.0), Color(0.9, 0.8, 0.62))
	solid("wood", Transform3D(bs, p + bs * Vector3(1.05, 0.45, 0.1)), Vector3(0.9, 0.9, 0.9), Color(0.82, 0.74, 0.58))
	solid("wood", Transform3D(bs * Basis(Vector3.UP, 0.3), p + bs * Vector3(0.4, 1.4, 0.0)), Vector3(0.8, 0.8, 0.8), Color(0.88, 0.78, 0.6))

# ---------------- rocce ----------------
func _rock_mesh(seed_i: int) -> Array:
	var sm := SphereMesh.new(); sm.radial_segments = 14; sm.rings = 8; sm.radius = 1.0; sm.height = 2.0
	var arr: Array = sm.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n2 := FastNoiseLite.new(); n2.seed = seed_i; n2.frequency = 0.9
	for i in v.size():
		var p := v[i]
		var k := 1.0 + n2.get_noise_3dv(p * 1.3) * 0.38
		p *= k
		p.y = maxf(p.y * 0.72, -0.35)
		v[i] = p
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = null; arr[Mesh.ARRAY_TANGENT] = null
	var st := SurfaceTool.new()
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	st.create_from(m, 0); st.generate_normals()
	var out := st.commit()
	var mat := StandardMaterial3D.new(); mat.albedo_texture = Mats.tex("rock"); mat.uv1_triplanar = true; mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE * 0.4; mat.roughness = 0.9; mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	out.surface_set_material(0, mat)
	return [out, v]

func _rocks() -> void:
	var bases := []
	for i in 3: bases.append(_rock_mesh(40 + i))
	var xfs := [[], [], []]
	var placed := 0
	var tries := 0
	while placed < 64 and tries < 3000:
		tries += 1
		var p := Vector2(rng.randf_range(-EDGE + 4, EDGE - 4), rng.randf_range(-EDGE + 4, EDGE - 4))
		var cd := canal_dist(p)
		var near_canal := cd > 6.5 and cd < 13.0
		if p.length() < 78.0 and not near_canal: continue
		if road_dist(p) < 5.0 or cd < 6.5 or _blocked(p, 2.0): continue
		var big := placed < 14
		var s := rng.randf_range(1.3, 2.4) if big else rng.randf_range(0.5, 1.2)
		var k := rng.randi() % 3
		var y := ground_y(p.x, p.y)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * rng.randf_range(0.9, 1.4), s, s * rng.randf_range(0.8, 1.2))), Vector3(p.x, y - 0.1 * s, p.y))
		xfs[k].append(xf)
		var pts := PackedVector3Array()
		for q in bases[k][1]: pts.append(xf * q)
		var cs := CollisionShape3D.new(); var sh := ConvexPolygonShape3D.new(); sh.points = pts; cs.shape = sh; body.add_child(cs)
		var tmp := PackedVector3Array()
		var am: ArrayMesh = bases[k][0]
		var fa: PackedVector3Array = am.get_faces()
		for q in fa: tmp.append(xf * q)
		nav_faces.append_array(tmp)
		avoid.append([p, s * 1.3 + 0.8])
		if big: patrol_points.append(Vector3(p.x, y, p.y) + Vector3(s + 1.5, 0, 0))
		if placed % 4 == 0:
			var lp := Vector3(p.x + s + 1.0, 0, p.y); lp.y = ground_y(lp.x, lp.z) + 0.05; loot_spots.append(lp)
		placed += 1
	for k in 3:
		_multimesh(bases[k][0], xfs[k], true)

func _blocked(p: Vector2, r: float) -> bool:
	for a in avoid:
		if p.distance_to(a[0]) < a[1] + r: return true
	return false

func _multimesh(mesh: Mesh, xfs: Array, shadows: bool, vis_end := 0.0) -> MultiMeshInstance3D:
	if xfs.is_empty(): return null
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size(): mm.set_instance_transform(i, xfs[i])
	var mmi := MultiMeshInstance3D.new(); mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if vis_end > 0.0: mmi.visibility_range_end = vis_end; mmi.visibility_range_end_margin = 6.0
	add_child(mmi)
	return mmi

# ---------------- bosco ----------------
func _spruce_mesh() -> ArrayMesh:
	var g = Geo.new()
	g.cyl("bark", Transform3D(), 0.26, 0.06, 9.5, 8, Color(1, 1, 1), false)
	var tiers := 7
	for i in tiers:
		var t := float(i) / (tiers - 1)
		var y := 1.6 + t * 7.0
		var r := lerpf(2.5, 0.55, t)
		var h := lerpf(2.4, 1.6, t)
		var c := Color(0.75, 0.82, 0.72).lerp(Color(1.08, 1.1, 1.0), t)
		g.cyl("needles", Transform3D(Basis(Vector3.UP, i * 0.7), Vector3(0, y, 0)), r, 0.0, h, 9, c, false)
		# Fondo del cono, più scuro.
		g.cyl("needles", Transform3D(Basis(Vector3.UP, i * 0.7), Vector3(0, y, 0)), r, r * 0.2, -0.25, 9, c.darkened(0.45), false)
	return g.build(Mats.get_mat)

func _broad_mesh(bush: bool) -> ArrayMesh:
	var g = Geo.new()
	var crown_y := 0.9 if bush else 5.2
	var cr := 1.4 if bush else 2.6
	if not bush:
		g.cyl("birch", Transform3D(), 0.17, 0.07, 7.2, 7, Color.WHITE, false)
		g.cyl("birch", Transform3D(Basis(Vector3.FORWARD, 0.5), Vector3(0, 3.8, 0)), 0.07, 0.03, 2.0, 5, Color.WHITE, false)
	var r2 := RandomNumberGenerator.new(); r2.seed = 77 if bush else 78
	var clusters := 6 if bush else 9
	var center := Vector3(0, crown_y, 0)
	for i in clusters:
		var dir := Vector3(r2.randf_range(-1, 1), r2.randf_range(-0.5, 1.0), r2.randf_range(-1, 1)).normalized()
		var c := center + dir * cr * r2.randf_range(0.25, 0.65)
		var s := cr * r2.randf_range(0.9, 1.25)
		for q in 3:
			var bs := Basis(Vector3.UP, q * PI / 3 + r2.randf()) * Basis(Vector3.RIGHT, r2.randf_range(-0.4, 0.4))
			var pts := [c + bs * Vector3(-s, -s, 0) * 0.5, c + bs * Vector3(s, -s, 0) * 0.5, c + bs * Vector3(s, s, 0) * 0.5, c + bs * Vector3(-s, s, 0) * 0.5]
			var uvs := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
			var ns := []
			for p in pts: ns.append(((p - center) + Vector3(0, cr * 0.3, 0)).normalized())
			var col := Color(1, 1, 1) * r2.randf_range(0.85, 1.1)
			g.tri_n("leaves", pts[0], pts[1], pts[2], ns[0], ns[1], ns[2], uvs[0], uvs[1], uvs[2], col)
			g.tri_n("leaves", pts[0], pts[2], pts[3], ns[0], ns[2], ns[3], uvs[0], uvs[2], uvs[3], col)
	return g.build(Mats.get_mat)

func _forest() -> void:
	var spruce := _spruce_mesh(); var broad := _broad_mesh(false); var bush := _broad_mesh(true)
	var CH := 87.0
	var chunks := {}
	var cell := 6.2
	var n := int(EDGE * 2 / cell)
	for iz in n:
		for ix in n:
			var p := Vector2(-EDGE + (ix + rng.randf_range(0.1, 0.9)) * cell, -EDGE + (iz + rng.randf_range(0.1, 0.9)) * cell)
			var r := p.length()
			var dens := smoothstep(76.0, 92.0, r) * 0.82
			if r < 76.0: dens = 0.06 # qualche albero nei giardini
			if rng.randf() > dens: continue
			if road_dist(p) < 4.5 or canal_dist(p) < 7.0 or _blocked(p, 1.0): continue
			var kind := 0 if rng.randf() < 0.58 else 1
			if r < 76.0: kind = 1
			if rng.randf() < 0.14: kind = 2
			var s := rng.randf_range(0.75, 1.3)
			var y := ground_y(p.x, p.y) - 0.1
			var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.15), s)), Vector3(p.x, y, p.y))
			var key := "%d_%d_%d" % [kind, int((p.x + HALF) / CH), int((p.y + HALF) / CH)]
			if not chunks.has(key): chunks[key] = []
			chunks[key].append(xf)
			if kind != 2:
				var tr := 0.3 * s if kind == 0 else 0.22 * s
				var cs := CollisionShape3D.new(); var c := CylinderShape3D.new(); c.radius = tr; c.height = 5.0; cs.shape = c
				cs.position = Vector3(p.x, y + 2.5, p.y); body.add_child(cs)
				_nav_box(Transform3D(Basis(), Vector3(p.x, y + 1.5, p.y)), Vector3(tr * 1.6, 3.0, tr * 1.6))
				trunks.append([p, tr])
			avoid.append([p, 1.2])
	for key in chunks:
		var kind := int(key.split("_")[0])
		_multimesh([spruce, broad, bush][kind], chunks[key], kind != 2, 150.0)

func _grass() -> void:
	var g = Geo.new()
	for q in 3:
		var bs := Basis(Vector3.UP, q * PI / 3)
		var pts := [bs * Vector3(-0.5, 0, 0), bs * Vector3(0.5, 0, 0), bs * Vector3(0.5, 0.75, 0), bs * Vector3(-0.5, 0.75, 0)]
		var uvs := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
		for t in [[0, 1, 2], [0, 2, 3]]:
			g.tri_n("tuft", pts[t[0]], pts[t[1]], pts[t[2]], Vector3.UP, Vector3.UP, Vector3.UP, uvs[t[0]], uvs[t[1]], uvs[t[2]])
	var mesh: ArrayMesh = g.build(Mats.get_mat)
	var CH := 40.0
	var chunks := {}
	for i in 12000:
		var p := Vector2(rng.randf_range(-EDGE, EDGE), rng.randf_range(-EDGE, EDGE))
		if road_dist(p) < 3.2 or canal_dist(p) < 5.8 or p.length() < 10.0 or _blocked(p, 0.0): continue
		var s := rng.randf_range(0.6, 1.25)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.7, 1.2), s)), Vector3(p.x, ground_y(p.x, p.y) - 0.04, p.y))
		var key := Vector2i(int((p.x + HALF) / CH), int((p.y + HALF) / CH))
		if not chunks.has(key): chunks[key] = []
		chunks[key].append(xf)
	for key in chunks: _multimesh(mesh, chunks[key], false, 42.0)

# ---------------- punti di partenza ----------------
func _spawns() -> void:
	for p in [Vector2(-82, -8.5), Vector2(-82, -4.0)]:
		spawn_players.append(Vector3(p.x, ground_y(p.x, p.y) + 0.2, p.y))
	for p in [Vector2(118, -70), Vector2(122, 46), Vector2(28, -125), Vector2(-35, 128), Vector2(-118, 76), Vector2(54, 124), Vector2(-90, -118), Vector2(132, -5), Vector2(40, -104), Vector2(-74, -98)]:
		spawn_bots.append(Vector3(p.x, ground_y(p.x, p.y) + 0.2, p.y))
	for p in [Vector2(0, 0), Vector2(-100, 36), Vector2(-100, -48), Vector2(104, -36), Vector2(110, 70), Vector2(36, 118), Vector2(-48, 118), Vector2(-12, -110), Vector2(48, -110)]:
		patrol_points.append(Vector3(p.x, ground_y(p.x, p.y), p.y))
	# Gli oggetti a terra stanno sempre sopra il terreno o sul pavimento.
	for i in loot_spots.size():
		var l: Vector3 = loot_spots[i]
		l.y = maxf(l.y, ground_y(l.x, l.z) + 0.05)
		loot_spots[i] = l

# ---------------- navigazione dei bot ----------------
func setup_navigation(save_path := "") -> void:
	nav_region = NavigationRegion3D.new(); add_child(nav_region)
	var map := get_world_3d().navigation_map
	NavigationServer3D.map_set_cell_size(map, 0.2); NavigationServer3D.map_set_cell_height(map, 0.2)
	var mesh := _new_navmesh()
	var src := NavigationMeshSourceGeometryData3D.new(); src.add_faces(nav_faces, Transform3D.IDENTITY)
	if save_path != "":
		NavigationServer3D.bake_from_source_geometry_data(mesh, src)
		ResourceSaver.save(mesh, save_path, ResourceSaver.FLAG_COMPRESS)
		nav_region.navigation_mesh = mesh; nav_ready = true
	else:
		NavigationServer3D.bake_from_source_geometry_data_async(mesh, src, func(): nav_region.navigation_mesh = mesh; nav_ready = true)

func _new_navmesh() -> NavigationMesh:
	var mesh := NavigationMesh.new()
	mesh.cell_size = 0.2; mesh.cell_height = 0.2
	mesh.agent_radius = 0.4; mesh.agent_height = 1.8; mesh.agent_max_climb = 0.4; mesh.agent_max_slope = 42.0
	mesh.region_min_size = 4.0
	mesh.filter_baking_aabb = AABB(Vector3(-EDGE, -3, -EDGE), Vector3(EDGE * 2, 20, EDGE * 2))
	return mesh

func find_path(a: Vector3, b: Vector3) -> PackedVector3Array:
	if not nav_ready: return PackedVector3Array([b])
	return NavigationServer3D.map_get_path(get_world_3d().navigation_map, a, b, true)

func closest_nav(p: Vector3) -> Vector3:
	if not nav_ready: return p
	return NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, p)

# Quanto il punto è nascosto tra gli alberi (0 radura, 1 bosco fitto): riduce la vista dei bot.
func cover_at(p: Vector3) -> float:
	var n := 0
	var q := Vector2(p.x, p.z)
	for t in trunks:
		if q.distance_squared_to(t[0]) < 64.0: n += 1
	return clampf(n / 6.0, 0.0, 1.0)
