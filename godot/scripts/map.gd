extends Node2D
## Bản đồ ải dọc (2D): đường mòn chia nhánh từ dưới lên, rừng cây vẽ tay mọc kín
## phần còn lại, chừa chỗ cho đường và điểm dừng. Đèn ấm đi theo quân xúc xắc.
## Chạy riêng: godot --path . res://scenes/map.tscn  (thêm -- --seed=N để cố định bản đồ,
## -- --autotest=<thư mục> để tự đi 3 bước và chụp màn hình).
##
## Cách dựng: lưới ROWS hàng × LANES làn. Vẽ WALKS lối đi từ dưới lên, mỗi bước lên một
## hàng và lệch tối đa một làn, không cho hai đường cắt chéo nhau. Điểm nào có lối đi
## ghé qua thì thành điểm dừng. Cây được rải ngẫu nhiên, bỏ những cây có gốc hoặc tán
## đè lên đường/điểm dừng.

const FONT := preload("res://assets/ui/font.tres")
const TREE_DIR := "res://assets/map/trees/"
## Vật trang trí hai bên đường (lều, đá, đầu lâu…): mỗi ảnh trong thư mục xuất hiện 1–3 lần.
const PROP_DIR := "res://assets/map/props/"
const PROP_W := 170.0      # bề ngang một vật (thế giới)
const PROP_GAP := 650.0    # hai vật bất kỳ cách nhau ít nhất chừng này

const W := 720.0
const LANES := 3           # tối đa 3 điểm mỗi hàng
const LANE_X0 := 160.0    # làn trong cùng; chừa chỗ hai bên cho vật trang trí
const LANE_DX := 200.0
const ROWS := 9          # hàng điểm dừng giữa điểm xuất phát và trùm
const ROW_H := 391.0   # 230 × 1,7
const BOTTOM := 300.0    # khoảng trống dưới điểm xuất phát
const TOP := 330.0       # khoảng trống trên trùm
const WALKS := 3          # số lối đi vẽ từ dưới lên: 3 → hàng 1 điểm 17%, 2 điểm 65%, 3 điểm 18%
## Hàng ngay dưới trùm luôn là điểm Nghỉ (hồi máu trước trùm). Ải 1 không có.
const REST_BEFORE_BOSS := false
const FOLLOW_AT := 0.5   # camera giữ quân xúc xắc ở dòng này trên màn (0 đỉnh, 1 đáy): giữa màn
const BOSS_AT := 0.3     # cuộn lên hết cỡ thì trùm nằm ở dòng này (70% tính từ dưới lên)
const BEYOND := 1700.0  # rừng và mặt đất kéo dài thêm phía trên trùm (thấy được khi đứng ở trùm)
const TRI := 44.0        # nửa bề ngang tam giác điểm dừng

## Trận gồm cả quái thường và quái mạnh; Chợ là một trong các Sự kiện.
enum T { START, FIGHT, EVENT, REST, FORGE, BOSS }
const NAMES := {
	T.FIGHT: "Trận", T.EVENT: "Sự kiện", T.REST: "Nghỉ",
	T.FORGE: "Lò rèn", T.BOSS: "Trùm",
}

# Màu
const C_EDGE := Color(0.05, 0.04, 0.03)
const C_FILL := Color(0.31, 0.30, 0.28)
const C_FILL_ON := Color(0.55, 0.50, 0.41)
const C_FILL_DONE := Color(0.17, 0.16, 0.15)
const C_ICON := Color(0.84, 0.80, 0.70)
const C_ICON_ON := Color(1.0, 0.94, 0.76)
const C_ICON_DONE := Color(0.46, 0.43, 0.37)
const C_PATH := Color(0.82, 0.76, 0.62, 0.5)
const C_PATH_ON := Color(1.0, 0.92, 0.72, 1.0)
const C_PATH_DONE := Color(0.92, 0.26, 0.20, 1.0)  # đường đã đi: đỏ

## Nhúng trong trận (main.gd): chạm điểm dừng thì báo picked(loại) rồi chờ resume().
signal picked(kind: int)
var embedded := false
var zone_title := "ẢI 1 · PHÒNG TRỌ"
var waiting := false  # đã chọn điểm, đang chờ trận / chợ xong

var rng := RandomNumberGenerator.new()
## Seed to build with (set before adding the map; -1 = random). seed_used = the one built.
var forced_seed := -1
var seed_used := 0
var map_h := 0.0
## Mỗi điểm: {row, lane, pos, type, next: [id], prev: [id], tri: PackedVector2Array}
var nodes: Array = []
## Mỗi cạnh: {a, b, full: PackedVector2Array, pts: (đã cắt hai đầu), dashes: [PackedVector2Array]}
var edges: Array = []
var current := 0
var visited := {}
var taken := {}
var moving := false

var ground: MeshInstance2D
var trail: Node2D          # phần tĩnh: lối mòn, nét đứt, đĩa, bóng điểm dừng (vẽ lại khi đổi trạng thái)
var trail_fx: Node2D       # phần nhấp nháy mỗi khung: quầng sáng + nét đứt của đường đi được
var tree_atlas: Texture2D  # 5 ảnh cây ghép một hàng, để Godot gộp lần vẽ
var tree_regions: Array = []  # Rect2 của từng cây trong atlas
var live_regions: Array = []  # thông
var dead_regions: Array = []  # cây khô
var cull_cam_y := INF
var again_btn: Button
var shadows: Node2D
var forest: Node2D
var marks: Node2D
var token: Node2D
var token_art: Node2D
var cam: Camera2D
var dark_rect: ColorRect
var glow_rect: ColorRect
var fireflies: Node2D
var flies: Array = []
const FIREFLIES := 70                       # số đom đóm trên cả bản đồ
const C_FLY := Color(0.82, 1.0, 0.45)       # màu đom đóm
const HAZE_DEPTH := 0.36                    # lớp mờ tối phủ từ đỉnh màn xuống tới đây (0..1)
var toast: Label
var light_pos := Vector2(360, 900)
var tree_shadows: Array = []   # [pos, width, sprite, full_scale]

## Màn mở bản đồ: một "sóng" chạy từ điểm xuất phát lên tới trùm, đi qua đâu thì cây ở đó
## lật dựng lên (từ nằm ngả ra sau thành đứng thẳng), điểm dừng phóng to ra, lối mòn hiện ra.
## Camera lướt theo sóng tới trùm rồi quay về nhân vật. Chạm màn hình để bỏ qua.
const INTRO_SWEEP := 2.8     # giây sóng chạy hết bản đồ
const INTRO_HOLD := 0.5      # giây dừng ở trùm trước khi quay về
const INTRO_BACK := 1.3      # giây camera quay về nhân vật
const TREE_JITTER := 0.6     # cây dựng lên trễ ngẫu nhiên tối đa chừng này giây sau khi sóng qua
const TREE_FLIP := 0.55      # giây một cây lật dựng lên
const ICON_POP := 0.45       # giây một điểm dừng phóng to ra
var intro_t := -1.0          # < 0: không chạy
var intro_items: Array = []  # [t0, node, kiểu 0 cây / 1 điểm dừng, scale đầy đủ], xếp theo t0
var intro_next := 0

## Huy hiệu vẽ tay cho từng loại điểm (assets/map/icons/, gốc to ở icons/src/).
const ICON_DIR := "res://assets/map/icons/"
const ICON_FILES := {T.FIGHT: "fight", T.EVENT: "event", T.REST: "rest", T.FORGE: "forge", T.BOSS: "boss"}
const BADGE_W := 112.0   # bề ngang huy hiệu (thế giới); trùm to gấp 1,5
var icons := {}
var tree_tex: Array = []
var prop_tex: Array = []

var drag_down := false
var drag_moved := 0.0
var shot_dir := ""

# ---------------------------------------------------------------- shaders

