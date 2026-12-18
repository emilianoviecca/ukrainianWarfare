extends CharacterBody3D
# Base comune a giocatori e nemici: vita, armatura, postura, armi e collisioni.
const Humanoid := preload("res://scripts/humanoid.gd")
const W := preload("res://scripts/weapons.gd")
enum { STAND, CROUCH, PRONE }
const SPEED := 5.0 # velocità di corsa in m/s
const STANCE_K := [1.0, 0.5, 0.25]
const GRAVITY := 12.0
const JUMP_V := 4.5

var main; var model
var sid := 0 # identificativo condiviso in rete
var faction := "nato"
var hp := 100.0; var armor := 100.0; var dead := false
var stance := STAND
var slots := {"long": "", "pistol": "", "knife": ""}
var cur := "knife"
var mag := {}; var reserve := {}
var yaw := 0.0; var pitch := 0.0
var speed_now := 0.0; var airborne := false
var shapes := []
# Copia comandata dalla rete (giocatore remoto o nemico visto dal telefono ospite).
var puppet := false
var net_pos := Vector3.ZERO; var net_yaw := 0.0; var net_speed := 0.0; var net_t := 0.0

func base_setup(m, fac: String) -> void:
	main = m; faction = fac
	collision_layer = 2; collision_mask = 1 | 2
	floor_max_angle = deg_to_rad(46.0); floor_snap_length = 0.35; floor_stop_on_slope = true
	safe_margin = 0.02
	for i in 3:
		var cs := CollisionShape3D.new(); var c := CapsuleShape3D.new()
		match i:
			STAND: c.radius = 0.34; c.height = 1.8; cs.position.y = 0.9
			CROUCH: c.radius = 0.34; c.height = 1.45; cs.position.y = 0.725
			PRONE: c.radius = 0.27; c.height = 1.75; cs.position.y = 0.28; cs.rotation.x = PI / 2
		cs.shape = c; cs.disabled = i != STAND; add_child(cs); shapes.append(cs)
	model = Humanoid.new(); add_child(model); model.setup(fac)

func weapon() -> String:
	var w: String = slots[cur]
	if w == "" and cur == "knife": return "fists"
	return w

func wdata() -> Dictionary: return W.DATA[weapon()] if weapon() != "" else W.DATA.fists

func fwd() -> Vector3: return Vector3(-sin(yaw), 0, -cos(yaw))

func set_stance(s: int) -> bool:
	if s == stance: return true
	if s < stance and not _fits(s): return false
	force_stance(s)
	return true

func force_stance(s: int) -> void:
	stance = s
	for i in 3: shapes[i].disabled = i != s

# Controlla che la nuova postura non entri in un soffitto o in un muro.
func _fits(s: int) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shapes[s].shape; q.collision_mask = 1
	var xf: Transform3D = global_transform * shapes[s].transform
	xf.origin += Vector3(0, 0.06, 0)
	q.transform = xf
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()

func _orient_prone() -> void:
	shapes[PRONE].rotation = Vector3(PI / 2, yaw, 0)
	shapes[PRONE].position = Vector3(0, 0.28, 0) + Basis(Vector3.UP, yaw) * Vector3(0, 0, 0.12)

# Centro della testa nella postura attuale: serve per i colpi alla testa.
func head_pos() -> Vector3:
	match stance:
		CROUCH: return global_position + Vector3(0, 1.3, 0) + fwd() * 0.06
		PRONE: return global_position + Vector3(0, 0.27, 0) + fwd() * 0.66
	return global_position + Vector3(0, 1.73, 0)

func body_pos() -> Vector3:
	match stance:
		CROUCH: return global_position + Vector3(0, 0.85, 0)
		PRONE: return global_position + Vector3(0, 0.2, 0) + fwd() * 0.1
	return global_position + Vector3(0, 1.25, 0)

func eye_pos() -> Vector3:
	match stance:
		CROUCH: return global_position + Vector3(0, 1.32, 0)
		PRONE: return global_position + Vector3(0, 0.32, 0) + fwd() * 0.62
	return global_position + Vector3(0, 1.74, 0)

func is_head_hit(p: Vector3) -> bool:
	return p.distance_to(head_pos()) < 0.2

# Danno già deciso da chi spara; restituisce il danno effettivo alla vita.
func absorb(dmg: float, head: bool) -> float:
	if head: return dmg
	var ab := minf(dmg * W.ARMOR_ABSORB, armor)
	armor -= ab
	return dmg - ab

func give_weapon(w: String, m := -1, r := 0) -> void:
	var slot: String = W.DATA[w].slot
	slots[slot] = w
	if W.DATA[w].mag > 0:
		mag[w] = W.DATA[w].mag if m < 0 else m
		reserve[w] = reserve.get(w, 0) + r

func puppet_update(dt: float) -> void:
	var k: float = min(dt * 12.0, 1.0)
	if global_position.distance_to(net_pos) > 6.0: global_position = net_pos
	else: global_position = global_position.lerp(net_pos, k)
	yaw = lerp_angle(yaw, net_yaw, k)
	speed_now = net_speed
	model.rotation.y = yaw
	_orient_prone()
