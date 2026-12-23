extends Control
## Điều khiển Dice Duel: đọc trạng thái, chọn màn, tự đi lượt của bot.
## Tài khoản và chain nằm trong web/src (window.duel). Thêm ?fake vào địa chỉ để chơi với chain giả.

enum Phase { LOBBY, DEALING, DRAFT, TURN_START, ROLLING, CHOOSING, RESOLVING, FINISHED }
enum Sheet { NONE, WALLET, MENU, MY_DICE, RIVAL_DICE }

const KEEP := 255
const POLL_SECONDS := 0.12
const BOT_DELAY := 0.9
## Nhãn busy của window.duel khi đang vào trận.
const ENTERING := ["Staking", "Joining"]
const STUCK_SECONDS := 15.0
## How long the queue stays empty before the screen says so.
const QUIET_SECONDS := 60
const STAKES := [0.05, 0.1]
## Thứ tự draft: A B B A A B, tính từ người chọn trước.
const SNAKE := [0, 1, 1, 0, 0, 1]
const FOE := preload("res://scenes/foe_doi.tscn")

var snap := {}
var shown := {}
var animating := false
var stake := 0.05
var picked := -1
var reroll := KEEP
var sheet := Sheet.NONE
var inspected := 0

var _backdrop: TextureRect
var _fight: DuelFight
var _screen := Control.new()
var _status: Label
var _sheet := Control.new()
var _toast := Control.new()
var _screen_name := ""
var _keys := {}
var _poll := 0.0
var _idle := 0.0
var _waiting := 0.0
var _copied := false
## Trận đã phát tiếng kết thúc.
var _jingled := ""
## Việc tự động đã làm, để không lặp lại khi nó thất bại.
var _tried := {}


func _ready() -> void:
	var skin := Theme.new()
	skin.default_font = load("res://assets/ui/font.tres")
	theme = skin

	_backdrop = DuelUi.picture(self, load("res://assets/ui/background.png"), Rect2(Vector2.ZERO, DuelUi.STAGE),
		TextureRect.STRETCH_KEEP_ASPECT_COVERED)
	set_anchors_preset(PRESET_TOP_LEFT)
	get_viewport().size_changed.connect(_fit)
	_fit()

	_fight = DuelFight.new()
	_fight.visible = false
	add_child(_fight)
	_fight.dice_opened.connect(func(mine): _open_sheet(Sheet.MY_DICE if mine else Sheet.RIVAL_DICE))
	_fight.die_tapped.connect(func(i):
		reroll = KEEP if reroll == i else i)

	for layer in [_screen, _sheet, _toast]:
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(layer)


## Centres the stage. The backdrop fills what a taller phone adds.
func _fit() -> void:
	var view := get_viewport_rect().size
	size = DuelUi.STAGE
	position = ((view - DuelUi.STAGE) / 2).floor()
	_backdrop.position = -position
	_backdrop.size = view


func _process(delta: float) -> void:
	_poll += delta
	if _poll < POLL_SECONDS:
		return
	var elapsed := _poll
	_poll = 0.0
	if not _read():
		return

	_draw_toast()
	if animating:
		return
	_apply()
	_update_status()
	_draw_sheet()
	_automate(elapsed)


func _read() -> bool:
	var raw := DuelBridge.snapshot()
	if raw == "":
		return false
	snap = JSON.parse_string(raw)
	return true


func _run(action: String, args := []) -> void:
	DuelBridge.run(action, args)


## Xoá và vẽ lại một lớp khi khoá của nó đổi.
func _redraw(layer: Control, key: String, draw: Callable) -> bool:
	if _keys.get(layer, "") == key:
		return false
	_keys[layer] = key
	for child in layer.get_children():
		child.queue_free()
	draw.call()
	return true


func _show(name: String, key: String, draw: Callable) -> void:
	if _redraw(_screen, name + "|" + key, draw) and name != _screen_name:
		_screen_name = name
		DuelUi.enter(_screen)


func _me(state: Dictionary) -> int:
	return maxi(int(state.seat), 0)


func _guest() -> bool:
	return snap.account.mode == ""


func _poor(amount: float) -> bool:
	return not snap.account.ready or float(snap.wallet.sol) < amount + float(snap.matchCost) - 0.0001


# ---------- chọn màn ----------

