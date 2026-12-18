extends Node3D
# Regole di partita, oggetti a terra, porte e rete. Il telefono ospite (id 1) decide nemici, danni e raccolte.
const World := preload("res://scripts/world.gd")
const Player := preload("res://scripts/player.gd")
const Bot := preload("res://scripts/bot.gd")
const Hud := preload("res://scripts/hud.gd")
const Fx := preload("res://scripts/fx.gd")
const Net := preload("res://scripts/net.gd")
const Humanoid := preload("res://scripts/humanoid.gd")
const Geo := preload("res://scripts/geo.gd")
const Mats := preload("res://scripts/mats.gd")
const W := preload("res://scripts/weapons.gd")
enum { MENU, LOBBY, PLAY, END }
const BOTS := 4
const DIFF := [
	{"name": "Recluta", "skill": 0.7, "vision": 80.0, "dmg": 0.6},
	{"name": "Soldato", "skill": 0.88, "vision": 105.0, "dmg": 0.8},
	{"name": "Veterano", "skill": 1.08, "vision": 135.0, "dmg": 1.0},
]
var mode := MENU
var difficulty := 1; var sensitivity := 1; var quality := 1
var world; var player; var hud; var fx; var net
var menu_cam: Camera3D; var menu_a := 0.0
var sun: DirectionalLight3D
var humans_list := []; var bots := []; var soldiers := {}
var loot := {}; var loot_nodes := {}; var next_loot := 1
var match_t := 0.0; var kills := 0; var coop := false
var spectate = null
var bots_send_t := 0.0
var test_mode := ""
var paused := false
var last_req_pick := -1
var last_hit_by := {} # sid nemico -> sid di chi l'ha colpito per ultimo

func _ready() -> void:
	randomize()
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_load_settings()
	_env()
	world = World.new(); add_child(world); world.build(); world.setup_navigation()
	fx = Fx.new(); fx.main = self; add_child(fx); fx.setup()
	net = Net.new(); add_child(net)
	hud = Hud.new(); hud.main = self
	var layer := CanvasLayer.new(); layer.process_mode = Node.PROCESS_MODE_ALWAYS; add_child(layer); layer.add_child(hud); hud.build()
	menu_cam = Camera3D.new(); menu_cam.far = 600.0; menu_cam.fov = 58.0; add_child(menu_cam); menu_cam.make_current()
	_apply_quality()
	Engine.max_fps = 60
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connect_failed)
	multiplayer.server_disconnected.connect(_on_server_lost)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--test="): test_mode = a.substr(7)
	if test_mode != "":
		var t = load("res://scripts/autotest.gd").new(); t.main = self; add_child(t)

func _load_settings() -> void:
	var c := ConfigFile.new()
	if c.load("user://settings.cfg") == OK:
		difficulty = int(c.get_value("g", "diff", 1)); sensitivity = int(c.get_value("g", "sens", 1)); quality = int(c.get_value("g", "qual", 1))

func save_settings() -> void:
	var c := ConfigFile.new(); c.set_value("g", "diff", difficulty); c.set_value("g", "sens", sensitivity); c.set_value("g", "qual", quality); c.save("user://settings.cfg")

func _env() -> void:
	var env := Environment.new()
	var sky := Sky.new(); var ps := ProceduralSkyMaterial.new()
	ps.sky_top_color = Color(0.36, 0.52, 0.74); ps.sky_horizon_color = Color(0.72, 0.78, 0.82); ps.ground_horizon_color = Color(0.6, 0.64, 0.62); ps.ground_bottom_color = Color(0.25, 0.28, 0.24)
	ps.sun_angle_max = 20.0; sky.sky_material = ps
	env.background_mode = Environment.BG_SKY; env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY; env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC; env.tonemap_white = 1.4; env.tonemap_exposure = 1.05
	env.fog_enabled = true; env.fog_light_color = Color(0.72, 0.78, 0.82); env.fog_density = 0.0055; env.fog_sky_affect = 0.25
	var we := WorldEnvironment.new(); we.environment = env; add_child(we)
	sun = DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-48, -32, 0); sun.light_energy = 1.15; sun.light_color = Color(1.0, 0.95, 0.86)
	sun.shadow_enabled = true; sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS; sun.directional_shadow_max_distance = 60.0
	sun.shadow_opacity = 0.8; sun.shadow_blur = 1.0; sun.shadow_bias = 0.04
	add_child(sun)

