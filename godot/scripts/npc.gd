extends "res://scripts/shop.gd"
## NPC met on a map node, built on the shop screen (shop.gd): their picture on the wall (the
## shopkeeper art tinted, until each NPC has its own), their name on the chat ribbon, what they say
## in the chat box. They talk first (tap anywhere to go on, SKIP jumps to the end), then do their thing:
##  smith    Mysterious Blacksmith (Forge node): two face upgrades (every face of that kind +1
##           level, up arrow on the stall) and the Forge stall (pick any face kind), dearer.
##  story    Wanderer: tells one lore passage (npc_lore.gd, 5 per NPC) of another NPC, both picked
##           at random, then gives a gift that fits who the story was about: a shop item (Shop
##           keeper), +1 level on a random face kind (Blacksmith), a weapon (Weapons Master),
##           Porridge (Doctor), a coin pouch the Scammer dropped, Blood (Devil).
##  doctor   Mysterious Doctor: pick one of 3 treatments (DOC_TIERS), each a skill check (stop the
##           needle in the green): the riskier the treatment, the narrower the green and the faster
##           the needle, the bigger the heal on a hit and the bigger the HP loss on a miss. Or leave.
##  weapons  Weapons Master: sells only the weapons the shop never has (Shop.ITEMS na/rua/dep/xit).
##  scammer  Scammer: takes 20 gold (all you have if less).
##  mystery  Mystery Merchant (Shop bí ẩn): relics only (relics.gd): one rare relic shown, one
##           common relic, and Mystery Boxes that hold any relic not owned yet, rare ones too.
##  devil    Devil: shows a die and dares you to a fight for it. main.gd runs the fight, then opens
##           the Devil again with opts.after = "won" (the die is yours) or "lost" (you get his bad
##           die: cursed faces that only hurt you, Dice3D.is_cursed).
## Dialogue: each NPC has a pool of 5 lines (demo text from cot-truyen.md; edit
## NPCS[...]["lines"]) and says TALK_LINES of them, picked at random, kept in pool order.
## `result` is read by main.gd once `done` fires: {duel: true, die: [...]} when the Devil's fight is on.

