extends SceneTree
## Turn hand-made vector face art (tools/icon_art/<face>.svg) into painted-looking dice icons:
## rasterised, given grain and blotchy paint texture, trimmed and centred like cut_icons.gd.
## Run (from the godot folder):
##   Godot --headless --path . -s tools/paint_icons.gd [-- --only=bua,dua]
## Writes assets/icons/faces/<face>.png.

const SRC := "res://tools/icon_art/"
const OUT := "res://assets/icons/faces/"
const RASTER := 768  # rasterise big, scale down at the end for clean edges
const SIZE := 384
const PAD := 0.06


func _init() -> void:
	var only: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",")
	for f in DirAccess.get_files_at(SRC):
		if f.get_extension() == "svg" and (only.is_empty() or f.get_basename() in only):
			_paint(f)
	quit()


func _paint(file: String) -> void:
	var img := Image.new()
	var err := img.load_svg_from_string(FileAccess.get_file_as_string(SRC + file), RASTER / 384.0)
	if err != OK:
		push_error("cannot load %s" % file)
		return
	img.convert(Image.FORMAT_RGBA8)
	var grain := FastNoiseLite.new()
	grain.noise_type = FastNoiseLite.TYPE_VALUE
	grain.frequency = 0.35
	grain.seed = hash(file)
	var blot := FastNoiseLite.new()
	blot.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	blot.frequency = 0.012
	blot.fractal_octaves = 3
	blot.seed = hash(file) + 7
	var w := img.get_width()
	var h := img.get_height()
	var box := Rect2i()
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			if c.a < 0.02:
				continue
			box = box.expand(Vector2i(x, y)) if box.has_area() else Rect2i(x, y, 1, 1)
			var lum := (c.r + c.g + c.b) / 3.0
			if lum < 0.1:
				continue  # ink stays ink
			# Paint: fine grain plus soft blotches, stronger on the lit parts.
			var k := 1.0 + grain.get_noise_2d(x, y) * 0.12 + blot.get_noise_2d(x, y) * 0.2 * (0.4 + lum)
			img.set_pixel(x, y, Color(c.r * k, c.g * k, c.b * k, c.a))
	box = box.grow(2).intersection(Rect2i(0, 0, w, h))
	var art := img.get_region(box)
	var fit := SIZE * (1.0 - PAD * 2.0) / maxi(art.get_width(), art.get_height())
	art.resize(maxi(1, int(art.get_width() * fit)), maxi(1, int(art.get_height() * fit)), Image.INTERPOLATE_LANCZOS)
	var out := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	out.blit_rect(art, Rect2i(Vector2i.ZERO, art.get_size()), (Vector2i(SIZE, SIZE) - art.get_size()) / 2)
	out.save_png(OUT + file.get_basename() + ".png")
	print("painted ", file.get_basename())
