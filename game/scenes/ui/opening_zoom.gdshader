shader_type canvas_item;
render_mode unshaded;

uniform vec2 focus_uv = vec2(0.5, 0.48);
uniform float zoom = 1.0;
varying vec4 tint;
uniform sampler2D parent_art : source_color, filter_linear;
uniform sampler2D baby_art : source_color, filter_linear;
uniform vec4 parent_rect;
uniform vec4 baby_rect;
uniform vec4 family_light : source_color = vec4(1.0);

vec3 paint_character(vec3 scene, sampler2D artwork, vec4 rect, vec2 uv) {
	if (rect.w <= 0.0) {
		return scene;
	}
	vec2 local_uv = (uv - rect.xy) / rect.zw;
	vec2 shadow_uv = (local_uv - vec2(0.5, 0.94)) / vec2(0.44, 0.10);
	scene = mix(scene, vec3(0.25, 0.12, 0.17), (1.0 - smoothstep(0.0, 1.0, length(shadow_uv))) * 0.32);
	if (any(lessThan(local_uv, vec2(0.0))) || any(greaterThan(local_uv, vec2(1.0)))) {
		return scene;
	}
	vec4 figure = texture(artwork, local_uv);
	return mix(scene, figure.rgb * family_light.rgb, figure.a);
}

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec2 sample_uv = focus_uv + (UV - focus_uv) / zoom;
	vec4 scene = texture(TEXTURE, sample_uv);
	scene.rgb = paint_character(scene.rgb, parent_art, parent_rect, sample_uv);
	scene.rgb = paint_character(scene.rgb, baby_art, baby_rect, sample_uv);
	COLOR = tint * scene;
}