const NPCS := {
	"shop": {"n": "Old Mags", "vn": "Bà Mags", "tint": Color.WHITE,
		"lines": ["Mặt mới, bùa cũ, giá phải chăng. Cháu cứ xem, đừng hỏi hàng từ đâu ra.", "Lũ quạ mang hàng tới mỗi sáng. Ở đây chẳng có sáng, nhưng chúng vẫn tới.", "Xu thì bà nhận. Răng cũng nhận. Lời hứa thì phải ghi sổ.", "Cái giọng trong túi cháu ấy… bà từng bán bánh cho nó, hồi nó còn có miệng.", "Mua nhanh đi cháu. Rừng không chờ ai, mà bà thì sắp đóng quầy."]},
	"smith": {"n": "The Carver", "vn": "Thợ Khắc", "tint": Color(0.42, 0.3, 0.24),
		"lines": ["Đưa xúc xắc đây. Để ta nghe xem trong đó còn ai thức.", "Viên này cứng đầu. Chủ cũ của nó hẳn cũng vậy.", "Khắc thêm một nét là thêm một phần sức mạnh. Và thêm một phần nợ với rừng. Ngươi chắc chưa?", "Ta từng khắc cho một tay cờ bạc lắm mồm. Hắn thắng nhiều lắm. Rồi hắn không quay lại nữa.", "Viên biết nói kia thì ta không động vào. Nó đã chịu đủ rồi."]},
	"story": {"n": "Pell", "vn": "Người Lạc Khác", "tint": Color(1.0, 0.88, 0.62),
		"lines": []},  # borrows another NPC's lines
	"doctor": {"n": "Plague Doctor", "vn": "Bác Sĩ Mỏ Quạ", "tint": Color(0.36, 0.58, 0.52),
		"lines": ["Ngồi yên. Tay run thì kim đi lệch, và cái giá thì ngươi tự trả.", "Hai trăm năm rồi ta chưa gieo xúc xắc lần nào. Thế nên ta vẫn còn là ta.", "Vết cắn này của Kẻ Đói. Ta nhận ra dấu răng của nó. Ta từng mang một vết y hệt.", "Thuốc đắng, chỉ khâu bằng tóc người chết. Đừng hỏi thêm, cứ chữa đã.", "Ngươi chết nhiều lần quá rồi, ta thấy rõ trong mắt ngươi. Cẩn thận, rừng đang nhớ ngươi đấy."]},
	"weapons": {"n": "Headless Knight", "vn": "Hiệp Sĩ Không Đầu", "tint": Color(0.62, 0.74, 0.98),
		"lines": ["Ở đây thép chẳng chém đứt gì. Nhưng ra tay đúng nhịp thì vẫn khác.", "Ta có mặt lúc Giao Ước được ký. Ta cố nói ra một điều rừng cấm nói, và mất cái đầu.", "Ta không bán cho kẻ chưa từng thua. Ngươi thua đủ rồi, ta nhìn là biết.", "Giữ nhịp tim bình tĩnh. Ta không còn tim, nhưng ta vẫn nhớ cảm giác đó.", "Cái viên xúc xắc kia… giọng nó quen lắm. Ta từng đấu với chủ của giọng ấy, hồi hắn còn có chân."]},
	"scammer": {"n": "Slick Tom", "vn": "Kẻ Gian Lận", "tint": Color(0.86, 0.6, 1.0),
		"lines": ["Ê bạn! Bạn trông giống người cần một món hời. Bắt tay cái nào!", "Xúc xắc gian, mặt nào cũng ra Kiếm. À, trừ những lúc không ra.", "Mình học nghề từ một tay cờ bạc huyền thoại. Ông ấy chết rồi, nhưng thỉnh thoảng vẫn nói chuyện với mình.", "Đừng kể với bà Bác Sĩ là bạn gặp mình nhé. Bà ấy nhìn mình như nhìn vết thương.", "Phí tư vấn thôi mà! Rất hợp lý. Gần như hợp lý."]},
	"devil": {"n": "The Bargainer", "vn": "Kẻ Mặc Cả Dưới Gốc Cây", "tint": Color(1.0, 0.32, 0.28),
		"lines": ["Ngã ba đường. Chỗ ta thích nhất. Ai đứng đây cũng đang muốn một thứ gì đó.", "Ta không nói dối. Ta chỉ nói thiếu một nửa. Ngươi đoán xem nửa nào.", "Đấu với ta một ván. Thắng, ngươi có xúc xắc tốt. Thua, ngươi có xúc xắc của ta.", "Ta muốn Giao Ước vỡ. Ngươi muốn ra khỏi rừng. Chúng ta hợp nhau đấy, ngươi không thấy sao?", "Cái viên trong túi ngươi đang im lặng lạ thường. Nó sợ ta. Nó có lý do để sợ."]},
	"mystery": {"n": "No One's Stall", "vn": "Cửa Hàng Không Chủ", "tint": Color(0.48, 0.42, 0.78),
		"lines": ["…Ngươi đến rồi. Chọn đi. Ta biết ngươi cần gì.", "Không cần mặc cả. Giá nào cũng là giá đúng.", "Rễ của ta chạy dưới chân ngươi suốt chặng đường. Ta đã nhìn ngươi lâu rồi.", "Mua một món, món khác sẽ mọc lên. Rừng không bao giờ cạn.", "Kẻ đang thì thầm bên tai ngươi cũng từng đứng đúng chỗ ngươi đang đứng."]},
}
## Lore of every NPC (5 passages each); the Wanderer tells one passage of another NPC.
const Lore := preload("res://scripts/npc_lore.gd")
## Chance the Wanderer tells about the world instead (no gift, he vanishes laughing).
const WORLD_CHANCE := 0.3
## Coin pouch: the Wanderer's gift after a Scammer story.
const POUCH := 15
## Passage the Wanderer tells, and its first page (an opening line comes before it).
var _lore: Array = []
## Lines an NPC says when you meet them, picked from their pool of 5.
const TALK_LINES := 2
## After the Devil's fight: one line, then the die.
const DEVIL_WON := ["Ha! Ngươi gieo khá đấy. Con xúc xắc này là của ngươi. Đừng nói ta không giữ lời."]
const DEVIL_LOST := ["Thua rồi. Cầm lấy con xúc xắc của ta, ngươi sẽ nhớ ta mỗi lần gieo nó."]

