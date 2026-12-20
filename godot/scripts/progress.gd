extends Control
## Progress screen (menu > Progress): what the player has done over every run, kept in
## user://progress.cfg (load_data() / record()). Same stone frame as Settings, content scrolls.
##  - Totals: runs, fights won, deaths, bosses beaten, furthest fight reached, Devil fights won/lost.
##  - Dice faces: every face in unlock order; ones opened at least once in colour, the rest dark
##    with the win that opens them ("Win 4").
##  - Foes: the demo's foes in route order; met ones show their picture, name and times beaten,
##    unmet ones a dark shape and "???".
## Tap a face or a foe to read about it on the line under the title.

signal closed

const FONT := preload("res://assets/ui/font.tres")
const FRAME := preload("res://assets/ui/settings/frame.webp")
const BTN := preload("res://assets/ui/button-red.png")
## Save file (the progress test points it at its own file).
static var cfg := "user://progress.cfg"

const PANEL := Vector2(660, 1160)
const PANEL_Y := 50.0
const FRAME_SCALE := 0.36
const FRAME_MARGIN := 60
const GOLD := Color("f2cf6b")
const DIM := Color(0.72, 0.76, 0.8)
const LOCKED := Color(0.12, 0.12, 0.14)

## Totals shown in the top boxes: key in the save, caption.
const TOTALS := [["runs", "Runs"], ["wins", "Fights won"], ["deaths", "Deaths"],
	["bosses", "Bosses beaten"], ["best", "Furthest fight"], ["devil", "Devil duels won"]]

## Off in autotests so they don't fill the player's save.
static var enabled := true
var _info: Label
var _panel: Control
var _dim: ColorRect


# ---------- save ----------

static func load_data() -> Dictionary:
	var c := ConfigFile.new()
	c.load(cfg)
	return {
		"faces": c.get_value("p", "faces", ["kiem", "khien", "xu"]),
		"seen": c.get_value("p", "seen", []),
		"beaten": c.get_value("p", "beaten", {}),
		"stats": c.get_value("p", "stats", {}),
	}


static func _save(d: Dictionary) -> void:
	var c := ConfigFile.new()
	for k in d:
		c.set_value("p", k, d[k])
	c.save(cfg)


## Something happened (main.gd calls these):
##  "run"             a run starts
##  "seen", foe key   a foe shows up
##  "win", foe key    a foe is beaten (arg2 true: a boss)
##  "death"           Bảo went down (not in the Devil's fight)
##  "faces", [keys]   faces open now
##  "best", step      reached this fight (route index)
##  "devil", won      a Devil fight ended
static func record(what: String, arg = null, arg2 = null) -> void:
	if not enabled:
		return
	var d := load_data()
	var st: Dictionary = d["stats"]
	match what:
		"run", "death":
			var k := "runs" if what == "run" else "deaths"
			st[k] = int(st.get(k, 0)) + 1
		"seen":
			if not arg in d["seen"]:
				d["seen"].append(arg)
		"win":
			d["beaten"][arg] = int(d["beaten"].get(arg, 0)) + 1
			st["wins"] = int(st.get("wins", 0)) + 1
			if arg2:
				st["bosses"] = int(st.get("bosses", 0)) + 1
		"faces":
			for k in arg:
				if not k in d["faces"]:
					d["faces"].append(k)
		"best":
			st["best"] = maxi(int(st.get("best", 0)), int(arg) + 1)
		"devil":
			var k := "devil" if arg else "devil_lost"
			st[k] = int(st.get(k, 0)) + 1
	_save(d)


## Every face in the order it opens, with the win that opens it (0 = from the start).
static func face_order() -> Array:
	var out := [["kiem", 0], ["khien", 0], ["xu", 0]]
	for t in Data.UNLOCKS.size():
		for k in Data.UNLOCKS[t]:
			out.append([k, t + 1])
	return out


# ---------- screen ----------