func _apply() -> void:
	if snap.stalled != null:
		_fight.visible = false
		_fight.close_tray()
		_show("stalled", JSON.stringify(snap.stalled), _draw_stalled)
		return
	var state = snap.match
	if state == null:
		Audio.music(Audio.Track.MENU)
		shown = {}
		_tried = {}
		picked = -1
		_copied = false
		_fight.visible = false
		_fight.close_tray()
		if snap.busy in ENTERING:
			_show("starting", "", _draw_starting)
			return
		_show("home", "%s|%.3f|%s" % [stake, snap.wallet.sol, snap.busy], _draw_home)
		return

	if _resolved(state):
		_play(shown, state)
		return

	var phase := int(state.phase)
	var fighting: bool = state.joined and phase >= Phase.TURN_START
	_fight.visible = fighting
	if phase == Phase.FINISHED:
		_jingle(state)
	else:
		Audio.music(Audio.Track.BATTLE if fighting else Audio.Track.MENU)
	if fighting:
		_update_fight(state)
	shown = state

	var key := "%s|%d|%d|%d|%s|%s|%d|%d|%s|%s|%s|%s|%s|%s|%s|%s" % [state.id, int(state.turn), int(state.picksMade),
		int(state.seat), state.joined, state.settled, picked, reroll, snap.busy, state.canClaim,
		_waiting > STUCK_SECONDS, _copied, _fight.is_rolling(), state.payoutLate, snap.payout,
		"%s %s %s %s %s" % [DuelTutor.active(state), state.rematch.can, state.rematch.offered, state.stake, state.kept]]
	# Giving up our own offer to join the rival looks finished for a moment.
	var moving: bool = snap.busy in ENTERING and not state.joined
	if phase == Phase.FINISHED and not moving:
		_show("result", key, _draw_result)
	elif state.askStart and snap.busy == "":
		_show("found", "", _draw_found)
	elif snap.busy in ENTERING or state.joined and phase < Phase.DRAFT:
		# Khoá cố định để xúc xắc không bị dựng lại giữa chừng.
		_show("starting", "stuck" if _waiting > STUCK_SECONDS else "", _draw_starting)
	elif state.queued and not state.joined and int(state.seat) >= 0:
		_show("finding", "%s|%s|%s" % [state.queuedSeconds >= QUIET_SECONDS, _copied, snap.busy], _draw_finding)
	elif state.rematch.waiting:
		_show("rematch", snap.busy, _draw_rematch)
	elif not state.joined:
		_show("invited" if int(state.seat) < 0 else "waiting", key,
			_draw_invited if int(state.seat) < 0 else _draw_waiting)
	elif phase == Phase.DRAFT:
		_show("draft", key, _draw_draft)
	else:
		_show("fight", "%s|%d" % [key, phase], _draw_fight)


## Nhạc dừng để nghe rõ tiếng thắng thua, một lần cho mỗi trận. Kèo huỷ và hoà thì không có.
func _jingle(state: Dictionary) -> void:
	Audio.music(Audio.Track.NONE)
	if _jingled == state.id:
		return
	_jingled = state.id

	var outcome := int(state.outcome)
	if not state.joined or outcome == 3:
		return
	Audio.play(Audio.Sound.VICTORY if outcome == _me(state) + 1 else Audio.Sound.DEFEAT)


func _update_fight(state: Dictionary) -> void:
	var phase := int(state.phase)
	if phase == Phase.FINISHED:
		_fight.close_tray()
		_fight.clear_banner()
		_fight.show_state(state, _me(state))
		return
	var turn := int(state.turn)
	var mine := turn == _me(state)
	var rolling: bool = phase == Phase.ROLLING or (phase == Phase.TURN_START and snap.busy == "Rolling")
	_fight.show_state(state, _me(state))
	_fight.announce(mine)

	if not (rolling or phase == Phase.CHOOSING or phase == Phase.RESOLVING):
		reroll = KEEP
		_fight.close_tray()
		return

	_fight.open_tray(state.players[turn].faces)
	for i in 3:
		var rerolling: bool = i == reroll and (phase == Phase.RESOLVING or snap.busy == "Resolving")
		if rolling or rerolling:
			_fight.tumble(i)
		elif phase == Phase.CHOOSING:
			_fight.land(i, int(state.rolled[i]))
	var choosing: bool = mine and phase == Phase.CHOOSING and snap.busy == "" and not _fight.is_rolling()
	_fight.allow_taps(choosing)
	_fight.mark_reroll(reroll if mine else -1)


## Một lượt vừa được chain tính xong.
func _resolved(state: Dictionary) -> bool:
	if shown.is_empty() or shown.id != state.id:
		return false
	var before := int(shown.phase)
	if before < Phase.TURN_START or before == Phase.FINISHED:
		return false
	if state.turnCount > shown.turnCount:
		return true
	# Đòn kết liễu không tăng số lượt. Xử thua do hết giờ thì máu không đổi.
	return int(state.phase) == Phase.FINISHED \
		and (state.players[0].hp != shown.players[0].hp or state.players[1].hp != shown.players[1].hp)


func _play(before: Dictionary, state: Dictionary) -> void:
	animating = true
	sheet = Sheet.NONE
	_draw_sheet()
	_show("turn", str(state.turnCount) + str(state.phase), _draw_chrome.bind(state))
	_fight.announce(int(before.turn) == _me(state))
	await _fight.play(before, state, _me(state))
	reroll = KEEP
	# Giữ lượt vừa diễn: bot có thể đã đánh xong lượt kế trong lúc đó.
	shown = state
	animating = false


