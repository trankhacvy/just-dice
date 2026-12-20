extends Node2D
## Set celebration, kept small: light pillars, rings and sparks on the dice in the set, and one
## short line of text over them (TRIPLE ×3 / MEGA ×4 / JACKPOT ×5). The multiplier itself shows
## on the face card it applies to (main.gd: only the last face of a set is multiplied).
## play() returns once the show has peaked (the game goes on while it fades away).

const W := 720.0
const GOLD := Color(1.0, 0.84, 0.25)
## Per tier (1 = three of a kind, 2 = four, 3 = five or more).
const WORDS := ["", "TRIPLE", "MEGA", "JACKPOT"]
const TEXT_SIZE := 40
const HOLD := [0.0, 0.45, 0.55, 0.65]   ## seconds from the burst until play() returns
const SHAKE := [0.0, 3.0, 5.0, 7.0]

var tier := 1
var _add := CanvasItemMaterial.new()
var _font: Font


func _init() -> void:
	_add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	z_index = 200


## mult: the set multiplier; spots: screen positions of the dice in the set; tray: the tray rect;
## coin: unused (kept for the call); font: the game font; shake: camera shake callback (amount).
func play(mult: float, spots: Array, _tray: Rect2, _coin: Texture2D, font: Font, shake: Callable) -> void:
	tier = 3 if mult >= 5.0 else (2 if mult >= 4.0 else 1)
	_font = font
	for p in spots:
		_beam(p)
	shake.call(SHAKE[tier])
	# One line over the set: "TRIPLE ×3".
	var top := Vector2(360, 9999)
	var sx := 0.0
	for p in spots:
		sx += p.x
		top.y = minf(top.y, p.y)
	if not spots.is_empty():
		top.x = sx / spots.size()
	_line("%s ×%s" % [WORDS[tier], ("%.1f" % mult).rstrip("0").rstrip(".")], top + Vector2(0, -90))
	await get_tree().create_timer(HOLD[tier]).timeout
	var out := create_tween()
	out.tween_interval(0.25)
	out.tween_property(self, "modulate:a", 0.0, 0.25)
	out.tween_callback(queue_free)


## Small gold text that pops in over the dice and drifts up a little.
func _line(text: String, at: Vector2) -> void:
	var lb := _label(text, TEXT_SIZE, GOLD, 8)
	var n := Node2D.new()
	n.position = at
	lb.position = -lb.size / 2.0
	n.add_child(lb)
	add_child(n)
	n.scale = Vector2(0.3, 0.3)
	var tw := n.create_tween().set_parallel()
	tw.tween_property(n, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(n, "position:y", at.y - 24.0, 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


static var _dot_tex: Texture2D

static func _dot() -> Texture2D:
	if _dot_tex:
		return _dot_tex
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.35, Color(1, 1, 1, 0.55))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 64
	t.height = 64
	_dot_tex = t
	return t


## A short pillar of light rising from a die, a ring bursting out and a pop of star sparks.
func _beam(p: Vector2) -> void:
	var b := Sprite2D.new()
	b.texture = _dot()
	b.material = _add
	b.modulate = Color(1, 0.85, 0.4, 0.95)
	b.position = p + Vector2(0, -110)
	b.scale = Vector2(0.2, 5.0)
	add_child(b)
	var tw := b.create_tween()
	tw.tween_property(b, "scale", Vector2(1.8, 6.5), 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(b, "scale", Vector2(1.1, 6.5), 0.3)
	tw.parallel().tween_property(b, "modulate:a", 0.45, 0.3)
	var core := Sprite2D.new()
	core.texture = _dot()
	core.material = _add
	core.modulate = Color(1, 1, 1, 1)
	core.position = p
	core.scale = Vector2.ONE * 1.5
	add_child(core)
	var ct := core.create_tween().set_parallel()
	ct.tween_property(core, "scale", Vector2.ONE * 4.5, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	ct.tween_property(core, "modulate", Color(1, 0.8, 0.3, 0.6), 0.25)
	_ring(p, GOLD, 30.0, 110.0 + tier * 20.0, 0.4)
	_sparks(p, 10 + tier * 5, 380.0)


func _ring(p: Vector2, c: Color, r0: float, r1: float, dur: float) -> void:
	var ring := Node2D.new()
	ring.position = p
	ring.material = _add
	ring.set_meta("r", r0)
	ring.set_meta("a", 1.0)
	ring.draw.connect(func() -> void:
		var a: float = ring.get_meta("a")
		var r: float = ring.get_meta("r")
		ring.draw_arc(Vector2.ZERO, r, 0, TAU, 64, Color(c.r, c.g, c.b, a * 0.5), 22.0 * a + 2.0)
		ring.draw_arc(Vector2.ZERO, r, 0, TAU, 64, Color(1, 1, 1, a), 5.0 * a + 1.0))
	add_child(ring)
	var tw := ring.create_tween()
	tw.tween_method(func(k: float) -> void:
		ring.set_meta("r", lerpf(r0, r1, k))
		ring.set_meta("a", 1.0 - k)
		ring.queue_redraw(), 0.0, 1.0, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(ring.queue_free)


func _sparks(p: Vector2, n: int, speed: float) -> void:
	var s := CPUParticles2D.new()
	s.one_shot = true
	s.amount = n
	s.lifetime = 0.7
	s.explosiveness = 1.0
	s.spread = 180.0
	s.gravity = Vector2(0, 900)
	s.initial_velocity_min = speed * 0.4
	s.initial_velocity_max = speed
	s.damping_min = 200.0
	s.damping_max = 400.0
	s.scale_amount_min = 0.25
	s.scale_amount_max = 0.6
	s.texture = _dot()
	s.material = _add
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 0.9, 1))
	g.set_color(1, Color(1, 0.45, 0.1, 0))
	s.color_ramp = g
	s.position = p
	add_child(s)
	s.emitting = true


func _label(text: String, size: int, col: Color, outline: int) -> Label:
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_override("font", _font)
	lb.add_theme_font_size_override("font_size", size)
	lb.add_theme_color_override("font_color", col)
	lb.add_theme_color_override("font_outline_color", Color(0.25, 0.08, 0.02))
	lb.add_theme_constant_override("outline_size", outline)
	lb.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	lb.add_theme_constant_override("shadow_offset_x", 0)
	lb.add_theme_constant_override("shadow_offset_y", 8)
	lb.add_theme_constant_override("shadow_outline_size", outline)
	lb.reset_size()
	return lb
