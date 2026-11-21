shader_type canvas_item;
// 화면 가장자리를 어둡게 물들이는 테두리(비네트) 효과.
// strength: 0 = 없음, 1 = 가장 진함

uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint : source_color = vec4(0.45, 0.0, 0.05, 1.0);

void fragment() {
	// 화면 가운데(0.5, 0.5)에서 멀수록 진해짐
	float d = distance(UV, vec2(0.5));
	float v = smoothstep(0.3, 0.78, d);
	COLOR = vec4(tint.rgb, v * strength);
}