## Phối cảnh 3D: mặt đất là một mặt phẳng nghiêng ra xa (như nhìn bàn từ ghế ngồi).
## Gọi g là độ cao trong khung camera (0 ở đáy, 1 ở đỉnh), độ sâu z = 1 + TILT·g.
## Tỉ lệ ngang = SB / z (SB ở đáy màn); mặt đất co dọc nhanh hơn (∝ VB / z²) nên càng xa
## các hàng càng sát nhau. Camera thu nhỏ ZOOM để khung camera phủ hết phần nhìn thấy.
## Mặt đất (lối mòn, bóng, nền) bị kéo theo từng đỉnh; cây, điểm dừng, quân xúc xắc đứng
## thẳng, chỉ to nhỏ quanh gốc. Công thức giống hệt ở _proj()/_unproj()/_vscale().
const SB := 1.2     # tỉ lệ ở đáy màn
const VB := 0.9     # mặt đất co dọc ở đáy màn (1 = nhìn thẳng từ trên xuống)
const TILT := 1.5	# càng lớn càng sâu: xa càng nhỏ
## Độ cong mặt đất (như đi trên quả địa cầu, kiểu Animal Crossing): càng xa càng chúi
## xuống (CURVE·g²), hai bên mép chúi thêm (SIDE_CURVE·x²·g) nên chân trời cong tròn;
## vật đứng ở xa ngả ra sau (thấp đi, LEAN) và ở hai bên nghiêng ra ngoài theo mặt cầu.
const CURVE := 0.2
const SIDE_CURVE := 0.2
const LEAN := 0.5
## Tự tính từ TILT và CURVE: đỉnh màn hình (ở giữa) rơi vào G_TOP chiều cao khung camera,
## chừa chỗ cho hai góc trên bị cong xuống, để khung luôn phủ hết màn.
const G_TOP := 0.85
## Phần dưới đáy khung camera: chặn để độ sâu z không xuống dưới 0,3 (z âm là lật ngược
## cả mặt đất phía sau lưng lên màn hình).
const G_LOW := -0.7 / TILT
const ZOOM := SB * VB * (1.0 - 1.0 / (1.0 + TILT * G_TOP)) / (TILT * (1.0 + CURVE * G_TOP * G_TOP))
const PROJ := """
const float ZOOM = %s;
const float SB = %s;
const float VB = %s;
const float TILT = %s;
const float CURVE = %s;
const float SIDE_CURVE = %s;
const float LEAN = %s;
const float G_LOW = %s;
// g: 0 ở đáy khung camera, 1 ở đỉnh (clip y: -1 là đỉnh màn). Chặn trên 1.15: xa hơn nữa
// là sau đường cong, không được gập ngược vào màn hình.
float p_g(vec2 c){ return clamp((1.0 - c.y) * 0.5, G_LOW, 1.15); }
float p_z(vec2 c){ return 1.0 + TILT * p_g(c); }
float p_scale(vec2 c){ return SB / (ZOOM * p_z(c)); }
vec2 p_proj(vec2 c){
	float g = p_g(c);
	float x = c.x * p_scale(c);
	float y = SB * VB / ZOOM * (1.0 - 1.0 / p_z(c)) / TILT - CURVE * g * g - SIDE_CURVE * x * x * max(g, 0.0);
	return vec2(x, 1.0 - 2.0 * y);
}
""" % ["%.5f" % ZOOM, "%.4f" % SB, "%.4f" % VB, "%.4f" % TILT, "%.4f" % CURVE, "%.4f" % SIDE_CURVE, "%.4f" % LEAN, "%.4f" % G_LOW]
## Đỉnh nằm trên mặt đất.
const PLANE_VTX := """
	mat4 m = SCREEN_MATRIX * CANVAS_MATRIX * MODEL_MATRIX;
	vec4 c = m * vec4(VERTEX, 0.0, 1.0);
	c.xy = p_proj(c.xy);
	VERTEX = (inverse(m) * c).xy;
"""
## Vật đứng (cây, quân): giữ thẳng, phóng to quanh gốc (gốc toạ độ của node).
const BILL_VTX := """
	mat4 m = SCREEN_MATRIX * CANVAS_MATRIX * MODEL_MATRIX;
	vec4 a = m * vec4(0.0, 0.0, 0.0, 1.0);
	vec4 c = m * vec4(VERTEX, 0.0, 1.0);
	// lệch so với gốc, đổi sang pixel để xoay đúng tỉ lệ
	vec2 px = vec2(abs(SCREEN_MATRIX[0][0]), abs(SCREEN_MATRIX[1][1]));
	vec2 off = (c.xy - a.xy) * p_scale(a.xy) / px;
	vec2 ap = p_proj(a.xy);
	float ga = max(p_g(a.xy), 0.0);
	off.y *= 1.0 - LEAN * ga;  // ngả ra sau theo độ cong
	// hai bên nghiêng ra ngoài theo dốc của mặt cầu
	float ang = atan(2.0 * SIDE_CURVE * ap.x * ga * px.x / px.y);
	off = vec2(off.x * cos(ang) - off.y * sin(ang), off.x * sin(ang) + off.y * cos(ang));
	c.xy = ap + off * px;
	VERTEX = (inverse(m) * c).xy;
"""
## Vật đứng không đung đưa (vật trang trí), có sương xa như cây.
const SH_PROP := "shader_type canvas_item;\n" + PROJ + """
varying float fog;
void vertex(){""" + BILL_VTX + """	fog = smoothstep(0.1, 1.0, p_g(a.xy));
}
void fragment(){
	vec4 t = texture(TEXTURE, UV) * COLOR;
	COLOR = vec4(mix(t.rgb, vec3(0.05, 0.06, 0.07), fog * 0.45), t.a);
}
"""
const SH_PLANE := "shader_type canvas_item;\n" + PROJ + "void vertex(){" + PLANE_VTX + "}\n"
const SH_BILL := "shader_type canvas_item;\n" + PROJ + "void vertex(){" + BILL_VTX + "}\n"

const SH_GROUND := """
shader_type canvas_item;
""" + PROJ + "varying float fog;\nvoid vertex(){" + PLANE_VTX + "\tfog = smoothstep(0.1, 1.0, p_g(c.xy));\n}\n" + """
uniform vec2 size;
float h(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float n(vec2 p){ vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y); }
void fragment(){
	vec2 p = UV * size;
	float v = n(p / 110.0) * 0.55 + n(p / 30.0) * 0.3 + n(p / 6.0) * 0.15;
	COLOR = vec4(mix(mix(vec3(0.17, 0.16, 0.12), vec3(0.29, 0.26, 0.19), v), vec3(0.05, 0.06, 0.07), fog * 0.45), 1.0);
}
"""

## Vẽ mọi thứ một màu (màu đỉnh), chỉ lấy độ trong của ảnh: icon nét thành hình bóng.
const SH_SILHOUETTE := """
shader_type canvas_item;
varying vec4 tint;
void vertex(){ tint = COLOR; }
void fragment(){ COLOR = vec4(tint.rgb, tint.a * texture(TEXTURE, UV).a); }
"""
## Huy hiệu điểm dừng: dựng đứng có phối cảnh, xa thì chìm vào sương.
const SH_MARKS := "shader_type canvas_item;\n" + PROJ + """
varying float fog;
void vertex(){""" + BILL_VTX + """	fog = smoothstep(0.15, 1.0, p_g(a.xy)) * 0.3;
}
void fragment(){
	vec4 t = texture(TEXTURE, UV) * COLOR;
	COLOR = vec4(mix(t.rgb, vec3(0.05, 0.06, 0.07), fog), t.a);
}
"""

## Cây đung đưa nhẹ, ngọn lắc nhiều hơn gốc, mỗi cây lệch pha theo vị trí; đứng thẳng có phối cảnh.
const SH_SWAY := "shader_type canvas_item;\n" + PROJ + """
varying float fog;
varying float shade;
void vertex(){
	// đậm nhạt từng cây lấy từ vị trí (không dùng modulate riêng: modulate khác nhau làm Godot
	// không gộp được các cây vào một lần vẽ)
	shade = mix(0.72, 1.0, fract(sin(dot(MODEL_MATRIX[3].xy, vec2(12.9898, 78.233))) * 43758.5453));
	float ph = MODEL_MATRIX[3].x * 0.013 + MODEL_MATRIX[3].y * 0.009;
	VERTEX.x += sin(TIME * 1.1 + ph) * (1.0 - UV.y) * (1.0 - UV.y) * 9.0;
""" + BILL_VTX + """	fog = smoothstep(0.1, 1.0, p_g(a.xy));
}
void fragment(){
	vec4 t = texture(TEXTURE, UV) * COLOR;
	t.rgb *= vec3(shade, shade, shade * 0.97);
	COLOR = vec4(mix(t.rgb, vec3(0.05, 0.06, 0.07), fog * 0.45), t.a);
}
"""

const SH_DARK := """
shader_type canvas_item;
uniform vec2 light;
uniform vec2 size;
uniform float radius = 520.0;
void fragment(){
	float d = distance(UV * size, light) / radius;
	float a = smoothstep(0.35, 1.3, d) * 0.8;
	vec2 e = abs(UV - 0.5) * 2.0;
	a = max(a, smoothstep(0.7, 1.05, max(e.x * 0.9, e.y)) * 0.75);
	COLOR = vec4(0.02, 0.012, 0.005, a);
}
"""

## Phía xa (đỉnh màn) mờ dần và tối dần, hai góc trên tối hơn giữa. Đọc lại màn hình đã vẽ,
## làm mờ kiểu gaussian với bán kính tăng dần lên trên.
const SH_HAZE := """
shader_type canvas_item;
uniform sampler2D scr : hint_screen_texture, filter_linear, repeat_disable;
uniform float depth = %s;
void fragment(){
	float t = smoothstep(depth, 0.0, SCREEN_UV.y);        // 0 ở mép dưới lớp, 1 ở đỉnh màn
	float corner = abs(SCREEN_UV.x - 0.5) * 2.0;
	vec2 px = SCREEN_PIXEL_SIZE * (0.5 + t * t * 3.5);
	vec3 sum = vec3(0.0);
	float wsum = 0.0;
	for (int y = -3; y <= 3; y++) {
		for (int x = -3; x <= 3; x++) {
			float w = exp(-float(x * x + y * y) / 8.0);
			sum += texture(scr, SCREEN_UV + vec2(float(x), float(y)) * px).rgb * w;
			wsum += w;
		}
	}
	float dark = t * (0.45 + 0.4 * corner * corner);
	COLOR = vec4(sum / wsum * (1.0 - dark), 1.0);
}
""" % HAZE_DEPTH

