class_name Dice3D
extends Node2D
## Chamfered die drawn in 3D and shown as a 2D sprite: flat cartoon shading,
## dark purple marks, thick dark outline. The cube renders in its own SubViewport (own 3D world)
## seen from above at a slight tilt; the table is the XZ plane, +Y is up.
## Callers drive the pose: roll() while the die slides, spin() with its turn on the table,
## settle() once it slows so it tips flat onto the nearest face (its turn on the table is kept).
## The result is the face on top.

## Bảo's die, in NORMALS order (+Z, -Z, +X, -X, +Y, -Y); opposite faces always differ.
## Shared by the tray dice (Die3D) so the review screen shows the same die.
const DEFAULT_FACES := ["kiem", "xu", "khien", "kiem", "xu", "khien"]
const INK := Color("f6ecd8")
## Dark rim drawn around each face icon so it reads on the purple face.
const RIM := Color("1c0f26")
## Glow colour around each face icon: red for hits, yellow for gold and lightning, blue for
## block and magic, green for healing and poison.
const GLOW_COL := {
	"kiem": Color("e8392f"), "hut": Color("d42a4a"), "bomb": Color("e8552f"),
	"xu": Color("f2b51d"), "set": Color("f2c81d"), "choang": Color("f2a01d"),
	"khien": Color("2f7fe8"), "phep": Color("3aa8ff"),
	"hoi": Color("3cc860"), "doc": Color("7ad62a"), "clover": Color("3cc860"),
	"daodoc": Color("7ad62a"), "bua": Color("f2a01d"), "dua": Color("3aa8ff"), "bien": Color("d42a8a"),
	"chieng": Color("2fc8e8"), "chuy": Color("c81e1e"), "tangphep": Color("3a7fff"), "tangvl": Color("ff5a3a"),
}
## Wooden frame drawn on every face (transparent inside); the inside is filled with the face's
## colour (face_bg()), a dark shade of its icon glow so the glow stands out.
const FACE_TEX := preload("res://assets/ui/dice-face-frame.png")
## Background for faces with no glow colour (Blank, Curse).
const FACE_BG_DEFAULT := Color("2a2233")
## How much darker the middle of the background is than the face's glow colour (it goes darker
## still toward the edge, see _get_body_mat).
const FACE_BG_DARK := 0.25
## Unit normals of the 6 faces; faces[i] is printed on NORMALS[i].
const NORMALS := [
	Vector3(0, 0, 1), Vector3(0, 0, -1),
	Vector3(1, 0, 0), Vector3(-1, 0, 0),
	Vector3(0, 1, 0), Vector3(0, -1, 0),
]
const CAM_POS := Vector3(0.0, 4.6, 2.3)
## Turn on the table for dice shown to read (review, carve): nearly square to the view so the icon
## on top reads upright, a little turn so the die still looks 3D.
const VIEW_TURN := 0.1
## Size of the icon square on a face (face is 2 wide): first version 1.15, then +15%, then +20%.
const MARK_SIZE := 1.587
## English names and short rules for every face (screen text is English for now).
const FACE_EN := {
	"kiem": "Sword", "phep": "Magic", "khien": "Shield", "hoi": "Heal", "hut": "Leech", "xu": "Coin",
	"set": "Lightning", "choang": "Stun", "doc": "Poison", "clover": "Clover", "bomb": "Bomb",
	"blank": "Blank", "curse": "Curse",
	"daodoc": "Venom Dagger", "bua": "Warhammer", "dua": "Eye Scepter", "bien": "Shifting Scroll",
	"chieng": "Echo Horn", "chuy": "Spiked Mace", "tangphep": "Spellbook", "tangvl": "Thunder Tablet",
	"x_kiem": "Cursed Sword", "x_phep": "Cursed Magic", "x_doc": "Cursed Poison", "x_choang": "Cursed Stun",
}
const FACE_DESC := {
	"kiem": "Deal %s damage",
	"phep": "%s magic damage, pierces block",
	"khien": "+%s block for the whole fight",
	"hoi": "Heal %s HP",
	"hut": "%s damage, heal what gets through",
	"xu": "+%s gold",
	"set": "Damage dealt so far this turn ×%s. Three Lightning stun the foe",
	"choang": "%s%% chance to stun the foe: it loses its turn",
	"doc": "Poison: %s damage a turn for 4 turns",
	"clover": "Copies the face showing most to make a set, then fires as it",
	"bomb": "Blasts the dice next to it: they flip and fire their new face at once",
	# Two-number texts are built in main.face_text (daodoc, bua).
	"dua": "%s magic damage times a skill check (×0.2 to ×4), pierces block",
	"bien": "Deal %s damage, or (half the time) turn into another face and fire as it",
	"chieng": "%s magic × the Horns showing, on every Horn (2 → ×2, 3 → ×3…)",
	"chuy": "%s damage times a skill check (×0.2 to ×4), costs you 3 HP",
	"tangphep": "+%s%% magic damage for this turn",
	"tangvl": "+%s%% physical damage for this turn",
	"x_kiem": "Cursed: hits YOU for 6",
	"x_phep": "Cursed: 4 magic damage to YOU, pierces block",
	"x_doc": "Cursed: poisons YOU for 3",
	"x_choang": "Cursed: 30% chance YOU lose your next turn",
}
## Cursed faces (the Devil's bad die): "x_" + the face they copy. They hurt the player and never make sets.
const CURSE_COL := Color("b01e78")