## Blacksmith: price of a face upgrade stall (the Forge stall uses ITEMS.forge, dearer).
const UP_PRICE := 12
## Weapons Master stock (none of these is ever in the shop's draw).
const WEAPONS := ["na", "rua", "dep", "xit"]
## Mystery Merchant: Mystery Boxes on sale (on top of one rare and one common relic).
const BOXES := 2
## Scammer takes this much gold.
const SCAM := 20
## Doctor's treatments, safest first. Each is a skill check: zone = green width (px), cross = seconds
## for the needle to cross once, heal = share of max HP on a hit, hurt = HP lost on a miss (never
## below 1).
const DOC_TIERS := [
	{"n": "BANDAGE", "zone": 190.0, "cross": 1.0, "heal": 0.25, "hurt": 3, "col": Color("7bffa0")},
	{"n": "BITTER DRAUGHT", "zone": 104.0, "cross": 0.75, "heal": 0.5, "hurt": 10, "col": Color("ffd24a")},
	{"n": "SURGERY", "zone": 48.0, "cross": 0.5, "heal": 1.0, "hurt": 20, "col": Color("ff6b5a")},
]
## Skill check bar (screen px).
const GAME_BAR := Rect2(80, 640, 560, 64)
## Devil's dice: the good one is drawn from these (at least two Swords); the bad one is fixed.
const DEVIL_POOL := ["kiem", "phep", "hut", "set", "doc", "hoi", "bua"]
const BAD_DIE := ["x_kiem", "x_phep", "x_doc", "x_choang", "x_kiem", "x_phep"]

var kind := "smith"
var opts := {}
var result := {}
## "talk" (lines), "act" (stalls / choice), "game" (doctor's needle), "end" (only LEAVE).
var phase := "talk"
var _lines: Array = []
var _line := 0
var _borrow := ""
var _talk_tap: Button
var _hint: Label
## Free area under the wall for what is not a stall (skill check, the Devil's die).
var _stage: Control
var _ups: Array = []  # up arrow on each stall
var _die: Array = []
var _die_view: Dice3D
var _needle: ColorRect
var _zone: ColorRect
var _game_t := 0.0
var _tier: Dictionary = DOC_TIERS[1]


func open_npc(m: Node, k: String, o := {}) -> void:
	kind = k
	opts = o
	open(m)


func _build() -> void:
	super._build()
	var root: Control = get_child(0)
	var info: Dictionary = NPCS[kind]
	keeper.modulate = info["tint"]
	keeper.flip_h = kind in ["doctor", "scammer", "story"]
	rib_lbl.text = info["n"]
	# Room for things that are not stalls, over the floor.
	_stage = Control.new()
	_stage.size = root.size
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_stage)
	root.move_child(_stage, _shop_view.get_index() + 1)
	# Up arrows on the stalls (Blacksmith face upgrades, a Blacksmith gift).
	for c in cards:
		var card: Control = c["root"]
		var up := _tex("", _d(250, 30), _d(84, 84), card, true)
		up.texture = load("res://assets/icons/items/up.svg")
		up.visible = false
		_ups.append(up)
	# While talking: a tap anywhere (under the buttons) goes to the next line.
	_talk_tap = Button.new()
	_talk_tap.size = root.size
	_talk_tap.focus_mode = Control.FOCUS_NONE
	for s in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		_talk_tap.add_theme_stylebox_override(s, StyleBoxEmpty.new())
	_talk_tap.pressed.connect(_next_line)
	root.add_child(_talk_tap)
	root.move_child(_talk_tap, _shop_btns.get_index())
	_hint = _label("Tap to continue", Vector2(0, 760), Vector2(720, 50), 34, root, 10)
	_hint.add_theme_color_override("font_color", TEXT)
	_hint.add_theme_color_override("font_outline_color", TEXT_OUTLINE)
	root.move_child(_hint, _talk_tap.get_index())
	var tw := _hint.create_tween().set_loops()
	tw.tween_property(_hint, "modulate:a", 0.35, 0.7).set_trans(Tween.TRANS_SINE)
	tw.tween_property(_hint, "modulate:a", 1.0, 0.7).set_trans(Tween.TRANS_SINE)


