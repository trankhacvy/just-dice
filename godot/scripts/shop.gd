extends CanvasLayer
## Shop between fights, laid out like the shop demo (1125×2000, ×0.64 to the 720×1280 screen).
## Top: wall with the shopkeeper and their chat box (what the tapped stall does, or what just happened).
## SHOP view: five stalls drawn at random plus the Refresh stall; tap a stall to read it, tap its
## price to buy. Bought stalls stay sold until the next shop (icon kept, drawn dark, plank says SOLD). Refresh redraws the stock once per shop
## (REFRESH_PRICE gold), after the free refreshes from the Free Refresh upgrade.
## Faces: the ones the last win opened (`main.fresh`) are always on sale first, tagged NEW; other
## unlocked faces can come up at random. Buying one opens the carve screen: tap a face on a die to replace it.
## Items that act on the next foe go into `main.pending` and fire when that fight starts.
## Relics (relics.gd, "relic:<key>"): a common relic not owned yet may take one stall; kept all run.
## The Forge is no longer sold here (it will be a place on the map); its view (_open_forge) stays for that.
## ENCHANT view: the permanent gem upgrades (Data.META, Upgrades helpers) as gold cards with level
## pips; tap a card to read it, tap its price to buy; REFUND ALL gives every gem back (tap twice).

signal done

const FONT := preload("res://assets/ui/font.tres")
const UI := "res://assets/ui/"
const Upgrades := preload("res://scripts/upgrades.gd")
const Relics := preload("res://scripts/relics.gd")
const K := 0.64  # demo px -> screen px

## Item price, icon (assets/icons/items), name and text. Prices match PRICE in dice-game.html.
const ITEMS := {
	"heal": {"n": "Porridge", "i": "bowl", "price": 8, "d": "Heal 12 HP"},
	"mau": {"n": "Blood", "i": "heartplus", "price": 14, "d": "+10 max HP and heal 10 HP now"},
	"ran": {"n": "Snake", "i": "snake", "price": 12, "d": "The next foe starts the fight with 8 poison"},
	"sung": {"n": "Gun", "i": "gun", "price": 12, "d": "Shoot 20 damage into the next foe when the fight starts"},
	"gay": {"n": "Green Staff", "i": "staff", "price": 12, "d": "20 magic damage (pierces block) to the next foe when the fight starts"},
	"forge": {"n": "Forge", "i": "chisel", "price": 18, "d": "Pick a face kind: every face of that kind on every die goes up 1 level"},
	# Weapons Master only (npc.gd): never in the shop's draw (not in WEIGHT).
	# Skill check when they fire (skill_check.gd): the amount goes from ×0.2 to ×4.
	"na": {"n": "Slingshot", "i": "slingshot", "price": 12, "d": "Skill shot at the next foe: 3 hits of 1 to 24 (6 on a good hit)"},
	"rua": {"n": "Machete", "i": "machete", "price": 16, "d": "Skill chop at the next foe: 6 to 120 damage (30 on a good hit)"},
	"dep": {"n": "Flip-flop", "i": "sandal", "price": 14, "d": "Skill throw at the next foe: 2 to 32 damage, a good hit also stuns it"},
	"xit": {"n": "Bug Spray", "i": "spray", "price": 12, "d": "Skill spray at the next foe: 2 to 48 poison (12 on a good hit)"},
}
## Draw weights; items marked once never show twice in the same stock.
## No "forge": face upgrades are not for sale in the shop any more.
const WEIGHT := {"heal": 1.0, "mau": 0.8, "ran": 0.8, "sung": 0.8, "gay": 0.8}
const ONCE := ["heal", "forge"]
## Other items show at most this many times in one stock.
const MAX_SAME := 2
const REFRESH_PRICE := 5
## Carving a new face (PRICE.face in the HTML game) and its draw weight.
const FACE_PRICE := 10
const FACE_WEIGHT := 1.0
## Stalls for sale; the sixth spot of the grid is the Refresh stall.
const STALLS := 5

## Everything below in demo px, measured on the demo images (top-left of each png as drawn).
## Stone stalls: column x, row y, drawn size (frame-stone.png ×0.987). Price plank (frame-price2.png,
## drawn 1:1): x from the stall, y per row.
const COL_X := [34.0, 380.0, 726.0]
const ROW_Y := [580.0, 1118.0]
const CELL := Vector2(362, 413)
const PLANK := Vector2(306, 128)
const PLANK_DX := 30.0
## Plank top below the stall top (the same in both rows).
const PLANK_DY := 384.0
## Coin / gem on the plank, gap to the number; the number's middle sits this far below the plank top.
const COIN := 78.0
const COIN_GAP := 10.0
const PRICE_MID := 58.0
## Enchant cards, drawn 1:1 like the demo: column x and row y of a 5-pip card (frame-5.png, 361 wide);
## the 2-pip card (smaller) is centred in the column with its pattern top level with the others.
## Plank offset from the card.
const ENCH_X := [34.0, 382.0, 728.0]
const ENCH_FULL_W := 361.0
const ENCH_ROW_Y := 580.0
const ENCH_ROW_STEP := 552.0
const ENCH_PLANK_DX := 27.0
const ENCH_PLANK_DY := 393.0
## Bottom buttons (png drawn 1:1): left x, right x, top y. Dark fade from FADE_Y down behind them.
const BTN_Y := 1824.0
const BTN_LEFT := 24.0
const FADE_Y := 1760.0
## Top of the area under the wall (screen px), where the grids scroll.
const FLOOR_Y := 352.0
## Item icon on a stall (demo px), its middle ICON_DY above the stall's middle.
const ICON := 250.0
const ICON_DY := -14.0
const TEXT := Color("f6e6b4")
const TEXT_OUTLINE := Color(0.12, 0.05, 0.03)
const RED := Color("ff6b5a")
## Something that can't be used right now: drawn darker, never see-through.
const DISABLED := Color(0.42, 0.42, 0.42)
## Extra darkening on a sold item's icon (on top of DISABLED on the whole stall).
const SOLD_ICON := Color(0.7, 0.7, 0.7)

var main: Node
var stock: Array = []  # item keys, "face:<key>", "relic:<key>" or "box" (Mystery Box)
## Per stall: bought already (the icon stays, dimmed).
var sold: Array = []
var refreshes := 1
## Free refreshes from the permanent upgrade, used before the paid one.
var free_refresh := 0
var _first_stock := true
var selected := -1
var cards: Array = []  # per stall (STALLS of them, then the Refresh stall): {root, icon, glow, plate, price, coin, badge}
var gold_lbl: Label
var gem_lbl: Label
var forge_layer: Control
## Chat box beside the shopkeeper: red title and text.
var bubble: Control
var bubble_name: Label
var bubble_text: Label
## Stall about to be paid for while the forge / carve picker is open.
var _paying := -1
## "shop" or "enchant".
var view := "shop"
var _shop_view: Control
var _ench_view: ScrollContainer
var _ench_cards: Control
var _shop_btns: Control
var _ench_btns: Control
var _refund_btn: TextureButton
var _refund_armed := false
var _ench_sel := ""
## Kept so the NPC screens (npc.gd) can change them: the shopkeeper picture, the chat ribbon
## name, and the two bottom buttons of the SHOP view (left ENCHANT, right NEXT).
var keeper: TextureRect
var rib_lbl: Label
var btn_left: TextureButton
var btn_right: TextureButton


func _init() -> void:
	layer = 20


func open(m: Node) -> void:
	main = m
	free_refresh = main.mlv("reroll")
	_build()
	_roll_stock()
	_apply_font(self)
	var root: Control = get_child(0)
	root.modulate.a = 0.0
	create_tween().tween_property(root, "modulate:a", 1.0, 0.25)


func _d(x: float, y: float) -> Vector2:
	return Vector2(x, y) * K


func _tex(path: String, pos: Vector2, size: Vector2, parent: Node, keep := false) -> TextureRect:
	var t := TextureRect.new()
	t.texture = load(UI + path) if path != "" else null
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED if keep else TextureRect.STRETCH_SCALE
	t.position = pos
	t.size = size
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(t)
	return t


func _label(text: String, pos: Vector2, size: Vector2, fs: int, parent: Node, outline := 8) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.size = size
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", outline)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


## Text placed by its capital letters, like the demo: font size from the cap height, the label
## moved so the caps' top lands at cap_top (demo px, in the label's parent).
## Germania One: caps are CAP_RATIO of the font size, their top CAP_OFF of it below the label top.
const CAP_RATIO := 0.7
const CAP_OFF := 0.3
## Measured on the demo (demo px): cap top in the parent, cap height.
const RIB_CAP_TOP := 16.0
const RIB_CAP := 32.0
const TEXT_X := 82.0
const TITLE_CAP_TOP := 116.0
const TITLE_CAP := 28.0
const BODY_CAP_TOP := 160.0
const BODY_CAP := 24.0
const BODY_PITCH := 40.0
const BTN_CAP_TOP := 52.0
const BTN_CAP := 51.0
const PRICE_CAP_TOP := 33.0
const PRICE_CAP := 51.0

