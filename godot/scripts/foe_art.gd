extends Node2D
## Stand-in foe for foes that have no cutout rig yet: the line drawing from the HTML game
## (assets/foes/art/<a>.svg), with the same calls as foe_rig.gd (pounce, hit, die) so main.gd
## can use either one. Idle is a slow bob.

signal died

var art := ""
var spr := Sprite2D.new()
var flash_mat := ShaderMaterial.new()
var t := 0.0
var atk_pos := Vector2.ZERO
var atk_scale := Vector2.ONE
var atk_rot := 0.0
var frozen := false  # hitstop: idle bob holds still
## Outline glow around the drawing (rim_glow.gd); the sprite sits inside it.
var glow := preload("res://scripts/rim_glow.gd").new()


func _ready() -> void:
	spr.texture = load("res://assets/foes/art/%s.svg" % art)
	spr.scale = Vector2.ONE * 380.0 / spr.texture.get_width()
	spr.offset = Vector2(0, -spr.texture.get_height() / 2.0)
	flash_mat.shader = preload("res://shaders/flash.gdshader")
	spr.material = flash_mat
	add_child(glow)
	glow.add_child(spr)


func _process(delta: float) -> void:
	if not frozen:
		t += delta
	var s := sin(t * TAU / 2.4)
	spr.position = atk_pos + Vector2(0, s * 8.0)
	spr.rotation = deg_to_rad(s * 1.5) + atk_rot
	spr.scale = Vector2.ONE * 380.0 / spr.texture.get_width() * atk_scale


func pounce() -> void:
	var tw := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "atk_pos", Vector2(30, 10), 0.13)
	tw.parallel().tween_property(self, "atk_scale", Vector2(0.95, 0.92), 0.13)
	tw.tween_property(self, "atk_pos", Vector2(-60, 30), 0.12)
	tw.parallel().tween_property(self, "atk_scale", Vector2(1.12, 1.12), 0.12)
	tw.tween_property(self, "atk_pos", Vector2.ZERO, 0.17)
	tw.parallel().tween_property(self, "atk_scale", Vector2.ONE, 0.17)
	await tw.finished


func hit(strength := 1.0, col := Color.WHITE) -> void:
	flash_mat.set_shader_parameter("flash_color", col)
	flash_mat.set_shader_parameter("flash", 0.9)
	create_tween().tween_method(func(v: float): flash_mat.set_shader_parameter("flash", v), 0.9, 0.0, 0.25)
	var kb := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	kb.tween_property(self, "atk_pos", Vector2(18, 0) * strength, 0.06)
	kb.tween_property(self, "atk_pos", Vector2.ZERO, 0.18)


## Physical hit: same as foe_rig.gd smack() (white silhouette + hitstop, squash, elastic snap back).
func smack(strength := 1.0, hold := 0.09, flash := 1.0) -> void:
	flash_mat.set_shader_parameter("flash_color", Color.WHITE)
	frozen = true
	flash_mat.set_shader_parameter("flash", flash)
	atk_pos = Vector2(10, -24) * strength
	atk_rot = deg_to_rad(-4.0 * strength)
	atk_scale = Vector2(1.0 + 0.17 * strength, 1.0 - 0.17 * strength)
	var tw := create_tween()
	tw.tween_interval(hold)
	tw.tween_callback(func(): frozen = false)
	tw.tween_method(func(v: float): flash_mat.set_shader_parameter("flash", v), flash, 0.0, 0.1)
	var back := create_tween().set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT).set_parallel()
	back.tween_property(self, "atk_pos", Vector2.ZERO, 0.5).set_delay(hold)
	back.tween_property(self, "atk_rot", 0.0, 0.5).set_delay(hold)
	back.tween_property(self, "atk_scale", Vector2.ONE, 0.5).set_delay(hold)


func die() -> void:
	flash_mat.set_shader_parameter("flash", 1.0)
	var tw := create_tween().set_parallel()
	tw.tween_property(self, "modulate:a", 0.0, 0.6)
	tw.tween_property(self, "atk_scale", Vector2(1.2, 0.2), 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	await tw.finished
	died.emit()
