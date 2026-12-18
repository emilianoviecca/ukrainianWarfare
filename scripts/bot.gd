extends "res://scripts/soldier.gd"
# Nemico comandato dal telefono ospite. Sull'altro telefono è solo una copia che segue la rete.
enum { LOOT, PATROL, ENGAGE, SEEK }
var state := LOOT
var skill := 1.0; var vision := 110.0; var dmg_k := 1.0
var target = null; var see := false
var path := PackedVector3Array(); var path_i := 0
var think_t := 0.0; var react_t := 0.0; var burst_left := 0; var burst_t := 0.0; var gap_t := 0.0
var last_seen := Vector3.ZERO; var alert_t := 0.0; var repath_t := 0.0
var strafe := Vector3.ZERO; var strafe_t := 0.0
var last_pos := Vector3.ZERO; var stuck_t := 0.0; var reload_t := 0.0
var loot_goal := -1; var goal := Vector3.ZERO
var visited := {}; var explore = null
var unstuck_t := 0.0; var unstuck_dir := Vector3.ZERO
var face_yaw := 0.0; var despawn_t := 25.0; var stance_t := 0.0
var net_stance := 0; var net_weapon := ""

func setup_bot(m, skill_k: float, vision_m: float, dmg_mul: float) -> void:
	base_setup(m, "ru")
	skill = skill_k; vision = vision_m; dmg_k = dmg_mul
	think_t = randf() * 0.4
	face_yaw = randf() * TAU; yaw = face_yaw

func setup_puppet(m) -> void:
	puppet = true
	base_setup(m, "ru")

func take_damage(dmg: float, head: bool, from: Vector3, attacker) -> void:
	if dead: return
	hp -= absorb(dmg, head)
	alert(from, 12.0)
	react_t = minf(react_t, 0.25)
	if attacker != null and not attacker.dead: target = attacker
	# Sotto il fuoco si abbassa.
	if stance == STAND and randf() < 0.45 * skill: set_stance(CROUCH); stance_t = randf_range(2.0, 4.0)
	if hp <= 0.0:
		hp = 0.0; _die()

func _die() -> void:
	dead = true
	collision_layer = 0; collision_mask = 1; velocity = Vector3.ZERO
	model.die(); main.on_bot_dead(self)

func alert(p: Vector3, secs := 9.0) -> void:
	last_seen = p; alert_t = maxf(alert_t, secs); repath_t = 0.0

func best_slot() -> String:
	if slots.long != "" and (mag.get(slots.long, 0) + reserve.get(slots.long, 0)) > 0: return "long"
	if slots.pistol != "" and (mag.get(slots.pistol, 0) + reserve.get(slots.pistol, 0)) > 0: return "pistol"
	return "knife"

func armed() -> bool: return best_slot() != "knife"

func _physics_process(dt: float) -> void:
	if puppet:
		puppet_update(dt)
		model.set_gun(net_weapon)
		if net_stance != stance: force_stance(net_stance)
		model.animate(dt, speed_now, stance, 0.0, false)
		return
	if dead:
		model.animate(dt, 0, stance)
		if not is_on_floor():
			velocity.y -= GRAVITY * dt; move_and_slide()
		return
	if main.mode != main.PLAY:
		model.animate(dt, 0.0, stance); return
	alert_t = maxf(alert_t - dt, 0.0)
	if reload_t > 0.0:
		reload_t -= dt
		if reload_t <= 0.0: _finish_reload()
	var bs := best_slot()
	if bs != cur: cur = bs; model.set_gun(weapon())
	think_t -= dt
	if think_t <= 0.0:
		think_t = 0.22 + randf() * 0.08
		_think(0.25)
	_attack(dt)
	_move(dt)
	model.animate(dt, speed_now, stance, 0.0, not is_on_floor())

func _finish_reload() -> void:
	var w := weapon(); reload_t = 0.0
	if W.is_melee(w): return
	var got: int = mini(W.DATA[w].mag - mag.get(w, 0), reserve.get(w, 0))
	mag[w] = mag.get(w, 0) + got; reserve[w] = reserve.get(w, 0) - got

