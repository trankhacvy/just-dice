extends Node2D
## Foe magic on the player: a lightning bolt from the top of the screen into the middle of the
## HP bar, built the way the "Lightning VFX in 7 Steps" short paints it:
##  1-2. a squiggle of a few long segments whose corners are pushed out into sharp turns,
##       and inside each segment a few small kinks so no stretch is perfectly straight,
##  3.   a filled shape (not a line): thick at the bends, where the outside of each turn flares
##       into a sharp point, thin in between, with a ragged uneven edge,
##  4.   a broad, loose, low-opacity blue airbrush under it,
##  5.   a narrower, brighter airbrush closer to the centre,
##  6.   everything tapered at both ends,
##  7.   thin crescent "zaps" cutting across the bolt; the body is white with a blue rim.
## Animation: a few versions swapped every 2 frames, then the bolt thins out, breaks apart and fades.
## play() awaits until contact (the caller applies damage then); the rest plays on its own.

## Seconds.
const SWAP := 1.0 / 30.0    ## a new version every frame (at 30 fps)
const SWAPS := 6            ## how many swaps while the bolt is lit
const BREAK := 0.13         ## thin out, break apart, fade
## Thickness of the sparks thrown off on contact (their glow follows).
const SPARK_SIZE := 2.0
const HIT_STOP := 0.04
const VERSIONS := 4
## Shape: big corners along the bolt, how far each is pushed out sideways (px),
## small kinks inside each segment and how far they wander (px).
const CORNERS := 9
const PUSH := Vector2(45, 125)
const KINKS := Vector2i(2, 4)
const KINK_PUSH := 13.0
## Half widths of the filled body (px): at big corners, in between; spike = extra point on the
## outside of a big corner.
const CORNER_W := Vector2(6.0, 10.0)
const THIN_W := Vector2(2.4, 4.6)
const SPIKE := Vector2(8.0, 22.0)
## Airbrush widths (px).
const AIR_W := 150.0
const AIR2_W := 56.0
## Colours.
const BODY := Color(1.0, 1.0, 1.0)
const GLOW := Color(0.1, 0.35, 1.0)
const GLOW2 := Color(0.2, 0.5, 1.0)

## Drawn bolts (from Group.svg / Group1.svg, rendered to PNG in two layers: "base" drawn
## normally, "glow" = the screen/colour-dodge layers on black, drawn additive). When set, they
## replace the generated body. Each is stretched so its top tip lands on `from` and its bottom
## tip on `to`; versions cycle through the pictures and their mirrors across the strike line.
const ARTS := [
	{"base": preload("res://assets/ui/fx/bolt-a-base.png"), "glow": preload("res://assets/ui/fx/bolt-a-glow.png"),
		"top": Vector2(440.8, 52.6), "bottom": Vector2(112.6, 1254.7)},
	{"base": preload("res://assets/ui/fx/bolt-b-base.png"), "glow": preload("res://assets/ui/fx/bolt-b-glow.png"),
		"top": Vector2(549.0, 47.4), "bottom": Vector2(363.1, 1353.2)},
]
const ART := true
## Frame-by-frame bolt (Group*.svg, recoloured like the "Lightning VFX in 7 Steps" short: white
## body, blue rim strips, pale blue shading; their gradient layers removed). Rendered to PNG by
## Chrome; sources in assets/ui/fx/bolt-src/ (bolt-*.svg). Frames: 0 full, 1 body faded,
## 2 rim + shading only (breaking up), 3 rim only. The blue glow is baked in by an SVG blur
## filter (wide faint + narrow bright, like the short's two airbrush passes).
## When on, it replaces ARTS. Tips in the PNGs (px).
const FRAMED := true
const FRAMES := [
	preload("res://assets/ui/fx/bolt-full.png"), preload("res://assets/ui/fx/bolt-dim.png"),
	preload("res://assets/ui/fx/bolt-break-a.png"), preload("res://assets/ui/fx/bolt-break-b.png"),
]
const FRAME_TOP := Vector2(709.4, 0.0)
const FRAME_BOTTOM := Vector2(638.6, 1253.4)
## Which frame shows, one per FRAME_T: strikes, flickers, breaks up.
const FRAME_SEQ := [0, 0, 1, 0, 0, 1, 0, 2, 3, 3]
const FRAME_T := 1.0 / 30.0
## Glow around the drawn bolt's outline: reach in picture px, colour, strength.
const ART_GLOW_PX := 30.0
const ART_GLOW := Color(0.15, 0.45, 1.0)
const ART_GLOW_K := 1.0
## Impact picture (extra.svg) placed on the bar: its two layers, the point that sits on the hit
## (picture px) and its size on screen.
const HIT_BASE := preload("res://assets/ui/fx/hit-base.png")
const HIT_GLOW := preload("res://assets/ui/fx/hit-glow.png")
const HIT_AT := Vector2(410, 515)
const HIT_SCALE := 0.75
## Off: the drawn impact is not shown (kept for later).
const HIT_ART := false

