class_name DuelUi
extends Object
## Mảnh giao diện dùng chung cho Dice Duel.

const GOLD := Color(1, 0.84, 0.45)
const CREAM := Color(0.97, 0.93, 0.88)
const DIM := Color(0.74, 0.67, 0.64)
const GOOD := Color("7dffa8")
const BAD := Color(1, 0.45, 0.4)
const INK := Color(0.09, 0.05, 0.04, 0.96)

## What the screens are laid out on. A taller phone shows more above and below it.
const STAGE := Vector2(720, 1280)
## Covers the tallest phone.
const BLEED := Rect2(0, -640, 720, 2560)

const FACE_KEYS := ["blank", "kiem", "phep", "khien", "hoi", "doc", "bomb"]
const FACE_TITLES := ["Blank", "Sword", "Magic", "Shield", "Heal", "Poison", "Bomb"]
const FACE_HINTS := ["Does nothing", "6 damage", "4 damage through shield", "+5 shield", "Heal 8",
	"3 poison a turn, 4 turns", "Rerolls the dice beside it"]

const PRESS_SCALE := 0.96
const PRESS_SECONDS := 0.1
const ENTER_SECONDS := 0.2


static func label(parent: Node, text: String, rect: Rect2, size: int, color := CREAM,
		align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var node := Label.new()
	node.text = text
	node.position = rect.position
	node.size = rect.size
	node.horizontal_alignment = align
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.add_theme_font_size_override("font_size", size)
	node.add_theme_color_override("font_color", color)
	node.add_theme_color_override("font_outline_color", Color(0.06, 0.02, 0.02))
	node.add_theme_constant_override("outline_size", maxi(6, size / 6))
	parent.add_child(node)
	return node


static func picture(parent: Node, texture: Texture2D, rect: Rect2,
		stretch := TextureRect.STRETCH_SCALE) -> TextureRect:
	var node := TextureRect.new()
	node.texture = texture
	node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	node.stretch_mode = stretch
	node.position = rect.position
	node.size = rect.size
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(node)
	return node


## Darkens the whole screen.
static func veil(parent: Node, color: Color) -> ColorRect:
	var node := ColorRect.new()
	node.color = color
	node.position = BLEED.position
	node.size = BLEED.size
	parent.add_child(node)
	return node


static func box(fill: Color, edge := Color.TRANSPARENT, width := 0, radius := 18) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(width)
	style.set_corner_radius_all(radius)
	return style


static func panel(parent: Node, rect: Rect2, style: StyleBox) -> Panel:
	var node := Panel.new()
	node.position = rect.position
	node.size = rect.size
	node.add_theme_stylebox_override("panel", style)
	parent.add_child(node)
	return node


## Vùng bấm trong suốt.
static func hit(parent: Node, rect: Rect2, action: Callable) -> Button:
	var node := Button.new()
	node.position = rect.position
	node.size = rect.size
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		node.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	node.pressed.connect(Audio.play.bind(Audio.Sound.CLICK))
	node.pressed.connect(action)
	parent.add_child(node)
	return node


## Nút vẽ bằng tranh, lún nhẹ khi bấm.
static func button(parent: Node, texture: Texture2D, rect: Rect2, text: String, size: int,
		action: Callable, disabled := false) -> TextureButton:
	var node := TextureButton.new()
	node.texture_normal = texture
	node.ignore_texture_size = true
	node.stretch_mode = TextureButton.STRETCH_SCALE
	node.position = rect.position
	node.size = rect.size
	node.pivot_offset = rect.size / 2
	node.disabled = disabled
	node.modulate = Color(0.55, 0.5, 0.5) if disabled else Color.WHITE
	node.pressed.connect(Audio.play.bind(Audio.Sound.CLICK))
	node.pressed.connect(action)
	node.button_down.connect(func(): press(node, PRESS_SCALE))
	node.button_up.connect(func(): press(node, 1.0))
	parent.add_child(node)
	label(node, text, Rect2(Vector2(0, -size * 0.1), rect.size), size, Color.WHITE)
	return node


static func press(node: Control, scale: float) -> void:
	node.create_tween().tween_property(node, "scale", Vector2.ONE * scale, PRESS_SECONDS) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## Chữ bấm được, cho hành động phụ.
static func link(parent: Node, text: String, rect: Rect2, action: Callable, size := 30) -> Button:
	var node := hit(parent, rect, action)
	label(node, text, Rect2(Vector2.ZERO, rect.size), size, DIM)
	return node


static func enter(node: Control) -> void:
	node.pivot_offset = Vector2(360, 640)
	node.scale = Vector2.ONE * 0.97
	node.modulate.a = 0.0
	var tween := node.create_tween().set_parallel().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "scale", Vector2.ONE, ENTER_SECONDS)
	tween.tween_property(node, "modulate:a", 1.0, ENTER_SECONDS)


## Ô vuông nhỏ hiện một mặt xúc xắc.
static func face(parent: Node, id: int, rect: Rect2, edge := Color(0, 0, 0, 0.7), width := 3) -> Panel:
	var key: String = FACE_KEYS[id]
	var back := panel(parent, rect, box(Dice3D.face_bg(key), edge, width, 14))
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if id != 0:
		var pad := rect.size * 0.08
		picture(back, Dice3D.face_icon(key), Rect2(pad, rect.size - pad * 2),
			TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	return back
