extends Node2D
## Foe hit on the player: the painted sword icon flies from the foe and stabs the HP bar.
## Built on the usual "attack feel" tricks: anticipation (pop in and pull back), a fast stretched
## thrust with afterimages, hit-stop on contact with the sword flashing white, sparks bouncing
## back against the thrust, soft dust, the stuck sword quivering, then it pulls out and fades.
## play() awaits until contact (the caller applies damage then); the rest plays on its own.

signal hit

## Seconds.
const APPEAR := 0.08
const WINDUP := 0.18
const THRUST := 0.15
## Thickness of the sparks thrown off on contact (their glow follows).
const SPARK_SIZE := 2.0
const HIT_STOP := 0.1
const HOLD := 0.14
## Size of the whole effect (sword, sparks, dust, distances).
const SCALE := 1.5
const OUT := 0.2
## Sword on screen: pommel-to-tip length in px. The picture is used only by this effect
## (assets/ui/sword-strike.png); the dice and shop keep the Kiếm icon.
const LENGTH := 400.0 * SCALE
const ICON := preload("res://assets/ui/sword-strike.png")
## Tip and pommel in the 277x948 picture; the blade axis runs pommel -> tip.
const TIP_PX := Vector2(139, 946)
const POMMEL_PX := Vector2(139, 2)

var _u := Vector2.DOWN
var _to := Vector2.ZERO
var _body: Node2D       # rotated so the tip points along +x, with the tip at its origin
var _sprite: Sprite2D
var _flash: Sprite2D    # same picture drawn additive white for the hit flash
var _add := CanvasItemMaterial.new()
var _aura: Sprite2D
## Aura strength: low while flying, flares on contact, eases back while stuck.
var _aura_k := 1.1


## Glow around the picture's outline: blur of its alpha, tinted gold, added on top of the scene.
## The quad is grown so the glow can spread past the picture's edge.
static var _aura_shader: Shader

func _aura_mat() -> ShaderMaterial:
	if _aura_shader == null:
		_aura_shader = Shader.new()
		_aura_shader.code = """
shader_type canvas_item;
render_mode blend_add;
uniform float strength = 1.0;
uniform vec4 tint : source_color = vec4(1.0, 0.38, 0.12, 1.0);
uniform float radius_px = 29.0;  // glow reach in picture pixels (the picture is not square)
const float GROW = 1.3;
void vertex() {
	VERTEX *= GROW;
	UV = (UV - 0.5) * GROW + 0.5;
}
void fragment() {
	float a = 0.0;
	float w = 0.0;
	// Smooth blur: golden-angle spiral taps with Gaussian weights (rings showed steps).
	for (int i = 0; i < 48; i++) {
		float r = sqrt((float(i) + 0.5) / 48.0);
		float ang = float(i) * 2.3999632;
		vec2 uv = UV + vec2(cos(ang), sin(ang)) * TEXTURE_PIXEL_SIZE * radius_px * r;
		float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
		float wt = exp(-r * r * 3.0);
		a += texture(TEXTURE, clamp(uv, 0.0, 1.0)).a * inside * wt;
		w += wt;
	}
	a = a / w * 1.3;
	COLOR = vec4(tint.rgb * a * strength, 1.0);
}
"""
	var m := ShaderMaterial.new()
	m.shader = _aura_shader
	return m


## Keep the aura breathing while the sword lives.
func _pulse() -> void:
	var t := 0.0
	while is_instance_valid(_aura):
		await get_tree().process_frame
		t += get_process_delta_time()
		(_aura.material as ShaderMaterial).set_shader_parameter("strength", _aura_k * (0.85 + 0.25 * sin(t * 14.0)))


func _init() -> void:
	_add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD


func _make_sword(parent: Node) -> Node2D:
	var body := Node2D.new()
	var k := LENGTH / (TIP_PX - POMMEL_PX).length()
	var axis := (TIP_PX - POMMEL_PX).normalized()
	var s := Sprite2D.new()
	s.texture = ICON
	s.scale = Vector2(k, k)
	# Turn the picture so its blade lies along +x, then shift it so the tip is at the origin.
	s.rotation = -axis.angle()
	s.position = -((TIP_PX - Vector2(ICON.get_size()) / 2.0) * k).rotated(s.rotation)
	body.add_child(s)
	parent.add_child(body)
	return body