func _cap(l: Label, cap_top: float, cap_h: float) -> void:
	var fs := int(round(cap_h * K / CAP_RATIO))
	l.add_theme_font_size_override("font_size", fs)
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	l.position.y = cap_top * K - fs * CAP_OFF
	l.size.y = maxf(l.size.y, fs * 1.5)


## Framed button from the shop art (red / green / blue), label in cream like the demo.
func _big_button(tex: String, text: String, pos: Vector2, size: Vector2, parent: Control) -> TextureButton:
	var b := TextureButton.new()
	b.texture_normal = load(UI + "shop/" + tex)
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_SCALE
	b.position = pos
	b.size = size
	b.pivot_offset = size / 2
	b.button_down.connect(func(): b.scale = Vector2(0.94, 0.94))
	b.button_up.connect(func(): b.scale = Vector2.ONE)
	parent.add_child(b)
	var l := _label(text, Vector2.ZERO, Vector2(size.x, 10), 10, b, 12)
	_cap(l, BTN_CAP_TOP, BTN_CAP)
	l.add_theme_color_override("font_color", TEXT)
	l.add_theme_color_override("font_outline_color", TEXT_OUTLINE)
	return b


func _build() -> void:
	var root := Control.new()
	root.size = Vector2(720, 1280)
	root.mouse_filter = Control.MOUSE_FILTER_STOP  # the fight underneath gets no taps
	add_child(root)
	var under := ColorRect.new()
	under.color = Color("1a0f08")
	under.size = root.size
	root.add_child(under)
	# Floor (wood planks) under everything; the stalls scroll over it.
	_tex("shop/floor.webp", Vector2(0, FLOOR_Y - 8), Vector2(720, 720.0 * 1464 / 1125), root)
	_shop_view = Control.new()
	_shop_view.size = root.size
	_shop_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_shop_view)
	for r in ROW_Y.size():
		for c in COL_X.size():
			_build_card(_shop_view, cards.size(), _d(COL_X[c], ROW_Y[r]))
	_build_enchant(root)
	_build_forge(root)
	# Wall with the shopkeeper, gold trim, curtain in front (drawn over the scrolling cards).
	_tex("shop/wall.webp", Vector2.ZERO, Vector2(720, 720.0 * 516 / 1125), root)
	keeper = _tex("shop/shopkeeper.png", Vector2(72, 75), Vector2(245, 256.3), root)
	var trim := ColorRect.new()
	trim.color = Color("8c7a26")
	trim.position = Vector2(0, 330)
	trim.size = Vector2(720, 10)
	root.add_child(trim)
	var trim_dark := ColorRect.new()
	trim_dark.color = Color(0, 0, 0, 0.6)
	trim_dark.position = Vector2(0, 340)
	trim_dark.size = Vector2(720, 4)
	root.add_child(trim_dark)
	_tex("shop/curtain.png", Vector2.ZERO, Vector2(720, 720.0 * 549 / 1125), root)
	# HUD: same places as the fight screen.
	var menu := TextureButton.new()
	menu.texture_normal = load(UI + "shop/button-menu.png")
	menu.ignore_texture_size = true
	menu.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	menu.position = Vector2(20, 20)
	menu.size = Vector2(66, 68)
	root.add_child(menu)
	_tex("diamond-bar.png", Vector2(342, 15), Vector2(169, 81), root)
	gem_lbl = _label(str(main.gems), Vector2(404, 23), Vector2(98, 69), 35, root)
	_tex("gold-bar.png", Vector2(531, 21), Vector2(168, 69), root)
	gold_lbl = _label("", Vector2(593, 23), Vector2(98, 69), 35, root)
	_build_bubble(root)
	# Dark fade at the bottom, behind the buttons (cards scroll under it).
	var fade := TextureRect.new()
	var gt := GradientTexture2D.new()
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	var gr := Gradient.new()
	# Alpha measured on the demo: half dark ~90 px below FADE_Y, near black at the bottom edge.
	gr.set_color(0, Color(0, 0, 0, 0))
	gr.set_color(1, Color(0, 0, 0, 1))
	for p in [[0.375, 0.5], [0.583, 0.75], [0.79, 0.97]]:
		gr.add_point(p[0], Color(0, 0, 0, p[1]))
	gt.gradient = gr
	fade.texture = gt
	fade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fade.stretch_mode = TextureRect.STRETCH_SCALE
	fade.position = Vector2(0, FADE_Y * K)
	fade.size = Vector2(720, 1280 - FADE_Y * K)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(fade)
	# Bottom buttons. SHOP: ENCHANT (green) and NEXT (red). ENCHANT: BACK (red) and REFUND ALL (blue).
	_shop_btns = Control.new()
	_shop_btns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_shop_btns)
	btn_left = _big_button("button-green.png", "ENCHANT", _d(BTN_LEFT, BTN_Y), _d(414, 172), _shop_btns)
	btn_left.pressed.connect(_on_left)
	var next := _big_button("button-red.png", "NEXT", _d(1124 - BTN_LEFT - 302, BTN_Y), _d(302, 172), _shop_btns)
	next.pressed.connect(_on_right)
	btn_right = next
	_ench_btns = Control.new()
	_ench_btns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ench_btns.visible = false
	root.add_child(_ench_btns)
	_big_button("button-red.png", "BACK", _d(BTN_LEFT, BTN_Y), _d(302, 172), _ench_btns).pressed.connect(_set_view.bind("shop"))
	_refund_btn = _big_button("button-blue.png", "REFUND ALL", _d(1124 - BTN_LEFT - 414, BTN_Y), _d(414, 172), _ench_btns)
	_refund_btn.pressed.connect(_on_refund)
	# FORGE: only BACK (to the shop, nothing paid).
	_forge_btns = Control.new()
	_forge_btns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_forge_btns.visible = false
	root.add_child(_forge_btns)
	_big_button("button-red.png", "BACK", _d(BTN_LEFT, BTN_Y), _d(302, 172), _forge_btns).pressed.connect(_forge_back)
	# Forge / carve picker (hidden until the Forge or a face is bought).
	forge_layer = Control.new()
	forge_layer.size = root.size
	forge_layer.visible = false
	root.add_child(forge_layer)


## Chat box to the right of the shopkeeper (chat.png: "Shop keeper" ribbon, tail pointing at them).
## Always shown: the tapped stall's name and text, or what just happened.
func _build_bubble(root: Control) -> void:
	bubble = Control.new()
	bubble.position = _d(380, 164)
	bubble.size = _d(679, 331)
	bubble.pivot_offset = Vector2(0, bubble.size.y * 0.55)
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bubble)
	_tex("shop/chat.png", Vector2.ZERO, bubble.size, bubble)
	var rib := _label("Old Mags", _d(50, 0), _d(352, 10), 10, bubble, 6)
	rib_lbl = rib
	_cap(rib, RIB_CAP_TOP, RIB_CAP)
	rib.add_theme_color_override("font_color", Color("f5deb0"))
	rib.add_theme_color_override("font_outline_color", Color("3a0a0a"))
	bubble_name = _label("", _d(TEXT_X, 0), _d(560, 10), 10, bubble, 0)
	bubble_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_cap(bubble_name, TITLE_CAP_TOP, TITLE_CAP)
	bubble_name.add_theme_color_override("font_color", Color("a3141c"))
	bubble_text = _label("", _d(TEXT_X, 0), _d(590, 10), 10, bubble, 0)
	bubble_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	bubble_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bubble_text.add_theme_color_override("font_color", Color("2a1a0c"))
	_cap(bubble_text, BODY_CAP_TOP, BODY_CAP)
	bubble_text.size.y = _d(0, 150).y
	# Line pitch as in the demo.
	var fs: int = bubble_text.get_theme_font_size("font_size")
	bubble_text.add_theme_constant_override("line_spacing", int(BODY_PITCH * K - FONT.get_height(fs)))


## The shopkeeper says something: red title (may be empty) and text. The box pops.
func _say_npc(title: String, text := "") -> void:
	if bubble_name.text == title and bubble_text.text == text:
		return
	bubble_name.text = title
	bubble_text.text = text
	# No title: the text moves up into its place.
	_cap(bubble_text, TITLE_CAP_TOP if title == "" else BODY_CAP_TOP, BODY_CAP)
	_pop(bubble)


