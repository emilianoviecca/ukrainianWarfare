extends Control
# Comandi touch, interfaccia di gioco, menu e sala d'attesa per la partita in Wi-Fi.
const W := preload("res://scripts/weapons.gd")
const Net := preload("res://scripts/net.gd")
var main
var font: Font; var bold: Font
var move_vec := Vector2.ZERO; var fire_held := false; var fire_press := false; var look_acc := Vector2.ZERO
var joy_touch := -1; var joy_origin := Vector2.ZERO; var joy_pos := Vector2.ZERO
var look_touch := -1; var fire_touch := -1; var fire2_touch := -1
var active := false
var msg := ""; var msg_t := 0.0
var hits := []; var pings := []; var hitmark_t := 0.0; var hitmark_head := false; var dmg_flash := 0.0; var kill_t := 0.0
var icons := {}
var buttons := {}
var menu_box: Control; var end_box: Control; var pause_box: Control; var lobby_box: Control
var btn_diff: Button; var btn_sens: Button; var btn_qual: Button
var lobby_msg: Label; var lobby_ip: Label; var lobby_list: VBoxContainer; var lobby_go: Button; var ip_edit: LineEdit; var join_row: Control
var lobby_host := false; var list_t := 0.0
const FG := Color(0.97, 0.97, 0.93)
const DIM := Color(0, 0, 0, 0.42)
const YEL := Color(1.0, 0.82, 0.12)
const BLU := Color(0.35, 0.62, 1.0)
const RED := Color(0.95, 0.20, 0.17)
const GRN := Color(0.45, 0.85, 0.45)

func build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	font = ThemeDB.fallback_font
	var fv := FontVariation.new(); fv.base_font = font; fv.variation_embolden = 0.7; bold = fv
	for n in ["fire", "reload", "aim"]:
		var ii := Image.new(); ii.load_png_from_buffer(FileAccess.get_file_as_bytes("res://assets/icon_%s.dat" % n)); ii.generate_mipmaps()
		icons[n] = ImageTexture.create_from_image(ii)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_build_menu()

# ---------------- stili ----------------
func _style(col: Color, border := Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new(); s.bg_color = col; s.border_color = border; s.set_border_width_all(2 if border.a > 0 else 0); s.set_corner_radius_all(10)
	s.content_margin_left = 22; s.content_margin_right = 22; s.content_margin_top = 10; s.content_margin_bottom = 10
	return s

func _button(text: String, cb: Callable, primary := false) -> Button:
	var b := Button.new(); b.text = text; b.custom_minimum_size = Vector2(0, 60)
	b.add_theme_font_size_override("font_size", 24)
	b.add_theme_font_override("font", bold if primary else font)
	var col := YEL if primary else Color(1, 1, 1, 0.13)
	var fg := Color(0.06, 0.08, 0.14) if primary else FG
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]: b.add_theme_color_override(c, fg)
	b.add_theme_color_override("font_disabled_color", Color(fg.r, fg.g, fg.b, 0.4))
	for st in ["normal", "hover", "focus"]:
		b.add_theme_stylebox_override(st, _style(col, Color(1, 1, 1, 0.32) if not primary else Color(0, 0, 0, 0)))
	b.add_theme_stylebox_override("pressed", _style(col.darkened(0.2)))
	b.add_theme_stylebox_override("disabled", _style(Color(col.r, col.g, col.b, col.a * 0.35)))
	b.pressed.connect(cb)
	return b

func _label(text: String, size_f: int, col := FG, is_bold := false) -> Label:
	var l := Label.new(); l.text = text; l.add_theme_font_size_override("font_size", size_f); l.add_theme_color_override("font_color", col)
	if is_bold: l.add_theme_font_override("font", bold)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _panel_host(left_align: bool, width := 660) -> VBoxContainer:
	var host := PanelContainer.new()
	var st := _style(Color(0.035, 0.05, 0.06, 0.9)); st.set_corner_radius_all(0); st.content_margin_left = 56; st.content_margin_right = 48; st.content_margin_top = 22; st.content_margin_bottom = 22
	host.add_theme_stylebox_override("panel", st)
	add_child(host)
	if left_align:
		host.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE); host.offset_right = width
	else:
		host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 8); host.add_child(v)
	if not left_align: v.alignment = BoxContainer.ALIGNMENT_CENTER
	return v

