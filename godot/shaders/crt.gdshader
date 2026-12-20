shader_type canvas_item;
// Old CRT TV look over the whole screen (crt.gd): slightly bulged glass, scanlines, RGB
// phosphor stripes, a little colour fringing toward the edges, dark corners, faint flicker.
// Put on a ColorRect that covers the screen, on the top CanvasLayer.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
// Bulge of the glass (0 = flat). Kept small so taps still land where they look.
uniform float curve : hint_range(0.0, 0.2) = 0.01;
// How dark the gaps between scanlines are.
uniform float scan : hint_range(0.0, 1.0) = 0.22;
// Screen pixels per scanline.
uniform float scan_px = 3.0;
// RGB stripe mask strength.
uniform float mask : hint_range(0.0, 1.0) = 0.10;
// Colour fringe at the edges, in screen pixels.
uniform float fringe = 1.6;
// Corner darkening.
uniform float vignette : hint_range(0.0, 1.0) = 0.38;
// Brightness lift to make up for the dark lines.
uniform float boost = 1.12;

void fragment() {
	vec2 c = SCREEN_UV * 2.0 - 1.0;
	c += c * dot(c, c) * curve;
	vec2 uv = c * 0.5 + 0.5;
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		COLOR = vec4(0.0, 0.0, 0.0, 1.0);
	} else {
		// Fringe grows toward the edges: red one way, blue the other.
		vec2 off = c * SCREEN_PIXEL_SIZE * fringe;
		vec3 col;
		col.r = texture(screen_tex, uv + off).r;
		col.g = texture(screen_tex, uv).g;
		col.b = texture(screen_tex, uv - off).b;
		// Scanlines follow the bent glass.
		float line = uv.y / SCREEN_PIXEL_SIZE.y / scan_px;
		float s = 0.5 + 0.5 * cos(line * 6.2831853);
		col *= 1.0 - scan * (1.0 - s);
		// Phosphor stripes: every third column leans red / green / blue.
		int k = int(mod(FRAGCOORD.x, 3.0));
		vec3 m = k == 0 ? vec3(1.0, 1.0 - mask, 1.0 - mask) : (k == 1 ? vec3(1.0 - mask, 1.0, 1.0 - mask) : vec3(1.0 - mask, 1.0 - mask, 1.0));
		col *= m;
		// Dark corners, slight flicker.
		float v = 1.0 - vignette * pow(length(c) / 1.4142, 2.5);
		col *= v * boost * (1.0 + 0.008 * sin(TIME * 110.0));
		COLOR = vec4(col, 1.0);
	}
}