func _ready() -> void:
	size = Vector2(720, 1280)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.7)
	_dim.size = size
	_dim.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed: close())
	add_child(_dim)
	_panel = Control.new()
	_panel.size = PANEL
	_panel.position = Vector2((720 - PANEL.x) / 2.0, PANEL_Y)
	_panel.pivot_offset = PANEL / 2.0
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)
	var np := NinePatchRect.new()
	np.texture = FRAME
	for m in ["patch_margin_left", "patch_margin_right", "patch_margin_top", "patch_margin_bottom"]:
		np.set(m, FRAME_MARGIN)
	np.size = PANEL / FRAME_SCALE
	np.scale = Vector2.ONE * FRAME_SCALE
	np.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(np)
	_label(_panel, "PROGRESS", Vector2(0, 30), Vector2(PANEL.x, 64), 54, GOLD, 12)
	_info = _label(_panel, "Tap a face or a foe to read about it", Vector2(40, 96), Vector2(PANEL.x - 80, 60), 22, DIM, 6)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var line := ColorRect.new()
	line.color = Color(0.55, 0.6, 0.66, 0.35)
	line.position = Vector2(48, 160)
	line.size = Vector2(PANEL.x - 96, 3)
	_panel.add_child(line)
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(30, 170)
	scroll.size = Vector2(PANEL.x - 60, PANEL.y - 170 - 150)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_panel.add_child(scroll)
	var body := Control.new()
	body.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll.add_child(body)
	body.custom_minimum_size = Vector2(scroll.size.x, _build_body(body, scroll.size.x))
	# CLOSE
	var b := TextureButton.new()
	b.texture_normal = BTN
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	b.size = Vector2(250, 90)
	b.position = Vector2((PANEL.x - 250) / 2.0, PANEL.y - 130)
	b.pivot_offset = b.size / 2.0
	b.pressed.connect(close)
	b.button_down.connect(func(): b.scale = Vector2(0.94, 0.94))
	b.button_up.connect(func(): b.scale = Vector2.ONE)
	_panel.add_child(b)
	_label(b, "CLOSE", Vector2(0, -4), b.size, 38, Color.WHITE, 10)
	_dim.modulate.a = 0.0
	_panel.scale = Vector2(0.9, 0.9)
	_panel.modulate.a = 0.0
	var tw := create_tween().set_parallel()
	tw.tween_property(_dim, "modulate:a", 1.0, 0.15)
	tw.tween_property(_panel, "modulate:a", 1.0, 0.12)
	tw.tween_property(_panel, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Fills the scrolling part; returns its height.
func _build_body(body: Control, w: float) -> float:
	var d := load_data()
	var st: Dictionary = d["stats"]
	var y := 10.0
	# Totals: 3 boxes a row.
	var bw := (w - 20) / 3.0
	for i in TOTALS.size():
		var key: String = TOTALS[i][0]
		var box := Panel.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0.35)
		sb.set_corner_radius_all(10)
		box.add_theme_stylebox_override("panel", sb)
		box.position = Vector2((i % 3) * (bw + 10), y + (i / 3) * 112)
		box.size = Vector2(bw, 102)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body.add_child(box)
		var v := str(int(st.get(key, 0)))
		if key == "best":
			v = "%d/%d" % [int(st.get("best", 0)), Data.route.size()]
		elif key == "devil":
			v = "%d/%d" % [int(st.get("devil", 0)), int(st.get("devil", 0)) + int(st.get("devil_lost", 0))]
		_label(box, v, Vector2(0, 8), Vector2(bw, 50), 44, Color.WHITE, 10)
		_label(box, TOTALS[i][1], Vector2(0, 58), Vector2(bw, 34), 21, DIM, 5)
	y += 112 * 2 + 16
	# Faces.
	var order := face_order()
	var have: Array = d["faces"]
	var n_have := order.filter(func(e): return e[0] in have).size()
	_label(body, "DICE FACES  %d/%d" % [n_have, order.size()], Vector2(0, y), Vector2(w, 50), 36, GOLD, 10)
	y += 58
	var cols := 6
	var cw := w / cols
	for i in order.size():
		var k: String = order[i][0]
		var got: bool = k in have
		var cell := _cell(body, Vector2((i % cols) * cw, y + (i / cols) * 120), Vector2(cw, 116))
		var ic := _icon(cell, Dice3D.face_icon(k), Vector2((cw - 72) / 2, 6), 72)
		ic.modulate = Color.WHITE if got else LOCKED
		var cap: String = Dice3D.FACE_EN.get(k, k) if got else "Win %d" % order[i][1]
		var cl := _label(cell, cap, Vector2(0, 80), Vector2(cw, 30), 17, Color.WHITE if got else DIM, 5)
		cl.clip_text = true
		var txt: String = "%s: %s" % [Dice3D.FACE_EN.get(k, k), _face_text(k)] if got else "Locked. Win %d fights in a run to open it." % order[i][1]
		cell.pressed.connect(_say.bind(txt))
	y += ceili(order.size() / float(cols)) * 120 + 16
	# Foes.
	var keys: Array = []
	for r in Data.route:
		if not r["k"] in keys:
			keys.append(r["k"])
	var seen: Array = d["seen"]
	var beaten: Dictionary = d["beaten"]
	_label(body, "FOES MET  %d/%d" % [keys.filter(func(k): return k in seen).size(), keys.size()], Vector2(0, y), Vector2(w, 50), 36, GOLD, 10)
	y += 58
	cols = 4
	cw = w / cols
	for i in keys.size():
		var k: String = keys[i]
		var foe: Dictionary = Data.FOES[k]
		var met: bool = k in seen
		var cell := _cell(body, Vector2((i % cols) * cw, y + (i / cols) * 170), Vector2(cw, 164))
		var ic := _icon(cell, load("res://assets/foes/art/%s.svg" % foe["a"]), Vector2((cw - 100) / 2, 4), 100)
		ic.modulate = Color.WHITE if met else LOCKED
		var nl := _label(cell, foe["n"] if met else "???", Vector2(2, 104), Vector2(cw - 4, 30), 18, Color.WHITE if met else DIM, 5)
		nl.clip_text = true
		var n := int(beaten.get(k, 0))
		if met:
			_label(cell, "Beaten ×%d" % n, Vector2(0, 132), Vector2(cw, 26), 17, Color("7bffa0") if n > 0 else DIM, 4)
		var kind: String = Data.KIND_OF[foe["t"]]
		var txt: String = "%s (%s, zone %d): beaten %d time%s." % [foe["n"], kind, _zone_of(k) + 1, n, "" if n == 1 else "s"] if met else "Not met yet."
		cell.pressed.connect(_say.bind(txt))
	y += ceili(keys.size() / float(cols)) * 170
	return y + 20


