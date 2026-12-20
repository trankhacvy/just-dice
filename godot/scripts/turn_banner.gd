extends Node2D
## PLAYER TURN / ENEMY TURN banner as a real 3D slab with thickness, rendered in its own small 3D world.
## Front and back faces each show one banner (art + label, drawn in a 2D SubViewport); a gold box
## between them is the edge you see while it turns. Switching turns flips the slab around its
## horizontal axis so the bottom edge comes toward you and up. Faces darken as they turn away.

const FONT := preload("res://assets/ui/font.tres")
const TEX_PLAYER := preload("res://assets/ui/banner-player.png")
const TEX_ENEMY := preload("res://assets/ui/banner-enemy.png")
const COL_PLAYER := Color("7dffa8")
const COL_ENEMY := Color("ff5c5c")
const PX := 100.0                    ## screen pixels per 3D unit
const SIZE := Vector2(272, 77)       ## banner size on screen, px
const DEPTH := 18.0                  ## slab thickness, px
const EDGE_INSET := Vector2(14, 16)  ## edge box is this much smaller than the art (rounded corners, tips)
const VIEW := Vector2i(440, 280)     ## 3D viewport size, px (room for the slab to swing toward the camera)
const FOV := 30.0
const FLIP_TIME := 0.5

var vp := SubViewport.new()
var cam := Camera3D.new()
var pivot := Node3D.new()
var face_mats: Array[StandardMaterial3D] = []
var face_views: Array[SubViewport] = []
var face_labels: Array[Label] = []
var face_art: Array[TextureRect] = []
var sprite := Sprite2D.new()
## Rotation around X in degrees. 0 = face 0 toward the camera, -180 = face 1, -360 = face 0 again…
var angle := 0.0:
	set(v):
		angle = v
		_apply_angle()
var showing := false
var player := true
var _tw: Tween


func _ready() -> void:
	vp.size = VIEW
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)

	cam.fov = FOV
	var dist := (VIEW.y / PX / 2.0) / tan(deg_to_rad(FOV / 2.0))
	cam.position = Vector3(0, 0, dist)
	vp.add_child(cam)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, 15, 0)
	light.light_energy = 1.1
	vp.add_child(light)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.55, 0.5, 0.45)
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	vp.add_child(env)

	# Pivot sits half the thickness behind the screen plane, so the front face lands at z = 0 (1:1 pixels).
	pivot.position = Vector3(0, 0, -DEPTH / PX / 2.0)
	vp.add_child(pivot)

	var edge := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3((SIZE.x - EDGE_INSET.x) / PX, (SIZE.y - EDGE_INSET.y) / PX, DEPTH / PX * 0.98)
	edge.mesh = box
	var em := StandardMaterial3D.new()
	em.albedo_color = Color("b8862f")
	em.metallic = 0.6
	em.roughness = 0.35
	edge.material_override = em
	pivot.add_child(edge)

	for i in 2:
		face_views.append(_make_face_view())
		var q := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = SIZE / PX
		q.mesh = qm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.5
		m.albedo_texture = face_views[i].get_texture()
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		q.material_override = m
		face_mats.append(m)
		# Face 0 looks at the camera; face 1 is on the back, upside down, so it is upright after a -180° flip.
		q.position = Vector3(0, 0, (DEPTH / PX / 2.0) * (1 if i == 0 else -1))
		if i == 1:
			q.rotation_degrees = Vector3(180, 0, 0)
		pivot.add_child(q)

	sprite.texture = vp.get_texture()
	add_child(sprite)
	visible = false
	_apply_angle()


func _make_face_view() -> SubViewport:
	var v := SubViewport.new()
	var tsize := TEX_PLAYER.get_size()
	v.size = Vector2i(tsize)
	v.transparent_bg = true
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(v)
	var art := TextureRect.new()
	art.size = tsize
	v.add_child(art)
	var lb := Label.new()
	lb.size = tsize
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var k := tsize.x / SIZE.x
	lb.add_theme_font_override("font", FONT)
	lb.add_theme_font_size_override("font_size", int(40 * k))
	lb.add_theme_color_override("font_outline_color", Color(0.1, 0.02, 0.03))
	lb.add_theme_constant_override("outline_size", int(10 * k))
	# Measured on screen: centring the line box puts the caps right on the middle of the dark panel.
	lb.position.y = -1.0
	v.add_child(lb)
	face_art.append(art)
	face_labels.append(lb)
	return v


func _paint(i: int, is_player: bool) -> void:
	face_art[i].texture = TEX_PLAYER if is_player else TEX_ENEMY
	face_labels[i].text = "PLAYER TURN" if is_player else "ENEMY TURN"
	face_labels[i].add_theme_color_override("font_color", COL_PLAYER if is_player else COL_ENEMY)


## Index of the face that is toward the camera at the current angle.
func _front() -> int:
	return int(round(-angle / 180.0)) % 2


func _apply_angle() -> void:
	pivot.rotation_degrees = Vector3(angle, 0, 0)
	# Faces dim as they turn edge-on, so the slab reads as solid while it spins.
	var c := absf(cos(deg_to_rad(angle)))
	var k := 0.45 + 0.55 * c
	for m in face_mats:
		m.albedo_color = Color(k, k, k)


## Show the banner for whose turn it is. First time: pops in. Already showing the other side: flips.
func show_turn(is_player: bool) -> void:
	if _tw:
		_tw.kill()
	if not showing:
		showing = true
		player = is_player
		angle = round(angle / 360.0) * 360.0
		_paint(_front(), is_player)
		visible = true
		scale = Vector2(0.5, 0.5)
		modulate = Color(2.2, 2.2, 2.2, 0.0)
		_tw = create_tween().set_parallel()
		_tw.tween_property(self, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_tw.tween_property(self, "modulate", Color.WHITE, 0.3)
		return
	if is_player == player:
		return
	player = is_player
	# Snap any half-finished flip, paint the hidden face, then turn it toward the camera.
	angle = round(angle / 180.0) * 180.0
	_paint(1 - _front(), is_player)
	_tw = create_tween()
	_tw.tween_property(self, "angle", angle - 180.0, FLIP_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func hide_banner() -> void:
	if not showing:
		return
	showing = false
	if _tw:
		_tw.kill()
	_tw = create_tween()
	_tw.tween_property(self, "modulate:a", 0.0, 0.15)
	_tw.tween_callback(func(): visible = false)