const SH_GLOW := """
shader_type canvas_item;
render_mode blend_add;
uniform vec2 light;
uniform vec2 size;
uniform float radius = 520.0;
void fragment(){
	float d = clamp(distance(UV * size, light) / radius, 0.0, 1.0);
	COLOR = vec4(vec3(1.0, 0.55, 0.18) * pow(1.0 - d, 2.2) * 0.22, 1.0);
}
"""

func _shader(code: String) -> ShaderMaterial:
	var s := Shader.new()
	s.code = code
	var m := ShaderMaterial.new()
	m.shader = s
	return m

# ---------------------------------------------------------------- setup

func _ready() -> void:
	var seed_v := randi()
	for a in ([] if embedded else OS.get_cmdline_user_args()):
		if a.begins_with("--seed="):
			seed_v = int(a.get_slice("=", 1))
		elif a.begins_with("--autotest="):
			shot_dir = a.get_slice("=", 1)
	if shot_dir != "" and not "--seed=" in " ".join(OS.get_cmdline_user_args()):
		seed_v = 7
	if forced_seed >= 0:
		seed_v = forced_seed
	for f in DirAccess.get_files_at(TREE_DIR):
		if f.ends_with(".png"):
			tree_tex.append(load(TREE_DIR + f))
	for f in DirAccess.get_files_at(PROP_DIR):
		if f.ends_with(".png") or f.ends_with(".png.import"):
			var path := PROP_DIR + f.trim_suffix(".import")
			if not prop_tex.any(func(t): return t.resource_path == path):
				prop_tex.append(load(path))
	if tree_tex.is_empty():  # bản xuất: tên file .png đã thành .import
		for f in DirAccess.get_files_at(TREE_DIR):
			if f.ends_with(".png.import"):
				tree_tex.append(load(TREE_DIR + f.trim_suffix(".import")))
	for k in ICON_FILES:
		icons[k] = load(ICON_DIR + ICON_FILES[k] + ".png")
	_build_tree_atlas()
	_build_layers()
	_build_hud()
	if embedded:
		_new_map(seed_v)
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--stats="):
			_stats(int(a.get_slice("=", 1)))
			get_tree().quit()
			return
	var t0 := Time.get_ticks_usec()
	_new_map(seed_v)
	var build_ms := (Time.get_ticks_usec() - t0) / 1000.0
	if shot_dir != "":
		_autotest()
	if "--perf" in OS.get_cmdline_user_args():
		_perf(build_ms)