## A message with no title (what just happened, why something can't be bought).
func _tell(text: String) -> void:
	_say_npc("", text)


## Stone stall with its price plank. Stall i == STALLS is the Refresh stall.
func _build_card(parent: Control, i: int, pos: Vector2) -> void:
	var card := Control.new()
	card.position = pos
	card.size = CELL * K
	card.pivot_offset = card.size / 2
	parent.add_child(card)
	_tex("shop/frame-stone.png", Vector2.ZERO, card.size, card)
	var icon := TextureRect.new()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size = Vector2(ICON, ICON) * K
	icon.position = (card.size - icon.size) / 2.0 + Vector2(0, ICON_DY * K)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The glow behind the item (a soft gold light hugging the icon's outline) shows while selected.
	var glow := TextureRect.new()
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	glow.size = icon.size * GLOW_GROW
	glow.position = icon.position - (glow.size - icon.size) / 2.0
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.material = _glow_mat()
	glow.visible = false
	card.add_child(glow)
	card.add_child(icon)
	var badge := _tex("shop/label-new.png", _d(-14, -16), _d(156, 138), card, true)
	badge.visible = false
	var tap := _tap(card)
	tap.pressed.connect(_select.bind(i))
	var plate := _plank(parent, pos + Vector2(PLANK_DX * K, PLANK_DY * K), "icon-coin.png")
	plate["btn"].pressed.connect(_on_refresh if i == STALLS else _buy.bind(i))
	if i == STALLS:
		icon.texture = load(UI + "shop/icon-reset.png")
		icon.scale = Vector2(0.9, 0.9)
		icon.pivot_offset = icon.size / 2
	cards.append({"root": card, "icon": icon, "glow": glow, "plate": plate["btn"], "price": plate["lbl"],
		"coin": plate["coin"], "badge": badge})


## Invisible button over a card (passes drags on to the scroll).
func _tap(card: Control) -> Button:
	var tap := Button.new()
	tap.size = card.size
	tap.focus_mode = Control.FOCUS_NONE
	tap.mouse_filter = Control.MOUSE_FILTER_PASS
	for s in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		tap.add_theme_stylebox_override(s, StyleBoxEmpty.new())
	card.add_child(tap)
	return tap


## Price plank: coin (or gem) and number, centred together. Returns {btn, lbl, coin}.
func _plank(parent: Control, pos: Vector2, coin_tex: String) -> Dictionary:
	var b := TextureButton.new()
	b.texture_normal = load(UI + "shop/frame-price2.png")
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_SCALE
	b.size = PLANK * K
	b.position = pos
	b.pivot_offset = b.size / 2
	b.mouse_filter = Control.MOUSE_FILTER_PASS
	parent.add_child(b)
	var coin := _tex(coin_tex, Vector2.ZERO, Vector2(COIN, COIN) * K, b, true)
	var l := _label("", Vector2.ZERO, Vector2(b.size.x, 10), 10, b, 10)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_cap(l, PRICE_CAP_TOP, PRICE_CAP)
	return {"btn": b, "lbl": l, "coin": coin}


## Lay out coin + number centred on the plank (coin hidden for SOLD / MAX / FREE).
func _plank_text(lbl: Label, coin: TextureRect, text: String, col: Color, with_coin := true) -> void:
	lbl.text = text
	lbl.add_theme_color_override("font_color", col)
	coin.visible = with_coin
	var w: float = FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, lbl.get_theme_font_size("font_size")).x
	var plank: Vector2 = lbl.get_parent().size
	var lead := coin.size.x + COIN_GAP * K if with_coin else 0.0
	var x0 := (plank.x - w - lead) / 2
	coin.position = Vector2(x0, PRICE_MID * K - coin.size.y / 2)
	lbl.position.x = x0 + lead


## Item size in its stall and how much bigger the glow's quad is, so the light can spread
## past the icon's edge.
const GLOW_GROW := 1.45
static var _glow_shader: Shader

## Selection light: blur of the icon's outline, tinted gold, added on top of the stall.
func _glow_mat() -> ShaderMaterial:
	if _glow_shader == null:
		_glow_shader = Shader.new()
		_glow_shader.code = """
shader_type canvas_item;
render_mode blend_add;
uniform vec4 tint : source_color = vec4(1.0, 0.78, 0.3, 1.0);
uniform float strength = 1.0;
// > 0: the light breathes on its own (maxed enchant cards).
uniform float pulse = 0.0;
uniform float grow = 1.45;
void fragment() {
	vec2 uv = (UV - 0.5) * grow + 0.5;
	// Smooth blur: 64 taps on a golden-angle spiral with Gaussian weights. Taps on a few rings
	// (the old way) left visible steps, like stacked strokes.
	float a = 0.0;
	float w = 0.0;
	for (int i = 0; i < 64; i++) {
		float r = sqrt((float(i) + 0.5) / 64.0);
		float ang = float(i) * 2.3999632;
		vec2 q = uv + vec2(cos(ang), sin(ang)) * r * 0.2;
		float inside = step(0.0, q.x) * step(q.x, 1.0) * step(0.0, q.y) * step(q.y, 1.0);
		float wt = exp(-r * r * 3.0);
		a += texture(TEXTURE, clamp(q, 0.0, 1.0)).a * inside * wt;
		w += wt;
	}
	a = smoothstep(0.0, 1.0, a / w * 1.9);
	COLOR = vec4(tint.rgb * a * strength * (1.0 + pulse * sin(TIME * 3.0)), 1.0);
}
"""
	var m := ShaderMaterial.new()
	m.shader = _glow_shader
	m.set_shader_parameter("grow", GLOW_GROW)
	return m


## Shine over a maxed enchant card: a soft light band sweeps across it diagonally every couple of
## seconds, only where the card art is. phase staggers the cards.
static var _shine_shader: Shader

func _shine_mat(phase: float) -> ShaderMaterial:
	if _shine_shader == null:
		_shine_shader = Shader.new()
		_shine_shader.code = """
shader_type canvas_item;
render_mode blend_add;
uniform float phase = 0.0;
void fragment() {
	float a = texture(TEXTURE, UV).a;
	// One sweep every 2.6 s; the band crosses the card in the first ~0.9 s, then rests.
	float t = fract(TIME / 2.6 + phase) * 2.9 - 0.6;
	float d = (UV.x * 0.8 + UV.y) / 1.8;
	float band = smoothstep(0.11, 0.0, abs(d - t));
	COLOR = vec4(vec3(1.0, 0.93, 0.62) * band * 0.6, a);
}
"""
	var m := ShaderMaterial.new()
	m.shader = _shine_shader
	m.set_shader_parameter("phase", phase)
	return m


## Glow on the selected stall only, breathing.
var _glow_tw: Tween

func _show_glow() -> void:
	if _glow_tw:
		_glow_tw.kill()
	for i in cards.size():
		var g: TextureRect = cards[i]["glow"]
		g.visible = i == selected
		if i == selected:
			g.texture = cards[i]["icon"].texture
			var m: ShaderMaterial = g.material
			_glow_tw = create_tween().set_loops()
			_glow_tw.tween_method(func(v: float): m.set_shader_parameter("strength", v), 1.0, 1.8, 0.5).set_trans(Tween.TRANS_SINE)
			_glow_tw.tween_method(func(v: float): m.set_shader_parameter("strength", v), 1.8, 1.0, 0.5).set_trans(Tween.TRANS_SINE)


func _roll_stock() -> void:
	stock.clear()
	sold.clear()
	# Faces the last win opened go on sale first (only on the first stock, not after a refresh).
	if _first_stock:
		for k in main.fresh:
			if stock.size() < STALLS:
				stock.append("face:" + k)
	_first_stock = false
	var weights := WEIGHT.duplicate()
	for k in main.unlocked():
		if not "face:" + k in stock:
			weights["face:" + k] = FACE_WEIGHT
	# At most one relic stall per stock: the first relic drawn takes every relic out of the pool.
	for k in Relics.left(main.relics, [], 0):
		weights["relic:" + k] = Relics.SHOP_WEIGHT
	var pool: Array = weights.keys()
	while stock.size() < STALLS and not pool.is_empty():
		var total := 0.0
		for k in pool:
			total += weights[k]
		var t := randf() * total
		var pick: String = pool[0]
		for k in pool:
			t -= weights[k]
			if t < 0:
				pick = k
				break
		stock.append(pick)
		if pick in ONCE or pick.begins_with("face:") or stock.count(pick) >= MAX_SAME:
			pool.erase(pick)
		if pick.begins_with("relic:"):
			pool = pool.filter(func(x): return not x.begins_with("relic:"))
	sold.resize(stock.size())
	sold.fill(false)
	selected = -1
	_redraw()
	_say_default()