func _bar() -> Control:
	var h := HBoxContainer.new(); h.add_theme_constant_override("separation", 0)
	for c in [Color(0.5, 0.52, 0.55), Color(0.3, 0.4, 0.22)]:
		var r := ColorRect.new(); r.color = c; r.custom_minimum_size = Vector2(52, 7); h.add_child(r)
	return h

# ---------------- menu ----------------
func _build_menu() -> void:
	var v := _panel_host(true); menu_box = v.get_parent()
	v.add_child(_bar())
	v.add_child(_label("UKRAINIAN WARFARE", 42, FG, true))
	v.add_child(_label("Villaggio nel bosco · NATO contro Russia", 20, YEL))
	var desc := _label("Si parte disarmati: trova armi e munizioni nelle case e nel bosco ed elimina i 4 soldati nemici.", 19)
	desc.custom_minimum_size = Vector2(520, 0); v.add_child(desc)
	var gap := Control.new(); gap.size_flags_vertical = Control.SIZE_EXPAND_FILL; v.add_child(gap)
	var row := HBoxContainer.new(); row.add_theme_constant_override("separation", 8); v.add_child(row)
	btn_diff = _button("", _cycle_diff); btn_diff.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(btn_diff)
	btn_qual = _button("", func(): main.cycle_quality(); _refresh_menu()); btn_qual.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(btn_qual)
	btn_sens = _button("", _cycle_sens); v.add_child(btn_sens)
	v.add_child(_button("GIOCATORE SINGOLO", func(): main.start_single(), true))
	var row2 := HBoxContainer.new(); row2.add_theme_constant_override("separation", 8); v.add_child(row2)
	var bh := _button("Crea partita Wi-Fi", func(): main.host_lobby()); bh.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row2.add_child(bh)
	var bj := _button("Unisciti Wi-Fi", func(): main.join_lobby()); bj.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row2.add_child(bj)
	_refresh_menu()

func _refresh_menu() -> void:
	btn_diff.text = "Nemici: %s" % main.DIFF[main.difficulty].name
	btn_sens.text = "Sensibilità visuale: %s" % ["bassa", "media", "alta"][main.sensitivity]
	btn_qual.text = "Grafica: %s" % ["leggera", "media", "alta"][main.quality]

func _cycle_diff() -> void:
	main.difficulty = (main.difficulty + 1) % 3; main.save_settings(); _refresh_menu()

func _cycle_sens() -> void:
	main.sensitivity = (main.sensitivity + 1) % 3; main.save_settings(); _refresh_menu()

func show_menu() -> void:
	active = false; _reset_touches()
	for b in [end_box, pause_box, lobby_box]:
		if b: b.queue_free()
	end_box = null; pause_box = null; lobby_box = null
	menu_box.visible = true; _refresh_menu()

# ---------------- sala d'attesa Wi-Fi ----------------
func show_lobby(host: bool) -> void:
	lobby_host = host
	menu_box.visible = false
	if lobby_box: lobby_box.queue_free()
	var v := _panel_host(true, 760); lobby_box = v.get_parent()
	v.add_child(_bar())
	v.add_child(_label("PARTITA A DUE · STESSA RETE WI-FI", 32, FG, true))
	lobby_msg = _label("", 21, YEL); v.add_child(lobby_msg)
	lobby_ip = _label("", 20); v.add_child(lobby_ip)
	if host:
		lobby_msg.text = "In attesa del compagno…"
		var ip := Net.local_ip()
		lobby_ip.text = ("Il tuo indirizzo: %s\nIl compagno deve premere «Unisciti Wi-Fi» sul suo telefono." % ip) if ip != "" else "Non risulti collegato a una rete Wi-Fi."
	else:
		lobby_msg.text = "Cerco partite sulla rete…"
		lobby_ip.text = "Se non compare nulla, scrivi l'indirizzo mostrato sul telefono di chi ha creato la partita."
		lobby_list = VBoxContainer.new(); lobby_list.add_theme_constant_override("separation", 6); v.add_child(lobby_list)
		join_row = HBoxContainer.new(); join_row.add_theme_constant_override("separation", 8); v.add_child(join_row)
		ip_edit = LineEdit.new(); ip_edit.placeholder_text = "192.168.1.23"; ip_edit.custom_minimum_size = Vector2(300, 58)
		ip_edit.add_theme_font_size_override("font_size", 24); ip_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
		join_row.add_child(ip_edit)
		join_row.add_child(_button("Collegati", func(): if ip_edit.text.strip_edges() != "": main.join_ip(ip_edit.text.strip_edges())))
	var gap := Control.new(); gap.size_flags_vertical = Control.SIZE_EXPAND_FILL; v.add_child(gap)
	if host:
		lobby_go = _button("COMBATTI", func(): main.host_start(), true); lobby_go.disabled = true; v.add_child(lobby_go)
	v.add_child(_button("Indietro", func(): main.leave_lobby()))