## Đo tải: thời gian dựng bản đồ, số node, khung hình sau màn mở. Chạy: -- --perf
func _perf(build_ms: float) -> void:
	while intro_t >= 0.0:
		await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout
	var frames := 0
	var start := Time.get_ticks_usec()
	while Time.get_ticks_usec() - start < 3_000_000:
		await get_tree().process_frame
		frames += 1
	var shown := 0
	for c in forest.get_children():
		if (c as CanvasItem).visible:
			shown += 1
	print("dựng bản đồ: %.0f ms | cây + vật: %d (đang hiện %d) | đom đóm: %d | node: %d" % [build_ms, forest.get_child_count(), shown, flies.size(), Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
	if "--perf-noforest" in OS.get_cmdline_user_args():
		forest.visible = false
		await get_tree().create_timer(0.3).timeout
		print("không cây: draw calls %d" % Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	print("FPS: %.0f | draw calls: %d | bộ nhớ: %.0f MB | VRAM: %.0f MB" % [frames / 3.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	get_tree().quit()

func _build_layers() -> void:
	ground = MeshInstance2D.new()
	ground.material = _shader(SH_GROUND)
	add_child(ground)
	var plane := _shader(SH_PLANE)
	trail = Node2D.new()
	trail.material = plane
	trail.draw.connect(_draw_trail)
	add_child(trail)
	trail_fx = Node2D.new()
	trail_fx.material = plane
	trail_fx.draw.connect(_draw_trail_fx)
	add_child(trail_fx)
	shadows = Node2D.new()
	shadows.material = plane
	shadows.draw.connect(_draw_shadows)
	add_child(shadows)
	forest = Node2D.new()
	forest.y_sort_enabled = true
	add_child(forest)
	marks = Node2D.new()
	add_child(marks)
	token = Node2D.new()
	token.material = plane
	add_child(token)
	token_art = Node2D.new()
	token_art.material = _shader(SH_BILL)
	token_art.draw.connect(_draw_die)
	token.add_child(token_art)
	token.draw.connect(func(): token.draw_set_transform(Vector2(0, 26), 0, Vector2(1, 0.32)); token.draw_circle(Vector2.ZERO, 30, Color(0, 0, 0, 0.45)))
	cam = Camera2D.new()
	cam.zoom = Vector2.ONE * ZOOM
	add_child(cam)
	cam.make_current()

	var fx := CanvasLayer.new()
	fx.layer = 5
	add_child(fx)
	dark_rect = ColorRect.new()
	dark_rect.material = _shader(SH_DARK)
	glow_rect = ColorRect.new()
	glow_rect.material = _shader(SH_GLOW)
	# lớp mờ + tối ở nửa trên, vẽ trước lớp tối theo đèn (cùng layer, thêm trước)
	var haze := ColorRect.new()
	haze.material = _shader(SH_HAZE)
	haze.set_anchors_preset(Control.PRESET_TOP_WIDE)
	haze.anchor_bottom = HAZE_DEPTH
	haze.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx.add_child(haze)
	for r in [glow_rect, dark_rect]:
		r.set_anchors_preset(Control.PRESET_FULL_RECT)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fx.add_child(r)

	# đom đóm: vẽ trên lớp tối để vẫn sáng trong bóng đêm, vị trí tính theo phối cảnh
	var ffl := CanvasLayer.new()
	ffl.layer = 6
	add_child(ffl)
	fireflies = Node2D.new()
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	fireflies.material = add
	fireflies.draw.connect(_draw_fireflies)
	ffl.add_child(fireflies)

func _label(text: String, size: int, col: Color, outline := 8) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0.06, 0.03, 0.01))
	l.add_theme_constant_override("outline_size", outline)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _build_hud() -> void:
	var hud := CanvasLayer.new()
	hud.layer = 10
	add_child(hud)
	var title := _label(zone_title, 50, Color(0.98, 0.72, 0.38), 12)
	title.set_anchors_preset(Control.PRESET_TOP_WIDE)
	title.position.y = 34
	hud.add_child(title)
	var sub := _label("Chạm điểm sáng để đi tiếp · kéo để xem bản đồ", 24, Color(0.9, 0.82, 0.66), 6)
	sub.set_anchors_preset(Control.PRESET_TOP_WIDE)
	sub.position.y = 98
	hud.add_child(sub)

	var legend := Control.new()
	legend.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	legend.custom_minimum_size.y = 170
	legend.offset_top = -170
	legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
	legend.draw.connect(func(): _draw_legend(legend))
	hud.add_child(legend)

	var again := Button.new()
	again_btn = again
	again.text = "Bản đồ mới"
	again.add_theme_font_override("font", FONT)
	again.add_theme_font_size_override("font_size", 22)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.07, 0.04, 0.75)
	sb.border_color = Color(0.6, 0.45, 0.25)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(10)
	again.add_theme_stylebox_override("normal", sb)
	again.add_theme_stylebox_override("hover", sb)
	again.add_theme_stylebox_override("pressed", sb)
	again.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	again.position = Vector2(-160, 140)
	again.pressed.connect(func():
		if intro_t >= 0.0:
			_finish_intro()
		if not moving:
			_new_map(randi()))
	again.visible = not embedded
	hud.add_child(again)

	toast = _label("", 44, Color(1, 0.88, 0.6), 12)
	toast.set_anchors_preset(Control.PRESET_CENTER)
	toast.modulate.a = 0
	hud.add_child(toast)

# ---------------------------------------------------------------- generation

func _row_y(r: int) -> float:
	return map_h - BOTTOM - (r + 1) * ROW_H

func _new_map(seed_v: int) -> void:
	print("map seed ", seed_v)
	seed_used = seed_v
	rng.seed = seed_v
	map_h = BOTTOM + (ROWS + 1) * ROW_H + TOP
	nodes.clear()
	edges.clear()
	visited.clear()
	taken.clear()
	var grid := {}  # Vector2i(row, lane) -> id
	var start := _add_node(-1, -1, Vector2(W / 2, map_h - BOTTOM), T.START)
	var boss := -1
	var links := {}  # Vector3i(row, lane, lane2) có cạnh hàng row → row+1
	var first_lane := -1
	for w in WALKS:
		var c := rng.randi_range(0, LANES - 1)
		if w == 1:
			while c == first_lane:
				c = rng.randi_range(0, LANES - 1)
		if w == 0:
			first_lane = c
		var prev := start
		for r in ROWS:
			if r > 0:
				var opts: Array = []
				for d in [-1, 0, 1]:
					var c2: int = c + d
					if c2 < 0 or c2 >= LANES:
						continue
					# không cắt chéo cạnh đã có giữa hai hàng này
					if d != 0 and links.has(Vector3i(r - 1, c2, c)):
						continue
					opts.append(c2)
				var nc: int = opts[rng.randi_range(0, opts.size() - 1)]
				links[Vector3i(r - 1, c, nc)] = true
				c = nc
			var key := Vector2i(r, c)
			if not grid.has(key):
				var x := LANE_X0 + c * LANE_DX + rng.randf_range(-24, 24)
				grid[key] = _add_node(r, c, Vector2(x, _row_y(r) + rng.randf_range(-22, 22)), T.FIGHT)
			_link(prev, grid[key])
			prev = grid[key]
		if boss < 0:
			boss = _add_node(ROWS, -1, Vector2(W / 2, _row_y(ROWS)), T.BOSS)
		_link(prev, boss)
	_spread_rows()
	_assign_types()
	if stats_mode:
		return
	for e in edges:
		_shape_edge(e)
	for n in nodes:
		n["tri"] = _tri(n["pos"], TRI * (1.5 if n["type"] == T.BOSS else 1.0))
	current = start
	visited[start] = true
	# tháo khỏi cây ngay (queue_free chỉ xoá cuối khung, màn mở sẽ nhặt nhầm node cũ)
	for c in marks.get_children():
		marks.remove_child(c)
		c.queue_free()
	var badge_mat := _shader(SH_MARKS)
	for id in nodes.size():
		if nodes[id]["type"] == T.START:
			continue
		var b := Node2D.new()
		b.position = nodes[id]["pos"]
		b.material = badge_mat
		b.draw.connect(_draw_mark.bind(id, b))
		nodes[id]["badge"] = b
		marks.add_child(b)
	_plant_forest()
	_spawn_fireflies()
	var grect := Rect2(-500, -BEYOND - 200, W + 1000, map_h + BEYOND + 1100)
	ground.mesh = _grid_mesh(grect, 60.0)
	(ground.material as ShaderMaterial).set_shader_parameter("size", grect.size)
	token.position = nodes[start]["pos"]
	token.queue_redraw()
	cam.position = Vector2(W / 2, _cam_clamp(_cam_for(nodes[start]["pos"].y, FOLLOW_AT)))
	cam.reset_smoothing()
	trail.queue_redraw()
	shadows.queue_redraw()
	_start_intro()

## Hàng ít điểm thì giãn rộng ra (2 điểm cách nhau ROW_SPREAD[2]…), giữ nguyên thứ tự trái
## phải nên đường vẫn không cắt chéo. Tâm nhóm giữ gần chỗ cũ, rồi đẩy vào trong khoảng các làn.
const ROW_SPREAD := {2: 290.0}

func _spread_rows() -> void:
	var lo := LANE_X0
	var hi := LANE_X0 + (LANES - 1) * LANE_DX
	for r in ROWS:
		var ids: Array = []
		for id in nodes.size():
			if nodes[id]["row"] == r:
				ids.append(id)
		if not ROW_SPREAD.has(ids.size()):
			continue
		ids.sort_custom(func(a, b): return nodes[a]["lane"] < nodes[b]["lane"])
		var gap: float = ROW_SPREAD[ids.size()]
		var mid := 0.0
		for id in ids:
			mid += LANE_X0 + nodes[id]["lane"] * LANE_DX
		mid /= ids.size()
		var half := gap * (ids.size() - 1) / 2.0
		mid = clampf(mid, lo + half, hi - half)
		for i in ids.size():
			var n: Dictionary = nodes[ids[i]]
			var jitter: float = n["pos"].x - (LANE_X0 + n["lane"] * LANE_DX)
			n["pos"].x = mid - half + i * gap + jitter

# ---------------------------------------------------------------- stats

var stats_mode := false

## Thống kê: tạo n bản đồ, mỗi bản đi ngẫu nhiên (chọn đều các nhánh) từ xuất phát tới trùm,
## đếm số điểm mỗi loại gặp trên đường. In thêm ít nhất / nhiều nhất số trận có thể gặp
## trên một bản đồ (chọn đường né trận nhất / nhiều trận nhất). Chạy:
## godot --headless --path . res://scenes/map.tscn -- --stats=2000
func _stats(n: int) -> void:
	stats_mode = true
	var kinds := [T.FIGHT, T.EVENT, T.REST, T.FORGE]
	var sum := {}
	for k in kinds:
		sum[k] = 0.0
	var min_f := 0.0
	var row_sizes := [0, 0, 0, 0]  # số hàng có 1 / 2 / 3 điểm
	var max_f := 0.0
	var walk := RandomNumberGenerator.new()
	walk.seed = 12345
	for i in n:
		_new_map(1000 + i)
		var cur := 0
		while nodes[cur]["type"] != T.BOSS:
			var nx: Array = nodes[cur]["next"]
			cur = nx[walk.randi_range(0, nx.size() - 1)]
			var t: int = nodes[cur]["type"]
			if sum.has(t):
				sum[t] += 1
		var per_row := {}
		for nd in nodes:
			if nd["row"] >= 0 and nd["row"] < ROWS:
				per_row[nd["row"]] = per_row.get(nd["row"], 0) + 1
		for r in per_row:
			row_sizes[per_row[r]] += 1
		var best := _fight_range()
		min_f += best.x
		max_f += best.y
	print("--- %d bản đồ, %d hàng giữa xuất phát và trùm, đi ngẫu nhiên ---" % [n, ROWS])
	for k in kinds:
		print("%-10s %.2f" % [NAMES[k], sum[k] / n])
	var rs: float = row_sizes[1] + row_sizes[2] + row_sizes[3]
	print("Hàng 1 điểm %.0f%% | 2 điểm %.0f%% | 3 điểm %.0f%%" % [row_sizes[1] * 100 / rs, row_sizes[2] * 100 / rs, row_sizes[3] * 100 / rs])
	print("Trận: ít nhất %.2f, nhiều nhất %.2f nếu chọn đường, + 1 trùm" % [min_f / n, max_f / n])
	set_process(false)  # không vẽ bản đồ dở dang trước khi thoát
	for c in get_children():
		if c is CanvasItem:
			(c as CanvasItem).visible = false

## Số trận (thường + mạnh) ít nhất và nhiều nhất trên mọi đường từ xuất phát tới trùm.
func _fight_range() -> Vector2:
	var memo := {}
	var f := func(self_ref: Callable, id: int) -> Vector2:
		if memo.has(id):
			return memo[id]
		var t: int = nodes[id]["type"]
		var c := 1.0 if t == T.FIGHT else 0.0
		var r := Vector2(0, 0)
		if not nodes[id]["next"].is_empty():
			r = Vector2(INF, -INF)
			for nx in nodes[id]["next"]:
				var v: Vector2 = self_ref.call(self_ref, nx)
				r = Vector2(minf(r.x, v.x), maxf(r.y, v.y))
		var out := r + Vector2(c, c)
		memo[id] = out
		return out
	return f.call(f, 0)

func _add_node(r: int, lane: int, p: Vector2, t: int) -> int:
	nodes.append({"row": r, "lane": lane, "pos": p, "type": t, "next": [], "prev": []})
	return nodes.size() - 1

func _link(a: int, b: int) -> void:
	if b in nodes[a]["next"]:
		return
	nodes[a]["next"].append(b)
	nodes[b]["prev"].append(a)
	edges.append({"a": a, "b": b, "i": edges.size()})

func _assign_types() -> void:
	var weights := [[T.FIGHT, 55], [T.EVENT, 27], [T.REST, 10], [T.FORGE, 8]]
	var has_forge := false
	for id in nodes.size():
		var n: Dictionary = nodes[id]
		var r: int = n["row"]
		if n["type"] in [T.START, T.BOSS]:
			continue
		if r == 0:
			n["type"] = T.FIGHT
			continue
		if r == ROWS - 1 and REST_BEFORE_BOSS:
			n["type"] = T.REST
			continue
		for _try in 12:
			var roll := rng.randi_range(1, 100)
			var t: int = T.FIGHT
			for wt in weights:
				roll -= wt[1]
				if roll <= 0:
					t = wt[0]
					break
			if t == T.FORGE and r < 2: continue
			if t == T.REST and (r < 3 or r > ROWS - 3): continue
			var clash := false
			for p in n["prev"]:
				if nodes[p]["type"] == t and t != T.FIGHT:
					clash = true
			if clash: continue
			n["type"] = t
			break
		has_forge = has_forge or n["type"] == T.FORGE
	if not has_forge:  # luôn có ít nhất một Lò rèn
		for n in nodes:
			if n["row"] == ROWS / 2:
				n["type"] = T.FORGE
				break

## Đường cong nhẹ giữa hai điểm, cắt bỏ phần nằm dưới biểu tượng, rồi băm thành nét đứt.
func _shape_edge(e: Dictionary) -> void:
	var a: Vector2 = nodes[e["a"]]["pos"]
	var b: Vector2 = nodes[e["b"]]["pos"]
	var perp := (b - a).orthogonal().normalized()
	var ctrl := (a + b) / 2 + perp * rng.randf_range(-30, 30)
	var full := PackedVector2Array()
	var steps := int(a.distance_to(b) / 6)
	for i in steps + 1:
		var t := float(i) / steps
		full.append(a.lerp(ctrl, t).lerp(ctrl.lerp(b, t), t))
	e["full"] = full
	var ra := 70.0 if nodes[e["a"]]["type"] == T.BOSS else (40.0 if nodes[e["a"]]["type"] == T.START else 50.0)
	var rb := 84.0 if nodes[e["b"]]["type"] == T.BOSS else 50.0
	var pts := PackedVector2Array()
	for p in full:
		if p.distance_to(a) > ra and p.distance_to(b) > rb:
			pts.append(p)
	e["pts"] = pts
	# nét đứt kiểu quét cọ: mỗi nét là tứ giác méo, dài ngắn và nghiêng khác nhau
	var dashes: Array = []
	var acc := 0.0
	var on := true
	var seg_len := rng.randf_range(8, 13)
	for i in range(1, pts.size()):
		var p0 := pts[i - 1]
		var p1 := pts[i]
		acc += p0.distance_to(p1)
		if acc < seg_len:
			continue
		acc = 0.0
		if on:
			var d := (p1 - p0).normalized().rotated(rng.randf_range(-0.22, 0.22))
			var nrm := d.orthogonal()
			var half := rng.randf_range(5.0, 8.0)
			var w1 := rng.randf_range(2.0, 3.6)
			var w2 := rng.randf_range(1.6, 3.2)
			var c := p1 + nrm * rng.randf_range(-1.5, 1.5)
			dashes.append(PackedVector2Array([c - d * half - nrm * w1, c + d * half - nrm * w2,
				c + d * half * 1.1 + nrm * w2 * 0.8, c - d * half * 0.9 + nrm * w1]))
		on = not on
		seg_len = rng.randf_range(8, 13) if on else rng.randf_range(6, 10)
	e["dashes"] = dashes

func _tri(c: Vector2, s: float) -> PackedVector2Array:
	var j := func(): return Vector2(rng.randf_range(-2.5, 2.5), rng.randf_range(-2.5, 2.5))
	return PackedVector2Array([c + Vector2(-s, -s * 0.62) + j.call(), c + Vector2(0, -s * 0.70) + j.call(),
		c + Vector2(s, -s * 0.62) + j.call(), c + Vector2(s * 0.45, s * 0.2) + j.call(),
		c + Vector2(0, s * 0.98) + j.call(), c + Vector2(-s * 0.45, s * 0.2) + j.call()])

# ---------------------------------------------------------------- forest

const CELL := 64.0
## Cây khô (ảnh tên bắt đầu bằng "dead"): chừng này phần cây là cây khô, còn lại là thông.
const DEAD_TREE_CHANCE := 0.15
const TREE_GAP := 48.0  # khoảng cách tối thiểu giữa hai gốc cây (to hơn = thưa hơn; cũ 33)

func _plant_forest() -> void:
	for c in forest.get_children():
		forest.remove_child(c)
		c.queue_free()
	tree_shadows.clear()
	# điểm mẫu của đường và điểm dừng, chia lưới để tra khoảng cách nhanh
	var path_grid := {}
	for e in edges:
		var full: PackedVector2Array = e["full"]
		for i in range(0, full.size(), 2):
			var k := Vector2i(floori(full[i].x / CELL), floori(full[i].y / CELL))
			if not path_grid.has(k):
				path_grid[k] = PackedVector2Array()
			path_grid[k].append(full[i])
	var props := _place_props(path_grid)
	var sway := _shader(SH_SWAY)
	var x0 := -440.0  # xa thì màn hình nhìn rộng ra hai bên
	var x1 := W + 440.0
	var y0 := -BEYOND
	var y1 := map_h + 700.0  # đủ rừng dưới điểm xuất phát khi nó ở giữa màn
	# lưới so le, mỗi ô một ứng viên lệch ngẫu nhiên: nhanh hơn nhiều so với thử điểm ngẫu nhiên
	var step := TREE_GAP * 1.2
	var row := 0
	var gy := y0
	while gy < y1:
		var gx := x0 + (step * 0.5 if row % 2 == 1 else 0.0)
		while gx < x1:
			var base := Vector2(gx + rng.randf_range(-0.36, 0.36) * step, gy + rng.randf_range(-0.36, 0.36) * step)
			gx += step
			var h := rng.randf_range(132, 201)  # 115–175 × 1,15
			# gốc, giữa tán, ngọn: khoảng cách tối thiểu tới đường và điểm dừng
			if _near(path_grid, base, 34) or _near(path_grid, base - Vector2(0, h * 0.4), 26) \
					or _near(path_grid, base - Vector2(0, h * 0.78), 18):
				continue
			if _near_node(base, 68) or _near_node(base - Vector2(0, h * 0.45), 56) or _near_node(base - Vector2(0, h * 0.8), 48):
				continue
			# không mọc chắn trước hay sát sau vật trang trí
			var blocked := false
			for q in props:
				var d: Vector2 = base - (q[0] as Vector2)
				if absf(d.x) < q[1] + 15 and d.y > -70 and d.y < 130:
					blocked = true
			if blocked:
				continue
			var s := Sprite2D.new()
			var pool: Array = dead_regions if (rng.randf() < DEAD_TREE_CHANCE and not dead_regions.is_empty()) else live_regions
			var reg: Rect2 = pool[rng.randi_range(0, pool.size() - 1)]
			s.texture = tree_atlas
			s.region_enabled = true
			s.region_rect = reg
			s.offset = Vector2(0, -reg.size.y / 2.0 + 4)
			s.scale = Vector2.ONE * h / reg.size.y
			if rng.randf() < 0.5:
				s.scale.x = -s.scale.x  # lật bằng scale âm (flip_h cũng làm vỡ việc gộp lần vẽ)
			s.position = base
			s.material = sway
			forest.add_child(s)
			tree_shadows.append([base, reg.size.x * absf(s.scale.x) * 0.5, s, s.scale.y])
		gy += step
		row += 1
	cull_cam_y = INF

## Ghép các ảnh cây (cùng chiều cao) thành một ảnh: cây dùng chung texture + material thì
## Godot gộp được nhiều cây vào một lần vẽ.
func _build_tree_atlas() -> void:
	var imgs: Array = []
	var w := 0
	var h := 0
	for t: Texture2D in tree_tex:
		var im := t.get_image()
		if im.is_compressed():
			im.decompress()
		im.convert(Image.FORMAT_RGBA8)
		imgs.append(im)
		w += im.get_width() + 2
		h = maxi(h, im.get_height())
	var atlas := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var x := 0
	tree_regions.clear()
	live_regions.clear()
	dead_regions.clear()
	for im: Image in imgs:
		atlas.blit_rect(im, Rect2i(Vector2i.ZERO, im.get_size()), Vector2i(x, h - im.get_height()))
		tree_regions.append(Rect2(x, h - im.get_height(), im.get_width(), im.get_height()))
		var dead: bool = (tree_tex[tree_regions.size() - 1] as Texture2D).resource_path.get_file().begins_with("dead")
		(dead_regions if dead else live_regions).append(tree_regions[-1])
		x += im.get_width() + 2
	tree_atlas = ImageTexture.create_from_image(atlas)

## Ẩn cây và vật ngoài màn hình. Khung camera thu nhỏ để làm phối cảnh nên Godot tưởng
## gần hết rừng đều trong khung; tự tính bằng phối cảnh thật. Chỉ chạy khi camera đã dịch.
func _cull_trees() -> void:
	if absf(cam.position.y - cull_cam_y) < 0.5:
		return
	cull_cam_y = cam.position.y
	var vs := get_viewport_rect().size
	var ct := get_canvas_transform()
	var inv := ct.affine_inverse()
	var top_w: float = (inv * _unproj(Vector2(vs.x / 2, 0))).y
	var bot_w: float = (inv * _unproj(Vector2(vs.x / 2, vs.y))).y + 230.0  # gốc dưới đáy, tán vẫn thò lên
	for t in tree_shadows:
		var sp: Sprite2D = t[2]
		var base: Vector2 = t[0]
		var vis := false
		if base.y > top_w and base.y < bot_w:
			var sx := _proj(ct * base).x
			vis = sx > -170.0 and sx < vs.x + 170.0
		if sp.visible != vis:
			sp.visible = vis
	for b: Node2D in marks.get_children():
		var sy := _proj(ct * b.position).y
		var vis := sy > -80.0 and sy < vs.y + 80.0
		if b.visible != vis:
			b.visible = vis

## Đặt vật trang trí ở hai bên mép (ngoài các làn), từ điểm xuất phát tới trùm. Mỗi loại
## 1–3 cái, hai vật bất kỳ cách nhau ít nhất PROP_GAP, không đè lên đường hay điểm dừng.
## Trả về [[gốc, nửa bề ngang]] để cây tránh ra.
func _place_props(path_grid: Dictionary) -> Array:
	var props: Array = []
	var ya := _row_y(ROWS) - 100.0
	var yb: float = nodes[0]["pos"].y + 150.0
	var mat := _shader(SH_PROP)
	for tex: Texture2D in prop_tex:
		var want := rng.randi_range(1, 3)
		var placed := 0
		for _try in 400:
			if placed >= want:
				break
			var left := rng.randf() < 0.5
			var x := rng.randf_range(10, 90) if left else rng.randf_range(W - 90, W - 10)
			var base := Vector2(x, rng.randf_range(ya, yb))
			var wd := PROP_W * rng.randf_range(0.9, 1.12)
			var hw := wd / 2
			var ht: float = wd * tex.get_height() / tex.get_width()
			var ok := true
			for q in props:
				if (q[0] as Vector2).distance_to(base) < PROP_GAP:
					ok = false
			if ok:
				for fx in [-1.0, -0.5, 0.0, 0.5, 1.0]:
					for fy in [0.0, 0.5, 0.9]:
						var pt := base + Vector2(fx * hw * 0.9, -fy * ht)
						if _near(path_grid, pt, 30) or _near_node(pt, 60):
							ok = false
			if not ok:
				continue
			props.append([base, hw])
			placed += 1
			var sp := Sprite2D.new()
			sp.texture = tex
			sp.offset = Vector2(0, -tex.get_height() / 2.0 + 6)
			sp.scale = Vector2.ONE * wd / tex.get_width()
			sp.flip_h = (x > W / 2) == (rng.randf() < 0.5)
			sp.position = base
			sp.material = mat
			forest.add_child(sp)
			tree_shadows.append([base, hw * 1.05, sp, sp.scale.y])
	return props

func _near(g: Dictionary, p: Vector2, r: float) -> bool:
	var k := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			var cell: Vector2i = k + Vector2i(dx, dy)
			if g.has(cell):
				for q in g[cell]:
					if q.distance_to(p) < r:
						return true
	return false

func _near_node(p: Vector2, r: float) -> bool:
	for n in nodes:
		var rr := r * (1.5 if n["type"] == T.BOSS else 1.0)
		if (n["pos"] as Vector2).distance_to(p) < rr:
			return true
	return false

# ---------------------------------------------------------------- drawing

func _pulse() -> float:
	return 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * 4.0)

func _edge_state(e: Dictionary) -> int:  # 0 thường, 1 đi được, 2 đã đi, 3 bỏ lỡ
	if taken.has(e["i"]):
		return 2
	var ra: int = nodes[e["a"]]["row"]
	var rc: int = nodes[current]["row"]
	if e["a"] == current and not moving:
		return 1
	if ra <= rc:
		return 3
	return 0

## Thêm các nét đứt (tứ giác) vào một mảng tam giác: cả trăm nét thành một lần vẽ.
func _add_quads(pts: PackedVector2Array, cols: PackedColorArray, idx: PackedInt32Array, quad: PackedVector2Array, col: Color) -> void:
	var b := pts.size()
	pts.append_array(quad)
	for _i in 4:
		cols.append(col)
	idx.append_array([b, b + 1, b + 2, b, b + 2, b + 3])

## Hình bầu dục (bóng) vào mảng tam giác, kiểu quạt quanh tâm.
func _add_ellipse(pts: PackedVector2Array, cols: PackedColorArray, idx: PackedInt32Array, c: Vector2, rx: float, ry: float, col: Color, seg := 12) -> void:
	var b := pts.size()
	pts.append(c)
	cols.append(col)
	for i in seg:
		var a := TAU * i / seg
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
		cols.append(col)
	for i in seg:
		idx.append_array([b, b + 1 + i, b + 1 + (i + 1) % seg])

func _flush_tris(ci: CanvasItem, pts: PackedVector2Array, cols: PackedColorArray, idx: PackedInt32Array) -> void:
	if idx.size() > 0:
		RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), idx, pts, cols)

