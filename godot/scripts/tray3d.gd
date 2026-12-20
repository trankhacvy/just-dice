class_name Tray3D
extends Node2D
## The dice tray as a small 3D physics world, ported from dice-3d.html: invisible floor and tall
## thick walls lined up with the wooden tray.png drawn behind, a lid so nothing flies out, and
## dice dropped from above with heavy spin. Same perspective camera as the HTML (30° fov from
## (0, 13.2, 5.6)), rendered into a transparent SubViewport shown as a sprite over the tray art.
## The floor is the patch of ground that the camera sees inside the wooden frame, so the
## invisible walls line up with the drawn frame on screen (a slight trapezoid in the world).

## Viewport covers 2D area (0,140)-(720,1000).
const VIEW := Vector2i(720, 860)
## Inside of the wooden frame, in viewport pixels (2D rect 92,362 536x548 minus the 140 offset).
const INNER := Rect2(92, 222, 536, 548)
const CAM_POS := Vector3(0, 13.2, 5.6)

var vp := SubViewport.new()
var cam := Camera3D.new()
var dice: Array[Die3D] = []
var center := Vector3.ZERO  ## middle of the floor
var debug := false  ## print settle timings (self test)
## Floor corners (clockwise from top-left on screen) and the outward normal of each edge.
var _corners: Array[Vector3] = []
var _out: Array[Vector3] = []
var _shadows: Array[MeshInstance3D] = []


func _ready() -> void:
	vp.size = VIEW
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)

	cam.fov = 30.0
	vp.add_child(cam)
	cam.look_at_from_position(CAM_POS, Vector3(0, 0, 0.35))

	_build_tray()
	set_count(3)

	var spr := Sprite2D.new()
	spr.centered = false
	spr.texture = vp.get_texture()
	add_child(spr)


## Number of dice in the tray (3, up to 5 with the Thêm xúc xắc upgrade). Dice are added or
## removed at the end; the ones kept stay where they are.
func set_count(n: int) -> void:
	while dice.size() > n:
		dice.pop_back().queue_free()
		_shadows.pop_back().queue_free()
	while dice.size() < n:
		var i := dice.size()
		var d := Die3D.new()
		vp.add_child(d)
		d.lay(center + Vector3((i - 1) * 1.6 if i < 3 else (i - 3.5) * 1.6, 0.5, 0.0 if i < 3 else 1.7))
		dice.append(d)
		var s := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(1.5, 1.5)
		q.orientation = PlaneMesh.FACE_Y
		s.mesh = q
		s.material_override = _shadow_mat()
		vp.add_child(s)
		_shadows.append(s)