func lobby_message(t: String) -> void:
	if lobby_msg: lobby_msg.text = t
	else: message(t, 3.0)

func lobby_ready(ok: bool) -> void:
	if lobby_go: lobby_go.disabled = not ok

func _refresh_found() -> void:
	if lobby_list == null or not is_instance_valid(lobby_list): return
	for c in lobby_list.get_children(): c.queue_free()
	for ip in main.net.found.keys():
		lobby_list.add_child(_button("Partita trovata: %s · Entra" % ip, func(): main.join_ip(ip), true))

# ---------------- stati di gioco ----------------
func set_mode(_m: int) -> void:
	menu_box.visible = false; active = true; mouse_filter = Control.MOUSE_FILTER_IGNORE
	for b in [end_box, pause_box, lobby_box]:
		if b: b.queue_free()
	end_box = null; pause_box = null; lobby_box = null
	hits.clear(); pings.clear(); msg_t = 0.0

func show_pause(p: bool) -> void:
	if pause_box == null:
		var v := _panel_host(false); pause_box = v.get_parent()
		var st: StyleBoxFlat = pause_box.get_theme_stylebox("panel").duplicate(); st.bg_color = Color(0.03, 0.04, 0.06, 0.78); st.content_margin_left = 360; st.content_margin_right = 360; pause_box.add_theme_stylebox_override("panel", st)
		var t := _label("PAUSA" if not main.net.online() else "MENU (la partita continua)", 40, FG, true); t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; v.add_child(t)
		v.add_child(_button("RIPRENDI", func(): main.toggle_pause(false), true))
		if not main.coop: v.add_child(_button("Ricomincia", func(): main.restart()))
		v.add_child(_button("Esci al menu", func(): main.to_menu()))
	pause_box.visible = p; active = not p
	_reset_touches()

func _reset_touches() -> void:
	joy_touch = -1; look_touch = -1; fire_touch = -1; fire2_touch = -1; move_vec = Vector2.ZERO; fire_held = false; fire_press = false

func show_end(win: bool, kills: int, left: int, t: float) -> void:
	active = false; _reset_touches()
	if pause_box: pause_box.queue_free(); pause_box = null
	var v := _panel_host(false); end_box = v.get_parent()
	var st: StyleBoxFlat = end_box.get_theme_stylebox("panel").duplicate(); st.bg_color = Color(0.02, 0.03, 0.05, 0.72); st.content_margin_left = 300; st.content_margin_right = 300; end_box.add_theme_stylebox_override("panel", st)
	var c := CenterContainer.new(); c.add_child(_bar()); v.add_child(c)
	var title := _label("VITTORIA" if win else "ELIMINATI", 56, YEL if win else FG, true); title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; v.add_child(title)
	var sub := "Tutti i soldati russi sono stati eliminati." if win else ("Restavano %d nemici." % left)
	var s := _label(sub, 23); s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; v.add_child(s)
	var st2 := _label("Le tue eliminazioni: %d   ·   Tempo: %d:%02d" % [kills, int(t) / 60, int(t) % 60], 23); st2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; v.add_child(st2)
	var g := Control.new(); g.custom_minimum_size = Vector2(0, 14); v.add_child(g)
	if not main.coop or main.multiplayer.is_server():
		v.add_child(_button("RIGIOCA", func(): main.restart(), true))
	else:
		var wl := _label("L'ospite può avviare una nuova partita.", 20, YEL); wl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; v.add_child(wl)
	v.add_child(_button("Menu principale", func(): main.to_menu()))

func message(t: String, secs: float) -> void:
	msg = t; msg_t = secs
func add_hit(from: Vector3) -> void:
	hits.append({"p": from, "t": 1.3}); dmg_flash = min(dmg_flash + 0.45, 1.0)
func add_ping(p: Vector3) -> void:
	for e in pings:
		if e.p.distance_squared_to(p) < 16.0:
			e.t = 2.0; return
	if pings.size() < 8: pings.append({"p": p, "t": 2.0})
func show_hitmarker(head: bool) -> void:
	hitmark_t = 0.22; hitmark_head = head
func kill_note() -> void:
	kill_t = 1.6