## Called once by open(): set up the talk instead of drawing a shop stock.
func _roll_stock() -> void:
	stock = []
	sold = []
	match kind:
		"story":
			if randf() < WORLD_CHANCE:
				# About the world: no gift, he vanishes laughing (_vanish).
				_borrow = "world"
				_lore = Lore.WORLD[randi() % Lore.WORLD.size()]
				_lines = ["Ngồi xuống đây, ta kể ngươi nghe chuyện về Gloamwood."] + _lore
			else:
				var who_all := Lore.LORE.keys().filter(func(k): return k != "story")
				_borrow = who_all[randi() % who_all.size()]
				var passages: Array = Lore.LORE[_borrow]
				_lore = passages[randi() % passages.size()]
				_lines = ["Ngồi xuống đây, ta kể ngươi nghe chuyện về %s." % NPCS[_borrow]["vn"]] + _lore
		"devil":
			if opts.has("after"):
				_lines = DEVIL_WON if opts["after"] == "won" else DEVIL_LOST
				_die = opts["die"] if opts["after"] == "won" else BAD_DIE.duplicate()
			else:
				_lines = _pick_lines()
				_die = _devil_die()
		_:
			_lines = _pick_lines()
	_line = 0
	_set_phase("talk")
	_redraw()
	_show_line()


## TALK_LINES random lines of this NPC's pool, in pool order.
func _pick_lines() -> Array:
	var pool: Array = NPCS[kind]["lines"]
	var idx := range(pool.size())
	idx.shuffle()
	idx = idx.slice(0, TALK_LINES)
	idx.sort()
	return idx.map(func(i): return pool[i])


## One rare relic and one common relic not owned yet (when any are left), then Mystery Boxes.
func _mystery_stock() -> Array:
	var st := []
	for rare in [1, 0]:
		var pool := Relics.left(main.relics, [], rare)
		if not pool.is_empty():
			st.append("relic:" + pool.pick_random())
	if Relics.left(main.relics, st.map(func(x): return x.substr(6))).size() > 0:
		for b in BOXES:
			st.append("box")
	return st


func _devil_die() -> Array:
	var d := ["kiem", "kiem"]
	while d.size() < 6:
		d.append(DEVIL_POOL[randi() % DEVIL_POOL.size()])
	d.shuffle()
	return d


# ---------- talk ----------

func _show_line() -> void:
	var title := "%d/%d" % [_line + 1, _lines.size()]
	if kind == "story":
		title = "%s · %s" % ["Gloamwood" if _borrow == "world" else NPCS[_borrow]["vn"], title]
	_say_npc(title, _lines[_line])


func _next_line() -> void:
	if phase != "talk":
		return
	_line += 1
	if _line >= _lines.size():
		_end_talk()
	else:
		_show_line()


