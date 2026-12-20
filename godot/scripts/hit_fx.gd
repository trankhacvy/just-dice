extends Node2D
## Player blows landing on the foe, drawn in code (no textures but a soft dot).
##   slash(dir)  physical (Kiếm, Hút máu, Sét on physical): a long thin straight streak shoots across the foe,
##               white core + warm edge, a flash and a thin cut line where it lands, sparks fly
##               along the cut.
##   cross()     magic (Phép, Sét on magic): a "+" of light bursts open on the foe, blue/purple
##               glow, a faint × behind it, a flash, a ring and small plus-shaped motes rising.
## Add it under the fx layer, set position to the hit point, call one of them; it frees itself.

# ---- Slash ----
const SLASH_LEN := 900.0        ## full length of the streak
const SLASH_ANGLE := 0.55       ## radians below horizontal (≈32°)
const SLASH_W := 9.0            ## thickness of the white core at its widest
const SLASH_GLOW_W := 20.0      ## thickness of the coloured edge behind it
const SLASH_IN := 0.08          ## head shoots across in this long
const SLASH_TAIL := 0.24        ## tail catches up (the streak is gone) by this time
const SLASH_HOLD := 0.04        ## full cut stays this long before the tail runs
const SLASH_CORE := Color(1, 1, 0.97)
const SLASH_GLOW := Color(1.0, 0.42, 0.1, 0.9)   ## normal blend, so it still edges the cut on the white-flashed foe
const SLASH_BLOOM := Color(1.0, 0.7, 0.35, 0.5)  ## wide additive bloom around it
const SLASH_BLOOM_W := 56.0
## The foe reacts (white flash + hitstop) once the head is this far across, so the cut is seen first.
const SLASH_HIT_AT := 0.55
const SLASH_SPARK := Color(1.0, 0.86, 0.5)

# ---- Cross ----
const CROSS_LEN := 330.0        ## half length of each beam of the "+"
const CROSS_W := 6.0            ## half thickness of the white core beam
const CROSS_GLOW_W := 18.0      ## half thickness of the glow beam
const CROSS_IN := 0.09          ## beams grow out in this long
const CROSS_HOLD := 0.06
const CROSS_OUT := 0.3          ## then thin out, stretch a little and fade
const CROSS_CORE := Color(0.93, 0.95, 1.0)
const CROSS_GLOW := Color(0.36, 0.42, 1.0, 0.8)
const CROSS_GLOW2 := Color(0.66, 0.36, 1.0, 0.55)

var _add := CanvasItemMaterial.new()


func _init() -> void:
	_add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD


# ================= Slash =================

## dir = 1 cuts from upper left to lower right, -1 from upper right to lower left.
## A long, straight, thin streak shoots across the foe through the hit point, then its tail
## catches up with the head and it is gone.
func slash(dir := 1) -> void:
	var u := Vector2.from_angle(SLASH_ANGLE if dir > 0 else PI - SLASH_ANGLE)
	var p0 := -u * SLASH_LEN / 2.0
	var p1 := u * SLASH_LEN / 2.0
	var bloom := _poly(SLASH_BLOOM, true)
	var glow := _poly(SLASH_GLOW, false)
	var core := _poly(SLASH_CORE, false)
	var draw := func(head: float, tail: float) -> void:
		bloom.polygon = _beam(p0, p1, tail, head, SLASH_BLOOM_W)
		glow.polygon = _beam(p0, p1, tail, head, SLASH_GLOW_W)
		core.polygon = _beam(p0, p1, tail, head, SLASH_W)
	draw.call(0.0, 0.0)
	var tw := create_tween()
	tw.tween_method(func(h: float): draw.call(h, 0.0), 0.0, 1.0, SLASH_IN).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_interval(SLASH_HOLD)
	tw.tween_method(func(t: float): draw.call(1.0, t), 0.0, 1.0, SLASH_TAIL - SLASH_IN).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(bloom, "modulate:a", 0.0, SLASH_TAIL - SLASH_IN)
	# Impact (flash, sparks) as the head passes the hit point.
	get_tree().create_timer(SLASH_IN * SLASH_HIT_AT).timeout.connect(_slash_impact.bind(u))
	await get_tree().create_timer(0.75).timeout
	queue_free()


