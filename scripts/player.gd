extends "res://scripts/soldier.gd"
# Giocatore umano. Sul proprio telefono è comandato dal touch; sull'altro telefono è una copia via rete.
var is_local := false
var hud
var pivot: Node3D; var arm: SpringArm3D; var cam: Camera3D
var aiming := false; var cool := 0.0; var reload_t := 0.0; var shake := 0.0
var on_target := false; var target_t := 0.0; var step_t := 0.0; var scan_t := 0.0
var net_send_t := 0.0; var shots_fired := 0
var near_loot = null; var near_door = null
var was_in_water := false
var net_pitch := 0.0; var net_aiming := false; var net_weapon := ""; var net_air := false
const SENS := [0.11, 0.17, 0.25]
var sens := 0.17
var spawn_point := Vector3.ZERO

func setup_local(m, h, fac: String) -> void:
	is_local = true; hud = h
	base_setup(m, fac)
	pivot = Node3D.new(); pivot.top_level = true; add_child(pivot)
	arm = SpringArm3D.new(); arm.collision_mask = 1; arm.spring_length = 3.2; arm.position = Vector3(0.75, 0, 0); arm.margin = 0.15
	arm.add_excluded_object(get_rid())
	var sp := SphereShape3D.new(); sp.radius = 0.14; arm.shape = sp; pivot.add_child(arm)
	cam = Camera3D.new(); cam.near = 0.05; cam.far = 600.0; cam.fov = 70.0; arm.add_child(cam)
	sens = SENS[main.sensitivity]

func setup_remote(m, fac: String) -> void:
	puppet = true
	base_setup(m, fac)

func zoom() -> float: return float(wdata().zoom)
func scoped() -> bool: return aiming and zoom() >= 2.0 and reload_t <= 0.0
func busy() -> bool: return reload_t > 0.0

func toggle_aim() -> void:
	if dead or W.is_melee(weapon()): return
	aiming = not aiming

func toggle_crouch() -> void:
	if dead: return
	set_stance(STAND if stance == CROUCH else CROUCH)

func toggle_prone() -> void:
	if dead: return
	if stance == PRONE:
		set_stance(STAND)
	elif not main.world.in_water(global_position) and is_on_floor():
		if set_stance(PRONE): _orient_prone()

func jump() -> void:
	if dead: return
	if stance != STAND:
		set_stance(STAND); return
	if is_on_floor() and not main.world.in_water(global_position):
		velocity.y = JUMP_V

func select(slot: String) -> void:
	if dead or slot == cur: return
	if slot != "knife" and slots[slot] == "": return
	cur = slot; reload_t = 0.0; cool = 0.3
	if W.is_melee(weapon()): aiming = false
	model.set_gun(weapon())
	main.fx.play2d("reload", -10.0, 1.5)

func reload() -> void:
	var w := weapon()
	if dead or busy() or W.is_melee(w) or w == "": return
	if mag.get(w, 0) >= W.DATA[w].mag or reserve.get(w, 0) <= 0: return
	reload_t = W.DATA[w].reload; aiming = false
	main.fx.play2d("reload", -3.0)

# Il telefono ospite ha confermato la raccolta di un oggetto.
func receive(item: Dictionary) -> void:
	var t: String = item.t
	if t.begins_with("ammo_"):
		var w := t.substr(5)
		reserve[w] = mini(reserve.get(w, 0) + int(item.get("n", W.BOX[w])), W.MAX_RESERVE[w])
		hud.message("%s +%d" % [W.label(t), int(item.get("n", 0))], 1.5)
	else:
		var slot: String = W.DATA[t].slot
		var old: String = slots[slot]
		if old != "":
			# Scambio: l'arma vecchia resta a terra con i suoi colpi.
			main.request_drop({"t": old, "m": mag.get(old, 0), "r": reserve.get(old, 0)}, global_position + fwd() * 0.8)
			mag.erase(old); reserve.erase(old)
		give_weapon(t, int(item.get("m", -1)), int(item.get("r", 0)))
		hud.message("Hai preso: %s" % W.DATA[t].name, 1.8)
		if slot == "long" or (slot == "pistol" and slots.long == "") or (cur == "knife" and slot == "knife"):
			cur = ""; select(slot)
	main.fx.play2d("pick", -6.0)