func _apply_quality() -> void:
	get_viewport().scaling_3d_scale = [0.7, 0.85, 1.0][quality]
	sun.shadow_enabled = quality > 0
	sun.directional_shadow_max_distance = [30.0, 45.0, 75.0][quality]
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if quality == 2 else DirectionalLight3D.SHADOW_ORTHOGONAL
	for c in world.get_children():
		if c is MultiMeshInstance3D and c.visibility_range_end > 0.0 and c.visibility_range_end < 60.0:
			c.visible = quality > 0
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 4096][quality], true)

func cycle_quality() -> void:
	quality = (quality + 1) % 3; save_settings(); _apply_quality()

# ---------------- avvio partite ----------------
func start_single() -> void:
	net.stop(); coop = false
	_begin(randi(), difficulty, [1])

func host_lobby() -> void:
	var err: int = net.host()
	if err != OK:
		hud.lobby_message("Impossibile creare la partita (errore %d)." % err); return
	coop = true; mode = LOBBY
	hud.show_lobby(true)

func join_lobby() -> void:
	net.search(); coop = true; mode = LOBBY
	hud.show_lobby(false)

func join_ip(ip: String) -> void:
	var err: int = net.join(ip)
	if err != OK: hud.lobby_message("Indirizzo non valido."); return
	hud.lobby_message("Collegamento a %s…" % ip)

func leave_lobby() -> void:
	net.stop(); coop = false; to_menu()

func host_start() -> void:
	if not multiplayer.is_server(): return
	var ids := [1]
	for p in multiplayer.get_peers(): ids.append(p)
	var s := randi()
	if ids.size() > 1: _rpc_start.rpc(s, difficulty, ids)
	coop = ids.size() > 1
	_begin(s, difficulty, ids)

@rpc("authority", "call_remote", "reliable")
func _rpc_start(s: int, diff: int, ids: Array) -> void:
	coop = true
	_begin(s, diff, ids)

func _on_peer_connected(_id: int) -> void:
	if multiplayer.is_server():
		hud.lobby_message("Compagno collegato! Premi COMBATTI.")
		hud.lobby_ready(true)

func _on_peer_disconnected(id: int) -> void:
	if mode == PLAY and soldiers.has(id):
		var p = soldiers[id]
		hud.message("Il compagno si è scollegato", 3.0)
		humans_list.erase(p); soldiers.erase(id); p.queue_free()
		if spectate == p: spectate = null
		_check_end()
	elif mode == LOBBY:
		hud.lobby_message("Il compagno si è scollegato."); hud.lobby_ready(false)

func _on_connected() -> void:
	hud.lobby_message("Collegato! In attesa che l'ospite avvii la partita…")

func _on_connect_failed() -> void:
	hud.lobby_message("Collegamento non riuscito. Siete sulla stessa rete Wi-Fi?")
	net.search()

func _on_server_lost() -> void:
	net.stop()
	if mode == PLAY or mode == END:
		to_menu(); hud.message("L'ospite ha chiuso la partita", 3.0)
	else:
		hud.lobby_message("L'ospite ha chiuso la partita."); net.search()

func _clear_match() -> void:
	for s in soldiers.values(): s.queue_free()
	soldiers.clear(); humans_list.clear(); bots.clear()
	for n in loot_nodes.values(): n.queue_free()
	loot.clear(); loot_nodes.clear(); next_loot = 1
	player = null; spectate = null; last_hit_by.clear()
	for d in world.doors: d.set_open(false)

