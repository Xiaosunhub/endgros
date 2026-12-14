shader_type canvas_item;

uniform float alpha_mul : hint_range(0.0, 1.0) = 1.0;

// Pass-through for the line texture; primitives keep their vertex color.
void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	COLOR = tex * COLOR;
}