var _from := Vector2.ZERO
var _to := Vector2.ZERO
var _add := CanvasItemMaterial.new()
var _versions: Array[Node2D] = []
var _shapes: Array = []  # each: {"pts", "w", "spike"} for the break-apart

static var _dot: Texture2D


func _init() -> void:
	_add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD


## Steps 1-2: big corners spaced down the bolt and pushed out to alternating sides (mostly),
## then each segment broken by a few small kinks. Returns points, half widths and corner spikes.
func _shape() -> Dictionary:
	var d := _to - _from
	var n := d.normalized().orthogonal()
	var big := PackedVector2Array([_from])
	var side := 1.0 if randf() < 0.5 else -1.0
	for i in range(1, CORNERS):
		var t := (i + randf_range(-0.3, 0.3)) / CORNERS
		# Less push near the ends so the bolt starts and lands where it should.
		var room := clampf(minf(t, 1.0 - t) * 5.0, 0.35, 1.0)
		big.append(_from + d * t + n * side * randf_range(PUSH.x, PUSH.y) * room)
		if randf() < 0.8:
			side = -side
	big.append(_to)
	var pts := PackedVector2Array()
	var w: Array[float] = []
	var spike: Array[float] = []
	for i in big.size() - 1:
		var a := big[i]
		var b := big[i + 1]
		pts.append(a)
		w.append(randf_range(CORNER_W.x, CORNER_W.y))
		spike.append(randf_range(SPIKE.x, SPIKE.y))
		var k := randi_range(KINKS.x, KINKS.y)
		var sn := (b - a).normalized().orthogonal()
		for j in k:
			var t := (j + 1 + randf_range(-0.3, 0.3)) / (k + 1)
			pts.append(a.lerp(b, t) + sn * randf_range(-KINK_PUSH, KINK_PUSH))
			w.append(randf_range(THIN_W.x, THIN_W.y))
			spike.append(randf_range(0.0, 5.0))  # tiny burrs on the small kinks
	pts.append(_to)
	w.append(1.5)
	spike.append(0.0)
	# Taper both ends.
	w[0] = 0.4
	w[1] = minf(w[1], 2.0)
	return {"pts": pts, "w": w, "spike": spike}


## Step 3: the filled body. Each piece between two points is its own trapezoid (always convex,
## so it always draws), with widths jittered per side for a ragged edge; at each turn the gap on
## the outside is filled by a triangle that runs out to a spike.
func _draw_body(c: CanvasItem, s: Dictionary, wk: float, spike_k: float, col: Color) -> void:
	var pts: PackedVector2Array = s["pts"]
	var w: Array = s["w"]
	var sp: Array = s["spike"]
	var m := pts.size()
	for i in m - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var nn := (b - a).normalized().orthogonal()
		var wa: float = w[i] * wk
		var wb: float = w[i + 1] * wk
		c.draw_colored_polygon(PackedVector2Array([a + nn * wa, b + nn * wb, b - nn * wb * 0.8, a - nn * wa * 0.8]), col)
	for i in range(1, m - 1):
		var d1 := (pts[i] - pts[i - 1]).normalized()
		var d2 := (pts[i + 1] - pts[i]).normalized()
		var turn := d2 - d1
		if turn.length() < 0.05:
			continue
		var out := -turn.normalized()
		var n1 := d1.orthogonal()
		var n2 := d2.orthogonal()
		var wi: float = w[i] * wk
		var e1 := pts[i] + (n1 if n1.dot(out) > 0.0 else -n1) * wi
		var e2 := pts[i] + (n2 if n2.dot(out) > 0.0 else -n2) * wi
		var tip: Vector2 = pts[i] + out * (wi + sp[i] * spike_k)
		c.draw_colored_polygon(PackedVector2Array([pts[i], e1, tip, e2]), col)