func _end_talk() -> void:
	match kind:
		"smith":
			var kinds := _forge_kinds().filter(func(k): return _can_level(k))
			kinds.shuffle()
			for k in kinds.slice(0, 2):
				stock.append("up:" + k)
			stock.append("forge")
		"weapons":
			stock = WEAPONS.duplicate()
		"mystery":
			stock = _mystery_stock()
		"story":
			if _borrow == "world":
				_vanish()
				return
			stock = ["", _gift(), ""]
		"scammer":
			_scam()
			return
		"devil":
			_show_die()
			if opts.has("after"):
				main.add_die(_die)
				_set_phase("end")
				_say_npc("New die!", "Added to your dice. %s" % ("Yours to keep." if opts["after"] == "won" else "Its faces only ever hurt you."))
				return
	sold.resize(stock.size())
	sold.fill(false)
	_set_phase("act")
	_redraw()
	_say_default()


## Buttons and what shows for each phase.
func _set_phase(p: String) -> void:
	phase = p
	_talk_tap.visible = p == "talk"
	_hint.visible = p == "talk"
	_shop_view.visible = p != "talk" and not stock.is_empty()
	var left := ""
	if p == "act" and kind == "devil":
		left = "FIGHT"
	elif p == "game":
		left = "STOP"
	_btn(btn_left, left, "button-red.png" if left == "FIGHT" else "button-green.png")
	if p == "act" and kind == "doctor":
		_show_treatments()
	_btn(btn_right, "SKIP" if p == "talk" else ("" if p == "game" else "LEAVE"), "button-red.png")


func _btn(b: TextureButton, text: String, tex: String) -> void:
	b.visible = text != ""
	b.texture_normal = load(UI + "shop/" + tex)
	var l: Label = b.get_child(0)
	l.text = text


func _on_left() -> void:
	if phase == "game":
		_stop_game()
	elif kind == "devil" and phase == "act":
		result = {"duel": true, "die": _die}
		_on_next(btn_left)


func _on_right() -> void:
	if phase == "talk":
		_line = _lines.size() - 1
		_next_line()
	elif phase != "game":
		_on_next(btn_right)


func _say_default() -> void:
	if view == "forge":
		super._say_default()
		return
	match kind:
		"smith":
			_say_npc("Forge", "Tap a face to read it, tap its price: every face of that kind levels up. The Forge lets you pick any face.")
		"weapons":
			_say_npc("Weapons", "Weapons you won't find in the shop. Each one hits the next foe when the fight starts.")
		"mystery":
			_say_npc("Relics", "Things the shop won't sell. A relic stays with you all run. The boxes? Could be anything." if not stock.is_empty() else "You have every relic I own. Off you go.")
		"story":
			_say_npc("A gift", "For listening. Tap TAKE.")
		"doctor":
			_say_npc("Treatment?", "Pick a treatment, then stop the needle in the green. The riskier, the bigger the heal.")
		"devil":
			_say_npc("A wager", "Beat me in a fight and this die is yours. Lose, and you take my bad die.")


# ---------- stalls (Blacksmith, Weapons Master, Wanderer's gift) ----------

func _info(e: String) -> Dictionary:
	if e == "pouch":
		return {"n": "Coin Pouch", "tex": load(UI + "icon-coin.png"), "price": 0,
			"d": "Dropped by the Scammer while running: +%d gold" % POUCH, "new": false, "face": ""}
	if e.begins_with("gift:"):
		var it := _info(e.substr(5))
		it["price"] = 0
		return it
	if e.begins_with("up:"):
		var k := e.substr(3)
		var nm: String = Dice3D.FACE_EN.get(k, k)
		return {"n": "%s +1" % nm, "tex": Dice3D.face_icon(k), "price": main.price(UP_PRICE),
			"d": "Every %s face on your dice levels up: %s" % [nm, _lv_text(k)], "new": false, "face": ""}
	return super._info(e)


func _blocked(k: String) -> bool:
	if k.begins_with("up:"):
		return not _can_level(k.substr(3))
	return super._blocked(k)