func _face_text(k: String) -> String:
	var m := get_parent()
	if m and m.has_method("face_text"):
		return m.face_text(k)
	return Dice3D.FACE_DESC.get(k, "")


func _zone_of(k: String) -> int:
	for r in Data.route:
		if r["k"] == k:
			return r["zone"]
	return 0


func _say(t: String) -> void:
	_info.text = t
	_info.add_theme_color_override("font_color", Color.WHITE)


## Tappable cell that lets drags through to the scroll.
func _cell(parent: Control, pos: Vector2, sz: Vector2) -> Button:
	var b := Button.new()
	b.position = pos
	b.size = sz
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_filter = Control.MOUSE_FILTER_PASS
	for s in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		b.add_theme_stylebox_override(s, StyleBoxEmpty.new())
	parent.add_child(b)
	return b


func _icon(parent: Control, tex: Texture2D, pos: Vector2, s: float) -> TextureRect:
	var t := TextureRect.new()
	t.texture = tex
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.position = pos
	t.size = Vector2(s, s)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(t)
	return t


func _label(parent: Control, t: String, pos: Vector2, sz: Vector2, fs: int, col: Color, outline: int) -> Label:
	var l := Label.new()
	l.text = t
	l.position = pos
	l.size = sz
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.07))
	l.add_theme_constant_override("outline_size", outline)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _unhandled_key_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


func close() -> void:
	var tw := create_tween().set_parallel()
	tw.tween_property(_dim, "modulate:a", 0.0, 0.15)
	tw.tween_property(_panel, "modulate:a", 0.0, 0.12)
	await tw.finished
	closed.emit()
	queue_free()