func _begin(s: int, diff: int, ids: Array) -> void:
	_clear_match()
	var r := RandomNumberGenerator.new(); r.seed = s
	var me := multiplayer.get_unique_id()
	for i in ids.size():
		var id: int = ids[i]
		var p = Player.new(); add_child(p)
		p.sid = id
		if id == me: p.setup_local(self, hud, "nato"); player = p
		else: p.setup_remote(self, "nato")
		var sp: Vector3 = world.spawn_players[i % world.spawn_players.size()]
		p.global_position = sp; p.spawn_point = sp; p.yaw = -PI / 2; p.net_pos = sp; p.net_yaw = p.yaw
		soldiers[id] = p; humans_list.append(p)
	var spots: Array = world.spawn_bots.duplicate()
	_shuffle(spots, r)
	var d: Dictionary = DIFF[diff]
	for i in BOTS:
		var b = Bot.new(); add_child(b)
		b.sid = -(i + 1) # i nemici hanno identificativi negativi, i giocatori quelli di rete
		if multiplayer.is_server(): b.setup_bot(self, d.skill, d.vision, d.dmg)
		else: b.setup_puppet(self)
		b.global_position = spots[i]; b.net_pos = spots[i]
		soldiers[b.sid] = b; bots.append(b)
	_place_loot(r)
	match_t = 0.0; kills = 0
	mode = PLAY; paused = false; get_tree().paused = false
	player.cam.make_current()
	hud.set_mode(PLAY)
	hud.message("Trova un'arma! Nemici: %d" % BOTS, 4.0)

static func _shuffle(a: Array, r: RandomNumberGenerator) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := r.randi_range(0, i)
		var t = a[i]; a[i] = a[j]; a[j] = t

# Stessa distribuzione su entrambi i telefoni: dipende solo dal seme della partita.
func _place_loot(r: RandomNumberGenerator) -> void:
	var spots: Array = world.loot_spots.duplicate()
	_shuffle(spots, r)
	var items := []
	for t in ["sudden_death", "sudden_death", "terminator", "terminator", "terminator", "wasp", "wasp", "wasp", "wasp"]: items.append(t)
	for i in 5: items.append("desert_eagle")
	for i in 4: items.append("knife")
	var weapons_n := items.size()
	var ammo_types := ["sudden_death", "terminator", "terminator", "wasp", "wasp", "desert_eagle", "desert_eagle"]
	while items.size() < mini(spots.size(), 56):
		items.append("ammo_" + ammo_types[r.randi() % ammo_types.size()])
	for i in items.size():
		var t: String = items[i]
		var p: Vector3 = spots[i]
		var it := {"t": t}
		if t.begins_with("ammo_"): it.n = W.BOX[t.substr(5)]
		_add_loot(next_loot, it, p); next_loot += 1
		# Ogni arma da fuoco ha accanto una scatola di colpi.
		if i < weapons_n and W.DATA[t].mag > 0:
			_add_loot(next_loot, {"t": "ammo_" + t, "n": W.BOX[t]}, p + Vector3(0.55, 0, 0.3)); next_loot += 1

func _loot_mesh(t: String) -> Mesh:
	var key := "loot_" + t
	if Humanoid.cache.has(key): return Humanoid.cache[key]
	var m: Mesh
	if t.begins_with("ammo_"):
		var g = Geo.new()
		var c := Color(0.32, 0.38, 0.24)
		match t.substr(5):
			"sudden_death": c = Color(0.45, 0.30, 0.2)
			"wasp": c = Color(0.26, 0.32, 0.4)
			"desert_eagle": c = Color(0.4, 0.4, 0.42)
		g.at("plain", Vector3(0, 0.1, 0), Vector3(0.36, 0.2, 0.22), c)
		g.at("plain", Vector3(0, 0.205, 0), Vector3(0.37, 0.02, 0.06), Color(0.85, 0.75, 0.2))
		m = g.build(Mats.get_mat)
	else:
		m = Humanoid.gun_mesh(t)
	Humanoid.cache[key] = m
	return m

