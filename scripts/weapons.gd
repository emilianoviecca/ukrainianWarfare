extends RefCounted
# Armi del gioco. slot: "long" (arma lunga), "pistol" (arma personale), "knife" (corpo a corpo).
# dmg = danno al corpo; head = moltiplicatore alla testa; zoom = ingrandimento del mirino.
const DATA := {
	"sudden_death": {"name": "Sudden Death", "slot": "long", "dmg": 88.0, "head": 2.6, "rpm": 42.0, "auto": false, "mag": 8,
		"reload": 3.2, "spread": 3.0, "ads_spread": 0.04, "range": 650.0, "zoom": 6.0, "noise": 260.0, "kick": 0.06, "sfx": "sniper", "ammo": 8},
	"terminator": {"name": "Terminator", "slot": "long", "dmg": 27.0, "head": 2.0, "rpm": 600.0, "auto": true, "mag": 40,
		"reload": 3.0, "spread": 2.2, "ads_spread": 0.55, "range": 320.0, "zoom": 2.0, "noise": 180.0, "kick": 0.014, "sfx": "terminator", "ammo": 40},
	"wasp": {"name": "Wasp", "slot": "long", "dmg": 17.0, "head": 2.0, "rpm": 880.0, "auto": true, "mag": 60,
		"reload": 2.4, "spread": 2.6, "ads_spread": 0.8, "range": 180.0, "zoom": 2.0, "noise": 120.0, "kick": 0.008, "sfx": "wasp", "ammo": 60},
	"desert_eagle": {"name": "Desert Eagle", "slot": "pistol", "dmg": 31.0, "head": 2.0, "rpm": 200.0, "auto": false, "mag": 12,
		"reload": 1.9, "spread": 2.0, "ads_spread": 0.6, "range": 110.0, "zoom": 1.0, "noise": 140.0, "kick": 0.035, "sfx": "deagle", "ammo": 12},
	"knife": {"name": "Coltello", "slot": "knife", "dmg": 55.0, "head": 1.8, "rpm": 85.0, "auto": false, "mag": 0,
		"reload": 0.0, "spread": 0.0, "ads_spread": 0.0, "range": 1.9, "zoom": 1.0, "noise": 6.0, "kick": 0.0, "sfx": "swish", "ammo": 0},
	"fists": {"name": "Pugni", "slot": "knife", "dmg": 9.0, "head": 1.5, "rpm": 110.0, "auto": false, "mag": 0,
		"reload": 0.0, "spread": 0.0, "ads_spread": 0.0, "range": 1.5, "zoom": 1.0, "noise": 4.0, "kick": 0.0, "sfx": "swish", "ammo": 0},
}
const LONG := ["sudden_death", "terminator", "wasp"]
const SLOTS := ["long", "pistol", "knife"]
# Quante munizioni contiene una scatola trovata a terra, per arma.
const BOX := {"sudden_death": 8, "terminator": 40, "wasp": 60, "desert_eagle": 12}
const MAX_RESERVE := {"sudden_death": 32, "terminator": 160, "wasp": 240, "desert_eagle": 48}
# Armatura: quota del danno al corpo assorbita finché ne resta.
const ARMOR_ABSORB := 0.6

static func is_melee(w: String) -> bool:
	return w == "knife" or w == "fists"

static func label(t: String) -> String:
	if t.begins_with("ammo_"): return "Munizioni %s" % DATA[t.substr(5)].name
	return DATA[t].name if DATA.has(t) else t