func take_look() -> Vector2:
	var v := look_acc; look_acc = Vector2.ZERO; return v
func take_fire_press() -> bool:
	var v := fire_press; fire_press = false; return v

# ---------------- comandi (coordinate dello schermo) ----------------
func _layout() -> void:
	var s := get_viewport_rect().size
	var F := Vector2(s.x - 150, s.y - 165)
	buttons = {
		"fire": {"p": F, "r": 84.0},
		"fire2": {"p": Vector2(96, s.y - 330), "r": 52.0},
		"aim": {"p": F + Vector2(-165, 72), "r": 52.0},
		"reload": {"p": F + Vector2(-172, -72), "r": 46.0},
		"jump": {"p": F + Vector2(62, -186), "r": 46.0},
		"crouch": {"p": F + Vector2(-58, -200), "r": 44.0},
		"prone": {"p": F + Vector2(-178, -200), "r": 44.0},
		"pause": {"p": Vector2(s.x - 48, 120), "r": 30.0},
	}
	var x0 := s.x / 2 - 255.0
	for i in 3:
		buttons["s_" + W.SLOTS[i]] = {"p": Vector2(x0 + 85 + i * 170.0, s.y - 46), "r": 40.0, "wide": 80.0}
	var pl = main.player
	var y := s.y * 0.5 + 40
	if pl and pl.near_loot != null and pl.near_loot >= 0 and main.loot.has(pl.near_loot):
		buttons["pick"] = {"p": Vector2(s.x - 470, y), "r": 30.0, "wide": 130.0}; y += 78
	if pl and pl.near_door != null:
		buttons["door"] = {"p": Vector2(s.x - 470, y), "r": 30.0, "wide": 130.0}

func _hit_button(p: Vector2) -> String:
	for k in buttons:
		var b = buttons[k]
		if b.has("wide"):
			if absf(p.x - b.p.x) < b.wide and absf(p.y - b.p.y) < 34.0: return k
		elif p.distance_to(b.p) < b.r + 12.0:
			return k
	return ""

func _input(event: InputEvent) -> void:
	if not active or main.mode != main.PLAY: return
	if event is InputEventScreenTouch:
		_touch(event.index, event.position, event.pressed); get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position, event.relative); get_viewport().set_input_as_handled()

func _touch(i: int, p: Vector2, pressed: bool) -> void:
	var pl = main.player
	if pressed:
		_layout()
		var k := _hit_button(p)
		if pl and not pl.dead:
			match k:
				"fire": fire_touch = i; fire_held = true; fire_press = true; return
				"fire2": fire2_touch = i; fire_held = true; fire_press = true; return
				"aim": pl.toggle_aim(); return
				"reload": pl.reload(); return
				"jump": pl.jump(); return
				"crouch": pl.toggle_crouch(); return
				"prone": pl.toggle_prone(); return
				"pick":
					if pl.near_loot != null and pl.near_loot >= 0: main.request_pick(pl.near_loot)
					return
				"door":
					if pl.near_door != null: main.toggle_door(pl.near_door)
					return
			if k.begins_with("s_"):
				pl.select(k.substr(2)); return
		if k == "pause": main.toggle_pause(true); return
		if p.x < get_viewport_rect().size.x * 0.42 and joy_touch < 0:
			joy_touch = i; joy_origin = p; joy_pos = p; move_vec = Vector2.ZERO
		elif look_touch < 0:
			look_touch = i
	else:
		if i == joy_touch: joy_touch = -1; move_vec = Vector2.ZERO
		if i == look_touch: look_touch = -1
		if i == fire_touch: fire_touch = -1
		if i == fire2_touch: fire2_touch = -1
		fire_held = fire_touch >= 0 or fire2_touch >= 0

func _drag(i: int, p: Vector2, rel: Vector2) -> void:
	if i == joy_touch:
		joy_pos = p
		var d := p - joy_origin
		move_vec = (d / 74.0).limit_length(1.0)
		if d.length() > 94.0: joy_origin = p - d.normalized() * 94.0
	elif i == look_touch or i == fire_touch or i == fire2_touch:
		look_acc += rel

func _process(dt: float) -> void:
	msg_t -= dt; hitmark_t -= dt; kill_t -= dt
	dmg_flash = max(dmg_flash - dt * 1.1, 0.0)
	for arr in [hits, pings]:
		for j in range(arr.size() - 1, -1, -1):
			arr[j].t -= dt
			if arr[j].t <= 0.0: arr.remove_at(j)
	if lobby_box and not lobby_host:
		list_t -= dt
		if list_t <= 0.0:
			list_t = 1.0; _refresh_found()
	queue_redraw()

