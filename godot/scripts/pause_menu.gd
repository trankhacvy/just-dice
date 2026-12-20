extends Control
## Menu from the menu button (top left) on the fight screen: the arena blurs behind a dark slate
## shade and five words stand in a column, no frame: Resume, New game, Progress, Options, Main Menu.
## Light blue-grey text with a thick dark outline; the item under the finger / mouse turns pale gold
## (Resume is lit when the menu opens). Tap an item to pick it; tap the empty shade or Esc = Resume.
## New game asks first: the first tap changes the line under it, the second restarts the run.
## main.gd decides what each item does (signals); `can_restart` false greys New game out (dice busy).

## Menu gone (any item that closes it, the shade, Esc).
signal closed
signal new_game
signal options
signal progress
signal main_menu

const FONT := preload("res://assets/ui/font.tres")
const BLUR_DIM := preload("res://shaders/blur_dim.gdshader")

const ITEMS := [["Resume", "resume"], ["New game", "new_game"], ["Progress", "progress"], ["Options", "options"], ["Main Menu", "main_menu"]]
const FONT_SIZE := 76
const PITCH := 96.0          ## px between item lines
const MID_Y := 600.0         ## middle of the column on screen
const TEXT := Color("c3d6e6")
const LIT := Color("ffe39a")
const OUTLINE := Color(0.04, 0.04, 0.06)
const OUTLINE_SIZE := 18
const MUTED := Color(0.45, 0.5, 0.56)

var can_restart := true
var _labels: Array = []
var _lit := 0
var _note: Label
var _confirm := false
var _shade: ColorRect
var _col: Control
var _closing := false
## Resting y of each item; items under a note slide down NOTE_ROOM px to make space for it.
var _base_y: Array = []
const NOTE_ROOM := 40.0


func _ready() -> void:
	size = Vector2(720, 1280)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_shade = ColorRect.new()
	_shade.size = size
	var m := ShaderMaterial.new()
	m.shader = BLUR_DIM
	m.set_shader_parameter("tint", Color(0.1, 0.13, 0.16))
	m.set_shader_parameter("dark", 0.86)
	_shade.material = m
	_shade.gui_input.connect(_on_shade_input)
	add_child(_shade)
	_col = Control.new()
	_col.size = size
	_col.pivot_offset = Vector2(360, MID_Y)
	_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_col)
	var top := MID_Y - (ITEMS.size() - 1) * PITCH / 2.0
	for i in ITEMS.size():
		var l := Label.new()
		l.text = ITEMS[i][0]
		l.size = Vector2(560, PITCH)
		l.position = Vector2(80, top + i * PITCH - PITCH / 2.0)
		l.pivot_offset = l.size / 2.0
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.add_theme_font_override("font", FONT)
		l.add_theme_font_size_override("font_size", FONT_SIZE)
		l.add_theme_color_override("font_outline_color", OUTLINE)
		l.add_theme_constant_override("outline_size", OUTLINE_SIZE)
		l.mouse_filter = Control.MOUSE_FILTER_STOP
		l.mouse_entered.connect(_light.bind(i))
		l.gui_input.connect(_on_item_input.bind(i))
		_col.add_child(l)
		_labels.append(l)
		_base_y.append(l.position.y)
	# Small line under New game: "can't now" or "tap again".
	_note = Label.new()
	_note.size = Vector2(560, 36)
	_note.position = Vector2(80, top + PITCH + PITCH / 2.0 - 16)
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_note.add_theme_font_override("font", FONT)
	_note.add_theme_font_size_override("font_size", 24)
	_note.add_theme_color_override("font_color", Color("ff9a7a"))
	_note.add_theme_color_override("font_outline_color", OUTLINE)
	_note.add_theme_constant_override("outline_size", 8)
	_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_col.add_child(_note)
	_paint()
	# Open: shade fades in, the words drop in one after another.
	_shade.modulate.a = 0.0
	create_tween().tween_property(_shade, "modulate:a", 1.0, 0.15)
	for i in _labels.size():
		var l: Label = _labels[i]
		var y := l.position.y
		l.position.y = y - 24
		l.modulate.a = 0.0
		var tw := create_tween().set_parallel()
		tw.tween_property(l, "position:y", y, 0.22).set_delay(i * 0.04).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(l, "modulate:a", 1.0, 0.15).set_delay(i * 0.04)


func _paint() -> void:
	for i in _labels.size():
		var l: Label = _labels[i]
		var off: bool = i == 1 and not can_restart
		l.add_theme_color_override("font_color", MUTED if off else (LIT if i == _lit else TEXT))


func _light(i: int) -> void:
	if i == _lit:
		return
	_lit = i
	_paint()


func _on_item_input(e: InputEvent, i: int) -> void:
	if e is InputEventScreenTouch and e.pressed or e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		_light(i)
		var l: Label = _labels[i]
		var tw := create_tween()
		tw.tween_property(l, "scale", Vector2(0.92, 0.92), 0.05)
		tw.tween_property(l, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		accept_event()
		pick(i)


## Do item i (also called by the autotest).
func pick(i: int) -> void:
	if _closing:
		return
	var what: String = ITEMS[i][1]
	_light(i)
	if what != "new_game":
		_confirm = false
		_note_at(1, "")
	match what:
		"resume":
			close()
		"new_game":
			if not can_restart:
				_note_at(1, "Only on your turn, with the Roll button up")
				return
			if not _confirm:
				_confirm = true
				_note_at(1, "Start over from the first foe? Tap again")
				return
			new_game.emit()
			close()
		"options":
			options.emit()
		"progress":
			progress.emit()
		"main_menu":
			main_menu.emit()


## Small line under item i (one at a time).
func _note_at(i: int, text: String) -> void:
	_note.position.y = _base_y[i] + PITCH - 8
	_note.text = text
	for j in _labels.size():
		var y: float = _base_y[j] + (NOTE_ROOM if text != "" and j > i else 0.0)
		create_tween().tween_property(_labels[j], "position:y", y, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## The main menu screen does not exist yet: main.gd shows this under the item.
func say(text: String) -> void:
	_note_at(ITEMS.size() - 1, text)


func _on_shade_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed:
		close()


func _unhandled_key_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


func close() -> void:
	if _closing:
		return
	_closing = true
	var tw := create_tween().set_parallel()
	tw.tween_property(_shade, "modulate:a", 0.0, 0.15)
	tw.tween_property(_col, "modulate:a", 0.0, 0.12)
	await tw.finished
	closed.emit()
	queue_free()
