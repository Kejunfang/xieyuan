// 楼上的窗玻璃：白天映着天色，晚上有的亮灯有的黑着。顶点颜色的透明度存"这扇晚上亮不亮"。
shader_type spatial;
render_mode unshaded, shadows_disabled;

uniform vec4 sky : source_color = vec4(0.7, 0.82, 0.92, 1.0);
uniform float night : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec3 day = mix(COLOR.rgb, sky.rgb, 0.4) * mix(0.82, 1.05, UV.y);
	vec3 dark = mix(vec3(0.05, 0.07, 0.15), sky.rgb, 0.12);
	vec3 lamp = mix(vec3(1.0, 0.7, 0.34), vec3(1.0, 0.86, 0.6), UV.x) * 0.9;
	ALBEDO = mix(day, mix(dark, lamp, step(0.55, COLOR.a)), night);
}
