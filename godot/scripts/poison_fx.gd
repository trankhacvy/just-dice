extends Node2D
## Poison effect: a quick burst of toxic smoke (soft lime-green puffs with dark purple-green
## cores) that swells and drifts up, with poison bubbles that wobble up and pop.
## Used when poison lands or ticks, on the foe and on Bảo's HP bar
## (main.gd: _poison_foe_fx / _poison_player_fx). play() returns at once; the node frees itself.
## The alcohol debuff reuses it with the AMBER colours and mostly bubbles (main.gd: _drunk_foe_fx).

signal done

## Seconds: puffs and bubbles keep coming for SPAWN; each lives LIFE_MIN..LIFE_MAX.
const SPAWN := 0.2
const LIFE_MIN := 0.55
const LIFE_MAX := 0.9
## Smoke colours: bright toxic lime on the outside, murky purple-green core.
const C_SMOKE := Color(0.55, 0.95, 0.2)
const C_SMOKE2 := Color(0.62, 0.35, 0.85)
const C_CORE := Color(0.12, 0.3, 0.06)
const C_BUBBLE := Color(0.75, 1.0, 0.35)
## Alcohol colours (smoke, smoke2, core, bubble): golden beer foam and orange.
const AMBER := [Color(1.0, 0.75, 0.2), Color(1.0, 0.5, 0.12), Color(0.35, 0.18, 0.04), Color(1.0, 0.82, 0.35)]

## Soft round puff (white centre fading to clear), shared by every PoisonFx.
static var _puff_tex: GradientTexture2D

var _t := 0.0
var _spawn := Rect2(-100, -100, 200, 200)
var _rise := 120.0
## Puff size range, px across.
var _size := Vector2(70, 130)
var _n_puffs := 10
var _n_bubbles := 10
var _puffs: Array = []
var _bubbles: Array = []
var _pops: Array = []
var _made := 0.0
var _made_b := 0.0
var _c_smoke := C_SMOKE
var _c_smoke2 := C_SMOKE2
var _c_core := C_CORE
var _c_bubble := C_BUBBLE
var _smoke: Node2D   # normal blend: the smoke body
var _glow: Node2D    # additive: glow, bubbles, pops


## at: centre. opts: spawn (Rect2 relative to `at`), rise (px), size (Vector2 min/max puff px),
##       puffs, bubbles (counts), colors ([smoke, smoke2, core, bubble], e.g. AMBER).
func play(at: Vector2, opts := {}) -> void:
	position = at
	_spawn = opts.get("spawn", _spawn)
	_rise = opts.get("rise", _rise)
	_size = opts.get("size", _size)
	_n_puffs = opts.get("puffs", _n_puffs)
	_n_bubbles = opts.get("bubbles", _n_bubbles)
	if opts.has("colors"):
		var c: Array = opts["colors"]
		_c_smoke = c[0]
		_c_smoke2 = c[1]
		_c_core = c[2]
		_c_bubble = c[3]
	if _puff_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.55, Color(1, 1, 1, 0.85))
		_puff_tex = GradientTexture2D.new()
		_puff_tex.gradient = g
		_puff_tex.fill = GradientTexture2D.FILL_RADIAL
		_puff_tex.fill_from = Vector2(0.5, 0.5)
		_puff_tex.fill_to = Vector2(0.5, 0.0)
		_puff_tex.width = 128
		_puff_tex.height = 128
	_smoke = Node2D.new()
	_smoke.draw.connect(_draw_smoke)
	add_child(_smoke)
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow = Node2D.new()
	_glow.material = add
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	# Half the smoke bursts out at once so it reads straight away.
	for i in _n_puffs / 2:
		_puffs.append(_new_puff())
	for i in _n_bubbles / 3:
		_bubbles.append(_new_bubble())


func _rand_in_spawn() -> Vector2:
	return _spawn.position + Vector2(randf() * _spawn.size.x, randf() * _spawn.size.y)


func _new_puff() -> Dictionary:
	var life := randf_range(LIFE_MIN, LIFE_MAX)
	var p := _rand_in_spawn()
	# Puffs push outwards from the middle of the spawn area, then drift up.
	var out := (p - _spawn.get_center()).normalized() * randf_range(60, 140)
	return {
		"pos": p, "vel": out + Vector2(0, -_rise * randf_range(0.6, 1.2)),
		"age": 0.0, "life": life,
		"size": randf_range(_size.x, _size.y),
		"col": _c_smoke.lerp(_c_smoke2, randf() * 0.6 if randf() < 0.35 else 0.0),
		"rot": randf() * TAU, "spin": randf_range(-1.5, 1.5),
	}


