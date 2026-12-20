extends Node2D
## Prototype fight: Bảo vs Cơn Đói Cuối Tháng with 3 dice in real 3D physics (ported from
## dice-3d.html, see tray3d.gd), laid out like the art demo.
## On the player's turn a Gieo button shows; pressing it opens the tray and throws. When the dice stop, the tray closes
## and the faces fire left to right in front of the foe. The dice frame opens a review of your dice.
## Rules follow the HTML game, cut down: Kiếm 6 damage, Khiên 5 block, Xu 2 gold,
## 3 of a kind ×2.5. The foe cycles Nổi giận +3 / Đánh 7 / Phép 6.
##
## Run with `-- --autotest=<folder>` to play by itself and save screenshots there.

const FONT := preload("res://assets/ui/font.tres")
## Blur + darken shade behind the review and carve screens.
const BLUR_DIM := preload("res://shaders/blur_dim.gdshader")
## Foes with a cutout rig scene; the rest use their line drawing (foe_art.gd).
const FOE_RIGS := {"doi": preload("res://scenes/foe_doi.tscn")}
const FoeArt := preload("res://scripts/foe_art.gd")
const ENRAGE_T := 30
const HITSTOP := 0.09  ## seconds the foe holds still (white) when a physical blow lands
## How white the foe turns on a slash (1 = solid white). Below 1 so the white cut still shows on it.
const SLASH_FOE_FLASH := 0.5
## How much the background darkens while a lightning bolt is lit (0.3 = 30% darker).
const BOLT_DIM := 0.5
## TẠM để thử nhanh: mọi quái (mỗi thanh máu) chỉ có 15 máu. Đặt 0 để dùng máu thật trong Data.
const TEST_FOE_HP := 15
## Wait after a turn banner shows before anyone acts.
const TURN_DELAY := 0.8
## Tray moved down this much from the first layout (0 now: the face row sits under the tray).
const TRAY_DROP := 0.0
## Row of counted faces under the tray: one card per face (frame, icon, amount), one line.
## Cards sit side by side; when they no longer fit in ROW_W they overlap, earlier cards on top.
const CARD := Vector2(82, 97)
const CARD_ICON := 60.0
const CARD_GAP := 4.0
const ROW_W := 640.0
const ROW_Y := 1026.0
const CARD_TEX := {
	"red": preload("res://assets/ui/card-red.png"),
	"green": preload("res://assets/ui/card-green.png"),
	"grey": preload("res://assets/ui/card-grey.png"),
}
var face_row: Node2D
## Icons and amounts inside the Next move frame (under the "Next move" title).
var intent_box: Node2D
var _row_items: Array = []
## Short rest after the player's last face fires, before the turn flips to the foe.
const END_TURN_DELAY := 0.6
## Foe bars sit this much lower when the foe has no debuffs; debuffs push them back up.
const BARS_DROP := 26.0
const ICON_POISON := preload("res://assets/ui/icon-poison.png")
## Stun status icon in the debuff rows (the Stun face's hand-drawn icon), drawn STUN_ICON px tall.
const ICON_STUN := preload("res://assets/icons/faces/choang.png")
const STUN_ICON := 74.0
const StunStars := preload("res://scripts/stun_stars.gd")
## Stun stars ring: its centre sits this far below the top of the foe's drawing.
const STUN_HEAD_DY := 26.0
## Over Bảo: he has no portrait, so the ring circles the top of his dice frame (bottom left).
const P_STUN_AT := Vector2(113, 1078)
var _foe_stars: Node2D
var _p_stars: Node2D

@onready var cam: Camera2D = $Camera
@onready var foe: Node2D = $Foe
@onready var foe_name: Label = $FoeName
@onready var fx: Node2D = $Fx
@onready var strip: Node2D = $Strip
@onready var tray_layer: Node2D = $TrayLayer
@onready var tray: TextureRect = $TrayLayer/Tray
@onready var dice_root: Node2D = $TrayLayer/Dice
var tray3d := Tray3D.new()
@onready var btn: TextureButton = $RollButton
@onready var btn_lbl: Label = $RollButton/Label
@onready var review: Node2D = $Review
@onready var review_dim: ColorRect = $Review/Dim
@onready var review_dice: Node2D = $Review/Dice
## Face icons + counts under the review dice (built on first open).
var review_tally: FaceTally
@onready var dice_frame: TextureButton = $DiceFrame
@onready var msg: Label = $Msg
@onready var intent: Label = $Intent
@onready var foe_bars: Node2D = $FoeBars
@onready var foe_bar: Control = $FoeBars/FoeHpBar
@onready var foe_shield: Control = $FoeBars/FoeShieldBar
@onready var debuffs: Node2D = $Debuffs
@onready var banner: Node2D = $TurnBanner
@onready var hp_bar: Control = $HpBar
@onready var shield_bar: Control = $ShieldBar
@onready var gold_lbl: Label = $GoldBar/Gold
@onready var hurt: ColorRect = $Hurt

var hp := 50
var hp_max := 50
var block := 0
var gold := 15
## Poison layers on Bảo, same rules as on the foe: {d: damage per turn, r: turns left}.
var p_psn: Array = []
## Row of poison icons on the gold divider above Bảo's bars (placed in _ready), like the foe's row.
var p_debuffs := Node2D.new()
## Bảo is stunned: he loses his next turn (stars over his HP bar, stun icon in his row).
var p_stun := false
const P_DEBUFF_Y := 1088.0
var gems := 0
## Face levels bought at the Forge (shop.gd): value = v + level × up.
var lv := {}
## Each die's six faces (Dice3D.NORMALS order). Faces bought in the shop are carved in here.
var dice_faces: Array = []
## Faces opened by the last win: the next shop puts them on sale first.
var fresh: Array = []
## Shop items waiting for the next fight start: ran (poison), sung (gun), gay (staff).
var pending := {}
## Relics owned this run (relics.gd), in the order they were bought.
var relics: Array = []
const Relics := preload("res://scripts/relics.gd")
const Shop := preload("res://scripts/shop.gd")
const SwordStrike := preload("res://scripts/sword_strike.gd")
const LightningStrike := preload("res://scripts/lightning_strike.gd")
const HitFx := preload("res://scripts/hit_fx.gd")
const ComboBurst := preload("res://scripts/combo_burst.gd")
const HealFx := preload("res://scripts/heal_fx.gd")
const PoisonFx := preload("res://scripts/poison_fx.gd")
## Spinning coin (front, three-quarter, edge, other three-quarter) for gold flying to the gold bar.
const COIN_FRAMES := [preload("res://assets/ui/coin/coin-0.png"), preload("res://assets/ui/coin/coin-1.png"),
	preload("res://assets/ui/coin/coin-2.png"), preload("res://assets/ui/coin/coin-3.png")]
const COIN_SIZE := 58.0   ## px across while flying
const COIN_FLY := 0.55    ## seconds from pop-out to the bar
## Full-screen layer over the arena: fight intro, victory and new unlock screens.
var win_panel: Node = null
## Fight number in Data.route (0 = first foe of zone 1).
var step := 0
## Face groups opened so far (one per win, max 3). Foe moves the player can't answer yet are toned down.
var tier := 0
## Current foe: hp, max, block, buff, i (next move), p (moves), p2, bars, bar, steal, stolen, n, a, key.
var f := {}
var turns := 0
var busy := false
## Fight over: won = foe down, lost = Bảo down. The button then goes to the next fight / starts over.
var won := false
## Bảo down: the saved run is deleted right here, before any animation (no quitting out of a death).
var lost := false:
	set(v):
		lost = v
		if v and not duel:
			RunSave.clear()
## Review screen drag state: the die being turned, and whether the finger moved (tap vs drag).
var _grab: Dice3D = null
var _moved := 0.0
var shot_dir := ""
## Message line at the top of the arena. Also printed while autotesting, as a play-by-play log.
var say := "":
	set(v):
		say = v
		if is_instance_valid(msg):
			msg.text = v
		if shot_dir != "":
			print("[turn] ", v)


func _ready() -> void:
	randomize()
	# Tray sits low enough to leave room for the row of fired faces above it (mockup).
	tray3d.position = Vector2(0, 140 + TRAY_DROP)
	face_row = Node2D.new()
	dice_root.add_child(tray3d)
	# Bold font set in code (not project.godot) so an open editor saving settings cannot drop it.
	_apply_font(self)
	# CRT filter over everything (Settings > CRT filter); off in autotests unless --crt.
	var crt := CrtFilter.new()
	add_child(crt)
	var test := " --autotest=" in " " + " ".join(OS.get_cmdline_user_args())
	crt.set_on("--crt" in OS.get_cmdline_user_args() if test else bool(Settings.opt("crt")))
	demo_ui = Settings.load_demo_ui()
	var m := Upgrades.load_meta()
	gems = m["gems"]
	meta_lv = m["lv"]
	meta_spent = m["spent"]
	hp_max = base_hp()
	hp = hp_max
	_build_fx_panel()
	if fx_panel:
		fx_panel.visible = demo_ui
	$MenuButton.pressed.connect(_open_menu)
	# Bảo's poison row sits on the gold divider above his bars.
	p_debuffs.position = Vector2(hp_bar.position.x + hp_bar.size.x / 2.0, P_DEBUFF_Y)
	add_child(p_debuffs)
	move_child(p_debuffs, fx.get_index())
	# Face row on top of everything: it stays after the tray closes, while the faces take effect.
	add_child(face_row)
	intent_box = Node2D.new()
	intent_box.position = Vector2(125, 148)
	intent.add_sibling(intent_box)
	_reset_dice()
	for a in OS.get_cmdline_user_args():
		# Test: --dice=bomb,phep,... puts these six faces on every die.
		if a.begins_with("--dice="):
			var fs := Array(a.get_slice("=", 1).split(","))
			for d in dice_faces.size():
				dice_faces[d] = fs.duplicate()
			apply_dice_faces()
	var mini := Dice3D.new()
	mini.size = 100.0
	$DiceFrame/MiniDie.add_child(mini)
	mini.show_face("kiem")
	dice_frame.pressed.connect(_on_dice_frame)
	btn.pressed.connect(_on_roll)
	review_dim.gui_input.connect(_on_review_input)
	# Darker shade that blurs the arena behind the review.
	var bm := ShaderMaterial.new()
	bm.shader = BLUR_DIM
	review_dim.material = bm
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--step="):
			step = clampi(int(a.get_slice("=", 1)), 0, Data.route.size() - 1)
			tier = mini(step, Data.UNLOCKS.size())
	_setup_foe()
	_refresh(false)
	btn.visible = false
	# Centre the gold/diamond numbers on the dark box of their frame (measured on screen).
	gold_lbl.position.y += 2
	$GemBar/Gems.position.y += 2
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autotest="):
			shot_dir = a.get_slice("=", 1)
	tray3d.debug = shot_dir != ""
	if shot_dir == "":
		Settings.apply_all()  # saved volume and game speed
	Progress.enabled = shot_dir == "" or "--progresstest" in OS.get_cmdline_user_args()
	if shot_dir != "":
		Progress.cfg = "user://progress_test.cfg"
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Progress.cfg))
	save_on = shot_dir == "" or "--savetest" in OS.get_cmdline_user_args()
	if shot_dir != "":
		RunSave.path = "user://run_test.cfg"
	Progress.record("run")
	Progress.record("faces", unlocked())
	use_map = shot_dir == "" or "--maptest" in OS.get_cmdline_user_args()
	if use_map:
		_build_map_layer()
	if shot_dir != "" and "--storytest" in OS.get_cmdline_user_args():
		_story_test()
	elif shot_dir != "" and "--progresstest" in OS.get_cmdline_user_args():
		_progress_test()
	elif shot_dir != "" and "--facetest" in OS.get_cmdline_user_args():
		_face_test()
	elif shot_dir != "" and "--npctest" in OS.get_cmdline_user_args():
		_npc_test()
	elif shot_dir != "" and "--relictest" in OS.get_cmdline_user_args():
		_relic_test()
	elif shot_dir != "" and "--savetest" in OS.get_cmdline_user_args():
		_save_test()
	elif shot_dir != "" and "--mainmenutest" in OS.get_cmdline_user_args():
		_main_menu_test()
	elif shot_dir != "" and use_map:
		_map_test()
	elif shot_dir != "":
		_autotest()
	elif not " --step=" in " " + " ".join(OS.get_cmdline_user_args()):
		_open_main_menu()  # đầu game: màn chính, PLAY mở bản đồ ải 1
	else:
		await _intro()
		player_turn()


## Debug: P gives the foe a poison layer (no poison face on Bảo's dice yet); T shows/hides the VFX test buttons.
func _unhandled_key_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_P and not won and not lost:
		add_poison(3)
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_T and fx_panel:
		_set_demo_ui(not demo_ui)
		Settings.save_demo_ui(demo_ui)


# ---------- Menu (menu button, top left): Resume / New game / Options / Main Menu ----------

const PauseMenu := preload("res://scripts/pause_menu.gd")
var pause_ui: Control = null


func _open_menu() -> void:
	if pause_ui or settings_ui:
		return
	pause_ui = PauseMenu.new()
	# Restart only while the game waits on the Roll / Play again button (nothing mid-way).
	pause_ui.can_restart = btn.visible and not busy and not _fx_running and not review.visible
	pause_ui.closed.connect(func(): pause_ui = null)
	pause_ui.new_game.connect(_new_game)
	pause_ui.options.connect(_menu_options)
	pause_ui.progress.connect(_menu_progress)
	pause_ui.main_menu.connect(func():
		var ok: bool = pause_ui.can_restart
		pause_ui.close()
		_open_main_menu(ok))
	add_child(pause_ui)


## Progress: faces opened, foes met and beaten, totals (progress.gd); closing it shows the menu again.
const Progress := preload("res://scripts/progress.gd")

func _menu_progress() -> void:
	pause_ui.visible = false
	var p := Progress.new()
	add_child(p)
	p.closed.connect(func():
		if is_instance_valid(pause_ui):
			pause_ui.visible = true)


## Options: the Settings panel over the menu; closing it shows the menu again.
func _menu_options() -> void:
	pause_ui.visible = false
	_open_settings()
	settings_ui.closed.connect(func():
		if is_instance_valid(pause_ui):
			pause_ui.visible = true)


## New game: a fresh run from the first foe (gems and permanent upgrades stay).
func _new_game() -> void:
	run_started = true
	won = false
	lost = true
	say = "Chơi mới"
	_next_fight()


# ---------- Settings (Options in the menu) ----------

const Settings := preload("res://scripts/settings.gd")
const CrtFilter := preload("res://scripts/crt.gd")
## Show the demo VFX test buttons; switched in Settings or with T, kept in user://settings.cfg.
var demo_ui := false
var settings_ui: Control = null


func _open_settings(parent: Node = null) -> void:
	if settings_ui:
		return
	settings_ui = Settings.new()
	settings_ui.demo_ui = demo_ui
	settings_ui.demo_ui_changed.connect(_set_demo_ui)
	settings_ui.closed.connect(func(): settings_ui = null)
	(parent if parent else self).add_child(settings_ui)


# ---------- Main menu (main_menu.gd): at start-up, and from the in-fight menu ----------

const MainMenu := preload("res://scripts/main_menu.gd")
var main_menu: CanvasLayer = null
## A run has been started this session (PLAY becomes CONTINUE + NEW GAME).
var run_started := false


## can_restart: NEW GAME allowed now (the fight waits on the Roll button); start-up always can.
func _open_main_menu(can_restart := true) -> void:
	if main_menu:
		return
	main_menu = MainMenu.new()
	main_menu.has_run = run_started or (save_on and RunSave.exists())
	main_menu.gems = gems
	main_menu.can_restart = can_restart
	main_menu.play.connect(_menu_play)
	main_menu.new_game.connect(func():
		_close_main_menu()
		_new_game())
	main_menu.progress.connect(func():
		var p := Progress.new()
		main_menu.root.add_child(p))
	main_menu.settings.connect(func(): _open_settings(main_menu.root))
	add_child(main_menu)


func _close_main_menu() -> void:
	if main_menu:
		main_menu.close()
		main_menu = null


## PLAY: the first run starts on the map of zone 1; CONTINUE goes back to where the run was.
func _menu_play() -> void:
	_close_main_menu()
	if run_started:
		return
	run_started = true
	if save_on and RunSave.exists():
		_load_run(RunSave.read())
		return
	if use_map:
		_go_map(true)
	else:
		await _intro()
		player_turn()


# ---------- saved run (run_save.gd): checkpoints, death deletes it ----------

const RunSave := preload("res://scripts/run_save.gd")
## Checkpoints are written while playing (off in autotests, except --savetest on a test file).
var save_on := true


## Write a checkpoint (see run_save.gd for the phases). Not during the Devil's duel.
func _save(phase: String, extra := {}) -> void:
	if not save_on or duel or lost:
		return
	var d := {
		"phase": phase, "step": step, "tier": tier, "zone": zone, "zone_fights": zone_fights,
		"hp": hp, "hp_max": hp_max, "gold": gold, "lv": lv, "dice": dice_faces, "n_extra": n_extra,
		"fresh": fresh, "pending": pending, "relics": relics,
	}
	if use_map and map:
		d["map"] = {"seed": map.seed_used, "current": map.current,
			"visited": map.visited.keys(), "taken": map.taken.keys()}
	if phase in ["turn", "rolled", "foe"]:
		d["fight"] = {"f": f, "turns": turns, "block": block, "p_psn": p_psn, "p_stun": p_stun}
	d.merge(extra, true)
	RunSave.write(d)


## CONTINUE with a save: put the run back and go on from its checkpoint.
func _load_run(d: Dictionary) -> void:
	step = d["step"]
	tier = d["tier"]
	zone = d["zone"]
	zone_fights = d["zone_fights"]
	hp_max = d["hp_max"]
	hp = d["hp"]
	gold = d["gold"]
	lv = d["lv"]
	dice_faces = d["dice"]
	n_extra = d["n_extra"]
	fresh = d["fresh"]
	pending = d["pending"]
	relics = d.get("relics", [])
	_show_relics()
	tray3d.set_count(dice_faces.size())
	apply_dice_faces()
	won = false
	lost = false
	_refresh(false)
	var m: Dictionary = d.get("map", {})
	if use_map and not m.is_empty():
		_new_map(m["seed"])
		map.restore(m["current"], m["visited"], m["taken"])
	var phase: String = d["phase"]
	print("[save] continue: ", phase, ", step ", step, ", hp ", hp, "/", hp_max)
	match phase:
		"map":
			_go_map()
		"node":
			_go_map(false, d["node"], d.get("kind", ""))
		"shop":
			won = true
			busy = true
			await _open_shop()
		_:
			_resume_fight(phase, d["fight"])


## Back into a fight at a turn checkpoint. "rolled": the dice had stopped (result seen), that roll is lost.
func _resume_fight(phase: String, fs: Dictionary) -> void:
	busy = true
	btn.visible = false
	_clear_win_panel()
	_setup_foe()
	f = fs["f"]
	turns = fs["turns"]
	block = fs["block"]
	p_psn = fs["p_psn"]
	p_stun = false
	set_player_stun(fs["p_stun"])
	_update_debuffs()
	_update_p_debuffs()
	if f.get("stun", false):
		f["stun"] = false
		set_foe_stun(true)
	_refresh(false)
	if phase == "turn":
		busy = false
		player_turn()
		return
	if phase == "rolled":
		say = "Thoát giữa lúc gieo: mất lượt gieo đó"
		float_text(Vector2(360, 760), "Roll lost", Color("ff9a7a"), 48)
		await get_tree().create_timer(1.2).timeout
		_save("foe")
	await foe_turn()
	if won:
		_after_win.call_deferred()
	elif lost:
		hide_banner()
		_on_lost()
	else:
		await _turn_back_to_player()
	busy = false


func _set_demo_ui(on: bool) -> void:
	demo_ui = on
	if fx_panel:
		fx_panel.visible = on and not _screen_up


# ---------- VFX test buttons (prototype only) ----------

## Small buttons down the left of the foe frame: each plays one effect right away, so effects
## can be checked without playing a fight. Effects that move HP put it back (the foe never dies).
## Set FX_PANEL to false to hide them; T toggles them while playing.
const FX_PANEL := true
var fx_panel: VBoxContainer = null
var _fx_running := false


func _build_fx_panel() -> void:
	if not FX_PANEL:
		return
	fx_panel = VBoxContainer.new()
	fx_panel.position = Vector2(6, 380)
	fx_panel.add_theme_constant_override("separation", 6)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.55)
	sb.border_color = Color(1, 1, 1, 0.35)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	var sb_hover := sb.duplicate()
	sb_hover.bg_color = Color(0.2, 0.2, 0.2, 0.7)
	for b in [["Slash", _fx_slash], ["Magic", _fx_magic], ["Foe sword", _fx_foe_sword], ["Foe x3", _fx_foe_multi], ["Foe bolt", _fx_foe_bolt], ["Bolt x3", _fx_foe_bolt_multi],
			["Foe heal", _fx_foe_heal], ["Heal", _fx_heal], ["Poison", _fx_poison], ["Foe psn tick", _fx_foe_psn_tick],
			["Drunk", _fx_drunk], ["Poison me", _fx_poison_me], ["Psn tick me", _fx_psn_tick_me], ["Stun", _fx_stun], ["Stun me", _fx_stun_me], ["Coins", _fx_coins],
			["x3", _fx_combo.bind(3.0)], ["x4", _fx_combo.bind(4.0)], ["x5", _fx_combo.bind(5.0)]]:
		var bt := Button.new()
		bt.text = b[0]
		bt.custom_minimum_size = Vector2(96, 40)
		bt.focus_mode = Control.FOCUS_NONE
		bt.add_theme_font_override("font", FONT)
		bt.add_theme_font_size_override("font_size", 18)
		bt.add_theme_stylebox_override("normal", sb)
		bt.add_theme_stylebox_override("hover", sb_hover)
		bt.add_theme_stylebox_override("pressed", sb_hover)
		bt.pressed.connect(_fx_run.bind(b[1]))
		fx_panel.add_child(bt)
	add_child(fx_panel)
	# NPC demo column on the right (same look), shown and hidden with the panel.
	var col := VBoxContainer.new()
	col.top_level = true
	col.position = Vector2(608, 380)
	col.add_theme_constant_override("separation", 6)
	for k in ["smith", "story", "doctor", "weapons", "scammer", "devil", "mystery", "shop"]:
		var bt := Button.new()
		bt.text = k.capitalize()
		bt.custom_minimum_size = Vector2(106, 40)
		bt.focus_mode = Control.FOCUS_NONE
		bt.add_theme_font_override("font", FONT)
		bt.add_theme_font_size_override("font_size", 18)
		bt.add_theme_stylebox_override("normal", sb)
		bt.add_theme_stylebox_override("hover", sb_hover)
		bt.add_theme_stylebox_override("pressed", sb_hover)
		bt.pressed.connect(_demo_npc.bind(k))
		col.add_child(bt)
	fx_panel.add_child(col)