func take_damage(dmg: float, head: bool, from: Vector3) -> void:
	if dead: return
	var real := absorb(dmg, head)
	hp -= real
	hud.add_hit(from); main.fx.play2d("hurt", -2.0, randf_range(0.9, 1.1)); shake = max(shake, 0.3)
	if head: hud.message("Colpito alla testa!", 1.0)
	if hp <= 0.0:
		hp = 0.0; _die()

func _die() -> void:
	dead = true; aiming = false
	model.die(); set_stance(STAND)
	collision_layer = 0
	main.on_local_dead(self)

func _physics_process(dt: float) -> void:
	if puppet:
		puppet_update(dt)
		model.set_gun(net_weapon)
		model.animate(dt, speed_now, stance, net_pitch * 0.8, net_air)
		return
	if main.mode == main.MENU: return
	if dead or main.mode != main.PLAY:
		model.animate(dt, 0.0, stance, 0.0)
		_update_camera(dt); return
	var ld: Vector2 = hud.take_look()
	var fk: float = clampf(cam.fov / 70.0, 0.12, 1.0)
	var sk: float = lerpf(0.45, 1.0, fk) * (0.6 if fk < 0.3 else 1.0)
	yaw -= deg_to_rad(ld.x * sens * sk)
	pitch = clampf(pitch - deg_to_rad(ld.y * sens * sk), deg_to_rad(-70), deg_to_rad(60))
	_move(dt)
	_orient_prone()
	model.rotation.y = yaw
	model.animate(dt, speed_now, stance, pitch * 0.8, airborne)
	model.visible = not (aiming and zoom() >= 2.0 and arm.spring_length < 0.6)
	_update_camera(dt)
	cool -= dt
	if reload_t > 0.0:
		reload_t -= dt
		if reload_t <= 0.0: _finish_reload()
	var wd := wdata()
	var want: bool = hud.fire_held if wd.auto else hud.take_fire_press()
	if want and cool <= 0.0 and not busy():
		var w := weapon()
		if W.is_melee(w): _melee()
		elif mag.get(w, 0) > 0: _fire()
		elif reserve.get(w, 0) > 0: reload()
		else:
			cool = 0.4; hud.message("Niente munizioni per %s" % wd.name, 1.0); main.fx.play2d("dry", -6.0)
	target_t -= dt
	if target_t <= 0.0:
		target_t = 0.1; on_target = _assist_target(2.5) != null
	scan_t -= dt
	if scan_t <= 0.0:
		scan_t = 0.12
		near_loot = main.nearest_loot(global_position, self)
		near_door = main.nearest_door(global_position)
		main.auto_pick(self)
	net_send_t -= dt
	if net_send_t <= 0.0:
		net_send_t = 0.05; main.send_player_state(self)

func _move(dt: float) -> void:
	var mv: Vector2 = hud.move_vec
	var f := fwd(); var right := Vector3(cos(yaw), 0, -sin(yaw))
	var water: bool = main.world.in_water(global_position)
	if water and stance == PRONE: set_stance(CROUCH)
	if water != was_in_water:
		was_in_water = water; main.fx.play2d("splash", -8.0)
	var sp: float = SPEED * STANCE_K[stance]
	if aiming: sp *= 0.6
	if water: sp *= 0.5
	if busy(): sp *= 0.8
	var dir := f * -mv.y + right * mv.x
	if dir.length() > 1.0: dir = dir.normalized()
	var hv := dir * sp
	velocity.x = hv.x; velocity.z = hv.z
	if not is_on_floor(): velocity.y -= GRAVITY * dt
	elif velocity.y < 0.0: velocity.y = -0.5
	move_and_slide()
	airborne = not is_on_floor()
	speed_now = Vector2(velocity.x, velocity.z).length()
	if global_position.y < -20.0: global_position = spawn_point; velocity = Vector3.ZERO
	if speed_now > 1.5 and is_on_floor():
		step_t -= dt * speed_now
		if step_t <= 0.0:
			step_t = 2.4; main.fx.play2d("splash" if water else "step", -20.0 if water else -24.0, randf_range(0.8, 1.2))

