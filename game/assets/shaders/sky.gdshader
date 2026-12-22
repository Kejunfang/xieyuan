// 室外的天空：渐变、云、星星，天边一排远远的楼和树（天台上能看见真的城区，就不画这排）。
shader_type sky;

uniform vec4 top : source_color = vec4(0.3, 0.6, 0.9, 1.0);
uniform vec4 horizon : source_color = vec4(0.8, 0.9, 0.97, 1.0);
uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform float skyline : hint_range(0.0, 1.0) = 1.0;
// 正在放的烟花（fireworks.gd 每帧更新，和 window.gdshader 一样）：方向、高度、大小、炸开了几秒（0 = 没有）
uniform vec4 burst[5];
uniform vec4 burst_color[5] : source_color;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float clouds(vec2 p) {
	return noise(p) * 0.55 + noise(p * 2.1 + 3.7) * 0.28 + noise(p * 4.3 + 9.1) * 0.17;
}

void sky() {
	vec3 r = EYEDIR;
	float el = r.y / max(length(r.xz), 0.05);
	vec3 col = mix(horizon.rgb, top.rgb, smoothstep(0.0, 0.75, el));
	if (el > 0.0) {
		vec2 p = r.xz / (r.y + 0.16) * vec2(1.1, 1.9);
		float c = clouds(p);
		float body = smoothstep(0.5, 0.62, c) * smoothstep(0.02, 0.16, el);
		// 云底比云顶暗一点
		vec3 lit = mix(vec3(1.0), horizon.rgb, 0.35);
		vec3 dim = mix(top.rgb, horizon.rgb, 0.65);
		vec3 cc = mix(dim, lit, smoothstep(-0.05, 0.1, c - clouds(p * 0.97 + vec2(0.12, 0.0))));
		col = mix(col, mix(cc, top.rgb * 1.5, night * 0.9), body * mix(0.9, 0.35, night));
		vec2 s = floor(r.xz / (r.y + 0.3) * 90.0);
		col += night * (1.0 - body) * step(0.9965, hash(s)) * 0.7 * smoothstep(0.1, 0.4, el);
	}
	// 烟花：火星往外飞，慢慢落下来
	for (int i = 0; i < 5; i++) {
		float age = burst[i].w;
		if (age <= 0.0 || age > 3.2) {
			continue;
		}
		float size = burst[i].z;
		vec2 q = vec2(atan(r.x, r.z) - burst[i].x, el - burst[i].y);
		q.x = mod(q.x + PI, TAU) - PI;
		float grow = size * (1.0 - exp(-age * 3.5));
		q.y += size * 0.16 * age * age;
		float l = length(q);
		float turn = atan(q.y, q.x) / TAU * 20.0 + float(i) * 0.37;
		float spoke = abs(fract(turn) - 0.5) * l / size;
		float ring = step(0.5, fract(floor(turn) * 0.5)) * 0.28 + 0.72;
		float reach = grow * ring;
		float trail = smoothstep(reach * 0.35, reach, l) * smoothstep(reach * 1.06, reach, l);
		float spark = smoothstep(0.075, 0.015, spoke) * trail + smoothstep(0.08, 0.02, length(vec2(spoke, (l - reach) / size))) * 1.5;
		float fade = smoothstep(3.0, 0.9, age) * (0.8 + 0.2 * sin(age * 40.0 + floor(turn) * 9.0));
		float glow = exp(-l / size * 2.2) * exp(-age * 2.0) * 0.8;
		col = mix(col, burst_color[i].rgb * 1.15, clamp(spark * fade, 0.0, 1.0));
		col += burst_color[i].rgb * glow * 0.6;
		col += vec3(1.0) * smoothstep(0.12, 0.0, l / size) * exp(-age * 7.0);
	}
	float az = atan(r.x, r.z) * 14.0;
	float id = floor(az * 0.9);
	if (skyline > 0.5 && el < 0.03 + hash(vec2(id, 1.0)) * 0.09) {
		vec3 wall = mix(horizon.rgb, vec3(0.6, 0.65, 0.74), 0.3 + 0.12 * hash(vec2(id, 4.0))) * mix(1.0, 0.5, night);
		vec2 w = fract(vec2(az * 0.9 * 6.0, el * 110.0));
		float on = step(0.6, hash(vec2(floor(az * 5.4), floor(el * 110.0))));
		col = mix(wall, mix(wall * 0.92, vec3(1.0, 0.82, 0.5), night * on), step(0.3, w.x) * step(0.35, w.y) * 0.8);
	}
	if (skyline > 0.5 && el < 0.012 + 0.022 * noise(vec2(az * 2.2, 3.0)) + 0.008 * noise(vec2(az * 11.0, 9.0))) {
		col = mix(vec3(0.36, 0.5, 0.38), horizon.rgb, 0.35) * mix(1.0, 0.3, night);
	}
	COLOR = col;
}
