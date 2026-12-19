// 描边：把模型沿法线往外撑一点、只画背面（"反转外壳"）。离得越远撑得越多，看起来粗细差不多。
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque, shadows_disabled;

uniform vec4 color : source_color = vec4(0.12, 0.1, 0.14, 1.0);
uniform float width = 0.0025;   // 1 米外看起来的粗细（米）

void vertex() {
	vec4 vp = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float dist = clamp(-vp.z, 0.6, 14.0);
	VERTEX += NORMAL * width * dist;
}

void fragment() {
	ALBEDO = color.rgb;
}
