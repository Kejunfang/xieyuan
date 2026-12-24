// 窗外的景色：按视线方向画天空、云、远处的楼和树。镜头动的时候远景几乎不动，像真的在很远的地方。
shader_type spatial;
render_mode unshaded, shadows_disabled;

uniform vec4 albedo : source_color = vec4(0.74, 0.85, 0.94, 1.0);   // 地平线附近的天色（main.gd 按时段设置）
uniform vec4 sky_top : source_color = vec4(0.36, 0.62, 0.88, 1.0);
uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform float rain : hint_range(0.0, 1.0) = 0.0;   // 下雨（main.gd 的 > 下雨 来）
// 正在放的烟花（fireworks.gd 每帧更新）：方向、高度、大小、炸开了几秒（0 = 没有）
uniform vec4 burst[5];
uniform vec4 burst_color[5] : source_color;

varying vec3 ray;

float hash(float n) {
	return fract(sin(n * 91.345) * 47453.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n = i.x + i.y * 57.0;
	return mix(mix(hash(n), hash(n + 1.0), f.x), mix(hash(n + 57.0), hash(n + 58.0), f.x), f.y);
}

void vertex() {
	ray = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD;
}

void fragment() {
	vec3 r = normalize(ray);
	float az = atan(r.x, r.z) * 14.0;
	float el = r.y / max(length(r.xz), 0.05);
	vec3 col = mix(albedo.rgb, sky_top.rgb, smoothstep(0.0, 0.4, el));
	// 云
	float c = noise(vec2(az * 0.5, el * 9.0)) * 0.6 + noise(vec2(az * 1.3 + 7.0, el * 20.0)) * 0.4;
	col = mix(col, mix(vec3(1.0), albedo.rgb, 0.3), smoothstep(0.52, 0.7, c) * smoothstep(0.02, 0.2, el) * (1.0 - night) * 0.85);
	// 烟花：在楼后面的天上炸开，火星往外飞，慢慢落下来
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
		float ring = step(0.5, fract(floor(turn) * 0.5)) * 0.28 + 0.72;   // 火星有长有短
		float reach = grow * ring;
		float trail = smoothstep(reach * 0.35, reach, l) * smoothstep(reach * 1.06, reach, l);
		float spark = smoothstep(0.075, 0.015, spoke) * trail + smoothstep(0.08, 0.02, length(vec2(spoke, (l - reach) / size))) * 1.5;
		float fade = smoothstep(3.0, 0.9, age) * (0.8 + 0.2 * sin(age * 40.0 + floor(turn) * 9.0));
		float glow = exp(-l / size * 2.2) * exp(-age * 2.0) * 0.8;
		col = mix(col, burst_color[i].rgb * 1.15, clamp(spark * fade, 0.0, 1.0));
		col += burst_color[i].rgb * glow * 0.6;
		col += vec3(1.0) * smoothstep(0.12, 0.0, l / size) * exp(-age * 7.0);
	}
	// 远处的楼
	float id = floor(az * 0.8);
	float top = 0.0 + hash(id) * 0.055;
	if (el < top) {
		vec3 wall = mix(albedo.rgb, vec3(0.55, 0.6, 0.7), 0.35) * mix(1.0, 0.45, night);
		vec2 w = fract(vec2(az * 0.8 * 6.0, el * 150.0));
		float lit = step(0.3, w.x) * step(0.35, w.y);
		float on = step(0.55, hash(id * 13.0 + floor(az * 4.8) + floor(el * 150.0) * 7.0));
		col = mix(wall, mix(wall * 0.88, vec3(1.0, 0.82, 0.5), night * on), lit * 0.8);
	}
	// 近一点的树梢，只是窄窄一条；再往下看是楼下的地面：路、空地和一丛一丛的树
	float tree = -0.035 + 0.03 * noise(vec2(az * 2.6, 3.0)) + 0.012 * noise(vec2(az * 13.0, 9.0));
	if (el < tree) {
		vec3 haze = mix(albedo.rgb, vec3(1.0), 0.5) * mix(1.0, 0.3, night);
		vec3 leaf = mix(vec3(0.24, 0.42, 0.26), vec3(0.36, 0.56, 0.32), noise(vec2(az * 9.0, el * 90.0)));
		vec2 p = r.xz / max(-el, 0.02) * 9.0 / max(length(r.xz), 0.05);   // 视线落在楼下九米的什么地方
		float clump = noise(p * 0.22) * 0.75 + noise(p * 1.1 + 5.0) * 0.25;
		vec3 ground = mix(vec3(0.66, 0.65, 0.62), vec3(0.5, 0.51, 0.54), step(abs(p.y - p.x * 0.35 - 14.0), 3.5));
		vec3 bush = mix(vec3(0.27, 0.45, 0.29), vec3(0.4, 0.6, 0.36), noise(p * 2.3));
		ground = mix(ground, bush, smoothstep(0.62, 0.66, clump));
		ground = mix(ground, ground * vec3(0.72, 0.74, 0.84), smoothstep(0.58, 0.62, clump) - smoothstep(0.62, 0.66, clump));
		ground = mix(ground, vec3(0.8, 0.77, 0.71), 0.55 * smoothstep(-0.35, -0.05, el));   // 远处发白
		// 晚上的路灯
		vec2 cell = floor(p / 7.0);
		vec2 d = p - (cell + 0.5) * 7.0;
		float lamp = step(0.8, hash(cell.x + cell.y * 31.0)) * exp(-dot(d, d) * 0.35);
		col = mix(leaf, ground, smoothstep(-0.05, -0.09, el + 0.02 * noise(vec2(az * 6.0, 1.0)))) * haze;
		col += vec3(1.0, 0.75, 0.4) * lamp * night * 0.5 * smoothstep(-0.07, -0.12, el);
	}
	// 下雨：天发灰，一道道雨丝斜着往下落
	if (rain > 0.0) {
		col = mix(col, vec3(dot(col, vec3(0.3, 0.59, 0.11))) * 0.8, rain * 0.65);
		float a = atan(r.x, r.z) * 90.0 + el * 2.0;
		float lane = floor(a);
		float y = el * 4.0 + TIME * (5.0 + hash(lane) * 2.0) + hash(lane * 7.0) * 10.0;
		float streak = step(0.5, hash(lane * 3.0)) * step(abs(fract(a) - 0.5), 0.07) * smoothstep(0.82, 0.9, fract(y * 0.4));
		col = mix(col, vec3(0.86, 0.89, 0.95), streak * 0.5 * rain);
	}
	ALBEDO = col;
}