func _add_loot(id: int, it: Dictionary, p: Vector3) -> void:
	loot[id] = it.duplicate(); loot[id].p = p
	var n := MeshInstance3D.new(); n.mesh = _loot_mesh(it.t)
	if it.t.begins_with("ammo_"):
		n.position = p; n.rotation.y = float(id) * 1.7
	else:
		# Arma appoggiata a terra, di lato.
		n.position = p + Vector3(0, 0.05, 0); n.rotation = Vector3(0, float(id) * 1.3, PI / 2)
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; n.visibility_range_end = 70.0
	add_child(n); loot_nodes[id] = n

func _remove_loot(id: int) -> void:
	loot.erase(id)
	if loot_nodes.has(id): loot_nodes[id].queue_free(); loot_nodes.erase(id)

# ---------------- raccolta ----------------
func nearest_loot(pos: Vector3, who) -> int:
	var best := -1; var bd := 1.7
	for id in loot:
		var it: Dictionary = loot[id]
		if it.t.begins_with("ammo_"): continue
		var d: float = pos.distance_to(it.p)
		if absf(pos.y - it.p.y) > 1.2: continue
		if d < bd: bd = d; best = id
	return best

func auto_pick(p) -> void:
	for id in loot.keys():
		if not loot.has(id): continue
		var it: Dictionary = loot[id]
		if p.global_position.distance_to(it.p) > 1.3 or absf(p.global_position.y - it.p.y) > 1.0: continue
		var t: String = it.t
		if t.begins_with("ammo_"):
			var w := t.substr(5)
			if p.reserve.get(w, 0) < W.MAX_RESERVE[w]: request_pick(id)
		elif p.slots[W.DATA[t].slot] == "":
			request_pick(id)

var _pending := {}
func request_pick(id: int) -> void:
	if _pending.has(id) and Time.get_ticks_msec() - _pending[id] < 1500: return
	_pending[id] = Time.get_ticks_msec()
	if multiplayer.is_server(): _host_pick(1, id)
	else: _rpc_req_pick.rpc_id(1, id)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_pick(id: int) -> void:
	last_req_pick = id
	if multiplayer.is_server(): _host_pick(multiplayer.get_remote_sender_id(), id)

func _host_pick(peer: int, id: int) -> void:
	if not loot.has(id): return
	var it: Dictionary = loot[id].duplicate(); it.erase("p")
	_remove_loot(id)
	if net.online(): _rpc_loot_remove.rpc(id)
	if peer == multiplayer.get_unique_id(): player.receive(it)
	else: _rpc_receive.rpc_id(peer, it)

@rpc("authority", "call_remote", "reliable")
func _rpc_receive(it: Dictionary) -> void:
	if player and not player.dead: player.receive(it)

@rpc("authority", "call_remote", "reliable")
func _rpc_loot_remove(id: int) -> void:
	_remove_loot(id)

@rpc("authority", "call_remote", "reliable")
func _rpc_loot_add(id: int, it: Dictionary, p: Vector3) -> void:
	_add_loot(id, it, p)

func request_drop(it: Dictionary, p: Vector3) -> void:
	if multiplayer.is_server(): _host_drop(it, p)
	else: _rpc_req_drop.rpc_id(1, it, p)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_drop(it: Dictionary, p: Vector3) -> void:
	if multiplayer.is_server(): _host_drop(it, p)

func _host_drop(it: Dictionary, p: Vector3) -> void:
	var gy: float = world.ground_y(p.x, p.z)
	# Se si è dentro una casa, l'oggetto resta sul pavimento e non sotto il terreno.
	var hit := ray(p + Vector3(0, 1.0, 0), p + Vector3(0, -3.0, 0), 1)
	p.y = hit.position.y + 0.03 if not hit.is_empty() else gy + 0.03
	var id := next_loot; next_loot += 1
	var clean := {"t": it.t}
	for k in ["m", "r", "n"]:
		if it.has(k): clean[k] = it[k]
	_add_loot(id, clean, p)
	if net.online(): _rpc_loot_add.rpc(id, clean, p)