## One test effect at a time, and none while the dice are rolling or the fight is over.
func _fx_run(fn: Callable) -> void:
	if _fx_running or busy or won or lost:
		return
	_fx_running = true
	await fn.call()
	_fx_running = false


## The foe never dies from a test button: back to full if a test took it to 0.
func _fx_keep_foe() -> void:
	if f["hp"] <= 0:
		f["hp"] = f["max"]
		_refresh(false)


## Bảo's physical blow (slash) and magic blow (light cross) on the foe; HP given back after.
func _fx_slash() -> void:
	var keep: int = f["hp"]
	var keep_b: int = f["block"]
	if shot_dir != "":
		Engine.time_scale = 0.2
		for t in [0.05, 0.09, 0.14, 0.22, 0.3]:
			get_tree().create_timer(t).timeout.connect(_snap.bind("slash_%d" % int(t * 100)))
	await strike(1)
	Engine.time_scale = Settings.speed() if shot_dir == "" else 1.0
	f["hp"] = keep
	f["block"] = keep_b
	_refresh(false)


func _fx_magic() -> void:
	var keep: int = f["hp"]
	if shot_dir != "":
		Engine.time_scale = 0.2
		for t in [0.05, 0.1, 0.16, 0.25, 0.4]:
			get_tree().create_timer(t).timeout.connect(_snap.bind("magic_%d" % int(t * 100)))
	await magic_hit(1)
	Engine.time_scale = Settings.speed() if shot_dir == "" else 1.0
	f["hp"] = keep
	_refresh(false)


func _fx_foe_sword() -> void:
	foe.pounce()
	await get_tree().create_timer(0.12).timeout
	await _sword_strike(hp_bar)
	bar_text(hp_bar, "-0", Color("ff6b5a"))
	_player_hurt()
	await get_tree().create_timer(0.4).timeout


## Three sword hits in a row, each on its own path (SWORD_PATHS).
func _fx_foe_multi() -> void:
	foe.pounce()
	await get_tree().create_timer(0.12).timeout
	for k in 3:
		await _sword_strike(hp_bar, k)
		if shot_dir != "":
			get_tree().create_timer(0.05).timeout.connect(_snap.bind("multi_%d" % k))
		bar_text(hp_bar, "-0", Color("ff6b5a"))
		_player_hurt()
		await get_tree().create_timer(0.18).timeout
	await get_tree().create_timer(0.3).timeout


## Three bolts in a row, each from a slightly different spot (BOLT_FROM_X).
func _fx_foe_bolt_multi() -> void:
	foe.pounce()
	await get_tree().create_timer(0.12).timeout
	for k in 3:
		await _lightning_strike(hp, hp_max, k)
		if shot_dir != "":
			get_tree().create_timer(0.05).timeout.connect(_snap.bind("bolts_%d" % k))
		bar_text(hp_bar, "-0", Color("ff6b5a"))
		_player_hurt()
		await get_tree().create_timer(0.25).timeout
	await get_tree().create_timer(0.3).timeout


func _fx_foe_bolt() -> void:
	foe.pounce()
	await get_tree().create_timer(0.12).timeout
	await _lightning_strike(hp, hp_max)
	bar_text(hp_bar, "-0", Color("ff6b5a"))
	_player_hurt()
	await get_tree().create_timer(0.4).timeout


func _fx_foe_heal() -> void:
	# Knock a few points off first (no animation) so the bar has room to fill.
	var h := mini(5, f["max"] - 1)
	f["hp"] = maxi(f["hp"] - h, 1)
	_refresh(false)
	await _heal_foe_fx()
	f["hp"] = mini(f["hp"] + h, f["max"])
	bar_text(foe_bar, "+%d" % h, Color("7bffa0"))
	_refresh()
	foe_bar.heal_glow()
	if shot_dir != "":
		get_tree().create_timer(0.35).timeout.connect(_snap.bind("bartext_foe"))
	await get_tree().create_timer(0.5).timeout


func _fx_heal() -> void:
	var h := mini(12, hp_max - 1)
	hp = maxi(hp - h, 1)
	_refresh(false)
	heal(h)
	await get_tree().create_timer(0.6).timeout


func _fx_poison() -> void:
	add_poison(3)
	await get_tree().create_timer(0.4).timeout


func _fx_drunk() -> void:
	_drunk_foe_fx()
	await get_tree().create_timer(0.6).timeout


func _fx_poison_me() -> void:
	add_poison_player(3)
	await get_tree().create_timer(0.4).timeout


func _fx_psn_tick_me() -> void:
	if p_psn.is_empty():
		add_poison_player(3)
		await get_tree().create_timer(0.6).timeout
	await _player_poison_tick(true)


## Stun on the foe for real: it loses its next turn.
func _fx_stun() -> void:
	set_foe_stun(true)
	await get_tree().create_timer(0.6).timeout


## Stun on Bảo for real. On his turn (Roll button up) he loses it right away and the foe goes.
func _fx_stun_me() -> void:
	set_player_stun(true)
	await get_tree().create_timer(0.6).timeout
	if not btn.visible or busy or won or lost:
		return
	busy = true
	btn.visible = false
	await _player_stunned()
	await foe_turn()
	await _turn_back_to_player()
	busy = false


## Foe poison tick, visuals only (no damage, layers keep their turns).
func _fx_foe_psn_tick() -> void:
	if f["psn"].is_empty():
		add_poison(3)
		await get_tree().create_timer(0.6).timeout
	bar_text(foe_bar, "-0", Color("d2ff7b"))
	foe.hit(0.5)
	_poison_foe_fx()
	await get_tree().create_timer(0.6).timeout


func _fx_coins() -> void:
	gold += 5
	fly_coins(foe.global_position + Vector2(0, -250), 5)
	await get_tree().create_timer(1.0).timeout


## Set celebration on a freshly thrown tray, then the tray closes and the Roll button comes back.
func _fx_combo(m: float) -> void:
	var had_btn := btn.visible
	btn.visible = false
	await open_tray()
	await tray3d.roll()
	_slot_dice = tray3d.dice_left_to_right()
	await _combo_burst([m, m, m])
	await get_tree().create_timer(0.4).timeout
	await close_tray()
	btn.visible = had_btn


# ---------- turn banners ----------

## Player's turn: banner, short wait, then the Gieo button.
func player_turn() -> void:
	await show_banner(true)
	if not busy:
		show_roll_button()


## Banner pops in (first turn) or flips over to the other side (turn change, see turn_banner.gd),
## then waits TURN_DELAY before anyone acts.
func show_banner(player: bool) -> void:
	banner.show_turn(player)
	await get_tree().create_timer(TURN_DELAY).timeout


func hide_banner() -> void:
	banner.hide_banner()


# ---------- debuffs (poison) ----------

## Poison layer like addPoison() in the HTML game: fixed damage for POISON_T turns,
## each extra layer 1 weaker, at most POISON_MAX (a 4th replaces the one closest to running out).
func add_poison(n: int) -> void:
	if n <= 0:
		return
	var at := _add_layer(f["psn"], n)
	_update_debuffs(at)
	_poison_foe_fx(true)


## Poison on Bảo (same layer rules); the icon row under his bars shows it.
func add_poison_player(n: int) -> void:
	if n <= 0:
		return
	var at := _add_layer(p_psn, n)
	_update_p_debuffs(at)
	_poison_player_fx(true)


## Adds one poison layer to `psn` and returns its index.
func _add_layer(psn: Array, n: int) -> int:
	var st := {"d": maxi(1, n - 1 if psn.size() > 0 else n), "r": Data.POISON_T}
	var at := psn.size()
	if psn.size() < Data.POISON_MAX:
		psn.append(st)
	else:
		at = 0
		for i in psn.size():
			if psn[i]["r"] < psn[at]["r"]:
				at = i
		psn[at] = st
	return at


## Toxic smoke over the foe; it tints green. `fresh`: a new layer just landed (bigger burst).
func _poison_foe_fx(fresh := false) -> void:
	var pf := PoisonFx.new()
	fx.add_child(pf)
	var k := 1.0 if fresh else 0.75
	pf.play(foe.global_position, {
		"spawn": Rect2(-150, -390, 300, 330),
		"size": Vector2(130, 230) * k,
		"rise": 130.0,
		"puffs": int(16 * k),
		"bubbles": int(7 * k),
	})
	var fm: ShaderMaterial = foe.flash_mat
	fm.set_shader_parameter("flash_color", Color(0.55, 1.0, 0.2))
	var tw := create_tween()
	tw.tween_method(func(v: float): fm.set_shader_parameter("flash", v), 0.0, 0.225, 0.08)
	tw.tween_method(func(v: float): fm.set_shader_parameter("flash", v), 0.225, 0.0, 0.4)
	tw.tween_callback(func(): fm.set_shader_parameter("flash_color", Color.WHITE))
	if shot_dir != "":
		for t in [0.1, 0.3]:
			get_tree().create_timer(t).timeout.connect(_snap.bind("psn_f%d_%d" % [int(t * 100), turns]))


## Alcohol debuff on the foe (visual only, no rule yet): the poison bubbles in amber (no smoke)
## and the foe's outline glows warm orange for a moment.
func _drunk_foe_fx() -> void:
	var pf := PoisonFx.new()
	fx.add_child(pf)
	pf.play(foe.global_position, {
		"spawn": Rect2(-140, -360, 280, 300),
		"size": Vector2(90, 150),
		"rise": 160.0,
		"puffs": 0,
		"bubbles": 22,
		"colors": PoisonFx.AMBER,
	})
	foe.glow.pulse(Color(1.0, 0.68, 0.18), 1.0, 0.4)
	if shot_dir != "":
		for t in [0.1, 0.3, 0.6]:
			get_tree().create_timer(t).timeout.connect(_snap.bind("drunk_%d_%d" % [int(t * 100), turns]))


## Toxic smoke off Bảo's HP bar; the bar flashes green and shivers.
func _poison_player_fx(fresh := false) -> void:
	var pf := PoisonFx.new()
	fx.add_child(pf)
	var k := 1.0 if fresh else 0.8
	pf.play(hp_bar.position + hp_bar.size / 2.0, {
		"spawn": Rect2(-hp_bar.size / 2.0 + Vector2(10, -10), hp_bar.size - Vector2(20, 0)),
		"size": Vector2(80, 140) * k,
		"rise": 80.0,
		"puffs": int(12 * k),
		"bubbles": int(5 * k),
	})
	hp_bar.poison_glow()
	if shot_dir != "":
		for t in [0.1, 0.3]:
			get_tree().create_timer(t).timeout.connect(_snap.bind("psn_p%d_%d" % [int(t * 100), turns]))


## Start of Bảo's turn: his poison hits straight past armour, then each layer loses a turn.
## `keep`: test button, never takes him below 1.
func _player_poison_tick(keep := false) -> void:
	var pz := 0
	for q in p_psn:
		pz += q["d"]
	if pz <= 0:
		return
	_poison_player_fx()
	hp = maxi(hp - pz, 1 if keep else 0)
	bar_text(hp_bar, "-%d" % pz, Color("d2ff7b"))
	shake(5.0)
	var left := []
	for q in p_psn:
		q["r"] -= 1
		if q["r"] > 0:
			left.append(q)
	p_psn = left
	_update_p_debuffs()
	_refresh()
	await get_tree().create_timer(0.6).timeout
	if hp <= 0 and not _last_stand():
		say = "Rowan gục vì độc."
		lost = true
		intent.text = ""
		_show_intent([])


