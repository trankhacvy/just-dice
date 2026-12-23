class_name DuelBridge
extends RefCounted
## The chain client (web/src): window.duel on the web, the DiceChain plugin (android/) on Android.

const PLUGIN := "DiceChain"


## The state as JSON, or "" while the client loads.
static func snapshot() -> String:
	if OS.has_feature("web"):
		var raw = JavaScriptBridge.eval("window.duel ? window.duel.snapshot() : ''", true)
		return raw if raw is String else ""
	if Engine.has_singleton(PLUGIN):
		return Engine.get_singleton(PLUGIN).snapshot()
	return ""


static func run(action: String, args: Array) -> void:
	var call := JSON.stringify([action] + args)
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.duel.run(...%s)" % call, true)
	elif Engine.has_singleton(PLUGIN):
		Engine.get_singleton(PLUGIN).run(call)


static func copy(text: String) -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.duel.copy(%s)" % JSON.stringify(text), true)
	else:
		DisplayServer.clipboard_set(text)


static func open(url: String) -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.duel.open(%s)" % JSON.stringify(url), true)
	else:
		OS.shell_open(url)
