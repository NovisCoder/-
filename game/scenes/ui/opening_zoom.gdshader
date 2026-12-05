shader_type canvas_item;
render_mode unshaded;

uniform vec2 focus_uv = vec2(0.5, 0.48);
uniform float zoom = 1.0;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec2 sample_uv = focus_uv + (UV - focus_uv) / zoom;
	COLOR = tint * texture(TEXTURE, sample_uv);
}
