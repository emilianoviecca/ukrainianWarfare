extends RefCounted
# Costruisce mesh statiche raggruppate per materiale, con UV espresse in metri:
# ogni materiale decide poi quante volte ripetere la propria texture.
var surf := {}

func _s(k: String) -> Dictionary:
	if not surf.has(k):
		surf[k] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "u": PackedVector2Array(), "c": PackedColorArray()}
	return surf[k]

func tri(k: String, a: Vector3, b: Vector3, d: Vector3, ua: Vector2, ub: Vector2, ud: Vector2, nor: Vector3, col := Color.WHITE) -> void:
	var s := _s(k)
	# Godot considera frontali i triangoli in senso orario visti dalla normale.
	if (b - a).cross(d - a).dot(nor) > 0.0:
		var t := b; b = d; d = t
		var tu := ub; ub = ud; ud = tu
	s.v.append(a); s.v.append(b); s.v.append(d)
	s.u.append(ua); s.u.append(ub); s.u.append(ud)
	s.n.append(nor); s.n.append(nor); s.n.append(nor)
	s.c.append(col); s.c.append(col); s.c.append(col)

func tri_n(k: String, a: Vector3, b: Vector3, d: Vector3, na: Vector3, nb: Vector3, nd: Vector3, ua: Vector2, ub: Vector2, ud: Vector2, col := Color.WHITE) -> void:
	var s := _s(k)
	var face := (na + nb + nd)
	if (b - a).cross(d - a).dot(face) > 0.0:
		var t := b; b = d; d = t
		var tn := nb; nb = nd; nd = tn
		var tu := ub; ub = ud; ud = tu
	s.v.append(a); s.v.append(b); s.v.append(d)
	s.u.append(ua); s.u.append(ub); s.u.append(ud)
	s.n.append(na); s.n.append(nb); s.n.append(nd)
	s.c.append(col); s.c.append(col); s.c.append(col)

func quad(k: String, a: Vector3, b: Vector3, d: Vector3, e: Vector3, ua: Vector2, ub: Vector2, ud: Vector2, ue: Vector2, nor: Vector3, col := Color.WHITE) -> void:
	tri(k, a, b, d, ua, ub, ud, nor, col); tri(k, a, d, e, ua, ud, ue, nor, col)

# UV planare di un punto: coordinate nel sistema `frame`, proiettate sulla faccia.
static func _uv(frame_inv: Transform3D, p: Vector3, nl: Vector3) -> Vector2:
	var q := frame_inv * p
	var ax := absf(nl.x); var ay := absf(nl.y); var az := absf(nl.z)
	if ay >= ax and ay >= az: return Vector2(q.x, q.z)
	if ax >= az: return Vector2(q.z, -q.y)
	return Vector2(q.x, -q.y)

# Parallelepipedo orientato. `frame` è il riferimento per le UV (es. la casa), così i pezzi di muro combaciano.
func box(k: String, xf: Transform3D, size: Vector3, col := Color.WHITE, frame := Transform3D.IDENTITY, skip_bottom := false) -> void:
	var h := size * 0.5
	var fi := frame.affine_inverse()
	var fb := fi.basis.orthonormalized()
	var bs := xf.basis.orthonormalized()
	var faces := [
		[Vector3(1, 0, 0), [Vector3(1, -1, -1), Vector3(1, 1, -1), Vector3(1, 1, 1), Vector3(1, -1, 1)]],
		[Vector3(-1, 0, 0), [Vector3(-1, -1, -1), Vector3(-1, 1, -1), Vector3(-1, 1, 1), Vector3(-1, -1, 1)]],
		[Vector3(0, 1, 0), [Vector3(-1, 1, -1), Vector3(1, 1, -1), Vector3(1, 1, 1), Vector3(-1, 1, 1)]],
		[Vector3(0, -1, 0), [Vector3(-1, -1, -1), Vector3(1, -1, -1), Vector3(1, -1, 1), Vector3(-1, -1, 1)]],
		[Vector3(0, 0, 1), [Vector3(-1, -1, 1), Vector3(1, -1, 1), Vector3(1, 1, 1), Vector3(-1, 1, 1)]],
		[Vector3(0, 0, -1), [Vector3(-1, -1, -1), Vector3(1, -1, -1), Vector3(1, 1, -1), Vector3(-1, 1, -1)]],
	]
	for f in faces:
		var ln: Vector3 = f[0]
		if skip_bottom and ln.y < -0.5: continue
		var nor: Vector3 = (bs * ln).normalized()
		var nl: Vector3 = fb * nor
		var pts := []
		for c in f[1]:
			pts.append(xf * (Vector3(c.x * h.x, c.y * h.y, c.z * h.z)))
		var c2 := col
		if ln.y < -0.5: c2 = col.darkened(0.25)
		quad(k, pts[0], pts[1], pts[2], pts[3], _uv(fi, pts[0], nl), _uv(fi, pts[1], nl), _uv(fi, pts[2], nl), _uv(fi, pts[3], nl), nor, c2)