## Sword from `from` (the foe) to `to` (the tip lands here). Returns at contact.
## `bend`: the thrust curves sideways by this many px at its middle (0 = straight); the sword
## turns along the curve, so it lands at a different angle than it set off (multi-hit variety).
func play(from: Vector2, to: Vector2, bend := 0.0) -> void:
	_to = to
	# Control point of the curve: the middle of the line pushed sideways by 2×bend.
	var ctrl := (from + to) / 2.0 + (to - from).normalized().orthogonal() * bend * 2.0
	_u = (ctrl - from).normalized()
	_body = _make_sword(self)
	_sprite = _body.get_child(0)
	_flash = _sprite.duplicate()
	_flash.material = _add
	_flash.modulate = Color(1, 1, 1, 0)
	_sprite.add_sibling(_flash)
	# Aura: a soft gold glow hugging the sword's outline, behind it, always gently pulsing.
	_aura = _sprite.duplicate()
	_aura.material = _aura_mat()
	_sprite.add_sibling(_aura)
	_body.move_child(_aura, 0)
	_pulse()
	rotation = _u.angle()
	position = from
	# Anticipation: pop in at the foe with a glint, then pull back a little.
	_body.scale = Vector2.ZERO
	var tw := create_tween()
	tw.tween_property(_body, "scale", Vector2.ONE, APPEAR).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_flash, "modulate:a", 0.8, APPEAR * 0.5)
	tw.tween_property(_flash, "modulate:a", 0.0, APPEAR)
	tw.parallel().tween_property(self, "position", from - _u * 46.0 * SCALE, WINDUP).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await tw.finished
	# Thrust: fast, leaving afterimages. The sword keeps its shape (no stretch).
	var start := position
	var th := create_tween()
	th.tween_method(func(t: float) -> void:
		var a := start.lerp(ctrl, t)
		var b := ctrl.lerp(to, t)
		position = a.lerp(b, t)
		rotation = (b - a).angle(), 0.0, 1.0, THRUST).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	for i in 4:
		get_tree().create_timer(THRUST * i / 4.0).timeout.connect(_ghost)
	await th.finished
	# Contact: freeze, the sword flashes white, sparks fly back against the final heading.
	_u = (to - ctrl).normalized()
	rotation = _u.angle()
	_flash.modulate.a = 1.0
	_aura_k = 2.4
	create_tween().tween_property(self, "_aura_k", 1.3, 0.4).set_delay(HIT_STOP)
	_impact()
	hit.emit()
	await get_tree().create_timer(HIT_STOP).timeout
	_stick()


## Faded copy left behind during the thrust (motion trail).
func _ghost() -> void:
	if not is_instance_valid(_body):
		return
	var g := Node2D.new()
	g.position = position
	g.rotation = rotation
	get_parent().add_child(g)
	get_parent().move_child(g, get_index())
	var b := _make_sword(g)
	b.get_child(0).material = _add
	g.modulate = Color(1, 0.5, 0.25, 0.45)
	var tw := g.create_tween()
	tw.tween_property(g, "modulate:a", 0.0, 0.14)
	tw.tween_callback(g.queue_free)


