extends Control
## Health or shield bar built from two nine-patch textures (frame and fill) with a
## centered "value/max" label. When the value drops, the fill snaps down at once and the lost
## part stays behind as a bright trail (flashes light, then red) that drains away after a beat.

@export var bg: Texture2D
@export var fill: Texture2D
@export var bg_margin := 14
@export var fill_margin := 10
@export var inset := 4.0
@export var font_size := 38
## Show "value/max" when true, only "value" when false.
@export var show_max := true
## Colour of the "just lost" trail.
@export var trail_color := Color("ff2b2b")

var max_value := 100.0
var shown := 100.0:
	set(v):
		shown = v
		queue_redraw()
## Right end of the damage trail; equals `shown` when there is no trail.
var trail := 100.0:
	set(v):
		trail = v
		queue_redraw()
var lbl := Label.new()
var _sb_bg := StyleBoxTexture.new()
var _sb_fill := StyleBoxTexture.new()
var _sb_trail := StyleBoxFlat.new()
var _value := -1.0
var _trail_tw: Tween
## Healing shine: a soft green band sweeping across the fill (0..1 = left..right), -1 = off.
var _shine := -1.0:
	set(v):
		_shine = v
		queue_redraw()
## Green glow over the healed part of the fill, fading out (0..1).
var _heal_k := 0.0:
	set(v):
		_heal_k = v
		queue_redraw()
## Fill width before the heal, as a fraction of the bar, for the healed-part glow.
var _heal_from := 0.0


func _ready() -> void:
	_sb_bg.texture = bg
	_sb_bg.set_texture_margin_all(bg_margin)
	_sb_fill.texture = fill
	_sb_fill.set_texture_margin_all(fill_margin)
	_sb_trail.bg_color = trail_color
	_sb_trail.set_corner_radius_all(6)
	lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	lbl.add_theme_constant_override("outline_size", 10)
	add_child(lbl)
	# Germania One digits sit ~15% of the font size below the line centre; lift them so they read centred.
	var nudge := roundf(font_size * 0.15)
	lbl.offset_top = -nudge
	lbl.offset_bottom = -nudge


func set_values(v: float, m: float, animate := true) -> void:
	max_value = maxf(m, 1.0)
	lbl.text = ("%d/%d" % [v, m]) if show_max else str(int(v))
	var old := _value
	_value = v
	if not animate or old < 0.0:
		shown = v
		trail = v
		return
	if v == old:
		return
	if v < old:
		# Fill drops right away; the lost chunk stays lit, then drains after a short hold.
		if _trail_tw:
			_trail_tw.kill()
		trail = maxf(trail, shown)
		create_tween().tween_property(self, "shown", v, 0.08)
		_sb_trail.bg_color = Color(1, 0.92, 0.85)
		_trail_tw = create_tween()
		_trail_tw.tween_property(_sb_trail, "bg_color", trail_color, 0.18)
		_trail_tw.parallel().tween_callback(queue_redraw).set_delay(0.18)
		_trail_tw.tween_interval(0.3)
		_trail_tw.tween_property(self, "trail", v, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	else:
		# Healing just slides up; no trail.
		trail = v
		create_tween().tween_property(self, "shown", v, 0.25)


## Poison: the bar flashes sickly green and shivers.
func poison_glow() -> void:
	modulate = Color(1.1, 1.6, 0.8)
	var x0 := position.x
	create_tween().tween_property(self, "modulate", Color.WHITE, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	var sh := create_tween()
	for i in 5:
		sh.tween_property(self, "position:x", x0 + (5.0 - i) * (1.0 if i % 2 == 0 else -1.0), 0.035)
	sh.tween_property(self, "position:x", x0, 0.035)


## Healing glow: the bar flashes green, the new part of the fill glows, a shine sweeps across.
func heal_glow() -> void:
	_heal_from = clampf(shown / max_value, 0.0, 1.0)
	modulate = Color(1.3, 2.0, 1.5)
	var tw := create_tween().set_parallel()
	tw.tween_property(self, "modulate", Color.WHITE, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_heal_k = 1.0
	tw.tween_property(self, "_heal_k", 0.0, 0.5).set_delay(0.15)
	_shine = 0.0
	tw.tween_property(self, "_shine", 1.0, 0.3).set_delay(0.05).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.chain().tween_callback(func(): _shine = -1.0)


func _process(_delta: float) -> void:
	# Keep redrawing while the trail colour is fading.
	if _trail_tw and _trail_tw.is_running():
		queue_redraw()


func _draw() -> void:
	draw_style_box(_sb_bg, Rect2(Vector2.ZERO, size))
	var r := Rect2(Vector2(inset, inset), size - Vector2(inset, inset) * 2.0)
	var w := r.size.x * clampf(shown / max_value, 0.0, 1.0)
	var tw := r.size.x * clampf(trail / max_value, 0.0, 1.0)
	if tw > w + 0.5:
		var x0 := maxf(w - 6.0, 0.0)
		draw_style_box(_sb_trail, Rect2(r.position + Vector2(x0, 0), Vector2(tw - x0, r.size.y)))
	if w > 0.5:
		draw_style_box(_sb_fill, Rect2(r.position, Vector2(maxf(w, fill_margin * 2.0), r.size.y)))
	# Healing: the newly filled part glows green, and a light band sweeps along the fill.
	if _heal_k > 0.0 and w > 0.5:
		var x0 := r.size.x * _heal_from
		if w > x0 + 1.0:
			draw_rect(Rect2(r.position + Vector2(x0, 2), Vector2(w - x0, r.size.y - 4)), Color(0.5, 1.0, 0.7, 0.45 * _heal_k))
	if _shine >= 0.0 and w > 0.5:
		var cx := r.position.x + w * _shine
		for i in 5:
			var hw := 34.0 - i * 6.0
			var a0 := maxf(cx - hw, r.position.x)
			var a1 := minf(cx + hw, r.position.x + w)
			if a1 > a0:
				draw_rect(Rect2(Vector2(a0, r.position.y + 2), Vector2(a1 - a0, r.size.y - 4)), Color(0.8, 1.0, 0.85, 0.13))