## Airbrush: the path stroked many times, each narrower, all faint and added together,
## so it is brightest along the middle and fades out softly toward its edges.
func _airbrush(parent: Node, pts: PackedVector2Array, w: float, col: Color, a: float, curve: Curve) -> void:
	for i in 12:
		var k := 1.0 - i / 12.0
		var l := Line2D.new()
		l.points = pts
		l.width = w * k
		l.width_curve = curve
		l.default_color = Color(col.r, col.g, col.b, a * 0.5)
		l.material = _add
		l.antialiased = true
		l.joint_mode = Line2D.LINE_JOINT_ROUND
		l.begin_cap_mode = Line2D.LINE_CAP_ROUND
		l.end_cap_mode = Line2D.LINE_CAP_ROUND
		parent.add_child(l)


static func _taper() -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0, 0))
	c.add_point(Vector2(0.12, 1))
	c.add_point(Vector2(0.88, 1))
	c.add_point(Vector2(1, 0.4))
	return c


## Step 7: thin crescents, pointed at both ends, lying across the bolt near some points.
func _zap_list(s: Dictionary) -> Array:
	var pts: PackedVector2Array = s["pts"]
	var out := []
	for k in randi_range(5, 8):
		var i := randi_range(2, pts.size() - 3)
		var along := (pts[i + 1] - pts[i - 1]).normalized()
		var r := randf_range(20.0, 38.0)
		# Centre off to one side by less than the radius, so the arc cuts through the bolt.
		var c := pts[i] + along.orthogonal() * randf_range(-r * 0.9, r * 0.9) + along * randf_range(-10.0, 10.0)
		var a0 := (pts[i] - c).angle() - randf_range(0.6, 1.2)
		out.append({"c": c, "r": r, "a0": a0, "sw": randf_range(1.2, 2.3) * (1 if randf() < 0.5 else -1), "th": randf_range(3.4, 5.2)})
	return out


func _crescent(z: Dictionary) -> PackedVector2Array:
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	var steps := 12
	for s in steps + 1:
		var t := s / float(steps)
		var a: float = z["a0"] + z["sw"] * t
		var th: float = z["th"] * sin(PI * t)
		var dir := Vector2.from_angle(a)
		outer.append(z["c"] + dir * (z["r"] + th * 0.5))
		inner.append(z["c"] + dir * (z["r"] - th * 0.5))
	inner.reverse()
	return outer + inner


func _arc_line(z: Dictionary) -> PackedVector2Array:
	var p := PackedVector2Array()
	for s in 9:
		p.append(z["c"] + Vector2.from_angle(z["a0"] + z["sw"] * s / 8.0) * z["r"])
	return p


## One complete version of the bolt (all layers), hidden until its turn.
func _build(s: Dictionary) -> Node2D:
	var v := Node2D.new()
	add_child(v)
	var pts: PackedVector2Array = s["pts"]
	_airbrush(v, pts, AIR_W, GLOW, 0.13, _taper())     # 4. broad, low opacity
	_airbrush(v, pts, AIR2_W, GLOW2, 0.3, _taper())    # 5. narrower, closer
	var zaps := _zap_list(s)
	var zc := Curve.new()
	zc.add_point(Vector2(0, 0.1))
	zc.add_point(Vector2(0.5, 1))
	zc.add_point(Vector2(1, 0.1))
	for z in zaps:
		_airbrush(v, _arc_line(z), 26.0, GLOW2, 0.45, zc)
	# Body: a slightly wider blue rim under the pale body gives it a coloured edge.
	var body := Node2D.new()
	body.draw.connect(func() -> void:
		_draw_body(body, s, 1.7, 1.25, Color(0.35, 0.6, 1.0, 0.55))
		_draw_body(body, s, 1.0, 1.0, BODY)
		for z in zaps:
			body.draw_colored_polygon(_crescent(z), BODY))
	v.add_child(body)
	v.visible = false
	return v