## Bắt đầu trận không cần bấm, và nhận thưởng nếu crank trễ. Bot do chain đi lượt.
func _automate(elapsed: float) -> void:
	var state = snap.match
	if state == null or snap.stalled != null or snap.busy != "" or _fight.is_rolling():
		_idle = 0.0
		return
	var phase := int(state.phase)
	_waiting = _waiting + elapsed if phase in [Phase.DEALING, Phase.ROLLING, Phase.RESOLVING] else 0.0

	_idle += elapsed
	if _idle < BOT_DELAY or snap.error != "" or int(state.seat) < 0:
		return
	var action := ""
	match phase:
		Phase.LOBBY:
			# Only the creator starts, and only before the deadline. Past it, anyone may end the match.
			var may_start: bool = int(state.seat) == 0 and state.secondsLeft > 0 and not state.askStart
			if state.joined and state.delegated and may_start:
				action = "start"
		Phase.FINISHED:
			# Crank trễ thì một bên tự nhận thưởng.
			var outcome := int(state.outcome)
			var payer: bool = state.vsBot or outcome == int(state.seat) + 1 or outcome == 3 and int(state.seat) == 0
			if payer and state.payoutLate:
				action = "collect"
	if action == "":
		return

	var key := "%s|%d|%d|%d|%s" % [state.id, phase, int(state.turnCount), int(state.picksMade), action]
	if _tried.has(key):
		return
	_tried[key] = true
	_idle = 0.0
	_run(action)


# ---------- mảnh dùng lại ----------

func _monster(at: Vector2, scale: float) -> void:
	var foe: Node2D = FOE.instantiate()
	foe.position = at
	foe.scale = Vector2.ONE * scale
	_screen.add_child(foe)