# ---------------- disegno ----------------
func _txt(p: Vector2, t: String, s: int, c := FG, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0, f: Font = null) -> void:
	var ff: Font = f if f != null else bold
	draw_string_outline(ff, p, t, align, w, s, 5, Color(0, 0, 0, 0.75))
	draw_string(ff, p, t, align, w, s, c)

func _ctr(p: Vector2, t: String, s: int, c := FG) -> void:
	_txt(p - Vector2(600, -s * 0.34), t, s, c, HORIZONTAL_ALIGNMENT_CENTER, 1200.0)

func _btn(k: String, label: String, on := false, col := FG) -> void:
	if not buttons.has(k): return
	var b = buttons[k]
	draw_circle(b.p, b.r, Color(YEL.r, YEL.g, YEL.b, 0.55) if on else DIM)
	draw_arc(b.p, b.r, 0, TAU, 40, Color(1, 1, 1, 0.55), 2.5, true)
	_ctr(b.p, label, 16 if label.length() > 5 else 19, col)

func _icon_btn(k: String, ic: String, on: bool, label := "") -> void:
	var b = buttons[k]
	draw_circle(b.p, b.r, Color(0.05, 0.06, 0.07, 0.5))
	if on: draw_circle(b.p, b.r, Color(YEL.r, YEL.g, YEL.b, 0.34))
	var d: float = b.r * 2.0 - 4.0
	draw_texture_rect(icons[ic], Rect2(b.p - Vector2(d, d) * 0.5, Vector2(d, d)), false, YEL if on and ic == "aim" else Color.WHITE)
	if label != "": _ctr(b.p, label, 19)

func _wide_btn(k: String, label: String, col: Color) -> void:
	if not buttons.has(k): return
	var b = buttons[k]
	var r := Rect2(b.p - Vector2(b.wide, 32), Vector2(b.wide * 2, 64))
	draw_rect(r, Color(0.02, 0.03, 0.04, 0.72)); draw_rect(r, col, false, 3.0)
	draw_string(bold, r.position + Vector2(0, 41), label, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 21, col)

func _draw() -> void:
	if main == null or main.mode == main.MENU or main.mode == main.LOBBY or main.player == null: return
	var s := get_viewport_rect().size
	_layout()
	var pl = main.player
	if pl.scoped() and pl.cam.fov < 40.0: _scope(s, pl)
	_mates(s, pl)
	if main.mode == main.PLAY and not pl.dead:
		_crosshair(s, pl)
		_controls(s, pl)
	elif main.mode == main.PLAY:
		_btn("pause", "II")
	_status(s, pl)
	_minimap(pl)
	_compass(s, pl)
	if dmg_flash > 0.0: _vignette(s, Color(0.7, 0.03, 0.02, dmg_flash * 0.45))
	for h in hits: _hit_arc(s, pl, h)
	if msg_t > 0.0:
		_ctr(Vector2(s.x / 2, 150), msg, 24, Color(FG.r, FG.g, FG.b, clampf(msg_t * 2.0, 0, 1)))
	if kill_t > 0.0:
		_ctr(Vector2(s.x / 2, s.y * 0.36), "NEMICO ELIMINATO", 26, Color(YEL.r, YEL.g, YEL.b, clampf(kill_t * 2.0, 0, 1)))

func _scope(s: Vector2, pl) -> void:
	var c := s / 2; var r := s.y * 0.46
	if pl.zoom() >= 6.0:
		draw_rect(Rect2(0, 0, c.x - r, s.y), Color.BLACK); draw_rect(Rect2(c.x + r, 0, c.x - r + 2, s.y), Color.BLACK)
		draw_arc(c, r + 90, 0, TAU, 72, Color.BLACK, 182, false)
		draw_arc(c, r, 0, TAU, 72, Color(0.2, 0.2, 0.2), 3, true)
	else:
		# Mirino olografico 2x: alone scuro ai bordi e anello.
		var rr := s.y * 0.42
		draw_arc(c, rr + 260, 0, TAU, 72, Color(0, 0, 0, 0.55), 520, false)
		draw_arc(c, rr, 0, TAU, 72, Color(0.1, 0.1, 0.1, 0.9), 8, true)

