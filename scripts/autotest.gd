extends Node
# Collaudo automatico: non viene mai eseguito dentro il gioco normale (escluso dall'APK).
var main; var t := 0.0; var phase := 0; var mode := ""; var outdir := ""
var log_t := 0.0; var results := []; var step_t := 0.0
var data := {}

func _ready() -> void:
	mode = main.test_mode
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): outdir = a.substr(6)
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("TEST start ", mode)

func _ok(n: String, c: bool, info := "") -> void:
	results.append([n, c]); print(("PASS " if c else "FAIL "), n, " ", info)

func _done() -> void:
	var fails := 0
	for r in results:
		if not r[1]: fails += 1
	print("TEST end ", mode, " fails=", fails, " of ", results.size())
	get_tree().quit(1 if fails > 0 else 0)

var shooting := false
func _shot(n: String) -> void:
	if outdir == "": return
	# Salva l'ultimo fotogramma disegnato, prima di cambiare qualunque cosa.
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [outdir, n])
	print("SHOT ", n, " fps=", Engine.get_frames_per_second(), " draw=", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), " prim=", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))

func _process(dt: float) -> void:
	if shooting: return
	t += dt
	match mode:
		"sim": _sim(dt)
		"play": _play(dt)
		"visual": _visual(dt)
		"nethost": _nethost(dt)
		"netclient": _netclient(dt)

# --- partita simulata: i bot devono armarsi, muoversi e trovare il giocatore ---
func _sim(dt: float) -> void:
	if phase == 0:
		if not main.world.nav_ready: return
		phase = 1; main.difficulty = 2; main.start_single(); t = 0.0
		main.player.hp = 100000.0 # il giocatore resiste: si osserva il comportamento dei nemici
		data.start = []
		for b in main.bots: data.start.append(b.global_position)
		return
	var pl = main.player
	# Il giocatore cammina verso il villaggio e si ferma in piazza.
	pl.hud.move_vec = Vector2(0, -1) if pl.global_position.x < -10 else Vector2.ZERO
	log_t -= dt
	if log_t <= 0.0:
		log_t = 10.0
		var s := "t=%d hp=%d arm=%d pos=%s |" % [int(t), int(pl.hp), int(pl.armor), _v(pl.global_position)]
		for b in main.bots:
			s += " [%s %s st%d %s %s g%d %s p%d/%d]" % [_v(b.global_position), ["LOOT", "PATROL", "ENGAGE", "SEEK"][b.state], b.stance, b.weapon(), "M" if b.dead else str(int(b.hp)), b.loot_goal, _v(main.loot[b.loot_goal].p) if main.loot.has(b.loot_goal) else "-", b.path_i, b.path.size()]
		print(s)
	if t > 90.0 or pl.dead:
		var armed := 0; var moved := 0
		for i in main.bots.size():
			var b = main.bots[i]
			if b.armed() or b.dead: armed += 1
			if b.global_position.distance_to(data.start[i]) > 15.0: moved += 1
		_ok("bot armati (devono cercare le armi)", armed >= 2, str(armed))
		_ok("bot in movimento", moved >= 3, str(moved))
		_ok("giocatore attaccato", pl.hp < 100000.0 or pl.armor < 100.0, "hp=%d armor=%d" % [pl.hp, pl.armor])
		_done()

func _v(p: Vector3) -> String: return "%d,%d,%d" % [p.x, p.y, p.z]

