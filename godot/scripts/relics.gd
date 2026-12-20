extends RefCounted
## Relics (Bùa): bought once, kept for the whole run, work on their own (no die face needed).
## Common ones can turn up in the Shop (one stall at most per stock) and at the Mystery Merchant;
## rare ones only at the Mystery Merchant (shown, or hidden in a Mystery Box).
## Rules live in main.gd: relic_add() (flat face bonus), _mult() (Star Lantern), _begin_fight()
## (Conical Hat, Bronze Drum), _win() (Piggy Bank, Rice Cooker), _last_stand() (Silver Bangle).
## Icons: assets/icons/relics/<key>.svg. Numbers not balanced yet ("cân bằng sau").

const RELICS := {
	"nonla": {"n": "Conical Hat", "vn": "Nón lá", "price": 20, "rare": false,
		"d": "Start every fight with %d block"},
	"noicom": {"n": "Rice Cooker", "vn": "Nồi cơm điện", "price": 20, "rare": false,
		"d": "Heal %d HP after every won fight"},
	"ongheo": {"n": "Piggy Bank", "vn": "Ống heo đất", "price": 18, "rare": false,
		"d": "+%d gold for every won fight"},
	"damai": {"n": "Whetstone", "vn": "Đá mài", "price": 22, "rare": false,
		"d": "Sword faces deal +%d damage"},
	"mamtom": {"n": "Shrimp Paste Jar", "vn": "Hũ mắm tôm", "price": 20, "rare": false,
		"d": "Poison faces give +%d poison"},
	"napnoi": {"n": "Iron Pot Lid", "vn": "Nắp nồi gang", "price": 20, "rare": false,
		"d": "Shield faces give +%d block"},
	"quatmo": {"n": "Palm-leaf Fan", "vn": "Quạt mo", "price": 18, "rare": false,
		"d": "Coin faces give +%d gold"},
	"denongsao": {"n": "Star Lantern", "vn": "Đèn ông sao", "price": 32, "rare": true,
		"d": "Sets of 3 or more get +%d to their multiplier (x3 becomes x4)"},
	"vongbac": {"n": "Silver Bangle", "vn": "Vòng bạc", "price": 30, "rare": true,
		"d": "Once per run: a deadly blow leaves you at %d HP, then the bangle breaks"},
	"trongdong": {"n": "Bronze Drum", "vn": "Trống đồng", "price": 34, "rare": true,
		"d": "Every fight opens with a drum beat: %d magic damage to the foe"},
}
## The number in each relic's text (and what its rule uses).
const VAL := {
	"nonla": 6, "noicom": 6, "ongheo": 8, "damai": 2, "mamtom": 2, "napnoi": 2, "quatmo": 1,
	"denongsao": 1, "vongbac": 1, "trongdong": 10,
}
## Flat bonus a relic gives to a face kind (added before the face's level and upgrades).
const FACE_ADD := {"kiem": "damai", "doc": "mamtom", "khien": "napnoi", "xu": "quatmo"}
## Mystery Box: a random relic not owned yet, rare ones too.
const BOX_PRICE := 15
## Draw weight of each common relic in the Shop (one relic stall at most per stock).
const SHOP_WEIGHT := 0.2


static func text(k: String) -> String:
	return String(RELICS[k]["d"]) % VAL[k]


static func icon(k: String) -> Texture2D:
	return load("res://assets/icons/relics/%s.svg" % k)


## Relics not owned yet (and not in `skip`), optionally only common / only rare.
static func left(owned: Array, skip: Array = [], rare := -1) -> Array:
	var out := []
	for k in RELICS:
		if not k in owned and not k in skip and (rare < 0 or bool(RELICS[k]["rare"]) == (rare == 1)):
			out.append(k)
	return out