func _crosshair(s: Vector2, pl) -> void:
	var c := s / 2
	var col := RED if pl.on_target else Color(1, 1, 1, 0.92)
	if pl.scoped() and pl.zoom() >= 6.0:
		var r := s.y * 0.46
		draw_line(c - Vector2(r, 0), c - Vector2(7, 0), Color(0, 0, 0, 0.9), 1.5); draw_line(c + Vector2(7, 0), c + Vector2(r, 0), Color(0, 0, 0, 0.9), 1.5)
		draw_line(c + Vector2(0, 7), c + Vector2(0, r), Color(0, 0, 0, 0.9), 1.5); draw_circle(c, 1.6, col)
		for i in range(1, 5): draw_line(c + Vector2(-5, 26 * i), c + Vector2(5, 26 * i), Color(0, 0, 0, 0.9), 1.5)
	elif pl.scoped():
		draw_arc(c, 9, 0, TAU, 24, Color(1, 0.2, 0.15, 0.95), 2.0, true); draw_circle(c, 2.2, Color(1, 0.2, 0.15))
	else:
		var gap := 7.0 if pl.aiming else 12.0 + clampf(pl.speed_now, 0, 6) * 1.5
		if W.is_melee(pl.weapon()): gap = 5.0
		for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			draw_line(c + d * gap, c + d * (gap + 10), Color(0, 0, 0, 0.5), 4.0); draw_line(c + d * gap, c + d * (gap + 10), col, 2.0)
		draw_circle(c, 1.7, col)
	if hitmark_t > 0.0:
		var hc := RED if hitmark_head else FG
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_line(c + d * 11, c + d * 22, hc, 3.0)

func _controls(s: Vector2, pl) -> void:
	var o: Vector2 = joy_origin if joy_touch >= 0 else Vector2(180, s.y - 160)
	draw_circle(o, 92, Color(0, 0, 0, 0.22)); draw_arc(o, 92, 0, TAU, 48, Color(1, 1, 1, 0.4), 2.5, true)
	var k: Vector2 = joy_pos if joy_touch >= 0 else o
	k = o + (k - o).limit_length(74.0)
	draw_circle(k, 38, Color(1, 1, 1, 0.42))
	if joy_touch < 0: _txt(o + Vector2(-90, 124), "muoviti", 17, Color(1, 1, 1, 0.75), HORIZONTAL_ALIGNMENT_CENTER, 180.0)
	_icon_btn("fire", "fire", fire_held)
	_icon_btn("fire2", "fire", fire_held)
	var aim_lbl := "%dx" % int(pl.zoom()) if not W.is_melee(pl.weapon()) else ""
	_icon_btn("aim", "aim", pl.aiming, aim_lbl)
	_icon_btn("reload", "reload", pl.reload_t > 0.0)
	_btn("jump", "SALTA")
	_btn("crouch", "GIÙ", pl.stance == 1)
	_btn("prone", "TERRA", pl.stance == 2)
	_btn("pause", "II")
	for i in 3:
		var slot: String = W.SLOTS[i]
		var b = buttons["s_" + slot]; var w: String = pl.slots[slot]
		if slot == "knife" and w == "": w = "fists"
		var sel: bool = pl.cur == slot
		var r := Rect2(b.p - Vector2(80, 36), Vector2(160, 72))
		draw_rect(r, Color(YEL.r, YEL.g, YEL.b, 0.92) if sel else Color(0, 0, 0, 0.5))
		if not sel: draw_rect(r, Color(1, 1, 1, 0.42 if w != "" else 0.18), false, 2.0)
		var tc: Color = Color(0.05, 0.06, 0.1) if sel else (FG if w != "" else Color(1, 1, 1, 0.4))
		var name_s: String = W.DATA[w].name if w != "" else ["Arma lunga", "Pistola", ""][i]
		draw_string(bold, r.position + Vector2(0, 27), name_s, HORIZONTAL_ALIGNMENT_CENTER, 160, 18, tc)
		var sub := ""
		if w != "" and W.DATA[w].mag > 0: sub = "%d / %d" % [pl.mag.get(w, 0), pl.reserve.get(w, 0)]
		elif w == "": sub = "vuoto"
		elif w == "knife": sub = "corpo a corpo"
		else: sub = "a mani nude"
		draw_string(bold if w != "" and W.DATA[w].mag > 0 else font, r.position + Vector2(0, 58), sub, HORIZONTAL_ALIGNMENT_CENTER, 160, 20 if w != "" and W.DATA[w].mag > 0 else 15, tc)
	if buttons.has("pick") and main.loot.has(pl.near_loot):
		var t: String = main.loot[pl.near_loot].t
		var slot2: String = W.DATA[t].slot
		var verb := "SCAMBIA" if pl.slots[slot2] != "" else "RACCOGLI"
		_wide_btn("pick", "%s: %s" % [verb, W.DATA[t].name], YEL)
	if buttons.has("door"):
		_wide_btn("door", "CHIUDI PORTA" if pl.near_door.is_open else "APRI PORTA", FG)

