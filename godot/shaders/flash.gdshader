// Tints a sprite toward flash_color. Used for the white "hit" flash on foes.
shader_type canvas_item;

uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);

void fragment() {
	// In Godot 4 COLOR already holds texture * modulate here, so it is not sampled again.
	vec4 c = COLOR;
	COLOR = vec4(mix(c.rgb, flash_color.rgb, flash * c.a), c.a);
}
