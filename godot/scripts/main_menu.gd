extends CanvasLayer
## Main menu (title screen), shown at start-up and from the in-fight menu > Main Menu.
## Laid out like most mobile roguelikes (Slay the Spire, Dicey Dungeons, Balatro...):
## big title over the castle backdrop, a few dice tumbling around it, gems top right,
## one column of buttons, version at the bottom.
##   no run yet:  PLAY · PROGRESS · SETTINGS · QUIT
##   run going:   CONTINUE · NEW GAME · PROGRESS · SETTINGS · QUIT
## NEW GAME over a running run asks first (tap again). QUIT is hidden on phones.
## main.gd decides what each button does (signals) and opens Progress / Settings inside `root`.

signal play          ## PLAY (first run) or CONTINUE (back to the run)
signal new_game
signal progress
signal settings

const FONT := preload("res://assets/ui/font.tres")
const BG := preload("res://assets/ui/background.png")
const BANNER := preload("res://assets/ui/banner-title.png")
const GEM_BAR := preload("res://assets/ui/diamond-bar.png")
const BTN_GREEN := preload("res://assets/ui/shop/button-green.png")
const BTN_BLUE := preload("res://assets/ui/shop/button-blue.png")
const BTN_RED := preload("res://assets/ui/button-red.png")
const VERSION := "Prototype · Godot 4.7"

const GOLD := Color("f2cf6b")
const OUTLINE := Color(0.05, 0.04, 0.08)
const BTN_SIZE := Vector2(430, 120)
const BTN_TOP := 610.0
const BTN_PITCH := 122.0

## Set before adding: is there a run to go back to, and how many gems to show.
var has_run := false
var gems := 0
## NEW GAME allowed now (from the fight: only while it waits on the Roll button).
var can_restart := true

var root: Control
var _bg: TextureRect
var _title: Control
var _buttons: Array = []
var _note: Label
var _confirm := false
var _closing := false
## Floating dice: [die, base position, spin axis, spin speed, bob phase].
var _dice: Array = []
var _t := 0.0


func _ready() -> void:
	layer = 30   # over the map (15) and the shop (20)
	root = Control.new()
	root.size = Vector2(720, 1280)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)
	# Backdrop: the castle, scaled to cover the screen, drifting in slowly.
	var clip := Control.new()
	clip.size = root.size
	clip.clip_contents = true
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(clip)
	_bg = TextureRect.new()
	_bg.texture = BG
	_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_bg.size = root.size
	_bg.pivot_offset = root.size / 2.0
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip.add_child(_bg)
	var tw := create_tween().set_loops()
	tw.tween_property(_bg, "scale", Vector2.ONE * 1.07, 9.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(_bg, "scale", Vector2.ONE, 9.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	# Shade: dark at the top behind the title, darker at the bottom behind the buttons.
	_gradient(0, 420, Color(0.04, 0.02, 0.08, 0.75), Color(0.04, 0.02, 0.08, 0.0))
	_gradient(480, 800, Color(0.03, 0.02, 0.06, 0.0), Color(0.03, 0.02, 0.06, 0.92))
	_embers()

	_build_title()
	_build_gems()
	_build_buttons()
	var v := _label(root, VERSION, Vector2(0, 1228), Vector2(720, 36), 22, Color(0.7, 0.66, 0.78, 0.7), 5)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_intro()


func _process(delta: float) -> void:
	_t += delta
	for d in _dice:
		var die: Dice3D = d[0]
		die.q = (Quaternion(d[2], d[3] * delta) * die.q).normalized()
		die.position = d[1] + Vector2(0, sin(_t * 1.3 + d[4]) * 10.0)


# ---------- pieces ----------

func _label(parent: Control, t: String, pos: Vector2, sz: Vector2, fs: int, col: Color, outline: int) -> Label:
	var l := Label.new()
	l.text = t
	l.position = pos
	l.size = sz
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", OUTLINE)
	l.add_theme_constant_override("outline_size", outline)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _gradient(y0: float, h: float, top: Color, bottom: Color) -> void:
	var g := Gradient.new()
	g.set_color(0, top)
	g.set_color(1, bottom)
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	gt.width = 4
	gt.height = 128
	var r := TextureRect.new()
	r.texture = gt
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.position = Vector2(0, y0)
	r.size = Vector2(720, h)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(r)


## Warm sparks drifting up from the bottom, like the sunset glow behind the castle.
func _embers() -> void:
	var p := CPUParticles2D.new()
	p.position = Vector2(360, 1300)
	p.amount = 40
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = Vector2(380, 10)
	p.direction = Vector2(0, -1)
	p.spread = 18.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 50.0
	p.initial_velocity_max = 120.0
	p.scale_amount_min = 2.0
	p.scale_amount_max = 5.0
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.75, 0.35, 0.0))
	g.add_point(0.15, Color(1.0, 0.7, 0.3, 0.9))
	g.set_color(g.get_point_count() - 1, Color(1.0, 0.4, 0.2, 0.0))
	p.color_ramp = g
	root.add_child(p)