static func is_cursed(face: String) -> bool:
	return face.begins_with("x_")


## Face whose picture a face uses (a cursed face shows its normal icon, tinted).
static func icon_key(face: String) -> String:
	return face.substr(2) if is_cursed(face) else face
const ICONS := {
	"kiem": preload("res://assets/icons/kiem.svg"),
	"khien": preload("res://assets/icons/khien.svg"),
	"xu": preload("res://assets/icons/xu.svg"),
}

static var _mesh: ArrayMesh
static var _body_mat: ShaderMaterial
static var _outline_mat: ShaderMaterial
static var _icon_mats := {}

var faces: Array = DEFAULT_FACES.duplicate()
## Width of the die on screen, in pixels. The render texture is sized from it at _ready.
var size := 108.0:
	set(v):
		size = v
		if is_instance_valid(sprite) and _res > 0:
			sprite.scale = Vector2.ONE * size / 128.0 * 200.0 / _res
		queue_redraw()
var _res := 0
var _cam := Camera3D.new()
var q := Quaternion.IDENTITY:
	set(v):
		q = v
		if is_instance_valid(pivot):
			pivot.quaternion = q
var _target = null
var vp := SubViewport.new()
var pivot := Node3D.new()
var sprite := Sprite2D.new()


func _ready() -> void:
	# Sharp at any size: about 1.6 texels per screen pixel, at least the old 200.
	_res = int(clampf(size * 1.9, 200, 512))
	vp.size = Vector2i(_res, _res)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.size = 3.3
	vp.add_child(_cam)
	_cam.look_at_from_position(CAM_POS, Vector3.ZERO)
	vp.add_child(pivot)
	var body := MeshInstance3D.new()
	body.mesh = _get_mesh()
	_body = _body_mat_for(faces)
	body.material_override = _body
	pivot.add_child(body)
	for i in 6:
		var quad := QuadMesh.new()
		quad.size = Vector2(MARK_SIZE, MARK_SIZE)
		var mark := MeshInstance3D.new()
		mark.mesh = quad
		mark.material_override = _get_icon_mat(faces[i])
		mark.transform = Transform3D(Basis(_face_rot(i)).inverse(), NORMALS[i] * 1.01)
		pivot.add_child(mark)
		_marks.append(mark)
	sprite.texture = vp.get_texture()
	var om: ShaderMaterial = _get_outline_mat().duplicate()
	om.set_shader_parameter("width", 5.0 * _res / 200.0)
	sprite.material = om
	add_child(sprite)
	size = size
	q = q


