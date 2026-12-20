class_name Die3D
extends RigidBody3D
## One die with real 3D physics, ported from dice-3d.html (cannon-es): unit cube, mass 1,
## gravity 32, light damping, lively bounces. Looks like the Dice3D style (white, purple marks)
## with a black inverted-hull outline. The result is the face pointing up.

## Faces in Dice3D.NORMALS order (+Z, -Z, +X, -X, +Y, -Y). Opposite faces always differ.
var faces: Array = Dice3D.DEFAULT_FACES.duplicate()
var _marks: Array[MeshInstance3D] = []
var _body: ShaderMaterial
var _glow: Node3D
## Layers of the gold light and how far out the last one reaches (die = 1.0).
const GLOW_SHELLS := 8
const GLOW_REACH := 1.55
var _glow_mat: ShaderMaterial
var _glow_mats: Array[ShaderMaterial] = []
var _glow_tw: Tween
## How long the die has been creeping along the floor (slow but not stopped).
var _slow_t := 0.0

static var _hull_mat: ShaderMaterial

var _pending := false
var _start := Transform3D()
var _lin := Vector3.ZERO
var _ang := Vector3.ZERO


func _ready() -> void:
	mass = 1.0
	gravity_scale = 32.0 / 9.8
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.04
	angular_damp = 0.06
	continuous_cd = true
	can_sleep = true
	# Godot adds the two bounces of a contact: die 0.2 + floor 0.22 = 0.42, calmer than the HTML (0.72).
	var mat := PhysicsMaterial.new()
	mat.bounce = 0.2
	mat.friction = 0.24
	physics_material_override = mat

	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3.ONE
	cs.shape = box
	add_child(cs)

	var vis := Node3D.new()
	vis.scale = Vector3.ONE * 0.5
	add_child(vis)
	var hull := MeshInstance3D.new()
	hull.mesh = Dice3D._get_mesh()
	hull.material_override = _get_hull_mat()
	hull.scale = Vector3.ONE * 1.08
	vis.add_child(hull)
	# Soft gold light around the die while its face is being counted: GLOW_SHELLS inverted hulls of
	# the die's own mesh, each a bit bigger and fainter, so the light hugs the die's real outline at
	# any angle and fades out smoothly. The die body hides the inner parts.
	_glow_mat = ShaderMaterial.new()
	var gs := Shader.new()
	gs.code = """
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, shadows_disabled;
uniform float strength = 0.0;
uniform float shell_a = 0.2;
void fragment() {
	ALBEDO = vec3(1.0, 0.84, 0.35);
	ALPHA = shell_a * strength;
}
"""
	_glow_mat.shader = gs
	_glow_mats.clear()
	_glow = Node3D.new()
	_glow.visible = false
	vis.add_child(_glow)
	for k in GLOW_SHELLS:
		var t := float(k) / (GLOW_SHELLS - 1)
		var sh := MeshInstance3D.new()
		sh.mesh = Dice3D._get_mesh()
		# One material per layer (its own opacity); strength is set on all of them together.
		var m := _glow_mat.duplicate() as ShaderMaterial
		m.set_shader_parameter("shell_a", 0.26 * (1.0 - t * 0.7))
		_glow_mats.append(m)
		sh.material_override = m
		sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sh.scale = Vector3.ONE * lerpf(1.12, GLOW_REACH, t)
		_glow.add_child(sh)
	var body := MeshInstance3D.new()
	body.mesh = Dice3D._get_mesh()
	_body = Dice3D._body_mat_for(faces)
	body.material_override = _body
	vis.add_child(body)
	for i in 6:
		var quad := QuadMesh.new()
		quad.size = Vector2(Dice3D.MARK_SIZE, Dice3D.MARK_SIZE)
		var mark := MeshInstance3D.new()
		mark.mesh = quad
		mark.material_override = Dice3D._get_icon_mat(faces[i])
		_marks.append(mark)
		mark.transform = Transform3D(Basis(Dice3D._face_rot(i)).inverse(), Dice3D.NORMALS[i] * 1.01)
		vis.add_child(mark)