func _new_bubble() -> Dictionary:
	var life := randf_range(0.4, 0.7)
	return {
		"pos": _rand_in_spawn(), "vel": Vector2(0, -_rise * randf_range(1.4, 2.2)),
		"age": 0.0, "life": life,
		"r": randf_range(6.0, 14.0) * _size.y / 130.0,
		"wob": randf() * TAU,
	}


func _process(delta: float) -> void:
	_t += delta
	if _t < SPAWN:
		# The rest of the puffs and bubbles come evenly over SPAWN.
		_made += delta / SPAWN * (_n_puffs - _n_puffs / 2)
		while _made >= 1.0:
			_made -= 1.0
			_puffs.append(_new_puff())
		_made_b += delta / SPAWN * (_n_bubbles - _n_bubbles / 3)
		while _made_b >= 1.0:
			_made_b -= 1.0
			_bubbles.append(_new_bubble())
	for p in _puffs:
		p["age"] += delta
		p["pos"] += p["vel"] * delta
		p["vel"] *= 0.93
		p["rot"] += p["spin"] * delta
	for b in _bubbles:
		b["age"] += delta
		b["pos"] += b["vel"] * delta + Vector2(sin(b["age"] * 14.0 + b["wob"]) * 40.0 * delta, 0)
		b["vel"] *= 0.97
		# Bubbles that reach the end of their life pop.
		if b["age"] >= b["life"]:
			_pops.append({"pos": b["pos"], "r": b["r"], "age": 0.0})
	for q in _pops:
		q["age"] += delta
	_puffs = _puffs.filter(func(p): return p["age"] < p["life"])
	_bubbles = _bubbles.filter(func(b): return b["age"] < b["life"])
	_pops = _pops.filter(func(q): return q["age"] < 0.18)
	_smoke.queue_redraw()
	_glow.queue_redraw()
	if _t >= SPAWN and _puffs.is_empty() and _bubbles.is_empty() and _pops.is_empty():
		done.emit()
		queue_free()


func _puff(ci: CanvasItem, c: Vector2, s: float, rot: float, col: Color) -> void:
	ci.draw_set_transform(c, rot)
	ci.draw_texture_rect(_puff_tex, Rect2(-Vector2(s, s) / 2.0, Vector2(s, s)), false, col)
	ci.draw_set_transform(Vector2.ZERO)


func _draw_smoke() -> void:
	for p in _puffs:
		var u: float = p["age"] / p["life"]
		# Swell fast, then keep growing slowly; fade in quickly and out softly.
		var s: float = p["size"] * (0.5 + 0.9 * ease(minf(u * 2.5, 1.0), 0.4) + 0.3 * u)
		var a := minf(u * 7.0, 1.0) * (1.0 - u) * (1.0 - u * 0.3)
		_puff(_smoke, p["pos"], s * 1.05, p["rot"], Color(_c_core, 0.375 * a))
		_puff(_smoke, p["pos"] + Vector2(s * 0.08, -s * 0.1), s * 0.85, p["rot"], Color(p["col"], 0.475 * a))


func _draw_glow() -> void:
	for p in _puffs:
		var u: float = p["age"] / p["life"]
		var a := minf(u * 7.0, 1.0) * (1.0 - u)
		_puff(_glow, p["pos"], p["size"] * 0.6, 0.0, Color(_c_smoke, 0.175 * a))
	for b in _bubbles:
		var u: float = b["age"] / b["life"]
		var a := minf(u * 6.0, 1.0)
		var r: float = b["r"] * (0.6 + 0.5 * u)
		_glow.draw_circle(b["pos"], r, Color(_c_bubble, 0.09 * a))
		_glow.draw_arc(b["pos"], r, 0.0, TAU, 20, Color(_c_bubble, 0.85 * a), maxf(r * 0.1, 1.0), true)
		_glow.draw_circle(b["pos"] + Vector2(-r * 0.35, -r * 0.35), r * 0.22, Color(1, 1, 1, 0.8 * a))
	for q in _pops:
		var u: float = q["age"] / 0.18
		var r: float = q["r"] * (1.0 + 1.2 * u)
		_glow.draw_arc(q["pos"], r, 0.0, TAU, 20, Color(_c_bubble, 0.9 * (1.0 - u)), 1.0, true)
		for k in 6:
			var d := Vector2.from_angle(TAU * k / 6.0)
			_glow.draw_line(q["pos"] + d * r, q["pos"] + d * (r + 6.0 + 8.0 * u), Color(_c_bubble, 0.9 * (1.0 - u)), 1.0, true)