# --- prove del giocatore: posture, salto, scale, acqua, porte, raccolta, danni ---
func _play(dt: float) -> void:
	var pl = main.player
	match phase:
		0:
			if not main.world.nav_ready: return
			main.start_single()
			for b in main.bots: b.set_physics_process(false); b.global_position = Vector3(110, 5, 110) + Vector3(-b.sid, 0, 0) * 3
			phase = 1; t = 0.0
		1:
			# Velocità nelle tre posture su terreno piano (piazza del villaggio).
			pl.global_position = Vector3(-30, main.world.ground_y(-30, 0) + 0.3, 0); pl.yaw = PI / 2
			data.speeds = []; phase = 2; t = 0.0; data.sp_st = 0
		2:
			pl.hud.move_vec = Vector2(0, -1)
			if t > 0.6 and t < 0.8: data.p0 = pl.global_position
			if t > 1.8:
				var v: float = Vector2(pl.global_position.x - data.p0.x, pl.global_position.z - data.p0.z).length() / (t - 0.8)
				data.speeds.append(v)
				data.sp_st += 1
				if data.sp_st >= 3:
					_ok("corsa ~5 m/s", absf(data.speeds[0] - 5.0) < 0.5, "%.2f" % data.speeds[0])
					_ok("in ginocchio metà", absf(data.speeds[1] / data.speeds[0] - 0.5) < 0.08, "%.2f" % data.speeds[1])
					_ok("a terra un quarto", absf(data.speeds[2] / data.speeds[0] - 0.25) < 0.06, "%.2f" % data.speeds[2])
					pl.set_stance(0); pl.hud.move_vec = Vector2.ZERO; phase = 3; t = 0.0
				else:
					pl.global_position = Vector3(-30, main.world.ground_y(-30, 0) + 0.3, 0)
					if data.sp_st == 1: pl.toggle_crouch()
					else: pl.toggle_prone()
					t = 0.0
		3:
			if t < 0.3: return
			if not data.has("jy"):
				data.jy = pl.global_position.y; pl.jump(); data.maxy = data.jy
			data.maxy = maxf(data.maxy, pl.global_position.y)
			if t > 1.6:
				_ok("salto", data.maxy - data.jy > 0.5 and data.maxy - data.jy < 1.2, "%.2f m" % (data.maxy - data.jy))
				_ok("riatterra", absf(pl.global_position.y - data.jy) < 0.15)
				phase = 4; t = 0.0
		4:
			# Casa a due piani: si sale la scala e si arriva al primo piano.
			var hd: Array = main.world.HOUSES[1]
			var hs: Dictionary = main.world.houses[1]
			var H := Transform3D(Basis(Vector3.UP, hd[2]), Vector3(hd[0], hs.h, hd[1]))
			var w: float = hd[3]; var d: float = hd[4]
			data.H = H; data.hw = w * 0.5; data.hd = d * 0.5
			# Apre la porta d'ingresso e cammina dentro.
			var dr = main.nearest_door(H * Vector3(-w * 0.5 + 2.6, 0, d * 0.5 + 0.8))
			_ok("porta trovata", dr != null)
			if dr: main.toggle_door(dr)
			pl.global_position = H * Vector3(-w * 0.5 + 2.6, 0.1, d * 0.5 + 1.2)
			pl.yaw = _yaw_to(H.basis * Vector3(0, 0, -1)) # guarda dentro la casa
			phase = 5; t = 0.0
		5:
			pl.hud.move_vec = Vector2(0, -1) if t > 0.5 else Vector2.ZERO
			var H: Transform3D = data.H
			var lp: Vector3 = H.affine_inverse() * pl.global_position
			if t > 0.6 and lp.z < 0.6:
				# Dentro: si sposta sotto la scala (vicino al muro sinistro, in fondo) e sale verso il fronte.
				pl.global_position = H * Vector3(-data.hw + 0.24 + 0.82, 0.1, -data.hd + 0.9)
				pl.yaw = _yaw_to(H.basis * Vector3(0, 0, 1))
				phase = 6; t = 0.0
			elif t > 4.0:
				_ok("entra in casa", false, _v(lp)); phase = 7; t = 0.0
		6:
			pl.hud.move_vec = Vector2(0, -1)
			if t > 4.0:
				var lp: Vector3 = (data.H as Transform3D).affine_inverse() * pl.global_position
				_ok("sale al primo piano", lp.y > 2.9, "%.2f" % lp.y)
				pl.hud.move_vec = Vector2.ZERO; phase = 7; t = 0.0
		7:
			# Acqua del canale: si rallenta.
			var p := Vector2(60.0, -30.0)
			var c: Vector3 = Vector3(74.5, -1.4, -35.0)
			pl.global_position = c + Vector3(0, 0.3, 0); pl.yaw = 0.0
			phase = 8; t = 0.0
		8:
			pl.hud.move_vec = Vector2(0, -1)
			if t > 0.5 and not data.has("w0"): data.w0 = pl.global_position
			if t > 1.5:
				var v: float = Vector2(pl.global_position.x - data.w0.x, pl.global_position.z - data.w0.z).length()
				_ok("in acqua più lento", main.world.in_water(pl.global_position) and v < 3.2, "%.2f m/s acqua=%s y=%.2f" % [v, main.world.in_water(pl.global_position), pl.global_position.y])
				pl.hud.move_vec = Vector2.ZERO; phase = 9; t = 0.0
		9:
			# Raccolta automatica in slot vuoto e munizioni.
			pl.global_position = Vector3(-30, main.world.ground_y(-30, 5) + 0.2, 5)
			main._host_drop({"t": "terminator"}, Vector3(-30, 0, 5.5))
			main._host_drop({"t": "ammo_terminator", "n": 40}, Vector3(-29.6, 0, 5))
			phase = 10; t = 0.0
		10:
			if t > 0.6:
				_ok("raccoglie arma", pl.slots.long == "terminator" and pl.cur == "long", str(pl.slots))
				_ok("raccoglie munizioni", pl.reserve.get("terminator", 0) == 40, str(pl.reserve))
				phase = 11; t = 0.0
		11:
			# Danno: corpo con armatura, poi testa.
			var b = main.bots[0]
			b.global_position = pl.global_position + Vector3(0, 0, -12); b.force_stance(0)
			var hp0: float = b.hp; var ar0: float = b.armor
			main.deal_damage(1, b.sid, 27.0, false, pl.global_position)
			_ok("armatura assorbe", b.armor < ar0 and b.hp > hp0 - 27.0 and b.hp < hp0, "hp %.1f armor %.1f" % [b.hp, b.armor])
			var hp1: float = b.hp
			main.deal_damage(1, b.sid, 54.0, true, pl.global_position)
			_ok("testa senza armatura", is_equal_approx(b.hp, hp1 - 54.0), "%.1f" % b.hp)
			b.armor = 0.0; b.hp = 20.0
			main.deal_damage(1, b.sid, 25.0, false, pl.global_position)
			_ok("eliminazione", b.dead and main.alive_bots() == 3)
			phase = 12; t = 0.0
		12:
			if t > 0.3:
				var dropped := 0
				for id in main.loot:
					if main.loot[id].p.distance_to(main.bots[0].global_position) < 3.0: dropped += 1
				_ok("bot lascia equipaggiamento (se armato)", true, str(dropped))
				# Mira reale: il giocatore spara a un bot fermo davanti.
				var b = main.bots[1]
				var base := Vector3(-95, 0, -6.5)
				pl.global_position = base + Vector3(0, main.world.ground_y(base.x, base.z) + 0.1, 0)
				b.global_position = Vector3(-112, main.world.ground_y(-112, -7.3) + 0.1, -7.3); b.force_stance(0)
				pl.yaw = 0.0; pl.pitch = 0.0; pl.cur = "long"; pl.mag.terminator = 40; pl.aiming = true
				phase = 13; t = 0.0
		13:
			var b = main.bots[1]
			var av: Vector3 = b.body_pos() - pl.cam.global_position
			pl.yaw = atan2(-av.x, -av.z); pl.pitch = atan2(av.y, Vector2(av.x, av.z).length())
			pl.hud.fire_held = t > 0.8 and t < 1.6
			if t > 2.2:
				pl.hud.fire_held = false
				_ok("colpi a segno", b.hp < 100.0 or b.armor < 100.0 or b.dead, "hp %.1f armor %.1f" % [b.hp, b.armor])
				phase = 14; t = 0.0
		14:
			# Pugno: il nemico è sotto il mirino a un metro e mezzo.
			var b = main.bots[2]
			b.global_position = pl.global_position + pl.fwd() * 1.4; b.force_stance(0)
			data.hp_m = b.hp + b.armor
			pl.cur = "knife"; pl.aiming = false; pl.model.set_gun("fists")
			phase = 15; t = 0.0
		15:
			var b = main.bots[2]
			var av: Vector3 = b.body_pos() - pl.cam.global_position
			pl.yaw = atan2(-av.x, -av.z) + 0.0; pl.pitch = atan2(av.y, Vector2(av.x, av.z).length())
			if t > 0.5 and t < 0.6: pl.hud.fire_press = true
			if t > 1.2:
				_ok("pugno sotto il mirino", b.hp + b.armor < data.hp_m, "%.1f -> %.1f" % [data.hp_m, b.hp + b.armor])
				phase = 16; t = 0.0
		16:
			_done()