## Light the die up while the game reads its face: one quick gold flash that fades out.
## glow(false) only cleans up if the flash is somehow still showing.
func glow(on: bool) -> void:
	if on:
		if _glow_tw:
			_glow_tw.kill()
		_glow.visible = true
		_set_glow(1.0)
		# A SceneTree tween: runs even while the die itself is not processing (settled on the tray).
		_glow_tw = get_tree().create_tween()
		_glow_tw.tween_interval(0.06)
		_glow_tw.tween_method(_set_glow, 1.0, 0.0, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_glow_tw.tween_callback(func(): _glow.visible = false)
	elif _glow.visible and not (_glow_tw and _glow_tw.is_running()):
		_glow.visible = false


func _set_glow(v: float) -> void:
	for m in _glow_mats:
		m.set_shader_parameter("strength", v)


## New faces (after carving one in the shop): repaint the marks.
func set_faces(f: Array) -> void:
	faces = f.duplicate()
	for i in _marks.size():
		_marks[i].material_override = Dice3D._get_icon_mat(faces[i])
	if _body:
		Dice3D.set_face_bgs(_body, faces)


## Teleport and fling; applied inside _integrate_forces, the safe place to move a rigid body.
func launch(pos: Vector3, rot: Basis, lin: Vector3, ang: Vector3) -> void:
	_start = Transform3D(rot, pos)
	_lin = lin
	_ang = ang
	_pending = true
	freeze = false
	sleeping = false


## Pin the die where it lies (after it settles) so contacts with touching dice or the walls
## cannot make it shiver while its face is read. The next launch() frees it again.
func hold() -> void:
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	freeze = true


## Lays the die flat at `pos` with a random face up and a random turn.
func lay(pos: Vector3) -> void:
	var r := Quaternion(Vector3.UP, randf() * TAU) * Quaternion(Vector3.RIGHT, -PI / 2) \
		* Dice3D._face_rot(randi() % 6)
	launch(pos, Basis(r), Vector3.ZERO, Vector3.ZERO)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _pending:
		state.transform = _start
		state.linear_velocity = _lin
		state.angular_velocity = _ang
		_pending = false
		_slow_t = 0.0
		return
	# A die that only creeps, rocks or trembles (on the floor, against a wall or leaning on another die)
	# gets braked harder the longer it lasts, so it stops in a moment instead of shivering for seconds.
	# Fast tumbles are untouched; the brief slow moment at the top of a bounce only gets the light brake.
	if state.linear_velocity.length() < 1.5 and state.angular_velocity.length() < 5.0:
		_slow_t += state.step
		var k := 0.96 if _slow_t < 0.15 else (0.85 if _slow_t < 0.4 else 0.7)
		state.linear_velocity *= k
		state.angular_velocity *= k
	else:
		_slow_t = 0.0


func is_still() -> bool:
	return sleeping or (linear_velocity.length() < 0.06 and angular_velocity.length() < 0.12)


func _top_index() -> int:
	var best := 0
	var best_d := -2.0
	for i in 6:
		var d: float = (global_basis * Dice3D.NORMALS[i]).dot(Vector3.UP)
		if d > best_d:
			best_d = d
			best = i
	return best


## How straight the up face points up (1 = lying flat).
func flatness() -> float:
	return (global_basis * Dice3D.NORMALS[_top_index()]).dot(Vector3.UP)


func top_face() -> String:
	return faces[_top_index()]


static func _get_hull_mat() -> ShaderMaterial:
	if _hull_mat:
		return _hull_mat
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_front;
void fragment() {
	ALBEDO = vec3(0.07, 0.05, 0.08);
}
"""
	_hull_mat = ShaderMaterial.new()
	_hull_mat.shader = sh
	return _hull_mat


## Barely moving: a tremble or the last creep. Enough to read the top face.
func is_quiet() -> bool:
	return is_still() or (linear_velocity.length() < 0.3 and angular_velocity.length() < 1.0)