## Bolt from `from` (top of the screen) to `to` (where it lands). Returns at contact.
## One version from the drawn picture: a frame along the strike line (x runs from -> to),
## the picture turned and scaled so its tips sit on that line; `mirror` flips it across the line.
func _build_art(art: Dictionary, mirror: bool) -> Node2D:
	var v := Node2D.new()
	add_child(v)
	var frame := Node2D.new()
	frame.position = _from
	frame.rotation = (_to - _from).angle()
	frame.scale = Vector2(1, -1 if mirror else 1)
	v.add_child(frame)
	var top: Vector2 = art["top"]
	var bottom: Vector2 = art["bottom"]
	var k := (_to - _from).length() / (bottom - top).length()
	var sp := Sprite2D.new()
	sp.texture = art["base"]
	sp.centered = false
	sp.scale = Vector2(k, k)
	sp.rotation = -(bottom - top).angle()
	sp.position = -(top * k).rotated(sp.rotation)
	var aura := sp.duplicate() as Sprite2D
	aura.material = _art_glow()
	var lit := sp.duplicate() as Sprite2D
	lit.texture = art["glow"]
	lit.material = _add
	frame.add_child(aura)
	frame.add_child(sp)
	frame.add_child(lit)
	v.visible = false
	return v


static var _glow_shader: Shader

## Blur of the picture's alpha, tinted blue and added on top: a soft glow hugging the outline.
func _art_glow() -> ShaderMaterial:
	if _glow_shader == null:
		_glow_shader = Shader.new()
		_glow_shader.code = """
shader_type canvas_item;
render_mode blend_add;
uniform vec4 tint : source_color = vec4(0.15, 0.45, 1.0, 1.0);
uniform float radius_px = 34.0;
uniform float strength = 1.6;
const float GROW = 1.15;
void vertex() {
	VERTEX = (VERTEX - 0.5 / TEXTURE_PIXEL_SIZE) * GROW + 0.5 / TEXTURE_PIXEL_SIZE;
	UV = (UV - 0.5) * GROW + 0.5;
}
void fragment() {
	float a = 0.0;
	float w = 0.0;
	for (int r = 1; r <= 4; r++) {
		for (int i = 0; i < 12; i++) {
			float ang = float(i) * 0.5236 + float(r) * 0.4;
			vec2 uv = UV + vec2(cos(ang), sin(ang)) * TEXTURE_PIXEL_SIZE * radius_px * float(r) / 4.0;
			float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
			float wr = 1.0 / float(r);
			a += texture(TEXTURE, clamp(uv, 0.0, 1.0)).a * inside * wr;
			w += wr;
		}
	}
	a /= w;
	COLOR = vec4(tint.rgb * a * strength, 1.0);
}
"""
	var m := ShaderMaterial.new()
	m.shader = _glow_shader
	m.set_shader_parameter("tint", ART_GLOW)
	m.set_shader_parameter("radius_px", ART_GLOW_PX)
	m.set_shader_parameter("strength", ART_GLOW_K)
	return m


## One sprite per bolt frame, all fitted to the strike line (like _build_art); `mirror` flips
## the picture across the line so bolts in a row do not look alike.
func _build_frames(mirror: bool) -> void:
	var frame := Node2D.new()
	frame.position = _from
	frame.rotation = (_to - _from).angle()
	frame.scale = Vector2(1, -1 if mirror else 1)
	add_child(frame)
	var k := (_to - _from).length() / (FRAME_BOTTOM - FRAME_TOP).length()
	for tex in FRAMES:
		var sp := Sprite2D.new()
		sp.texture = tex
		sp.centered = false
		sp.scale = Vector2(k, k)
		sp.rotation = -(FRAME_BOTTOM - FRAME_TOP).angle()
		sp.position = -(FRAME_TOP * k).rotated(sp.rotation)
		sp.visible = false
		frame.add_child(sp)
		_versions.append(sp)


func play(from: Vector2, to: Vector2) -> void:
	_from = from
	_to = to
	if FRAMED:
		_build_frames(randf() < 0.5)
		_show(FRAME_SEQ[0])
		_flash_screen()
		_impact()
		var ft := create_tween()
		for i in range(1, FRAME_SEQ.size()):
			ft.tween_interval(FRAME_T)
			ft.tween_callback(_show.bind(FRAME_SEQ[i]))
		# The broken-up last frame fades out.
		ft.tween_property(_versions[FRAME_SEQ[-1]], "modulate:a", 0.0, BREAK).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		ft.tween_callback(queue_free)
		await get_tree().create_timer(HIT_STOP).timeout
		return
	for i in VERSIONS:
		var s := _shape()
		_shapes.append(s)
		_versions.append(_build_art(ARTS[i % ARTS.size()], (i / ARTS.size()) % 2 == 1) if ART else _build(s))
	_show(0)
	_flash_screen()
	_impact()
	var tw := create_tween()
	for i in range(1, SWAPS):
		tw.tween_interval(SWAP)
		tw.tween_callback(_show.bind(i % VERSIONS))
	tw.tween_interval(SWAP)
	tw.tween_callback(_break_apart)
	await get_tree().create_timer(HIT_STOP).timeout