## Rebuild the debuff row under the foe bars. `fresh` = index of a layer that was just added
## (it pops in with a scale and a flash). Bars slide up while any debuff shows.
func _update_debuffs(fresh := -1) -> void:
	var psn: Array = f.get("psn", [])
	var stun: bool = f.get("stun", false)
	_debuff_row(debuffs, psn, fresh, 64.0, 1.0, stun)
	_foe_stars = _sync_stars(_foe_stars, stun, _foe_head(), 56.0, Vector2(92, 22), foe)
	var y := 0.0 if psn.size() > 0 or stun else BARS_DROP
	if not is_equal_approx(foe_bars.position.y, y):
		create_tween().tween_property(foe_bars, "position:y", y, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Bảo's poison row on the gold divider above his bars.
func _update_p_debuffs(fresh := -1) -> void:
	_debuff_row(p_debuffs, p_psn, fresh, 64.0, 1.0, p_stun)
	_p_stars = _sync_stars(_p_stars, p_stun, P_STUN_AT, 40.0, Vector2(70, 17), dice_frame)


## Stun on / off for the foe and for Bảo: state, status icon (pops in) and the stars.
func set_foe_stun(on: bool) -> void:
	if f.get("stun", false) == on:
		return
	f["stun"] = on
	_update_debuffs(f["psn"].size() if on else -1)
	_refresh()


func set_player_stun(on: bool) -> void:
	if p_stun == on:
		return
	p_stun = on
	_update_p_debuffs(p_psn.size() if on else -1)
	if on:
		shake(4.0)


## Stars ring `cur` shown when `on` (made at `at`), gone when not. Returns the ring now in use.
## The ring goes in the draw order right after `after` (the foe / the dice frame), so the tray,
## the dice review and popups opened later all cover it.
func _sync_stars(cur: Node2D, on: bool, at: Vector2, sz: float, rad: Vector2, after: Node) -> Node2D:
	if on and not is_instance_valid(cur):
		cur = StunStars.new()
		cur.size = sz
		cur.radius = rad
		cur.position = at
		add_child(cur)
		move_child(cur, after.get_index() + 1)
		cur.start()
	elif not on and is_instance_valid(cur):
		cur.stop()
		cur = null
	return cur


## Top middle of the foe's drawing (rig pieces or line art), where the stun stars circle.
func _foe_head() -> Vector2:
	var top := INF
	for s in foe.find_children("*", "Sprite2D", true, false):
		if not s.visible or s.texture == null:
			continue
		var r: Rect2 = s.get_rect()
		var xf: Transform2D = s.get_global_transform()
		for c in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
			top = minf(top, (xf * c).y)
	if top == INF:
		return foe.global_position + Vector2(0, -470)
	return Vector2(foe.global_position.x, top + STUN_HEAD_DY)


## Icons (drop + turns left) for each poison layer in `psn`, then the stun icon if `stun`,
## centred on `row`. `fresh` = index of an icon just added: it pops in with a scale and a flash.
func _debuff_row(row: Node2D, psn: Array, fresh: int, gap: float, sc: float, stun := false) -> void:
	var count := psn.size() + (1 if stun else 0)
	while row.get_child_count() > count:
		var old := row.get_child(row.get_child_count() - 1)
		row.remove_child(old)
		old.queue_free()
	for i in count:
		var node: Node2D
		if i < row.get_child_count():
			node = row.get_child(i)
		else:
			node = _debuff_icon()
			node.scale = Vector2(sc, sc)
			row.add_child(node)
		var is_stun := i >= psn.size()
		var spr: Sprite2D = node.get_node("S")
		spr.texture = ICON_STUN if is_stun else ICON_POISON
		spr.scale = Vector2.ONE * (STUN_ICON / ICON_STUN.get_height() if is_stun else 0.72)
		node.get_node("N").text = "" if is_stun else str(psn[i]["r"])
		node.position = Vector2((i - (count - 1) / 2.0) * gap, 0)
		if i == fresh:
			node.scale = Vector2(0.2, 0.2) * sc
			node.modulate = Color(3, 3, 3)
			var tw := create_tween()
			tw.tween_property(node, "scale", Vector2(1.35, 1.35) * sc, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(node, "modulate", Color.WHITE, 0.35)
			tw.tween_property(node, "scale", Vector2(sc, sc), 0.12)
			ring(row.position + node.position, Color("fff27b") if is_stun else Color("d2ff7b"))


func _debuff_icon() -> Node2D:
	var n := Node2D.new()
	var s := Sprite2D.new()
	s.name = "S"
	s.texture = ICON_POISON
	s.scale = Vector2(0.72, 0.72)
	n.add_child(s)
	var lb := Label.new()
	lb.name = "N"
	lb.add_theme_font_override("font", FONT)
	lb.add_theme_font_size_override("font_size", 30)
	lb.add_theme_color_override("font_color", Color("d2ff7b"))
	lb.add_theme_color_override("font_outline_color", Color(0.05, 0.12, 0.05))
	lb.add_theme_constant_override("outline_size", 8)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.size = Vector2(60, 50)
	lb.position = Vector2(-33, -20)
	n.add_child(lb)
	return n


## Build the foe for Data.route[step]: stats from Data.FOES, scaled from zone 2 on like the HTML game.
## Tests: foe HP for the next fights (0: as usual).
var test_foe_hp := 0

func _setup_foe() -> void:
	var key: String = Data.route[step]["k"]
	var d: Dictionary = Data.FOES[key]
	var sc := 1.0 if step < 5 else 1.0 + step * 0.045
	var plus := 0 if step < 5 else int(step / 6.0)
	var mp := func(x: Array) -> Array:
		# raw: 1 keeps the moves as written (the first foe uses magic from the start).
		var y: Array = x.duplicate() if d.get("raw", 0) else _simple_move(x)
		if y[0] in ["atk", "multi", "magic"]:
			y[1] += plus
		return y
	var hpv := TEST_FOE_HP if TEST_FOE_HP > 0 else int(round(d["hp"] * sc))
	if test_foe_hp > 0:
		hpv = test_foe_hp
	f = {
		"key": key, "n": d["n"], "a": d["a"], "t": d["t"], "hp": hpv, "max": hpv,
		"block": int(round(d.get("block", 0) * sc)), "buff": d.get("buff", 0), "i": 0,
		"p": d["p"].map(mp), "p2": d["p2"].map(mp) if d.has("p2") else [],
		"bars": d.get("bars", 1), "bar": 1, "steal": d.get("steal", 0), "stolen": 0,
		"psn": [], "q": d.get("q", ""), "q2": d.get("q2", ""),
	}
	turns = 0
	block = 0
	won = false
	lost = false
	foe_name.visible = false
	_update_debuffs()
	Progress.record("seen", key)
	if not duel:
		Progress.record("best", step)
	# Swap the foe node, keeping its place in the draw order.
	var idx := foe.get_index()
	var pos := foe.position
	var scl := foe.scale
	foe.queue_free()
	if FOE_RIGS.has(f["a"]):
		foe = FOE_RIGS[f["a"]].instantiate()
	else:
		foe = FoeArt.new()
		foe.art = f["a"]
	foe.position = pos
	foe.scale = scl
	add_child(foe)
	move_child(foe, idx)
	say = "%s xuất hiện!" % f["n"]


## Foe moves wait for what the player has opened (same as simpleMove in the HTML game).
func _simple_move(x: Array) -> Array:
	var t: String = x[0]
	if t == "mres": return ["def", x[1]]
	if t == "magic" and tier < 1: return ["atk", x[1]]
	if t == "multi" and tier < 2: return ["atk", x[1] * x[2]]
	if t == "buff" and tier < 2: return ["def", x[1] * 2]
	if t == "curse" and tier < 3: return ["atk", 4 + 2 * x[1]]
	if t in ["jam", "tilt", "lock", "strip", "rob", "heal"] and tier < 2: return ["atk", 8]
	return x.duplicate()


func _enrage() -> int:
	return 1 if turns <= ENRAGE_T else int(pow(2, turns - ENRAGE_T))


func _refresh(animate := true) -> void:
	hp_bar.set_values(hp, hp_max, animate)
	# Shield bars read "giáp/máu tối đa" like the mockup.
	shield_bar.set_values(block, maxi(block, hp_max), animate)
	foe_bar.set_values(maxi(f["hp"], 0), f["max"], animate)
	foe_shield.set_values(f["block"], maxi(f["block"], f["max"]), animate)
	gold_lbl.text = str(gold - _gold_flying)
	$GemBar/Gems.text = str(gems - _gems_flying)
	if won or lost:
		intent.text = ""
		_show_intent([])
	elif f.get("stun", false):
		intent.text = "Stunned!\nloses turn"
		_show_intent([])
	else:
		intent.text = ""
		_show_intent(_move_parts(f["p"][f["i"]]))


## Next move drawn like the demo: one icon per part with its amount under it ("3x12" for a
## multi-hit), damage in red. Parts: [icon texture or null, amount text, colour, word if no icon].
var _intent_key := ""

func _move_parts(m: Array) -> Array:
	var v: int = m[1] + f["buff"] if m.size() > 1 else 0
	var red := Color("ff5a5a")
	match m[0]:
		"atk": return [[Dice3D.face_icon("kiem"), str(v), red, ""]]
		"multi": return [[Dice3D.face_icon("kiem"), "%dx%d" % [m[2], v], red, ""]]
		"magic": return [[Dice3D.face_icon("phep"), str(v), red, ""]]
		"def": return [[Dice3D.face_icon("khien"), str(m[1]), Color("bfe3ff"), ""]]
		"buff": return [[null, "+%d" % m[1], Color("ffb04a"), "RAGE"]]
		"rob": return [[Dice3D.face_icon("xu"), "-%d" % m[1], Color("ffd665"), ""]]
		"heal": return [[Dice3D.face_icon("hoi"), "+%d" % m[1], Color("6bff6b"), ""]]
	return [[null, "", Color.WHITE, _move_text(m)]]


func _show_intent(parts: Array) -> void:
	var key := str(parts)
	if key == _intent_key:
		return
	_intent_key = key
	for c in intent_box.get_children():
		c.queue_free()
	var w := 206.0 / maxi(parts.size(), 1)
	for n in parts.size():
		var p: Array = parts[n]
		var cx := w * (n + 0.5) - 103.0  # box origin is the frame's centre line, so the pop scales from the middle
		if p[0]:
			var ic := Sprite2D.new()
			ic.texture = p[0]
			ic.scale = Vector2.ONE * (80.0 if parts.size() == 1 else 64.0) / maxf(p[0].get_width(), p[0].get_height())
			ic.position = Vector2(cx, 32)
			intent_box.add_child(ic)
		elif p[3] != "":
			var wl := Label.new()
			wl.text = p[3]
			wl.position = Vector2(cx - w / 2, 8)
			wl.size = Vector2(w, 52)
			wl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			wl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			wl.add_theme_font_override("font", FONT)
			wl.add_theme_font_size_override("font_size", 26 if p[1] != "" else 22)
			wl.add_theme_color_override("font_color", Color.WHITE)
			wl.add_theme_color_override("font_outline_color", Color.BLACK)
			wl.add_theme_constant_override("outline_size", 8)
			wl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			intent_box.add_child(wl)
		if p[1] != "":
			var l := Label.new()
			l.text = p[1]
			l.position = Vector2(cx - w / 2, 64)
			l.size = Vector2(w, 46)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.add_theme_font_override("font", FONT)
			l.add_theme_font_size_override("font_size", 38 if parts.size() == 1 else 30)
			l.add_theme_color_override("font_color", p[2])
			l.add_theme_color_override("font_outline_color", Color.BLACK)
			l.add_theme_constant_override("outline_size", 10)
			intent_box.add_child(l)
	intent_box.scale = Vector2(0.8, 0.8)
	create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).tween_property(intent_box, "scale", Vector2.ONE, 0.2)


func _move_text(m: Array) -> String:
	var v: int = m[1] + f["buff"] if m.size() > 1 else 0
	match m[0]:
		"atk": return "Attack %d" % v
		"multi": return "Attack %d×%d" % [v, m[2]]
		"magic": return "Magic %d\n(pierce)" % v
		"def": return "Block %d" % m[1]
		"buff": return "+%d" % m[1]
		"rob": return "Steal %d gold" % m[1]
		"heal": return "Heal %d" % m[1]
	return m[0]


## The dice frame opens the "your dice" review screen (not during a roll).
func _on_dice_frame() -> void:
	if busy:
		return
	open_review()


func _on_roll() -> void:
	if busy or review.visible:
		return
	if won and step < Data.route.size() - 1:
		_open_shop()
		return
	if won or lost:
		_next_fight()
		return
	roll()


## After a win go to the next foe (HP and gold carry over, like a run); after a loss or the last foe, start over.
## With the map on, starting over shows a fresh map of zone 1 instead of the first foe.
func _next_fight() -> void:
	if lost or step >= Data.route.size() - 1:
		step = 0
		tier = 0
		zone = 0
		zone_fights = 0
		hp_max = base_hp()
		hp = hp_max
		gold = 15
		_gold_flying = 0
		_gems_flying = 0
		lv = {}
		pending = {}
		relics = []
		_show_relics()
		fresh = []
		_reset_dice()
		Progress.record("run")
		won = false
		lost = false  # the new run may save again
		if use_map:
			_clear_win_panel()
			_go_map(true)
			return
	else:
		step += 1
		_sync_dice()
	_begin_fight()


func _begin_fight() -> void:
	btn.visible = false
	_clear_win_panel()
	p_psn = []
	p_stun = false
	_update_p_debuffs()
	_setup_foe()
	if has_relic("nonla"):
		block = Relics.VAL["nonla"]
	_refresh(false)
	await _intro()
	if await _relics_open():
		return
	if await _use_pending():
		return
	player_turn()


## Shop between fights (shop.gd). NEXT FIGHT there goes back to the map (or the next foe without it).
func _open_shop() -> void:
	await _run_shop()
	if use_map:
		_after_shop()
	else:
		_next_fight()


func _run_shop() -> void:
	busy = true
	btn.visible = false
	var s := Shop.new()
	add_child(s)
	s.open(self)
	# The victory layer sits above everything; the shop now covers the arena.
	_clear_win_panel()
	await s.done
	busy = false


# ---------- NPCs (npc.gd, on the shop screen) ----------

const Npc := preload("res://scripts/npc.gd")
## What an Event node on the map can be (the Forge node is always the Blacksmith).
const EVENTS := ["shop", "story", "doctor", "weapons", "scammer", "devil", "mystery"]
## The Devil's fight is on: no rewards or unlocks, a loss is not the end of the run.
var duel := false
var _duel_die: Array = []
var _duel_hp := 0


## Open NPC `kind` ("shop" is the normal shop) and wait for LEAVE. Returns the NPC's result.
func _run_npc(kind: String, opts := {}) -> Dictionary:
	if kind == "shop":
		await _run_shop()
		return {}
	busy = true
	btn.visible = false
	var s := Npc.new()
	add_child(s)
	s.open_npc(self, kind, opts)
	_clear_win_panel()
	await s.done
	busy = false
	_refresh(false)
	return s.result


## Fight for the Devil's die against this zone's elite (or its strongest normal foe).
func _start_duel(die: Array) -> void:
	duel = true
	_duel_die = die
	_duel_hp = hp
	if map:
		_show_map(false)
	step = _zone_step(zone, 0)
	for i in Data.route.size():
		if Data.route[i]["zone"] == zone and Data.KIND_OF[Data.FOES[Data.route[i]["k"]]["t"]] == "elite":
			step = i
	_sync_dice()
	_begin_fight()


## The Devil's fight is over: a loss gives back the HP Bảo had before it (the bad die is the price).
## The Devil comes back to hand over the die, then the map.
func _duel_end(win: bool) -> void:
	duel = false
	Progress.record("devil", win)
	if not win:
		hp = maxi(_duel_hp, 1)
		lost = false
		p_psn = []
		set_player_stun(false)
		_update_p_debuffs()
	won = true  # the arena is idle until the next fight
	_refresh(false)
	await _run_npc("devil", {"after": "won" if win else "lost", "die": _duel_die})
	if use_map:
		_go_map()
	else:
		_next_fight()


## Demo buttons (right column): open an NPC over the fight, then go back to it.
func _demo_npc(kind: String) -> void:
	if busy or _screen_up:
		return
	var roll_shown := btn.visible
	var res: Dictionary = await _run_npc(kind)
	if res.get("duel", false):
		_start_duel(res["die"])
	elif roll_shown and not (won or lost):
		show_roll_button()


# ---------- Map between fights (map.gd in its own SubViewport, so its camera and layers stay apart) ----------

const MapScene := preload("res://scenes/map.tscn")
const MapScript := preload("res://scripts/map.gd")
const REST_HEAL := 0.3   ## Rest node heals this share of max HP
var use_map := false
var map_layer: CanvasLayer
var map_vp: SubViewport
var map: Node2D = null
## Zone of the current map, and fight nodes taken on it (picks the zone's foes in order; the boss node takes the boss).
var zone := 0
var zone_fights := 0


func _build_map_layer() -> void:
	map_layer = CanvasLayer.new()
	map_layer.layer = 15   # over the arena, under the shop (20)
	map_layer.visible = false
	add_child(map_layer)
	var box := SubViewportContainer.new()
	box.stretch = true
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_layer.add_child(box)
	map_vp = SubViewport.new()
	map_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	box.add_child(map_vp)


func _new_map(seed_v := -1) -> void:
	if map:
		map_vp.remove_child(map)
		map.queue_free()
	map = MapScene.instantiate()
	map.embedded = true
	map.forced_seed = seed_v
	map.zone_title = "ẢI %d · %s" % [zone + 1, String(Data.ZONES[zone]["n"]).to_upper()]
	map_vp.add_child(map)


func _show_map(on: bool) -> void:
	map_layer.visible = on
	map_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	map.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED


## Route index of the n-th foe of a zone (n past the zone's normal foes stays on the last one; -1 = boss).
func _zone_step(z: int, n: int) -> int:
	var ids: Array = []
	for i in Data.route.size():
		if Data.route[i]["zone"] == z:
			ids.append(i)
	return ids[-1] if n < 0 else ids[mini(n, ids.size() - 2)]


## Show the map; Rest heals, Event / Forge open the shop, Fight / Boss start that fight.
## resume_t / resume_kind: coming back from a save made right after a pick (that node runs again).
func _go_map(fresh_map := false, resume_t := -1, resume_kind := "") -> void:
	busy = true
	btn.visible = false
	if fresh_map or map == null:
		_new_map()
	_show_map(true)
	map.resume()
	var t: int
	while true:
		var kind := ""
		if resume_t >= 0:
			t = resume_t
			kind = resume_kind
			resume_t = -1
			map.waiting = true
		else:
			_save("map")
			t = await map.picked
			if t == MapScript.T.EVENT:
				kind = EVENTS.pick_random()
			_save("node", {"node": t, "kind": kind})
		if t == MapScript.T.REST:
			var n := mini(maxi(1, int(hp_max * REST_HEAL)), hp_max - hp)
			hp += n
			_refresh(false)
			map.show_toast("Nghỉ ngơi: +%d máu (%d/%d)" % [n, hp, hp_max])
			await get_tree().create_timer(1.2).timeout
			map.resume()
		elif t == MapScript.T.EVENT or t == MapScript.T.FORGE:
			_show_map(false)
			if kind == "":
				kind = "smith" if t == MapScript.T.FORGE else EVENTS.pick_random()
			var res: Dictionary = await _run_npc(kind)
			if res.get("duel", false):
				busy = false
				_start_duel(res["die"])
				return
			_show_map(true)
			map.resume()
		else:
			break
	_show_map(false)
	busy = false
	var boss := t == MapScript.T.BOSS
	step = _zone_step(zone, -1 if boss else zone_fights)
	if not boss:
		zone_fights += 1
	_sync_dice()
	_begin_fight()


## Shop closed after a win: back to the same map, or a new map after the zone boss.
func _after_shop() -> void:
	if step == _zone_step(zone, -1) and zone + 1 < Data.ZONES.size():
		zone += 1
		zone_fights = 0
		_go_map(true)
	else:
		_go_map()


## Save test (-- --autotest=<dir> --savetest --stage=X), one Godot run per stage, in this order:
##   quit_rolling     new run, wait for Roll, press it, quit while the dice fly
##   continue         CONTINUE: same turn, Roll is up again (nothing lost, nothing seen)
##   quit_rolled      press Roll, quit as soon as the dice stop
##   continue_rolled  CONTINUE: that roll is lost, the foe acts, Roll comes back
##   die           CONTINUE, HP 1 and a 99 hit from the foe: the save is gone as soon as Bảo falls
##   after_death   the menu has PLAY only
func _save_test() -> void:
	DirAccess.make_dir_recursive_absolute(shot_dir)
	var stage := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--stage="):
			stage = a.get_slice("=", 1)
	var phase := func() -> String: return String(RunSave.read().get("phase", "none"))
	if stage == "quit_rolling":
		RunSave.clear()
	_open_main_menu()
	await get_tree().create_timer(0.8).timeout
	_snap("save_%s_menu" % stage)
	print("[save] %s: save %s, has_run %s" % [stage, phase.call(), main_menu.has_run])
	if stage == "after_death":
		get_tree().quit()
		return
	main_menu.pick("play")
	if stage == "map_quit":
		# Map on (--maptest): wait for the map, walk to a fight node.
		while map == null or not map_layer.visible or map.intro_t >= 0.0:
			await get_tree().process_frame
		await get_tree().create_timer(0.3).timeout
		var pick: int = map.nodes[map.current]["next"][0]
		for id in map.nodes[map.current]["next"]:
			if map.nodes[id]["type"] == MapScript.T.FIGHT:
				pick = id
		print("[save] map: walk to node ", pick, " type ", map.nodes[pick]["type"])
		map._travel(pick)
	if stage == "continue_rolled":
		await get_tree().create_timer(0.6).timeout
		_snap("save_continue_lost_roll")
	while busy or not btn.visible:
		await get_tree().process_frame
	await get_tree().create_timer(0.3).timeout
	_snap("save_%s_turn" % stage)
	print("[save] %s: Roll up, save %s, turn %d, hp %d/%d, foe %d/%d" % [stage, phase.call(), turns, hp, hp_max, f["hp"], f["max"]])
	if stage == "map_quit":
		print("[save] map node ", map.current, " visited ", map.visited.keys())
		get_tree().quit()
	elif stage == "map_continue":
		print("[save] map back: node ", map.current, " visited ", map.visited.keys(), " seed ", map.seed_used)
		won = true
		_after_shop()
		while not map_layer.visible:
			await get_tree().process_frame
		while map.intro_t >= 0.0:
			await get_tree().process_frame
		await get_tree().create_timer(0.8).timeout
		_snap("save_map_back")
		print("[save] after the fight: save ", phase.call())
		get_tree().quit()
	elif stage == "quit_rolling":
		roll()
		await get_tree().create_timer(0.6).timeout
		_snap("save_quit_rolling_dice")
		print("[save] dice in the air, save ", phase.call())
		get_tree().quit()
	elif stage == "quit_rolled":
		roll()
		while phase.call() != "rolled":
			await get_tree().process_frame
		_snap("save_quit_rolled_dice")
		print("[save] dice stopped, save ", phase.call())
		get_tree().quit()
	elif stage == "die":
		hp = 1
		block = 0
		f["p"] = [["atk", 99]]
		f["p2"] = []
		f["i"] = 0
		f["hp"] = f["max"] * 20  # Bảo can't win this turn
		_refresh(false)
		roll()
		while not lost:
			await get_tree().process_frame
		print("[save] Bảo fell: save exists ", RunSave.exists())
		await get_tree().create_timer(1.5).timeout
		_snap("save_die_dead")
		get_tree().quit()


## Main menu test (-- --autotest=<dir> --mainmenutest): title screen, Settings (change a few
## options, then put the saved ones back), Progress, PLAY into the first fight, back to the menu
## from the fight menu (CONTINUE / NEW GAME), NEW GAME asks then restarts.
func _main_menu_test() -> void:
	DirAccess.make_dir_recursive_absolute(shot_dir)
	var keep := {}
	for k in Settings.OPTS:
		keep[k] = Settings.opt(k)
	_open_main_menu()
	await get_tree().create_timer(1.0).timeout
	_snap("mm_0_title")
	get_tree().call_group("crt", "set_on", not get_tree().get_first_node_in_group("crt").visible)
	await get_tree().create_timer(0.2).timeout
	_snap("mm_0_title_crt_flipped")
	get_tree().call_group("crt", "set_on", "--crt" in OS.get_cmdline_user_args())
	main_menu.pick("settings")
	await get_tree().create_timer(0.5).timeout
	_snap("mm_1_settings")
	settings_ui.set_option("music", 0.35)
	settings_ui.set_option("speed", 2.0)
	settings_ui.set_option("shake", false)
	await get_tree().create_timer(0.5).timeout
	_snap("mm_2_settings_changed")
	print("[mainmenu] time_scale ", Engine.time_scale, " music db ", AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")))
	for k in keep:
		Settings.save_opt(k, keep[k])
	Engine.time_scale = 1.0
	settings_ui.close()
	await get_tree().create_timer(0.4).timeout
	main_menu.pick("progress")
	await get_tree().create_timer(0.6).timeout
	_snap("mm_3_progress")
	for c in main_menu.root.get_children():
		if c is Progress:
			c.close()
	await get_tree().create_timer(0.4).timeout
	main_menu.pick("play")
	while busy or not btn.visible:
		await get_tree().process_frame
	await get_tree().create_timer(0.3).timeout
	_snap("mm_4_fight")
	_open_menu()
	await get_tree().create_timer(0.4).timeout
	pause_ui.pick(4)
	await get_tree().create_timer(1.0).timeout
	_snap("mm_5_continue")
	main_menu.pick("new_game")
	await get_tree().create_timer(0.3).timeout
	_snap("mm_6_newgame_ask")
	main_menu.pick("new_game")
	while busy or not btn.visible:
		await get_tree().process_frame
	await get_tree().create_timer(0.3).timeout
	_snap("mm_7_new_run")
	print("[mainmenu] after new game: step %d, hp %d/%d, menu %s" % [step, hp, hp_max, main_menu])
	get_tree().quit()


## Map test (-- --autotest=<dir> --maptest): map at start, pick a fight, win it, shop, map again.
func _map_test() -> void:
	DirAccess.make_dir_recursive_absolute(shot_dir)
	_go_map(true)
	while map.intro_t >= 0.0 or not map_layer.visible:
		await get_tree().process_frame
	await get_tree().create_timer(0.4).timeout
	await _snap("map_0_start")
	for r in 2:
		var pick: int = -1
		for id in map.nodes[map.current]["next"]:
			if map.nodes[id]["type"] in [MapScript.T.FIGHT, MapScript.T.BOSS]:
				pick = id
		if pick < 0:
			pick = map.nodes[map.current]["next"][0]
		print("map pick type ", map.nodes[pick]["type"])
		map._travel(pick)
		while map_layer.visible:
			await get_tree().process_frame
		await get_tree().create_timer(0.8).timeout
		await _snap("map_%d_fight" % r)
		print("fight step ", step, " ", f["n"])
		await get_tree().create_timer(2.5).timeout
		# Win at once, skip the shop, back to the map.
		won = true
		_after_shop()
		while not map_layer.visible:
			await get_tree().process_frame
		await get_tree().create_timer(0.6).timeout
		await _snap("map_%d_back" % (r + 1))
	get_tree().quit()


## Value of a face with its Forge level and permanent upgrade (Lightning is a factor, Stun a percent).
func face_val(k: String) -> float:
	return (Data.FACES[k]["v"] + lv.get(k, 0) * Data.FACES[k]["up"] + relic_add(k)) * fx_mult(k)


# ---------- permanent upgrades (upgrades.gd, kept in user://meta.cfg) ----------

const Upgrades := preload("res://scripts/upgrades.gd")
## Permanent upgrade levels by META id (hp, phys, pierce, heal, discount, reroll, gold...).
var meta_lv := {}
## Gems spent on upgrades (for the full refund).
var meta_spent := 0

func mlv(id: String) -> int:
	return int(meta_lv.get(id, 0))


## Upgrade factor for a face or shop item (fxMult in the HTML game).
func fx_mult(k: String) -> float:
	match k:
		"kiem", "hut", "sung", "na", "rua", "daodoc", "bua", "bien", "chuy": return 1.0 + 0.1 * mlv("phys")
		"phep", "doc", "gay", "ran", "xit", "dua", "chieng": return 1.0 + 0.1 * mlv("pierce")
		"hoi", "porridge": return 1.0 + 0.15 * mlv("heal")
		"xu", "reward": return 1.0 + 0.15 * mlv("gold")
	return 1.0


func boosted(k: String, n: int) -> int:
	return int(round(n * fx_mult(k)))


## Shop price after the Shop discount upgrade.
func price(base: int) -> int:
	return maxi(1, int(round(base * (1.0 - 0.08 * mlv("discount")))))


func base_hp() -> int:
	return 50 + 10 * mlv("hp")


## Vận may (finalFaces in the HTML): a roll with no set may, with 8% per level, be turned into a
## triple of a face kind carved on at least 3 dice. The dice that need it roll over to that face.
func _luck_turn() -> void:
	var ds: Array = tray3d.dice
	var tops: Array = ds.map(func(d): return d.top_face())
	var cnt := {}
	for k in tops:
		if _combo(k):
			cnt[k] = cnt.get(k, 0) + 1
	for k in cnt:
		if cnt[k] >= 3:
			return
	if randf() >= 0.08 * mlv("luck"):
		return
	var kinds := []
	for d in ds:
		for k in d.faces:
			if _combo(k) and not k in kinds and ds.filter(func(x): return k in x.faces).size() >= 3:
				kinds.append(k)
	if kinds.is_empty():
		return
	var best := 0
	for k in kinds:
		best = maxi(best, cnt.get(k, 0))
	var pick: String = kinds.filter(func(x): return cnt.get(x, 0) == best).pick_random()
	var need: int = 3 - cnt.get(pick, 0)
	var idx := range(ds.size()).filter(func(i): return tops[i] != pick and pick in ds[i].faces)
	idx.shuffle()
	say = "Vận may! Bộ ba %s" % Data.FACES[pick]["n"]
	for i in idx.slice(0, need):
		var d: Die3D = ds[i]
		var slots := range(6).filter(func(j): return d.faces[j] == pick)
		d.glow(true)
		await tray3d.turn_up(d, slots.pick_random())
	if shot_dir != "":
		print("[luck] turned a triple of ", pick)
	await get_tree().create_timer(0.3).timeout


func save_meta() -> void:
	if shot_dir != "":
		return  # autotests don't touch the real save
	Upgrades.save_meta(gems, meta_lv, meta_spent)


## The shop's ENCHANT view changed gems / upgrade levels (hp_lv_before = Max HP level before it).
## Save, and let Max HP count for the run in progress too (it comes off again on a refund).
## Extra Die counts from the next foe (_sync_dice when the fight starts).
func meta_changed(hp_lv_before: int) -> void:
	save_meta()
	var d := 10 * (mlv("hp") - hp_lv_before)
	if d != 0:
		hp_max += d
		hp = clampi(hp + d, 1, hp_max)
		bar_text(hp_bar, "%+d" % d, Color("7bffa0") if d > 0 else Color("ff6b5a"))
	_refresh()


## Bảo's starting dice (3, plus Thêm xúc xắc), put on the tray dice.
func _reset_dice() -> void:
	n_extra = 0
	tray3d.set_count(3 + mlv("dice"))
	dice_faces = []
	for i in tray3d.dice.size():
		dice_faces.append(Dice3D.DEFAULT_FACES.duplicate())
	apply_dice_faces()


## Extra Die bought or refunded in the shop: from the next foe the run has 3 + its level dice.
## New dice come with the starting faces; a refund takes the last dice away.
## Dice given by NPCs (the Devil) stay at the end of the list and are never taken by a refund.
func _sync_dice() -> void:
	var n := 3 + mlv("dice")
	var have := dice_faces.size() - n_extra
	if have == n:
		return
	var extra := dice_faces.slice(have)
	var base := dice_faces.slice(0, have)
	while base.size() < n:
		base.append(Dice3D.DEFAULT_FACES.duplicate())
	base.resize(n)
	dice_faces = base + extra
	tray3d.set_count(dice_faces.size())
	apply_dice_faces()


## Dice from NPCs on top of the 3 + Extra Die ones (kept until the run ends).
var n_extra := 0

func add_die(faces: Array) -> void:
	dice_faces.append(faces.duplicate())
	n_extra += 1
	tray3d.set_count(dice_faces.size())
	apply_dice_faces()


func apply_dice_faces() -> void:
	for i in tray3d.dice.size():
		tray3d.dice[i].set_faces(dice_faces[i])
	# Dice frame (bottom left): how many dice you have.
	$DiceFrame/Count.text = str(tray3d.dice.size())


## Faces the player can buy: the starting three plus every group opened by wins.
func unlocked() -> Array:
	var out := ["kiem", "khien", "xu"]
	for t in tier:
		out.append_array(Data.UNLOCKS[t])
	return out


func bomb_lv() -> int:
	return mini(lv.get("bomb", 0), Data.BOMB_R.size() - 1)


## Short rule text for a face at its current level.
func face_text(k: String) -> String:
	match k:
		"daodoc":
			return "Deal %d damage and %d poison" % [int(round(face_val(k))), knife_poison()]
		"bua":
			return "Deal %d damage, %d%% chance to stun the foe" % [int(round(face_val(k))), hammer_stun()]
	var d: String = Dice3D.FACE_DESC.get(k, "")
	if "%s" not in d:
		return d
	var v := face_val(k)
	return d % (("%.2f" % v).rstrip("0").rstrip(".") if k == "set" else str(int(round(v))))


# ---------- relics (relics.gd): kept for the whole run ----------

## Row of relic icons beside the dice frame, under Bảo's bars; tap one to read it.
const RELIC_ROW := Vector2(236, 1222)
const RELIC_ICON := 46.0
const RELIC_GAP := 8.0
var relic_row: HBoxContainer


func has_relic(k: String) -> bool:
	return k in relics


## Flat bonus a relic gives to face kind k (Whetstone on Swords...).
func relic_add(k: String) -> int:
	var r: String = Relics.FACE_ADD.get(k, "")
	return Relics.VAL[r] if r != "" and has_relic(r) else 0


func add_relic(k: String) -> void:
	if not has_relic(k):
		relics.append(k)
	_show_relics()


func _show_relics() -> void:
	if relic_row == null:
		relic_row = HBoxContainer.new()
		relic_row.position = RELIC_ROW
		relic_row.add_theme_constant_override("separation", int(RELIC_GAP))
		add_child(relic_row)
		move_child(relic_row, review.get_index())  # under the dice review
	for c in relic_row.get_children():
		relic_row.remove_child(c)
		c.queue_free()
	for k in relics:
		var b := TextureButton.new()
		b.texture_normal = Relics.icon(k)
		b.ignore_texture_size = true
		b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		b.custom_minimum_size = Vector2.ONE * RELIC_ICON
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = Relics.RELICS[k]["n"]
		b.pressed.connect(func(): say = "%s: %s" % [Relics.RELICS[k]["vn"], Relics.text(k)])
		relic_row.add_child(b)


## Relic icon k pulses on the row (it just did something).
func _relic_pulse(k: String) -> void:
	var i := relics.find(k)
	if relic_row == null or i < 0 or i >= relic_row.get_child_count():
		return
	var b: Control = relic_row.get_child(i)
	b.pivot_offset = b.size / 2
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(b, "scale", Vector2.ONE * 1.5, 0.12)
	tw.tween_property(b, "scale", Vector2.ONE, 0.25)


## Start of a fight, after the intro: Conical Hat shows its block, the Bronze Drum hits.
## True when the drum already won the fight (like _use_pending).
func _relics_open() -> bool:
	if has_relic("nonla"):
		_relic_pulse("nonla")
		bar_text(shield_bar, "+%d" % Relics.VAL["nonla"], Color("9fd8ff"))
	if not has_relic("trongdong"):
		return false
	busy = true
	await get_tree().create_timer(0.3).timeout
	_relic_pulse("trongdong")
	var n: int = Relics.VAL["trongdong"]
	say = "Trống đồng: %d phép" % n
	await magic_hit(n)
	if f["hp"] <= 0 and f["bar"] < f["bars"]:
		await _next_bar()
	busy = false
	if f["hp"] <= 0:
		hide_banner()
		await _win()
		_after_win.call_deferred()
		return true
	return false


## Silver Bangle: Bảo at 0 HP stays at 1 instead, once; the bangle breaks. True if it saved him.
func _last_stand() -> bool:
	if hp > 0 or not has_relic("vongbac"):
		return false
	_relic_pulse("vongbac")
	hp = Relics.VAL["vongbac"]
	float_text(Vector2(360, 1120), "Silver Bangle breaks!", Color("e9d6ff"), 40)
	say = "Vòng bạc vỡ, Rowan còn %d máu" % hp
	_refresh()
	get_tree().create_timer(0.4).timeout.connect(func():
		relics.erase("vongbac")
		_show_relics())
	return true


## Items bought for this fight fire as it starts, shown like a roll: their icons pop into the row
## one by one, then each pulses and acts in turn. Returns true if they already won the fight.
func _use_pending() -> bool:
	if pending.is_empty():
		return false
	busy = true
	await get_tree().create_timer(0.5).timeout
	var todo := []
	for k in ["sung", "gay", "ran", "na", "rua", "dep", "xit"]:
		for i in pending.get(k, 0):
			todo.append(k)
	pending = {}
	_row_clear()
	var icons := []
	for k in todo:
		var amt := str(boosted(k, 8 if k == "ran" else 20))
		if WEAPON_BASE.has(k):
			amt = "?"  # set by the skill check
		icons.append(_row_add_tex(load("res://assets/icons/items/%s.svg" % Shop.ITEMS[k]["i"]),
			"red", amt, Color("ff4a3a")))
		await get_tree().create_timer(0.25).timeout
	await get_tree().create_timer(0.35).timeout
	if shot_dir != "":
		_snap("items_%d" % step)
	for n in todo.size():
		# Stop once the foe is down for good (a boss first bar falls to its second).
		if f["hp"] <= 0:
			if f["bar"] < f["bars"]:
				await _next_bar()
			else:
				break
		var icon: Node2D = icons[n]
		var base: float = icon.get_meta("base")
		var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		# The acting card comes to the front of the stack and grows a little.
		var z := icon.z_index
		icon.z_index = 100
		tw.tween_property(icon, "scale", Vector2.ONE * base * 1.3, 0.1)
		tw.tween_property(icon, "scale", Vector2.ONE * base * 1.15, 0.15)
		# Weapons Master's weapons: skill check first, its multiplier scales the hit.
		var wm := 1.0
		var wk: String = todo[n]
		if WEAPON_BASE.has(wk):
			var sc := SkillCheck.new()
			add_child(sc)
			if shot_dir != "":
				# Test: stop at a different time for each weapon, snapshot the bar.
				sc.auto_stop = 0.5 + n * 0.37
				get_tree().create_timer(0.35).timeout.connect(_snap.bind("check_%s" % wk))
				get_tree().create_timer(sc.auto_stop + 0.3).timeout.connect(_snap.bind("check_%s_hit" % wk))
			var it: Dictionary = Shop.ITEMS[wk]
			var r: Dictionary = await sc.play(it["n"], load("res://assets/icons/items/%s.svg" % it["i"]), it["d"])
			wm = r["m"]
			var a := _weapon_amt(wk, wm)
			_card_fill(icon, load("res://assets/icons/items/%s.svg" % it["i"]), "red",
				"%dx3" % a if wk == "na" else str(a), Color("ff4a3a"))
			float_text(icon.position + Vector2(0, -90), r["t"], r["col"], 40)
			await get_tree().create_timer(0.25).timeout
		match todo[n]:
			"sung":
				say = "Gun: %d damage" % boosted("sung", 20)
				await strike(boosted("sung", 20))
			"gay":
				say = "Green Staff: %d magic damage" % boosted("gay", 20)
				await magic_hit(boosted("gay", 20))
			"ran":
				say = "Snake: %d poison" % boosted("ran", 8)
				add_poison(boosted("ran", 8))
				await get_tree().create_timer(0.4).timeout
			"na":
				say = "Slingshot: 3 x %d" % _weapon_amt("na", wm)
				for shot in 3:
					if f["hp"] <= 0:
						break
					await strike(_weapon_amt("na", wm))
					await get_tree().create_timer(0.15).timeout
			"rua":
				say = "Machete: %d damage" % _weapon_amt("rua", wm)
				await strike(_weapon_amt("rua", wm))
			"dep":
				say = "Flip-flop: %d damage" % _weapon_amt("dep", wm)
				await strike(_weapon_amt("dep", wm))
				# A good throw or better also stuns.
				if wm >= 1.0:
					say += ", %s is stunned" % f["n"]
					set_foe_stun(true)
					float_text(foe.global_position + Vector2(0, -470), "Stunned!", Color("fff27b"), 48)
				await get_tree().create_timer(0.4).timeout
			"xit":
				say = "Bug Spray: %d poison" % _weapon_amt("xit", wm)
				add_poison(_weapon_amt("xit", wm))
				await get_tree().create_timer(0.4).timeout
		_refresh()
		await get_tree().create_timer(0.3).timeout
		create_tween().tween_property(icon, "modulate", Color(1, 1, 1, 0.35), 0.15)
		icon.scale = Vector2.ONE * base
		icon.z_index = z
	await get_tree().create_timer(0.3).timeout
	var fade := create_tween()
	fade.tween_property(face_row, "modulate:a", 0.0, 0.2)
	await fade.finished
	_row_clear()
	face_row.modulate.a = 1.0
	if f["hp"] <= 0 and f["bar"] < f["bars"]:
		await _next_bar()
	busy = false
	if f["hp"] <= 0:
		hide_banner()
		await _win()
		_after_win.call_deferred()
		return true
	return false


## Weapons Master's weapons: amount at a GOOD hit (Slingshot: per shot, Flip-flop: damage, Bug
## Spray: poison). The skill check (skill_check.gd) scales it from ×0.2 (graze) to ×4 (critical).
const SkillCheck := preload("res://scripts/skill_check.gd")
const WEAPON_BASE := {"na": 6, "rua": 30, "dep": 8, "xit": 12}

func _weapon_amt(k: String, m: float) -> int:
	return maxi(1, int(round(boosted(k, WEAPON_BASE[k]) * m)))


## Gieo button: shown on the player's turn, gone as soon as the roll starts.
func show_roll_button(text := "Roll") -> void:
	for c in strip.get_children():
		c.queue_free()
	btn_lbl.text = text.to_upper()
	btn.visible = true
	if text == "Roll" and not (won or lost):
		_save("turn")
	btn.scale = Vector2(0.6, 0.6)
	btn.modulate.a = 0.0
	var tw := create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(btn, "scale", Vector2.ONE, 0.25)
	tw.tween_property(btn, "modulate:a", 1.0, 0.15)


func open_tray() -> void:
	tray_layer.visible = true
	tray_layer.modulate.a = 0.0
	tray.pivot_offset = tray.size / 2.0
	tray.scale = Vector2(0.92, 0.92)
	var tw := create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(tray_layer, "modulate:a", 1.0, 0.18)
	tw.tween_property(tray, "scale", Vector2.ONE, 0.25)
	await tw.finished


func close_tray() -> void:
	if not tray_layer.visible:
		return
	var tw := create_tween()
	tw.tween_property(tray_layer, "modulate:a", 0.0, 0.18)
	await tw.finished
	tray_layer.visible = false


# ---------- row of fired faces above the tray ----------

func _row_clear() -> void:
	for n in _row_items:
		n.queue_free()
	_row_items = []


## A counted face drops in as a card at the right end of the row; earlier cards slide left so the row
## stays centred. Too many to fit: the cards squeeze together and overlap, earlier ones on top.
## m is the set multiplier, used for the amount printed on the card.
## Faces that deal damage get the red card; Heal gets the green one; everything else grey.
const DAMAGE_FACES := ["kiem", "phep", "hut", "doc", "daodoc", "bua", "dua", "bien", "chieng", "chuy"]


func _row_add(face: String, m := 1.0) -> Node2D:
	var frame := "red" if face in DAMAGE_FACES else ("green" if face == "hoi" else "grey")
	# The card shows the result: three Coins read 2 - 2 - 6.
	var num := _card_num(face, m)
	var card := _row_add_tex(Dice3D.face_icon(face), frame, num[0], num[1])
	if Dice3D.is_cursed(face):
		card.modulate = Color(1.0, 0.55, 0.85)
	if m > 1.0:
		_card_glow(card)
	return card


const CARD_GLOW := Color(1.0, 0.8, 0.3)
static var _glow_tex: GradientTexture2D

## The card that gets the set multiplier lights up: it flashes as it pops in, a gold ring bursts
## out, and a soft gold glow keeps breathing around it while it sits in the row.
func _card_glow(card: Node2D) -> void:
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	# Soft gold halo behind the card, spreading well past it.
	if _glow_tex == null:
		var gr := Gradient.new()
		gr.set_color(0, Color(1, 1, 1, 1))
		gr.set_color(1, Color(1, 1, 1, 0))
		gr.add_point(0.5, Color(1, 1, 1, 0.45))
		_glow_tex = GradientTexture2D.new()
		_glow_tex.gradient = gr
		_glow_tex.fill = GradientTexture2D.FILL_RADIAL
		_glow_tex.fill_from = Vector2(0.5, 0.5)
		_glow_tex.fill_to = Vector2(0.5, 0.0)
		_glow_tex.width = 128
		_glow_tex.height = 128
	var halo := Sprite2D.new()
	halo.texture = _glow_tex
	halo.material = add
	halo.scale = CARD * 2.2 / 128.0
	halo.modulate = CARD_GLOW
	card.add_child(halo)
	card.move_child(halo, 0)
	# Glowing gold edge drawn above the neighbouring cards, so the overlap never hides it.
	var edge := Node2D.new()
	edge.material = add
	edge.z_index = 60
	edge.draw.connect(func() -> void:
		for i in 4:
			var grow := i * 4.0
			var r := Rect2(-CARD / 2.0 - Vector2(grow, grow), CARD + Vector2(grow, grow) * 2.0)
			edge.draw_rect(r, Color(CARD_GLOW, 0.75 - i * 0.18), false, 4.0))
	card.add_child(edge)
	# Both breathe together.
	var tw := card.create_tween().set_loops()
	tw.tween_method(func(v: float): halo.modulate.a = v; edge.modulate.a = v, 0.5, 1.0, 0.45).set_trans(Tween.TRANS_SINE)
	tw.tween_method(func(v: float): halo.modulate.a = v; edge.modulate.a = v, 1.0, 0.5, 0.45).set_trans(Tween.TRANS_SINE)
	# Pop-in flash and a ring, like a jackpot light.
	card.modulate = Color(2.2, 1.9, 1.2)
	card.create_tween().tween_property(card, "modulate", Color.WHITE, 0.35).set_delay(0.1)
	ring(card.position, Color("ffd665"))


## Amount and colour shown on a face card: damage red, healing green, block blue, gold yellow.
func _card_num(k: String, m: float) -> Array:
	if CURSE_VAL.has(k):
		return [("%d%%" if k == "x_choang" else "%d") % CURSE_VAL[k], Color("ff7ac8")]
	match k:
		"dua", "chuy":
			return ["?", Color("ff4a3a")]  # set by the skill check
		"chieng":
			return [str(int(round(face_val(k))) * maxi(1, _cur.count("chieng"))), Color("ff4a3a")]
		"tangphep", "tangvl":
			return ["+%d%%" % int(round(face_val(k) * m)), Color("fff27b")]
		"bien":
			return [str(int(round(face_val(k) * m))), Color("ff4a3a")]
	if not Data.FACES.has(k) or k == "bomb" or k == "clover":
		return ["", Color.WHITE]
	var v := face_val(k)
	match k:
		"set":
			return ["×" + ("%.2f" % (v)).rstrip("0").rstrip("."), Color("fff27b")]
		"choang":
			return ["%d%%" % int(v), Color("fff27b")]
	var amt := str(int(round(v * m)))
	match k:
		"hoi":
			return [amt, Color("6bff6b")]
		"khien":
			return [amt, Color("bfe3ff")]
		"xu":
			return [amt, Color("ffd665")]
	return [amt, Color("ff4a3a")]


func _row_add_tex(tex: Texture2D, frame := "grey", num := "", num_col := Color.WHITE) -> Node2D:
	var card := Node2D.new()
	card.set_meta("base", 1.0)
	_card_fill(card, tex, frame, num, num_col)
	face_row.add_child(card)
	_row_items.append(card)
	var n := _row_items.size()
	var step := CARD.x + CARD_GAP
	if n > 1 and n * step - CARD_GAP > ROW_W:
		step = (ROW_W - CARD.x) / (n - 1)
	var total := (n - 1) * step
	for i in n:
		var it: Node2D = _row_items[i]
		it.z_index = n - i  # earlier cards on top
		var p := Vector2(360 - total / 2 + i * step, ROW_Y)
		if it == card:
			it.position = p
		else:
			create_tween().tween_property(it, "position", p, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	card.scale = Vector2.ZERO
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "scale", Vector2.ONE, 0.22)
	return card


## Card background, icon and amount (replaces whatever the card showed before).
func _card_fill(card: Node2D, tex: Texture2D, frame := "grey", num := "", num_col := Color.WHITE) -> void:
	for c in card.get_children():
		c.queue_free()
	var bg := Sprite2D.new()
	bg.texture = CARD_TEX[frame]
	bg.scale = CARD / bg.texture.get_size()
	card.add_child(bg)
	var ic := Sprite2D.new()
	ic.texture = tex
	ic.scale = Vector2.ONE * CARD_ICON / maxf(tex.get_width(), tex.get_height())
	ic.position = Vector2(0, -10 if num != "" else 0)
	card.add_child(ic)
	if num != "":
		var l := Label.new()
		l.text = num
		l.size = Vector2(CARD.x, 34)
		l.position = Vector2(-CARD.x / 2, CARD.y / 2 - 40)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_override("font", FONT)
		l.add_theme_font_size_override("font_size", 28)
		l.add_theme_color_override("font_color", num_col)
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		l.add_theme_constant_override("outline_size", 7)
		card.add_child(l)


## Clover card turning into the face it copies: it flips edge-on, comes back as that face's card
## (amount and set glow included), with a small flash.
func _card_morph(card: Node2D, face: String, m: float) -> void:
	var tw := create_tween()
	tw.tween_property(card, "scale", Vector2(0.0, 1.08), 0.11).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await tw.finished
	var frame := "red" if face in DAMAGE_FACES else ("green" if face == "hoi" else "grey")
	var num := _card_num(face, m)
	_card_fill(card, Dice3D.face_icon(face), frame, num[0], num[1])
	card.modulate = Color(1.8, 1.8, 1.8)
	var back := create_tween().set_parallel()
	back.tween_property(card, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	back.tween_property(card, "modulate", Color.WHITE, 0.25)
	if m > 1.0:
		_card_glow(card)
	await back.finished


## Press Gieo: the button goes away, the tray opens and the dice are thrown right away.
func roll() -> void:
	busy = true
	var tw := create_tween()
	tw.tween_property(btn, "scale", Vector2(0.88, 0.88), 0.06)
	tw.tween_property(btn, "modulate:a", 0.0, 0.1)
	await tw.finished
	btn.visible = false
	for c in strip.get_children():
		c.queue_free()
	say = "Xúc xắc đang lăn…"
	# Tray opens empty; the dice only appear as they drop in.
	tray3d.hide_dice()
	# Two process frames (not frame_post_draw: that never fires while the window is hidden).
	await get_tree().process_frame
	await get_tree().process_frame
	await open_tray()
	if shot_dir != "":
		get_tree().create_timer(0.05).timeout.connect(_snap.bind("drop_%d" % turns))
	var t0 := Time.get_ticks_msec()
	await tray3d.roll()
	_save("rolled")  # result on the table: quitting from here on loses this roll
	if shot_dir != "":
		print("[roll] dice stopped after %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	await get_tree().create_timer(0.45).timeout
	await _luck_turn()
	var ds := tray3d.dice_left_to_right()
	var order := ds.map(func(d): return d.top_face())
	var sets := ds.map(func(d): return d.faces.duplicate())
	_slot_dice = ds
	await resolve(order, sets)
	if won:
		_after_win.call_deferred()
	elif lost:
		hide_banner()
		_on_lost()
	else:
		await _turn_back_to_player()
	busy = false


## Bảo is down: Play again, or (the Devil's fight) back to the Devil with his bad die.
func _on_lost() -> void:
	if duel:
		_duel_end.call_deferred(false)
	else:
		Progress.record("death")
		show_roll_button("Play again")


## After the foe's turn: Bảo's turn starts (poison ticks). Stunned, he loses it and the foe goes
## again. Ends with the Roll button, Play again, or the win screens.
func _turn_back_to_player() -> void:
	while not (won or lost):
		await show_banner(true)
		await _player_poison_tick()
		if lost or not p_stun:
			break
		await _player_stunned()
		await foe_turn()
	if won:
		_after_win.call_deferred()
	elif lost:
		hide_banner()
		_on_lost()
	else:
		show_roll_button()


## Bảo is stunned at the start of his turn: "Stunned" over his bar, the stars go, turn lost.
func _player_stunned() -> void:
	say = "Rowan bị choáng, mất lượt"
	float_text(P_STUN_AT + Vector2(0, -60), "Stunned", Color("fff27b"), 44)
	if shot_dir != "":
		get_tree().create_timer(0.3).timeout.connect(_snap.bind("stun_me_%d" % turns))
	await get_tree().create_timer(0.9).timeout
	set_player_stun(false)
	await get_tree().create_timer(0.4).timeout


# ---------- "your dice" review: big dice, drag to turn them ----------

func open_review() -> void:
	for c in review_dice.get_children():
		c.queue_free()
	var lay := Dice3D.spread(tray3d.dice.size(), 509)
	for i in tray3d.dice.size():
		var d := Dice3D.new()
		d.faces = tray3d.dice[i].faces.duplicate()
		d.size = lay["size"]
		d.position = lay["pos"][i]
		review_dice.add_child(d)
		d.show_face(tray3d.dice[i].top_face(), Dice3D.VIEW_TURN)
		# Each die grows in a beat after the one before.
		d.scale = Vector2.ONE * 0.8
		create_tween().tween_property(d, "scale", Vector2.ONE, 0.3).set_delay(i * 0.05).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# Under the dice: every face kind you have, with how many.
	if review_tally == null:
		review_tally = FaceTally.new()
		review_tally.mouse_filter = Control.MOUSE_FILTER_IGNORE
		review.add_child(review_tally)
	var bottom := 0.0
	for p in lay["pos"]:
		bottom = maxf(bottom, p.y)
	review_tally.position = Vector2(40, bottom + lay["size"] / 2.0 + 30.0)
	review_tally.size = Vector2(640, FaceTally.CHIP)
	review_tally.set_faces(tray3d.dice.map(func(x): return x.faces))
	review.visible = true
	review.modulate.a = 0.0
	create_tween().tween_property(review, "modulate:a", 1.0, 0.2).set_trans(Tween.TRANS_SINE)


func close_review() -> void:
	var tw := create_tween()
	tw.tween_property(review, "modulate:a", 0.0, 0.15)
	await tw.finished
	review.visible = false


## Press on a die and drag to turn it; a tap that doesn't start on a die closes the screen.
func _on_review_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			_moved = 0.0
			_grab = null
			var p := get_global_mouse_position()
			for d in review_dice.get_children():
				if d.position.distance_to(p) < d.size * 0.65:
					_grab = d
		else:
			if _grab == null and _moved < 12.0:
				close_review()
			elif _grab:
				# Let go: ease back to lying square with the face now on top.
				_grab.snap_to(_grab._top_index(), Dice3D.VIEW_TURN)
			_grab = null
	elif e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_moved += e.relative.length()
		if _grab:
			_grab.drag(e.relative)


func _mult(n: int) -> float:
	var lantern: float = Relics.VAL["denongsao"] if n >= 3 and has_relic("denongsao") else 0.0
	if n >= 5: return 5.0 + lantern
	if n == 4: return 4.0 + lantern
	if n == 3: return 3.0 + lantern
	return 1.0


# ---------- face rules (ported from plan() in dice-game.html) ----------

## Faces that count toward a set (bombs, blanks and curses never do).
func _combo(k: String) -> bool:
	return Data.FACES.has(k) and not k in ["bomb", "blank", "curse", "chieng"]


## Clover is wild: it becomes the face showing most (ties: the leftmost). "" when there is nothing to copy.
func _wild_of(faces: Array) -> String:
	var cnt := {}
	for k in faces:
		if k != "clover" and _combo(k):
			cnt[k] = cnt.get(k, 0) + 1
	var top := 0
	for k in cnt:
		top = maxi(top, cnt[k])
	for k in faces:
		if top > 0 and cnt.get(k, 0) == top:
			return k
	return ""


## Faces as they count for sets (clovers swapped for what they copy).
func _with_wild(faces: Array) -> Array:
	var w := _wild_of(faces)
	return faces.map(func(k): return w if k == "clover" and w != "" else k)


## Set multiplier for each slot from the faces showing now. Only the last (rightmost) face of a set
## is multiplied, the others count once: three Coins = 2 + 2 + 2×3.
func _live_mults(faces: Array) -> Array:
	var r := _with_wild(faces)
	var cnt := {}
	var last := {}
	for i in r.size():
		if _combo(r[i]):
			cnt[r[i]] = cnt.get(r[i], 0) + 1
			last[r[i]] = i
	var out := []
	for i in r.size():
		var k: String = r[i]
		out.append(_mult(cnt[k]) if _combo(k) and last[k] == i else 1.0)
	return out


# Turn state while the faces fire.
var _cur: Array = []       # face showing per slot, left to right
var _sets: Array = []      # each slot's six faces
var _knocked: Array = []   # knocked by a blast: fired then, skips its own turn
var _ver: Array = []       # bumps every time a blast flips the slot
var _acc := {}             # damage dealt this turn, for Lightning
var _blasts := 0
var _stunned := false
var _slot_dice: Array = []  # tray die behind each slot, for bombs
var _acts: Array = []       # counted faces waiting to take effect: {k, m, icon}


## Two phases. 1) Count: with the tray open, faces are read left to right; bombs go off on the tray
## and thrown dice add their new face; every counted face pops into the row under the tray.
## 2) Act: the tray closes and the icons take effect one by one, left to right, in front of the foe.
func resolve(order: Array, sets: Array = []) -> void:  # order: face names, left to right
	_cur = order.duplicate()
	_sets = sets if not sets.is_empty() else order.map(func(_k): return Dice3D.DEFAULT_FACES.duplicate())
	_knocked = order.map(func(_k): return false)
	_ver = order.map(func(_k): return 0)
	_acc = {"dmg": 0.0, "fire": 0.0, "leech": 0.0}
	_boost = {"mag": 0.0, "phys": 0.0}
	_blasts = 0
	_stunned = false
	_acts = []
	_row_clear()
	var first := _live_mults(_cur)
	# A set that needs a clover to happen celebrates after the counting, once the clover card has
	# turned into the face it copies; other sets celebrate first, as before.
	var marks := _set_marks(_cur)
	var clover_set := false
	for i in _cur.size():
		if _cur[i] == "clover" and marks[i] > 1.0:
			clover_set = true
	if not clover_set:
		await _combo_burst(marks)
	_check_stun_set()
	for i in order.size():
		if _knocked[i]:
			continue
		await _fire(i, maxf(first[i], _live_mults(_cur)[i]))
		await get_tree().create_timer(0.25).timeout
	if clover_set:
		await get_tree().create_timer(0.15).timeout
		await _combo_burst(_set_marks(_cur))
		if shot_dir != "":
			_snap("clover_combo_%d" % turns)
	await get_tree().create_timer(0.35).timeout
	if shot_dir != "":
		_snap("row_%d" % turns)
	await close_tray()
	await get_tree().create_timer(0.2).timeout
	# Charms count for the whole turn, faces before them too.
	for a in _acts:
		if a["k"] == "tangphep":
			_boost["mag"] += face_val("tangphep") * a["m"] / 100.0
		elif a["k"] == "tangvl":
			_boost["phys"] += face_val("tangvl") * a["m"] / 100.0
	for n in _acts.size():
		var a: Dictionary = _acts[n]
		var icon: Node2D = a["icon"]
		_acting_card = icon
		var base: float = icon.get_meta("base")
		var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		# The acting card comes to the front of the stack and grows a little.
		var z := icon.z_index
		icon.z_index = 100
		tw.tween_property(icon, "scale", Vector2.ONE * base * 1.3, 0.1)
		tw.tween_property(icon, "scale", Vector2.ONE * base * 1.15, 0.15)
		if shot_dir != "" and n == 0:
			get_tree().create_timer(0.12).timeout.connect(_snap.bind("act_%d" % turns))
		await _apply(icon.position + Vector2(0, -60), a["k"], a["m"])
		_refresh()
		await get_tree().create_timer(0.3).timeout
		create_tween().tween_property(icon, "modulate", Color(1, 1, 1, 0.35), 0.15)
		icon.scale = Vector2.ONE * base
		icon.z_index = z
		if lost or await _foe_down():
			break
	await get_tree().create_timer(0.3).timeout
	var fade := create_tween()
	fade.tween_property(face_row, "modulate:a", 0.0, 0.2)
	await fade.finished
	_row_clear()
	face_row.modulate.a = 1.0
	if f["hp"] <= 0:
		await _win()
	elif lost:
		intent.text = ""
		_show_intent([])
	else:
		_save("foe")
		await get_tree().create_timer(END_TURN_DELAY).timeout
		await foe_turn()


## Foe at 0: a boss with a bar left gets it back, otherwise the fight is won. True when it is over.
func _foe_down() -> bool:
	if f["hp"] > 0:
		return false
	if f["bar"] < f["bars"]:
		await _next_bar()
		return false
	return true


## Where to float text for slot i: over its die on the tray.
func _tile_pos(i: int) -> Vector2:
	if i < _slot_dice.size():
		return tray3d.screen_pos(_slot_dice[i]) + Vector2(0, -60)
	return Vector2(360, 600)


## A set on the table (×2.5 / ×4 / ×5): slot-machine celebration over the tray before counting.
func _combo_burst(mults: Array) -> void:
	var top: float = mults.max() if not mults.is_empty() else 1.0
	if top <= 1.0:
		return
	var spots := []
	for i in mults.size():
		if mults[i] > 1.0 and i < _slot_dice.size():
			spots.append(tray3d.screen_pos(_slot_dice[i]))
	var cb := ComboBurst.new()
	add_child(cb)
	if shot_dir != "":
		var tag := "combo%d_%d" % [int(top * 10), turns]
		get_tree().create_timer(0.12).timeout.connect(_snap.bind(tag + "_a"))
		get_tree().create_timer(0.6).timeout.connect(_snap.bind(tag + "_b"))
		get_tree().create_timer(1.1).timeout.connect(_snap.bind(tag + "_c"))
	await cb.play(top, spots, tray.get_global_rect(), COIN_FRAMES[0], FONT, shake)


## For the set celebration: each slot's set multiplier (every die in a set, not only the last).
func _set_marks(faces: Array) -> Array:
	var r := _with_wild(faces)
	var cnt := {}
	for k in r:
		if _combo(k):
			cnt[k] = cnt.get(k, 0) + 1
	return r.map(func(k): return _mult(cnt[k]) if _combo(k) else 1.0)


## Three Lightning showing (clovers included): the foe is stunned, once per turn.
func _check_stun_set() -> void:
	if _stunned:
		return
	if _with_wild(_cur).count("set") >= 3:
		_stunned = true
		set_foe_stun(true)
		float_text(foe.global_position + Vector2(0, -470), "Stunned!", Color("fff27b"), 48)
		say = "Bộ ba Sét: quái bị choáng"


## Count slot i with set multiplier m: its die on the tray lights up while its face goes into the row.
func _fire(i: int, m: float) -> void:
	var die: Die3D = _slot_dice[i] if i < _slot_dice.size() else null
	if die:
		die.glow(true)
		if shot_dir != "" and i == 1:
			get_tree().create_timer(0.15).timeout.connect(_snap.bind("glow_%d" % turns))
		await get_tree().create_timer(0.3).timeout
	await _count(i, m)
	if die:
		await get_tree().create_timer(0.15).timeout
		die.glow(false)


func _count(i: int, m: float) -> void:
	var k: String = _cur[i]
	# Bombs act on the tray only: no card in the row.
	if k == "bomb":
		await _explode(i)
		return
	if k == "clover":
		# The clover card goes in, then turns into the face it copies (no text).
		var to := _wild_of(_cur)
		var cc := _row_add("clover")
		await get_tree().create_timer(0.25).timeout
		if to == "":
			say = "Cỏ: không có mặt nào để biến"
			create_tween().tween_property(cc, "modulate", Color(1, 1, 1, 0.35), 0.15)
			return
		say = "Cỏ → %s" % Data.FACES[to]["n"]
		await _card_morph(cc, to, m)
		if shot_dir != "":
			_snap("clover_%d" % turns)
		_acts.append({"k": to, "m": m, "icon": cc})
		return
	if k == "bien" and randf() < SHIFT_CHANCE:
		# The Shifter card goes in, then turns into a random face it can be and fires as it.
		var pool := unlocked().filter(func(x): return not x in SHIFT_NOT)
		var to: String = pool[randi() % pool.size()]
		var sc := _row_add("bien", m)
		await get_tree().create_timer(0.25).timeout
		say = "Biến hình → %s" % Data.FACES[to]["n"]
		await _card_morph(sc, to, m)
		_acts.append({"k": to, "m": m, "icon": sc})
		return
	var icon := _row_add(k, m)
	_acts.append({"k": k, "m": m, "icon": icon})


## Make face k take effect with set multiplier m; `at` is where its own text floats.
func _apply(at: Vector2, k: String, m: float) -> void:
	var v := face_val(k) if Data.FACES.has(k) else 0.0
	var amt := int(round(v * m))
	var tag := " (combo ×%s)" % ("%.1f" % m).rstrip("0").rstrip(".") if m > 1.0 else ""
	match k:
		"kiem":
			amt = _phys(amt)
			_acc["dmg"] += amt
			say = "Kiếm %d%s" % [amt, tag]
			await strike(amt)
		"phep":
			amt = _mag(amt)
			_acc["fire"] += amt
			say = "Phép %d (xuyên giáp)%s" % [amt, tag]
			await magic_hit(amt)
		"hut":
			amt = _phys(amt)
			_acc["leech"] += amt
			say = "Hút máu %d%s" % [amt, tag]
			var dealt: int = await strike(amt)
			heal(dealt)
		"khien":
			block += amt
			say = "Khiên +%d giáp%s" % [amt, tag]
			bar_text(shield_bar, "+%d" % amt, Color("9fd8ff"))
		"hoi":
			say = "Hồi %d máu%s" % [amt, tag]
			heal(amt)
		"xu":
			gold += amt
			say = "Xu +%d%s" % [amt, tag]
			fly_coins(at + Vector2(0, 60), amt)
			if shot_dir != "":
				get_tree().create_timer(0.3).timeout.connect(_snap.bind("coin_%d" % turns))
				get_tree().create_timer(0.62).timeout.connect(_snap.bind("coin2_%d" % turns))
				get_tree().create_timer(1.05).timeout.connect(_snap.bind("coin3_%d" % turns))
		"doc":
			say = "Độc %d%s" % [amt, tag]
			add_poison(amt)
		"set":
			var fx := 1.0 + (v - 1.0) * m
			var add_d: float = _acc["dmg"] * (fx - 1.0)
			var add_f: float = _acc["fire"] * (fx - 1.0)
			var add_l: float = _acc["leech"] * (fx - 1.0)
			for key in _acc:
				_acc[key] *= fx
			var fx_txt := ("%.2f" % fx).rstrip("0").rstrip(".")
			var gained := int(round(add_d + add_f + add_l))
			float_text(at, "×%s (+%d)" % [fx_txt, gained] if gained > 0 else "×%s = 0" % fx_txt, Color("ffc18b"), 34)
			say = "Sét ×%s: +%d" % [fx_txt, gained]
			if int(round(add_d + add_l)) > 0:
				var dealt: int = await strike(int(round(add_d + add_l)))
				if add_l > 0:
					heal(mini(dealt, int(round(add_l))))
			if int(round(add_f)) > 0:
				await magic_hit(int(round(add_f)))
		"daodoc":
			amt = _phys(amt)
			_acc["dmg"] += amt
			var pz := int(round(knife_poison() * m))
			say = "Dao tẩm độc %d + %d độc%s" % [amt, pz, tag]
			await strike(amt)
			add_poison(pz)
		"bua":
			amt = _phys(amt)
			_acc["dmg"] += amt
			say = "Búa tạ %d%s" % [amt, tag]
			await strike(amt)
			if f["hp"] > 0:
				var ch := minf(1.0, hammer_stun() / 100.0 * m)
				var ok := randf() < ch
				if ok:
					set_foe_stun(true)
				float_text(at + Vector2(0, -40), "Stun! (%d%%)" % int(ch * 100) if ok else "No stun (%d%%)" % int(ch * 100),
					Color("fff27b") if ok else Color("c9b8a0"), 30)
		"bien":
			amt = _phys(amt)
			_acc["dmg"] += amt
			say = "Biến hình %d%s" % [amt, tag]
			await strike(amt)
		"dua", "chuy":
			var r := await _face_check(k)
			amt = int(round(v * m * r["m"]))
			amt = maxi(1, _mag(amt) if k == "dua" else _phys(amt))
			_card_fill(_acting_card, Dice3D.face_icon(k), "red", str(amt), Color("ff4a3a"))
			float_text(at, r["t"], r["col"], 36)
			if k == "dua":
				_acc["fire"] += amt
				say = "Đũa phép %s: %d phép%s" % [r["t"], amt, tag]
				await magic_hit(amt)
			else:
				_acc["dmg"] += amt
				say = "Chùy gai %s: %d, Rowan mất %d máu" % [r["t"], amt, MACE_SELF]
				await strike(amt)
				hp = maxi(hp - MACE_SELF, 0)
				bar_text(hp_bar, "-%d" % MACE_SELF, Color("ff6b5a"))
				_player_hurt()
				_refresh()
				if hp <= 0 and not _last_stand():
					say = "Rowan gục vì chùy gai."
					lost = true
		"chieng":
			var n := maxi(1, _cur.count("chieng"))
			amt = _mag(int(round(v * n)))
			_acc["fire"] += amt
			say = "Chiêng ×%d: %d phép" % [n, amt]
			await magic_hit(amt)
		"tangphep", "tangvl":
			var pct := int(round(v * m))
			say = "%s +%d%% lượt này" % ["Phép" if k == "tangphep" else "Sát thương vật lý", pct]
			float_text(at, "+%d%% %s" % [pct, "magic" if k == "tangphep" else "power"],
				Color("9fd8ff") if k == "tangphep" else Color("ff9a8a"), 32)
			await get_tree().create_timer(0.3).timeout
		"x_kiem", "x_phep":
			say = "Mặt xấu: %s %d vào chính Rowan" % ["Kiếm" if k == "x_kiem" else "Phép", CURSE_VAL[k]]
			await _hurt_self(CURSE_VAL[k], k == "x_phep")
		"x_doc":
			say = "Mặt xấu: Rowan trúng độc %d" % CURSE_VAL[k]
			add_poison_player(CURSE_VAL[k])
			await get_tree().create_timer(0.4).timeout
		"x_choang":
			var hit_me: bool = randf() < CURSE_VAL[k] / 100.0
			if hit_me:
				set_player_stun(true)
			float_text(P_STUN_AT + Vector2(0, -60), "Stunned! (%d%%)" % CURSE_VAL[k] if hit_me else "Miss (%d%%)" % CURSE_VAL[k],
				Color("ff7ac8") if hit_me else Color("c9b8a0"), 32)
			say = "Mặt xấu: Rowan bị choáng" if hit_me else "Mặt xấu Choáng trượt"
		"choang":
			var ch := minf(1.0, v / 100.0 * m)
			var ok := randf() < ch
			if ok:
				set_foe_stun(true)
			float_text(at, "Stun! (%d%%)" % int(ch * 100) if ok else "Miss (%d%%)" % int(ch * 100),
				Color("fff27b") if ok else Color("c9b8a0"), 32)
			say = "Choáng trúng!" if ok else "Choáng trượt"
		_:
			say = "Mặt trống"


## New faces (Godot only, gen_data.js GODOT_FACES).
## Poison Knife: poison on top of the damage, +1 a level.
func knife_poison() -> int:
	return 2 + lv.get("daodoc", 0)


## Sledgehammer: stun chance in %, +5 a level (it took the Stun face's place).
func hammer_stun() -> int:
	return 25 + 5 * lv.get("bua", 0)


## Shifter: chance to turn into another face, and the faces it can't become.
const SHIFT_CHANCE := 0.5
const SHIFT_NOT := ["bien", "bomb", "clover", "chieng", "blank", "curse"]
## Spiked Mace: HP it costs Bảo each time it fires (block doesn't help).
const MACE_SELF := 3
## Charms this turn: extra magic / physical damage (0.5 = +50%).
var _boost := {"mag": 0.0, "phys": 0.0}
## Card of the face taking effect (the skill check faces write their result on it).
var _acting_card: Node2D


func _phys(n: int) -> int:
	return int(round(n * (1.0 + _boost["phys"])))


func _mag(n: int) -> int:
	return int(round(n * (1.0 + _boost["mag"])))


## Skill check for the Magic Wand / Spiked Mace (skill_check.gd), {m, t, col}.
func _face_check(k: String) -> Dictionary:
	var sc := SkillCheck.new()
	add_child(sc)
	if shot_dir != "":
		sc.auto_stop = randf_range(0.3, 1.2)
		get_tree().create_timer(sc.auto_stop + 0.25).timeout.connect(_snap.bind("check_%s_%d" % [k, turns]))
	var what := "Magic damage, pierces block" if k == "dua" else "Big hit, costs you %d HP" % MACE_SELF
	var r: Dictionary = await sc.play(Dice3D.FACE_EN[k], Dice3D.face_icon(k), what)
	return r


## Cursed faces (the Devil's bad die, Dice3D.is_cursed): amount (Stun: chance in %). Never in sets.
const CURSE_VAL := {"x_kiem": 6, "x_phep": 4, "x_doc": 3, "x_choang": 30}

## A cursed face hits Bảo like a foe would: a Sword is soaked by block, Magic pierces it.
func _hurt_self(dmg: int, pierce: bool) -> void:
	var soak := 0 if pierce else mini(block, dmg)
	if pierce:
		await _lightning_strike(hp, hp_max)
	else:
		await _sword_strike(hp_bar)
	block -= soak
	hp = maxi(hp - (dmg - soak), 0)
	if soak > 0:
		bar_text(shield_bar, "-%d" % soak, Color("9fd8ff"))
	if dmg > soak:
		bar_text(hp_bar, "-%d" % (dmg - soak), Color("ff6b5a"))
		_player_hurt()
	_refresh()
	if hp <= 0 and not _last_stand():
		say = "Rowan tự hạ gục mình."
		lost = true


## Bomb: the tray opens again and the bomb goes off on it for real (tray3d.blast): dice within the
## radius are thrown and roll to a new face, which fires at once; a thrown die loses its own turn.
## A die that lands on a bomb blows up again, up to MAX_BLASTS a turn.
func _explode(i: int) -> void:
	if _blasts >= Data.MAX_BLASTS:
		float_text(_tile_pos(i), "Fizzle", Color("c9b8a0"), 32)
		return
	_blasts += 1
	say = "Bom nổ!"
	var r: float = Data.BOMB_R[bomb_lv()]
	var src: Die3D = _slot_dice[i] if i < _slot_dice.size() else null
	var targets := []
	if src == null:
		# No tray die (a test calling resolve directly): fall back to neighbours in the row.
		for j in _cur.size():
			if absf(j - i) <= r:
				targets.append(j)
		for j in targets:
			_cur[j] = _sets[j][randi() % 6]
	else:
		await get_tree().create_timer(0.15).timeout
		var c := tray3d.screen_pos(src)
		ring(c, Color("ffb03b"))
		ring(c, Color(1, 0.4, 0.1))
		sparks(c, Color("fff2b0"), Color(1, 0.3, 0.05, 0), 48)
		shake(12.0)
		if shot_dir != "":
			get_tree().create_timer(0.12).timeout.connect(_snap.bind("bomb_%d" % _blasts))
		var hit: Array = await tray3d.blast(src, r)
		await get_tree().create_timer(0.35).timeout
		for d in hit:
			var j := _slot_dice.find(d)
			if j >= 0:
				targets.append(j)
				_cur[j] = d.top_face()
		targets.sort()
	for j in targets:
		_knocked[j] = true
		_ver[j] += 1
	await get_tree().create_timer(0.2).timeout
	_check_stun_set()
	var seen := targets.map(func(j): return _ver[j])
	for n in targets.size():
		var j: int = targets[n]
		if _ver[j] == seen[n]:
			await _fire(j, _live_mults(_cur)[j])
			_refresh()
			await get_tree().create_timer(0.3).timeout


## Boss second bar: full health again, and the second move list takes over.
func _next_bar() -> void:
	f["bar"] += 1
	f["hp"] = f["max"]
	set_foe_stun(false)
	if not f["p2"].is_empty():
		f["p"] = f["p2"]
		f["i"] = 0
	say = "Wick: " + String(f["q2"]) if String(f["q2"]) != "" else "%s: thanh máu thứ 2!" % f["n"]
	float_text(foe.global_position + Vector2(0, -470), "Phase 2!", Color("ffd665"), 44)
	foe.hit(0.6)
	shake(8.0)
	_refresh()
	await get_tree().create_timer(0.6).timeout


func _win() -> void:
	won = true
	set_foe_stun(false)
	Progress.record("win", f["key"], Data.KIND_OF[f["t"]] in ["boss", "final"])
	if duel:
		say = "Hạ được %s! Quỷ giữ lời." % f["n"]
		_refresh()
		await foe.die()
		return
	var opened: Array = Data.UNLOCKS[tier] if tier < Data.UNLOCKS.size() else []
	tier = mini(tier + 1, Data.UNLOCKS.size())
	Progress.record("faces", unlocked())
	fresh = opened.duplicate()
	var back: int = f["stolen"]
	var kind: String = Data.KIND_OF[f["t"]]
	var base: int = {"fight": 10, "elite": 20, "boss": 30, "final": 30}[kind]
	var quick := 10 if turns <= 2 else (5 if turns <= 4 else 0)
	var interest := mini(5, gold / 10)
	var reward := boosted("reward", base + quick) + interest + back
	if has_relic("ongheo"):
		reward += Relics.VAL["ongheo"]
	if has_relic("noicom"):
		heal(Relics.VAL["noicom"])
	var gem_reward: int = GEM_REWARD[kind]
	gold += reward
	gems += gem_reward
	save_meta()
	if step < Data.route.size() - 1:
		_save("shop")
	else:
		RunSave.clear()  # last foe down: the run is over
	_gold_flying += reward     # shown as the coins land (from the victory card)
	_gems_flying += gem_reward
	say = "Hạ được %s! +%d xu, +%d Mảnh Ký Ức" % [f["n"], reward, gem_reward]
	_refresh()
	await foe.die()
	await _victory_screens(reward, gem_reward, opened)


## After the win screens: shop between fights, or start over after the last foe.
func _after_win() -> void:
	if duel:
		_duel_end(true)
		return
	if shot_dir != "":
		return  # autotest drives the shop itself (_test_shop)
	if step < Data.route.size() - 1:
		await _open_shop()
	else:
		_next_fight()


# ---------- fight intro / victory / new unlock screens (full screen, over the arena) ----------

## Gems per kill (GEMS in the HTML game).
const GEM_REWARD := {"fight": 2, "elite": 5, "boss": 15, "final": 25}
const TITLE_TEX := preload("res://assets/ui/banner-title.png")
const BIG_CARD := {
	"red": preload("res://assets/ui/reward-card-red.png"),
	"green": preload("res://assets/ui/reward-card-green.png"),
	"grey": preload("res://assets/ui/reward-card-grey.png"),
}
const BIG_CARD_SIZE := Vector2(206, 233)  ## 318×360 art scaled down
const TITLE_SIZE := Vector2(420, 56)      ## 1168×157 frame
const SCREEN_TITLE_Y := 480.0             ## top of the gold title frame (arena is y 282–1060)
const INTRO_HOLD := 1.3      ## seconds the zone + foe name stay up (a tap skips)
const WICK_HOLD := 2.4       ## extra seconds when Wick says a line about the foe
const VICTORY_HOLD := 2.0    ## victory on screen before the unlock screen (or before a tap counts)
const UNLOCK_HOLD := 3.0     ## unlock screen on screen before a tap counts
var _screen_tapped := false


## Screen inside the arena: a clean copy of the arena background drawn over the foe, under the
## HUD panels (top bars, gems/gold, dice frame stay visible, like the mockup). The Next move
## frame is emptied while it is up. Taps anywhere count.
func _screen_layer() -> Control:
	_clear_win_panel()
	var root := Control.new()
	root.size = Vector2(720, 1280)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var src: TextureRect = $Bg
	var bg := TextureRect.new()
	bg.texture = src.texture
	bg.position = src.position
	bg.size = src.size
	bg.expand_mode = src.expand_mode
	bg.stretch_mode = src.stretch_mode
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)
	add_child(root)
	move_child(root, $TopPanel.get_index())
	# Tap catcher over everything (the HUD buttons too) while a screen is up.
	var catcher := Control.new()
	catcher.size = Vector2(720, 1280)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	catcher.gui_input.connect(func(e: InputEvent) -> void:
		if (e is InputEventMouseButton and e.pressed) or (e is InputEventScreenTouch and e.pressed):
			_screen_tapped = true)
	add_child(catcher)
	root.tree_exiting.connect(catcher.queue_free)
	_set_intent_shown(false)
	win_panel = root
	root.modulate.a = 0.0
	create_tween().tween_property(root, "modulate:a", 1.0, 0.25)
	return root


var _screen_up := false  # intro / victory / unlock screen is up: demo buttons stay hidden

## Hides the arena's own bits while a screen is up: Next move contents, foe debuffs, turn
## banner and the VFX test buttons (put back as they were).
func _set_intent_shown(v: bool) -> void:
	for n in [$IntentTitle, intent, intent_box, $Debuffs]:
		n.visible = v
	if not v:
		hide_banner()
	_screen_up = not v
	if fx_panel:
		fx_panel.visible = v and demo_ui


func _screen_label(parent: Control, t: String, y: float, h: float, fs: int, col: Color, outline := 10, margin := 0.0) -> Label:
	var l := Label.new()
	# margin > 0: the text wraps inside 720 - 2 * margin (set before sizing, or the label grows to one line).
	if margin > 0.0:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.text = t
	l.position = Vector2(margin, y)
	l.size = Vector2(720 - margin * 2.0, h)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", outline)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


## Gold frame with a title in it (zone name, "VICTORY", "NEW UNLOCK"), pops in.
func _screen_title(parent: Control, t: String) -> Control:
	var box := Control.new()
	box.position = Vector2((720 - TITLE_SIZE.x) / 2, SCREEN_TITLE_Y)
	box.size = TITLE_SIZE
	box.pivot_offset = TITLE_SIZE / 2
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Dark plum fill inside the frame like the mockup.
	var fill := ColorRect.new()
	fill.color = Color(0.2, 0.08, 0.2, 0.85)
	fill.position = Vector2(TITLE_SIZE.x * 0.1, 6)
	fill.size = Vector2(TITLE_SIZE.x * 0.8, TITLE_SIZE.y - 12)
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(fill)
	var tr := TextureRect.new()
	tr.texture = TITLE_TEX
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.size = TITLE_SIZE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(tr)
	var l := _screen_label(box, t, 2, TITLE_SIZE.y, 30, Color("f2cf6b"), 8)
	l.size.x = TITLE_SIZE.x
	parent.add_child(box)
	_pop(box, 0.0)
	return box


func _pop(n: Control, delay: float) -> void:
	n.scale = Vector2(0.6, 0.6)
	n.modulate.a = 0.0
	var tw := create_tween().set_parallel()
	tw.tween_property(n, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).set_delay(delay)
	tw.tween_property(n, "modulate:a", 1.0, 0.18).set_delay(delay)


## One big card: frame colour, icon, caption under it.
func _big_card(parent: Control, frame: String, icon: Texture2D, caption: String, pos: Vector2, icon_h := 130.0) -> Control:
	var c := Control.new()
	c.position = pos
	c.size = BIG_CARD_SIZE
	c.pivot_offset = BIG_CARD_SIZE / 2
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tr := TextureRect.new()
	tr.texture = BIG_CARD[frame]
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.size = BIG_CARD_SIZE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(tr)
	var ic := TextureRect.new()
	ic.texture = icon
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.size = Vector2(BIG_CARD_SIZE.x - 50, icon_h)
	ic.position = Vector2(25, 28 + (130 - icon_h) / 2)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(ic)
	var l := _screen_label(c, caption, 160, 56, 40, Color.WHITE, 10)
	l.size.x = BIG_CARD_SIZE.x
	parent.add_child(c)
	return c


## Top-left corners of n cards in one centred row under the title.
func _card_row(n: int) -> Array:
	var gap := 12.0
	var w := n * BIG_CARD_SIZE.x + (n - 1) * gap
	var out := []
	for i in n:
		out.append(Vector2((720 - w) / 2 + i * (BIG_CARD_SIZE.x + gap), SCREEN_TITLE_Y + TITLE_SIZE.y + 36))
	return out


## Start of a fight: zone name in the gold frame, foe name in big red letters, then the screen
## fades away and the foe appears. A tap skips the wait.
func _intro() -> void:
	foe.modulate.a = 0.0
	var root := _screen_layer()
	var zone: Dictionary = Data.ZONES[Data.route[step]["zone"]]
	_screen_title(root, String(zone["n"]).to_upper())
	var name_l := _screen_label(root, String(f["n"]).to_upper(), SCREEN_TITLE_Y + TITLE_SIZE.y + 14, 110, 76, Color("ff4a4a"), 18)
	name_l.pivot_offset = Vector2(360, 55)
	_pop(name_l, 0.15)
	# Wick (the talking die) says one line about the foe under its name; the screen stays longer.
	var hold := INTRO_HOLD
	if not duel and String(f["q"]) != "":
		var wl := _screen_label(root, "Wick: " + String(f["q"]), SCREEN_TITLE_Y + TITLE_SIZE.y + 130, 150, 28, Color("f3e6c4"), 8, 60.0)
		wl.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		wl.pivot_offset = wl.size / 2
		_pop(wl, 0.3)
		if shot_dir != "":
			print("[wick] ", f["q"])
		hold += WICK_HOLD
	if shot_dir != "":
		get_tree().create_timer(0.7).timeout.connect(_snap.bind("intro_%d" % step))
	_screen_tapped = false
	var t := 0.0
	while t < hold + 0.3 and not _screen_tapped:
		await get_tree().process_frame
		t += get_process_delta_time()
	win_panel = null
	_set_intent_shown(true)
	var tw := create_tween()
	tw.tween_property(root, "modulate:a", 0.0, 0.3)
	tw.tween_callback(root.queue_free)
	# Foe rises in as the screen clears.
	var scl := foe.scale
	foe.scale = scl * 0.8
	var ft := create_tween().set_parallel()
	ft.tween_property(foe, "modulate:a", 1.0, 0.35).set_delay(0.15)
	ft.tween_property(foe, "scale", scl, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).set_delay(0.15)
	await ft.finished


## Victory: gems and gold won. If this win opened faces, the New unlock screen follows after
## VICTORY_HOLD and stays UNLOCK_HOLD before a tap goes on; otherwise a tap goes on after
## VICTORY_HOLD. Returns once the player tapped (the layer stays until the shop covers it).
func _victory_screens(gold_won: int, gems_won: int, opened: Array) -> void:
	var root := _screen_layer()
	var vic := Control.new()
	vic.set_anchors_preset(Control.PRESET_FULL_RECT)
	vic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(vic)
	var title := _screen_title(vic, "VICTORY")
	var pos := _card_row(2)
	var gem_card := _big_card(vic, "grey", preload("res://assets/ui/icon-diamond.png"), str(gems_won), pos[0], 120)
	var coin_card := _big_card(vic, "grey", COIN_FRAMES[0], str(gold_won), pos[1], 115)
	_pop(gem_card, 0.15)
	_pop(coin_card, 0.25)
	get_tree().create_timer(0.55).timeout.connect(func() -> void:
		fly_gems(gem_card.position + Vector2(BIG_CARD_SIZE.x / 2, 95), gems_won, true)
		fly_coins(coin_card.position + Vector2(BIG_CARD_SIZE.x / 2, 95), gold_won, true))
	if shot_dir != "":
		get_tree().create_timer(0.6).timeout.connect(_snap.bind("victory_%d" % step))
	await get_tree().create_timer(VICTORY_HOLD).timeout
	if not opened.is_empty():
		# Swap to New unlock: victory cards and title fade, the new title and cards pop in.
		var out := create_tween().set_parallel()
		out.tween_property(vic, "modulate:a", 0.0, 0.2)
		await out.finished
		vic.queue_free()
		_screen_title(root, "NEW UNLOCK")
		var p2 := _card_row(opened.size())
		for i in opened.size():
			var k: String = opened[i]
			var frame := "red" if k in DAMAGE_FACES else ("green" if k == "hoi" else "grey")
			var c := _big_card(root, frame, Dice3D.face_icon(k), String(Dice3D.FACE_EN.get(k, k)).to_upper(), p2[i], 130)
			_pop(c, 0.12 + i * 0.1)
		if shot_dir != "":
			get_tree().create_timer(0.8).timeout.connect(_snap.bind("unlock_%d" % step))
		await get_tree().create_timer(UNLOCK_HOLD).timeout
	# From here a tap goes on.
	var hint := _screen_label(root, "Tap to continue", 960, 60, 34, Color("f5e6c8"), 8)
	hint.modulate.a = 0.0
	var blink := create_tween().set_loops()
	blink.tween_property(hint, "modulate:a", 1.0, 0.5)
	blink.tween_property(hint, "modulate:a", 0.35, 0.5)
	_screen_tapped = false
	if shot_dir != "":
		get_tree().create_timer(0.5).timeout.connect(func(): _screen_tapped = true)
	while not _screen_tapped:
		await get_tree().process_frame
	blink.kill()


func _clear_win_panel() -> void:
	if is_instance_valid(win_panel):
		win_panel.queue_free()
		_set_intent_shown(true)
	win_panel = null


## Player hits the foe with a physical blow: a crescent slash sweeps across the foe (hit_fx.gd),
## and as it passes the middle the foe turns solid white and freezes for HITSTOP, squashes
## and snaps back. Each blow cuts the other way round from the last one.
var _slash_dir := 1

func strike(dmg: int) -> int:
	var c: Vector2 = foe.global_position + Vector2(-20, -250)
	# Foe armour soaks physical damage first.
	var soak := mini(f["block"], dmg)
	f["block"] -= soak
	f["hp"] -= dmg - soak
	var dealt := dmg - soak
	var hf := HitFx.new()
	hf.position = c
	fx.add_child(hf)
	hf.slash(_slash_dir)
	_slash_dir = -_slash_dir
	await get_tree().create_timer(HitFx.SLASH_IN * HitFx.SLASH_HIT_AT).timeout
	foe.smack(1.0 if dealt > 0 else 0.45, HITSTOP, SLASH_FOE_FLASH)
	foe.glow.pulse(Color(1.0, 0.8, 0.45), 0.8, 0.12)
	if dealt > 0:
		bar_text(foe_bar, "-%d" % dealt, Color("ff6b5a"))
	else:
		float_text(c + Vector2(0, -80), "Blocked", Color("ff6b5a"), 64)
	if soak > 0:
		bar_text(foe_shield, "-%d" % soak, Color("9fd8ff"))
	shake(9.0)
	await get_tree().create_timer(HITSTOP).timeout
	_refresh()
	await get_tree().create_timer(0.3).timeout
	return dealt


## Magic hit: straight past the foe's block. A "+" of blue/purple light bursts open on the foe
## (hit_fx.gd cross()), the foe flashes blue and its outline glows violet.
func magic_hit(dmg: int) -> void:
	var c: Vector2 = foe.global_position + Vector2(-20, -250)
	var hf := HitFx.new()
	hf.position = c
	fx.add_child(hf)
	hf.cross()
	await get_tree().create_timer(HitFx.CROSS_IN * 0.6).timeout
	foe.hit(1.0, Color(0.62, 0.66, 1.0))
	foe.glow.pulse(Color(0.55, 0.45, 1.0), 1.0, 0.25)
	f["hp"] -= dmg
	bar_text(foe_bar, "-%d" % dmg, Color("a9b4ff"))
	shake(8.0)
	_refresh()
	await get_tree().create_timer(0.35).timeout


func heal(n: int) -> void:
	var h := mini(n, hp_max - hp)
	if h <= 0:
		return
	hp += h
	bar_text(hp_bar, "+%d" % h, Color("7bffa0"))
	_refresh()
	_heal_player_fx()


## Foe move, ported from foeTurn() in the HTML game (moves used by zones 1–2).
func foe_turn() -> void:
	turns += 1
	await show_banner(false)
	# Poison ticks first, straight past armour; each layer loses a turn.
	var pz := 0
	for q in f["psn"]:
		pz += q["d"]
	if pz > 0:
		f["hp"] -= pz
		bar_text(foe_bar, "-%d" % pz, Color("d2ff7b"))
		foe.hit(0.5)
		_poison_foe_fx()
		var left := []
		for q in f["psn"]:
			q["r"] -= 1
			if q["r"] > 0:
				left.append(q)
		f["psn"] = left
		_update_debuffs()
		_refresh()
		await get_tree().create_timer(0.5).timeout
		if f["hp"] <= 0:
			if f["bar"] < f["bars"]:
				await _next_bar()
			else:
				await _win()
				return
	if f.get("stun", false):
		say = "%s bị choáng, mất lượt" % f["n"]
		float_text(foe.global_position + Vector2(0, -470), "Stunned", Color("fff27b"), 44)
		foe.hit(0.3)
		await get_tree().create_timer(0.9).timeout
		set_foe_stun(false)
		await get_tree().create_timer(0.3).timeout
		say = "Lượt của Rowan."
		return
	var m: Array = f["p"][f["i"]]
	var nm: String = f["n"]
	var over := foe.global_position + Vector2(0, -470)
	var hp0 := hp
	var e := _enrage()
	match m[0]:
		"atk", "multi", "magic":
			var magic: bool = m[0] == "magic"
			var hits: int = m[2] if m[0] == "multi" or (magic and m.size() > 2) else 1
			var dmg: int = (m[1] + f["buff"]) * e
			foe.pounce()
			await get_tree().create_timer(0.12).timeout
			# One sword per hit, always stabbing the middle of the player's HP bar.
			var taken := 0
			for k in hits:
				var soak := 0 if magic else mini(block, dmg)
				if magic:
					await _lightning_strike(hp, hp_max, k)
				else:
					await _sword_strike(hp_bar, k)
				block -= soak
				taken += dmg - soak
				hp = maxi(hp - (dmg - soak), 0)
				_refresh()
				var at := _sword_tip + Vector2(-110, -60)
				if soak > 0:
					bar_text(shield_bar, "-%d" % soak, Color("9fd8ff"))
				if dmg > soak:
					bar_text(hp_bar, "-%d" % (dmg - soak), Color("ff6b5a"))
					_player_hurt()
				else:
					float_text(at, "Blocked!", Color("9fd8ff"), 42)
					shake(5.0)
				if k < hits - 1:
					await get_tree().create_timer(0.18).timeout
			if magic:
				say = "%s tung phép %d (xuyên giáp)" % [nm, dmg]
			elif hits > 1:
				say = "%s đánh %d×%d" % [nm, dmg, hits]
			else:
				say = "%s đánh %d" % [nm, dmg]
			# Móc túi: gold taken on a landed hit, given back when the foe goes down.
			if f["steal"] > 0 and hp < hp0 and gold > 0:
				var g := mini(gold, f["steal"])
				gold -= g
				f["stolen"] += g
				say += ". Bị móc %d xu" % g
		"def":
			f["block"] += m[1]
			say = "%s thủ thêm %d giáp" % [nm, m[1]]
			bar_text(foe_shield, "+%d" % m[1], Color("9fd8ff"))
		"buff":
			f["buff"] += m[1]
			say = "%s nổi giận, đòn đánh +%d" % [nm, m[1]]
			float_text(over, "+%d" % m[1], Color("ff6b5a"), 40)
			foe.hit(0.4)
		"rob":
			var g := mini(gold, m[1])
			gold -= g
			f["stolen"] += g
			say = "%s móc túi %d xu. Hạ nó để lấy lại." % [nm, g] if g > 0 else "%s móc túi, nhưng bạn hết xu rồi." % nm
			bar_text($GoldBar, "-%d" % g, Color("ffd665"))
		"heal":
			var h := mini(m[1], f["max"] - f["hp"])
			await _heal_foe_fx()
			f["hp"] += h
			say = "%s hồi %d máu" % [nm, h]
			bar_text(foe_bar, "+%d" % h, Color("7bffa0"))
			_refresh()
			foe_bar.heal_glow()
	f["i"] = (f["i"] + 1) % f["p"].size()
	_refresh()
	await get_tree().create_timer(0.5).timeout
	if hp <= 0 and not _last_stand():
		say = "Rowan gục rồi."
		lost = true
		intent.text = ""
		_show_intent([])
	else:
		say = "Lượt của Rowan."


## Healing on Bảo: a quick burst of sparkle stars and plus signs off the HP bar; the bar flashes green.
func _heal_player_fx() -> void:
	var hf := HealFx.new()
	fx.add_child(hf)
	hf.play(hp_bar.position + hp_bar.size / 2.0, {
		"spawn": Rect2(-hp_bar.size / 2.0 + Vector2(-20, -16), hp_bar.size + Vector2(20, 16)),
		"rise": 110.0,
		"parts": 16,
	})
	hp_bar.heal_glow()
	if shot_dir != "":
		for k in [0.08, 0.2, 0.35]:
			get_tree().create_timer(k).timeout.connect(_snap.bind("heal_p%d_%d" % [int(k * 100), turns]))


## Healing on the foe: a quick burst of sparkles over its body and a green glow.
## Returns right after the burst starts (the bar fills then).
func _heal_foe_fx() -> void:
	var hf := HealFx.new()
	fx.add_child(hf)
	hf.play(foe.global_position, {
		"spawn": Rect2(-170, -400, 340, 380),
		"rise": 170.0,
		"parts": 22,
	})
	var fm: ShaderMaterial = foe.flash_mat
	fm.set_shader_parameter("flash_color", Color(0.45, 1.0, 0.7))
	var tw := create_tween()
	tw.tween_method(func(v: float): fm.set_shader_parameter("flash", v), 0.0, 0.35, 0.1)
	tw.tween_method(func(v: float): fm.set_shader_parameter("flash", v), 0.35, 0.0, 0.35)
	tw.tween_callback(func(): fm.set_shader_parameter("flash_color", Color.WHITE))
	if shot_dir != "":
		for k in [0.08, 0.2, 0.35]:
			get_tree().create_timer(k).timeout.connect(_snap.bind("heal_f%d_%d" % [int(k * 100), turns]))
	await get_tree().create_timer(0.15).timeout


## Sword from the foe into `bar`. Returns on contact.
var _sword_tip := Vector2.ZERO
## Multi-hit variety: hit k comes in tilted by SWORD_TILT[k] degrees (straight flight, same spot
## in the middle of the bar, only the angle changes). Hit 0 is the plain stab used for single attacks.
const SWORD_TILT := [0.0, -10.0, 6.0, -4.0, 9.0]

func _sword_strike(bar: Control, k := 0) -> void:
	_sword_tip = bar.position + bar.size / 2.0
	var from := foe.global_position + Vector2(40, -300)
	from = _sword_tip + (from - _sword_tip).rotated(deg_to_rad(SWORD_TILT[k % SWORD_TILT.size()]))
	var sw := SwordStrike.new()
	fx.add_child(sw)
	await sw.play(from, _sword_tip)
	# The struck bar flashes white and jolts down a little, then springs back.
	var y0 := bar.position.y
	bar.modulate = Color(2.4, 0.9, 0.7)  # red-orange flash, like the rest of the hit
	var tw := create_tween().set_parallel()
	tw.tween_property(bar, "modulate", Color.WHITE, 0.25)
	tw.tween_property(bar, "position:y", y0 + 7.0, 0.04)
	tw.chain().tween_property(bar, "position:y", y0, 0.25).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	if shot_dir != "":
		get_tree().create_timer(0.03).timeout.connect(_snap.bind("flare_%d" % turns))
		get_tree().create_timer(0.15).timeout.connect(_snap.bind("sword_%d" % turns))


## Magic: a lightning bolt from the top of the screen into the middle of the HP bar. Returns on contact.
## Where the bolt starts at the top, as screen x: left of the bar's middle, so the drawn bolt
## (it bulges to one side of its tip line) sits around the middle of the screen. One per hit in a
## row; hit 0 is the single bolt.
const BOLT_FROM_X := [300.0, 250.0, 350.0, 280.0, 330.0]

func _lightning_strike(_v: float, _m: float, k := 0) -> void:
	_sword_tip = hp_bar.position + hp_bar.size / 2.0
	var top := -get_viewport().get_canvas_transform().origin.y - 30.0
	# The background dims by BOLT_DIM while the bolt is lit, then eases back.
	var bg: CanvasItem = $Bg
	var dim := create_tween()
	dim.tween_property(bg, "modulate", Color(1.0 - BOLT_DIM, 1.0 - BOLT_DIM, 1.0 - BOLT_DIM), 0.03)
	dim.tween_interval(0.35)
	dim.tween_property(bg, "modulate", Color.WHITE, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	var ls := LightningStrike.new()
	fx.add_child(ls)
	await ls.play(Vector2(BOLT_FROM_X[k % BOLT_FROM_X.size()], top), _sword_tip)
	var y0 := hp_bar.position.y
	hp_bar.modulate = Color(1.6, 1.8, 2.6)  # blue-white flash
	var tw := create_tween().set_parallel()
	tw.tween_property(hp_bar, "modulate", Color.WHITE, 0.15)
	tw.tween_property(hp_bar, "position:y", y0 + 7.0, 0.04)
	tw.chain().tween_property(hp_bar, "position:y", y0, 0.25).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	if shot_dir != "":
		get_tree().create_timer(0.03).timeout.connect(_snap.bind("bolt_%d" % turns))
		get_tree().create_timer(0.2).timeout.connect(_snap.bind("bolt2_%d" % turns))
		get_tree().create_timer(0.1).timeout.connect(_snap.bind("bolt1_%d" % turns))


## Gold already added to `gold` but still flying; the bar shows gold minus this.
var _gold_flying := 0
## Gems in the air (counted in `gems` but not yet shown on the gem bar).
var _gems_flying := 0
const GEM_TEX := preload("res://assets/ui/icon-diamond.png")
const GEM_SIZE := 54.0  ## px tall while flying

## Coins pop out at `from` and fly on a gentle curve to the coin on the gold bar, spinning;
## each one that lands adds its share to the number, flashes a highlight and bumps the bar.
## `held`: the amount was already counted in _gold_flying.
func fly_coins(from: Vector2, amt: int, held := false, gem := false) -> void:
	if amt <= 0:
		return
	if not held:
		if gem:
			_gems_flying += amt
		else:
			_gold_flying += amt
	var n := clampi(amt, 3, 8)
	var left := amt
	# Coins still in the air; when the last one lands, "+N gold" shows under the bar.
	var flying := [n]
	var done := func() -> void:
		flying[0] -= 1
		if flying[0] == 0:
			if gem:
				bar_text($GemBar, "+%d" % amt, Color("7dffb0"))
			else:
				bar_text($GoldBar, "+%d" % amt, Color("ffd665"))
	for i in n:
		var share := left / (n - i)
		left -= share
		_fly_coin(from, share, i * 0.07, done, gem)


## Gems fly like coins (fly_coins with gem = true) to the gem on the gem bar.
func fly_gems(from: Vector2, amt: int, held := false) -> void:
	fly_coins(from, amt, held, true)


func _fly_coin(from: Vector2, share: int, delay: float, landed: Callable, gem := false) -> void:
	var bar: Control = $GemBar if gem else $GoldBar
	var to := bar.position + Vector2(35, 38 if gem else 35)
	var c := Sprite2D.new()
	c.texture = GEM_TEX if gem else COIN_FRAMES[0]
	c.z_index = 60
	c.position = from
	c.scale = Vector2.ZERO
	add_child(c)
	var base: float = GEM_SIZE / GEM_TEX.get_height() if gem else COIN_SIZE / (COIN_FRAMES[0] as Texture2D).get_width()
	# Pop out a little away from the start first, then curve up to the bar.
	var out := from + Vector2(randf_range(-70.0, 70.0), randf_range(-60.0, 10.0))
	var mid := (out + to) / 2.0
	var bend := (to - out).orthogonal().normalized() * randf_range(60.0, 140.0) * (1.0 if randf() < 0.5 else -1.0)
	var ctrl := mid + bend
	var spin0 := randi() % 4
	var tw := c.create_tween()
	tw.tween_interval(delay)
	tw.tween_property(c, "scale", Vector2.ONE * base, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(c, "position", out, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(t: float) -> void:
		var e := t * t * (3.0 - 2.0 * t)
		var a := out.lerp(ctrl, e)
		var b := ctrl.lerp(to, e)
		c.position = a.lerp(b, e)
		var sc := base * (1.0 + 0.15 * sin(PI * t) - 0.2 * t)
		if gem:
			# A gem turns by squeezing its width, catching the light.
			c.scale = Vector2(sc * (0.55 + 0.45 * absf(cos((spin0 + t * COIN_FLY * 9.0) * PI))), sc)
		else:
			c.texture = COIN_FRAMES[(spin0 + int(t * COIN_FLY * 16.0)) % 4]
			c.scale = Vector2.ONE * sc, 0.0, 1.0, COIN_FLY)
	tw.tween_callback(func() -> void:
		c.queue_free()
		_coin_land(to, share, gem)
		landed.call())


## A coin arrives: count it, flash a warm highlight over the bar's coin and bump the bar.
func _coin_land(at: Vector2, share: int, gem := false) -> void:
	if gem:
		_gems_flying = maxi(_gems_flying - share, 0)
		$GemBar/Gems.text = str(gems - _gems_flying)
	else:
		_gold_flying = maxi(_gold_flying - share, 0)
		gold_lbl.text = str(gold - _gold_flying)
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	var g := Sprite2D.new()
	g.texture = LightningStrike._soft_dot()
	g.material = add
	g.modulate = Color(0.45, 1.0, 0.6, 0.9) if gem else Color(1.0, 0.8, 0.35, 0.9)
	g.position = at
	g.scale = Vector2.ONE * 3.0
	g.z_index = 61
	add_child(g)
	var gt := g.create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	gt.tween_property(g, "scale", Vector2.ONE * 7.0, 0.25)
	gt.tween_property(g, "modulate:a", 0.0, 0.3)
	gt.chain().tween_callback(g.queue_free)
	# A short bright glint across the coin.
	var s := Sprite2D.new()
	s.texture = LightningStrike._soft_dot()
	s.material = add
	s.modulate = Color(1, 1, 0.9, 1)
	s.position = at
	s.scale = Vector2(9.0, 0.35)
	s.z_index = 62
	add_child(s)
	var st := s.create_tween().set_parallel()
	st.tween_property(s, "scale", Vector2(0.5, 0.2), 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	st.tween_property(s, "modulate:a", 0.0, 0.22)
	st.chain().tween_callback(s.queue_free)
	var bar: Control = $GemBar if gem else $GoldBar
	bar.pivot_offset = bar.size / 2.0
	var bt := bar.create_tween()
	bt.tween_property(bar, "scale", Vector2.ONE * 1.1, 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	bt.tween_property(bar, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Bảo takes damage: camera shake and the screen goes red. The red is a vignette (strong at the
## edges, light in the middle) that hits at once, pulses once and fades.
func _player_hurt() -> void:
	shake(16.0)
	if not hurt.material:
		var sh := Shader.new()
		sh.code = """
shader_type canvas_item;
uniform vec4 tint : source_color = vec4(0.9, 0.05, 0.03, 1.0);
uniform vec2 rect_pos = vec2(-200.0, -200.0);
uniform vec2 screen = vec2(720.0, 1280.0);
varying vec2 local;
void vertex() {
	local = VERTEX;
}
void fragment() {
	// Position on the 720x1280 screen (the rect overhangs it so camera shake never shows an edge).
	vec2 s = (local + rect_pos) / screen;
	// Only a glow along the screen edges: strongest right at each edge, gone EDGE_W in
	// (90 screen px wide, the same on all four sides).
	vec2 px = s * screen;
	float d = min(min(px.x, screen.x - px.x), min(px.y, screen.y - px.y));
	float edge = 1.0 - smoothstep(0.0, 90.0, d);
	COLOR = vec4(tint.rgb, edge * edge * 0.75 * tint.a);
}
"""
		var mat := ShaderMaterial.new()
		mat.shader = sh
		mat.set_shader_parameter("rect_pos", hurt.position)
		hurt.material = mat
		# Under the hit effects, so sparks and the bolt stay bright on top of the red.
		move_child(hurt, fx.get_index())
	hurt.modulate.a = 1.0
	var tw := create_tween()
	# Half as long as before (0.35 s → 0.175 s).
	tw.tween_property(hurt, "modulate:a", 0.55, 0.03)
	tw.tween_property(hurt, "modulate:a", 0.85, 0.02)
	tw.tween_property(hurt, "modulate:a", 0.0, 0.125).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


# ---------- VFX helpers (all built in code, no assets needed) ----------

## Burst of square sparks that fall with gravity.
func sparks(pos: Vector2, from: Color, to: Color, amount := 28) -> void:
	var p := CPUParticles2D.new()
	p.one_shot = true
	p.amount = amount
	p.lifetime = 0.65
	p.explosiveness = 1.0
	p.spread = 180.0
	p.initial_velocity_min = 220.0
	p.initial_velocity_max = 560.0
	p.gravity = Vector2(0, 1100)
	p.damping_min = 60.0
	p.damping_max = 140.0
	p.scale_amount_min = 5.0
	p.scale_amount_max = 12.0
	var g := Gradient.new()
	g.set_color(0, from)
	g.set_color(1, to)
	p.color_ramp = g
	p.position = pos
	fx.add_child(p)
	p.emitting = true
	get_tree().create_timer(1.0).timeout.connect(p.queue_free)


## Expanding ring.
func ring(pos: Vector2, col: Color) -> void:
	var l := Line2D.new()
	for i in 33:
		l.add_point(Vector2.from_angle(i * TAU / 32.0) * 60.0)
	l.width = 8.0
	l.default_color = col
	l.position = pos
	l.scale = Vector2(0.3, 0.3)
	fx.add_child(l)
	var tw := create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "scale", Vector2(2.0, 2.0), 0.35)
	tw.tween_property(l, "modulate:a", 0.0, 0.35)
	tw.chain().tween_callback(l.queue_free)


## White puffs for a physical hit: a few big soft blobs at the centre and small dots flying out.
## More dots for bigger hits.
func puffs(pos: Vector2, dmg: int) -> void:
	for i in 5:
		var a := randf() * TAU
		var r := randf_range(34.0, 54.0)
		var b := _dot(pos + Vector2.from_angle(a) * 30.0, r)
		b.scale = Vector2(0.4, 0.4)
		var tw := create_tween()
		tw.tween_property(b, "scale", Vector2.ONE, 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(b, "position", b.position + Vector2.from_angle(a) * 40.0, randf_range(0.22, 0.32)).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(b, "scale", Vector2.ZERO, randf_range(0.22, 0.32)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(b.queue_free)
	var k := mini(14, 8 + dmg / 5)
	for i in k:
		var a := i * TAU / k + randf_range(-0.25, 0.25)
		var d := randf_range(150.0, 270.0)
		var b := _dot(pos, randf_range(7.0, 15.0))
		var t := randf_range(0.38, 0.58)
		var tw := create_tween().set_parallel()
		tw.tween_property(b, "position", pos + Vector2(cos(a), sin(a) * 0.8) * d, t).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(b, "scale", Vector2.ZERO, t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.chain().tween_callback(b.queue_free)


func _dot(pos: Vector2, r: float) -> Polygon2D:
	var pts := PackedVector2Array()
	for i in 20:
		pts.append(Vector2.from_angle(i * TAU / 20.0) * r)
	var p := Polygon2D.new()
	p.polygon = pts
	p.color = Color.WHITE
	p.position = pos
	fx.add_child(p)
	return p


## Damage number in a red rounded badge: pops in with a tilt, settles, drifts up and fades.
func dmg_badge(pos: Vector2, text: String) -> void:
	var box := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("e5483b")
	sb.set_corner_radius_all(26)
	sb.set_border_width_all(4)
	sb.border_color = Color.WHITE
	sb.shadow_color = Color(0.45, 0.08, 0.05, 0.9)
	sb.shadow_offset = Vector2(0, 6)
	sb.shadow_size = 1
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 0
	sb.content_margin_bottom = 4
	box.add_theme_stylebox_override("panel", sb)
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_override("font", FONT)
	lb.add_theme_font_size_override("font_size", 62)
	lb.add_theme_color_override("font_color", Color.WHITE)
	box.add_child(lb)
	fx.add_child(box)
	box.reset_size()
	box.position = pos - box.size / 2.0
	box.pivot_offset = Vector2(box.size.x / 2.0, box.size.y)
	box.scale = Vector2(0.2, 0.2)
	box.rotation = deg_to_rad(-12)
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(box, "scale", Vector2(1.35, 1.35), 0.1)
	tw.parallel().tween_property(box, "rotation", deg_to_rad(5), 0.1)
	tw.parallel().tween_property(box, "position:y", box.position.y - 26, 0.1)
	tw.tween_property(box, "scale", Vector2.ONE, 0.14)
	tw.parallel().tween_property(box, "rotation", deg_to_rad(-2), 0.14)
	tw.tween_interval(0.35)
	tw.tween_property(box, "position:y", box.position.y - 60, 0.35).set_trans(Tween.TRANS_QUAD)
	tw.parallel().tween_property(box, "modulate:a", 0.0, 0.35)
	tw.tween_callback(box.queue_free)


## Quick white diagonal slash that grows across the target then fades.
func slash(pos: Vector2) -> void:
	var l := Line2D.new()
	l.points = PackedVector2Array([Vector2(-130, -110), Vector2(130, 110)])
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0))
	curve.add_point(Vector2(0.5, 1))
	curve.add_point(Vector2(1, 0))
	l.width = 26.0
	l.width_curve = curve
	l.default_color = Color(1, 1, 1, 0.95)
	l.position = pos
	l.scale = Vector2(0.2, 0.2)
	fx.add_child(l)
	var tw := create_tween()
	tw.tween_property(l, "scale", Vector2(1.1, 1.1), 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.18)
	tw.tween_callback(l.queue_free)


## Number or word that pops, floats up and fades.
## +N / -N for a bar (HP, block, gold, gems): pops up on the bar itself and floats up until its
## bottom sits BAR_TEXT_GAP px above the bar's top edge, holds a moment, then fades.
const BAR_TEXT_GAP := 10.0

func bar_text(bar: Control, text: String, col: Color, size := 40) -> void:
	var r := bar.get_global_rect()
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_override("font", FONT)
	lb.add_theme_font_size_override("font_size", size)
	lb.add_theme_color_override("font_color", col)
	lb.add_theme_color_override("font_outline_color", Color(0.1, 0.07, 0.06))
	lb.add_theme_constant_override("outline_size", 12)
	fx.add_child(lb)
	lb.reset_size()
	lb.position = r.get_center() - lb.size / 2.0
	lb.pivot_offset = lb.size / 2.0
	lb.scale = Vector2(0.4, 0.4)
	var end_y := r.position.y - BAR_TEXT_GAP - lb.size.y
	var tw := create_tween()
	tw.tween_property(lb, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(lb, "position:y", end_y, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.35)
	tw.tween_property(lb, "modulate:a", 0.0, 0.3)
	tw.tween_callback(lb.queue_free)


func float_text(pos: Vector2, text: String, col: Color, size := 36, rise := 70.0) -> void:
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_override("font", FONT)
	lb.add_theme_font_size_override("font_size", size)
	lb.add_theme_color_override("font_color", col)
	lb.add_theme_color_override("font_outline_color", Color(0.1, 0.07, 0.06))
	lb.add_theme_constant_override("outline_size", 12)
	fx.add_child(lb)
	lb.reset_size()
	lb.position = pos - lb.size / 2.0
	lb.pivot_offset = lb.size / 2.0
	lb.scale = Vector2(0.4, 0.4)
	var tw := create_tween()
	tw.tween_property(lb, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(lb, "position:y", lb.position.y - rise, 0.7).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(lb, "modulate:a", 0.0, 0.7).set_delay(0.25)
	tw.tween_callback(lb.queue_free)


## Camera shake that decays over a few steps.
func shake(amount: float) -> void:
	if shot_dir == "":
		if Settings.opt("vibrate") and amount >= 8.0:
			Input.vibrate_handheld(int(20 + amount * 3))
		if not Settings.opt("shake"):
			return
	var tw := create_tween()
	for i in 6:
		var k := amount * (1.0 - i / 6.0)
		tw.tween_property(cam, "offset", Vector2(randf_range(-k, k), randf_range(-k, k)), 0.03)
	tw.tween_property(cam, "offset", Vector2.ZERO, 0.04)


# ---------- self test: play a few turns and save screenshots ----------

func _autotest() -> void:
	DirAccess.make_dir_recursive_absolute(shot_dir)
	_shots_loop()
	await _intro()
	await player_turn()
	if "--poison" in OS.get_cmdline_user_args():
		await get_tree().create_timer(0.6).timeout
		add_poison(3)
		await get_tree().create_timer(0.8).timeout
		add_poison(3)
	await get_tree().create_timer(0.8).timeout
	# Review screen: open it, turn the first die with a fake drag, close it.
	if "--rowtest" in OS.get_cmdline_user_args():
		# Row layout: 10 icons, one at a time, then a snapshot.
		await open_tray()
		for k in ["kiem", "hoi", "hut", "doc", "kiem", "kiem", "khien", "xu", "phep", "bomb", "set", "choang", "kiem", "kiem", "kiem", "hut", "hoi", "doc"]:
			_row_add(k)
			await get_tree().create_timer(0.3).timeout
		_snap("rowtest")
		await close_tray()
		_row_clear()
	if "--shoptest" in OS.get_cmdline_user_args():
		# Shop only: open it, snapshot, read stall 0 and 3, snapshot, quit.
		gold += 40
		busy = true
		btn.visible = false
		var shop := Shop.new()
		add_child(shop)
		shop.open(self)
		await get_tree().create_timer(0.6).timeout
		_snap("shop")
		shop._select(0)
		await get_tree().create_timer(0.5).timeout
		_snap("shop_sel0")
		shop._select(4)
		await get_tree().create_timer(0.5).timeout
		_snap("shop_sel4")
		# Forge view: put a Forge on stall 1, open it, read a face, forge it, back to the shop.
		gold += 40
		shop.stock[1] = "forge"
		shop._redraw()
		shop._buy(1)
		await get_tree().create_timer(0.5).timeout
		_snap("forge")
		var fk: String = shop._forge_kinds()[0]
		shop._forge_select(fk)
		await get_tree().create_timer(0.5).timeout
		_snap("forge_sel")
		shop._forge_buy(fk)
		await get_tree().create_timer(1.5).timeout
		_snap("shop_after_forge")
		print("[test] forge %s -> lv %d, gold %d" % [fk, lv.get(fk, 0), gold])
		# Carve screen: buy the first face on sale, pick die 0.
		for i in shop.stock.size():
			if shop.stock[i].begins_with("face:"):
				shop._buy(i)
				await get_tree().create_timer(0.8).timeout
				shop._carve_focus(0)
				await get_tree().create_timer(0.3).timeout
				shop.carve_pick(0)
				await get_tree().create_timer(0.5).timeout
				_snap("shop_carve")
				shop._carve_focus(2)
				get_tree().create_timer(0.2).timeout.connect(_snap.bind("shop_carve_move"))
				await get_tree().create_timer(0.6).timeout
				shop.carve_pick(2)
				await get_tree().create_timer(0.5).timeout
				_snap("shop_carve2")
				# Make sure the picked face differs from the new one, so CARVE is allowed.
				var slot: int = dice_faces[2].find(dice_faces[2].filter(func(x): return x != shop._cv_face)[0])
				shop._cv_dice[2].snap_to(slot, Dice3D.VIEW_TURN)
				shop._cv_dice[2].highlight_face(slot)
				shop._cv_slot = slot
				shop._carve_update()
				await get_tree().create_timer(0.4).timeout
				shop._carve_confirm()
				await get_tree().create_timer(1.2).timeout
				_snap("shop_after_carve")
				break
		get_tree().quit()
		return
	if "--healtest" in OS.get_cmdline_user_args():
		# Foe heal, then Bảo heal, each from a dented bar.
		f["hp"] = maxi(f["hp"] - 8, 1)
		hp = maxi(hp - 20, 1)
		_refresh(false)
		await get_tree().create_timer(0.3).timeout
		await _heal_foe_fx()
		f["hp"] = mini(f["hp"] + 8, f["max"])
		_refresh()
		foe_bar.heal_glow()
		await get_tree().create_timer(1.6).timeout
		heal(12)
		await get_tree().create_timer(1.8).timeout
	# --fxpanel presses every VFX test button in turn, snapshot after each;
	# --fx="Poison me,Psn tick me" presses only those (quick check of the effect being worked on).
	var only: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fx="):
			only = a.get_slice("=", 1).split(",")
	if "--fxpanel" in OS.get_cmdline_user_args() or not only.is_empty():
		for bt in fx_panel.get_children():
			if not only.is_empty() and not bt.text in only:
				continue
			print("[fxpanel] ", bt.text)
			bt.pressed.emit()
			await get_tree().create_timer(0.25).timeout
			_snap("fxpanel_" + bt.text.replace(" ", "_").replace(".", ""))
			while _fx_running:
				await get_tree().process_frame
			await get_tree().create_timer(0.3).timeout
		print("[fxpanel] foe %d/%d, Bảo %d/%d, gold %d" % [f["hp"], f["max"], hp, hp_max, gold])
	if "--menutest" in OS.get_cmdline_user_args():
		# Menu: open, Options (Settings over it) and back, Main Menu note, New game (asks, then restarts), Resume.
		while busy or not btn.visible:
			await get_tree().process_frame
		gold = 99
		_open_menu()
		await get_tree().create_timer(0.5).timeout
		_snap("menu_open")
		pause_ui.pick(2)
		await get_tree().create_timer(0.4).timeout
		_snap("menu_options")
		settings_ui.close()
		await get_tree().create_timer(0.4).timeout
		pause_ui.pick(3)
		await get_tree().create_timer(0.2).timeout
		_snap("menu_mainmenu")
		pause_ui.pick(1)
		await get_tree().create_timer(0.2).timeout
		_snap("menu_newgame_ask")
		pause_ui.pick(1)
		await get_tree().create_timer(0.6).timeout
		_snap("menu_newgame")
		while busy or not btn.visible:
			await get_tree().process_frame
		print("[menu] after new game: step %d, gold %d, hp %d/%d" % [step, gold, hp, hp_max])
		_open_menu()
		await get_tree().create_timer(0.4).timeout
		pause_ui.pick(0)
		await get_tree().create_timer(0.4).timeout
		_snap("menu_resumed")
	if "--settingstest" in OS.get_cmdline_user_args():
		# Settings: open, snapshot, flip the demo switch twice (snapshots), close.
		var keep := demo_ui
		_open_settings()
		await get_tree().create_timer(0.4).timeout
		_snap("settings_open")
		settings_ui.demo_ui = not settings_ui.demo_ui
		settings_ui._set_switch(settings_ui.demo_ui, true)
		_set_demo_ui(settings_ui.demo_ui)
		await get_tree().create_timer(0.4).timeout
		_snap("settings_off")
		settings_ui.close()
		await get_tree().create_timer(0.4).timeout
		_snap("settings_closed")
		print("[settings] demo buttons visible: ", fx_panel.visible)
		_set_demo_ui(keep)
	if "--upgradetest" in OS.get_cmdline_user_args():
		# Shop -> ENCHANT; read a card, buy Max HP, Physical Damage, Free Refresh, Extra Die x3
		# (the third fails); scroll; refund (ask, confirm); new run has 5 dice; Luck turns a triple.
		gems = 200
		meta_lv = {}
		meta_spent = 0
		busy = true
		btn.visible = false
		var shop := Shop.new()
		add_child(shop)
		shop.open(self)
		await get_tree().create_timer(0.6).timeout
		_snap("upg_shop")
		shop._set_view("enchant")
		await get_tree().create_timer(0.4).timeout
		_snap("upg_open")
		var hp0 := hp_max
		var kv0 := face_val("kiem")
		for id in ["hp", "phys", "reroll", "dice", "dice", "dice"]:
			print("[upgrade] buy %s: %s" % [id, shop.ench_buy(id)])
		# Real taps (mouse events through the viewport): read a card, buy from its plank, read another.
		for tgt in [shop._ench_card("hp"), shop._ench_plank("hp"), shop._ench_card("pierce"), shop._ench_plank("heal")]:
			await _tap_at(tgt.get_global_rect().get_center())
			print("[upgrade] tap -> ", shop.bubble_name.text, " | gems ", gems)
		shop._ench_select("hp")
		_sync_dice()
		print("[upgrade] next foe dice: ", tray3d.dice.size(), " faces rows: ", dice_faces.size(), " frame count: ", $DiceFrame/Count.text)
		await get_tree().create_timer(0.4).timeout
		_snap("upg_bought")
		print("[upgrade] gems %d, spent %d, lv %s, hp_max %d -> %d, kiem %.1f -> %.1f, forge price %d, free refresh %d" % [gems, meta_spent, meta_lv, hp0, hp_max, kv0, face_val("kiem"), price(18), shop.free_refresh])
		shop._ench_view.scroll_vertical = 400
		await get_tree().create_timer(0.3).timeout
		_snap("upg_scrolled")
		shop._on_refund()
		await get_tree().create_timer(0.3).timeout
		_snap("upg_refund_ask")
		var keep_lv := meta_lv.duplicate()
		var keep_spent := meta_spent
		shop._on_refund()
		await get_tree().create_timer(0.3).timeout
		_snap("upg_refunded")
		print("[upgrade] after refund: gems %d, spent %d, lv %s, hp_max %d" % [gems, meta_spent, meta_lv, hp_max])
		_sync_dice()
		print("[upgrade] next foe dice after refund: ", tray3d.dice.size(), " frame count: ", $DiceFrame/Count.text)
		shop._set_view("shop")
		shop._select(5)
		await get_tree().create_timer(0.4).timeout
		_snap("upg_shop_back")
		shop.queue_free()
		busy = false
		btn.visible = true
		# Back to the bought levels; a new run gets 3 + 2 dice.
		meta_lv = keep_lv
		meta_spent = keep_spent
		_reset_dice()
		print("[upgrade] new run dice: ", tray3d.dice.size(), " faces rows: ", dice_faces.size())
		open_review()
		await get_tree().create_timer(0.6).timeout
		_snap("upg_review5")
		await close_review()
		meta_lv["luck"] = 13  # 104%: always lucky, for the test
		for n in 3:
			await open_tray()
			await tray3d.roll()
			await _luck_turn()
			print("[luck] tops ", tray3d.results())
			_snap("upg_luck_%d" % n)
			await close_tray()
	if "--combotest" in OS.get_cmdline_user_args():
		# Each tier of the set celebration on a full tray, with a snapshot series.
		await open_tray()
		await tray3d.roll()
		_slot_dice = tray3d.dice_left_to_right()
		for m in [[3.0, 3.0, 3.0], [4.0, 4.0, 4.0], [5.0, 5.0, 5.0]]:
			await _combo_burst(m)
			await get_tree().create_timer(0.8).timeout
		await close_tray()
	print("[test] review")
	_on_dice_frame()
	await get_tree().create_timer(0.4).timeout
	_snap("review")
	var d: Dice3D = review_dice.get_child(0)
	for k in 20:
		d.drag(Vector2(9, 4))
		await get_tree().process_frame
	await get_tree().create_timer(0.4).timeout
	await close_review()
	# --fights=N plays N fights in a row (default 1), up to 12 rolls each.
	var fights := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fights="):
			fights = int(a.get_slice("=", 1))
	for n in fights:
		print("[fight] step %d: %s, %d máu, đòn %s" % [step, f["n"], f["max"], str(f["p"])])
		for i in 12:
			if won or lost:
				break
			await get_tree().create_timer(0.5).timeout
			await roll()
			await get_tree().create_timer(0.6).timeout
		print("[fight] %s sau %d lượt. Bảo %d/%d máu, %d xu" % ["THẮNG" if won else ("THUA" if lost else "CHƯA XONG"), turns, hp, hp_max, gold])
		if n < fights - 1 and won:
			await get_tree().create_timer(1.0).timeout
			await _test_shop()
		elif n < fights - 1 and lost:
			_next_fight()
	await get_tree().create_timer(0.5).timeout
	get_tree().quit()


## Shop self test: read a stall, buy what we can afford, try the forge, then go on.
## Wanderer test (-- --autotest=<dir> --storytest): meet him 8 times; who the story is about,
## the passage, the gift. Snapshots of the opening line, a lore page and the gift.
func _story_test() -> void:
	DirAccess.make_dir_recursive_absolute(shot_dir)
	await get_tree().create_timer(2.5).timeout
	gold = 10
	hp = 30
	for r in 8:
		var s := Npc.new()
		add_child(s)
		s.open_npc(self, "story")
		await get_tree().create_timer(0.45).timeout
		if r == 0:
			_snap("story_0open")
		s._next_line()
		await get_tree().create_timer(0.3).timeout
		if r == 0:
			_snap("story_1lore")
		while s.phase == "talk":
			s._next_line()
		await get_tree().create_timer(0.4).timeout
		if r == 0:
			_snap("story_2gift")
		if r == 0:
			# First one: the world story, to see him vanish.
			pass
		if s._borrow == "world":
			await get_tree().create_timer(1.2).timeout
			_snap("story_world_%d" % r)
			print("[story] about world | ", " ".join(s._lore), " | no gift, gone: keeper alpha ", s.keeper.modulate.a, " | gold ", gold, " hp ", hp)
			s._on_right()
			await s.done
			continue
		var g: String = s.stock[1]
		s._buy(1)
		await get_tree().create_timer(0.3).timeout
		print("[story] about ", s._borrow, " | ", " ".join(s._lore), " | gift ", g, " | gold ", gold, " hp ", hp, "/", hp_max, " pending ", pending)
		s._on_right()
		await s.done
	get_tree().quit()


## Progress test (-- --autotest=<dir> --progresstest): fake a few runs into a test save, open the
## menu, then Progress; snapshots at the top, after tapping a face, and scrolled down.
func _progress_test() -> void:
	DirAccess.make_dir_recursive_absolute(shot_dir)
	await get_tree().create_timer(2.5).timeout
	for k in ["doi", "muoi", "gian", "quat", "chutro"]:
		Progress.record("seen", k)
		Progress.record("win", k, k == "chutro")
	Progress.record("win", "doi")
	Progress.record("best", 5)
	Progress.record("death")
	Progress.record("run")
	Progress.record("devil", true)
	Progress.record("devil", false)
	tier = 5
	Progress.record("faces", unlocked())
	_open_menu()
	await get_tree().create_timer(0.5).timeout
	_snap("progress_menu")
	pause_ui.pick(2)
	await get_tree().create_timer(0.6).timeout
	_snap("progress_top")
	var p: Node = get_children().filter(func(c): return c is Progress)[0]
	print("[progress] ", Progress.load_data())
	var sc: ScrollContainer = p._panel.get_children().filter(func(c): return c is ScrollContainer)[0]
	var cells := sc.get_child(0).get_children().filter(func(c): return c is Button)
	cells[12].pressed.emit()
	await get_tree().create_timer(0.3).timeout
	_snap("progress_face")
	sc.scroll_vertical = 2000
	cells[-1].pressed.emit()
	await get_tree().create_timer(0.4).timeout
	_snap("progress_foes")
	get_tree().quit()


## New faces test (-- --autotest=<dir> --facetest): unlock order, a few rows of new faces fired
## straight through resolve (foe with lots of HP), then the shop with the new faces on sale.
func _face_test() -> void:
	DirAccess.make_dir_recursive_absolute(shot_dir)
	await get_tree().create_timer(2.5).timeout
	for t in Data.UNLOCKS.size() + 1:
		tier = t
		print("[face] after win ", t, ": ", unlocked())
	f["hp"] = 900
	f["max"] = 900
	hp = 50
	busy = true
	btn.visible = false
	for row in [["tangvl", "kiem", "daodoc", "bua", "bien"], ["tangphep", "phep", "dua", "chieng", "chieng"],
			["chuy", "bien", "bien", "chieng", "chieng", "chieng"], ["tangvl", "tangvl", "tangvl", "kiem"]]:
		var hp0: int = f["hp"]
		var me := hp
		turns += 1
		await resolve(row)
		print("[face] ", row, " -> foe -", hp0 - f["hp"], " psn ", f["psn"], " stun ", f.get("stun", false), " | Bảo ", me, " -> ", hp)
		set_foe_stun(false)
		f["psn"] = []
		f["hp"] = 900
		hp = 50
		lost = false
		won = false
		busy = true
		await get_tree().create_timer(0.5).timeout
	fresh = ["daodoc", "bua", "dua", "chieng", "chuy"]
	gold = 200
	var s := Shop.new()
	add_child(s)
	s.open(self)
	await get_tree().create_timer(0.6).timeout
	s._select(0)
	await get_tree().create_timer(0.4).timeout
	_snap("face_shop")
	s._select(4)
	await get_tree().create_timer(0.4).timeout
	_snap("face_shop_chuy")
	get_tree().quit()


## NPC test (-- --autotest=<dir> --npctest): every NPC in turn, talk, act, leave; snapshots of each.
func _npc_test() -> void:
	DirAccess.make_dir_recursive_absolute(shot_dir)
	await get_tree().create_timer(0.5).timeout
	tier = 3
	gold = 100
	hp = 30
	_refresh(false)
	for kind in ["smith", "story", "doctor", "weapons", "scammer", "devil"]:
		var s := Npc.new()
		add_child(s)
		s.open_npc(self, kind)
		await get_tree().create_timer(0.5).timeout
		_snap("npc_%s_0talk" % kind)
		for i in 10:
			if s.phase != "talk":
				break
			s._next_line()
			await get_tree().create_timer(0.15).timeout
		await get_tree().create_timer(0.4).timeout
		print("[npc] ", kind, " stock ", s.stock, " phase ", s.phase)
		_snap("npc_%s_1act" % kind)
		match kind:
			"smith":
				s._select(0)
				s._buy(0)
				await get_tree().create_timer(0.6).timeout
				_snap("npc_smith_2up")
				var fi: int = s.stock.find("forge")
				s._buy(fi)
				await get_tree().create_timer(0.5).timeout
				_snap("npc_smith_3forge")
				s._forge(fi, s._forge_kinds()[0])
				await get_tree().create_timer(1.4).timeout
				_snap("npc_smith_4done")
				print("[npc] smith lv ", lv, " gold ", gold)
			"story" when s._borrow == "world":
				print("[npc] story about the world: no gift, he vanished")
			"story":
				s._select(1)
				await get_tree().create_timer(0.3).timeout
				_snap("npc_story_2gift")
				s._buy(1)
				await get_tree().create_timer(0.6).timeout
				_snap("npc_story_3taken")
				print("[npc] story from ", s._borrow, " gift ", s.stock[1], " pending ", pending, " lv ", lv, " hp ", hp, "/", hp_max)
			"doctor":
				_snap("npc_doctor_1menu")
				s._pick_treatment(1)
				await get_tree().create_timer(0.4).timeout
				_snap("npc_doctor_2game")
				# Stop once in the green (the test hits on purpose).
				var t := 0.0
				while t < 3.0:
					var x: float = Npc.GAME_BAR.position.x + s.needle_at() * Npc.GAME_BAR.size.x
					if x > s._zone.position.x + 20 and x < s._zone.position.x + s._zone.size.x - 20:
						break
					await get_tree().process_frame
					t += get_process_delta_time()
				s._on_left()
				await get_tree().create_timer(0.5).timeout
				_snap("npc_doctor_3result")
			"weapons":
				s._select(1)
				s._buy(1)
				s._buy(2)
				await get_tree().create_timer(0.6).timeout
				_snap("npc_weapons_2bought")
				print("[npc] weapons pending ", pending, " gold ", gold)
			"scammer":
				print("[npc] scammer gold ", gold)
			"devil":
				print("[npc] devil die ", s._die)
		if kind == "devil":
			s._on_left()
			await s.done
			print("[npc] devil result ", s.result)
			pending = {}
			_start_duel(s.result["die"])
			await get_tree().create_timer(3.0).timeout
			_snap("npc_devil_2duel")
			# Lose on purpose: the bad die comes.
			hp = 0
			lost = true
			_on_lost()
			await get_tree().create_timer(1.2).timeout
			var d: Node = get_children().filter(func(c): return c is Npc)[-1]
			d._next_line()
			await get_tree().create_timer(0.6).timeout
			_snap("npc_devil_3baddie")
			print("[npc] dice after devil ", dice_faces, " hp ", hp)
			pending = {"na": 1, "rua": 1, "dep": 1, "xit": 1}
			test_foe_hp = 600
			d._on_right()
			await d.done
			await get_tree().create_timer(0.3).timeout
			break
		s._on_right()
		await s.done
		await get_tree().create_timer(0.3).timeout
	# The next fight (after the Devil): start-of-fight weapons, then cursed faces.
	while busy or not btn.visible:
		await get_tree().process_frame
	_snap("npc_weapons_fight")
	f["hp"] = 999
	f["max"] = 999
	busy = true
	hp = 40
	block = 3
	await resolve(["x_kiem", "x_phep", "x_doc", "x_choang"])
	_snap("npc_cursed_after")
	print("[npc] after cursed hp ", hp, " block ", block, " psn ", p_psn, " stun ", p_stun)
	get_tree().quit()


## Relic test (-- --autotest=<dir> --relictest): relic stall in the Shop, the Mystery Merchant
## (rare relic + box), then a fight with relics on (block, drum, Whetstone, Lantern), then the
## Silver Bangle saving Bảo from poison. Snapshots relic_*.
func _relic_test() -> void:
	DirAccess.make_dir_recursive_absolute(shot_dir)
	await get_tree().create_timer(0.5).timeout
	tier = 3
	gold = 300
	_refresh(false)
	# Shop: how often a relic stall comes up, never two in one stock.
	var s := Shop.new()
	add_child(s)
	s.open(self)
	var with_relic := 0
	var most := 0
	for n in 300:
		s._roll_stock()
		var c: int = s.stock.filter(func(x): return x.begins_with("relic:")).size()
		with_relic += 1 if c > 0 else 0
		most = maxi(most, c)
	print("[relic] shop stocks with a relic: %d/300, most in one stock: %d" % [with_relic, most])
	s.stock[2] = "relic:damai"
	s.sold[2] = false
	s._redraw()
	s._select(2)
	await get_tree().create_timer(0.5).timeout
	_snap("relic_shop_sel")
	s._buy(2)
	await get_tree().create_timer(0.5).timeout
	_snap("relic_shop_bought")
	print("[relic] shop bought: ", relics, " gold ", gold, " | ", s.bubble_text.text)
	s._on_right()
	await s.done
	# Mystery Merchant.
	var m := Npc.new()
	add_child(m)
	m.open_npc(self, "mystery")
	await get_tree().create_timer(0.4).timeout
	_snap("relic_mystery_talk")
	for i in 10:
		if m.phase != "talk":
			break
		m._next_line()
		await get_tree().create_timer(0.1).timeout
	await get_tree().create_timer(0.4).timeout
	_snap("relic_mystery_act")
	print("[relic] mystery stock ", m.stock)
	m._select(0)
	await get_tree().create_timer(0.3).timeout
	_snap("relic_mystery_sel")
	m._buy(0)
	var bi: int = m.stock.find("box")
	m._select(bi)
	await get_tree().create_timer(0.3).timeout
	_snap("relic_mystery_box_sel")
	m._buy(bi)
	await get_tree().create_timer(0.15).timeout
	_snap("relic_mystery_box_open")
	await get_tree().create_timer(0.8).timeout
	_snap("relic_mystery_bought")
	print("[relic] mystery bought: ", relics, " gold ", gold, " stock ", m.stock, " | ", m.bubble_text.text)
	m._on_right()
	await m.done
	# Fight with relics on.
	relics = []
	for k in ["nonla", "trongdong", "damai", "denongsao", "vongbac", "ongheo"]:
		add_relic(k)
	test_foe_hp = 200
	_begin_fight()
	while busy or not btn.visible:
		await get_tree().process_frame
	_snap("relic_fight")
	print("[relic] fight start: block %d, foe hp %d/%d, sword %s, set of 3 x%s" % [block, f["hp"], f["max"], face_val("kiem"), _mult(3)])
	say = ""
	relic_row.get_child(2).pressed.emit()
	print("[relic] tap icon: ", say)
	# Silver Bangle: poison would kill Bảo, the bangle keeps him at 1 HP and breaks.
	hp = 2
	p_psn = [{"d": 9, "r": 2}]
	await _player_poison_tick()
	_snap("relic_bangle")
	await get_tree().create_timer(0.6).timeout
	print("[relic] bangle: hp %d, lost %s, relics %s" % [hp, lost, relics])
	_snap("relic_bangle_after")
	get_tree().quit()


func _test_shop() -> void:
	gold += 40
	busy = true
	btn.visible = false
	var s := Shop.new()
	add_child(s)
	s.open(self)
	_clear_win_panel()
	await get_tree().create_timer(0.6).timeout
	print("[shop] stock ", s.stock)
	_snap("shop")
	s._select(0)
	await get_tree().create_timer(0.5).timeout
	_snap("shop_info")
	for i in s.stock.size():
		var k: String = s.stock[i]
		if not s.sold[i] and gold >= s._info(k)["price"] and not s._blocked(k):
			s._buy(i)
			await get_tree().create_timer(0.6).timeout
			if k == "forge":
				await get_tree().create_timer(0.4).timeout
				s._forge(i, "kiem")
				await get_tree().create_timer(0.4).timeout
			elif k.begins_with("face:"):
				await get_tree().create_timer(0.6).timeout
				# Turn the picked die a bit with a fake drag, pick it, snapshot the carve screen.
				var n0 := i % 3
				s._carve_focus(n0)
				for st in 12:
					s._cv_dice[n0].drag(Vector2(10, 6))
					await get_tree().process_frame
				s.carve_pick(n0)
				await get_tree().create_timer(0.4).timeout
				_snap("carve_" + k.substr(5))
				# Carve on a different die and face each time.
				s._carve_confirm()
				await get_tree().create_timer(1.2).timeout
	s._on_refresh()
	await get_tree().create_timer(0.6).timeout
	print("[shop] after refresh ", s.stock, " gold ", gold, " pending ", pending, " lv ", lv)
	print("[shop] dice ", dice_faces)
	# Make sure the start-of-fight item row gets exercised.
	pending["ran"] = pending.get("ran", 0) + 1
	pending["gay"] = pending.get("gay", 0) + 1
	var tmp := Control.new()
	s._on_next(tmp)
	await s.done
	tmp.free()
	busy = false
	await _next_fight()
	await get_tree().create_timer(2.5).timeout


## Save the last drawn frame under a name (test only).
## Press and release the left mouse button at a screen point (autotests).
func _tap_at(p: Vector2) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = p
		e.global_position = p
		get_viewport().push_input(e, true)
		await get_tree().process_frame
	await get_tree().create_timer(0.25).timeout


func _snap(n: String) -> void:
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [shot_dir, n])


func _shots_loop() -> void:
	var n := 0
	while true:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/shot_%03d.png" % [shot_dir, n])
		n += 1
		await get_tree().create_timer(0.2).timeout


func _apply_font(n: Node) -> void:
	if n is Control:
		n.add_theme_font_override("font", FONT)
	for c in n.get_children():
		_apply_font(c)