func _can_see(t) -> bool:
	if t == null or t.dead: return false
	var d := global_position.distance_to(t.global_position)
	var k: float = [1.0, 0.72, 0.42][t.stance]
	k *= 1.0 - 0.55 * main.world.cover_at(t.global_position)
	if alert_t > 0.0: k = maxf(k, 0.8)
	if d > vision * k and d > 9.0: return false
	var to: Vector3 = (t.global_position - global_position).normalized()
	if alert_t <= 0.0 and d > 10.0 and fwd().dot(to) < -0.15: return false
	return main.ray(eye_pos(), t.body_pos(), 1).is_empty() or main.ray(eye_pos(), t.head_pos(), 1).is_empty()

func _think(dt: float) -> void:
	# Bersaglio: il giocatore visibile più vicino.
	see = false
	var best = null; var bd := 1e9
	for p in main.humans():
		if p.dead: continue
		var d := global_position.distance_to(p.global_position)
		if d < bd and _can_see(p): bd = d; best = p
	# Disarmato, preferisce correre a prendere un'arma se il nemico non è a due passi.
	if best != null and not armed() and bd > 14.0 and main.loot.size() > 0:
		last_seen = best.global_position; alert_t = maxf(alert_t, 4.0)
		best = null
	if best != null and main.match_t > 4.0:
		if state != ENGAGE: react_t = randf_range(0.5, 1.1) / skill
		target = best; see = true; state = ENGAGE
		last_seen = best.global_position; alert_t = maxf(alert_t, 8.0)
	elif not armed():
		state = LOOT
	elif alert_t > 0.0:
		state = SEEK
	else:
		state = PATROL if (slots.long != "" or randf() < 0.7) else LOOT
	_open_doors()
	if stance_t > 0.0:
		stance_t -= dt
		if stance_t <= 0.0 and state != ENGAGE: set_stance(STAND)
	if state == ENGAGE:
		var tp: Vector3 = target.global_position
		var d := global_position.distance_to(tp)
		var melee: bool = W.is_melee(weapon())
		if melee:
			if stance != STAND: set_stance(STAND)
			strafe = Vector3.ZERO
			_goto(tp, 0.8)
			return
		# Troppo lontano per la sua arma: avanza verso il bersaglio.
		var eff: float = {"sudden_death": 400.0, "terminator": 85.0, "wasp": 55.0, "desert_eagle": 38.0}.get(weapon(), 30.0)
		if d > eff:
			strafe = Vector3.ZERO
			if stance != STAND: set_stance(STAND)
			repath_t -= dt
			if path_i >= path.size() or repath_t <= 0.0:
				_goto(tp, 1.0); repath_t = 1.5
			return
		path = PackedVector3Array(); path_i = 0
		strafe_t -= dt
		if strafe_t <= 0.0:
			strafe_t = randf_range(0.8, 2.2)
			var to := tp - global_position; to.y = 0; to = to.normalized()
			var sd := Vector3(-to.z, 0, to.x) * (1.0 if randf() < 0.5 else -1.0)
			var r := randf()
			strafe = Vector3.ZERO
			if weapon() == "sudden_death" and d > 50.0:
				if stance == STAND and randf() < 0.6: set_stance(PRONE if randf() < 0.5 else CROUCH)
			elif d > 28.0 and r < 0.35:
				set_stance(CROUCH); stance_t = randf_range(2.0, 4.0)
			else:
				if stance != STAND and randf() < 0.5: set_stance(STAND)
				if r < 0.5: strafe = sd * 2.4
				elif d < 10.0: strafe = -to * 2.0
				elif d > 60.0 and weapon() != "sudden_death": strafe = to * 3.0
		return
	strafe = Vector3.ZERO
	if stance == PRONE: set_stance(STAND)
	repath_t -= dt
	var empty := path_i >= path.size()
	match state:
		LOOT:
			# Cerca con gli occhi: prende solo ciò che vede, altrimenti perlustra le case una a una.
			if loot_goal >= 0 and not main.loot.has(loot_goal): loot_goal = -1
			if loot_goal < 0:
				loot_goal = main.loot_for_bot(self)
				if loot_goal >= 0: _goto(main.loot[loot_goal].p, 0.3); repath_t = 6.0
			if loot_goal >= 0:
				if global_position.distance_to(main.loot[loot_goal].p) < 1.4:
					main.bot_pick(self, loot_goal); loot_goal = -1; path = PackedVector3Array()
				elif empty or repath_t <= 0.0:
					_goto(main.loot[loot_goal].p, 0.3); repath_t = 6.0
			else:
				if explore != null and global_position.distance_to(explore[1]) < 2.2:
					visited[explore[0]] = true; explore = null
				if explore == null:
					explore = main.explore_point(self)
					if explore == null: state = PATROL
					else: _goto(explore[1], 1.0); repath_t = 8.0
				elif empty or repath_t <= 0.0:
					_goto(explore[1], 1.0); repath_t = 8.0
		SEEK:
			if empty or repath_t <= 0.0:
				_goto(last_seen + Vector3(randf_range(-5, 5), 0, randf_range(-5, 5)), 1.0); repath_t = 3.0
		PATROL:
			if empty or repath_t <= -10.0:
				var pp: Array = main.world.patrol_points
				_goto(pp[randi() % pp.size()], 0.5); repath_t = 0.0

