@tool
extends EditorExportPlugin

## Built by android/build.sh, not in git.
const LIBRARY := "dice_chain/bin/dice-chain.aar"


func _get_name() -> String:
	return "DiceChain"


func _supports_platform(platform: EditorExportPlatform) -> bool:
	return platform is EditorExportPlatformAndroid


func _get_android_libraries(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
	return PackedStringArray([LIBRARY])


func _get_android_dependencies(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
	return PackedStringArray(["androidx.webkit:webkit:1.14.0"])
