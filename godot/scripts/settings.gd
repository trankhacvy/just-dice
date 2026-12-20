extends Control
## Settings panel (main menu > Settings, or in-fight menu > Options): a stone frame
## (assets/ui/settings/frame.webp, drawn as a nine-patch so the border stays thin) over a dimmed
## screen. Basic options found in most mobile roguelikes:
##   AUDIO     Music, Sound (volume sliders on the Music / SFX buses; the game has no sounds yet)
##   DISPLAY   CRT filter (crt.gd over everything), Screen shake
##   GAMEPLAY  Game speed 1× / 1.5× / 2× (Engine.time_scale), Vibration (phones)
##   DEMO      Demo buttons (the VFX test buttons on the fight screen, key T)
## Every option is saved at once in user://settings.cfg; Settings.opt(key) reads one,
## Settings.apply_all() puts the saved audio and speed in place at start-up.
## Close with CLOSE, a tap outside the frame, or Esc.

signal demo_ui_changed(on: bool)
signal closed

const FONT := preload("res://assets/ui/font.tres")
const FRAME := preload("res://assets/ui/settings/frame.webp")
const BTN := preload("res://assets/ui/button-red.png")
const CFG := "user://settings.cfg"

## Saved options and their defaults ([section, key, default]).
const OPTS := {
	"music": ["audio", "music", 0.8],
	"sound": ["audio", "sound", 1.0],
	"speed": ["game", "speed", 1.0],
	"crt": ["display", "crt", true],
	"shake": ["game", "shake", true],
	"vibrate": ["game", "vibrate", true],
	"demo": ["ui", "demo_buttons", false],
}
const SPEEDS := [1.0, 1.5, 2.0]

const PANEL := Vector2(640, 1080)    ## frame size on screen
const PANEL_Y := 100.0               ## top of the frame
const ROW := 78.0                    ## row to row inside a section
const GAP := 90.0                    ## last row of a section to the next heading
const FRAME_SCALE := 0.36            ## source pixels -> screen (border ≈ 60 px in the picture)
const FRAME_MARGIN := 60             ## nine-patch margin, source pixels
const PAD := 56.0                    ## left/right inner margin
const SWITCH := Vector2(124, 58)
const SLIDER_W := 260.0
const ON_COL := Color("4fae4a")
const OFF_COL := Color("4a4f57")
const GOLD := Color("f2cf6b")
const DIM := Color(0.72, 0.76, 0.8)
const OUTLINE := Color(0.05, 0.05, 0.07)

var demo_ui := false
var _panel: Control
var _dim: ColorRect
## Switch parts by option key: {track, knob, state}.
var _switches := {}
## Slider parts by option key: {fill, knob, pct}.
var _sliders := {}
var _speed_btns: Array = []


# ---------- saved options ----------

## Read once from the file, then kept here (shake() asks on every hit).
static var _cache := {}

static func opt(key: String) -> Variant:
	if key in _cache:
		return _cache[key]
	var o: Array = OPTS[key]
	var c := ConfigFile.new()
	var v: Variant = o[2]
	if c.load(CFG) == OK:
		v = c.get_value(o[0], o[1], o[2])
	_cache[key] = v
	return v


static func save_opt(key: String, v: Variant) -> void:
	var o: Array = OPTS[key]
	var c := ConfigFile.new()
	c.load(CFG)
	c.set_value(o[0], o[1], v)
	c.save(CFG)
	_cache[key] = v
	_apply(key, v)


## Kept for main.gd and old tests.
static func load_demo_ui() -> bool:
	return bool(opt("demo"))


static func save_demo_ui(on: bool) -> void:
	save_opt("demo", on)


## Saved volumes and game speed into effect (call once at start-up).
static func apply_all() -> void:
	for k in ["music", "sound", "speed"]:
		_apply(k, opt(k))


## Game speed the slow-motion test code goes back to.
static func speed() -> float:
	return float(opt("speed"))


static func _apply(key: String, v: Variant) -> void:
	match key:
		"music":
			_set_bus("Music", float(v))
		"sound":
			_set_bus("SFX", float(v))
		"speed":
			Engine.time_scale = float(v)
		"crt":
			var tree := Engine.get_main_loop() as SceneTree
			if tree:
				tree.call_group("crt", "set_on", bool(v))


## Volume 0..1 on a bus (made under Master the first time it is needed).
static func _set_bus(bus: String, v: float) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i < 0:
		AudioServer.add_bus()
		i = AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, bus)
		AudioServer.set_bus_send(i, "Master")
	AudioServer.set_bus_mute(i, v <= 0.001)
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.001)))


# ---------- panel ----------

