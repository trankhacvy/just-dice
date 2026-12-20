class_name FaceTally
extends Control
## Row of face icons with how many of each the player has on all their dice ("×4" badge on each icon).
## Used under the "your dice" review and the carve screen. One row, centred in `size.x`; chips shrink
## when there are too many kinds to fit. Kinds keep a fixed order (Dice3D.FACE_EN) so they don't jump
## around when a count changes.

const FONT := preload("res://assets/ui/font.tres")
## Chip (icon square) size when there is room; the gap between chips.
const CHIP := 64.0
const GAP := 14.0
## Space between the chips and the edge of the dark backing.
const PAD := Vector2(18, 8)
const COL_TEXT := Color("f5e6c8")
const COL_UP := Color("4fe0a2")
const COL_DOWN := Color("ff6a5c")


## dice: Array of 6-face Arrays. delta: face -> +n / -n shown as a change (green / red count),
## e.g. the carve preview. A face with delta shows even when its count is 0.
func set_faces(dice: Array, delta := {}) -> void:
	for c in get_children():
		c.queue_free()
	var count := {}
	for d in dice:
		for k in d:
			count[k] = count.get(k, 0) + 1
	for k in delta:
		count[k] = count.get(k, 0) + delta[k]
	var kinds := []
	for k in Dice3D.FACE_EN:
		if count.has(k) and (count[k] > 0 or delta.has(k)):
			kinds.append(k)
	for k in count:  # faces missing from FACE_EN, if any, go last
		if not k in kinds and (count[k] > 0 or delta.has(k)):
			kinds.append(k)
	if kinds.is_empty():
		return
	var chip := minf(CHIP, (size.x - GAP * (kinds.size() - 1)) / kinds.size())
	var gap := minf(GAP, chip * 0.2)
	var w := kinds.size() * chip + (kinds.size() - 1) * gap
	var x := (size.x - w) / 2.0
	# Dark pill with a thin gold edge behind the row, so it reads over the arena too.
	var bg := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.04, 0.03, 0.82)
	sb.border_color = Color("6b5422")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(int(chip * 0.35))
	bg.add_theme_stylebox_override("panel", sb)
	bg.position = Vector2(x - PAD.x, -PAD.y)
	bg.size = Vector2(w + PAD.x * 2 + chip * 0.15, chip + PAD.y * 2 + chip * 0.15)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	for k in kinds:
		_chip(k, count[k], delta.get(k, 0), Vector2(x, 0), chip)
		x += chip + gap


func _chip(k: String, n: int, dn: int, pos: Vector2, s: float) -> void:
	var box := Control.new()
	box.position = pos
	box.size = Vector2(s, s)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	var ic := TextureRect.new()
	ic.texture = Dice3D.face_icon(k)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.size = box.size
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if n <= 0:
		ic.modulate = Color(1, 1, 1, 0.35)
	box.add_child(ic)
	# Count badge sits on the bottom-right corner of the icon.
	var l := Label.new()
	l.text = "×%d" % n
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", int(round(s * 0.44)))
	l.add_theme_constant_override("outline_size", int(round(s * 0.14)))
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_color_override("font_color", COL_UP if dn > 0 else (COL_DOWN if dn < 0 else COL_TEXT))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	l.position = Vector2(-s * 0.3, s * 0.3)
	l.size = Vector2(s * 1.4, s * 0.85)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(l)