## Vẽ lại phần tĩnh của mặt đất và các điểm dừng (khi đổi trạng thái: đi, hết intro…).
func _redraw_static() -> void:
	trail.queue_redraw()
	for b in marks.get_children():
		b.queue_redraw()

func _draw_trail() -> void:
	var front := _intro_front()
	# lối mòn đất sáng hơn nền dưới các nét đứt
	for e in edges:
		var full: PackedVector2Array = e["full"]
		if front > -INF:
			var cut := PackedVector2Array()
			for q in full:
				if q.y >= front:
					cut.append(q)
			full = cut
		if full.size() >= 2:
			trail.draw_polyline(full, Color(0.40, 0.34, 0.24, 0.22), 58, true)
			trail.draw_polyline(full, Color(0.42, 0.36, 0.25, 0.25), 30, true)
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for id in nodes.size():
		var n: Dictionary = nodes[id]
		var k := 1.5 if n["type"] == T.BOSS else 1.0
		var pos: Vector2 = n["pos"]
		if pos.y < front:
			continue
		_add_ellipse(pts, cols, idx, pos, 66.0 * k, 66.0 * k, Color(0.40, 0.34, 0.24, 0.25), 20)
		if n["type"] == T.START:
			_add_ellipse(pts, cols, idx, pos, 34, 34, C_EDGE, 20)
			_add_ellipse(pts, cols, idx, pos, 28, 28, C_FILL_DONE if id != current else C_FILL, 20)
			continue
		# bóng dưới chân điểm dừng
		_add_ellipse(pts, cols, idx, pos + Vector2(0, TRI * 0.95 * k), TRI * 0.6 * k, TRI * 0.6 * k * 0.35, Color(0, 0, 0, 0.4))
	for e in edges:
		var st := _edge_state(e)
		if st == 1:
			continue  # vẽ ở trail_fx (nhấp nháy)
		var col := C_PATH
		match st:
			2: col = C_PATH_DONE
			3: col = Color(C_PATH, 0.16)
		for d in e["dashes"]:
			if (d as PackedVector2Array)[0].y >= front:
				_add_quads(pts, cols, idx, d, col)
	_flush_tris(trail, pts, cols, idx)

