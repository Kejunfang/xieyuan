// 海边：会动的海面。离岸越远颜色越深，一道道波纹往岸边推，岸边一条白浪跟着潮水前后走
shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled;

uniform vec4 deep : source_color = vec4(0.28, 0.47, 0.66, 1.0);
uniform vec4 shallow : source_color = vec4(0.48, 0.72, 0.80, 1.0);
uniform float shore = 20.0;   // 岸线在 z = shore（place_builder.gd 设置）
uniform float night = 0.0;    // 晚上暗下来（main.gd 设置）

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = max(wp.z - shore, 0.0);
	VERTEX.y += (sin(wp.x * 0.35 + TIME * 1.1) * 0.07 + sin(wp.z * 0.45 - TIME * 1.5) * 0.09) * smoothstep(1.0, 8.0, d);
}

void fragment() {
	float d = max(wp.z - shore, 0.0);
	vec3 col = mix(shallow.rgb, deep.rgb, smoothstep(0.0, 45.0, d));
	float band = sin(wp.z * 1.1 + TIME * 1.3 + sin(wp.x * 0.13) * 2.0);
	col = mix(col, col * 1.15 + 0.06, smoothstep(0.86, 0.97, band) * (1.0 - smoothstep(12.0, 70.0, d)));
	float foam = wp.z - shore - (0.9 + sin(TIME * 0.6 + wp.x * 0.07) * 0.6);
	col = mix(col, vec3(0.97), smoothstep(0.45, 0.0, abs(foam)) * 0.9);
	col = mix(col, col * 0.32 + vec3(0.02, 0.03, 0.08), night);
	ALBEDO = col;
}
