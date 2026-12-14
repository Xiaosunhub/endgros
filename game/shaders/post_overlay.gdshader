shader_type canvas_item;
// Always-on cosmetic overlay (vignette + scanlines) — deliberately does NOT
// use hint_screen_texture, so no backbuffer copy is needed. Cheap on iGPU.
uniform float vignette : hint_range(0.0, 1.0) = 0.25;
uniform float scanline : hint_range(0.0, 1.0) = 0.02;

void fragment() {
	vec2 dir = SCREEN_UV - vec2(0.5);
	float vig = vignette * clamp(dot(dir, dir) * 1.8, 0.0, 1.0);
	float scan = scanline * (0.5 + 0.5 * sin(SCREEN_UV.y * 900.0));
	float dark = clamp(vig + scan, 0.0, 0.85);
	COLOR = vec4(0.0, 0.0, 0.02, dark);
}
