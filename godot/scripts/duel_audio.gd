extends Node
## Nhạc nền và tiếng động của Dice Duel (autoload "Audio").

enum Track { NONE, MENU, BATTLE }
enum Sound { CLICK, STAKE, DICE, SLASH, MAGIC, GUARD, HEAL, POISON, BOMB, HURT, MONSTER, TURN, VICTORY, DEFEAT }

## Nhạc và tiếng động tạo bằng ElevenLabs.
const DIR := "res://assets/audio/"
const TRACKS := {Track.MENU: "music/menu", Track.BATTLE: "music/battle"}
## Tên file trong sfx/.
const FILES := {
	Sound.CLICK: "click", Sound.STAKE: "stake", Sound.DICE: "dice", Sound.SLASH: "slash",
	Sound.MAGIC: "magic", Sound.GUARD: "guard", Sound.HEAL: "heal", Sound.POISON: "poison",
	Sound.BOMB: "bomb", Sound.HURT: "hurt", Sound.MONSTER: "monster", Sound.TURN: "turn",
	Sound.VICTORY: "victory", Sound.DEFEAT: "defeat",
}
## Âm không liệt kê thì phát đủ to.
const SOUND_DB := {Sound.CLICK: -10.0, Sound.DICE: -4.0, Sound.TURN: -6.0}
## Cùng một âm lặp lại sát nhau (ba viên chạm khay) chỉ phát một lần.
const SAME_SOUND_MS := 70
const SETTINGS := "user://audio.cfg"
const VOICES := 8
const MUSIC_DB := -10.0
const SILENT_DB := -40.0
const FADE_SECONDS := 1.0
const PITCH_SPREAD := 0.04

var muted := false

var _track := Track.NONE
var _music: AudioStreamPlayer
var _voices: Array[AudioStreamPlayer] = []
var _next := 0
var _played := {}


func _ready() -> void:
	for i in VOICES:
		var voice := AudioStreamPlayer.new()
		add_child(voice)
		_voices.append(voice)

	var config := ConfigFile.new()
	if config.load(SETTINGS) == OK:
		muted = config.get_value("audio", "muted", false)
	AudioServer.set_bus_mute(0, muted)


func toggle_mute() -> void:
	muted = not muted
	AudioServer.set_bus_mute(0, muted)

	var config := ConfigFile.new()
	config.set_value("audio", "muted", muted)
	config.save(SETTINGS)


## Đổi bài, bài cũ nhỏ dần. Gọi lại bài đang phát thì không làm gì.
func music(track: Track) -> void:
	if track == _track:
		return
	_track = track

	if _music:
		var old := _music
		var out := create_tween()
		out.tween_property(old, "volume_db", SILENT_DB, FADE_SECONDS)
		out.tween_callback(old.queue_free)
		_music = null
	if track == Track.NONE:
		return

	var stream: AudioStreamMP3 = load(DIR + TRACKS[track] + ".mp3")
	stream.loop = true
	_music = AudioStreamPlayer.new()
	_music.stream = stream
	_music.volume_db = SILENT_DB
	add_child(_music)
	_music.play()
	create_tween().tween_property(_music, "volume_db", MUSIC_DB, FADE_SECONDS)


func play(sound: Sound, pitch := 1.0) -> void:
	var now := Time.get_ticks_msec()
	if now - _played.get(sound, -SAME_SOUND_MS) < SAME_SOUND_MS:
		return
	_played[sound] = now

	var voice := _voices[_next]
	_next = (_next + 1) % VOICES
	voice.stream = load(DIR + "sfx/" + FILES[sound] + ".mp3")
	voice.volume_db = SOUND_DB.get(sound, 0.0)
	voice.pitch_scale = pitch * randf_range(1.0 - PITCH_SPREAD, 1.0 + PITCH_SPREAD)
	voice.play()