func _status(s: Vector2, pl) -> void:
	var bw := 470.0; var x := s.x / 2 - bw / 2; var y := s.y - 112.0
	draw_rect(Rect2(x - 2, y - 2, bw + 4, 16), Color(0, 0, 0, 0.6))
	var hp_c := FG if pl.hp > 45 else (YEL if pl.hp > 22 else RED)
	draw_rect(Rect2(x, y, bw * clampf(pl.hp, 0, 100) / 100.0, 12), hp_c)
	draw_rect(Rect2(x - 2, y - 13, bw + 4, 9), Color(0, 0, 0, 0.6))
	draw_rect(Rect2(x, y - 11.5, bw * clampf(pl.armor, 0, 100) / 100.0, 6), BLU)
	_txt(Vector2(x - 118, y + 12), "Vita %d" % int(ceil(pl.hp)), 17, hp_c, HORIZONTAL_ALIGNMENT_RIGHT, 110.0)
	_txt(Vector2(x + bw + 8, y + 1), "Armatura %d" % int(ceil(pl.armor)), 16, BLU if pl.armor > 0 else Color(1, 1, 1, 0.5))
	if pl.reload_t > 0.0:
		var prog: float = 1.0 - pl.reload_t / float(W.DATA[pl.weapon()].reload)
		var c := s / 2 + Vector2(0, 66)
		draw_arc(c, 24, -PI / 2, -PI / 2 + TAU * prog, 40, YEL, 6.0, true)
		_ctr(c + Vector2(0, 46), "Ricarica", 19)
	_txt(Vector2(s.x - 330, 56), "Nemici %d" % main.alive_bots(), 30, FG, HORIZONTAL_ALIGNMENT_RIGHT, 250.0)
	_txt(Vector2(s.x - 330, 86), "Eliminati %d" % main.kills, 21, YEL, HORIZONTAL_ALIGNMENT_RIGHT, 250.0)
	var st_names := ["in piedi", "in ginocchio", "a terra"]
	_txt(Vector2(s.x / 2 - 200, y - 22), st_names[pl.stance] + ("  ·  in acqua" if main.world.in_water(pl.global_position) else ""), 15, Color(1, 1, 1, 0.7), HORIZONTAL_ALIGNMENT_CENTER, 400.0)

func _mates(s: Vector2, pl) -> void:
	for h in main.humans():
		if h == pl: continue
		var p: Vector3 = h.global_position + Vector3(0, 2.15 if h.stance == 0 else (1.6 if h.stance == 1 else 0.9), 0)
		if pl.cam.is_position_behind(p): continue
		var q: Vector2 = pl.cam.unproject_position(p)
		if q.x < 0 or q.y < 0 or q.x > s.x or q.y > s.y: continue
		var d: float = pl.global_position.distance_to(h.global_position)
		var col := RED if h.dead else GRN
		draw_colored_polygon(PackedVector2Array([q + Vector2(-9, -14), q + Vector2(9, -14), q]), col)
		_txt(q + Vector2(-80, -22), "COMPAGNO %dm" % int(d), 15, col, HORIZONTAL_ALIGNMENT_CENTER, 160.0)
		if not h.dead:
			draw_rect(Rect2(q.x - 30, q.y - 50, 60, 5), Color(0, 0, 0, 0.6)); draw_rect(Rect2(q.x - 30, q.y - 50, 60 * h.hp / 100.0, 5), col)

func _w2m(p: Vector2, r: Rect2) -> Vector2:
	var H: float = main.world.EDGE
	return r.position + (p + Vector2(H, H)) / (2 * H) * r.size

