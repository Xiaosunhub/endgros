shader_type canvas_item;
// Transient hit post-processing (RGB aberration + flash). Only mounted on
// the overlay rect WHILE a hit effect is alive — hint_screen_texture forces
// a full-screen backbuffer copy every frame, so we keep it disabled the
// rest of the time (huge win on integrated GPUs).
uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear;
uniform float aberration : hint_range(0.0, 3.0) = 0.0;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 dir = uv - vec2(0.5);
	float k = aberration * 0.004;
	float r = texture(screen_tex, uv + dir * k).r;
	float g = texture(screen_tex, uv).g;
	float b = texture(screen_tex, uv - dir * k).b;
	vec3 col = vec3(r, g, b);
	col = mix(col, flash_color.rgb, flash);
	COLOR = vec4(col, 1.0);
}