func _slash_impact(tangent: Vector2) -> void:
	_flash(Vector2.ZERO, 240.0, Color(1, 0.8, 0.5), 0.22)
	_flash(Vector2.ZERO, 110.0, Color.WHITE, 0.14)
	# Thin bright cut line along the slash, stretches out then snaps thin.
	var line := _poly(Color.WHITE, true)
	line.polygon = _diamond(1.0, 1.0)
	line.rotation = tangent.angle()
	line.scale = Vector2(60, 3)
	var tw := create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(line, "scale", Vector2(420, 4), 0.08)
	tw.chain().tween_property(line, "scale:y", 0.0, 0.14)
	tw.parallel().tween_property(line, "modulate:a", 0.0, 0.14)
	tw.chain().tween_callback(line.queue_free)
	# Sparks shoot both ways along the cut, a few across it.
	for i in 16:
		var side := 1.0 if i % 2 == 0 else -1.0
		var d := (tangent * side).rotated(randf_range(-0.5, 0.5))
		if i >= 12:
			d = tangent.orthogonal() * side * (1 if i % 4 < 2 else -1)
		_streak(d, randf_range(180.0, 380.0), SLASH_SPARK, randf_range(0.22, 0.36))


# ================= Cross =================

func cross() -> void:
	var root := Node2D.new()
	add_child(root)
	# Faint × behind the +, turned 45°.
	var diag := []
	for a in [PI / 4.0, -PI / 4.0]:
		var d := _poly(CROSS_GLOW2, true, root)
		d.polygon = _diamond(CROSS_LEN * 0.6, CROSS_GLOW_W * 0.35)
		d.rotation = a
		diag.append(d)
	var beams := []
	for a in [0.0, PI / 2.0]:
		var g := _poly(CROSS_GLOW, true, root)
		g.polygon = _diamond(CROSS_LEN, CROSS_GLOW_W)
		g.rotation = a
		var c := _poly(CROSS_CORE, true, root)
		c.polygon = _diamond(CROSS_LEN * 0.92, CROSS_W)
		c.rotation = a
		beams.append(g)
		beams.append(c)
	root.scale = Vector2(0.15, 0.15)
	root.rotation = -0.35
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(root, "scale", Vector2.ONE, CROSS_IN)
	tw.parallel().tween_property(root, "rotation", 0.0, CROSS_IN)
	tw.tween_interval(CROSS_HOLD)
	# Thin out: each beam gets thinner and a little longer while fading.
	var out := CROSS_OUT
	for b in beams + diag:
		tw.parallel().tween_property(b, "scale", Vector2(1.25, 0.0), out).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN).set_delay(CROSS_IN + CROSS_HOLD)
	tw.parallel().tween_property(root, "modulate:a", 0.0, out).set_delay(CROSS_IN + CROSS_HOLD)
	# Flash, ring, motes.
	_flash(Vector2.ZERO, 300.0, Color(0.4, 0.45, 1.0), 0.32)
	_flash(Vector2.ZERO, 130.0, Color.WHITE, 0.18)
	_ring(Color(0.55, 0.6, 1.0), 2.6, 0.38)
	get_tree().create_timer(0.05).timeout.connect(_ring.bind(Color(0.72, 0.45, 1.0), 1.9, 0.32))
	for i in 12:
		_mote(i)
	await get_tree().create_timer(0.95).timeout
	queue_free()


## Small plus of light that pops out from the centre, drifts up and twinkles out.
func _mote(i: int) -> void:
	var m := Node2D.new()
	add_child(m)
	var col := CROSS_GLOW if i % 2 == 0 else CROSS_GLOW2
	for a in [0.0, PI / 2.0]:
		var p := _poly(Color(col, 1.0), true, m)
		p.polygon = _diamond(16.0, 3.5)
		p.rotation = a
	var dot := _soft(Vector2.ZERO, 22.0, col, m)
	dot.modulate.a = 0.7
	var ang := i * TAU / 12.0 + randf_range(-0.2, 0.2)
	var to := Vector2.from_angle(ang) * randf_range(110.0, 210.0) + Vector2(0, -randf_range(40, 110))
	m.scale = Vector2.ZERO
	var t := randf_range(0.5, 0.75)
	var tw := create_tween().set_parallel()
	tw.tween_property(m, "position", to, t).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "scale", Vector2.ONE * randf_range(0.8, 1.4), 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "rotation", randf_range(-1.0, 1.0), t)
	tw.chain().tween_property(m, "scale", Vector2.ZERO, 0.15)
	tw.chain().tween_callback(m.queue_free)


