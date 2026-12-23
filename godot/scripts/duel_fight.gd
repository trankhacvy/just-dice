class_name DuelFight
extends Node2D
## Sân đấu: quái, máu, banner lượt, hai cổng xem xúc xắc, khay gieo và hiệu ứng.

signal dice_opened(mine: bool)
signal die_tapped(index: int)

const BAR := preload("res://scripts/bar.gd")
const FOE := preload("res://scenes/foe_doi.tscn")
const HIT_FX := preload("res://scripts/hit_fx.gd")
const HEAL_FX := preload("res://scripts/heal_fx.gd")
const POISON_FX := preload("res://scripts/poison_fx.gd")

## The edge of panel.png.
const PANEL_COLOR := Color(0.105, 0.066, 0.045)

const FOE_AT := Vector2(350, 940)
const FOE_SCALE := 1.1
## Khi khay mở, quái lùi lên để vẫn thấy nó trúng đòn.
const FOE_BACK := Vector2(352, 712)
const FOE_BACK_SCALE := 0.78
const HIT_AT := Vector2(360, 540)
const DIE_X := [210.0, 360.0, 510.0]
const DIE_Y := 858.0
const DIE_SIZE := 138.0
## Viên được chọn gieo lại: nhấc lên chừng này, các viên kia tối đi.
const PICK_LIFT := 34.0
const UNPICKED := Color(0.5, 0.46, 0.44)
## Xúc xắc luôn lăn ít nhất chừng này, dù VRF trả lời nhanh hơn.
const MIN_TUMBLE := 0.9
const MAX_HP := 60
const MAX_SHIELD := 60

var _foe: Node2D
var _banner: TextureRect
var _banner_text: Label
var _banner_side := -1
var _bars: Array = [{}, {}]
var _poison: Array[Control] = []
var _left: Label
var _name: Label
var _tray := Node2D.new()
var _fx := Node2D.new()
var _dice: Array[Dice3D] = []
var _marks: Array[Panel] = []
var _marked := -1
var _taps: Array[Button] = []
var _rolling := [false, false, false]
var _since := [0.0, 0.0, 0.0]
var _landing := [-1, -1, -1]
var _minis: Array[Dice3D] = []


func _ready() -> void:
	_foe = FOE.instantiate()
	_foe.position = FOE_AT
	_foe.scale = Vector2.ONE * FOE_SCALE
	add_child(_foe)

	# The panels go on past the stage on a taller phone.
	for rect in [Rect2(0, DuelUi.BLEED.position.y, 720, -DuelUi.BLEED.position.y), Rect2(0, 1280, 720, 640)]:
		DuelUi.panel(self, rect, DuelUi.box(PANEL_COLOR, Color.TRANSPARENT, 0, 0))
	var top := DuelUi.picture(self, load("res://assets/ui/panel.png"), Rect2(0, -29, 720, 311))
	top.flip_v = true
	DuelUi.picture(self, load("res://assets/ui/panel.png"), Rect2(0, 1060, 720, 311))

	_bars[1] = _fighter_bars(121.0)
	_bars[0] = _fighter_bars(1134.0)
	_name = DuelUi.label(self, "", Rect2(262, 214, 439, 30), 24, DuelUi.DIM)
	for y in [222.0, 1092.0]:
		var badge := Control.new()
		badge.position = Vector2(628, y)
		add_child(badge)
		DuelUi.picture(badge, load("res://assets/ui/icon-poison.png"), Rect2(0, 0, 30, 38))
		DuelUi.label(badge, "", Rect2(32, 0, 50, 38), 30, DuelUi.GOOD)
		_poison.append(badge)
	_poison.reverse()

	_arch(Rect2(12, 92, 200, 200), false)
	_arch(Rect2(2, 1036, 226, 228), true)

	_banner = DuelUi.picture(self, null, Rect2(190, 298, 340, 96))
	_banner.pivot_offset = _banner.size / 2
	_banner_text = DuelUi.label(_banner, "", Rect2(0, -3, 340, 96), 42)
	_left = DuelUi.label(self, "", Rect2(160, 396, 400, 34), 28, DuelUi.BAD)

	_build_tray()
	add_child(_fx)


