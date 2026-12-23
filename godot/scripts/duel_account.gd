class_name DuelAccount
extends RefCounted
## Bảng tài khoản: đăng nhập, nạp, rút.

enum View { MAIN, ADD, CASH_OUT }

const AMOUNTS := [0.1, 0.5, 1.0]
const GREEN := "res://assets/ui/shop/button-green.png"
const BLUE := "res://assets/ui/shop/button-blue.png"
## Mobile Wallet Adapter speaks for every wallet app and does not name the one that answered.
const WALLET_APP := "Mobile Wallet Adapter"
const PHANTOM_URL := "https://phantom.com/download"

## Title and reason, by why this device may not stake (Lapse in web/src/client.js).
const WHY := {
	"device": ["Welcome back", "This device needs your approval once"],
	"expired": ["Approve again", "The last approval ran out"],
	"spent": ["Approve again", "This device staked all it was allowed to"],
}

static var view := View.MAIN
static var amount := 0.5


static func build(card: Control, duel: Control) -> void:
	badge(card, Vector2(30, 28))
	var account: Dictionary = duel.snap.account
	if account.mode == "":
		_welcome(card, duel)
		return

	match view:
		View.ADD:
			_add(card, duel, "Add coins")
		View.CASH_OUT:
			_cash_out(card, duel)
		_:
			# Vừa đăng nhập mà chưa có xu thì việc duy nhất là nạp.
			if duel.snap.wallet.sol <= 0.0:
				_add(card, duel, "Add coins to play")
			elif not account.ready:
				_resume(card, duel)
			else:
				_balance(card, duel)


static func badge(parent: Node, at: Vector2) -> void:
	var box := DuelUi.panel(parent, Rect2(at, Vector2(132, 42)),
		DuelUi.box(Color(0.2, 0.13, 0.05), DuelUi.GOLD, 2, 10))
	DuelUi.label(box, "DEVNET", Rect2(0, -2, 132, 42), 24, DuelUi.GOLD)


static func _title(card: Control, text: String) -> void:
	DuelUi.label(card, text, Rect2(0, 92, 680, 70), 54, DuelUi.GOLD)


static func _welcome(card: Control, duel: Control) -> void:
	_title(card, "Log in to play for SOL")
	var wallet := _wallet_name(duel)
	duel._action(card, load(BLUE), Rect2(90, 350, 500, 150), "OPEN WALLET" if wallet == WALLET_APP else "USE " + wallet.to_upper(), 52, func():
		if duel.snap.wallets.is_empty():
			DuelBridge.open(PHANTOM_URL)
			return
		duel._run("signin", [wallet]))


## Ưu tiên Phantom, không có thì ví đầu tiên tìm thấy.
static func _wallet_name(duel: Control) -> String:
	var found: Array = duel.snap.wallets
	if found.is_empty() or "Phantom" in found:
		return "Phantom"
	return found[0]


## Máy mới, hoặc hết phí mạng: cần một lần đồng ý trước khi chơi.
static func _resume(card: Control, duel: Control) -> void:
	var why: Array = WHY.get(duel.snap.account.lapse, WHY.device)
	_title(card, why[0])
	_coins(card, duel.snap.wallet.sol, 176)
	DuelUi.label(card, why[1], Rect2(0, 286, 680, 40), 32, DuelUi.CREAM)
	_limits(card, duel, 330)
	duel._action(card, load(GREEN), Rect2(140, 400, 400, 140), "APPROVE", 52, func(): duel._run("add", [0]))
	DuelUi.link(card, "Cash out", Rect2(190, 560, 300, 60), func(): view = View.CASH_OUT)
	DuelUi.link(card, "Log out", Rect2(190, 625, 300, 60), func(): duel._run("logout"))


## What one approval allows, so nobody signs more than they mean to.
static func _limits(card: Control, duel: Control, y: float) -> void:
	var limits: Dictionary = duel.snap.limits
	DuelUi.label(card, "Lets this device stake up to %d SOL in all, for %d days" % [limits.sol, limits.days],
		Rect2(0, y, 680, 40), 27, DuelUi.DIM)


static func _coins(card: Control, sol: float, y: float) -> void:
	var text := "%.3f SOL" % sol
	var font: Font = load("res://assets/ui/font.tres")
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 76).x
	var left := 340.0 - (width + 90) / 2
	DuelUi.picture(card, load("res://assets/ui/icon-coin.png"), Rect2(left, y + 10, 72, 72),
		TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	DuelUi.label(card, text, Rect2(left + 90, y, width + 10, 90), 76, DuelUi.CREAM, HORIZONTAL_ALIGNMENT_LEFT)


static func _balance(card: Control, duel: Control) -> void:
	_title(card, "Your coins")
	_coins(card, duel.snap.wallet.sol, 200)
	DuelUi.label(card, _holder(duel, "Wallet") + " " + _short(duel.snap.wallet.address), Rect2(0, 300, 680, 40), 30, DuelUi.DIM)
	DuelUi.button(card, load(GREEN), Rect2(50, 400, 280, 130), "ADD", 48, func(): view = View.ADD)
	DuelUi.button(card, load(BLUE), Rect2(350, 400, 280, 130), "CASH OUT", 44, func(): view = View.CASH_OUT)
	DuelUi.link(card, "Log out", Rect2(190, 590, 300, 60), func(): duel._run("logout"))


static func _add(card: Control, duel: Control, title: String) -> void:
	_title(card, title)
	for i in AMOUNTS.size():
		var value: float = AMOUNTS[i]
		var on := is_equal_approx(value, amount)
		var option := DuelUi.button(card, load("res://assets/ui/shop/frame-price.png"),
			Rect2(52 + i * 198, 230, 180, 96), str(value).trim_suffix(".0"), 44, func(): amount = value)
		option.modulate = Color.WHITE if on else Color(0.5, 0.45, 0.45)
	DuelUi.label(card, "You have %.2f SOL in %s" % [duel.snap.account.pocket, _holder(duel)], Rect2(0, 340, 680, 40), 30,
		DuelUi.DIM)
	_limits(card, duel, 384)
	duel._action(card, load(GREEN), Rect2(140, 440, 400, 140), "ADD %s SOL" % str(amount).trim_suffix(".0"), 48, func():
		view = View.MAIN
		duel._run("add", [amount]))
	var back: bool = duel.snap.wallet.sol > 0.0
	DuelUi.link(card, "Back" if back else "Log out", Rect2(190, 610, 300, 60), func():
		if back:
			view = View.MAIN
		else:
			duel._run("logout"))


static func _cash_out(card: Control, duel: Control) -> void:
	_title(card, "Cash out")
	_coins(card, duel.snap.wallet.sol, 220)
	DuelUi.label(card, "goes back to " + _holder(duel), Rect2(0, 320, 680, 40), 32, DuelUi.DIM)
	duel._action(card, load(GREEN), Rect2(140, 440, 400, 140), "CASH OUT", 52, func():
		view = View.MAIN
		duel._run("cashout"))
	DuelUi.link(card, "Back", Rect2(190, 610, 300, 60), func(): view = View.MAIN)


static func _holder(duel: Control, unnamed := "your wallet") -> String:
	var name: String = duel.snap.account.name
	return unnamed if name == WALLET_APP else name


static func _short(address: String) -> String:
	return address.left(4) + "..." + address.right(4)