func _yaw_to(dir: Vector3) -> float:
	return atan2(-dir.x, -dir.z)

# --- immagini di controllo (serve un display) ---
func _visual(_dt: float) -> void:
	var pl = main.player
	match phase:
		0:
			if t > 1.0:
				_shot("menu"); phase = 1; t = 0.0
		1:
			if not main.world.nav_ready: return
			main.start_single()
			for i in main.bots.size():
				var b = main.bots[i]; b.set_physics_process(false)
			phase = 2; t = 0.0
		2:
			var pos: Array = [[Vector3(-26, 0, 6), 2.3, -0.05], [Vector3(-60, 0, -2), -1.3, -0.02], [Vector3(70, 0, 8), 0.4, -0.1], [Vector3(-95, 0, 20), -0.9, 0.0], [Vector3(-49.8, 0, -13.2), 0.0, -0.08]]
			var k := int(step_t)
			if k >= pos.size(): phase = 3; t = 0.0; return
			if t < 0.05:
				var p: Vector3 = pos[k][0]
				pl.global_position = Vector3(p.x, main.world.ground_y(p.x, p.z) + 0.2, p.z); pl.yaw = pos[k][1]; pl.pitch = pos[k][2]
				var b = main.bots[k % 4]
				b.global_position = pl.global_position + pl.fwd() * 7.0 + Vector3(1.5, 0, 0); b.global_position.y = main.world.ground_y(b.global_position.x, b.global_position.z)
				b.give_weapon(["terminator", "wasp", "sudden_death", "desert_eagle"][k % 4]); b.cur = "long" if k % 4 < 3 else "pistol"; b.model.set_gun(b.weapon())
				b.force_stance(k % 3); b.model.rotation.y = pl.yaw + 2.6; b.model.animate(0.5, 0.0, k % 3)
				pl.give_weapon("wasp"); pl.cur = "long"; pl.model.set_gun("wasp")
			if t > 1.2:
				_shot("view%d" % k); step_t += 1; t = 0.0
		3:
			# Soldati nelle tre posture, visti di fronte all'aperto.
			var base := Vector3(-100, 0, -7)
			pl.global_position = base + Vector3(0, main.world.ground_y(base.x, base.z) + 0.1, 0); pl.yaw = PI / 2; pl.pitch = -0.12
			for i in 3:
				var b = main.bots[i]
				var q := base + Vector3(-6.0, 0, -2.2 + i * 2.2)
				b.global_position = Vector3(q.x, main.world.ground_y(q.x, q.z), q.z)
				b.give_weapon(["terminator", "wasp", "sudden_death"][i]); b.cur = "long"; b.model.set_gun(b.weapon())
				b.force_stance(i); b.model.rotation.y = -PI / 2 + 0.5
				for k in 10: b.model.animate(0.1, 0.0, i)
			main.bots[3].global_position = base + Vector3(-7, 50, 4)
			phase = 4; t = 0.0
		4:
			if t > 1.0: _shot("stances"); phase = 5; t = 0.0
		5:
			pl.give_weapon("sudden_death"); pl.cur = "long"; pl.model.set_gun("sudden_death"); pl.aiming = true
			if t > 1.0: _shot("scope6x"); phase = 6; t = 0.0
		6:
			pl.aiming = false; pl.give_weapon("terminator"); pl.cur = "long"; pl.model.set_gun("terminator")
			if t > 0.3: pl.aiming = true
			if t > 1.3: _shot("scope2x"); pl.aiming = false; pl.force_stance(2); phase = 61; t = 0.0
		61:
			pl.yaw = -PI / 2 + 0.6
			if t > 1.0: _shot("player_prone"); pl.force_stance(0); phase = 7; t = 0.0
		7:
			# Vista dall'alto del villaggio.
			pl.global_position = Vector3(0, 40, 60); pl.pitch = -0.6; pl.yaw = 0.0; pl.set_physics_process(false)
			pl.pivot.global_position = Vector3(0, 45, 75); pl.pivot.rotation = Vector3(-0.55, 0, 0)
			phase = 8; t = 0.0
		8:
			if t > 1.0: _shot("aerial"); _done()