func _ready() -> void:
	size = Vector2(720, 1280)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.6)
	_dim.size = size
	_dim.gui_input.connect(_on_dim_input)
	add_child(_dim)

	_panel = Control.new()
	_panel.size = PANEL
	_panel.position = Vector2((720 - PANEL.x) / 2.0, PANEL_Y)
	_panel.pivot_offset = PANEL / 2.0
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)
	var np := NinePatchRect.new()
	np.texture = FRAME
	np.patch_margin_left = FRAME_MARGIN
	np.patch_margin_right = FRAME_MARGIN
	np.patch_margin_top = FRAME_MARGIN
	np.patch_margin_bottom = FRAME_MARGIN
	np.size = PANEL / FRAME_SCALE
	np.scale = Vector2.ONE * FRAME_SCALE
	np.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(np)

	_label("SETTINGS", Vector2(0, 34), Vector2(PANEL.x, 64), 54, GOLD, 12, HORIZONTAL_ALIGNMENT_CENTER)
	_rule(112)

	var y := 132.0
	_section("AUDIO", y)
	y += 50
	_row_label("Music", y)
	_build_slider("music", Vector2(PANEL.x - PAD - SLIDER_W, y))
	y += ROW
	_row_label("Sound", y)
	_build_slider("sound", Vector2(PANEL.x - PAD - SLIDER_W, y))
	y += GAP

	_section("DISPLAY", y)
	y += 50
	_row_label("CRT filter", y)
	_build_switch("crt", Vector2(PANEL.x - PAD - SWITCH.x, y))
	y += ROW
	_row_label("Screen shake", y)
	_build_switch("shake", Vector2(PANEL.x - PAD - SWITCH.x, y))
	y += GAP

	_section("GAMEPLAY", y)
	y += 50
	_row_label("Game speed", y)
	_build_speed(Vector2(PANEL.x - PAD - 3 * 84 + 4, y))
	y += ROW
	_row_label("Vibration", y)
	_build_switch("vibrate", Vector2(PANEL.x - PAD - SWITCH.x, y))
	y += GAP

	_section("DEMO", y)
	y += 50
	_row_label("Demo buttons", y)
	_label("Effect test buttons on the fight screen (key T)", Vector2(PAD, y + 54), Vector2(PANEL.x - 2 * PAD, 30), 20,
		DIM, 4, HORIZONTAL_ALIGNMENT_LEFT)
	_build_switch("demo", Vector2(PANEL.x - PAD - SWITCH.x, y))

	# CLOSE
	var b := TextureButton.new()
	b.texture_normal = BTN
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	b.size = Vector2(250, 90)
	b.position = Vector2((PANEL.x - 250) / 2.0, PANEL.y - 138)
	b.pivot_offset = b.size / 2.0
	b.pressed.connect(close)
	b.button_down.connect(func(): b.scale = Vector2(0.94, 0.94))
	b.button_up.connect(func(): b.scale = Vector2.ONE)
	_panel.add_child(b)
	var bl := _label("CLOSE", Vector2.ZERO, b.size, 38, Color.WHITE, 10, HORIZONTAL_ALIGNMENT_CENTER, b)
	bl.position.y = -4

	# Show the saved values (the demo switch follows the fight screen's own flag).
	for k in ["music", "sound"]:
		_show_slider(k, float(opt(k)))
	for k in ["crt", "shake", "vibrate"]:
		_set_switch_of(k, bool(opt(k)), false)
	_set_switch_of("demo", demo_ui, false)
	_show_speed(float(opt("speed")))

	# Open: dim fades in, frame pops up.
	_dim.modulate.a = 0.0
	_panel.scale = Vector2(0.85, 0.85)
	_panel.modulate.a = 0.0
	var tw := create_tween().set_parallel()
	tw.tween_property(_dim, "modulate:a", 1.0, 0.15)
	tw.tween_property(_panel, "modulate:a", 1.0, 0.12)
	tw.tween_property(_panel, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _label(t: String, pos: Vector2, sz: Vector2, fs: int, col: Color, outline: int, align: int, parent: Control = null) -> Label:
	var l := Label.new()
	l.text = t
	l.position = pos
	l.size = sz
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", OUTLINE)
	l.add_theme_constant_override("outline_size", outline)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(parent if parent else _panel).add_child(l)
	return l


func _rule(y: float) -> void:
	var line := ColorRect.new()
	line.color = Color(0.55, 0.6, 0.66, 0.35)
	line.position = Vector2(48, y)
	line.size = Vector2(PANEL.x - 96, 3)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(line)


## Small gold heading with a faint line running to the right edge.
func _section(t: String, y: float) -> void:
	var l := _label(t, Vector2(PAD, y), Vector2(300, 40), 26, GOLD.darkened(0.1), 6, HORIZONTAL_ALIGNMENT_LEFT)
	var w := FONT.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
	var line := ColorRect.new()
	line.color = Color(0.55, 0.6, 0.66, 0.25)
	line.position = Vector2(PAD + w + 16, y + 20)
	line.size = Vector2(PANEL.x - 2 * PAD - w - 16, 2)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(line)
	l.size.x = w + 4


func _row_label(t: String, y: float) -> void:
	_label(t, Vector2(PAD, y), Vector2(280, 58), 36, Color.WHITE, 8, HORIZONTAL_ALIGNMENT_LEFT)


func _flat(col: Color, radius: int, border := 0, border_col := Color(0.08, 0.09, 0.1)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(border)
	sb.border_color = border_col
	return sb


func _empty_button(pos: Vector2, sz: Vector2) -> Button:
	var hit := Button.new()
	hit.flat = true
	hit.focus_mode = Control.FOCUS_NONE
	hit.position = pos
	hit.size = sz
	var empty := StyleBoxEmpty.new()
	for s in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		hit.add_theme_stylebox_override(s, empty)
	_panel.add_child(hit)
	return hit


# ---------- switch ----------

## Pill switch: green with the knob on the right when on, grey with the knob on the left when off.
func _build_switch(key: String, pos: Vector2) -> void:
	var hit := _empty_button(pos, SWITCH)
	var track := Panel.new()
	track.size = SWITCH
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := _flat(ON_COL, int(SWITCH.y / 2), 3)
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 4
	track.add_theme_stylebox_override("panel", sb)
	hit.add_child(track)
	var state := Label.new()
	state.size = Vector2(SWITCH.x / 2.0, SWITCH.y)
	state.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	state.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	state.add_theme_font_override("font", FONT)
	state.add_theme_font_size_override("font_size", 24)
	state.add_theme_color_override("font_outline_color", OUTLINE)
	state.add_theme_constant_override("outline_size", 6)
	state.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hit.add_child(state)
	var knob := Panel.new()
	var d := SWITCH.y - 12
	knob.size = Vector2(d, d)
	knob.position.y = 6
	knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var kb := _flat(Color("f5ecd8"), int(d / 2), 2, Color(0.25, 0.22, 0.18))
	kb.shadow_color = Color(0, 0, 0, 0.45)
	kb.shadow_size = 3
	kb.shadow_offset = Vector2(0, 2)
	knob.add_theme_stylebox_override("panel", kb)
	hit.add_child(knob)
	_switches[key] = {"track": track, "knob": knob, "state": state, "on": true}
	hit.pressed.connect(func(): set_option(key, not _switches[key]["on"]))


func _set_switch_of(key: String, on: bool, animate: bool) -> void:
	var s: Dictionary = _switches[key]
	s["on"] = on
	var d := SWITCH.y - 12
	var kx := SWITCH.x - d - 6 if on else 6.0
	var col := ON_COL if on else OFF_COL
	var sb: StyleBoxFlat = s["track"].get_theme_stylebox("panel")
	var state: Label = s["state"]
	state.text = "ON" if on else "OFF"
	state.position.x = 0.0 if on else SWITCH.x / 2.0
	state.add_theme_color_override("font_color", Color.WHITE if on else Color(0.75, 0.78, 0.82))
	if not animate:
		s["knob"].position.x = kx
		sb.bg_color = col
		return
	var tw := create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(s["knob"], "position:x", kx, 0.2)
	tw.tween_property(sb, "bg_color", col, 0.15)


## Old name, used by the settings autotest: the demo switch.
func _set_switch(on: bool, animate: bool) -> void:
	_set_switch_of("demo", on, animate)


## Change one option as if tapped (also used by the autotests): shows it, saves it, applies it.
func set_option(key: String, v: Variant) -> void:
	if key in _switches:
		_set_switch_of(key, bool(v), true)
	elif key in _sliders:
		_show_slider(key, float(v))
	elif key == "speed":
		_show_speed(float(v))
	if key == "demo":
		demo_ui = bool(v)
		demo_ui_changed.emit(demo_ui)
	save_opt(key, v)
	if key == "vibrate" and bool(v):
		Input.vibrate_handheld(40)


# ---------- slider ----------

const SLIDER_H := 58.0
const TRACK_H := 16.0
const KNOB_D := 40.0

## Volume slider: dark track, gold fill up to a round knob, percent at the left. Drag or tap.
func _build_slider(key: String, pos: Vector2) -> void:
	var box := Control.new()
	box.position = pos
	box.size = Vector2(SLIDER_W, SLIDER_H)
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_child(box)
	var pct := _label("100%", Vector2(-96, 0), Vector2(84, SLIDER_H), 24, DIM, 5, HORIZONTAL_ALIGNMENT_RIGHT, box)
	var track := Panel.new()
	track.position = Vector2(0, (SLIDER_H - TRACK_H) / 2.0)
	track.size = Vector2(SLIDER_W, TRACK_H)
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.add_theme_stylebox_override("panel", _flat(Color(0.12, 0.13, 0.16), int(TRACK_H / 2), 3))
	box.add_child(track)
	var fill := Panel.new()
	fill.position = track.position
	fill.size = Vector2(SLIDER_W, TRACK_H)
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.add_theme_stylebox_override("panel", _flat(Color("e0a93a"), int(TRACK_H / 2), 3))
	box.add_child(fill)
	var knob := Panel.new()
	knob.size = Vector2(KNOB_D, KNOB_D)
	knob.position.y = (SLIDER_H - KNOB_D) / 2.0
	knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var kb := _flat(Color("f5ecd8"), int(KNOB_D / 2), 3, Color(0.25, 0.22, 0.18))
	kb.shadow_color = Color(0, 0, 0, 0.45)
	kb.shadow_size = 3
	kb.shadow_offset = Vector2(0, 2)
	knob.add_theme_stylebox_override("panel", kb)
	box.add_child(knob)
	_sliders[key] = {"fill": fill, "knob": knob, "pct": pct, "v": 1.0, "drag": false}
	box.gui_input.connect(_on_slider_input.bind(key, box))


func _show_slider(key: String, v: float) -> void:
	var s: Dictionary = _sliders[key]
	v = clampf(v, 0.0, 1.0)
	s["v"] = v
	var x := v * SLIDER_W
	s["fill"].size.x = maxf(x, TRACK_H)
	s["fill"].visible = v > 0.0
	s["knob"].position.x = x - KNOB_D / 2.0
	s["pct"].text = "%d%%" % roundi(v * 100) if v > 0.0 else "OFF"


func _on_slider_input(e: InputEvent, key: String, box: Control) -> void:
	var s: Dictionary = _sliders[key]
	var x := -1.0
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		s["drag"] = e.pressed
		if e.pressed:
			x = e.position.x
		else:
			save_opt(key, s["v"])  # save once the finger lifts
	elif e is InputEventMouseMotion and s["drag"]:
		x = e.position.x
	if x >= 0.0:
		# Snap to 5% steps; volume follows the finger right away.
		var v := snappedf(clampf(x / SLIDER_W, 0.0, 1.0), 0.05)
		_show_slider(key, v)
		_apply(key, v)
		box.accept_event()


# ---------- game speed ----------

## Three small tabs 1× / 1.5× / 2×; the picked one is gold.
func _build_speed(pos: Vector2) -> void:
	for i in SPEEDS.size():
		var b := _empty_button(pos + Vector2(i * 84, 2), Vector2(80, SLIDER_H - 4))
		var bg := Panel.new()
		bg.size = b.size
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.add_theme_stylebox_override("panel", _flat(OFF_COL, 12, 3))
		b.add_child(bg)
		var t := "%s×" % (str(SPEEDS[i]).trim_suffix(".0"))
		var l := _label(t, Vector2.ZERO, b.size, 28, Color.WHITE, 6, HORIZONTAL_ALIGNMENT_CENTER, b)
		_speed_btns.append([bg, l])
		var sp: float = SPEEDS[i]
		b.pressed.connect(func(): set_option("speed", sp))


func _show_speed(v: float) -> void:
	for i in SPEEDS.size():
		var on: bool = is_equal_approx(SPEEDS[i], v)
		var sb: StyleBoxFlat = _speed_btns[i][0].get_theme_stylebox("panel")
		sb.bg_color = Color("c98a22") if on else OFF_COL
		sb.border_color = Color("3a2408") if on else Color(0.08, 0.09, 0.1)
		_speed_btns[i][1].add_theme_color_override("font_color", Color.WHITE if on else Color(0.75, 0.78, 0.82))


# ---------- close ----------

func _on_dim_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed:
		close()


func _unhandled_key_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


var _closing := false

func close() -> void:
	if _closing:
		return
	_closing = true
	var tw := create_tween().set_parallel()
	tw.tween_property(_dim, "modulate:a", 0.0, 0.15)
	tw.tween_property(_panel, "modulate:a", 0.0, 0.12)
	tw.tween_property(_panel, "scale", Vector2(0.9, 0.9), 0.12)
	await tw.finished
	closed.emit()
	queue_free()
