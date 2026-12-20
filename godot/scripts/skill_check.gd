extends CanvasLayer
## Skill check for the Weapons Master's weapons (npc.gd WEAPONS), when they fire at the start of
## a fight: a needle runs back and forth over a bar; tap anywhere to strike. The nearer the middle
## of the bands, the bigger the hit: GRAZE ×0.2 … CRITICAL ×4 (GRADES). The bands sit at a random
## spot on the bar each time. `finished` gives {m: multiplier, t: grade name, col: colour}.

signal finished(res: Dictionary)

const FONT := preload("res://assets/ui/font.tres")
## Half width of each band (share of the bar, from the band's middle), multiplier, name, colour.
## Outside all bands: the last entry.
const GRADES := [
	[0.035, 4.0, "CRITICAL!", Color("fff1a0")],
	[0.10, 2.0, "GREAT", Color("3cc860")],
	[0.19, 1.0, "GOOD", Color("e8c83a")],
	[0.30, 0.5, "WEAK", Color("e8852f")],
	[1.0, 0.2, "GRAZE", Color("8a3a32")],
]
const BAR := Rect2(70, 560, 580, 80)
## Seconds for the needle to cross the bar once.
const CROSS := 0.62

var _mid := 0.5
var _t := 0.0
var _running := false
var _bar: Control
var _needle: ColorRect
## Test: stop by itself after this many seconds (< 0: wait for a tap).
var auto_stop := -1.0


func _init() -> void:
	layer = 18


## Weapon name and icon on top; returns when the player struck.
func play(title: String, icon: Texture2D, what: String) -> Dictionary:
	_mid = randf_range(0.3, 0.7)
	var root := Control.new()
	root.size = Vector2(720, 1280)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.gui_input.connect(_on_input)
	add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.size = root.size
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dim)
	var ic := TextureRect.new()
	ic.texture = icon
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.size = Vector2(130, 130)
	ic.position = Vector2(295, 300)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(ic)
	_label(root, title.to_upper(), 440, 56, Color("ffd665"))
	_label(root, what, 498, 28, Color("f6e6b4"))
	_bar = Control.new()
	_bar.position = BAR.position
	_bar.size = BAR.size
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.draw.connect(_draw_bar)
	root.add_child(_bar)
	_needle = ColorRect.new()
	_needle.color = Color.WHITE
	_needle.size = Vector2(10, BAR.size.y + 44)
	_needle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_needle)
	var hint := _label(root, "Tap to strike!", 690, 40, Color("f6e6b4"))
	var tw := hint.create_tween().set_loops()
	tw.tween_property(hint, "modulate:a", 0.4, 0.5)
	tw.tween_property(hint, "modulate:a", 1.0, 0.5)
	root.modulate.a = 0.0
	create_tween().tween_property(root, "modulate:a", 1.0, 0.18)
	_running = true
	var res: Dictionary = await finished
	return res


func _label(parent: Control, text: String, y: float, fs: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.position = Vector2(0, y)
	l.size = Vector2(720, fs * 1.4)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 12)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


## Bands from the outside in, each drawn over the wider one; dark frame round the bar.
func _draw_bar() -> void:
	var w := BAR.size.x
	var h := BAR.size.y
	_bar.draw_rect(Rect2(-8, -8, w + 16, h + 16), Color("8c7a26"))
	for i in range(GRADES.size() - 1, -1, -1):
		var g: Array = GRADES[i]
		var a := clampf(_mid - g[0], 0.0, 1.0) * w
		var b := clampf(_mid + g[0], 0.0, 1.0) * w
		_bar.draw_rect(Rect2(a, 0, b - a, h), g[3])


func needle_at() -> float:
	return pingpong(_t / CROSS, 1.0)


func grade_at(x: float) -> Array:
	var d := absf(x - _mid)
	for g in GRADES:
		if d <= g[0]:
			return g
	return GRADES[-1]


func _process(delta: float) -> void:
	if not _running:
		return
	_t += delta
	_needle.position = BAR.position + Vector2(needle_at() * BAR.size.x - _needle.size.x / 2, -22)
	if auto_stop >= 0.0 and _t >= auto_stop:
		_stop()


func _on_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		_stop()


func _stop() -> void:
	if not _running:
		return
	_running = false
	var g := grade_at(needle_at())
	_needle.color = g[3]
	var root: Control = get_child(0)
	var l := _label(root, g[2], 770, 84, g[3])
	l.pivot_offset = Vector2(360, 60)
	l.scale = Vector2(0.4, 0.4)
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "scale", Vector2.ONE * (1.25 if g[1] >= 4.0 else 1.0), 0.25)
	_label(root, "×%s" % ("%.1f" % g[1]).rstrip("0").rstrip("."), 880, 48, Color.WHITE)
	await get_tree().create_timer(0.9).timeout
	var out := create_tween()
	out.tween_property(root, "modulate:a", 0.0, 0.2)
	await out.finished
	finished.emit({"m": g[1], "t": g[2], "col": g[3]})
	queue_free()
