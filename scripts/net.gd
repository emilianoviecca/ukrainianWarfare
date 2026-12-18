extends Node
# Partita a due sulla stessa rete Wi-Fi: un telefono ospita, l'altro lo trova da solo.
const GAME_PORT := 47810
const DISC_PORT := 47811
const MAGIC := "UWAR1"
var hosting := false; var searching := false
var bcast: PacketPeerUDP; var listen: PacketPeerUDP
var found := {} # ip -> secondi dall'ultimo annuncio
var bcast_t := 0.0

static func local_ip() -> String:
	var best := ""
	for a in IP.get_local_addresses():
		if a.contains(":"): continue
		if a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172."):
			if best == "" or a.begins_with("192.168."): best = a
	return best

func host() -> int:
	stop()
	var peer := ENetMultiplayerPeer.new()
	# Solo IPv4: le reti di casa usano indirizzi 192.168.x.x e alcuni sistemi non hanno IPv6.
	peer.set_bind_ip("0.0.0.0")
	var err := peer.create_server(GAME_PORT, 1)
	if err != OK: return err
	multiplayer.multiplayer_peer = peer
	bcast = PacketPeerUDP.new(); bcast.set_broadcast_enabled(true)
	hosting = true; bcast_t = 0.0
	return OK

func search() -> void:
	stop()
	listen = PacketPeerUDP.new()
	if listen.bind(DISC_PORT, "*") != OK:
		listen = null
	found.clear(); searching = true

func join(ip: String) -> int:
	searching = false
	if listen: listen.close(); listen = null
	var peer := ENetMultiplayerPeer.new()
	# Porta locale esplicita: così il socket usa IPv4 anche dove IPv6 manca.
	peer.set_bind_ip("0.0.0.0")
	var err := peer.create_client(ip, GAME_PORT, 0, 0, 0, 47830 + randi() % 100)
	if err != OK: return err
	multiplayer.multiplayer_peer = peer
	return OK

func stop() -> void:
	hosting = false; searching = false
	if bcast: bcast.close(); bcast = null
	if listen: listen.close(); listen = null
	if multiplayer.multiplayer_peer and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()

func online() -> bool:
	return multiplayer.multiplayer_peer != null and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer and multiplayer.get_peers().size() > 0

func _process(dt: float) -> void:
	if hosting and bcast:
		bcast_t -= dt
		if bcast_t <= 0.0:
			bcast_t = 1.0
			var msg := ("%s|%s" % [MAGIC, OS.get_model_name()]).to_utf8_buffer()
			# Annuncio sia all'indirizzo generale sia a quello della sottorete: alcuni router filtrano il primo.
			var targets := ["255.255.255.255"]
			var ip := local_ip()
			if ip != "":
				var p := ip.split(".")
				targets.append("%s.%s.%s.255" % [p[0], p[1], p[2]])
			for t in targets:
				bcast.set_dest_address(t, DISC_PORT); bcast.put_packet(msg)
	if searching and listen:
		while listen.get_available_packet_count() > 0:
			var pkt := listen.get_packet().get_string_from_utf8()
			var ip := listen.get_packet_ip()
			if pkt.begins_with(MAGIC) and ip != "": found[ip] = 0.0
		for k in found.keys():
			found[k] += dt
			if found[k] > 4.0: found.erase(k)
