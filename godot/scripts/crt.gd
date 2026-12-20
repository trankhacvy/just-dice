extends CanvasLayer
## CRT filter over everything (shaders/crt.gdshader): the top layer of the game, above the map,
## shop and main menu. Never takes taps. Shown or hidden by Settings > CRT filter
## (settings.gd calls the "crt" group when the switch changes).

const SHADER := preload("res://shaders/crt.gdshader")


func _ready() -> void:
	layer = 128
	add_to_group("crt")
	var r := ColorRect.new()
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = SHADER
	r.material = m
	add_child(r)


func set_on(on: bool) -> void:
	visible = on