func _redraw() -> void:
	super._redraw()
	for i in cards.size():
		var on: bool = i < STALLS and i < stock.size() and stock[i] != ""
		cards[i]["root"].visible = on
		cards[i]["plate"].visible = on
		var k: String = stock[i] if on else ""
		_ups[i].visible = on and (k.begins_with("up:") or k.begins_with("gift:up:"))
	if kind == "story" and stock.size() > 1:
		var c: Dictionary = cards[1]
		_plank_text(c["price"], c["coin"], "TAKEN" if sold[1] else "TAKE", Color("9a8a70") if sold[1] else Color("7bffa0"), false)


func _buy(i: int) -> void:
	var k: String = stock[i] if i < stock.size() else ""
	if k == "" or sold[i]:
		return
	if k.begins_with("gift:"):
		_take_gift(i, k.substr(5))
		return
	if not k.begins_with("up:"):
		super._buy(i)
		return
	var it := _info(k)
	var f := k.substr(3)
	if _blocked(k):
		_tell("%s is already at max level." % Dice3D.FACE_EN.get(f, f))
		_nudge(cards[i]["plate"])
		return
	if main.gold < it["price"]:
		_tell("Not enough gold for %s (%d)." % [it["n"], it["price"]])
		_nudge(cards[i]["plate"])
		return
	main.gold -= it["price"]
	_level_up(i, f)


