shader_type canvas_item;
// Shade behind an overlay screen ("your dice" review, carve): blurs what is drawn behind it
// and darkens it. Put on a ColorRect that covers the screen.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
// Blur reach in screen pixels (the kernel spreads about this far).
uniform float radius = 14.0;
// 0 = blurred background as is, 1 = solid tint.
uniform float dark : hint_range(0.0, 1.0) = 0.82;
uniform vec4 tint : source_color = vec4(0.03, 0.02, 0.02, 1.0);

void fragment() {
	vec2 px = SCREEN_PIXEL_SIZE * radius / 3.0;
	vec3 sum = vec3(0.0);
	float wsum = 0.0;
	// 7×7 gaussian taps (sigma ≈ 2 taps).
	for (int y = -3; y <= 3; y++) {
		for (int x = -3; x <= 3; x++) {
			float w = exp(-float(x * x + y * y) / 8.0);
			sum += texture(screen_tex, SCREEN_UV + vec2(float(x), float(y)) * px).rgb * w;
			wsum += w;
		}
	}
	COLOR = vec4(mix(sum / wsum, tint.rgb, dark), 1.0);
}