## Sparks bouncing back off the hit, against the sword's direction: thin hot streaks fanning out
## around -_u, each a smooth trail along its own curved path (thin and fading toward the tail)
## with a soft glow on the head; they slow, drop a little and cool from white to orange.
func _spray(p: Node) -> void:
	var dots := Node2D.new()
	dots.material = _add
	p.add_child(dots)
	var list := []
	for i in 36:
		# Fan out around the blade so the sword itself does not hide them.
		var side := randf_range(0.2, 1.05) * (1 if i % 2 == 0 else -1)
		list.append({"v": (-_u).rotated(side) * randf_range(500.0, 1300.0) * SCALE, "l": randf_range(0.25, 0.55),
			"w": randf_range(1.2, 2.6) * SCALE * SPARK_SIZE, "d": randf_range(0.0, 0.05), "g": randf_range(600.0, 1100.0) * SCALE})
	var age := [0.0]
	var glow := _soft_dot()
	dots.draw.connect(func() -> void:
		for m in list:
			var t: float = age[0] - m["d"]
			if t < 0.0 or t > m["l"]:
				continue
			var k: float = t / m["l"]
			var c := Color(1.0, 1.0 - k * 0.5, 0.8 - k * 0.7, 1.0 - k * k)
			# Trail: where the spark was over the last ~0.05 s, sampled along its path.
			var pts := PackedVector2Array()
			var cols := PackedColorArray()
			for n in 7:
				var tt := maxf(t - n * 0.008, 0.0)
				pts.append(_spark_at(m, tt))
				cols.append(Color(c.r, c.g, c.b, c.a * (1.0 - n / 6.0)))
			dots.draw_polyline_colors(pts, cols, m["w"], true)
			dots.draw_polyline_colors(pts.slice(0, 3), cols.slice(0, 3), m["w"] * 0.5 + 0.6, true)
			var r: float = m["w"] * 4.5
			dots.draw_texture_rect(glow, Rect2(pts[0] - Vector2(r, r), Vector2(r, r) * 2.0), false, Color(c.r, c.g * 0.7, c.b * 0.4, c.a * 0.7)))
	var tw := dots.create_tween()
	tw.tween_method(func(v: float) -> void:
		age[0] = v
		dots.queue_redraw(), 0.0, 0.65, 0.65)
	tw.tween_callback(dots.queue_free)


## Where spark m is t seconds after the hit: air drag slows it, gravity pulls it down.
func _spark_at(m: Dictionary, t: float) -> Vector2:
	var drag := 4.0
	var v: Vector2 = m["v"]
	return _to + v * (1.0 - exp(-drag * t)) / drag + Vector2(0, 0.5 * m["g"] * t * t)


## Impact: sparks thrown back against the thrust and slower soft dust.
func _impact() -> void:
	var p: Node = get_parent()
	_spray(p)
	# Dust: soft round puffs that drift and fade.
	var d := CPUParticles2D.new()
	d.one_shot = true
	d.amount = 10
	d.lifetime = 0.5
	d.explosiveness = 1.0
	d.spread = 180.0
	d.initial_velocity_min = 40.0 * SCALE
	d.initial_velocity_max = 140.0 * SCALE
	d.damping_min = 120.0
	d.damping_max = 200.0
	d.scale_amount_min = 10.0 * SCALE
	d.scale_amount_max = 22.0 * SCALE
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.5))
	sc.add_point(Vector2(1, 1))
	d.scale_amount_curve = sc
	var g := Gradient.new()
	g.set_color(0, Color(1, 0.6, 0.35, 0.55))
	g.set_color(1, Color(0.6, 0.15, 0.08, 0))
	d.color_ramp = g
	d.texture = _soft_dot()
	d.position = _to
	p.add_child(d)
	d.emitting = true
	get_tree().create_timer(1.0).timeout.connect(d.queue_free)


static var _dot: Texture2D

## Small round soft texture for the dust puffs.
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


## Stuck in the bar: settle from the squash, quiver like a blade in wood, then pull back out and fade.
func _stick() -> void:
	var tw := create_tween()
	tw.tween_property(_flash, "modulate:a", 0.0, 0.12)
	# Quiver: a damped wobble around the tip.
	var base := rotation
	var q := create_tween()
	for i in 6:
		var a := 0.09 * (1.0 - i / 6.0) * (1 if i % 2 == 0 else -1)
		q.tween_property(self, "rotation", base + a, HOLD / 7.0).set_trans(Tween.TRANS_SINE)
	q.tween_property(self, "rotation", base, HOLD / 7.0)
	await q.finished
	var out := create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	out.tween_property(self, "position", position - _u * 50.0 * SCALE, OUT)
	out.tween_property(self, "modulate:a", 0.0, OUT)
	await out.finished
	queue_free()