## Mỗi khung: quầng sáng điểm đi được và nét đứt của đường đi được (nhấp nháy).
func _draw_trail_fx() -> void:
	if moving or nodes.is_empty():
		return
	var p := _pulse()
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for id in nodes[current]["next"]:
		var k := 1.5 if nodes[id]["type"] == T.BOSS else 1.0
		_add_ellipse(pts, cols, idx, nodes[id]["pos"], 66 * k, 66 * k, Color(1, 0.75, 0.4, 0.10 + 0.16 * p), 24)
	var col := C_PATH.lerp(C_PATH_ON, 0.45 + 0.55 * p)
	for e in edges:
		if e["a"] == current and not taken.has(e["i"]):
			for d in e["dashes"]:
				_add_quads(pts, cols, idx, d, col)
	_flush_tris(trail_fx, pts, cols, idx)

func _draw_shadows() -> void:
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for t in tree_shadows:
		var k: float = clampf((t[2] as Sprite2D).scale.y / t[3], 0.0, 1.0) if intro_t >= 0.0 else 1.0
		if k <= 0.0:
			continue
		_add_ellipse(pts, cols, idx, t[0] + Vector2(6, 0), t[1] * k, t[1] * k * 0.3, Color(0, 0, 0, 0.35 * k))
	_flush_tris(shadows, pts, cols, idx)

## Một điểm dừng: huy hiệu vẽ tay, chóp nhọn chạm gốc (shader dựng đứng, thu nhỏ theo độ xa).
## Đi được: sáng nhấp nháy. Đã qua: tối. Bỏ lỡ: tối và mờ. Chưa tới: hơi tối.
func _draw_mark(id: int, ci: Node2D) -> void:
	var n: Dictionary = nodes[id]
	var t: int = n["type"]
	var on: bool = id in nodes[current]["next"] and not moving
	var done: bool = visited.has(id)
	var missed: bool = not done and n["row"] <= nodes[current]["row"]
	# sáng hơn 1 để vẫn rõ dưới lớp tối của đèn
	var col := Color(1.1, 1.1, 1.1)
	if on:
		var v := 1.35 + 0.35 * _pulse()
		col = Color(v, v, v)
	elif done:
		col = Color(0.5, 0.5, 0.5)
	elif missed:
		col = Color(0.45, 0.45, 0.45, 0.5)
	_draw_badge(ci, t, Vector2(0, TRI * 0.95 * (1.5 if t == T.BOSS else 1.0)), BADGE_W * (1.5 if t == T.BOSS else 1.0), col)

## Huy hiệu loại t, chóp dưới đặt tại tip, rộng w.
func _draw_badge(ci: CanvasItem, t: int, tip: Vector2, w: float, col: Color) -> void:
	var tex: Texture2D = icons.get(t)
	if tex == null:
		return
	var h := w * tex.get_height() / tex.get_width()
	ci.draw_texture_rect(tex, Rect2(tip.x - w / 2, tip.y - h, w, h), false, col)

## Quân xúc xắc của người chơi: viên trắng bo góc, chấm tím, viền đen (giống xúc xắc trong trận).
func _draw_die() -> void:
	var ci := token_art
	var s := 21.0
	ci.draw_set_transform(Vector2.ZERO, -0.12)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.97, 0.94, 0.88)
	box.border_color = Color(0.06, 0.04, 0.03)
	box.set_border_width_all(4)
	box.set_corner_radius_all(9)
	ci.draw_style_box(box, Rect2(-s, -s, s * 2, s * 2))
	for q in [Vector2(-1, -1), Vector2(1, 1), Vector2(0, 0), Vector2(1, -1), Vector2(-1, 1)]:
		ci.draw_circle(q * s * 0.5, 4.2, Color(0.42, 0.22, 0.62))
	ci.draw_set_transform(Vector2.ZERO)