## Name, picture, price and text of a stall.
func _info(e: String) -> Dictionary:
	if e.begins_with("relic:"):
		var r := e.substr(6)
		var rel: Dictionary = Relics.RELICS[r]
		return {"n": rel["n"], "tex": Relics.icon(r), "price": main.price(rel["price"]),
			"d": "%s relic, kept all run: %s" % ["Rare" if rel["rare"] else "A", Relics.text(r)], "new": false, "face": ""}
	if e == "box":
		return {"n": "Mystery Box", "tex": Relics.icon("box"), "price": main.price(Relics.BOX_PRICE),
			"d": "A random relic you don't have yet, rare ones too. You see it once it's yours.", "new": false, "face": ""}
	if e.begins_with("face:"):
		var k := e.substr(5)
		return {"n": Dice3D.FACE_EN.get(k, k), "tex": Dice3D.face_icon(k), "price": main.price(FACE_PRICE),
			"d": "Carve onto a die: " + main.face_text(k), "new": k in main.fresh, "face": k}
	var it: Dictionary = ITEMS[e]
	return {"n": it["n"], "tex": load("res://assets/icons/items/%s.svg" % it["i"]), "price": main.price(it["price"]),
		"d": it["d"], "new": false, "face": ""}


func _bombs() -> int:
	var n := 0
	for d in main.dice_faces:
		n += d.count("bomb")
	return n


func _say_default() -> void:
	if view == "forge":
		_say_npc("Forge", "Pick a face to level up: every face of that kind on your dice gets stronger. Tap its price to forge.")
	elif view == "enchant":
		_say_npc("Enchant", "Spend Memory Shards on upgrades that last every run. Beat foes for shards: %d, elite %d, boss %d." % [Data.GEMS["fight"], Data.GEMS["elite"], Data.GEMS["boss"]])
	else:
		_say_npc("Welcome!", "Tap an item to read it, tap its price to buy.")


func _blocked(k: String) -> bool:
	if k.begins_with("relic:"):
		return k.substr(6) in main.relics
	if k == "box":
		return _box_pool().is_empty()
	if k == "face:bomb":
		return _bombs() >= Data.MAX_BOMB_FACES
	return k == "heal" and main.hp >= main.hp_max


func _redraw() -> void:
	gold_lbl.text = str(main.gold)
	gem_lbl.text = str(main.gems)
	for i in STALLS:
		var c: Dictionary = cards[i]
		var k: String = stock[i] if i < stock.size() else ""
		if k == "":
			c["icon"].texture = null
		if k == "" or sold[i]:
			# Sold: the item stays on its stall, only darker.
			if k != "":
				c["icon"].texture = _info(k)["tex"]
			c["icon"].modulate = SOLD_ICON
			_plank_text(c["price"], c["coin"], "SOLD", Color("9a8a70"), false)
			c["root"].modulate = DISABLED
			c["plate"].modulate = DISABLED
			c["badge"].visible = false
			continue
		var it := _info(k)
		c["icon"].texture = it["tex"]
		c["icon"].modulate = Color.WHITE
		c["badge"].visible = it["new"]
		var ok: bool = main.gold >= it["price"] and not _blocked(k)
		_plank_text(c["price"], c["coin"], str(it["price"]), Color.WHITE if ok else RED)
		c["root"].modulate = Color.WHITE
		c["plate"].modulate = Color.WHITE
	# Refresh stall.
	var r: Dictionary = cards[STALLS]
	var rprice: int = main.price(REFRESH_PRICE)
	var can_refresh: bool = free_refresh > 0 or (refreshes > 0 and main.gold >= rprice)
	if free_refresh > 0:
		_plank_text(r["price"], r["coin"], "FREE", Color("7bffa0"), false)
	else:
		_plank_text(r["price"], r["coin"], str(rprice), Color.WHITE if can_refresh else RED)
	r["root"].modulate = Color.WHITE if can_refresh else DISABLED
	_show_glow()


func _pop(n: Control, to := 1.0) -> void:
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(n, "scale", Vector2.ONE * to * 1.06, 0.07)
	tw.tween_property(n, "scale", Vector2.ONE * to, 0.14)


func _nudge(n: Control) -> void:
	var x := n.position.x
	var tw := create_tween()
	for d in [10, -8, 5, 0]:
		tw.tween_property(n, "position:x", x + d, 0.04)


func _select(i: int) -> void:
	if i == STALLS:
		selected = i
		var left := "%d free left. " % free_refresh if free_refresh > 0 else ""
		_say_npc("Refresh", left + "Redraw the items on sale. Tap the price to refresh." if free_refresh > 0 or refreshes > 0 else "No refresh left in this shop.")
		_redraw()
		_pop(cards[i]["root"])
		return
	if stock[i] == "" or sold[i]:
		return
	selected = i
	var it := _info(stock[i])
	_say_npc(it["n"], it["d"])
	_redraw()
	_pop(cards[i]["root"])


func _buy(i: int) -> void:
	var k: String = stock[i]
	if k == "" or sold[i]:
		return
	var it := _info(k)
	if _blocked(k):
		var why := "You are already at full health."
		if k == "face:bomb":
			why = "Already %d Bombs on your dice (max)." % Data.MAX_BOMB_FACES
		elif k.begins_with("relic:"):
			why = "You already have this relic."
		elif k == "box":
			why = "The box is empty: you have every relic."
		_tell(why)
		_nudge(cards[i]["plate"])
		return
	if main.gold < it["price"]:
		_tell("Not enough gold for %s (%d)." % [it["n"], it["price"]])
		_nudge(cards[i]["plate"])
		return
	if k == "forge":
		_open_forge(i)
		return
	if it["face"] != "":
		_open_carve(i, it["face"])
		return
	main.gold -= it["price"]
	if k.begins_with("relic:"):
		main.add_relic(k.substr(6))
		_tell("%s is yours for this run. %s." % [it["n"], Relics.text(k.substr(6))])
		_sold(i)
		return
	if k == "box":
		_open_box(i)
		return
	match k:
		"heal":
			var h: int = main.boosted("porridge", 12)
			main.hp = mini(main.hp_max, main.hp + h)
			_tell("Porridge: healed %d." % h)
		"mau":
			main.hp_max += 10
			main.hp = mini(main.hp_max, main.hp + 10)
			_tell("Blood: +10 max HP, healed 10.")
		_:
			main.pending[k] = main.pending.get(k, 0) + 1
			_tell("%s works on the next foe." % it["n"])
	_sold(i)


## Relics a Mystery Box can hold: not owned and not on another stall right now.
func _box_pool() -> Array:
	var shown := stock.filter(func(x): return x.begins_with("relic:")).map(func(x): return x.substr(6))
	return Relics.left(main.relics, shown)


