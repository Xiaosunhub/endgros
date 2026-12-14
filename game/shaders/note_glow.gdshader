shader_type canvas_item;
render_mode blend_mix;

uniform float alpha_mul : hint_range(0.0, 1.0) = 1.0;

// Pass-through for note textures: render exactly as authored. Primitives
// (draw_circle/draw_line, e.g. chord glow, hold ticks) have a white 1x1
// TEXTURE, so multiplying by COLOR keeps their vertex color intact.
void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	COLOR = tex * COLOR;
}