func _build_title() -> void:
	_title = Control.new()
	_title.size = Vector2(720, 460)
	_title.pivot_offset = Vector2(360, 300)
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_title)
	# Dice tumbling around the word, behind and in front.
	for spec in [[Vector2(118, 214), 104.0, "kiem"], [Vector2(612, 176), 84.0, "khien"], [Vector2(596, 448), 74.0, "xu"]]:
		var die := Dice3D.new()
		die.size = spec[1]
		die.position = spec[0]
		_title.add_child(die)
		die.show_face(spec[2])
		var axis := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized()
		_dice.append([die, spec[0], axis, randf_range(0.5, 0.9), randf() * TAU])
	var dice := _label(_title, "DICE", Vector2(0, 150), Vector2(720, 200), 196, GOLD, 30)
	dice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dice.add_theme_constant_override("shadow_offset_y", 10)
	dice.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	# Gold ribbon under it: "vs EVERYTHING".
	var ribbon := TextureRect.new()
	ribbon.texture = BANNER
	ribbon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ribbon.size = Vector2(640, 86)
	ribbon.position = Vector2(40, 346)
	ribbon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := ColorRect.new()  # the ribbon is hollow: dark plum inside
	fill.color = Color("2a1533")
	fill.position = ribbon.position + Vector2(40, 10)
	fill.size = ribbon.size - Vector2(80, 20)
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.add_child(fill)
	_title.add_child(ribbon)
	var vs := _label(_title, "vs  EVERYTHING", ribbon.position + Vector2(0, -2), ribbon.size, 56, Color("f5ecd8"), 14)
	vs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# The third die sits in front of the ribbon.
	_title.move_child(_dice[2][0], -1)


func _build_gems() -> void:
	var bar := TextureRect.new()
	bar.texture = GEM_BAR
	bar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bar.position = Vector2(528, 20)
	bar.size = Vector2(169, 81)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bar)
	var l := _label(bar, str(gems), Vector2(62, 6), Vector2(98, 69), 35, Color.WHITE, 8)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _build_buttons() -> void:
	var items: Array = []
	if has_run:
		items = [["CONTINUE", "play", BTN_GREEN], ["NEW GAME", "new_game", BTN_BLUE]]
	else:
		items = [["PLAY", "play", BTN_GREEN]]
	items += [["PROGRESS", "progress", BTN_BLUE], ["SETTINGS", "settings", BTN_BLUE]]
	if not (OS.has_feature("mobile") or OS.has_feature("web")):
		items.append(["QUIT", "quit", BTN_RED])
	# Fewer buttons sit a little lower, so the column stays centred in the dark band.
	var top := BTN_TOP + (5 - items.size()) * BTN_PITCH / 2.0
	for i in items.size():
		var it: Array = items[i]
		var b := TextureButton.new()
		b.texture_normal = it[2]
		b.ignore_texture_size = true
		b.stretch_mode = TextureButton.STRETCH_SCALE
		var sz := BTN_SIZE if i == 0 else BTN_SIZE * Vector2(0.9, 0.9)
		if it[1] == "quit":
			sz = Vector2(250, 90)
		b.size = sz
		b.position = Vector2((720 - sz.x) / 2.0, top + i * BTN_PITCH + (BTN_SIZE.y - sz.y) / 2.0)
		b.pivot_offset = sz / 2.0
		b.button_down.connect(func(): b.scale = Vector2(0.94, 0.94))
		b.button_up.connect(func(): b.scale = Vector2.ONE)
		b.pressed.connect(pick.bind(it[1]))
		b.set_meta("id", it[1])
		root.add_child(b)
		var fs := 56 if i == 0 else (40 if it[1] == "quit" else 46)
		var l := _label(b, it[0], Vector2(0, -4), sz, fs, Color.WHITE, 12)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_buttons.append(b)
	# Small line under NEW GAME for its "tap again".
	_note = _label(root, "", Vector2(0, 0), Vector2(720, 30), 24, Color("ff9a7a"), 8)
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


## Title drops in, buttons slide up one after another.
func _intro() -> void:
	_title.modulate.a = 0.0
	_title.scale = Vector2.ONE * 0.8
	var tw := create_tween().set_parallel()
	tw.tween_property(_title, "modulate:a", 1.0, 0.3)
	tw.tween_property(_title, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for i in _buttons.size():
		var b: TextureButton = _buttons[i]
		var y := b.position.y
		b.position.y = y + 60
		b.modulate.a = 0.0
		var bt := create_tween().set_parallel()
		bt.tween_property(b, "position:y", y, 0.35).set_delay(0.15 + i * 0.06).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		bt.tween_property(b, "modulate:a", 1.0, 0.2).set_delay(0.15 + i * 0.06)
	# The first button breathes, to show where to tap.
	var first: TextureButton = _buttons[0]
	var pulse := create_tween().set_loops()
	pulse.tween_interval(0.8)
	pulse.tween_property(first, "scale", Vector2.ONE * 1.04, 0.5).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(first, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_SINE)


## Do a button (also called by the autotest).
func pick(id: String) -> void:
	if _closing:
		return
	if id != "new_game":
		_confirm = false
		_note.text = ""
	match id:
		"play":
			play.emit()
		"new_game":
			var nb: TextureButton = _button("new_game")
			_note.position.y = nb.position.y + nb.size.y - 2
			if not can_restart:
				_note.text = "Only on your turn, with the Roll button up"
				return
			if not _confirm:
				_confirm = true
				_note.text = "Your current run will be lost. Tap again"
				return
			new_game.emit()
		"progress":
			progress.emit()
		"settings":
			settings.emit()
		"quit":
			get_tree().quit()


func _button(id: String) -> TextureButton:
	for b in _buttons:
		if b.get_meta("id") == id:
			return b
	return null


## Fade out and go away (main.gd calls this once the game behind is ready).
func close() -> void:
	if _closing:
		return
	_closing = true
	var tw := create_tween()
	tw.tween_property(root, "modulate:a", 0.0, 0.25)
	await tw.finished
	queue_free()