func _show(k: int) -> void:
	for i in _versions.size():
		_versions[i].visible = i == k


## Last frames: the bolt thins out and breaks into loose slivers that fade.
func _break_apart() -> void:
	if ART:
		var last: Node2D = _versions[0]
		for v in _versions.slice(1):
			v.queue_free()
		_versions = [last]
		last.visible = true
		var ft := create_tween()
		ft.tween_property(last, "modulate:a", 0.25, 0.02)
		ft.tween_property(last, "modulate:a", 0.8, 0.02)
		ft.tween_property(last, "modulate:a", 0.0, BREAK).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		ft.tween_callback(queue_free)
		return
	for v in _versions:
		v.queue_free()
	_versions.clear()
	var s: Dictionary = _shapes[randi() % _shapes.size()]
	var pts: PackedVector2Array = s["pts"]
	var bits := Node2D.new()
	add_child(bits)
	var keep := []
	for i in pts.size() - 1:
		if randf() < 0.55:
			keep.append(i)
	for i in keep:
		var line := PackedVector2Array([pts[i], pts[i + 1]])
		var c := Curve.new()
		c.add_point(Vector2(0, 0.1))
		c.add_point(Vector2(0.5, 1))
		c.add_point(Vector2(1, 0.1))
		_airbrush(bits, line, 26.0, GLOW2, 0.3, c)
	var thin := Node2D.new()
	thin.draw.connect(func() -> void:
		for i in keep:
			var a := pts[i]
			var b := pts[i + 1]
			var nn := (b - a).normalized().orthogonal()
			var m := (a + b) / 2.0 + nn * randf_range(-1.0, 1.0)
			thin.draw_colored_polygon(PackedVector2Array([a, m + nn * 1.6, b, m - nn * 1.6]), BODY))
	bits.add_child(thin)
	var tw := create_tween()
	tw.tween_property(bits, "modulate:a", 0.0, BREAK).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(queue_free)


## Short white-blue flash over the whole screen as the bolt lands.
func _flash_screen() -> void:
	var p: Node = get_parent()
	var screen := ColorRect.new()
	screen.size = Vector2(720, 1280)
	screen.position = -get_viewport().get_canvas_transform().origin
	screen.color = Color(0.6, 0.75, 1.0, 0.3)
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(screen)
	var ft := screen.create_tween()
	ft.tween_property(screen, "color:a", 0.08, 0.025)
	ft.tween_property(screen, "color:a", 0.2, 0.02)
	ft.tween_property(screen, "color:a", 0.0, 0.1)
	ft.tween_callback(screen.queue_free)


## Where it lands: like the sword hit (sparks bouncing back up off the bar, soft dust) in
## electric colours, over a soft blue-white glow that swells and fades.
func _impact() -> void:
	var p: Node = get_parent()
	_spray(p)
	_dust(p)
	if HIT_ART:
		_hit_art(p)
	var glow := Sprite2D.new()
	glow.texture = _soft_dot()
	glow.material = _add
	glow.modulate = Color(0.5, 0.7, 1.0, 0.35 if HIT_ART else 1.0)
	glow.position = _to
	glow.scale = Vector2.ONE * 6.0
	p.add_child(glow)
	var gt := glow.create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	gt.tween_property(glow, "scale", Vector2.ONE * 18.0, 0.15)
	gt.tween_property(glow, "modulate:a", 0.0, 0.25)
	gt.chain().tween_callback(glow.queue_free)