## Lucky turn (Vận may): roll die d over, with a little hop, so face j is on top.
func turn_up(d: Die3D, j: int) -> void:
	var from := d.global_transform
	var up_n: Vector3 = (from.basis * Dice3D.NORMALS[j]).normalized()
	# Face on the floor: a half turn about X (the arc to straight up is undefined there).
	var turn := Basis(Vector3.RIGHT, PI) if up_n.dot(Vector3.UP) < -0.99 else Basis(Quaternion(up_n, Vector3.UP))
	var to := Transform3D(turn * from.basis, Vector3(from.origin.x, 0.5, from.origin.z))
	d.freeze = true
	var tw := create_tween()
	tw.tween_method(func(t: float) -> void:
		var tr := from.interpolate_with(to, t)
		tr.origin.y += sin(t * PI) * 1.4
		d.global_transform = tr, 0.0, 1.0, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	await tw.finished


## Where the screen point (viewport pixels) meets the floor plane y = 0.
func _floor_at(px: Vector2) -> Vector3:
	var o := cam.project_ray_origin(px)
	var n := cam.project_ray_normal(px)
	return o + n * (-o.y / n.y)


## Floor slab, four walls 3 units thick and 30 tall along the frame's inner edges (a high bounce
## can never clear them), and a lid. Walls sit just inside the frame, half a die in from the art,
## because the die's top shows a little above where it touches the floor.
func _build_tray() -> void:
	# Far wall comes in more: a die resting there shows its top higher on screen than its foot.
	var r := Rect2(INNER.position + Vector2(10, 52), INNER.size - Vector2(20, 64))
	_corners = [
		_floor_at(r.position), _floor_at(Vector2(r.end.x, r.position.y)),
		_floor_at(r.end), _floor_at(Vector2(r.position.x, r.end.y)),
	]
	center = Vector3.ZERO
	for c in _corners:
		center += c / 4.0
	var floor_mat := PhysicsMaterial.new()
	floor_mat.bounce = 0.22
	floor_mat.friction = 0.24
	var wall_mat := PhysicsMaterial.new()
	wall_mat.bounce = 0.3
	wall_mat.friction = 0.12
	var pw := 3.0
	var ph := 30.0
	_static_box(center + Vector3(0, -1, 0), Basis(), Vector3(20, 2, 20), floor_mat)
	_static_box(center + Vector3(0, 14, 0), Basis(), Vector3(20, 0.4, 20), floor_mat)
	for i in 4:
		var a := _corners[i]
		var b := _corners[(i + 1) % 4]
		var e := (b - a).normalized()
		var out := e.cross(Vector3.UP)
		if out.dot((a + b) / 2.0 - center) < 0.0:
			out = -out
		_out.append(out)
		var pos := (a + b) / 2.0 + out * pw / 2.0 + Vector3(0, ph / 2.0, 0)
		_static_box(pos, Basis(e, Vector3.UP, e.cross(Vector3.UP)), Vector3(a.distance_to(b) + pw * 2, ph, pw), wall_mat)


## True if the point is inside the floor outline, with `margin` of slack.
func _inside(p: Vector3, margin: float) -> bool:
	for i in 4:
		if (p - _corners[i]).dot(_out[i]) > margin:
			return false
	return true


## Last line of defence (keepInside in the HTML): escaped dice drop back in over the middle.
func _physics_process(_delta: float) -> void:
	for d in dice:
		var p := d.global_position
		if not _inside(p, 0.3) or p.y < -0.5 or p.y > 13.5:
			d.launch(center + Vector3(0, 4, 0), d.global_basis, Vector3(0, -2, 0), Vector3.ZERO)


func _static_box(pos: Vector3, rot: Basis, size: Vector3, mat: PhysicsMaterial) -> void:
	var b := StaticBody3D.new()
	b.physics_material_override = mat
	b.transform = Transform3D(rot, pos)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	b.add_child(cs)
	vp.add_child(b)


## Blob shadows follow the dice on the floor and fade as a die rises.
func _process(_delta: float) -> void:
	for i in dice.size():
		var p := dice[i].global_position
		var s := _shadows[i]
		s.position = Vector3(p.x + 0.12, 0.01, p.z + 0.1)
		var k := 1.0 / (1.0 + maxf(p.y - 0.5, 0.0) * 0.25)
		s.scale = Vector3.ONE * (0.6 + 0.4 * k)
		s.transparency = 1.0 - k


## Drop the dice from high above the middle with spread and spin, as in the HTML roll().
func throw() -> void:
	var n := dice.size()
	for i in n:
		var a := float(i) / n * TAU + randf() * 0.6
		var pos := center + Vector3(cos(a) * 0.35, 6.8 + i * 1.1, sin(a) * 0.35)
		var rot := Basis.from_euler(Vector3(randf() * TAU, randf() * TAU, randf() * TAU))
		var out := 1.5 + randf() * 2.5
		var lin := Vector3(cos(a) * out, -6.0 - randf() * 4.0, sin(a) * out)
		var ang := Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 34.0
		dice[i].launch(pos, rot, lin, ang)


## Wait until every die has been still for a moment (or time runs out), then straighten.
func settle(max_t := 4.5) -> void:
	var t := 0.0
	var still := 0
	await get_tree().physics_frame
	while true:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		# "Quiet" is loose on purpose: a die that only trembles in place counts, and the straighten
		# step below lays it flat, so a faint shiver never holds up the count.
		still = still + 1 if dice.all(func(d): return d.is_quiet()) else 0
		if still > 8 or t > max_t:
			break
	if debug:
		var v := dice.map(func(d): return "%.2f/%.2f y%.2f" % [d.linear_velocity.length(), d.angular_velocity.length(), d.global_position.y])
		print("[settle] %.2f s %s" % [t, v])
	for d in dice:
		d.hold()
	await _straighten()


## A die leaning on a wall or another die is eased flat onto its nearest face (0.2 s) instead of
## hopping it with physics, which could leave it rolling softly for another second or more.
func _straighten() -> void:
	var tw: Tween = null
	for d in dice:
		if d.flatness() >= 0.92:
			continue
		var up_n: Vector3 = d.global_basis * Dice3D.NORMALS[d._top_index()]
		var from := d.global_transform
		var to := Transform3D(Basis(Quaternion(up_n.normalized(), Vector3.UP)) * from.basis,
			Vector3(from.origin.x, 0.5, from.origin.z))
		d.freeze = true
		if tw == null:
			tw = create_tween().set_parallel()
		tw.tween_method(func(t: float) -> void:
			d.global_transform = from.interpolate_with(to, t), 0.0, 1.0, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if tw == null:
		return
	await tw.finished
	# Dice stay frozen (hold) until the next throw or blast, so nothing trembles meanwhile.


## Bomb going off on die `src`: every die whose centre is within `radius` (die widths) is shoved
## away from it, hops and spins; the bomb die itself jumps in place. Waits until they settle again.
## Returns the dice that were hit, the bomb included.
func blast(src: Die3D, radius: float) -> Array:
	var c := src.global_position
	var hit := []
	for d in dice:
		var off := d.global_position - c
		off.y = 0.0
		if off.length() > radius:
			continue
		hit.append(d)
		var dir := off.normalized() if off.length() > 0.05 else Vector3(randf() - 0.5, 0, randf() - 0.5).normalized()
		var push := 0.0 if d == src else 3.5 + (radius - off.length()) * 1.5
		var lin := dir * push + Vector3.UP * (5.0 if d == src else 6.5)
		# Spin so the face toward the bomb rolls up (axis across the push direction).
		var ang := Vector3.UP.cross(dir) * -(8.0 + randf() * 6.0) + Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 6.0
		d.launch(d.global_position + Vector3.UP * 0.05, d.global_basis, lin, ang)
	# Dice outside the blast wake too, so the flung ones can still knock them aside.
	for d in dice:
		if not hit.has(d):
			d.launch(d.global_position, d.global_basis, Vector3.ZERO, Vector3.ZERO)
	await get_tree().physics_frame
	await settle(4.0)
	return hit


## Screen position (in this node's parent space) of a die.
func screen_pos(d: Die3D) -> Vector2:
	return to_global(cam.unproject_position(d.global_position))


## Hide the dice (and their shadows) so an opening tray shows empty until the throw.
func hide_dice() -> void:
	for i in dice.size():
		dice[i].visible = false
		_shadows[i].visible = false


func roll() -> void:
	throw()
	# The launch is applied on the next physics step; show the dice only once they are up high,
	# so they never flash at their old resting places.
	await get_tree().physics_frame
	await get_tree().physics_frame
	for i in dice.size():
		dice[i].visible = true
		_shadows[i].visible = true
	await settle()


## Dice ordered left to right on screen.
func dice_left_to_right() -> Array:
	var order := dice.duplicate()
	order.sort_custom(func(a, b): return a.global_position.x < b.global_position.x)
	return order


## Faces up, ordered left to right on screen.
func results() -> Array:
	var order := dice.duplicate()
	order.sort_custom(func(a, b): return a.global_position.x < b.global_position.x)
	return order.map(func(d): return d.top_face())


static var _smat: ShaderMaterial


static func _shadow_mat() -> ShaderMaterial:
	if _smat:
		return _smat
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
void fragment() {
	float r = length(UV - vec2(0.5));
	ALBEDO = vec3(0.0);
	ALPHA = 0.4 * (1.0 - smoothstep(0.18, 0.5, r));
}
"""
	_smat = ShaderMaterial.new()
	_smat.shader = sh
	return _smat