func _finish_reload() -> void:
	var w := weapon()
	var need: int = W.DATA[w].mag - mag.get(w, 0); var got: int = mini(need, reserve.get(w, 0))
	mag[w] = mag.get(w, 0) + got; reserve[w] = reserve.get(w, 0) - got; reload_t = 0.0

func _update_camera(dt: float) -> void:
	var target_node = self
	if dead and main.spectate != null and is_instance_valid(main.spectate) and not main.spectate.dead:
		target_node = main.spectate
	var h := 1.75
	if target_node == self:
		h = [1.72, 1.32, 0.62][stance]
	var want_len := 3.3; var want_fov := 70.0; var off := 0.75
	var z := zoom()
	if not dead and aiming:
		if z >= 2.0: want_len = 0.0; off = 0.0; want_fov = 70.0 / z; h = eye_pos().y - global_position.y + 0.05
		else: want_len = 1.6; want_fov = 54.0; off = 0.6
	if dead: want_len = 5.5
	var k: float = min(dt * 12.0, 1.0)
	arm.spring_length = lerpf(arm.spring_length, want_len, k)
	arm.position.x = lerpf(arm.position.x, off, k)
	cam.fov = lerpf(cam.fov, want_fov, min(dt * 16.0, 1.0))
	var base: Vector3 = target_node.global_position + Vector3(0, h, 0)
	if aiming and z >= 2.0 and not dead: base = eye_pos() + Vector3(0, 0.05, 0)
	pivot.global_position = pivot.global_position.lerp(base, k) if pivot.global_position != Vector3.ZERO else base
	shake = max(shake - dt * 1.3, 0.0)
	var sx := randf_range(-1, 1) * shake * 0.03; var sy := randf_range(-1, 1) * shake * 0.03
	var look_yaw: float = yaw if target_node == self else target_node.yaw
	pivot.rotation = Vector3(pitch + sx, look_yaw + sy, 0)

# Aiuto alla mira per il touch: punto del nemico entro `deg` gradi dal mirino, se visibile.
func _assist_target(deg: float):
	var o := cam.global_position; var f := -cam.global_transform.basis.z
	var best = null; var best_a := deg_to_rad(deg)
	var rng_max: float = wdata().range
	for b in main.enemies():
		if b.dead: continue
		for p in [b.body_pos(), b.head_pos()]:
			var v: Vector3 = p - o
			if v.length() > rng_max: continue
			var a := f.angle_to(v)
			if a < best_a:
				var hit: Dictionary = main.ray(o, p, 1, [get_rid()])
				if hit.is_empty(): best_a = a; best = p
	return best