## +1 level on face kind f, shown on stall i (bump, gold sparks).
func _level_up(i: int, f: String) -> void:
	var before := _lv_text(f)
	main.lv[f] = main.lv.get(f, 0) + 1
	var card: Control = cards[i]["root"]
	var ic: Control = cards[i]["icon"]
	ic.pivot_offset = ic.size / 2
	var bump := create_tween()
	bump.tween_property(ic, "scale", Vector2.ONE * 1.18, 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	bump.tween_property(ic, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_carve_sparks(card.global_position + card.size / 2, card.size.x * 0.8, get_child(0))
	_sold(i)
	_say_npc("Forged!", "%s levelled up: %s" % [Dice3D.FACE_EN.get(f, f), before])


## Wanderer's gift, fitting the NPC whose lines were told.
func _gift() -> String:
	match _borrow:
		"smith":
			var kinds := _forge_kinds().filter(func(k): return _can_level(k))
			if not kinds.is_empty():
				return "gift:up:" + kinds[randi() % kinds.size()]
		"weapons":
			return "gift:" + WEAPONS[randi() % WEAPONS.size()]
		"doctor":
			return "gift:heal"
		"scammer":
			return "gift:pouch"
		"devil":
			return "gift:mau"
	var items: Array = WEIGHT.keys()
	return "gift:" + items[randi() % items.size()]


func _take_gift(i: int, k: String) -> void:
	if k.begins_with("up:"):
		_level_up(i, k.substr(3))
		return
	var it := _info(k)
	match k:
		"heal":
			var h: int = main.boosted("porridge", 12)
			main.hp = mini(main.hp_max, main.hp + h)
			_tell("Porridge: healed %d." % h)
		"mau":
			main.hp_max += 10
			main.hp = mini(main.hp_max, main.hp + 10)
			_tell("Blood: +10 max HP, healed 10.")
		"pouch":
			main.gold += POUCH
			_float(gold_lbl.global_position + Vector2(10, 60), "+%d" % POUCH, Color("ffd665"))
			_tell("The pouch the Scammer dropped: +%d gold." % POUCH)
		_:
			main.pending[k] = main.pending.get(k, 0) + 1
			_tell("%s works on the next foe." % it["n"])
	main._refresh(false)
	_sold(i)
	_set_phase("end")


func _sold(i: int) -> void:
	super._sold(i)
	main._refresh(false)


# ---------- Wanderer: the world story ends with him gone ----------

## He fades out of the wall (rising a little), "Ha ha ha…" floats up where he stood, and only
## LEAVE is left. No gift.
func _vanish() -> void:
	_set_phase("end")
	var start := keeper.position
	var tw := create_tween().set_parallel()
	tw.tween_property(keeper, "modulate:a", 0.0, 1.1).set_trans(Tween.TRANS_SINE)
	tw.tween_property(keeper, "position:y", start.y - 24, 1.1).set_trans(Tween.TRANS_SINE)
	_say_npc("…", "Chớp mắt, Pell đã biến mất. Chỉ còn tiếng cười vọng lại đâu đây.")
	var at := keeper.global_position + keeper.size / 2
	# Each laugh from a different spot round where he stood, one after another.
	var spots := [Vector2(-60, 40), Vector2(50, -10), Vector2(-40, -60), Vector2(30, 70)]
	for n in 4:
		get_tree().create_timer(0.25 + n * 0.55).timeout.connect(_laugh.bind(at + spots[n], n))


func _laugh(at: Vector2, n: int) -> void:
	if not is_inside_tree():
		return
	var l := _label(["Hà…", "hà…", "hà hà…", "Hà hà hà…"][n], at - Vector2(110, 30), Vector2(220, 60), 34 + n * 4, get_child(0), 8)
	l.add_theme_font_override("font", FONT)
	l.add_theme_color_override("font_color", Color(1.0, 0.9, 0.62))
	l.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(l, "modulate:a", 0.9, 0.25)
	tw.parallel().tween_property(l, "position:y", l.position.y - 50, 1.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.5)
	tw.tween_callback(l.queue_free)


# ---------- Scammer ----------

func _scam() -> void:
	var take: int = mini(SCAM, main.gold)
	main.gold -= take
	_redraw()
	_set_phase("end")
	_nudge(gold_lbl)
	_float(gold_lbl.global_position + Vector2(10, 60), "-%d" % take, RED)
	main._refresh(false)
	_say_npc("Scammed!", "He took %d gold and was gone before you noticed." % take if take > 0 else "You had no gold. He looks disappointed.")


func _float(at: Vector2, text: String, col: Color) -> void:
	var l := _label(text, at - Vector2(100, 0), Vector2(200, 60), 44, get_child(0), 10)
	l.add_theme_font_override("font", FONT)
	l.add_theme_color_override("font_color", col)
	var tw := create_tween().set_parallel()
	tw.tween_property(l, "position:y", at.y + 60, 0.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.9).set_delay(0.4)
	tw.chain().tween_callback(l.queue_free)


# ---------- Doctor: skill check ----------

## The 3 treatments as big buttons on the stage.
func _show_treatments() -> void:
	for c in _stage.get_children():
		c.queue_free()
	for i in DOC_TIERS.size():
		var t: Dictionary = DOC_TIERS[i]
		var b := Button.new()
		b.position = Vector2(60, 470 + i * 150)
		b.size = Vector2(600, 130)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_override("font", FONT)
		b.add_theme_font_size_override("font_size", 34)
		b.add_theme_color_override("font_color", t["col"])
		b.add_theme_color_override("font_hover_color", Color.WHITE)
		b.add_theme_color_override("font_pressed_color", Color.WHITE)
		for st in ["normal", "hover", "pressed", "focus"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.1, 0.06, 0.04, 0.92) if st == "normal" else Color(0.22, 0.13, 0.08, 0.95)
			sb.border_color = t["col"]
			sb.set_border_width_all(5)
			sb.set_corner_radius_all(12)
			b.add_theme_stylebox_override(st, sb)
		b.text = "%s  +%d%% HP
Miss: -%d HP" % [t["n"], int(t["heal"] * 100), t["hurt"]]
		b.pressed.connect(_pick_treatment.bind(i))
		_stage.add_child(b)


func _pick_treatment(i: int) -> void:
	if phase != "act":
		return
	_tier = DOC_TIERS[i]
	_start_game()


func _start_game() -> void:
	for c in _stage.get_children():
		c.queue_free()
	var frame := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.06, 0.04, 0.92)
	sb.border_color = Color("8c7a26")
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(10)
	frame.add_theme_stylebox_override("panel", sb)
	frame.position = GAME_BAR.position - Vector2(10, 10)
	frame.size = GAME_BAR.size + Vector2(20, 20)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(frame)
	_zone = ColorRect.new()
	_zone.color = Color("3cc860")
	_zone.size = Vector2(_tier["zone"], GAME_BAR.size.y)
	_zone.position = Vector2(GAME_BAR.position.x + randf_range(0.15, 0.85) * (GAME_BAR.size.x - _tier["zone"]), GAME_BAR.position.y)
	_zone.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_zone)
	_needle = ColorRect.new()
	_needle.color = Color("f6e6b4")
	_needle.size = Vector2(10, GAME_BAR.size.y + 36)
	_needle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_needle)
	var l := _label("Stop the needle in the green!", Vector2(0, GAME_BAR.position.y - 80), Vector2(720, 50), 34, _stage, 10)
	l.add_theme_font_override("font", FONT)
	l.add_theme_color_override("font_color", TEXT)
	_game_t = 0.0
	_set_phase("game")
	_say_npc("%s" % _tier["n"].capitalize(), "Tap STOP when the needle is in the green.")


