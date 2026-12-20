extends CanvasGroup
## Glow around a foe's outline. The foe's drawing (FoeRig's Rig, or FoeArt's sprite) is moved
## into this group, so the whole silhouette is drawn first and lit as one shape: a soft halo just
## outside the outline plus a bright band just inside it, with no seams where the parts overlap.
## Off (rim = 0) it draws the foe unchanged. pulse() lights it briefly (alcohol debuff, main.gd).

const SHADER := """
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform vec4 rim_color : source_color = vec4(1.0, 0.72, 0.2, 1.0);
uniform float rim : hint_range(0.0, 1.0) = 0.0;
uniform float width = 24.0;

void fragment() {
	vec4 c = textureLod(screen_texture, SCREEN_UV, 0.0);
	if (c.a > 0.0001) {
		c.rgb /= c.a;
	}
	vec4 base = COLOR * c;
	if (rim > 0.001) {
		// Soft blur of the silhouette: golden-angle spiral taps, Gaussian weights (no ring steps).
		float near = 0.0;
		float nw = 0.0;
		for (int i = 0; i < 48; i++) {
			float r = sqrt((float(i) + 0.5) / 48.0);
			float ang = float(i) * 2.3999632;
			float wt = exp(-r * r * 2.5);
			near += texture(screen_texture, SCREEN_UV + vec2(cos(ang), sin(ang)) * SCREEN_PIXEL_SIZE * width * r).a * wt;
			nw += wt;
		}
		near /= nw;
		float lo = 1.0;
		for (int i = 0; i < 16; i++) {
			float ang = float(i) * 6.2831853 / 16.0;
			lo = min(lo, texture(screen_texture, SCREEN_UV + vec2(cos(ang), sin(ang)) * SCREEN_PIXEL_SIZE * width * 0.35).a);
		}
		// Outside: halo fading out from the edge. Inside: a band where the edge is close.
		float halo = near * (1.0 - c.a);
		float band = c.a * (1.0 - lo);
		base.rgb = mix(base.rgb, rim_color.rgb, clamp(band * rim * 0.5, 0.0, 1.0));
		float ha = clamp(halo * 2.4, 0.0, 1.0) * rim;
		base.rgb = mix(rim_color.rgb, base.rgb, base.a / max(base.a + ha * (1.0 - base.a), 0.0001));
		base.a = base.a + ha * (1.0 - base.a);
	}
	COLOR = base;
}
"""

static var _shader: Shader

var glow_mat := ShaderMaterial.new()


func _init() -> void:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	glow_mat.shader = _shader
	material = glow_mat
	fit_margin = 32.0
	clear_margin = 32.0


## Moves `part` (already a child of `host`) into this group, in the same place in the tree.
func wrap(host: Node, part: Node) -> void:
	var at := part.get_index()
	host.remove_child(part)
	host.add_child(self)
	host.move_child(self, at)
	add_child(part)


## Light the rim in `col` for a moment: fade in, hold, fade out.
func pulse(col: Color, strength := 1.0, hold := 0.35) -> void:
	glow_mat.set_shader_parameter("rim_color", col)
	var tw := create_tween()
	tw.tween_method(_set_rim, 0.0, strength, 0.1)
	tw.tween_interval(hold)
	tw.tween_method(_set_rim, strength, 0.0, 0.45)


func _set_rim(v: float) -> void:
	glow_mat.set_shader_parameter("rim", v)