func _draw_legend(ci: Control) -> void:
	var items := [T.FIGHT, T.EVENT, T.REST, T.FORGE, T.BOSS]
	var sh := Color(0.02, 0.012, 0.005)
	ci.draw_polygon(PackedVector2Array([Vector2(0, -40), Vector2(ci.size.x, -40), Vector2(ci.size.x, ci.size.y), Vector2(0, ci.size.y)]),
		PackedColorArray([Color(sh, 0), Color(sh, 0), Color(sh, 0.9), Color(sh, 0.9)]))
	var w := ci.size.x / items.size()
	for i in items.size():
		_draw_badge(ci, items[i], Vector2(w * (i + 0.5), 122), 85, Color.WHITE)
		ci.draw_string(FONT, Vector2(w * i, 153), NAMES[items[i]], HORIZONTAL_ALIGNMENT_CENTER, w, 29, Color(0.9, 0.82, 0.66))

# ---------------------------------------------------------------- frame / input

## Mặt đất phải chia lưới thì phối cảnh (tính theo đỉnh) mới cong đều.
func _grid_mesh(r: Rect2, step: float) -> ArrayMesh:
	var nx := ceili(r.size.x / step)
	var ny := ceili(r.size.y / step)
	var verts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in ny + 1:
		for i in nx + 1:
			var t := Vector2(float(i) / nx, float(j) / ny)
			verts.append(r.position + r.size * t)
			uvs.append(t)
	for j in ny:
		for i in nx:
			var a := j * (nx + 1) + i
			idx.append_array([a, a + 1, a + nx + 1, a + 1, a + nx + 2, a + nx + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

## Độ cao trên màn (0 đáy, 1 đỉnh) của điểm có độ cao g trong khung camera, ở cột xc (-1..1).
func _screen_up(g: float, xc: float) -> float:
	var z := 1.0 + TILT * g
	return SB * VB / ZOOM * (1.0 - 1.0 / z) / TILT - CURVE * g * g - SIDE_CURVE * xc * xc * maxf(g, 0.0)

## Phối cảnh trên toạ độ màn hình (giống p_proj trong shader, tính theo pixel).
func _proj(p: Vector2) -> Vector2:
	var vs := get_viewport_rect().size
	var g := clampf(1.0 - p.y / vs.y, G_LOW, 1.15)
	var f := SB / (ZOOM * (1.0 + TILT * g))
	var x := vs.x / 2 + (p.x - vs.x / 2) * f
	var xc := (x - vs.x / 2) / (vs.x / 2)
	return Vector2(x, (1.0 - _screen_up(g, xc)) * vs.y)

## g (độ cao trong khung camera) của một điểm trên màn hình: tìm nhị phân, vì có độ cong.
func _g_at(q: Vector2) -> float:
	var vs := get_viewport_rect().size
	var up := 1.0 - q.y / vs.y
	var xc := (q.x - vs.x / 2) / (vs.x / 2)
	var lo := G_LOW
	var hi := 1.15
	for _i in 30:
		var mid := (lo + hi) / 2
		if _screen_up(mid, xc) < up:
			lo = mid
		else:
			hi = mid
	return (lo + hi) / 2

## Ngược lại: điểm chạm trên màn hình → toạ độ màn hình trước phối cảnh.
func _unproj(q: Vector2) -> Vector2:
	var vs := get_viewport_rect().size
	var g := _g_at(q)
	var f := SB / (ZOOM * (1.0 + TILT * g))
	return Vector2(vs.x / 2 + (q.x - vs.x / 2) / f, (1.0 - g) * vs.y)

## Một pixel thế giới theo chiều dọc thành bao nhiêu pixel màn hình ở dòng này (giữa màn).
func _vscale(screen_y: float) -> float:
	var vs := get_viewport_rect().size
	var g := _g_at(Vector2(vs.x / 2, screen_y))
	var z := 1.0 + TILT * g
	return maxf(ZOOM * (SB * VB / ZOOM / (z * z) - 2.0 * CURVE * g), 0.05)

func _view_h() -> float:
	return get_viewport_rect().size.y / cam.zoom.y

## Vị trí camera để điểm có toạ độ y thế giới này hiện ở dòng frac (0 đỉnh, 1 đáy) trên màn.
func _cam_for(world_y: float, frac: float) -> float:
	var pre := _unproj(Vector2(get_viewport_rect().size.x / 2, frac * get_viewport_rect().size.y))
	return world_y - (pre.y / get_viewport_rect().size.y - 0.5) * _view_h()

func _cam_clamp(y: float) -> float:
	# trên cùng: trùm dừng ở BOSS_AT, không bị đẩy lên xa hơn
	return clampf(y, _cam_for(_row_y(ROWS), BOSS_AT), _cam_for(nodes[0]["pos"].y, FOLLOW_AT))  # dưới cùng: điểm xuất phát ở giữa màn

func _process(dt: float) -> void:
	if intro_t >= 0.0:
		_intro_step(dt)
		trail.queue_redraw()  # đầu sóng đang chạy
	trail_fx.queue_redraw()
	if not moving:
		for id in nodes[current]["next"]:  # chỉ điểm đi được mới nhấp nháy
			(nodes[id]["badge"] as Node2D).queue_redraw()
	_cull_trees()
	token_art.position.y = -18 + sin(Time.get_ticks_msec() / 1000.0 * 3.0) * 3.0
	var target := _proj(token.get_global_transform_with_canvas().origin)
	var vs := get_viewport_rect().size
	target = Vector2(clampf(target.x, 0, vs.x), clampf(target.y, vs.y * 0.15, vs.y * 0.95))
	light_pos = light_pos.lerp(target, 1.0 - exp(-dt * 5.0))
	for r in [dark_rect, glow_rect]:
		var m: ShaderMaterial = r.material
		m.set_shader_parameter("light", light_pos)
		m.set_shader_parameter("size", vs)
	fireflies.queue_redraw()

# ---------------------------------------------------------------- intro

## y (thế giới) của đầu sóng: phía dưới đã hiện, phía trên chưa. -INF khi không chạy intro.
func _intro_front() -> float:
	if intro_t < 0.0:
		return -INF
	var y0: float = nodes[0]["pos"].y + 250.0
	var y1: float = _row_y(ROWS) - 300.0
	return lerpf(y0, y1, clampf(intro_t / INTRO_SWEEP, 0.0, 1.0))

func _intro_time_at(y: float) -> float:
	var y0: float = nodes[0]["pos"].y + 250.0
	var y1: float = _row_y(ROWS) - 300.0
	return clampf((y0 - y) / (y0 - y1), 0.0, 1.0) * INTRO_SWEEP

func _start_intro() -> void:
	intro_items.clear()
	intro_next = 0
	for t in tree_shadows:
		var sp: Sprite2D = t[2]
		var base: Vector2 = t[0]
		if base.y > nodes[0]["pos"].y + 250.0:
			continue  # cây dưới điểm xuất phát: có sẵn từ đầu
		intro_items.append([_intro_time_at(base.y) + rng.randf() * TREE_JITTER, sp, 0, t[3]])
		sp.scale.y = 0.0
	for b in marks.get_children():
		intro_items.append([_intro_time_at((b as Node2D).position.y) + 0.1, b, 1, 1.0])
		(b as Node2D).scale = Vector2.ZERO
	intro_items.sort_custom(func(a, b): return a[0] < b[0])
	intro_t = 0.0
	moving = true  # khoá chạm đi trong lúc intro (chạm thì bỏ qua intro)

func _intro_step(dt: float) -> void:
	intro_t += dt
	while intro_next < intro_items.size() and intro_items[intro_next][0] <= intro_t:
		_pop_in(intro_items[intro_next])
		intro_next += 1
	shadows.queue_redraw()
	# camera lướt theo sóng (đầu sóng ở khoảng 40% màn), rồi dừng ở trùm, rồi về nhân vật
	if intro_t <= INTRO_SWEEP:
		cam.position.y = _cam_clamp(_cam_for(_intro_front() + 250.0, 0.4))
	elif intro_t > INTRO_SWEEP + INTRO_HOLD and not has_meta("intro_back"):
		set_meta("intro_back", true)
		var goal := _cam_clamp(_cam_for(nodes[current]["pos"].y, FOLLOW_AT))
		create_tween().tween_property(cam, "position:y", goal, INTRO_BACK) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if intro_t > INTRO_SWEEP + INTRO_HOLD + INTRO_BACK + 0.05:
		_end_intro()

## Cây: lật từ nằm ngả ra sau lên đứng thẳng (chiều cao 0 → hơi quá → vừa).
## Điểm dừng: phóng to từ 0, nảy nhẹ.
func _pop_in(it: Array) -> void:
	var n: Node2D = it[1]
	if not is_instance_valid(n):
		return
	var tw := n.create_tween()
	if it[2] == 0:
		tw.tween_property(n, "scale:y", it[3], TREE_FLIP).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		tw.tween_property(n, "scale", Vector2.ONE, ICON_POP).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

## Chạm màn hình: mọi thứ hiện ngay, camera về nhân vật.
func _finish_intro() -> void:
	for i in range(intro_next, intro_items.size()):
		var it: Array = intro_items[i]
		if it[2] == 0:
			(it[1] as Node2D).scale.y = it[3]
		else:
			(it[1] as Node2D).scale = Vector2.ONE
	intro_next = intro_items.size()
	cam.position.y = _cam_clamp(_cam_for(nodes[current]["pos"].y, FOLLOW_AT))
	_end_intro()

func _end_intro() -> void:
	intro_t = -1.0
	remove_meta("intro_back")
	moving = false
	shadows.queue_redraw()
	_redraw_static()

# ---------------------------------------------------------------- fireflies

## Rải đom đóm khắp bản đồ (cả rừng phía trên trùm). Mỗi con: gốc trên mặt đất, độ cao,
## pha và tốc độ riêng để bay lượn và nhấp nháy lệch nhau.
func _spawn_fireflies() -> void:
	flies.clear()
	for _i in FIREFLIES:
		flies.append({
			"base": Vector2(rng.randf_range(-120, W + 120), rng.randf_range(-BEYOND * 0.6, map_h + 200)),
			"h": rng.randf_range(20, 110),
			"ph": rng.randf() * TAU,
			"sp": rng.randf_range(0.5, 1.1),
			"blink": rng.randf_range(0.6, 1.4),
		})

func _draw_fireflies() -> void:
	var t := Time.get_ticks_msec() / 1000.0
	var ct := get_canvas_transform()
	var vs := get_viewport_rect().size
	var front := _intro_front()
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for f in flies:
		if (f["base"] as Vector2).y < front:
			continue
		var ph: float = f["ph"]
		var sp: float = f["sp"]
		var wander := Vector2(sin(t * sp + ph) * 40 + sin(t * sp * 2.3 + ph * 2) * 12, cos(t * sp * 0.8 + ph) * 30)
		var ground := _proj(ct * ((f["base"] as Vector2) + wander))
		if ground.y < -60 or ground.y > vs.y + 120 or ground.x < -60 or ground.x > vs.x + 60:
			continue
		# một pixel thế giới ở độ sâu này thành bao nhiêu pixel màn hình
		var s: float = _proj(ct * ((f["base"] as Vector2) + wander + Vector2(10, 0))).x - ground.x
		s = absf(s) / 10.0
		var h: float = f["h"] + sin(t * sp * 1.7 + ph) * 12
		var p := ground - Vector2(0, h * s)
		# nhấp nháy: sáng lên rồi tắt hẳn một lúc, xa thì mờ hơn
		var b := pow(maxf(0.0, sin(t * (f["blink"] as float) * 1.6 + ph * 3.0)), 3.0)
		var far := clampf(1.0 - p.y / vs.y, 0.0, 1.0)
		b *= 1.0 - far * 0.55
		if b < 0.02:
			continue
		var r := maxf(s, 0.35)
		_add_ellipse(pts, cols, idx, p, 30 * r, 30 * r, Color(C_FLY, 0.06 * b), 16)
		_add_ellipse(pts, cols, idx, p, 16 * r, 16 * r, Color(C_FLY, 0.14 * b), 14)
		_add_ellipse(pts, cols, idx, p, 8 * r, 8 * r, Color(C_FLY, 0.35 * b), 10)
		_add_ellipse(pts, cols, idx, p, 4 * r, 4 * r, Color(C_FLY, 0.8 * b), 8)
		_add_ellipse(pts, cols, idx, p, 2.2 * r, 2.2 * r, Color(1, 1, 0.85, b), 6)
	_flush_tris(fireflies, pts, cols, idx)

func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				drag_down = true
				drag_moved = 0.0
			else:
				if drag_down and drag_moved < 14:
					_tap(get_canvas_transform().affine_inverse() * _unproj(get_viewport().get_mouse_position()))
				drag_down = false
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam.position.y = _cam_clamp(cam.position.y - 120 / _vscale(mb.position.y))
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam.position.y = _cam_clamp(cam.position.y + 120 / _vscale(mb.position.y))
	elif ev is InputEventMouseMotion and drag_down:
		var mm := ev as InputEventMouseMotion
		drag_moved += mm.relative.length()
		cam.position.y = _cam_clamp(cam.position.y - mm.relative.y / _vscale(mm.position.y))

func _tap(p: Vector2) -> void:
	if intro_t >= 0.0:
		_finish_intro()
		return
	if moving or waiting:
		return
	for id in nodes[current]["next"]:
		var n: Dictionary = nodes[id]
		# vùng chạm = cả huy hiệu (đúng hình chữ nhật đang vẽ, chóp ở gốc) cộng thêm một đoạn lề
		var k := 1.5 if n["type"] == T.BOSS else 1.0
		var tex: Texture2D = icons.get(n["type"])
		var w := BADGE_W * k
		var h := w * (tex.get_height() / float(tex.get_width()) if tex else 1.0)
		var tip := TRI * 0.95 * k
		var d: Vector2 = p - (n["pos"] as Vector2)
		if absf(d.x) <= w / 2.0 + 14.0 and d.y >= tip - h - 14.0 and d.y <= tip + 14.0:
			_travel(id)
			return

func _travel(id: int) -> void:
	var e: Dictionary = {}
	for x in edges:
		if x["a"] == current and x["b"] == id:
			e = x
	moving = true
	_redraw_static()
	var full: PackedVector2Array = e["full"]
	var tw := create_tween().set_parallel()
	tw.tween_method(func(t: float): token.position = full[clampi(int(t * (full.size() - 1)), 0, full.size() - 1)], 0.0, 1.0, 0.9) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var goal: Vector2 = nodes[id]["pos"]
	tw.tween_property(cam, "position:y", _cam_clamp(_cam_for(goal.y, FOLLOW_AT)), 1.0) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw.finished
	taken[e["i"]] = true
	visited[id] = true
	current = id
	moving = false
	_redraw_static()
	var t: int = nodes[id]["type"]
	_toast(NAMES[t] + ("!  Hạ nó để thức dậy" if t == T.BOSS else ""))
	if embedded:
		waiting = true
		await get_tree().create_timer(0.7).timeout
		picked.emit(t)

## Bản lưu (run_save.gd): đặt lại điểm đang đứng, điểm đã qua, đường đã đi.
## Màn mở vẫn chạy, cuối màn mở camera về đúng điểm đang đứng.
func restore(cur: int, vis: Array, tk: Array) -> void:
	current = cur
	visited.clear()
	for v in vis:
		visited[int(v)] = true
	taken.clear()
	for t in tk:
		taken[int(t)] = true
	token.position = nodes[cur]["pos"]
	_redraw_static()

## Trận / chợ / nghỉ xong: cho chọn điểm tiếp.
func resume() -> void:
	waiting = false

func show_toast(text: String) -> void:
	_toast(text)

func _toast(text: String) -> void:
	toast.text = text
	var tw := create_tween()
	toast.modulate.a = 0
	tw.tween_property(toast, "modulate:a", 1.0, 0.2)
	tw.tween_interval(0.9)
	tw.tween_property(toast, "modulate:a", 0.0, 0.4)

# ---------------------------------------------------------------- self test

func _snap(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [shot_dir, n])
	print("snap ", n)

func _autotest() -> void:
	DirAccess.make_dir_recursive_absolute(shot_dir)
	for k in [0.4, 1.2, 2.2, 3.3]:
		while intro_t >= 0.0 and intro_t < k:
			await get_tree().process_frame
		await _snap("00_intro_%.1f" % k)
	while intro_t >= 0.0:
		await get_tree().process_frame
	await get_tree().create_timer(0.3).timeout
	await _snap("01_start")
	# bước 1 đi bằng cú chạm giả vào chỗ điểm dừng hiện trên màn (kiểm tra phép chiếu ngược)
	var goal: int = nodes[current]["next"][-1]
	var scr := _proj(get_canvas_transform() * (nodes[goal]["pos"] as Vector2))
	_tap(get_canvas_transform().affine_inverse() * _unproj(scr))
	print("tap hit: ", moving)
	while moving:
		await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout
	await _snap("02_step1")
	for i in range(1, 3):
		await _travel(nodes[current]["next"][-1])
		await get_tree().create_timer(0.5).timeout
		await _snap("%02d_step%d" % [i + 2, i + 1])
	cam.position.y = _cam_clamp(-9999)
	await get_tree().create_timer(0.4).timeout
	await _snap("05_top")
	while nodes[current]["type"] != T.BOSS:
		await _travel(nodes[current]["next"][0])
	await get_tree().create_timer(0.6).timeout
	await _snap("06_boss")
	# bấm "Bản đồ mới" lúc đang ở trùm, giữa màn mở, rồi chờ hết màn mở (lỗi crash cũ)
	again_btn.pressed.emit()
	await get_tree().create_timer(1.0).timeout
	again_btn.pressed.emit()
	await get_tree().create_timer(0.2).timeout
	again_btn.pressed.emit()
	while intro_t >= 0.0:
		await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout
	await _snap("07_newmap")
	print("new map ok")
	if "--nodark" in OS.get_cmdline_user_args():  # chụp thêm một ảnh không có lớp tối
		dark_rect.visible = false
		glow_rect.visible = false
		await _snap("07_boss_nodark")
	get_tree().quit()