# Il bot non sa dove sono le armi: sceglie solo tra gli oggetti che vede da vicino.
func loot_for_bot(b) -> int:
	var best := -1; var bs := -1e9
	var taken := {}
	for o in bots:
		if o != b and o.loot_goal >= 0: taken[o.loot_goal] = true
	var eye: Vector3 = b.eye_pos()
	for id in loot:
		if taken.has(id): continue
		var it: Dictionary = loot[id]; var t: String = it.t
		var d: float = b.global_position.distance_to(it.p)
		if d > 18.0 or absf(it.p.y - b.global_position.y) > 1.8: continue
		var v := 0.0
		if t.begins_with("ammo_"):
			var w := t.substr(5)
			if b.slots.long == w or b.slots.pistol == w: v = 40.0 if b.reserve.get(w, 0) < W.BOX[w] else 5.0
			else: continue
		elif W.DATA[t].slot == "long": v = 100.0 if b.slots.long == "" else -1.0
		elif t == "desert_eagle": v = 70.0 if b.slots.pistol == "" else -1.0
		elif t == "knife": v = 30.0 if b.slots.knife == "" else -1.0
		if v <= 0.0: continue
		if d > 3.5 and not ray(eye, it.p + Vector3(0, 0.25, 0), 1).is_empty(): continue
		var score := v - d * 2.0
		if score > bs: bs = score; best = id
	return best

# Prossimo punto da perlustrare: l'interno di una casa non ancora visitata, la più vicina.
func explore_point(b):
	var best = null; var bd := 1e9
	for hi in world.houses.size():
		var pts: Array = world.houses[hi]["in"]
		for k in pts.size():
			var key: int = hi * 10 + k
			if b.visited.has(key): continue
			var p: Vector3 = pts[k]
			# Il piano di sopra si visita solo dopo il piano terra della stessa casa.
			if k > 0 and not b.visited.has(hi * 10): continue
			var d: float = b.global_position.distance_to(p) + (0.0 if k == 0 else -20.0)
			if d < bd: bd = d; best = [key, p]
	return best

func bot_pick(b, id: int) -> void:
	if not loot.has(id): return
	var it: Dictionary = loot[id]; var t: String = it.t
	if t.begins_with("ammo_"):
		var w := t.substr(5); b.reserve[w] = mini(b.reserve.get(w, 0) + int(it.get("n", 0)), W.MAX_RESERVE[w])
	else:
		var slot: String = W.DATA[t].slot
		if b.slots[slot] != "": return
		b.give_weapon(t, int(it.get("m", -1)), int(it.get("r", 0)) + (W.BOX[t] if W.BOX.has(t) else 0))
	_remove_loot(id)
	if net.online(): _rpc_loot_remove.rpc(id)

# ---------------- porte ----------------
func nearest_door(pos: Vector3):
	var best = null; var bd := 1.9
	for d in world.doors:
		var dd: float = d.center().distance_to(pos + Vector3(0, 1.0, 0))
		if dd < bd: bd = dd; best = d
	return best

func toggle_door(d) -> void:
	set_door(d.idx, not d.is_open)

func set_door(idx: int, open: bool) -> void:
	if multiplayer.is_server():
		_apply_door(idx, open)
		if net.online(): _rpc_door.rpc(idx, open)
	else: _rpc_req_door.rpc_id(1, idx, open)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_door(idx: int, open: bool) -> void:
	if multiplayer.is_server(): set_door(idx, open)

@rpc("authority", "call_remote", "reliable")
func _rpc_door(idx: int, open: bool) -> void:
	_apply_door(idx, open)

func _apply_door(idx: int, open: bool) -> void:
	var d = world.doors[idx]
	if d.is_open == open: return
	d.set_open(open)
	fx.play3d("door", d.center(), -6.0, randf_range(0.9, 1.1))

# ---------------- colpi e danni ----------------
func ray(a: Vector3, b: Vector3, mask: int, exclude := []) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b, mask)
	q.exclude = exclude
	return get_world_3d().direct_space_state.intersect_ray(q)

