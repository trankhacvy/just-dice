extends Node2D
## Cutout foe built from hand-drawn parts (same 500x500 canvas as the HTML game).
## Each part is a Sprite2D under Rig whose node origin sits on its joint, so rotating
## the node turns the part around that joint. Move a joint in the editor by changing
## the Sprite2D's position and its offset by the same amount in the other direction.
##
## Idle motion is computed every frame; attacks and hits only change the atk_* values,
## which are added on top. Switching idle -> attack -> idle therefore never jumps.

signal died

@export var sway_deg := 2.0          ## body sway, degrees each side
@export var sway_period := 2.6       ## seconds per sway cycle
@export var limb_deg := 6.5          ## leg wave, degrees each side
@export var limb_period := 1.3       ## seconds per leg wave
@export var limb_paths: Array[NodePath] = [^"Rig/LegFront", ^"Rig/LegBack"]

@onready var rig: Node2D = $Rig

var limbs: Array[Node2D] = []
var t := 0.0
# Attack layer, animated by tweens and added to the idle pose.
var atk_pos := Vector2.ZERO
var atk_rot := 0.0
var atk_scale := Vector2.ONE
var limb_atk := 0.0
var flash_mat := ShaderMaterial.new()
var frozen := false  # hitstop: idle motion holds still
## Outline glow around the whole silhouette (rim_glow.gd); Rig is moved inside it.
var glow := preload("res://scripts/rim_glow.gd").new()


func _ready() -> void:
	for p in limb_paths:
		limbs.append(get_node(p))
	flash_mat.shader = preload("res://shaders/flash.gdshader")
	for part in rig.get_children():
		if part is CanvasItem:
			part.material = flash_mat
	glow.wrap(self, rig)


func _process(delta: float) -> void:
	if not frozen:
		t += delta
	var s := sin(t * TAU / sway_period)
	rig.rotation = deg_to_rad(s * sway_deg) + atk_rot
	rig.scale = Vector2(1.0, 1.0 + 0.0125 * (s + 1.0)) * atk_scale
	rig.position = atk_pos
	for i in limbs.size():
		var phase := t * TAU / limb_period + i * PI
		limbs[i].rotation = deg_to_rad(sin(phase) * limb_deg) + limb_atk


## One step of the attack layer: all values move together over `dur` seconds.
func _key(tw: Tween, dur: float, pos: Vector2, rot_deg: float, scl: Vector2, limb_deg_: float) -> void:
	tw.tween_property(self, "atk_pos", pos, dur)
	tw.parallel().tween_property(self, "atk_rot", deg_to_rad(rot_deg), dur)
	tw.parallel().tween_property(self, "atk_scale", scl, dur)
	tw.parallel().tween_property(self, "limb_atk", deg_to_rad(limb_deg_), dur)


## Pounce (vồ): lean back, leap forward-left, settle. Await it to know when it is done.
func pounce() -> void:
	var tw := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_key(tw, 0.13, Vector2(35, 10), 6, Vector2(0.95, 0.92), 14)
	_key(tw, 0.12, Vector2(-70, 25), -9, Vector2(1.12, 1.12), -26)
	_key(tw, 0.17, Vector2.ZERO, 0, Vector2.ONE, 0)
	await tw.finished


## Hit: white flash plus a short knock back.
func hit(strength := 1.0, col := Color.WHITE) -> void:
	flash_mat.set_shader_parameter("flash_color", col)
	flash_mat.set_shader_parameter("flash", 0.9)
	var tw := create_tween()
	tw.tween_method(func(v: float): flash_mat.set_shader_parameter("flash", v), 0.9, 0.0, 0.25)
	var kb := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_key(kb, 0.06, Vector2(18, 0) * strength, 5 * strength, Vector2(0.96, 1.03), 8)
	_key(kb, 0.18, Vector2.ZERO, 0, Vector2.ONE, 0)


## Physical hit (after the GDQuest "attack feel" demo): solid white silhouette and a squashed,
## knocked-back pose held still for `hold` seconds (hitstop), then an elastic snap back.
## Built only from tweens on this node, so freeing the foe mid-hit is safe.
func smack(strength := 1.0, hold := 0.09, flash := 1.0) -> void:
	flash_mat.set_shader_parameter("flash_color", Color.WHITE)
	frozen = true
	flash_mat.set_shader_parameter("flash", flash)
	atk_pos = Vector2(10, -24) * strength
	atk_rot = deg_to_rad(-4.0 * strength)
	atk_scale = Vector2(1.0 + 0.17 * strength, 1.0 - 0.17 * strength)
	limb_atk = deg_to_rad(18.0 * strength)
	var tw := create_tween()
	tw.tween_interval(hold)
	tw.tween_callback(func(): frozen = false)
	tw.tween_method(func(v: float): flash_mat.set_shader_parameter("flash", v), flash, 0.0, 0.1)
	var back := create_tween().set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	back.tween_interval(hold)
	_key(back, 0.5, Vector2.ZERO, 0, Vector2.ONE, 0)


## Death: flash, shrink and fade out.
func die() -> void:
	flash_mat.set_shader_parameter("flash", 1.0)
	var tw := create_tween().set_parallel()
	tw.tween_property(self, "modulate:a", 0.0, 0.6)
	tw.tween_property(self, "atk_scale", Vector2(1.2, 0.2), 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	await tw.finished
	died.emit()