func _fire() -> void:
	var data := wdata(); var w := weapon()
	cool = 60.0 / data.rpm
	mag[w] -= 1; shots_fired += 1
	var o := cam.global_position; var f := -cam.global_transform.basis.z
	var spread: float = data.ads_spread if aiming else data.spread
	if speed_now > 1.0: spread *= 1.6
	if airborne: spread *= 3.0
	if stance == CROUCH: spread *= 0.8
	elif stance == PRONE: spread *= 0.6
	var tp = _assist_target(0.6 if scoped() else (1.2 if aiming else 1.8))
	var dir: Vector3 = f if tp == null else (tp - o).normalized()
	var r := deg_to_rad(spread) * sqrt(randf()) * (0.4 if tp != null else 1.0); var a := randf() * TAU
	dir = (dir + cam.global_transform.basis.x * cos(a) * r + cam.global_transform.basis.y * sin(a) * r).normalized()
	var to := o + dir * float(data.range)
	var ex := [get_rid()]
	var hit: Dictionary = main.ray(o, to, 1 | 2, ex)
	var end: Vector3 = hit.position if not hit.is_empty() else to
	# Il colpo parte dall'arma: se tra arma e bersaglio c'è un ostacolo, si ferma lì.
	var mz: Vector3 = eye_pos()
	var hit2: Dictionary = main.ray(mz, end + (end - mz).normalized() * 0.05, 1 | 2, ex)
	if not hit2.is_empty(): hit = hit2; end = hit2.position
	var col = null if hit.is_empty() else hit.collider
	if col != null and col.has_method("is_head_hit") and not col.dead:
		var head: bool = col.is_head_hit(end)
		var dmg: float = data.dmg * (data.head if head else 1.0)
		var dist := mz.distance_to(end)
		if w == "wasp" or w == "desert_eagle": dmg *= lerpf(1.0, 0.75, clampf((dist - 40.0) / 80.0, 0.0, 1.0))
		main.deal_damage(sid, col.sid, dmg, head, global_position)
		hud.show_hitmarker(head)
		main.fx.play2d("hit", -5.0, 1.3 if head else 1.0)
		main.fx.puff(end, Color(0.32, 0.12, 0.08, 0.5), 0.4, 0.22)
	elif not hit.is_empty():
		main.fx.puff(end, Color(0.62, 0.60, 0.55, 0.6), 0.6, 0.4)
	var muzzle: Vector3 = model.muzzle.global_position
	if not scoped():
		main.fx.tracer(muzzle, end); main.fx.flash(muzzle)
	model.recoil()
	main.fx.play2d(data.sfx, -1.0, randf_range(0.96, 1.04))
	main.send_shot(sid, muzzle, end, w)
	var kick: float = data.kick * (0.6 if stance == PRONE else (0.8 if stance == CROUCH else 1.0))
	pitch = minf(pitch + kick, deg_to_rad(60)); yaw += randf_range(-1, 1) * kick * 0.4
	shake = max(shake, kick * 4.0)
	main.noise(global_position, data.noise)
	if mag[w] == 0 and reserve.get(w, 0) > 0: reload()

func _melee() -> void:
	var data := wdata()
	cool = 60.0 / data.rpm
	model.melee()
	main.fx.play2d("swish", -4.0, randf_range(0.9, 1.1))
	# Il colpo va verso il punto che sta sotto il mirino, non lungo l'asse della telecamera
	# (che è spostata dietro e a destra del soldato).
	var co := cam.global_position; var cf := -cam.global_transform.basis.z
	var far := co + cf * (arm.spring_length + float(data.range) + 2.5)
	var h0: Dictionary = main.ray(co, far, 1 | 2, [get_rid()])
	var aimp: Vector3 = h0.position if not h0.is_empty() else far
	var o := eye_pos()
	var f := (aimp - o).normalized()
	var to := o + f * float(data.range)
	var hit: Dictionary = main.ray(o, to, 1 | 2, [get_rid()])
	if hit.is_empty():
		# Margine: colpisce chi è proprio davanti anche se il mirino è leggermente spostato.
		for e in main.enemies():
			if e.dead: continue
			for pnt in [e.body_pos(), e.head_pos()]:
				var v: Vector3 = pnt - o
				if v.length() < data.range + 0.35 and f.angle_to(v) < 0.45:
					hit = {"collider": e, "position": pnt}; break
			if not hit.is_empty(): break
	if hit.is_empty(): return
	var col = hit.collider
	if col.has_method("is_head_hit") and not col.dead:
		var head: bool = col.is_head_hit(hit.position)
		# Colpo alle spalle: più letale.
		var back := 1.6 if col.fwd().dot(col.global_position - global_position) > 0.3 else 1.0
		main.deal_damage(sid, col.sid, data.dmg * (data.head if head else 1.0) * back, head, global_position)
		hud.show_hitmarker(head)
		main.fx.play2d("thud", -2.0)
		main.send_shot(sid, o, hit.position, weapon())
	else:
		main.fx.play2d("thud", -8.0, 1.4)
	main.noise(global_position, data.noise)

func state_packet() -> Array:
	return [sid, global_position, yaw, pitch, stance, weapon(), speed_now, airborne, aiming, hp, armor, dead]

func apply_packet(p: Array) -> void:
	net_pos = p[1]; net_yaw = p[2]; net_pitch = p[3]
	if int(p[4]) != stance: force_stance(int(p[4]))
	net_weapon = p[5]; net_speed = p[6]; net_air = p[7]; net_aiming = p[8]
	hp = p[9]; armor = p[10]
	if p[11] and not dead:
		dead = true; model.die(); collision_layer = 0