func at(k: String, p: Vector3, size: Vector3, col := Color.WHITE, rot_y := 0.0) -> void:
	box(k, Transform3D(Basis(Vector3.UP, rot_y), p), size, col)

# Cilindro o tronco di cono lungo +Y; UV avvolte (u = giro in metri, v = altezza).
func cyl(k: String, xf: Transform3D, r0: float, r1: float, h: float, sides: int, col := Color.WHITE, caps := true, v0 := 0.0) -> void:
	var bs := xf.basis.orthonormalized()
	var circ := TAU * maxf(r0, r1)
	for i in sides:
		var a0 := TAU * i / sides; var a1 := TAU * (i + 1) / sides
		var d0 := Vector3(cos(a0), 0, sin(a0)); var d1 := Vector3(cos(a1), 0, sin(a1))
		var slope := (r0 - r1) / maxf(h, 0.01)
		var n0 := (bs * (d0 + Vector3(0, slope, 0))).normalized(); var n1 := (bs * (d1 + Vector3(0, slope, 0))).normalized()
		var u0 := circ * i / sides; var u1 := circ * (i + 1) / sides
		var p00 := xf * (d0 * r0); var p10 := xf * (d1 * r0); var p11 := xf * (d1 * r1 + Vector3.UP * h); var p01 := xf * (d0 * r1 + Vector3.UP * h)
		tri_n(k, p00, p10, p11, n0, n1, n1, Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v0 - h), col)
		tri_n(k, p00, p11, p01, n0, n1, n0, Vector2(u0, v0), Vector2(u1, v0 - h), Vector2(u0, v0 - h), col)
		if caps:
			if r1 > 0.001: tri(k, xf * Vector3(0, h, 0), p01, p11, Vector2.ZERO, Vector2(d0.x, d0.z) * r1, Vector2(d1.x, d1.z) * r1, bs.y, col)
			if r0 > 0.001: tri(k, xf.origin, p00, p10, Vector2.ZERO, Vector2(d0.x, d0.z) * r0, Vector2(d1.x, d1.z) * r0, -bs.y, col)

func add_arrays(k: String, v: PackedVector3Array, n: PackedVector3Array, u: PackedVector2Array, c: PackedColorArray) -> void:
	var s := _s(k)
	s.v.append_array(v); s.n.append_array(n); s.u.append_array(u); s.c.append_array(c)

func is_empty() -> bool:
	for k in surf:
		if not surf[k].v.is_empty(): return false
	return true

# Restituisce la mesh; `mats` associa a ogni chiave il materiale.
func build(mats: Callable) -> ArrayMesh:
	var m := ArrayMesh.new()
	for k in surf:
		var s: Dictionary = surf[k]
		if s.v.is_empty(): continue
		var arr := []; arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = s.v; arr[Mesh.ARRAY_NORMAL] = s.n; arr[Mesh.ARRAY_TEX_UV] = s.u; arr[Mesh.ARRAY_COLOR] = s.c
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		m.surface_set_material(m.get_surface_count() - 1, mats.call(k))
	return m

# Tutti i triangoli, per la mesh di navigazione.
func all_faces() -> PackedVector3Array:
	var out := PackedVector3Array()
	for k in surf: out.append_array(surf[k].v)
	return out
