extends Node2D
## Healing effect: only the "little particles" of the Magic Area - Heal look. A quick burst of
## teal-green sparkle stars and plus signs pops up over the healed target and floats up, twinkling.
## Used over the foe when it heals and over Bảo's HP bar (main.gd: _heal_foe_fx / _heal_player_fx).
## play() starts it and returns at once; the node frees itself when done (signal `done`).

signal done

## Seconds: particles keep popping out for SPAWN, each lives LIFE_MIN..LIFE_MAX.
const SPAWN := 0.25
const LIFE_MIN := 0.35
const LIFE_MAX := 0.55
## Particle size range, px (radius of a star / half-width of a plus).
const SIZE_MIN := 14.0
const SIZE_MAX := 28.0
## Share of plus signs among the particles.
const PLUS_SHARE := 0.4
const C_GLOW := Color(0.25, 1.0, 0.7)
const C_CORE := Color(0.85, 1.0, 0.95)

var _t := 0.0
## How high the particles float, px.
var _rise := 200.0
## Where particles start, relative to the node position.
var _spawn := Rect2(-100, -100, 200, 200)
var _parts: Array = []
var _spawned := 0.0
var _n_parts := 20
var _glow: Node2D


## at: centre. opts: spawn (Rect2 relative to `at` where particles appear), rise (px), parts (count).
func play(at: Vector2, opts := {}) -> void:
	position = at
	_spawn = opts.get("spawn", _spawn)
	_rise = opts.get("rise", _rise)
	_n_parts = opts.get("parts", _n_parts)
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow = Node2D.new()
	_glow.material = add
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	# A few pop out at once so the burst reads straight away.
	for i in _n_parts / 3:
		_parts.append(_new_part())


func _process(delta: float) -> void:
	_t += delta
	if _t < SPAWN:
		_spawned += delta * (_n_parts - _n_parts / 3) / SPAWN
		while _spawned >= 1.0:
			_spawned -= 1.0
			_parts.append(_new_part())
	for p in _parts:
		p["age"] += delta
		p["pos"] += p["vel"] * delta
		p["vel"] *= 0.95
	_parts = _parts.filter(func(p): return p["age"] < p["life"])
	if _glow:
		_glow.queue_redraw()
	if _t >= SPAWN and _parts.is_empty():
		done.emit()
		queue_free()


func _new_part() -> Dictionary:
	var life := randf_range(LIFE_MIN, LIFE_MAX)
	return {
		"pos": _spawn.position + Vector2(randf() * _spawn.size.x, randf() * _spawn.size.y),
		# Fast start that slows down (vel *= 0.95 per frame), so it pops then drifts.
		"vel": Vector2(randf_range(-60, 60), -_rise / life * randf_range(1.2, 1.8)),
		"age": 0.0,
		"life": life,
		"size": randf_range(SIZE_MIN, SIZE_MAX),
		"plus": randf() < PLUS_SHARE,
		"spin": randf() * TAU,
	}


## 4-point sparkle star.
func _star(c: Vector2, r: float, rot: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 8:
		var a := rot + TAU * i / 8.0
		pts.append(c + Vector2(cos(a), sin(a)) * (r if i % 2 == 0 else r * 0.22))
	_glow.draw_colored_polygon(pts, col)


func _plus(c: Vector2, r: float, col: Color) -> void:
	var w := r * 0.4
	_glow.draw_rect(Rect2(c - Vector2(r, w * 0.5), Vector2(r * 2.0, w)), col)
	_glow.draw_rect(Rect2(c - Vector2(w * 0.5, r), Vector2(w, r * 2.0)), col)


func _draw_glow() -> void:
	for p in _parts:
		var u: float = p["age"] / p["life"]
		# Pop in big, settle, twinkle, fade out.
		var a := minf(u * 8.0, 1.0) * (1.0 - u * u) * (0.8 + 0.2 * sin(p["age"] * 40.0 + p["spin"]))
		var s: float = p["size"] * (1.0 + 0.5 * (1.0 - minf(u * 5.0, 1.0))) * (1.0 - 0.4 * u)
		var pos: Vector2 = p["pos"]
		_glow.draw_circle(pos, s * 1.6, Color(C_GLOW, 0.14 * a))
		if p["plus"]:
			_plus(pos, s, Color(C_GLOW, 0.9 * a))
			_plus(pos, s * 0.55, Color(C_CORE, 0.95 * a))
		else:
			var rot: float = p["spin"] + p["age"] * 3.0
			_star(pos, s * 1.3, rot, Color(C_GLOW, 0.9 * a))
			_star(pos, s * 0.65, rot, Color(C_CORE, 0.95 * a))