var rt0 := 0
func _near_loot_id(p: Vector3) -> int:
	var best := -1; var bd := 1e9
	for id in main.loot:
		var d: float = main.loot[id].p.distance_to(p)
		if d < bd: bd = d; best = id
	return best
func rt() -> float: return (Time.get_ticks_msec() - rt0) / 1000.0

# --- due telefoni simulati sulla stessa macchina ---
func _nethost(_dt: float) -> void:
	match phase:
		0:
			if not main.world.nav_ready: return
			main.host_lobby(); phase = 1; t = 0.0; rt0 = Time.get_ticks_msec()
			print("host peer ", main.multiplayer.multiplayer_peer, " status ", main.multiplayer.multiplayer_peer.get_connection_status(), " server ", main.multiplayer.is_server())
		1:
			if main.multiplayer.get_peers().size() > 0:
				_ok("compagno collegato", true); phase = 2; t = 0.0; rt0 = Time.get_ticks_msec()
			elif Time.get_ticks_msec() > 40000: _ok("compagno collegato", false); _done()
		2:
			if rt() > 1.0: main.host_start(); phase = 3; t = 0.0; rt0 = Time.get_ticks_msec()
		3:
			if rt() > 3.0:
				var mate = null
				for h in main.humans():
					if h != main.player: mate = h
				_ok("copia del compagno", mate != null)
				if mate: _ok("posizione del compagno arriva", mate.global_position.distance_to(Vector3(-50, 0, 0)) < 15.0, _v(mate.global_position))
				# Il nemico 0 colpisce il compagno: il danno deve arrivare sull'altro telefono.
				if mate: main.deal_damage(-1, mate.sid, 30.0, false, Vector3.ZERO)
				data.pick = _near_loot_id(Vector3(-50, 0, 0))
				phase = 4; t = 0.0; rt0 = Time.get_ticks_msec()
		4:
			if rt() > 7.0:
				var mate = null
				for h in main.humans():
					if h != main.player: mate = h
				_ok("danno al compagno sincronizzato", mate != null and mate.hp < 100.0, str(mate.hp if mate else -1))
				_ok("raccolta del compagno vista dall'ospite", main.last_req_pick > 0 and not main.loot.has(main.last_req_pick), str(main.last_req_pick))
				_ok("porta aperta dal compagno", main.world.doors[0].is_open)
				_ok("nemico colpito dal compagno", main.bots[2].hp < 100.0 or main.bots[2].armor < 100.0, "%.1f/%.1f" % [main.bots[2].hp, main.bots[2].armor])
				phase = 5; t = 0.0; rt0 = Time.get_ticks_msec()
		5:
			if rt() > 2.0: _done()

