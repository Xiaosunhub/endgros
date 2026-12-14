shader_type canvas_item;
// Subtle CRT scanlines + vignette overlay for menu screens.

uniform float scan_strength : hint_range(0.0, 1.0) = 0.16;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.5;

void fragment() {
	float line = sin(UV.y * 720.0 * 3.14159);
	float scan = (line * 0.5 + 0.5) * scan_strength * 0.12;
	vec2 c = UV - vec2(0.5);
	float vig = length(c) * vignette_strength * 0.85;
	COLOR = vec4(0.0, 0.0, 0.02, scan + vig * vig);
}