## Turn the die by a finger drag (screen pixels): sideways spins it around the screen's up,
## up/down tips it toward or away from the viewer, like rolling a ball under the finger.
func drag(rel: Vector2) -> void:
	var b := _cam.global_basis
	var axis := b.x * rel.y + b.y * rel.x
	if axis.length() < 0.001:
		return
	q = (Quaternion(axis.normalized(), rel.length() * 0.012) * q).normalized()
	_target = q


## Rotation that brings face i to the front (+Z).
static func _face_rot(i: int) -> Quaternion:
	match i:
		1: return Quaternion(Vector3.UP, PI)
		2: return Quaternion(Vector3.UP, -PI / 2)
		3: return Quaternion(Vector3.UP, PI / 2)
		4: return Quaternion(Vector3.RIGHT, PI / 2)
		5: return Quaternion(Vector3.RIGHT, -PI / 2)
	return Quaternion.IDENTITY


## Tumble as if rolling across the table with 2D velocity `v` (pixels/s).
func roll(v: Vector2, delta: float) -> void:
	_target = null
	var axis := Vector3(v.y, 0, -v.x).normalized()
	q = (Quaternion(axis, v.length() * delta / (size * 0.5)) * q).normalized()


## Turn on the table (around the up axis) by `angle` radians, clockwise on screen.
func spin(angle: float) -> void:
	var r := Quaternion(Vector3.UP, -angle)
	q = (r * q).normalized()
	if _target != null:
		_target = r * _target


## Tip flat onto the face closest to up. Only the tilt is corrected; the turn stays as it fell.
func settle(delta: float) -> void:
	if _target == null:
		var up_n: Vector3 = Basis(q) * NORMALS[_top_index()]
		_target = (Quaternion(up_n, Vector3.UP) * q).normalized()
	q = q.slerp(_target, 1.0 - exp(-14.0 * delta))


func is_at_rest() -> bool:
	return _target != null and q.angle_to(_target) < 0.03


func _top_index() -> int:
	var b := Basis(q)
	var best := 0
	var best_d := -2.0
	for i in 6:
		var d: float = (b * NORMALS[i]).dot(Vector3.UP)
		if d > best_d:
			best_d = d
			best = i
	return best


func top_face() -> String:
	return faces[_top_index()]


## Lays the die with a face of this name on top, turned a little so it reads as 3D.
func show_face(f: String, turn := 0.45) -> void:
	var i := maxi(faces.find(f), 0)
	q = Quaternion(Vector3.UP, turn) * Quaternion(Vector3.RIGHT, -PI / 2) * _face_rot(i)
	_target = q


## Icon quads, one per face (NORMALS order).
var _marks: Array[MeshInstance3D] = []
var _body: ShaderMaterial


## Vẽ lại cả sáu mặt ngay, không hiệu ứng.
func set_faces(names: Array) -> void:
	if names == faces:
		return
	faces = names.duplicate()
	for i in _marks.size():
		_marks[i].material_override = _get_icon_mat(faces[i])
		_marks[i].visible = faces[i] != "blank"
	set_face_bgs(_body, faces)