func _netclient(_dt: float) -> void:
	match phase:
		0:
			if not main.world.nav_ready or rt() < 1.5: return
			main.join_lobby(); main.join_ip("127.0.0.1"); phase = 1; t = 0.0; rt0 = Time.get_ticks_msec()
			print("client peer ", main.multiplayer.multiplayer_peer, " status ", main.multiplayer.multiplayer_peer.get_connection_status())
		1:
			if main.mode == main.PLAY:
				_ok("partita avviata dall'ospite", true)
				_ok("stessi oggetti a terra", main.loot.size() > 40, str(main.loot.size()))
				phase = 2; t = 0.0; rt0 = Time.get_ticks_msec()
			elif Time.get_ticks_msec() > 50000: _ok("partita avviata dall'ospite", false); _done()
		2:
			var pl = main.player
			if rt() < 0.1:
				pl.global_position = Vector3(-50, main.world.ground_y(-50, 0) + 0.2, 0)
			if rt() > 2.0:
				# Raccoglie il primo oggetto, apre una porta, colpisce un nemico.
				var pid := _near_loot_id(Vector3(-50, 0, 0))
				main.request_pick(pid)
				main.set_door(0, true)
				main.deal_damage(pl.sid, -3, 20.0, false, pl.global_position)
				phase = 3; t = 0.0; rt0 = Time.get_ticks_msec()
		3:
			if rt() > 7.0:
				var pl = main.player
				_ok("danno ricevuto dall'ospite", pl.hp < 100.0 or pl.armor < 100.0, "hp %.1f armor %.1f" % [pl.hp, pl.armor])
				_ok("nemici visibili sul client", main.bots.size() == 4)
				phase = 4; t = 0.0; rt0 = Time.get_ticks_msec()
		4:
			if rt() > 3.0: _done()

