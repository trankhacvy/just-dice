extends Node2D
## Stunned: three gold stars (assets/ui/fx/stun-star.png) circling round a head, cartoon style.
## They run on a flat ellipse: stars in front are bigger and bright, the ones behind smaller and
## darker. Each star spins and twinkles a little, the ring bobs. start() pops them in one by one,
## stop() shrinks them away and frees the node. Used over the foe's head and over Bảo's HP bar.

const STAR := preload("res://assets/ui/fx/stun-star.png")
const COUNT := 3
## Seconds per lap.
const LAP := 1.15
## Star size (px across) at the front of the ring; behind it shrinks to BACK_SCALE.
var size := 46.0
## Ellipse half width / half height.
var radius := Vector2(78, 20)
const BACK_SCALE := 0.62
const BACK_DARK := 0.55
## Spin of each star (rad/s) and the ring bob (px).
const SPIN := 2.6
const BOB := 5.0

var _t := 0.0
var _stars: Array = []   # {node: Node2D, star: Sprite2D, glow: Sprite2D}
var _grow := 0.0         # 0..1 while popping in / out
var _leaving := false


func start() -> void:
	var add_mat := CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	var k := size / STAR.get_width()
	for i in COUNT:
		var n := Node2D.new()
		# Soft warm light behind each star.
		var g := Sprite2D.new()
		g.texture = STAR
		g.material = add_mat
		g.scale = Vector2.ONE * k * 1.7
		g.modulate = Color(1.0, 0.75, 0.25, 0.35)
		n.add_child(g)
		var s := Sprite2D.new()
		s.texture = STAR
		s.scale = Vector2.ONE * k
		n.add_child(s)
		n.scale = Vector2.ZERO
		add_child(n)
		_stars.append({"node": n, "star": s, "glow": g, "pop": 0.0})
		# Pop in one after another (overshoot, then settle).
		var tw := create_tween()
		tw.tween_interval(i * 0.08)
		tw.tween_method(func(v: float): _stars[i]["pop"] = v, 0.0, 1.0, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_grow = 1.0


func stop() -> void:
	if _leaving:
		return
	_leaving = true
	var tw := create_tween()
	tw.tween_method(func(v: float): _grow = v, 1.0, 0.0, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_callback(queue_free)


func _process(delta: float) -> void:
	_t += delta
	var bob := sin(_t * TAU / 1.6) * BOB
	for i in _stars.size():
		var e: Dictionary = _stars[i]
		var a := _t * TAU / LAP + i * TAU / COUNT
		# sin(a) > 0: front half of the ring (lower on screen, bigger, drawn on top).
		var depth := (sin(a) + 1.0) / 2.0
		var n: Node2D = e["node"]
		n.position = Vector2(cos(a) * radius.x, sin(a) * radius.y + bob)
		var sc: float = lerpf(BACK_SCALE, 1.0, depth) * e["pop"] * _grow
		# Small twinkle on top of the depth size.
		sc *= 1.0 + 0.08 * sin(_t * 9.0 + i * 2.1)
		n.scale = Vector2.ONE * sc
		var shade := lerpf(BACK_DARK, 1.0, depth)
		e["star"].modulate = Color(shade, shade, shade)
		e["star"].rotation = _t * SPIN + i
		e["glow"].rotation = e["star"].rotation
		e["glow"].modulate.a = 0.35 * depth
		e["depth"] = depth
	# Stars in front drawn last (draw order, not z_index, so popups opened later still cover them).
	var order := _stars.duplicate()
	order.sort_custom(func(x, y): return x.get("depth", 0.0) < y.get("depth", 0.0))
	for k in order.size():
		move_child(order[k]["node"], k)