func _coin_line(parent: Node, text: String, y: float, size: int, color: Color) -> void:
	var font: Font = theme.default_font
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var coin := size * 1.0
	var left := 360 - (width + coin + 14) / 2
	DuelUi.picture(parent, load("res://assets/ui/icon-coin.png"), Rect2(left, y + 4, coin, coin),
		TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	DuelUi.label(parent, text, Rect2(left + coin + 14, y, width + 10, size + 12), size, color,
		HORIZONTAL_ALIGNMENT_LEFT)


func _loader(parent: Node, at: Vector2, radius: float) -> void:
	var loader := DuelLoader.new()
	loader.radius = radius
	loader.position = at
	parent.add_child(loader)


## Nút gửi lệnh: lúc chờ thì giữ nguyên màu và có ba chấm thay chữ.
func _action(parent: Node, texture: Texture2D, rect: Rect2, text: String, size: int, action: Callable) -> void:
	var busy: bool = snap.busy != ""
	var node := DuelUi.button(parent, texture, rect, "" if busy else text, size, action, busy)
	if not busy:
		return
	node.modulate = Color.WHITE
	_loader(node, rect.size * Vector2(0.5, 0.52), rect.size.y * 0.07)


# ---------- các màn ----------

func _draw_home() -> void:
	var chip := DuelUi.button(_screen, load("res://assets/ui/gold-bar.png"), Rect2(476, 26, 224, 92), "", 10,
		func(): _open_sheet(Sheet.WALLET))
	DuelUi.label(chip, "LOG IN" if _guest() else "%.3f" % snap.wallet.sol, Rect2(80, 8, 132, 68), 36, DuelUi.CREAM)
	DuelAccount.badge(_screen, Vector2(24, 50))

	_monster(Vector2(360, 720), 0.88)
	DuelUi.label(_screen, "DICE DUEL", Rect2(0, 150, 720, 130), 124, DuelUi.GOLD)

	# Chips are 180 wide with a 24 gap, centred on the 720 wide screen.
	var left := (720 - (STAKES.size() * 180 + (STAKES.size() - 1) * 24)) / 2
	for i in STAKES.size():
		var amount: float = STAKES[i]
		var on := is_equal_approx(amount, stake)
		var option := DuelUi.button(_screen, load("res://assets/ui/shop/frame-price.png"),
			Rect2(left + i * 204, 766, 180, 88), "", 10, func(): stake = amount)
		option.modulate = Color.WHITE if on else Color(0.5, 0.45, 0.45)
		DuelUi.picture(option, load("res://assets/ui/icon-coin.png"), Rect2(24, 22, 42, 44),
			TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
		DuelUi.label(option, str(amount), Rect2(66, 8, 100, 68), 38, DuelUi.GOLD if on else DuelUi.DIM)

	# A guest has nothing to stake, so practice comes first. After login, playing a stranger does.
	var red := load("res://assets/ui/button-roll.png")
	var blue := load("res://assets/ui/shop/button-blue.png")
	var practise := func(): _run("practice")
	var find := func(): _stake_on("find")
	var main := Rect2(130, 884, 460, 164)
	var side := Rect2(40, 1076, 310, 112)
	if _guest():
		_action(_screen, red, main, "PRACTICE", 66, practise)
		DuelUi.button(_screen, blue, side, "PLAY FOR SOL", 34, find, snap.busy != "")
	else:
		_action(_screen, red, main, "PLAY", 84, find)
		DuelUi.button(_screen, blue, side, "PRACTICE", 34, practise, snap.busy != "")
	DuelUi.button(_screen, blue, Rect2(370, 1076, 310, 112), "INVITE A FRIEND", 34,
		func(): _stake_on("challenge"), snap.busy != "")
	DuelUi.label(_screen, "%s. Match cost %s SOL each" % [_fee_text(), snap.matchCost],
		Rect2(0, 1210, 720, 36), 26, DuelUi.DIM)


func _fee_text() -> String:
	return "Winner pays %d%% of the pot" % roundi(snap.feeShare * 100)


## Stakes on a match, or opens the wallet when the player cannot pay for one.
func _stake_on(action: String) -> void:
	if _guest() or _poor(stake):
		_open_sheet(Sheet.WALLET)
		return
	_run(action, [stake])


## In the queue. Past QUIET_SECONDS nobody else is around, so it offers an invite.
func _draw_finding() -> void:
	var state: Dictionary = snap.match
	var quiet: bool = state.queuedSeconds >= QUIET_SECONDS
	_monster(Vector2(360, 860), 0.95)
	DuelUi.label(_screen, "Nobody is\nhere yet" if quiet else "Finding\na rival", Rect2(0, 130, 720, 190), 78, DuelUi.CREAM)
	_coin_line(_screen, "%.2f pot" % (state.stake * 2), 336, 48, DuelUi.GOLD)
	_status = DuelUi.label(_screen, "", Rect2(0, 900, 720, 50), 34, DuelUi.CREAM)
	if quiet:
		DuelUi.button(_screen, load("res://assets/ui/button-roll.png"), Rect2(130, 960, 460, 164),
			"LINK COPIED" if _copied else "INVITE A FRIEND", 46, func():
				DuelBridge.copy(snap.invite)
				_copied = true)
	else:
		_loader(_screen, Vector2(360, 1010), 13)
	DuelUi.link(_screen, "Cancel and refund", Rect2(180, 1140, 360, 90), func(): _run("cancel"))


## We offered a rematch. The client takes the offer back by itself when nobody answers.
func _draw_rematch() -> void:
	var state: Dictionary = snap.match
	_monster(Vector2(360, 860), 0.95)
	DuelUi.label(_screen, "Rematch\noffered", Rect2(0, 130, 720, 190), 78, DuelUi.CREAM)
	_coin_line(_screen, "%.2f pot" % (state.stake * 2), 336, 48, DuelUi.GOLD)
	_status = DuelUi.label(_screen, "", Rect2(0, 900, 720, 50), 34, DuelUi.CREAM)
	_loader(_screen, Vector2(360, 1010), 13)
	DuelUi.link(_screen, "Cancel and refund", Rect2(180, 1140, 360, 90), func(): _run("cancel"))


## A rival came after a long wait. The player may have looked away, so nothing starts without a tap.
func _draw_found() -> void:
	var state: Dictionary = snap.match
	Audio.play(Audio.Sound.TURN)
	_monster(Vector2(360, 860), 0.95)
	DuelUi.label(_screen, "Rival\nfound!", Rect2(0, 130, 720, 190), 84, DuelUi.GOLD)
	_coin_line(_screen, "%.2f pot" % (state.stake * 2), 336, 48, DuelUi.GOLD)
	_status = DuelUi.label(_screen, "", Rect2(0, 900, 720, 50), 34, DuelUi.CREAM)
	_action(_screen, load("res://assets/ui/button-roll.png"), Rect2(130, 960, 460, 164), "START", 84,
		func(): _run("start"))


## The rollup stopped answering. The client asks for the stake and takes it back, but only
## while the page is open, so the player has to know when to be here.
func _draw_stalled() -> void:
	var stalled: Dictionary = snap.stalled
	var next: String
	if stalled.asked:
		next = "Taking it back now" if stalled.due \
			else "It comes back at about %s.\nKeep this page open, or open it again then." % stalled.clock
	else:
		next = "Asking for it back now" if stalled.due \
			else "If it stays silent, open this page again\nat %s to get your stake back." % stalled.clock
	_monster(Vector2(360, 800), 0.8)
	DuelUi.label(_screen, "Your stake\nis safe", Rect2(0, 110, 720, 200), 84, DuelUi.GOLD)
	_coin_line(_screen, "%.2f locked on Solana" % stalled.stake, 330, 48, DuelUi.CREAM)
	DuelUi.label(_screen, "The match server is not answering.", Rect2(0, 860, 720, 50), 36, DuelUi.CREAM)
	DuelUi.label(_screen, next, Rect2(0, 920, 720, 110), 34, DuelUi.CREAM)
	_loader(_screen, Vector2(360, 1090), 11)


func _draw_waiting() -> void:
	var state: Dictionary = snap.match
	_monster(Vector2(360, 860), 0.95)
	DuelUi.label(_screen, "Waiting for\nyour rival", Rect2(0, 150, 720, 190), 72, DuelUi.CREAM)
	_coin_line(_screen, "%.2f pot" % (state.stake * 2), 360, 48, DuelUi.GOLD)
	DuelUi.button(_screen, load("res://assets/ui/button-roll.png"), Rect2(130, 920, 460, 164),
		"LINK COPIED" if _copied else "COPY INVITE", 54, func():
			DuelBridge.copy(snap.invite)
			_copied = true)
	DuelUi.link(_screen, "Cancel and refund", Rect2(180, 1120, 360, 80), func(): _run("cancel"))


func _draw_invited() -> void:
	var state: Dictionary = snap.match
	if state.kept:
		_monster(Vector2(360, 850), 0.9)
		DuelUi.label(_screen, "This seat\nis kept", Rect2(0, 110, 720, 210), 84, DuelUi.CREAM)
		DuelUi.label(_screen, "It is for whoever has the full invite link.\nAsk your friend to send it again.",
			Rect2(0, 340, 720, 100), 34, DuelUi.CREAM)
		_action(_screen, load("res://assets/ui/button-roll.png"), Rect2(130, 920, 460, 164), "HOME", 72,
			func(): _run("leave"))
		return

	_monster(Vector2(360, 850), 0.9)
	DuelUi.label(_screen, "You are\nchallenged!", Rect2(0, 110, 720, 210), 84, DuelUi.GOLD)
	# Every digit counts here: ACCEPT agrees to exactly this.
	_coin_line(_screen, "Stake " + String.num(state.stake, 9), 330, 48, DuelUi.CREAM)
	DuelUi.label(_screen, "+ %s match cost. %s" % [snap.matchCost, _fee_text()], Rect2(0, 396, 720, 40), 30, DuelUi.CREAM)
	var green := load("res://assets/ui/shop/button-green.png")
	if _poor(state.stake):
		_action(_screen, green, Rect2(130, 920, 460, 164), "ACCEPT", 72, func(): _open_sheet(Sheet.WALLET))
	else:
		_action(_screen, green, Rect2(130, 920, 460, 164), "ACCEPT", 72, func(): _run("join", [state.stake]))
	DuelUi.link(_screen, "No thanks", Rect2(180, 1120, 360, 80), func(): _run("leave"))


func _draw_starting() -> void:
	var state = snap.match
	# Before the match exists, only the running action says which kind it is.
	var practice: bool = snap.busy == "Starting" if state == null else state.vsBot
	var amount: float = 0.0 if practice else (stake if state == null else state.stake)
	var rival := "THE BOT" if practice else "RIVAL"
	_monster(Vector2(360, 470), 0.62)
	DuelUi.label(_screen, rival, Rect2(0, 480, 720, 60), 46, DuelUi.BAD)
	DuelUi.label(_screen, "YOU", Rect2(0, 850, 720, 60), 46, DuelUi.GOOD)

	# Practice has no stakes, so nothing flies in.
	if not practice:
		_stake_pot(amount)

	_status = DuelUi.label(_screen, "", Rect2(0, 1030, 720, 60), 40, DuelUi.CREAM)
	_loader(_screen, Vector2(360, 1140), 11)
	if _waiting > STUCK_SECONDS:
		DuelUi.link(_screen, "Ask the dice again", Rect2(180, 1180, 360, 70), func(): _run("retry"))


## Hai phần cược bay vào giữa rồi thành pot.
func _stake_pot(amount: float) -> void:
	for from in [510.0, 885.0]:
		_stake_coin(from, amount)
	get_tree().create_timer(0.55).timeout.connect(Audio.play.bind(Audio.Sound.STAKE))
	var pot := Control.new()
	pot.position = Vector2(0, 640)
	pot.modulate.a = 0.0
	_screen.add_child(pot)
	_coin_line(pot, "%.2f" % (amount * 2), 0, 110, DuelUi.GOLD)
	pot.create_tween().tween_property(pot, "modulate:a", 1.0, 0.25).set_delay(0.55)


func _stake_coin(from: float, amount: float) -> void:
	var coin := Control.new()
	coin.position = Vector2(0, from + 30)
	_screen.add_child(coin)
	_coin_line(coin, "%.2f" % amount, 0, 44, DuelUi.CREAM)
	var tween := coin.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(coin, "position:y", 660.0, 0.45).set_delay(0.3)
	tween.tween_property(coin, "modulate:a", 0.0, 0.2).set_delay(0.55)


## Một dòng nói đang chờ gì. Cập nhật tại chỗ để đồng xu không bay lại.
func _update_status() -> void:
	if _screen_name == "rematch" and is_instance_valid(_status) and snap.match != null:
		_status.text = "Waiting for an answer  " + _clock(int(snap.match.rematch.secondsLeft))
		return
	if _screen_name == "found" and is_instance_valid(_status) and snap.match != null:
		_status.text = "Start in %d s or the match is off" % int(snap.match.secondsLeft)
		return
	if _screen_name == "finding" and is_instance_valid(_status) and snap.match != null:
		var waited := int(snap.match.queuedSeconds)
		_status.text = ("Still looking  " if waited >= QUIET_SECONDS else "") + _clock(waited)
		return
	if _screen_name != "starting" or not is_instance_valid(_status):
		return
	if snap.match != null and snap.match.waitsForCreator:
		_status.text = "Waiting for your rival to start  %s" % _clock(int(snap.match.secondsLeft))
		return
	_status.text = "Placing stakes" if snap.busy in ENTERING else "Dealing faces"


func _draw_draft() -> void:
	var state: Dictionary = snap.match
	var me := _me(state)
	var mine := int(state.turn) == int(state.seat)
	var open: bool = mine and snap.busy == ""

	DuelUi.veil(_screen, Color(0.05, 0.02, 0.03, 0.55)).mouse_filter = Control.MOUSE_FILTER_IGNORE

	var art := "player" if mine else "enemy"
	DuelUi.picture(_screen, load("res://assets/ui/banner-%s.png" % art), Rect2(175, 30, 370, 104))
	DuelUi.label(_screen, "YOUR PICK" if mine else "THEIR PICK", Rect2(175, 30, 370, 100), 48, DuelUi.CREAM)
	_pips(state, me)

	var cards := ["grey", "red", "grey", "grey", "green", "green", "red"]
	for i in 6:
		var id := int(state.pool[i])
		var at := Vector2(58 + (i % 3) * 206, 196 + (i / 3) * 236)
		if id == 0:
			DuelUi.panel(_screen, Rect2(at + Vector2(8, 8), Vector2(176, 206)), DuelUi.box(Color(0, 0, 0, 0.35)))
			continue
		var card := DuelUi.button(_screen, load("res://assets/ui/reward-card-%s.png" % cards[id]),
			Rect2(at, Vector2(192, 222)), "", 10, func(): picked = i)
		card.disabled = not open
		DuelUi.picture(card, Dice3D.face_icon(DuelUi.FACE_KEYS[id]), Rect2(32, 20, 128, 128),
			TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
		DuelUi.label(card, DuelUi.FACE_TITLES[id], Rect2(0, 156, 192, 44), 36, DuelUi.CREAM)
		if i == picked:
			DuelUi.panel(card, Rect2(-4, -4, 200, 230), DuelUi.box(Color.TRANSPARENT, DuelUi.GOLD, 6, 10)).mouse_filter = Control.MOUSE_FILTER_IGNORE

	var armed: bool = open and picked >= 0 and int(state.pool[picked]) != 0
	if armed:
		var id := int(state.pool[picked])
		DuelUi.label(_screen, DuelUi.FACE_HINTS[id], Rect2(0, 676, 720, 44), 34, DuelUi.GOLD)

	for die in 3:
		var y := 734 + die * 124
		for slot in 6:
			var rect := Rect2(30 + slot * 112, y, 100, 100)
			DuelUi.face(_screen, int(state.players[me].faces[die][slot]), rect,
				DuelUi.GOLD if armed else Color(0, 0, 0, 0.7), 4 if armed else 3)
			if armed:
				DuelUi.hit(_screen, rect, func():
					_run("pick", [picked, die, slot])
					picked = -1)

	if DuelTutor.active(state):
		DuelTutor.draft(_screen, state, me, armed)
		return
	DuelUi.link(_screen, "See their dice", Rect2(200, 1140, 320, 80), func(): _open_sheet(Sheet.RIVAL_DICE))


## Sáu chấm cho biết thứ tự chọn.
func _pips(state: Dictionary, me: int) -> void:
	for i in 6:
		var seat := int(state.firstPicker) if SNAKE[i] == 0 else 1 - int(state.firstPicker)
		var color := DuelUi.GOOD if seat == me else DuelUi.BAD
		var now := i == int(state.picksMade)
		if i < int(state.picksMade):
			color = color.darkened(0.65)
		var size := 30.0 if now else 20.0
		DuelUi.panel(_screen, Rect2(235 + i * 50 - size / 2, 160 - size / 2, size, size),
			DuelUi.box(color, Color.BLACK, 3, int(size / 2)))


## Menu và pot, đứng yên suốt trận.
func _draw_chrome(state: Dictionary) -> void:
	DuelUi.button(_screen, load("res://assets/ui/button-menu.png"), Rect2(20, 14, 72, 72), "", 10,
		func(): _open_sheet(Sheet.MENU))
	# Practice has no pot.
	if state.vsBot:
		return
	DuelUi.picture(_screen, load("res://assets/ui/gold-bar.png"), Rect2(520, 12, 182, 76))
	DuelUi.label(_screen, "%.2f" % (state.stake * 2), Rect2(585, 18, 108, 60), 34, DuelUi.GOLD)


func _draw_fight() -> void:
	var state: Dictionary = snap.match
	var mine := int(state.turn) == int(state.seat)
	var phase := int(state.phase)
	var idle: bool = snap.busy == ""
	_draw_chrome(state)
	var tips := DuelTutor.active(state)
	if tips and not _fight.is_rolling():
		DuelTutor.fight(_screen, state, _me(state))

	var main := load("res://assets/ui/button-roll.png")
	if mine and phase == Phase.TURN_START and idle:
		DuelUi.button(_screen, main, Rect2(166, 900, 388, 150), "ROLL", 76, func(): _run("roll"))
	if mine and phase == Phase.CHOOSING and idle and not _fight.is_rolling():
		var verb := "KEEP" if reroll == KEEP else "REROLL"
		DuelUi.button(_screen, main, Rect2(176, 990, 368, 136), verb, 70, func(): _run("commit", [reroll]))
		if reroll == KEEP and not tips:
			DuelUi.label(_screen, "Tap a die to reroll it", Rect2(0, 658, 720, 44), 30, DuelUi.CREAM)

	if int(state.seat) >= 0 and state.canClaim and not mine:
		DuelUi.button(_screen, load("res://assets/ui/button-red.png"), Rect2(150, 900, 420, 130),
			"CLAIM THE WIN", 46, func(): _run("claim"))
	elif _waiting > STUCK_SECONDS:
		DuelUi.link(_screen, "Ask the dice again", Rect2(180, 1000, 360, 60), func(): _run("retry"))


func _clock(seconds: int) -> String:
	return "%d:%02d" % [seconds / 60, seconds % 60]


## What a win adds to the winner's stake, after the fee on the whole pot.
func _winnings(amount: float) -> float:
	return amount - amount * 2 * float(snap.feeShare)


## Three decimals only when they say something: 0.05, 0.045.
func _sol(amount: float) -> String:
	return ("%.3f" % amount).trim_suffix("0")


func _draw_result() -> void:
	var state: Dictionary = snap.match
	var outcome := int(state.outcome)
	var won := outcome == _me(state) + 1
	var title := "DRAW" if outcome == 3 else ("VICTORY" if won else "DEFEAT")
	var amount := "Stake returned"
	if outcome != 3:
		amount = "+" + _sol(_winnings(state.stake)) if won else "-" + _sol(state.stake)
	# Kèo huỷ khi chưa ai nhận được chain ghi là ghế 0 thắng.
	if not state.joined:
		won = false
		title = "NO ANSWER" if state.rematch.unanswered else "CANCELLED"
		amount = "Stake returned"

	DuelUi.veil(_screen, Color(0, 0, 0, 0.86))
	DuelUi.label(_screen, title, Rect2(0, 310, 720, 160), 136 if state.joined else 100,
		DuelUi.GOLD if won else DuelUi.CREAM)
	var staked: bool = not state.vsBot
	if staked:
		_coin_line(_screen, amount, 500, 72, DuelUi.GOOD if won else DuelUi.CREAM)
	else:
		DuelUi.label(_screen, "Practice match", Rect2(0, 500, 720, 80), 48, DuelUi.CREAM)

	# A match that ran on the rollup has used up its cost, whoever won.
	if staked and outcome == 3 and state.unplayed:
		var who := "Your rival" if int(state.seat) == 1 else "You"
		DuelUi.label(_screen, who + " did not start the match in time", Rect2(0, 460, 720, 40), 32, DuelUi.CREAM)
	if staked and outcome == 3 and state.costKept:
		DuelUi.label(_screen, "The %s SOL match cost is not returned" % snap.matchCost, Rect2(0, 590, 720, 40), 30, DuelUi.DIM)

	var busy: bool = snap.busy != ""
	if staked and not state.settled and not state.payoutLate:
		DuelUi.label(_screen, "Paying out", Rect2(0, 800, 720, 60), 40, DuelUi.CREAM)
	if state.payoutLate and not busy:
		DuelUi.button(_screen, load("res://assets/ui/shop/button-green.png"), Rect2(150, 760, 420, 140),
			"COLLECT", 60, func(): _run("collect"))
	_draw_again(state)
	if state.vsBot:
		DuelTutor.finish()
	if state.vsBot and _guest():
		DuelUi.link(_screen, "Ready to play for SOL? Log in", Rect2(130, 620, 460, 90), func():
			_run("leave")
			_open_sheet(Sheet.WALLET))
	if state.settled and snap.payout != "" and snap.payout != "fake":
		DuelUi.link(_screen, "View receipt", Rect2(180, 620, 360, 70), func():
			DuelBridge.open("https://explorer.solana.com/tx/%s?cluster=devnet" % snap.payout))


## The way on from a result: another match with the same rival, another practice, or home.
func _draw_again(state: Dictionary) -> void:
	var red := load("res://assets/ui/button-roll.png")
	var main := Rect2(130, 930, 460, 164)
	if not state.vsBot and not state.rematch.can:
		# Until the payout lands there is nothing to stake again.
		if state.settled:
			_action(_screen, red, main, "HOME", 72, func(): _run("leave"))
		else:
			DuelUi.link(_screen, "Home", Rect2(180, 1120, 360, 90), func(): _run("leave"))
		return

	if state.vsBot:
		_action(_screen, red, main, "PLAY AGAIN", 60, func(): _run("practice"))
	else:
		if state.rematch.offered:
			DuelUi.label(_screen, "Your rival wants a rematch!", Rect2(0, 860, 720, 50), 40, DuelUi.GOLD)
		_action(_screen, red, main, "REMATCH " + str(state.stake), 52, func(): _again(state.stake))
		DuelUi.label(_screen, "Match cost %s SOL. %s" % [snap.matchCost, _fee_text()], Rect2(0, 1098, 720, 36), 26, DuelUi.DIM)
	DuelUi.link(_screen, "Home", Rect2(180, 1140, 360, 90), func(): _run("leave"))


func _again(amount: float) -> void:
	if _poor(amount):
		_open_sheet(Sheet.WALLET)
		return
	_run("rematch")


# ---------- tấm trượt ----------

func _open_sheet(which: Sheet) -> void:
	sheet = which
	DuelAccount.view = DuelAccount.View.MAIN
	inspected = 0
	_draw_sheet()


func _draw_sheet() -> void:
	var state = snap.get("match")
	if state == null and sheet != Sheet.WALLET:
		sheet = Sheet.NONE
	var key := "%d|%d|%s|%s|%s|%s|%s|%s" % [sheet, inspected, snap.wallet, snap.account, snap.wallets, snap.busy,
		DuelAccount.view, DuelAccount.amount]
	var opened: bool = sheet != Sheet.NONE and _keys.get(_sheet, "").split("|")[0] != str(sheet)
	if not _redraw(_sheet, key, _build_sheet):
		return
	if opened:
		DuelUi.enter(_sheet)


func _build_sheet() -> void:
	if sheet == Sheet.NONE:
		return
	DuelUi.veil(_sheet, Color(0, 0, 0, 0.7))
	# Bấm ra ngoài là đóng.
	DuelUi.hit(_sheet, DuelUi.BLEED, func(): _open_sheet(Sheet.NONE))
	var card := DuelUi.panel(_sheet, Rect2(20, 250, 680, 780), DuelUi.box(DuelUi.INK, Color(0.6, 0.45, 0.2), 5, 24))
	DuelUi.link(card, "x", Rect2(590, 10, 80, 80), func(): _open_sheet(Sheet.NONE), 52)
	match sheet:
		Sheet.WALLET:
			_build_wallet(card)
		Sheet.MENU:
			_build_menu(card)
		_:
			_build_dice(card)


func _build_wallet(card: Control) -> void:
	DuelAccount.build(card, self)
	_sound_toggle(card, 705)


func _build_menu(card: Control) -> void:
	DuelUi.label(card, "How it works", Rect2(0, 30, 680, 70), 52, DuelUi.GOLD)
	for id in range(1, 7):
		var y := 124 + (id - 1) * 82
		DuelUi.face(card, id, Rect2(50, y, 68, 68))
		DuelUi.label(card, DuelUi.FACE_HINTS[id], Rect2(140, y, 520, 68), 34, DuelUi.CREAM, HORIZONTAL_ALIGNMENT_LEFT)
	DuelUi.label(card, "Three of a kind hits 2.5x", Rect2(0, 620, 680, 50), 34, DuelUi.GOLD)
	_sound_toggle(card, 670)
	var practice: bool = snap.match != null and snap.match.vsBot
	DuelUi.link(card, "Leave match" if practice else "Leave match (stake stays in the pot)", Rect2(60, 730, 560, 44), func():
		sheet = Sheet.NONE
		_run("leave"), 28)


func _sound_toggle(card: Control, y: float) -> void:
	DuelUi.link(card, "Sound: off" if Audio.muted else "Sound: on", Rect2(190, y, 300, 56), func():
		Audio.toggle_mute()
		_keys.erase(_sheet))


func _build_dice(card: Control) -> void:
	var state = snap.match
	var mine := sheet == Sheet.MY_DICE
	var seat := _me(state) if mine else 1 - _me(state)
	DuelUi.label(card, "Your dice" if mine else "Their dice", Rect2(0, 30, 680, 70), 56, DuelUi.GOLD)
	for die in 3:
		for slot in 6:
			var id := int(state.players[seat].faces[die][slot])
			var rect := Rect2(28 + slot * 106, 150 + die * 150, 96, 96)
			DuelUi.face(card, id, rect, DuelUi.GOLD if inspected == id and id > 0 else Color(0, 0, 0, 0.7))
			DuelUi.hit(card, rect, func(): inspected = id)
	DuelUi.label(card, DuelUi.FACE_HINTS[inspected] if inspected > 0 else "Tap a face", Rect2(0, 640, 680, 60), 36,
		DuelUi.CREAM if inspected > 0 else DuelUi.DIM)


# ---------- báo lỗi ----------

func _draw_toast() -> void:
	var playing: bool = snap.match != null
	_redraw(_toast, "%s|%s" % [snap.error, playing] if snap.error != "" else "", func():
		if snap.error == "":
			return
		var bar := DuelUi.panel(_toast, Rect2(20, 1180, 680, 84), DuelUi.box(DuelUi.INK, DuelUi.BAD, 4))
		var text := DuelUi.label(bar, snap.error, Rect2(20, 0, 500, 84), 24, DuelUi.CREAM, HORIZONTAL_ALIGNMENT_LEFT)
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.max_lines_visible = 2
		text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		text.size = Vector2(500, 84)
		# In a match this makes the automatic move again. Elsewhere it only closes the message.
		DuelUi.link(bar, "RETRY" if playing else "OK", Rect2(540, 6, 130, 72), func():
			_tried = {}
			_run("refresh"), 34))
