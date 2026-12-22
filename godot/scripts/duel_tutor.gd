class_name DuelTutor
extends RefCounted
## Tips on the first practice match. They end with that match, or when the player skips them.

const Phase := preload("res://scripts/duel.gd").Phase
const SETTINGS := "user://tutor.cfg"
const SECTION := "tutor"
const DONE := "done"
const PICKS_EACH := 3
## Turns alternate from 1, so each side has moved once after this many.
const FIRST_ROUND := 2
const HEIGHT := 150.0
## Clear of what the player has to tap on each screen.
const DRAFT_Y := 1098.0
const TURN_Y := 716.0
const TRAY_Y := 536.0

static var _done := _saved()


static func _saved() -> bool:
	var config := ConfigFile.new()
	return config.load(SETTINGS) == OK and config.get_value(SECTION, DONE, false)


static func active(state: Dictionary) -> bool:
	return state.vsBot and not _done


static func finish() -> void:
	if _done:
		return
	_done = true
	var config := ConfigFile.new()
	config.set_value(SECTION, DONE, true)
	config.save(SETTINGS)


## `picked` is whether the player holds a face from the pool.
static func draft(parent: Node, state: Dictionary, me: int, picked: bool) -> void:
	if int(state.turn) != me:
		_tip(parent, DRAFT_Y, "You take turns. The bot is picking a face for its own dice.")
		return
	if picked:
		_tip(parent, DRAFT_Y, "Tap a slot on your dice to put it there. Dark slots are blank.")
		return
	var left := PICKS_EACH - _picks(state, me)
	_tip(parent, DRAFT_Y, "Tap a face above to add it to your dice. %s." % (
		"Last pick" if left == 1 else "%d picks left" % left))


## Picks a seat has made: the first picker's snake order is 0 1 1 0 0 1.
static func _picks(state: Dictionary, me: int) -> int:
	var order := [0, 1, 1, 0, 0, 1]
	var mine := 0 if int(state.firstPicker) == me else 1
	return order.slice(0, int(state.picksMade)).count(mine)


static func fight(parent: Node, state: Dictionary, me: int) -> void:
	var turn := int(state.turnCount)
	var mine := int(state.turn) == me
	var phase := int(state.phase)
	if turn > FIRST_ROUND * 2:
		return
	if mine and phase == Phase.CHOOSING:
		_tip(parent, TRAY_Y, "Your roll. Tap one die to roll it again, or tap KEEP to use it.")
		return
	if phase != Phase.TURN_START:
		return
	if turn == 1 and not mine:
		_tip(parent, TURN_Y, "The bot rolls first. Your turn is next.")
	elif turn <= FIRST_ROUND and mine:
		_tip(parent, TURN_Y, "Your turn. Tap ROLL to throw your three dice.")
	else:
		_tip(parent, TURN_Y, "Swords hurt and shields block. Whoever reaches 0 health loses.")


static func _tip(parent: Node, y: float, text: String) -> void:
	var card := DuelUi.panel(parent, Rect2(30, y, 660, HEIGHT), DuelUi.box(DuelUi.INK, DuelUi.GOLD, 3))
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Wrapping goes on before the text: a label never shrinks below one full line set earlier.
	var words := DuelUi.label(card, "", Rect2(26, 0, 470, HEIGHT), 32, DuelUi.CREAM, HORIZONTAL_ALIGNMENT_LEFT)
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.text = text
	DuelUi.link(card, "Skip tips", Rect2(510, 0, 140, HEIGHT), finish, 28)
