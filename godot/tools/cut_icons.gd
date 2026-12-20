extends SceneTree
## Turn painted face art on white paper into dice icons: white background removed, trimmed,
## centred on a square canvas and sized so every icon looks about as big on the die.
## Run (from the godot folder):
##   Godot --headless --path . -s tools/cut_icons.gd
## Reads assets/icons/faces/src/<face>.webp, writes assets/icons/faces/<face>.png.

const SRC := "res://assets/icons/faces/src/"
const OUT := "res://assets/icons/faces/"
const WORK := 512  # processing size
const SIZE := 384  # output size
const PAD := 0.06  # empty margin around the art
## Paper: grey-ish and light. Flooded in from the border, so whites inside the outline stay.
const BG_SAT := 0.16
const BG_LUM := 0.55
## Big enclosed white areas (inside a ring, inside an open mouth) are paper too; small ones are highlights.
const HOLE_LUM := 0.94
const HOLE_SAT := 0.06
const HOLE_MIN := 1200
## Share of the canvas the art may cover; solid shapes (bomb, plus) are shrunk to this.
const MAX_COVER := 0.5


func _init() -> void:
	var d := DirAccess.open(SRC)
	for f in d.get_files():
		if f.get_extension() in ["webp", "png", "jpg"]:
			_cut(f)
	quit()


func _lum(c: Color) -> float:
	return (c.r + c.g + c.b) / 3.0


func _sat(c: Color) -> float:
	return maxf(c.r, maxf(c.g, c.b)) - minf(c.r, minf(c.g, c.b))


func _cut(file: String) -> void:
	var img := Image.load_from_file(SRC + file)
	img.convert(Image.FORMAT_RGBA8)
	# Keep the aspect ratio: scale the long side to WORK, centre on a clear square.
	var k0 := float(WORK) / maxi(img.get_width(), img.get_height())
	img.resize(maxi(1, int(img.get_width() * k0)), maxi(1, int(img.get_height() * k0)), Image.INTERPOLATE_LANCZOS)
	var sq := Image.create(WORK, WORK, false, Image.FORMAT_RGBA8)
	sq.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), (Vector2i(WORK, WORK) - img.get_size()) / 2)
	img = sq
	var w := img.get_width()
	var h := img.get_height()
	var bg := PackedByteArray()
	bg.resize(w * h)
	# Art that already has a transparent background (UI icons): those pixels count as paper.
	for i in w * h:
		if img.get_pixel(i % w, i / w).a < 0.05:
			bg[i] = 1
	# Flood the paper in from the border.
	var stack: Array[int] = []
	for x in w:
		stack.append(x)
		stack.append((h - 1) * w + x)
	for y in h:
		stack.append(y * w)
		stack.append(y * w + w - 1)
	while not stack.is_empty():
		var i: int = stack.pop_back()
		if bg[i]:
			continue
		var c := img.get_pixel(i % w, i / w)
		if c.a >= 0.05 and (_sat(c) > BG_SAT or _lum(c) < BG_LUM):
			continue
		bg[i] = 1
		var x := i % w
		var y := i / w
		if x > 0: stack.append(i - 1)
		if x < w - 1: stack.append(i + 1)
		if y > 0: stack.append(i - w)
		if y < h - 1: stack.append(i + w)
	# Large white holes inside the art.
	var seen := PackedByteArray()
	seen.resize(w * h)
	for start in w * h:
		if bg[start] or seen[start]:
			continue
		var c0 := img.get_pixel(start % w, start / w)
		if _lum(c0) < HOLE_LUM or _sat(c0) > HOLE_SAT:
			continue
		var comp: Array[int] = []
		stack = [start]
		while not stack.is_empty():
			var i: int = stack.pop_back()
			if seen[i] or bg[i]:
				continue
			var c := img.get_pixel(i % w, i / w)
			if _lum(c) < HOLE_LUM or _sat(c) > HOLE_SAT:
				continue
			seen[i] = 1
			comp.append(i)
			var x := i % w
			var y := i / w
			if x > 0: stack.append(i - 1)
			if x < w - 1: stack.append(i + 1)
			if y > 0: stack.append(i - w)
			if y < h - 1: stack.append(i + w)
		if comp.size() >= HOLE_MIN:
			for i in comp:
				bg[i] = 1
			# Grow 3 px into the light edge around the hole so it fades like the outer edge.
			for ring in 3:
				var edge: Array[int] = []
				for i in comp:
					var x := i % w
					var y := i / w
					for n in [i - 1 if x > 0 else -1, i + 1 if x < w - 1 else -1, i - w if y > 0 else -1, i + w if y < h - 1 else -1]:
						if n >= 0 and not bg[n]:
							var cn := img.get_pixel(n % w, n / w)
							if _lum(cn) >= BG_LUM and _sat(cn) <= BG_SAT:
								bg[n] = 1
								edge.append(n)
				comp = edge
	# Paper pixels fade out by how white they are (soft edge against the dark outline).
	var used := 0
	for i in w * h:
		var x := i % w
		var y := i / w
		var c := img.get_pixel(x, y)
		if c.a < 0.05:
			img.set_pixel(x, y, Color(0, 0, 0, 0))
		elif bg[i]:
			var a := clampf((0.97 - _lum(c)) / (0.97 - BG_LUM), 0.0, 1.0)
			if a < 0.05:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
			else:
				img.set_pixel(x, y, Color(0.06, 0.05, 0.05, a))
		else:
			used += 1
	# Trim, then centre on a square canvas.
	var r := img.get_used_rect()
	var art := img.get_region(r)
	var side := maxf(r.size.x, r.size.y)
	var fit := (1.0 - 2.0 * PAD)
	var cover := float(used) / (side * side) * fit * fit
	var k := minf(1.0, sqrt(MAX_COVER / maxf(cover, 0.001)))
	var scale := SIZE * fit * k / side
	art.resize(maxi(1, int(r.size.x * scale)), maxi(1, int(r.size.y * scale)), Image.INTERPOLATE_LANCZOS)
	var out := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	out.blit_rect(art, Rect2i(Vector2i.ZERO, art.get_size()), (Vector2i(SIZE, SIZE) - art.get_size()) / 2)
	var name := file.get_basename()
	out.save_png(OUT + name + ".png")
	print("%s: art %dx%d, cover %.2f, scale %.2f" % [name, r.size.x, r.size.y, cover, k])