## Put `face` on face i with a quick change: the old icon shrinks away, the new one pops in a
## little too big and settles (about 0.4 s in all).
func swap_face(i: int, face: String) -> void:
	var m := _marks[i]
	var tw := create_tween()
	tw.tween_property(m, "scale", Vector3.ONE * 0.05, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		faces[i] = face
		m.material_override = _get_icon_mat(face)
		set_face_bgs(_body, faces))
	tw.tween_property(m, "scale", Vector3.ONE * 1.25, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "scale", Vector3.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Soft gold light on one face (the carve screen's pick); -1 hides it. The quad is bigger than
## the face: light builds up toward the face's edge and spills softly past it.
var _hl: MeshInstance3D


func highlight_face(i: int) -> void:
	if _hl == null:
		var quad := QuadMesh.new()
		quad.size = Vector2(2.6, 2.6)
		_hl = MeshInstance3D.new()
		_hl.mesh = quad
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
void fragment() {
	vec2 d = abs(UV - 0.5) * 2.0;
	// Rounded-square distance; the face edge is at EDGE (the 1.9-wide face on a 2.6 quad).
	const float EDGE = 0.70;
	vec2 q = d - vec2(EDGE - 0.12);
	float e = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) + EDGE - 0.12;
	float pulse = 0.8 + 0.2 * sin(TIME * 5.0);
	float inner = pow(smoothstep(0.45, EDGE, e), 2.0);
	float outer = pow(1.0 - smoothstep(EDGE, 1.0, e), 2.0);
	float a = e < EDGE ? inner * 0.35 : outer * 0.68;
	ALBEDO = vec3(1.0, 0.86, 0.38);
	ALPHA = clamp(a * pulse, 0.0, 1.0);
}
"""
		var m := ShaderMaterial.new()
		m.shader = sh
		_hl.material_override = m
		pivot.add_child(_hl)
	_hl.visible = i >= 0
	if i >= 0:
		_hl.transform = Transform3D(Basis(_face_rot(i)).inverse(), NORMALS[i] * 1.005)


## A number on every face instead of the icons, on plain faces (the shop's Extra Die card shows
## how many dice you have). Call after the die is in the tree.
var _num_labels: Array[Label3D] = []

func show_number(n: int) -> void:
	for m in _marks:
		m.visible = false
	set_face_bgs(_body, ["", "", "", "", "", ""])
	if _num_labels.is_empty():
		for i in 6:
			var l := Label3D.new()
			l.font = preload("res://assets/ui/font.tres")
			l.font_size = 128
			l.pixel_size = 0.0125
			l.outline_size = 26
			l.modulate = Color("ffe9b0")
			l.outline_modulate = Color(0.12, 0.05, 0.03)
			l.shaded = false
			l.transform = Transform3D(Basis(_face_rot(i)).inverse(), NORMALS[i] * 1.02)
			pivot.add_child(l)
			_num_labels.append(l)
	for l in _num_labels:
		l.text = str(n)


## Same, by face index (a die can carry the same face twice).
func show_index(i: int, turn := 0.45) -> void:
	q = Quaternion(Vector3.UP, turn) * Quaternion(Vector3.RIGHT, -PI / 2) * _face_rot(i)
	_target = q


## Ease from the current pose to lying flat with face i on top (after a drag in the carve screen).
func snap_to(i: int, turn := 0.45) -> void:
	var from := q
	var to := Quaternion(Vector3.UP, turn) * Quaternion(Vector3.RIGHT, -PI / 2) * _face_rot(i)
	create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT).tween_method(
		func(t): q = from.slerp(to, t), 0.0, 1.0, 0.25)
	_target = to


func randomize_pose() -> void:
	q = Quaternion(Vector3.UP, randf() * TAU) * Quaternion(Vector3.RIGHT, -PI / 2) * _face_rot(randi() % 6)
	_target = q


## Soft shadow under the cube, drawn unrotated.
var shadow := false


func _draw() -> void:
	if shadow:
		draw_set_transform(Vector2(5, size * 0.14), 0.0, Vector2(1.0, 0.9))
		draw_circle(Vector2.ZERO, size * 0.52, Color(0, 0, 0, 0.3))


# ---------- shared mesh and materials ----------

## Width of the 45-degree bevel on each edge, as a share of the half-size (face is -1..1).
const BEVEL := 0.22


## Square cube with chamfered edges: flat faces, 12 bevels cut at 45 degrees, 8 corner triangles.
## Each face owns its square, half of each bevel and a third of each corner triangle, so the
## face art spreads to the bevel's midline (the frame lands on the bevel, corners in the corners).
static func _get_mesh() -> ArrayMesh:
	if _mesh:
		return _mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var k := BEVEL
	var e := 1.0 - k / 2.0  # bevel midline, mapped to the image's edge
	for f in 6:
		var n: Vector3 = NORMALS[f]
		var u := Vector3(n.y, n.z, n.x)
		var v := n.cross(u)
		# Point on this face's region from (a, b) along u, v and depth d along n; UV from (ua, vb).
		var pt := func(a: float, b: float, d: float) -> Vector3:
			return n * d + u * a + v * b
		var add_quad := func(ps: Array, uvs: Array, nn: Vector3) -> void:
			# Godot treats clockwise as the front: wind so the front faces out (normal nn).
			var order := [0, 1, 2, 0, 2, 3]
			if (ps[1] - ps[0]).cross(ps[2] - ps[0]).dot(nn) > 0.0:
				order = [0, 2, 1, 0, 3, 2]
			for idx in order:
				st.set_normal(nn)
				st.set_uv(uvs[idx])
				st.add_vertex(ps[idx])
		var to_uv := func(a: float, b: float) -> Vector2:
			return Vector2(a / e, b / e) * 0.5 + Vector2(0.5, 0.5)
		var i0 := 1.0 - k
		# Flat square.
		add_quad.call(
			[pt.call(-i0, -i0, 1.0), pt.call(i0, -i0, 1.0), pt.call(i0, i0, 1.0), pt.call(-i0, i0, 1.0)],
			[to_uv.call(-i0, -i0), to_uv.call(i0, -i0), to_uv.call(i0, i0), to_uv.call(-i0, i0)], n)
		for sa in [-1.0, 1.0]:
			for side in 2:
				# Half bevel toward +-u (side 0) or +-v (side 1).
				var w := u if side == 0 else v
				var nn: Vector3 = (n + w * sa).normalized()
				var ps := []
				var uvs := []
				for c in [[i0, -i0, 1.0], [i0, i0, 1.0], [e, i0, e], [e, -i0, e]]:
					var a: float = c[0] * sa
					var b: float = c[1]
					if side == 1:
						var t := a
						a = b
						b = t
					ps.append(pt.call(a, b, c[2]))
					uvs.append(to_uv.call(a, b))
				add_quad.call(ps, uvs, nn)
			for sb in [-1.0, 1.0]:
				# Third of the corner triangle: inner corner, bevel midlines, centroid.
				var cc := 1.0 - k / 3.0
				var ps2 := [pt.call(i0 * sa, i0 * sb, 1.0), pt.call(e * sa, i0 * sb, e),
					pt.call(cc * sa, cc * sb, cc), pt.call(i0 * sa, e * sb, e)]
				var uvs2 := [to_uv.call(i0 * sa, i0 * sb), to_uv.call(sa * e, i0 * sb),
					to_uv.call(sa * e, sb * e), to_uv.call(i0 * sa, sb * e)]
				add_quad.call(ps2, uvs2, (n + u * sa + v * sb).normalized())
	_mesh = st.commit()
	return _mesh


static func _get_body_mat() -> ShaderMaterial:
	if _body_mat:
		return _body_mat
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;
// Face art spread over each side (frame lands on the bevels), lit in flat cartoon bands
// from a fixed world light (upper left), plus darker creases on the bevels.
uniform sampler2D face_tex : source_color, filter_linear_mipmap, repeat_disable;
// Background colour of each face, in NORMALS order (+Z, -Z, +X, -X, +Y, -Y).
uniform vec3 face_bg[6];
const vec3 KEY_LIGHT = vec3(-0.5, 1.0, 0.3);
varying vec3 obj_n;
void vertex() {
	obj_n = NORMAL;
}
void fragment() {
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float d = dot(wn, normalize(KEY_LIGHT));
	float c = 0.74;
	if (d > 0.7) c = 0.9;
	else if (d > 0.35) c = 0.87;
	else if (d > 0.0) c = 0.84;
	// Flat faces have one normal component near 1; the bevels and corners don't.
	vec3 an = abs(normalize(obj_n));
	float crease = 1.0 - smoothstep(0.86, 0.985, max(an.x, max(an.y, an.z)));
	c *= 1.0 - 0.16 * crease;
	// Which face this is: the main axis of the object-space normal.
	vec3 n = normalize(obj_n);
	int k;
	if (an.z >= an.x && an.z >= an.y) k = n.z > 0.0 ? 0 : 1;
	else if (an.x >= an.y) k = n.x > 0.0 ? 2 : 3;
	else k = n.y > 0.0 ? 4 : 5;
	// Background: the face colour in the middle, going dark toward the edge (a vignette that
	// starts a third of the way out and is nearly black at the frame).
	float r = length(UV - 0.5) * 2.0;
	vec3 bg = mix(face_bg[k], face_bg[k] * 0.1, smoothstep(0.3, 1.15, r));
	vec4 fr = texture(face_tex, UV);
	ALBEDO = mix(bg, fr.rgb, fr.a) * (c / 0.87);
}
"""
	_body_mat = ShaderMaterial.new()
	_body_mat.shader = sh
	_body_mat.set_shader_parameter("face_tex", FACE_TEX)
	return _body_mat


## Background colour for a face: its glow colour, darkened.
static func face_bg(face: String) -> Color:
	if is_cursed(face):
		return Color("3a0a26")
	return GLOW_COL[face].darkened(FACE_BG_DARK) if GLOW_COL.has(face) else FACE_BG_DEFAULT


## A body material for one die, with each face's background colour.
static func _body_mat_for(f: Array) -> ShaderMaterial:
	var m := _get_body_mat().duplicate() as ShaderMaterial
	set_face_bgs(m, f)
	return m


static func set_face_bgs(m: ShaderMaterial, f: Array) -> void:
	var cols := PackedVector3Array()
	for k in f:
		var c := face_bg(k)
		cols.append(Vector3(c.r, c.g, c.b))
	m.set_shader_parameter("face_bg", cols)


## Where n big dice sit on a full-screen dice view (review, carve), top row centred on y0:
## {pos: [...], size}. 3 dice: two on top, one below; 4: two by two; 5: three on top, two below.
static func spread(n: int, y0: float) -> Dictionary:
	if n >= 6:
		# Rows of three (NPC dice can take the count past 5).
		var pos := []
		for i in n:
			pos.append(Vector2(140 + (i % 3) * 220, y0 - 30 + (i / 3) * 190))
		return {"pos": pos, "size": 150.0 if n <= 6 else 120.0}
	if n >= 5:
		return {"pos": [Vector2(140, y0 - 10), Vector2(360, y0 - 10), Vector2(580, y0 - 10),
			Vector2(250, y0 + 215), Vector2(470, y0 + 215)], "size": 170.0}
	if n == 4:
		return {"pos": [Vector2(206, y0), Vector2(514, y0), Vector2(206, y0 + 259), Vector2(514, y0 + 259)], "size": 200.0}
	return {"pos": [Vector2(206, y0), Vector2(514, y0), Vector2(360, y0 + 259)], "size": 200.0}


## Picture for a face in menus: painted art if there is one, else the line icon.
static func face_icon(face: String) -> Texture2D:
	var b := icon_key(face)
	var i: String = Data.FACES.get(b, {}).get("i", b)
	for p in ["res://assets/icons/faces/%s.png" % i, "res://assets/icons/%s.svg" % i]:
		if ResourceLoader.exists(p):
			return load(p)
	return null


static func _get_icon_mat(face: String) -> ShaderMaterial:
	if _icon_mats.has(face):
		return _icon_mats[face]
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D icon : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 ink : source_color;
uniform vec4 rim : source_color;
// Soft glow all round the icon, coloured to suit the face (GLOW_COL).
uniform vec4 glow_col : source_color = vec4(0.0, 0.0, 0.0, 1.0);
// Painted art (assets/icons/faces/*.png) keeps its own colours; line icons are filled with `ink`.
uniform bool painted = false;
// Cursed faces: the icon is washed toward a sick magenta.
uniform float curse = 0.0;
// Alpha of the icon at uv, 0 outside the picture. Without this the margin (uv past 0..1) picked
// up stretched or wrapped bits of the icon, which showed as dark scraps in the face's corners.
float icon_a(vec2 uv) {
	vec2 inside = step(vec2(0.0), uv) * step(uv, vec2(1.0));
	return texture(icon, clamp(uv, 0.0, 1.0)).a * inside.x * inside.y;
}
void fragment() {
	// Icon is drawn a bit smaller than the quad; the margin holds a dark rim around it.
	vec2 uv = (UV - 0.5) / 0.82 + 0.5;
	vec4 t = texture(icon, clamp(uv, 0.0, 1.0));
	float a = icon_a(uv);
	float o = a;
	for (int i = 0; i < 12; i++) {
		float ang = float(i) * 6.2831853 / 12.0;
		o = max(o, icon_a(uv + vec2(cos(ang), sin(ang)) * 0.045));
	}
	// Glow: the icon's silhouette blurred outwards, strongest against the rim, fading away.
	// Golden-angle spiral taps with Gaussian weights: a smooth blur, no ring steps.
	float gl = 0.0;
	float gw = 0.0;
	for (int i = 0; i < 48; i++) {
		float r = sqrt((float(i) + 0.5) / 48.0);
		float ang = float(i) * 2.3999632;
		float wt = exp(-r * r * 2.0);
		gl += icon_a(uv + vec2(cos(ang), sin(ang)) * r * 0.18) * wt;
		gw += wt;
	}
	float sh = pow(clamp(gl / gw * 2.6, 0.0, 1.0), 0.8);
	float rim_a = smoothstep(0.35, 0.65, o);
	float ink_a = smoothstep(0.4, 0.6, a);
	vec3 col = mix(rim.rgb, painted ? t.rgb : ink.rgb, ink_a);
	col = mix(col, vec3(0.75, 0.12, 0.5) * (0.5 + 0.5 * dot(col, vec3(0.33))), curse);
	ALBEDO = mix(glow_col.rgb, col, rim_a);
	ALPHA = max(rim_a, sh * 0.9);
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	# Painted face art first (tools/cut_icons.gd), then the line icons.
	var b := icon_key(face)
	var art := "res://assets/icons/faces/%s.png" % Data.FACES.get(b, {}).get("i", b)
	var tex: Texture2D = load(art) if ResourceLoader.exists(art) else ICONS.get(b)
	m.set_shader_parameter("painted", ResourceLoader.exists(art))
	if tex == null:
		var p := "res://assets/icons/%s.svg" % Data.FACES.get(b, {}).get("i", b)
		if ResourceLoader.exists(p):
			tex = load(p)
	m.set_shader_parameter("icon", tex)
	m.set_shader_parameter("ink", INK)
	m.set_shader_parameter("rim", RIM)
	m.set_shader_parameter("glow_col", CURSE_COL if is_cursed(face) else GLOW_COL.get(face, Color(0.2, 0.15, 0.25)))
	m.set_shader_parameter("curse", 0.6 if is_cursed(face) else 0.0)
	_icon_mats[face] = m
	return m


static func _get_outline_mat() -> ShaderMaterial:
	if _outline_mat:
		return _outline_mat
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
// Thick dark outline around the rendered cube.
uniform float width = 5.0;
uniform vec4 line_color : source_color = vec4(0.07, 0.05, 0.08, 1.0);
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float a = 0.0;
	for (int i = 0; i < 16; i++) {
		float ang = float(i) * 6.2831853 / 16.0;
		a = max(a, texture(TEXTURE, UV + vec2(cos(ang), sin(ang)) * width * TEXTURE_PIXEL_SIZE).a);
	}
	COLOR = vec4(mix(line_color.rgb, c.rgb, c.a), max(a, c.a));
}
"""
	_outline_mat = ShaderMaterial.new()
	_outline_mat.shader = sh
	return _outline_mat