# ================= Shared bits =================

func _poly(col: Color, additive: bool, parent: Node = null) -> Polygon2D:
	var p := Polygon2D.new()
	p.color = col
	if additive:
		p.material = _add
	(parent if parent else self).add_child(p)
	return p


## Long thin rhombus along x: tips at ±len, ±w thick in the middle.
static func _diamond(l: float, w: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(-l, 0), Vector2(0, -w), Vector2(l, 0), Vector2(0, w)])


## Straight streak between fractions tail..head of p0..p1: needle-sharp at both ends, widest
## a little behind the head, with a long thin tail.
static func _beam(p0: Vector2, p1: Vector2, tail: float, head: float, w: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	if head - tail < 0.002:
		return pts
	var a := p0.lerp(p1, tail)
	var b := p0.lerp(p1, head)
	var n := (b - a).normalized().orthogonal() * w * 0.5 * clampf((head - tail) * 2.5, 0.0, 1.0)
	var m := a.lerp(b, 0.72)   # widest point
	var q := a.lerp(b, 0.3)    # tail narrows slowly
	pts.append(a)
	pts.append(q + n * 0.35)
	pts.append(m + n)
	pts.append(b)
	pts.append(m - n)
	pts.append(q - n * 0.35)
	return pts


func _soft(pos: Vector2, size: float, col: Color, parent: Node = null) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = _soft_dot()
	s.material = _add
	s.modulate = col
	s.position = pos
	s.scale = Vector2.ONE * size / 64.0
	(parent if parent else self).add_child(s)
	return s


## Bright soft flash that pops up and fades.
func _flash(pos: Vector2, size: float, col: Color, dur: float) -> void:
	var s := _soft(pos, size * 0.4, col)
	var tw := create_tween().set_parallel()
	tw.tween_property(s, "scale", Vector2.ONE * size / 64.0, dur * 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(s, "modulate:a", 0.0, dur).set_delay(dur * 0.25)
	tw.chain().tween_callback(s.queue_free)


func _ring(col: Color, to: float, dur: float) -> void:
	var l := Line2D.new()
	for i in 41:
		l.add_point(Vector2.from_angle(i * TAU / 40.0) * 60.0)
	l.width = 10.0
	l.default_color = col
	l.material = _add
	l.scale = Vector2(0.3, 0.3)
	add_child(l)
	var tw := create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "scale", Vector2(to, to), dur)
	tw.tween_property(l, "width", 2.0, dur)
	tw.tween_property(l, "modulate:a", 0.0, dur)
	tw.chain().tween_callback(l.queue_free)


## A spark: thin bright streak flying out along d, shrinking as it goes.
func _streak(d: Vector2, dist: float, col: Color, dur: float) -> void:
	var p := _poly(col, true)
	p.polygon = _diamond(1.0, 1.0)
	p.rotation = d.angle()
	p.scale = Vector2(randf_range(18, 30), randf_range(2.5, 4.5))
	p.position = d * 20.0
	var tw := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "position", d * dist, dur)
	tw.tween_property(p, "scale", Vector2(4, 0.5), dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(p, "modulate:a", 0.0, dur * 0.5).set_delay(dur * 0.5)
	tw.chain().tween_callback(p.queue_free)


static var _dot: Texture2D

static func _soft_dot() -> Texture2D:
	if _dot:
		return _dot
	var gt := GradientTexture2D.new()
	gt.width = 64
	gt.height = 64
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	var g := Gradient.new()
	g.set_color(0, Color.WHITE)
	g.add_point(0.35, Color(1, 1, 1, 0.45))
	g.set_color(g.get_point_count() - 1, Color(1, 1, 1, 0))
	gt.gradient = g
	_dot = gt
	return _dot