func humans() -> Array: return humans_list
func enemies() -> Array: return bots

func deal_damage(att: int, target: int, dmg: float, head: bool, from: Vector3) -> void:
	if not soldiers.has(target): return
	var t = soldiers[target]
	if t.dead: return
	if target < 0:
		if multiplayer.is_server(): _host_hit_bot(target, dmg, head, from, att)
		else: _rpc_hit_bot.rpc_id(1, target, dmg, head, from, att)
	else:
		if att > 0: return # niente fuoco amico
		if target == multiplayer.get_unique_id(): player.take_damage(dmg, head, from)
		else: _rpc_hurt.rpc_id(target, dmg, head, from)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_hit_bot(target: int, dmg: float, head: bool, from: Vector3, att: int) -> void:
	if multiplayer.is_server(): _host_hit_bot(target, dmg, head, from, att)

func _host_hit_bot(target: int, dmg: float, head: bool, from: Vector3, att: int) -> void:
	if not soldiers.has(target): return
	var b = soldiers[target]
	last_hit_by[target] = att
	b.take_damage(dmg, head, from, soldiers.get(att))

@rpc("authority", "call_remote", "reliable")
func _rpc_hurt(dmg: float, head: bool, from: Vector3) -> void:
	if player: player.take_damage(dmg, head, from)

func send_shot(sid: int, a: Vector3, b: Vector3, w: String) -> void:
	if sid < 0: _shot_fx(sid, a, b, w)
	if net.online(): _rpc_shot.rpc(sid, a, b, w)

@rpc("any_peer", "call_remote", "unreliable")
func _rpc_shot(sid: int, a: Vector3, b: Vector3, w: String) -> void:
	_shot_fx(sid, a, b, w)

func _shot_fx(sid: int, a: Vector3, b: Vector3, w: String) -> void:
	if soldiers.has(sid):
		var s = soldiers[sid]
		if s.model and s != player:
			if W.is_melee(w): s.model.melee()
			else: s.model.recoil()
	if W.is_melee(w):
		fx.play3d("swish", a, -4.0); return
	fx.tracer(a, b); fx.flash(a)
	var snd: String = W.DATA[w].sfx if sid > 0 else "enemy"
	if sid < 0 and w == "sudden_death": snd = "sniper"
	fx.play3d(snd, a, 2.0 if w == "sudden_death" else 0.0, randf_range(0.92, 1.08))
	if sid < 0 and player: hud.add_ping(a)

func noise(p: Vector3, loud: float, src = null) -> void:
	if not multiplayer.is_server():
		_rpc_noise.rpc_id(1, p, loud); return
	_host_noise(p, loud, src)

@rpc("any_peer", "call_remote", "unreliable")
func _rpc_noise(p: Vector3, loud: float) -> void:
	if multiplayer.is_server(): _host_noise(p, loud, null)

func _host_noise(p: Vector3, loud: float, src) -> void:
	for b in bots:
		if b == src or b.dead: continue
		if b.global_position.distance_to(p) < loud * 0.6: b.alert(p + Vector3(randf_range(-8, 8), 0, randf_range(-8, 8)), 10.0)

# ---------------- morti e fine partita ----------------
func on_bot_dead(b) -> void:
	var killer: int = last_hit_by.get(b.sid, 0)
	_bot_dead_fx(b.sid, killer)
	if net.online(): _rpc_bot_dead.rpc(b.sid, killer)
	# L'equipaggiamento del caduto resta a terra.
	var k := 0
	for slot in ["long", "pistol", "knife"]:
		var w: String = b.slots[slot]
		if w == "": continue
		var off := Vector3(cos(k * 2.1), 0, sin(k * 2.1)) * 0.8
		_host_drop({"t": w, "m": b.mag.get(w, 0), "r": 0}, b.global_position + off)
		if b.reserve.get(w, 0) > 0: _host_drop({"t": "ammo_" + w, "n": b.reserve[w]}, b.global_position + off * 1.6)
		k += 1
	_check_end()