func _fighter_bars(y: float) -> Dictionary:
	var hp := _bar("heart", Rect2(262, y, 439, 40), 36)
	var shield := _bar("shield", Rect2(262, y + 53, 439, 38), 32)
	DuelUi.picture(self, load("res://assets/ui/icon-heart.png"), Rect2(232, y - 5, 52, 50), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	DuelUi.picture(self, load("res://assets/ui/icon-shield.png"), Rect2(236, y + 46, 46, 52), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	return {"hp": hp, "shield": shield, "at": Vector2(480, y + 20)}


func _bar(kind: String, rect: Rect2, font_size: int) -> Control:
	var bar: Control = BAR.new()
	bar.bg = load("res://assets/ui/%s-bar-bgr.png" % kind)
	bar.fill = load("res://assets/ui/%s-bar.png" % kind)
	bar.font_size = font_size
	bar.position = rect.position
	bar.size = rect.size
	if kind == "shield":
		bar.trail_color = Color(0.85, 0.92, 1)
	add_child(bar)
	return bar


## Cổng đá có một viên xúc xắc: bấm để xem sáu mặt của từng viên.
func _arch(rect: Rect2, mine: bool) -> void:
	var button := DuelUi.button(self, load("res://assets/ui/frame-dice.png"), rect, "", 10,
		func(): dice_opened.emit(mine))
	var mini := Dice3D.new()
	mini.size = rect.size.x * 0.46
	mini.position = rect.size * Vector2(0.5, 0.52)
	button.add_child(mini)
	mini.show_index(0)
	_minis.append(mini)


func _build_tray() -> void:
	_tray.visible = false
	add_child(_tray)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.3)
	dim.position = Vector2(0, 282)
	dim.size = Vector2(720, 778)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tray.add_child(dim)
	DuelUi.picture(_tray, load("res://assets/ui/tray.png"), Rect2(50, 706, 620, 312))

	for i in 3:
		var light := DuelUi.box(Color(1, 0.82, 0.36, 0.75), Color.TRANSPARENT, 0, 20)
		light.shadow_color = Color(1, 0.72, 0.2, 0.7)
		light.shadow_size = 22
		var glow := DuelUi.panel(_tray, Rect2(DIE_X[i] - 52, DIE_Y + 56, 104, 26), light)
		glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		glow.visible = false
		_marks.append(glow)

		var die := Dice3D.new()
		die.size = DIE_SIZE
		die.shadow = true
		die.position = Vector2(DIE_X[i], DIE_Y)
		_tray.add_child(die)
		die.show_index(i)
		_dice.append(die)
		var tap := DuelUi.hit(_tray, Rect2(DIE_X[i] - 72, DIE_Y - 100, 144, 200),
			func(): die_tapped.emit(i))
		_taps.append(tap)


func _process(delta: float) -> void:
	for i in 3:
		if not _rolling[i]:
			continue
		_since[i] += delta
		_dice[i].roll(Vector2(1100, 600).rotated(i * 2.1 + _since[i] * 3.0), delta)
		if _landing[i] >= 0 and _since[i] >= MIN_TUMBLE:
			_rolling[i] = false
			_dice[i].snap_to(_landing[i])
			_bounce(_dice[i])
			Audio.play(Audio.Sound.DICE)


# ---------- khay ----------

## Đổi chỗ đứng của quái. Đòn đánh của nó chạy trên node con nên không bị giật.
func _move_foe(at: Vector2, size: float) -> void:
	var tween := create_tween().set_parallel().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tween.tween_property(_foe, "position", at, 0.22)
	tween.tween_property(_foe, "scale", Vector2.ONE * size, 0.22)


func open_tray(faces: Array) -> void:
	for i in 3:
		_dice[i].set_faces(faces[i].map(func(id): return DuelUi.FACE_KEYS[int(id)]))
	if _tray.visible:
		return
	_tray.visible = true
	_tray.modulate.a = 0.0
	create_tween().tween_property(_tray, "modulate:a", 1.0, 0.15)
	_move_foe(FOE_BACK, FOE_BACK_SCALE)


## Trận xong thì banner lượt không được lấp ló sau màn kết quả.
func clear_banner() -> void:
	_banner.hide()
	_banner_side = -1


func close_tray() -> void:
	if _tray.visible:
		_move_foe(FOE_AT, FOE_SCALE)
	_tray.visible = false
	_rolling = [false, false, false]
	mark_reroll(-1)
	allow_taps(false)


func tumble(i: int) -> void:
	if _rolling[i]:
		return
	_rolling[i] = true
	_since[i] = 0.0
	_landing[i] = -1


## Cho viên i dừng ở ô slot, sau khi đã lăn đủ lâu.
func land(i: int, slot: int) -> void:
	if _rolling[i]:
		_landing[i] = slot
	else:
		_dice[i].show_index(slot)


func is_rolling() -> bool:
	return _rolling.has(true)


func mark_reroll(index: int) -> void:
	if index == _marked:
		return
	_marked = index

	var tween := create_tween().set_parallel().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	for i in 3:
		var chosen := i == index
		_marks[i].visible = chosen
		tween.tween_property(_dice[i], "position:y", DIE_Y - PICK_LIFT if chosen else DIE_Y, 0.16)
		tween.tween_property(_dice[i], "modulate", Color.WHITE if chosen or index < 0 else UNPICKED, 0.16)


func allow_taps(on: bool) -> void:
	for tap in _taps:
		tap.visible = on


func _bounce(die: Node2D) -> void:
	var tween := create_tween().set_trans(Tween.TRANS_QUAD)
	tween.tween_property(die, "position:y", DIE_Y - 36, 0.09).set_ease(Tween.EASE_OUT)
	tween.tween_property(die, "position:y", DIE_Y, 0.16).set_ease(Tween.EASE_IN)


# ---------- trạng thái ----------

func show_state(state: Dictionary, me: int) -> void:
	for side in 2:
		var fighter: Dictionary = state.players[me if side == 0 else 1 - me]
		set_bars(side, fighter)
	_minis[1].set_faces(_die_keys(state.players[me].faces[0]))
	_minis[0].set_faces(_die_keys(state.players[1 - me].faces[0]))
	var rival: String = state.players[1 - me].wallet
	_name.text = "" if state.vsBot else rival.left(4) + ".." + rival.right(4)
	var left := 31 - int(state.turnCount)
	_left.text = "%d turns left" % left if left <= 6 else ""


func _die_keys(faces: Array) -> Array:
	return faces.map(func(id): return DuelUi.FACE_KEYS[int(id)])


## side 0 là mình, 1 là đối thủ.
func set_bars(side: int, fighter: Dictionary) -> void:
	_bars[side].hp.set_values(fighter.hp, MAX_HP)
	_bars[side].shield.set_values(fighter.shield, MAX_SHIELD)
	_poison[side].visible = int(fighter.poisonTurns) > 0
	_poison[side].get_child(1).text = str(int(fighter.poisonTurns))


func announce(mine: bool) -> void:
	var side := 0 if mine else 1
	if side == _banner_side:
		return
	_banner_side = side
	_banner.show()
	if mine:
		Audio.play(Audio.Sound.TURN)

	var tween := create_tween().set_trans(Tween.TRANS_QUAD)
	tween.tween_property(_banner, "scale:y", 0.0, 0.1).set_ease(Tween.EASE_IN)
	tween.tween_callback(func():
		_banner.texture = load("res://assets/ui/banner-%s.png" % ("player" if mine else "enemy"))
		_banner_text.text = "YOUR TURN" if mine else "THEIR TURN"
		_banner_text.add_theme_color_override("font_color", DuelUi.GOOD if mine else DuelUi.BAD))
	tween.tween_property(_banner, "scale:y", 1.0, 0.16).set_ease(Tween.EASE_OUT)


# ---------- diễn một lượt ----------

## Từng viên kích hoạt: số bay tới mục tiêu, máu đổi ngay lúc trúng.
func play(before: Dictionary, state: Dictionary, me: int) -> void:
	var actor := int(before.turn)
	var side := 0 if actor == me else 1
	var faces: Array = state.players[actor].faces
	var fighters: Array = before.players.duplicate(true)
	var steps: Array = state.steps
	open_tray(faces)
	mark_reroll(-1)
	allow_taps(false)

	var landed := {}
	for step in steps:
		if not landed.has(int(step[0])):
			landed[int(step[0])] = true
			land(int(step[0]), int(step[1]))
	# Trận có thể kết thúc giữa lượt, nên viên chưa tới bước nào vẫn phải dừng.
	for i in 3:
		if not landed.has(i):
			land(i, int(state.rolled[i]))
	while is_rolling():
		await get_tree().process_frame
	await _wait(0.45)

	var ids: Array = steps.map(func(step): return int(faces[int(step[0])][int(step[1])]))
	var triple: bool = steps.size() == 3 and ids[0] > 0 and ids[0] < 6 and ids[0] == ids[1] and ids[1] == ids[2]
	if triple:
		for i in 3:
			_bounce(_dice[i])
		var power: int = [0, 6, 4, 5, 8, 3][ids[0]]
		_shout("TRIPLE!")
		await _wait(0.35)
		await _strike(ids[0], int(power * 3 * 2.5), Vector2(360, DIE_Y), side, fighters, actor)
	else:
		for index in steps.size():
			var die := int(steps[index][0])
			_dice[die].show_index(int(steps[index][1]))
			_bounce(_dice[die])
			var power: int = [0, 6, 4, 5, 8, 3, 0][ids[index]]
			if ids[index] == 6:
				_shout("BOOM!")
				Audio.play(Audio.Sound.BOMB)
				await _wait(0.45)
				continue
			if power == 0:
				await _wait(0.2)
				continue
			await _strike(ids[index], power, Vector2(DIE_X[die], DIE_Y), side, fighters, actor)

	await _wait(0.35)
	close_tray()
	_sound_poison(fighters, state, me)
	show_state(state, me)
	await _wait(0.3)


func _strike(id: int, amount: int, from: Vector2, side: int, fighters: Array, actor: int) -> void:
	var own := id == 3 or id == 4
	var hit_side := side if own else 1 - side
	var color: Color = [DuelUi.CREAM, DuelUi.BAD, Color("7fc4ff"), Color("9fd4ff"), DuelUi.GOOD, Color("b6f25a")][id]
	var number := DuelUi.label(_fx, ("+%d" if own else "-%d") % amount, Rect2(from - Vector2(80, 130), Vector2(160, 70)), 60, color)
	var icon := DuelUi.picture(_fx, Dice3D.face_icon(DuelUi.FACE_KEYS[id]), Rect2(from - Vector2(35, 190), Vector2(70, 70)), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	var to: Vector2 = _bars[hit_side].at
	var tween := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(number, "position", to - Vector2(80, 35), 0.35).set_delay(0.12)
	tween.tween_property(icon, "position", to - Vector2(35, 95), 0.35).set_delay(0.12)
	await tween.finished
	number.queue_free()
	icon.queue_free()

	var hurt := actor if own else 1 - actor
	var hp := int(fighters[hurt].hp)
	_apply(id, amount, fighters, actor)
	set_bars(hit_side, fighters[hurt])
	_sound(id, hit_side, int(fighters[hurt].hp) < hp)
	_effect(id, to, side)
	await _wait(0.18)


## Sword, magic, shield, heal, poison. Đòn làm mất máu thì thêm tiếng của bên trúng,
## đòn bị khiên đỡ hết thì nghe tiếng khiên.
func _sound(id: int, hit_side: int, bled: bool) -> void:
	match id:
		1:
			Audio.play(Audio.Sound.SLASH)
		2:
			Audio.play(Audio.Sound.MAGIC)
		3:
			Audio.play(Audio.Sound.GUARD)
		4:
			Audio.play(Audio.Sound.HEAL)
		5:
			Audio.play(Audio.Sound.POISON)
	if id > 2:
		return
	if bled:
		_cry(hit_side)
	else:
		Audio.play(Audio.Sound.GUARD)


func _cry(side: int) -> void:
	Audio.play(Audio.Sound.HURT if side == 0 else Audio.Sound.MONSTER)


## Độc trừ máu đầu lượt sau, không nằm trong các bước vừa diễn.
func _sound_poison(fighters: Array, state: Dictionary, me: int) -> void:
	for player in 2:
		if int(state.players[player].hp) >= int(fighters[player].hp):
			continue
		Audio.play(Audio.Sound.POISON)
		_cry(0 if player == me else 1)


func _apply(id: int, amount: int, fighters: Array, actor: int) -> void:
	var mine: Dictionary = fighters[actor]
	var other: Dictionary = fighters[1 - actor]
	match id:
		1:
			var blocked := mini(amount, int(other.shield))
			other.shield -= blocked
			other.hp = maxi(0, int(other.hp) - amount + blocked)
		2:
			other.hp = maxi(0, int(other.hp) - amount)
		3:
			mine.shield = mini(MAX_SHIELD, int(mine.shield) + amount)
		4:
			mine.hp = mini(MAX_HP, int(mine.hp) + amount)
		5:
			other.poisonTurns = 4


func _effect(id: int, at: Vector2, side: int) -> void:
	if id == 4:
		var heal := HEAL_FX.new()
		_fx.add_child(heal)
		heal.play(at)
		return
	if id == 5:
		var poison := POISON_FX.new()
		_fx.add_child(poison)
		poison.play(at)
		return
	if id == 3:
		return
	if side == 1:
		_foe.pounce()
		return
	var hit := HIT_FX.new()
	hit.position = HIT_AT
	_fx.add_child(hit)
	if id == 2:
		hit.cross()
	else:
		hit.slash()
	_foe.hit(1.1)


func _shout(text: String) -> void:
	var word := DuelUi.label(_fx, text, Rect2(0, 440, 720, 90), 76, DuelUi.GOLD)
	word.pivot_offset = word.size / 2
	word.scale = Vector2.ONE * 0.8
	var tween := create_tween()
	tween.tween_property(word, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(0.45)
	tween.tween_property(word, "modulate:a", 0.0, 0.15)
	tween.tween_callback(word.queue_free)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