func _minimap(pl) -> void:
	var r := Rect2(30, 18, 190, 190)
	draw_rect(r, Color(0.16, 0.22, 0.13, 0.85))
	draw_circle(_w2m(Vector2.ZERO, r), 62.0 / (2 * main.world.EDGE) * r.size.x, Color(0.30, 0.36, 0.22, 0.9))
	for road in main.world.ROADS:
		var pts := PackedVector2Array()
		for q in road: pts.append(_w2m(q, r).clamp(r.position, r.end))
		draw_polyline(pts, Color(0.62, 0.52, 0.38, 0.95), 3.0, true)
	for cn in main.world.CANALS:
		var pts := PackedVector2Array()
		for q in cn: pts.append(_w2m(q, r).clamp(r.position, r.end))
		draw_polyline(pts, Color(0.3, 0.55, 0.75, 0.95), 3.5, true)
	for h in main.world.houses:
		var poly := PackedVector2Array()
		for q in h.poly: poly.append(_w2m(q, r))
		draw_colored_polygon(poly, Color(0.72, 0.42, 0.32) if h.floors > 1 else Color(0.82, 0.62, 0.5))
	for e in pings:
		var q := _w2m(Vector2(e.p.x, e.p.z), r)
		if r.has_point(q): draw_circle(q, 3.4, Color(RED.r, RED.g, RED.b, clampf(e.t, 0, 1)))
	for h in main.humans():
		if h == pl: continue
		var q := _w2m(Vector2(h.global_position.x, h.global_position.z), r)
		draw_circle(q, 5.0, RED if h.dead else GRN); draw_arc(q, 5.0, 0, TAU, 12, Color.BLACK, 1.2, true)
	draw_rect(r, Color(1, 1, 1, 0.7), false, 2.0)
	var pp := _w2m(Vector2(pl.global_position.x, pl.global_position.z), r)
	var d := Vector2(-sin(pl.yaw), -cos(pl.yaw)); var n := Vector2(-d.y, d.x)
	draw_colored_polygon(PackedVector2Array([pp + d * 9, pp - d * 5 + n * 5.5, pp - d * 5 - n * 5.5]), YEL)
	draw_polyline(PackedVector2Array([pp + d * 9, pp - d * 5 + n * 5.5, pp - d * 5 - n * 5.5, pp + d * 9]), Color.BLACK, 1.2, true)

func _compass(s: Vector2, pl) -> void:
	var cx := s.x / 2; var y := 48.0; var hw := 245.0
	draw_rect(Rect2(cx - hw, y - 30, hw * 2, 38), Color(0, 0, 0, 0.3))
	var head := fposmod(rad_to_deg(-pl.yaw), 360.0)
	var names := {0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SO", 270: "O", 315: "NO"}
	for deg in range(0, 360, 15):
		var rel := fposmod(deg - head + 180.0, 360.0) - 180.0
		if absf(rel) > 60: continue
		var x: float = cx + rel / 60.0 * hw
		if names.has(deg):
			var big: bool = deg % 90 == 0
			draw_string(bold, Vector2(x - 40, y - 8), names[deg], HORIZONTAL_ALIGNMENT_CENTER, 80, 21 if big else 16, YEL if deg == 0 else FG)
		else:
			draw_line(Vector2(x, y - 2), Vector2(x, y + 5), Color(1, 1, 1, 0.7), 2.0)
	draw_colored_polygon(PackedVector2Array([Vector2(cx, y + 2), Vector2(cx - 7, y + 15), Vector2(cx + 7, y + 15)]), YEL)

func _vignette(s: Vector2, c: Color) -> void:
	var t := 90.0; var clear := Color(c.r, c.g, c.b, 0.0)
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(s.x, 0), Vector2(s.x, t), Vector2(0, t)]), PackedColorArray([c, c, clear, clear]))
	draw_polygon(PackedVector2Array([Vector2(0, s.y), Vector2(s.x, s.y), Vector2(s.x, s.y - t), Vector2(0, s.y - t)]), PackedColorArray([c, c, clear, clear]))
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(0, s.y), Vector2(t * 1.5, s.y), Vector2(t * 1.5, 0)]), PackedColorArray([c, c, clear, clear]))
	draw_polygon(PackedVector2Array([Vector2(s.x, 0), Vector2(s.x, s.y), Vector2(s.x - t * 1.5, s.y), Vector2(s.x - t * 1.5, 0)]), PackedColorArray([c, c, clear, clear]))

func _hit_arc(s: Vector2, pl, h) -> void:
	var to: Vector3 = h.p - pl.global_position
	var world_a := atan2(to.x, to.z)
	var rel: float = world_a - (pl.yaw + PI)
	var c := s / 2; var a: float = -PI / 2 - rel
	var col := Color(RED.r, RED.g, RED.b, clampf(h.t, 0.0, 0.9))
	draw_arc(c, 152, a - 0.33, a + 0.33, 20, col, 11.0, true)
