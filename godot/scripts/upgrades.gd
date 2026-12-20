extends RefCounted
## Permanent gem upgrades of dice-game.html (META, screenUpgrades, refund): shared helpers.
## The screen is the ENCHANT view of the shop (shop.gd). Costs and levels come from Data.META;
## names and texts here are the English ones the shop shows. Gems, levels and gems spent are kept
## across runs in user://meta.cfg (load_meta() / save_meta()).

const CFG := "user://meta.cfg"
## Test build, like START_GEMS in the HTML game: a first save starts with this many gems.
const START_GEMS := 1000

## English name and what it boosts, by META id.
const EN := {
	"dice": ["Extra Die", "One more die each level, up to 5. Joins from the next foe"],
	"hp": ["Max HP", "More max health"],
	"phys": ["Physical Damage", "Sword, Lifesteal and Gun hit harder"],
	"pierce": ["Magic Damage", "Magic, Poison and Green Staff hit harder"],
	"heal": ["Healing", "Heal faces and Porridge heal more"],
	"discount": ["Shop Discount", "Everything in the shop costs less"],
	"luck": ["Luck", "A roll with no set may turn into a triple, if 3 dice share a face kind"],
	"reroll": ["Free Refresh", "Free shop refreshes, used before the paid one"],
	"gold": ["More Gold", "Coin faces and fight rewards give more"],
}


static func en_name(id: String) -> String:
	return EN.get(id, [id, ""])[0]


static func en_sub(id: String) -> String:
	return EN.get(id, [id, ""])[1]


## Value at level l (META.fx in the HTML).
static func fx_text(id: String, l: int) -> String:
	match id:
		"dice": return "%d dice" % (3 + l)
		"hp": return "%d HP" % (50 + 10 * l)
		"phys", "pierce": return "+%d%%" % (10 * l)
		"heal", "gold": return "+%d%%" % (15 * l)
		"discount": return "−%d%%" % (8 * l)
		"luck": return "%d%% a roll" % (8 * l)
		"reroll": return "%d a shop" % l
	return str(l)


static func icon_for(id: String) -> Texture2D:
	match id:
		"hp": return load("res://assets/ui/icon-heart.png")
		"phys": return Dice3D.face_icon("kiem")
		"pierce": return Dice3D.face_icon("phep")
		"heal": return Dice3D.face_icon("hoi")
		"gold": return Dice3D.face_icon("xu")
		"discount": return load("res://assets/ui/icon-coin.png")
		"luck": return Dice3D.face_icon("clover")
		"reroll": return load("res://assets/ui/shop/icon-reset.png")
	return null


## {gems, lv, spent}. A missing or broken file gives a fresh save with START_GEMS.
static func load_meta() -> Dictionary:
	var c := ConfigFile.new()
	if c.load(CFG) != OK:
		return {"gems": START_GEMS, "lv": {}, "spent": 0}
	return {"gems": int(c.get_value("meta", "gems", START_GEMS)), "lv": c.get_value("meta", "lv", {}),
		"spent": int(c.get_value("meta", "spent", 0))}


static func save_meta(g: int, l: Dictionary, s: int) -> void:
	var c := ConfigFile.new()
	c.load(CFG)
	c.set_value("meta", "gems", g)
	c.set_value("meta", "lv", l)
	c.set_value("meta", "spent", s)
	c.save(CFG)


static func meta_of(id: String) -> Dictionary:
	for u in Data.META:
		if u["id"] == id:
			return u
	return {}