func _goto(p: Vector3, _tol: float) -> void:
	goal = p
	path = main.world.find_path(global_position, p); path_i = 1 if path.size() > 1 else 0

func _open_doors() -> void:
	for dr in main.world.doors:
		if not dr.is_open and dr.center().distance_to(global_position + Vector3(0, 1, 0)) < 1.7:
			main.set_door(dr.idx, true)

func _move(dt: float) -> void:
	var v := Vector3.ZERO
	var run: float = SPEED * STANCE_K[stance]
	if state == ENGAGE and see and not W.is_melee(weapon()) and path_i >= path.size():
		v = strafe * STANCE_K[stance]
		var to: Vector3 = target.global_position - global_position
		_face(atan2(-to.x, -to.z), dt, 9.0)
	elif path_i < path.size():
		var tgt: Vector3 = path[path_i]
		var to := tgt - global_position; var dy := tgt.y - global_position.y; to.y = 0
		if to.length() < 0.7 and absf(dy) < 1.3:
			path_i += 1
		elif to.length() < 0.7:
			# Il punto è sopra o sotto (scala): ricalcola il percorso da qui.
			_goto(goal, 1.0)
		else:
			if state == PATROL: run *= 0.5
			v = to.normalized() * run
			if state == ENGAGE and see:
				var tt: Vector3 = target.global_position - global_position
				_face(atan2(-tt.x, -tt.z), dt, 9.0)
			else: _face(atan2(-v.x, -v.z), dt, 7.0)
	if unstuck_t > 0.0: v = unstuck_dir
	if main.world.in_water(global_position): v *= 0.5
	velocity.x = v.x; velocity.z = v.z
	if not is_on_floor(): velocity.y -= GRAVITY * dt
	elif velocity.y < 0.0: velocity.y = -0.5
	move_and_slide()
	speed_now = Vector2(velocity.x, velocity.z).length()
	yaw = face_yaw
	_orient_prone()
	if unstuck_t > 0.0:
		unstuck_t -= dt
		if unstuck_t <= 0.0 and goal != Vector3.ZERO: _goto(goal, 1.0)
	elif v.length() > 0.5:
		if global_position.distance_to(last_pos) < 0.02:
			stuck_t += dt
			if stuck_t > 0.8:
				# Bloccato contro uno spigolo: arretra un poco di lato e ricalcola il percorso.
				stuck_t = 0.0; unstuck_t = 0.5
				var side := Vector3(-v.z, 0, v.x).normalized() * (1.0 if randf() < 0.5 else -1.0)
				unstuck_dir = (-v.normalized() * 0.6 + side).normalized() * 2.5
				strafe = -strafe
				if stance != STAND: set_stance(STAND)
		else: stuck_t = 0.0
	last_pos = global_position