## Mystery Box bought: the stall turns into the relic inside (flip, sparks), and it's yours.
func _open_box(i: int) -> void:
	var pool := _box_pool()
	var r: String = pool.pick_random()
	stock[i] = "relic:" + r
	main.add_relic(r)
	var rel: Dictionary = Relics.RELICS[r]
	_say_npc("%s%s!" % ["Rare! " if rel["rare"] else "", rel["n"]], Relics.text(r) + ".")
	var ic: Control = cards[i]["icon"]
	ic.pivot_offset = ic.size / 2
	var tw := create_tween()
	tw.tween_property(ic, "scale:x", 0.0, 0.12)
	tw.tween_callback(func(): ic.texture = Relics.icon(r))
	tw.tween_property(ic, "scale:x", 1.0, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var card: Control = cards[i]["root"]
	_carve_sparks(card.global_position + card.size * card.scale / 2, card.size.x * card.scale.x, get_child(0))
	if main.shot_dir != "":
		print("[shop] box held ", r, " | gold ", main.gold)
	sold[i] = true
	selected = -1
	await tw.finished
	_redraw()
	_pop(cards[i]["plate"])


func _sold(i: int) -> void:
	sold[i] = true
	selected = -1
	_redraw()
	_pop(cards[i]["plate"])
	if main.shot_dir != "":
		print("[shop] ", bubble_text.text, " | gold ", main.gold)


func _on_refresh() -> void:
	var rprice: int = main.price(REFRESH_PRICE)
	if free_refresh > 0:
		free_refresh -= 1
	elif refreshes <= 0 or main.gold < rprice:
		_nudge(cards[STALLS]["plate"])
		_tell("No refresh left in this shop." if refreshes <= 0 else "Not enough gold to refresh (%d)." % rprice)
		return
	else:
		refreshes -= 1
		main.gold -= rprice
	_pop(cards[STALLS]["plate"])
	_roll_stock()
	for c in cards:
		_pop(c["root"])


## Bottom buttons of the SHOP view (npc.gd gives them other jobs).
func _on_left() -> void:
	_set_view("enchant")


func _on_right() -> void:
	_on_next(btn_right)


func _on_next(b: Control) -> void:
	var tw := create_tween()
	tw.tween_property(get_child(0), "modulate:a", 0.0, 0.2)
	await tw.finished
	done.emit()
	queue_free()


# ---------- Enchant: permanent gem upgrades ----------

## Gold card per upgrade (3 a row, scrolling), level pips on the card, gem price plank under it.
func _build_enchant(root: Control) -> void:
	_ench_view = ScrollContainer.new()
	_ench_view.position = Vector2(0, FLOOR_Y)
	_ench_view.size = Vector2(720, 1280 - FLOOR_Y)
	_ench_view.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_ench_view.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_ench_view.visible = false
	root.add_child(_ench_view)
	_ench_cards = Control.new()
	_ench_cards.mouse_filter = Control.MOUSE_FILTER_PASS
	_ench_view.add_child(_ench_cards)
	var rows := ceili(Data.META.size() / 3.0)
	# Room under the last plank so it can scroll clear of the bottom buttons.
	var last := (ENCH_ROW_Y + (rows - 1) * ENCH_ROW_STEP + ENCH_PLANK_DY + PLANK.y) * K - FLOOR_Y
	_ench_cards.custom_minimum_size = Vector2(720, last + 130)


## Card art for an upgrade with `mx` levels, and the centre of each pip hole (card px).
## frame-5 has five holes, frame-2 two; three levels use frame-5 with the outer holes painted over.
## Hole = centre x, y and diameter (card px, measured on the png): frame-5's holes sit on an arc,
## the middle one is the biggest.
const HOLES_5 := [Vector3(77.7, 320.1, 41), Vector3(127.7, 329.4, 39), Vector3(181.1, 334.8, 49), Vector3(234.1, 328.8, 39), Vector3(283.9, 319.4, 41)]
const HOLES_2 := [Vector3(132.7, 329, 46), Vector3(189, 329, 46)]
static var _frame3: Texture2D

func _ench_frame(mx: int) -> Dictionary:
	if mx == 2:
		return {"tex": load(UI + "shop/enchant/frame-2.png"), "holes": HOLES_2, "dy": 6.0}
	if mx == 3:
		if _frame3 == null:
			var img: Image = load(UI + "shop/enchant/frame-5.png").get_image()
			img.decompress()
			var src: Image = load(UI + "shop/enchant/frame-2.png").get_image()
			src.decompress()
			# Cover each outer hole with the plain pattern of frame-2's pip row (same shade there),
			# blended in with a soft round edge.
			for pair in [[HOLES_5[0], Vector2(72, 326)], [HOLES_5[4], Vector2(252, 326)]]:
				var h: Vector3 = pair[0]
				var from: Vector2 = pair[1]
				for y in range(-26, 27):
					for x in range(-26, 27):
						var r := Vector2(x, y).length()
						if r > 26:
							continue
						var w := clampf((26.0 - r) / 6.0, 0.0, 1.0)
						var p := Vector2i(int(h.x) + x, int(h.y) + y)
						var c := img.get_pixelv(p).lerp(src.get_pixelv(Vector2i(int(from.x) + x, int(from.y) + y)), w)
						img.set_pixelv(p, c)
			_frame3 = ImageTexture.create_from_image(img)
		return {"tex": _frame3, "holes": HOLES_5.slice(1, 4), "dy": 0.0}
	return {"tex": load(UI + "shop/enchant/frame-5.png"), "holes": HOLES_5, "dy": 0.0}


## Build the cards once (taps must never free the button being pressed); _ench_redraw only updates them.
var _ench_ui := {}  # id -> {card, pips, plate}
## Die on the Extra Die card: shows how many dice you have (3 + its level).
var _ench_die: Dice3D

func _ench_build() -> void:
	for n in Data.META.size():
		var u: Dictionary = Data.META[n]
		var id: String = u["id"]
		var mx: int = u["max"]
		var pos := _d(ENCH_X[n % 3], ENCH_ROW_Y + (n / 3) * ENCH_ROW_STEP) - Vector2(0, FLOOR_Y)
		var fr := _ench_frame(mx)
		var tex: Texture2D = fr["tex"]
		var s := K
		var card := Control.new()
		card.size = tex.get_size() * s
		card.position = pos + _d((ENCH_FULL_W - tex.get_width()) / 2.0, fr["dy"])
		card.pivot_offset = card.size / 2
		card.mouse_filter = Control.MOUSE_FILTER_PASS
		_ench_cards.add_child(card)
		var art := TextureRect.new()
		art.texture = tex
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_SCALE
		art.size = card.size
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Maxed: gold light round the card, breathing (behind the art), and a shine sweeping over it.
		var halo := TextureRect.new()
		halo.texture = tex
		halo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		halo.stretch_mode = TextureRect.STRETCH_SCALE
		halo.size = card.size * GLOW_GROW
		halo.position = -(halo.size - card.size) / 2
		halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var hm := _glow_mat()
		hm.set_shader_parameter("strength", 1.25)
		hm.set_shader_parameter("pulse", 0.35)
		halo.material = hm
		card.add_child(halo)
		card.add_child(art)
		# Icon in the pattern above the pips (a small die for Extra Die).
		var mid := Vector2(tex.get_width() / 2.0, tex.get_height() * 0.4) * s
		if id == "dice":
			var d := Dice3D.new()
			d.size = 104.0
			d.position = mid
			card.add_child(d)
			d.show_face("kiem")
			_ench_die = d
		else:
			var ic := _tex("", mid - Vector2(68, 68), Vector2(136, 136), card, true)
			ic.texture = Upgrades.icon_for(id)
			if id == "discount":
				# Coin with a price cut on it, so it doesn't read as More Gold.
				ic.modulate = Color(0.85, 0.85, 0.85)
				var pct := _label("−%", mid - Vector2(68, 38), Vector2(136, 76), 58, card, 12)
				pct.add_theme_color_override("font_color", Color("ff6b5a"))
		var pips := []
		for p in fr["holes"].size():
			# Gold pip over the hole, a touch bigger so no dark rim shows round it.
			var h: Vector3 = fr["holes"][p]
			var pt := _tex("shop/enchant/point.png", Vector2.ZERO, Vector2(h.z, h.z) * 1.06 * s, card, true)
			pt.position = Vector2(h.x, h.y) * s - pt.size / 2
			pips.append(pt)
		var shine := TextureRect.new()
		shine.texture = tex
		shine.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		shine.stretch_mode = TextureRect.STRETCH_SCALE
		shine.size = card.size
		shine.mouse_filter = Control.MOUSE_FILTER_IGNORE
		shine.material = _shine_mat(n * 0.37)
		card.add_child(shine)
		_tap(card).pressed.connect(_ench_select.bind(id))
		var plate := _plank(_ench_cards, pos + _d(ENCH_PLANK_DX, ENCH_PLANK_DY), "icon-diamond.png")
		plate["btn"].pressed.connect(_ench_buy.bind(id))
		_ench_ui[id] = {"card": card, "pips": pips, "plate": plate, "halo": halo, "shine": shine}
	_apply_font(_ench_cards)


func _ench_redraw() -> void:
	if _ench_ui.is_empty():
		_ench_build()
	gem_lbl.text = str(main.gems)
	for u in Data.META:
		var id: String = u["id"]
		var e: Dictionary = _ench_ui[id]
		var l: int = main.mlv(id)
		var mx: int = u["max"]
		if id == "dice" and _ench_die:
			_ench_die.show_number(3 + l)
		for p in e["pips"].size():
			e["pips"][p].visible = p < l
		e["card"].modulate = Color(1.12, 1.08, 0.95) if _ench_sel == id else Color.WHITE
		e["halo"].visible = l >= mx
		e["shine"].visible = l >= mx
		var plate: Dictionary = e["plate"]
		if l >= mx:
			_plank_text(plate["lbl"], plate["coin"], "MAX", Color("9fd8ff"), false)
		else:
			var cost: int = u["cost"][l]
			_plank_text(plate["lbl"], plate["coin"], str(cost), Color.WHITE if main.gems >= cost else RED)
	_refund_btn.modulate = Color.WHITE if main.meta_spent > 0 else DISABLED


func _set_view(v: String) -> void:
	if v == view:
		return
	view = v
	_refund_armed = false
	_ench_sel = ""
	selected = -1
	var en := v == "enchant"
	var fo := v == "forge"
	var sh := not en and not fo
	if en:
		_ench_view.scroll_vertical = 0
		_ench_redraw()
	elif fo:
		_forge_view.scroll_vertical = 0
		_forge_redraw()
	else:
		_forge_sel = ""
		_redraw()
	for pair in [[_shop_view, sh], [_ench_view, en], [_forge_view, fo], [_shop_btns, sh], [_ench_btns, en], [_forge_btns, fo]]:
		var n: Control = pair[0]
		n.visible = pair[1]
		if pair[1]:
			n.modulate.a = 0.0
			create_tween().tween_property(n, "modulate:a", 1.0, 0.18)
	_say_default()


func _ench_text(id: String) -> Array:
	var u := Upgrades.meta_of(id)
	var l: int = main.mlv(id)
	var mx: int = u["max"]
	var t := "%s. Now: %s" % [Upgrades.en_sub(id), Upgrades.fx_text(id, l)]
	if l < mx:
		t += " → %s" % Upgrades.fx_text(id, l + 1)
	return ["%s  %d/%d" % [Upgrades.en_name(id), l, mx], t]


func _ench_card(id: String) -> Control:
	return _ench_ui[id]["card"]


func _ench_plank(id: String) -> Control:
	return _ench_ui[id]["plate"]["btn"]


func _ench_select(id: String) -> void:
	_refund_armed = false
	_ench_sel = id
	_ench_redraw()
	var t := _ench_text(id)
	_say_npc(t[0], t[1])
	_pop(_ench_card(id))


func ench_buy(id: String) -> bool:
	var u := Upgrades.meta_of(id)
	var l: int = main.mlv(id)
	if u.is_empty() or l >= u["max"] or main.gems < u["cost"][l]:
		return false
	var hp_lv: int = main.mlv("hp")
	var c: int = u["cost"][l]
	main.gems -= c
	main.meta_spent += c
	main.meta_lv[id] = l + 1
	if id == "reroll":
		free_refresh += 1
	main.meta_changed(hp_lv)
	return true


func _ench_buy(id: String) -> void:
	_refund_armed = false
	var u := Upgrades.meta_of(id)
	var l: int = main.mlv(id)
	if l >= u["max"]:
		_tell("%s is already at max level." % Upgrades.en_name(id))
		_nudge(_ench_plank(id))
		return
	if not ench_buy(id):
		_tell("Not enough Memory Shards for %s (%d)." % [Upgrades.en_name(id), u["cost"][l]])
		_nudge(_ench_plank(id))
		return
	_ench_sel = id
	_ench_redraw()
	var t := _ench_text(id)
	_say_npc(t[0], "Enchanted! " + t[1])
	_pop(_ench_card(id))
	_pop(_ench_plank(id))
	_redraw()


## REFUND ALL: the first tap asks in the chat box, the second gives every gem back.
func _on_refund() -> void:
	if main.meta_spent <= 0:
		_tell("Nothing to refund yet.")
		_nudge(_refund_btn)
		return
	if not _refund_armed:
		_refund_armed = true
		_say_npc("Refund all?", "Every upgrade goes back to level 0 and you get %d Memory Shards back. Tap REFUND ALL again to do it." % main.meta_spent)
		_pop(_refund_btn)
		return
	var back: int = main.meta_spent
	ench_refund()
	_say_npc("Refunded", "%d Memory Shards back. All upgrades are level 0 again." % back)


func ench_refund() -> void:
	var hp_lv: int = main.mlv("hp")
	main.gems += main.meta_spent
	main.meta_spent = 0
	main.meta_lv = {}
	free_refresh = 0
	_refund_armed = false
	main.meta_changed(hp_lv)
	_ench_redraw()
	_redraw()


# ---------- Pickers (forge, carve): dim background, gold box; tap outside to cancel ----------

func _show_picker() -> void:
	_apply_font(forge_layer)
	forge_layer.visible = true


## Forge level text: old -> new value.
func _lv_text(k: String) -> String:
	var up: float = Data.FACES[k]["up"]
	var v: float = main.face_val(k)
	match k:
		"bomb":
			var l: int = main.bomb_lv()
			return "radius %s → %s" % [Data.BOMB_R[l], Data.BOMB_R[mini(l + 1, Data.BOMB_R.size() - 1)]]
		"set":
			return "×%s → ×%s" % [("%.2f" % v).rstrip("0").rstrip("."), ("%.2f" % (v + up)).rstrip("0").rstrip(".")]
		"choang", "tangphep", "tangvl":
			return "%d%% → %d%%" % [int(v), int(v + up)]
		"bua":
			return "%d → %d, stun %d%% → %d%%" % [int(v), int(v + up), main.hammer_stun(), main.hammer_stun() + 5]
		"daodoc":
			return "%d → %d, poison %d → %d" % [int(v), int(v + up), main.knife_poison(), main.knife_poison() + 1]
	return "%d → %d" % [int(round(v)), int(round(v + up))]


func _can_level(k: String) -> bool:
	if k == "bomb":
		return main.bomb_lv() < Data.BOMB_R.size() - 1
	return Data.FACES.has(k) and Data.FACES[k]["up"] > 0


## Forge view, laid out like the shop: one stone stall per face kind on your dice (fixed order,
## Dice3D.FACE_EN), level change on top of the stall, how many you have on its corner, forge price
## on the plank under it (MAX when it can't go higher). Tap a stall to read it, tap its price to forge:
## every face of that kind goes up 1 level. BACK returns to the shop unpaid.
var _forge_view: ScrollContainer
var _forge_cards: Control
var _forge_btns: Control
var _forge_ui := {}  # face -> {card, glow, icon, lv, plate}
var _forge_sel := ""
var _forging := false
## Level text on top of a forge stall: cap top / cap height (demo px).
const FORGE_LV_CAP_TOP := 26.0
const FORGE_LV_CAP := 30.0

func _build_forge(root: Control) -> void:
	_forge_view = ScrollContainer.new()
	_forge_view.position = Vector2(0, FLOOR_Y)
	_forge_view.size = Vector2(720, 1280 - FLOOR_Y)
	_forge_view.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_forge_view.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_forge_view.visible = false
	root.add_child(_forge_view)
	_forge_cards = Control.new()
	_forge_cards.mouse_filter = Control.MOUSE_FILTER_PASS
	_forge_view.add_child(_forge_cards)


func _forge_kinds() -> Array:
	var have := {}
	for d in main.dice_faces:
		for k in d:
			if Data.FACES.has(k) and (Data.FACES[k]["up"] > 0 or k == "bomb"):
				have[k] = have.get(k, 0) + 1
	var out := []
	for k in Dice3D.FACE_EN:
		if have.has(k):
			out.append(k)
	for k in have:
		if not k in out:
			out.append(k)
	return out


func _face_count(k: String) -> int:
	var n := 0
	for d in main.dice_faces:
		n += d.count(k)
	return n


## Stalls are rebuilt each time the forge opens (never while one of its buttons is being pressed).
func _forge_build() -> void:
	for c in _forge_cards.get_children():
		c.queue_free()
	_forge_ui = {}
	var kinds := _forge_kinds()
	var step := ROW_Y[1] - ROW_Y[0]
	for n in kinds.size():
		var k: String = kinds[n]
		var pos := _d(COL_X[n % 3], ROW_Y[0] + (n / 3) * step) - Vector2(0, FLOOR_Y)
		var card := Control.new()
		card.position = pos
		card.size = CELL * K
		card.pivot_offset = card.size / 2
		card.mouse_filter = Control.MOUSE_FILTER_PASS
		_forge_cards.add_child(card)
		_tex("shop/frame-stone.png", Vector2.ZERO, card.size, card)
		var icon := TextureRect.new()
		icon.texture = Dice3D.face_icon(k)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.size = Vector2(ICON, ICON) * K * 0.86
		icon.position = (card.size - icon.size) / 2.0 + Vector2(0, (ICON_DY + 18) * K)
		icon.pivot_offset = icon.size / 2
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var glow := TextureRect.new()
		glow.texture = icon.texture
		glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		glow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		glow.size = icon.size * GLOW_GROW
		glow.position = icon.position - (glow.size - icon.size) / 2.0
		glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		glow.material = _glow_mat()
		glow.visible = false
		card.add_child(glow)
		card.add_child(icon)
		var lv := _label("", Vector2.ZERO, Vector2(card.size.x, 10), 10, card, 10)
		_cap(lv, FORGE_LV_CAP_TOP, FORGE_LV_CAP)
		lv.add_theme_color_override("font_color", TEXT)
		lv.add_theme_color_override("font_outline_color", TEXT_OUTLINE)
		# How many of this face you have, on the stall's bottom-right corner.
		var cnt := _label("×%d" % _face_count(k), Vector2(card.size.x - 92, card.size.y - 92), Vector2(80, 44), 30, card, 10)
		cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		cnt.add_theme_color_override("font_color", TEXT)
		cnt.add_theme_color_override("font_outline_color", TEXT_OUTLINE)
		_tap(card).pressed.connect(_forge_select.bind(k))
		var plate := _plank(_forge_cards, pos + Vector2(PLANK_DX * K, PLANK_DY * K), "icon-coin.png")
		plate["btn"].pressed.connect(_forge_buy.bind(k))
		_forge_ui[k] = {"card": card, "glow": glow, "icon": icon, "lv": lv, "plate": plate}
	var rows := ceili(kinds.size() / 3.0)
	var last := (ROW_Y[0] + (rows - 1) * step + PLANK_DY + PLANK.y) * K - FLOOR_Y
	_forge_cards.custom_minimum_size = Vector2(720, last + 130)
	_apply_font(_forge_cards)


func _forge_lv_line(k: String) -> String:
	var l: int = main.lv.get(k, 0) + 1
	return "Lv %d  MAX" % l if not _can_level(k) else "Lv %d → %d" % [l, l + 1]


func _forge_redraw() -> void:
	gold_lbl.text = str(main.gold)
	var cost: int = main.price(ITEMS["forge"]["price"])
	if _glow_tw:
		_glow_tw.kill()
	for k in _forge_ui:
		var e: Dictionary = _forge_ui[k]
		e["lv"].text = _forge_lv_line(k)
		var plate: Dictionary = e["plate"]
		var can := _can_level(k)
		if not can:
			_plank_text(plate["lbl"], plate["coin"], "MAX", Color("9fd8ff"), false)
		else:
			_plank_text(plate["lbl"], plate["coin"], str(cost), Color.WHITE if main.gold >= cost else RED)
		e["card"].modulate = Color.WHITE if can else DISABLED
		var g: TextureRect = e["glow"]
		g.visible = k == _forge_sel
		if g.visible:
			var m: ShaderMaterial = g.material
			_glow_tw = create_tween().set_loops()
			_glow_tw.tween_method(func(v: float): m.set_shader_parameter("strength", v), 1.0, 1.8, 0.5).set_trans(Tween.TRANS_SINE)
			_glow_tw.tween_method(func(v: float): m.set_shader_parameter("strength", v), 1.8, 1.0, 0.5).set_trans(Tween.TRANS_SINE)


func _forge_text(k: String) -> Array:
	var name: String = Dice3D.FACE_EN.get(k, k)
	var n := _face_count(k)
	var title := "%s  %s" % [name, _forge_lv_line(k)]
	if not _can_level(k):
		return [title, "Your %d %s face%s: %s. Already at max level." % [n, name, "" if n == 1 else "s", main.face_text(k)]]
	return [title, "Your %d %s face%s: %s. Tap the price to forge." % [n, name, "" if n == 1 else "s", _lv_text(k)]]


## Forge bought from stall i: switch the shop to the forge view. Paid only on a pick.
func _open_forge(i: int) -> void:
	_paying = i
	_forge_sel = ""
	_forge_build()
	_set_view("forge")


func _forge_back() -> void:
	if _forging:
		return
	_paying = -1
	_set_view("shop")


func _forge_select(k: String) -> void:
	if _forging:
		return
	_forge_sel = k
	_forge_redraw()
	var t := _forge_text(k)
	_say_npc(t[0], t[1])
	_pop(_forge_ui[k]["card"])


func _forge_buy(k: String) -> void:
	if _forging:
		return
	var plank: Control = _forge_ui[k]["plate"]["btn"]
	if not _can_level(k):
		_tell("%s is already at max level." % Dice3D.FACE_EN.get(k, k))
		_nudge(plank)
		return
	var cost: int = main.price(ITEMS["forge"]["price"])
	if main.gold < cost:
		_tell("Not enough gold to forge (%d)." % cost)
		_nudge(plank)
		return
	_forge(_paying, k)


func _icon(parent: Control, tex: Texture2D, pos: Vector2, size: float) -> TextureRect:
	var ic := TextureRect.new()
	ic.texture = tex
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.position = pos
	ic.size = Vector2(size, size)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(ic)
	return ic


## Forge face k (stall i paid): the stall shows the new level with a bump and gold sparks, holds a
## moment, then the shop comes back with that stall sold.
func _forge(i: int, k: String) -> void:
	if _forging:
		return
	_forging = true
	var before := _lv_text(k)
	main.gold -= main.price(ITEMS["forge"]["price"])
	main.lv[k] = main.lv.get(k, 0) + 1
	var msg := "%s levelled up: %s" % [Dice3D.FACE_EN.get(k, k), before]
	_forge_sel = k
	_forge_redraw()
	_say_npc("Forged!", msg)
	if _forge_ui.has(k):
		var e: Dictionary = _forge_ui[k]
		var ic: Control = e["icon"]
		var bump := create_tween()
		bump.tween_property(ic, "scale", Vector2.ONE * 1.18, 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		bump.tween_property(ic, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_pop(e["plate"]["btn"])
		var card: Control = e["card"]
		_carve_sparks(card.global_position + card.size / 2, card.size.x * 0.8, get_child(0))
		if main.shot_dir != "":
			get_tree().create_timer(0.15).timeout.connect(main._snap.bind("forge_done"))
		await get_tree().create_timer(0.9).timeout
	_forging = false
	_paying = -1
	_set_view("shop")
	_tell(msg)
	_sold(i)


## Carve screen, like the "your dice" review: three big dice, drag one to turn it. The face on top
## of the die you touched last is the one to replace; CARVE confirms, CANCEL (or tapping the shade) backs out.
## Paid only on CARVE.
const CARVE_SPOTS := [Vector2(206, 560), Vector2(514, 560), Vector2(360, 820)]
## Once a die is touched it zooms to the middle; the other two shrink to the sides below it.
const CARVE_SIZE := 200.0
const CARVE_BIG := 300.0
const CARVE_BIG_AT := Vector2(360, 665)
const CARVE_SMALL := 110.0
## Carve dice sit nearly square to the view (a small turn keeps them 3D) so the icons read upright.
const CARVE_TURN := Dice3D.VIEW_TURN
## Seconds for a die to move to the middle / the sides when another one is picked.
const CARVE_MOVE := 0.42
const CARVE_SIDE := [Vector2(90, 890), Vector2(630, 890)]
var _cv_focus := -1
var _cv_dice: Array = []
var _cv_grab: Dice3D = null
var _cv_moved := 0.0
var _cv_sel := -1      # die picked
var _cv_slot := -1     # face index on it
var _cv_face := ""     # new face being bought
var _cv_stall := -1
var _cv_label: Label
var _cv_tw: Tween
var _cv_ok: TextureButton
var _cv_tally: FaceTally
## Carve screen rows under the dice: picked-face line, face counts, CARVE, CANCEL.
const CARVE_LABEL_Y := 945.0
const CARVE_TALLY_Y := 996.0
const CARVE_OK_Y := 1072.0
const CARVE_CANCEL_Y := 1184.0


func _open_carve(i: int, k: String) -> void:
	_paying = i
	_cv_stall = i
	_cv_face = k
	_cv_sel = -1
	_cv_slot = -1
	_cv_dice = []
	_cv_focus = -1
	for c in forge_layer.get_children():
		c.queue_free()
	var dim := ColorRect.new()
	dim.size = forge_layer.size
	# Same blurred dark shade as the review screen.
	var bm := ShaderMaterial.new()
	bm.shader = preload("res://shaders/blur_dim.gdshader")
	dim.material = bm
	dim.gui_input.connect(_carve_input)
	forge_layer.add_child(dim)
	_label("CARVE %s" % Dice3D.FACE_EN.get(k, k).to_upper(), Vector2(0, 150), Vector2(720, 56), 46, forge_layer, 12).add_theme_color_override("font_color", Color("ffd665"))
	var nw := _icon(forge_layer, Dice3D.face_icon(k), Vector2(310, 214), 100)
	nw.modulate = Color.WHITE
	var d := _label(main.face_text(k), Vector2(40, 316), Vector2(640, 64), 24, forge_layer, 6)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.add_theme_color_override("font_color", Color("4fe0a2"))
	_label("Drag a die to turn it. The face on top gets replaced.", Vector2(40, 378), Vector2(640, 36), 22, forge_layer, 6).add_theme_color_override("font_color", Color("c9b8a0"))
	var holder := Node2D.new()
	forge_layer.add_child(holder)
	for n in main.dice_faces.size():
		var die := Dice3D.new()
		die.faces = main.dice_faces[n].duplicate()
		die.size = CARVE_BIG  # render target sized for the zoomed view, so it stays sharp
		var lay := Dice3D.spread(main.dice_faces.size(), CARVE_SPOTS[0].y)
		die.position = lay["pos"][n]
		holder.add_child(die)
		die.size = minf(CARVE_SIZE, lay["size"])
		die.show_index(0, CARVE_TURN)
		_cv_dice.append(die)
	_cv_label = _label("Pick a face", Vector2(40, CARVE_LABEL_Y), Vector2(640, 44), 30, forge_layer, 8)
	# Every face kind on your dice with its count; previews the swap once a face is picked.
	_cv_tally = FaceTally.new()
	_cv_tally.position = Vector2(40, CARVE_TALLY_Y)
	_cv_tally.size = Vector2(640, FaceTally.CHIP)
	_cv_tally.mouse_filter = Control.MOUSE_FILTER_IGNORE
	forge_layer.add_child(_cv_tally)
	_cv_ok = TextureButton.new()
	_cv_ok.texture_normal = load(UI + "button-roll.png")
	_cv_ok.ignore_texture_size = true
	_cv_ok.stretch_mode = TextureButton.STRETCH_SCALE
	_cv_ok.size = Vector2(330, 110)
	_cv_ok.position = Vector2(195, CARVE_OK_Y)
	_cv_ok.pivot_offset = _cv_ok.size / 2
	_cv_ok.pressed.connect(_carve_confirm)
	forge_layer.add_child(_cv_ok)
	var ol := _label("CARVE", Vector2(0, -8), _cv_ok.size, 48, _cv_ok, 14)
	ol.add_theme_color_override("font_outline_color", Color(0.12, 0.03, 0.04))
	var cancel := Button.new()
	cancel.text = "CANCEL"
	cancel.flat = true
	cancel.focus_mode = Control.FOCUS_NONE
	cancel.position = Vector2(260, CARVE_CANCEL_Y)
	cancel.size = Vector2(200, 60)
	cancel.add_theme_font_size_override("font_size", 30)
	cancel.add_theme_color_override("font_color", Color("c9b8a0"))
	cancel.pressed.connect(_carve_cancel)
	forge_layer.add_child(cancel)
	_carve_update()
	_show_picker()


func _carve_cancel() -> void:
	forge_layer.visible = false
	_paying = -1
	_say_default()


## Press on a die and drag to turn it; letting go picks the face on top. A tap away from the dice does nothing.
func _carve_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			_cv_moved = 0.0
			_cv_grab = null
			for d in _cv_dice:
				if d.position.distance_to(e.position) < d.size * 0.65:
					_cv_grab = d
			if _cv_grab:
				_carve_focus(_cv_dice.find(_cv_grab))
		elif _cv_grab:
			carve_pick(_cv_dice.find(_cv_grab))
			_cv_grab = null
	elif e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT and _cv_grab:
		_cv_moved += e.relative.length()
		_cv_grab.drag(e.relative)
		# While turning, the highlight follows the face currently on top.
		_cv_grab.highlight_face(_cv_grab._top_index())


## Bring die n to the middle at full size; the others shrink to the sides, in their order.
func _carve_focus(n: int) -> void:
	if n == _cv_focus:
		return
	_cv_focus = n
	# Ease in and out (no jump at the start); the dice that leave the middle dim a little.
	if _cv_tw:
		_cv_tw.kill()
	_cv_tw = create_tween().set_parallel().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
	var side := 0
	for j in _cv_dice.size():
		var d: Dice3D = _cv_dice[j]
		var to: Vector2 = CARVE_BIG_AT
		var sz := CARVE_BIG
		var col := Color.WHITE
		if j != n:
			# Two others: the usual side spots; more (Thêm xúc xắc): spread along the same line.
			var m := _cv_dice.size() - 1
			to = CARVE_SIDE[side] if m <= 2 else Vector2(lerpf(CARVE_SIDE[0].x, CARVE_SIDE[1].x, float(side) / (m - 1)), CARVE_SIDE[0].y)
			sz = CARVE_SMALL
			col = Color(0.8, 0.8, 0.8)
			side += 1
		_cv_tw.tween_property(d, "position", to, CARVE_MOVE)
		_cv_tw.tween_property(d, "size", sz, CARVE_MOVE)
		_cv_tw.tween_property(d, "modulate", col, CARVE_MOVE)
		# The die being turned always draws on top of the others.
		d.z_index = 1 if j == n else 0


## Pick die n: it settles flat on its top face, which becomes the face to replace.
func carve_pick(n: int) -> void:
	var d: Dice3D = _cv_dice[n]
	for o in _cv_dice:
		if o != d:
			o.highlight_face(-1)
	_cv_sel = n
	_cv_slot = d._top_index()
	d.highlight_face(_cv_slot)
	d.snap_to(_cv_slot, CARVE_TURN)
	_carve_update()


func _carve_update() -> void:
	var ok := false
	if _cv_sel < 0:
		_cv_label.text = "Pick a face"
	else:
		var old: String = main.dice_faces[_cv_sel][_cv_slot]
		if old == _cv_face:
			_cv_label.text = "That face is already %s" % Dice3D.FACE_EN.get(old, old)
		else:
			_cv_label.text = "Die %d:  %s → %s" % [_cv_sel + 1, Dice3D.FACE_EN.get(old, old), Dice3D.FACE_EN.get(_cv_face, _cv_face)]
			ok = true
	_cv_label.add_theme_color_override("font_color", Color("f5e6c8") if ok else Color("c9b8a0"))
	_cv_ok.disabled = not ok
	_cv_ok.modulate = Color.WHITE if ok else DISABLED
	var delta := {}
	if ok:
		delta[_cv_face] = 1
		delta[main.dice_faces[_cv_sel][_cv_slot]] = -1
	_cv_tally.set_faces(main.dice_faces, delta)


func _carve_confirm() -> void:
	if _cv_ok.disabled:
		return
	_carve(_cv_stall, _cv_face, _cv_sel, _cv_slot)


## Carve: the chosen face changes on the big die (old icon out, new icon in, the die bumps and gold
## sparks fly), holds a moment, then the carve screen fades back to the shop.
var _cv_busy := false

func _carve(i: int, k: String, d: int, slot: int) -> void:
	if _cv_busy:
		return
	_cv_busy = true
	_cv_ok.disabled = true
	_cv_label.text = "Carved!"
	_cv_label.add_theme_color_override("font_color", Color("ffd665"))
	var die: Dice3D = _cv_dice[d]
	die.swap_face(slot, k)
	await get_tree().create_timer(0.14).timeout
	# New icon pops in: the die bumps and sparks fly off it.
	var bump := create_tween()
	bump.tween_property(die, "scale", Vector2.ONE * 1.08, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	bump.tween_property(die, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_carve_sparks(die.position, die.size)
	if main.shot_dir != "":
		get_tree().create_timer(0.12).timeout.connect(main._snap.bind("carve_swap"))
	await get_tree().create_timer(0.55).timeout
	var out := create_tween()
	out.tween_property(forge_layer, "modulate:a", 0.0, 0.2)
	await out.finished
	forge_layer.modulate.a = 1.0
	_cv_busy = false
	var old: String = main.dice_faces[d][slot]
	main.gold -= main.price(FACE_PRICE)
	main.dice_faces[d][slot] = k
	main.apply_dice_faces()
	main.fresh.erase(k)
	forge_layer.visible = false
	_paying = -1
	_tell("Carved %s on die %d (was %s)" % [Dice3D.FACE_EN.get(k, k), d + 1, Dice3D.FACE_EN.get(old, old)])
	_sold(i)


## Short burst of gold sparks around a die (carve done).
func _carve_sparks(at: Vector2, size: float, parent: Node = null) -> void:
	var p := CPUParticles2D.new()
	p.one_shot = true
	p.amount = 26
	p.lifetime = 0.55
	p.explosiveness = 0.95
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = size * 0.3
	p.direction = Vector2.UP
	p.spread = 180.0
	p.initial_velocity_min = 180.0
	p.initial_velocity_max = 420.0
	p.damping_min = 300.0
	p.damping_max = 500.0
	p.scale_amount_min = 3.0
	p.scale_amount_max = 7.0
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.95, 0.7, 1.0))
	g.set_color(1, Color(1.0, 0.7, 0.2, 0.0))
	p.color_ramp = g
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	p.material = m
	p.position = at
	(parent if parent else forge_layer).add_child(p)
	p.emitting = true
	get_tree().create_timer(1.0).timeout.connect(p.queue_free)


func _apply_font(n: Node) -> void:
	if n is Control:
		n.add_theme_font_override("font", FONT)
	for c in n.get_children():
		_apply_font(c)
