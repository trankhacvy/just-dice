extends RefCounted
## Saved run (the run in progress), so quitting and coming back goes on from where it was, and
## quitting to dodge a death does not work. main.gd writes a checkpoint (_save()) at each safe point:
##   map      on the map, waiting for a pick
##   node     a map node was just picked (event kind kept, so it can't be re-rolled)
##   turn     Bảo's turn, Roll button up (foe, HP, armour, poison, stun all kept). Still the save
##            while the dice fly: quitting then (crash, call) just gives the Roll button back
##   rolled   the dice stopped, result on the table: coming back loses that roll, the foe acts next
##   foe      Bảo's faces have taken effect, the foe's turn is next (no luck in it: replays the same)
##   shop     fight won, rewards given: coming back opens the shop
## Death (lost) deletes the save at once, before any animation; so does the end of the run.
## The file is encrypted with a fixed key so it can't simply be edited by hand.

const CFG := "user://run.cfg"
const KEY := "dve-run-7f3a"
const VERSION := 1

## Autotests point this to a test file so the player's run is never touched.
static var path := CFG


static func exists() -> bool:
	return not read().is_empty()


static func write(d: Dictionary) -> void:
	var c := ConfigFile.new()
	c.set_value("run", "version", VERSION)
	c.set_value("run", "data", d)
	c.save_encrypted_pass(path, KEY)


## The saved run, or {} when there is none (or it can't be read).
static func read() -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var c := ConfigFile.new()
	if c.load_encrypted_pass(path, KEY) != OK:
		return {}
	if int(c.get_value("run", "version", 0)) != VERSION:
		return {}
	var d = c.get_value("run", "data", {})
	return d if d is Dictionary else {}


static func clear() -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