## Sparks thrown back up against the strike: hot streaks fanning out around "up" (wider than the
## sword's fan, a few skim almost flat along the bar), each a smooth trail on its own curved path
## with a soft glow at the head; they slow, drop and cool from white through cyan to deep blue.
func _spray(p: Node) -> void:
	var dots := Node2D.new()
	dots.material = _add
	p.add_child(dots)
	var up := (_from - _to).normalized()
	var list := []
	for i in 40:
		var side := randf_range(0.15, 1.35) * (1 if i % 2 == 0 else -1)
		list.append({"v": up.rotated(side) * randf_range(500.0, 1400.0), "l": randf_range(0.22, 0.5),
			"w": randf_range(1.4, 3.0) * SPARK_SIZE, "d": randf_range(0.0, 0.06), "g": randf_range(700.0, 1200.0)})
	var age := [0.0]
	var glow := _soft_dot()
	dots.draw.connect(func() -> void:
		for m in list:
			var t: float = age[0] - m["d"]
			if t < 0.0 or t > m["l"]:
				continue
			var k: float = t / m["l"]
			var c := Color(1.0 - k * 0.8, 1.0 - k * 0.45, 1.0, 1.0 - k * k)
			var pts := PackedVector2Array()
			var cols := PackedColorArray()
			for n in 7:
				pts.append(_spark_at(m, maxf(t - n * 0.008, 0.0)))
				cols.append(Color(c.r, c.g, c.b, c.a * (1.0 - n / 6.0)))
			dots.draw_polyline_colors(pts, cols, m["w"], true)
			dots.draw_polyline_colors(pts.slice(0, 3), cols.slice(0, 3), m["w"] * 0.5 + 0.6, true)
			var r: float = m["w"] * 4.5
			dots.draw_texture_rect(glow, Rect2(pts[0] - Vector2(r, r), Vector2(r, r) * 2.0), false, Color(c.r * 0.3, c.g * 0.6, 1.0, c.a * 0.8)))
	var tw := dots.create_tween()
	tw.tween_method(func(v: float) -> void:
		age[0] = v
		dots.queue_redraw(), 0.0, 0.6, 0.6)
	tw.tween_callback(dots.queue_free)


## Where spark m is t seconds after the hit: air drag slows it, gravity pulls it down.
func _spark_at(m: Dictionary, t: float) -> Vector2:
	var drag := 4.0
	var v: Vector2 = m["v"]
	return _to + v * (1.0 - exp(-drag * t)) / drag + Vector2(0, 0.5 * m["g"] * t * t)


## Soft blue puffs that drift and fade.
func _dust(p: Node) -> void:
	var d := CPUParticles2D.new()
	d.one_shot = true
	d.amount = 12
	d.lifetime = 0.5
	d.explosiveness = 1.0
	d.spread = 180.0
	d.initial_velocity_min = 50.0
	d.initial_velocity_max = 170.0
	d.damping_min = 120.0
	d.damping_max = 200.0
	d.scale_amount_min = 10.0
	d.scale_amount_max = 24.0
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.5))
	sc.add_point(Vector2(1, 1))
	d.scale_amount_curve = sc
	var g := Gradient.new()
	g.set_color(0, Color(0.6, 0.85, 1.0, 0.55))
	g.set_color(1, Color(0.1, 0.25, 0.8, 0))
	d.color_ramp = g
	d.texture = _soft_dot()
	d.material = _add
	d.position = _to
	p.add_child(d)
	d.emitting = true
	get_tree().create_timer(1.0).timeout.connect(d.queue_free)


## The drawn impact on the bar: pops up from flat, its light layer flares then both fade.
func _hit_art(p: Node) -> void:
	var n := Node2D.new()
	n.position = _to
	n.scale = Vector2(HIT_SCALE * 1.1, HIT_SCALE * 0.3)
	p.add_child(n)
	for t in [HIT_BASE, HIT_GLOW]:
		var sp := Sprite2D.new()
		sp.texture = t
		sp.centered = false
		sp.position = -HIT_AT
		if t == HIT_GLOW:
			sp.material = _add
		n.add_child(sp)
	var lit: Sprite2D = n.get_child(1)
	lit.modulate = Color(1.6, 1.6, 1.6)
	var tw := n.create_tween().set_parallel()
	tw.tween_property(n, "scale", Vector2.ONE * HIT_SCALE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(lit, "modulate", Color.WHITE, 0.25)
	tw.chain().tween_property(n, "modulate:a", 0.0, 0.4).set_delay(0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(n.queue_free)


static func _soft_dot() -> Texture2D:
	if _dot:
		return _dot
	var gt := GradientTexture2D.new()
	gt.width = 16
	gt.height = 16
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	var g := Gradient.new()
	g.set_color(0, Color.WHITE)
	g.set_color(1, Color(1, 1, 1, 0))
	gt.gradient = g
	_dot = gt
	return _dot