func _process(delta: float) -> void:
	if phase == "game" and _needle:
		_game_t += delta
		_needle.position = Vector2(GAME_BAR.position.x + needle_at() * GAME_BAR.size.x - _needle.size.x / 2, GAME_BAR.position.y - 18)
	if _die_view:
		_die_view.drag(Vector2(1.1, 0.25))


## Needle place on the bar, 0..1, going back and forth.
func needle_at() -> float:
	return pingpong(_game_t / _tier["cross"], 1.0)


func _stop_game() -> void:
	var x := GAME_BAR.position.x + needle_at() * GAME_BAR.size.x
	var hit := x >= _zone.position.x and x <= _zone.position.x + _zone.size.x
	_set_phase("end")
	var at := Vector2(360, GAME_BAR.position.y + 120)
	if hit:
		var h: int = mini(maxi(1, int(main.hp_max * _tier["heal"])), main.hp_max - main.hp)
		main.hp += h
		_zone.color = Color("7bffa0")
		_float(at, "+%d HP" % h, Color("7bffa0"))
		_say_npc("Good as new", "Healed %d HP (%d/%d)." % [h, main.hp, main.hp_max])
	else:
		var d: int = mini(_tier["hurt"], main.hp - 1)
		main.hp -= d
		_needle.color = RED
		_float(at, "-%d HP" % d, RED)
		_nudge(_stage)
		_say_npc("Oops", "The treatment went wrong: lost %d HP (%d/%d)." % [d, main.hp, main.hp_max])
	main._refresh(false)
	if main.shot_dir != "":
		print("[npc] doctor ", "hit" if hit else "miss", " hp ", main.hp)


# ---------- Devil: the die at stake ----------

func _show_die() -> void:
	for c in _stage.get_children():
		c.queue_free()
	var holder := Node2D.new()
	_stage.add_child(holder)
	_die_view = Dice3D.new()
	_die_view.faces = _die.duplicate()
	_die_view.size = 240.0
	_die_view.position = Vector2(360, 690)
	holder.add_child(_die_view)
	_die_view.show_index(0, 0.45)
	# All six faces in a row under it.
	var row := 6 * 84.0
	for i in _die.size():
		var ic := _icon(_stage, Dice3D.face_icon(_die[i]), Vector2(360 - row / 2 + i * 84 + 4, 860), 76)
		if Dice3D.is_cursed(_die[i]):
			ic.modulate = Color(1.0, 0.45, 0.8)
	var l := _label("Cursed: every face hurts YOU" if Dice3D.is_cursed(_die[0]) else "The Devil's die", Vector2(0, 950), Vector2(720, 50), 32, _stage, 10)
	l.add_theme_font_override("font", FONT)
	l.add_theme_color_override("font_color", Color("ff7ac8") if Dice3D.is_cursed(_die[0]) else TEXT)
	_set_phase("act")