@rpc("authority", "call_remote", "reliable")
func _rpc_bot_dead(sid: int, killer: int) -> void:
	if soldiers.has(sid):
		var b = soldiers[sid]
		if not b.dead: b.dead = true; b.collision_layer = 0; b.model.die()
	_bot_dead_fx(sid, killer)

func _bot_dead_fx(_sid: int, killer: int) -> void:
	if player and killer == player.sid:
		kills += 1; hud.kill_note()
	elif killer > 0:
		hud.message("Il compagno ha eliminato un nemico", 2.0)

func alive_bots() -> int:
	var n := 0
	for b in bots:
		if not b.dead: n += 1
	return n

func on_local_dead(p) -> void:
	if net.online(): _rpc_player_dead.rpc(p.sid)
	spectate = null
	for h in humans_list:
		if h != p and not h.dead: spectate = h
	if spectate != null: hud.message("Sei a terra. Guardi il tuo compagno.", 3.0)
	_check_end()

@rpc("any_peer", "call_remote", "reliable")
func _rpc_player_dead(sid: int) -> void:
	if soldiers.has(sid):
		var p = soldiers[sid]
		if not p.dead: p.dead = true; p.collision_layer = 0; p.model.die()
		if p != player: hud.message("Il compagno è caduto!", 2.5)
	_check_end()

func _check_end() -> void:
	if not multiplayer.is_server() or mode != PLAY: return
	var any_alive := false
	for h in humans_list:
		if not h.dead: any_alive = true
	if alive_bots() == 0: _finish(true)
	elif not any_alive: _finish(false)

func _finish(win: bool) -> void:
	if net.online(): _rpc_end.rpc(win)
	_end(win)

@rpc("authority", "call_remote", "reliable")
func _rpc_end(win: bool) -> void:
	_end(win)

func _end(win: bool) -> void:
	if mode != PLAY: return
	mode = END
	hud.show_end(win, kills, alive_bots(), match_t)

func restart() -> void:
	if coop:
		if multiplayer.is_server() and net.online(): host_start()
		elif not net.online():
			start_single()
	else: start_single()

func to_menu() -> void:
	if coop: net.stop(); coop = false
	_clear_match()
	paused = false; get_tree().paused = false
	mode = MENU
	menu_cam.make_current()
	hud.show_menu()

func toggle_pause(p: bool) -> void:
	if mode != PLAY: return
	paused = p
	if not net.online(): get_tree().paused = p
	hud.show_pause(p)

# ---------------- sincronizzazione ----------------
func send_player_state(p) -> void:
	if net.online(): _rpc_pstate.rpc(p.state_packet())

@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_pstate(pk: Array) -> void:
	var sid: int = pk[0]
	if soldiers.has(sid) and soldiers[sid] != player:
		soldiers[sid].apply_packet(pk)

@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_bots(arr: Array) -> void:
	for pk in arr:
		var sid: int = pk[0]
		if not soldiers.has(sid): continue
		var b = soldiers[sid]
		b.net_pos = pk[1]; b.net_yaw = pk[2]; b.net_stance = pk[3]; b.net_weapon = pk[4]; b.net_speed = pk[5]

func _physics_process(dt: float) -> void:
	if mode == PLAY:
		match_t += dt
		if multiplayer.is_server() and net.online():
			bots_send_t -= dt
			if bots_send_t <= 0.0:
				bots_send_t = 0.066
				var arr := []
				for b in bots:
					if not b.dead: arr.append(b.state_packet())
				_rpc_bots.rpc(arr)

func _process(dt: float) -> void:
	if mode == MENU or mode == LOBBY:
		menu_a += dt * 0.05
		var c := Vector3(0, 0, 0)
		menu_cam.global_position = c + Vector3(cos(menu_a) * 70.0, 32.0, sin(menu_a) * 70.0)
		menu_cam.look_at(c + Vector3(0, 2, 0))