func _face(y: float, dt: float, k: float) -> void:
	face_yaw = lerp_angle(face_yaw, y, min(dt * k, 1.0)); model.rotation.y = face_yaw

func _attack(dt: float) -> void:
	if state != ENGAGE or not see or target == null or target.dead:
		burst_left = 0; return
	if react_t > 0.0:
		react_t -= dt; return
	var w := weapon()
	if W.is_melee(w):
		gap_t -= dt
		if gap_t <= 0.0 and global_position.distance_to(target.global_position) < W.DATA[w].range + 0.4:
			gap_t = 60.0 / W.DATA[w].rpm
			model.melee(); main.send_shot(sid, eye_pos(), target.body_pos(), w)
			if randf() < 0.75 * skill: main.deal_damage(sid, target.sid, W.DATA[w].dmg * dmg_k, false, global_position)
		return
	if reload_t > 0.0: return
	if mag.get(w, 0) <= 0:
		if reserve.get(w, 0) > 0: reload_t = W.DATA[w].reload * 1.2
		return
	if burst_left > 0:
		burst_t -= dt
		if burst_t <= 0.0:
			burst_t = 60.0 / W.DATA[w].rpm * (1.0 if W.DATA[w].auto else randf_range(2.0, 3.5))
			burst_left -= 1
			_fire_one(w)
			if burst_left == 0:
				gap_t = randf_range(0.7, 1.8) / skill * (2.2 if w == "sudden_death" else 1.0)
	else:
		gap_t -= dt
		if gap_t <= 0.0:
			burst_left = 1 if w == "sudden_death" else (randi_range(2, 3) if w == "desert_eagle" else randi_range(3, 6))

func _fire_one(w: String) -> void:
	var data: Dictionary = W.DATA[w]
	mag[w] -= 1
	model.recoil()
	var mz: Vector3 = model.muzzle.global_position
	var t = target
	var aim: Vector3 = t.body_pos()
	var d := eye_pos().distance_to(aim)
	# Probabilità di colpire: distanza, arma, postura e movimento del bersaglio, abilità.
	var reach: float = 140.0 if w == "sudden_death" else (90.0 if w == "terminator" else 60.0)
	var p := clampf(0.42 * (1.0 - d / (reach * 2.2)), 0.04, 0.42) * skill
	if w == "sudden_death": p = clampf(0.55 * (1.0 - d / 400.0), 0.15, 0.55) * skill
	if t.speed_now > 3.5: p *= 0.6
	elif t.speed_now > 1.0: p *= 0.8
	p *= [1.0, 0.8, 0.6][t.stance]
	if stance != STAND: p *= 1.15
	var hit := randf() < p
	var head := hit and randf() < (0.3 if w == "sudden_death" else 0.12) * skill
	var end := aim
	if hit:
		var hp_pt: Vector3 = t.head_pos() if head else aim
		var blk: Dictionary = main.ray(eye_pos(), hp_pt, 1)
		if not blk.is_empty(): hit = false; end = blk.position
		else: end = hp_pt
	if not hit and end == aim:
		var off := Vector3(randf_range(-1, 1), randf_range(-0.5, 0.9), randf_range(-1, 1)).normalized() * randf_range(0.5, 1.4 + d * 0.02)
		var to := aim + off + (aim + off - mz).normalized() * 25.0
		var blk2: Dictionary = main.ray(mz, to, 1)
		end = blk2.position if not blk2.is_empty() else to
		if not blk2.is_empty(): main.fx.puff(end, Color(0.62, 0.60, 0.55, 0.6), 0.6, 0.4)
	main.send_shot(sid, mz, end, w)
	main.noise(global_position, data.noise * 0.5, self)
	if hit:
		main.deal_damage(sid, t.sid, data.dmg * (data.head if head else 1.0) * dmg_k, head, global_position)

func state_packet() -> Array:
	return [sid, global_position, face_yaw, stance, weapon(), speed_now, dead]
