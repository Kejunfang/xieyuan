// 卡通渲染：明暗两色（柔和分界）、阴影带颜色、迎光一侧的边缘光、头发高光带。
// 角色和场景共用。参数由 scripts/toon.gd 按材质名字设置。
shader_type spatial;
render_mode cull_back;

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_tex = false;
uniform bool use_vcolor = false;   // 合并起来的方块用顶点颜色
// 表情图集：uv = (格子 + UV) / 格数
uniform vec2 atlas_grid = vec2(1.0, 1.0);
uniform vec2 atlas_cell = vec2(0.0, 0.0);
uniform vec2 uv_scale = vec2(1.0, 1.0);

uniform vec4 shade : source_color = vec4(0.74, 0.7, 0.86, 1.0);  // 阴影里乘上的颜色
uniform float band : hint_range(0.0, 1.0) = 0.48;                   // 明暗分界（越小越多地方是亮的）
uniform float soft : hint_range(0.001, 0.5) = 0.04;
uniform float flat_light : hint_range(0.0, 1.0) = 0.0;              // 脸：光照拍平一些
uniform float rim : hint_range(0.0, 2.0) = 0.35;
uniform float spec : hint_range(0.0, 2.0) = 0.0;                    // 头发高光
uniform float spec_size : hint_range(0.0, 1.0) = 0.9;
uniform float emission_amount = 0.0;                                // 发光（窗户、灯）
uniform float receive_shadow : hint_range(0.0, 1.0) = 1.0;          // 脸上不要被头发的影子弄花
uniform float hemi : hint_range(0.0, 1.0) = 0.0;                    // 场景：朝下的面暗一点，方块才分得出面
// 室内的尺寸（宽、高、深），室外是 0。墙角、地脚压暗一点，房间才有体积（place_builder.gd 设置）
global uniform vec3 room_size;
// 人物身上固定的一点柔光（main.gd 按时段设置颜色）：太阳照不到的室内，脸和衣服也有明暗
global uniform vec3 key_light;
uniform float key : hint_range(0.0, 1.0) = 0.0;
// Kenney 城市包的楼：晚上窗户一层一层随机亮灯（main.gd 晚上把 city_night 设成 1）
uniform bool city = false;
global uniform float city_night;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float corner(float d) {
	return 1.0 - 0.3 * exp(-max(d, 0.0) * 3.2);
}

float room_ao() {
	// 室外，或者在屋子外面（商场窗外的街、楼梯井底下）：不压暗
	if (room_size.x < 0.1 || any(lessThan(world_pos.xz, vec2(-0.3))) || any(greaterThan(world_pos.xz, room_size.xz + 0.3)) || world_pos.y < -0.3) {
		return 1.0;
	}
	vec3 n = abs(world_normal);
	vec3 d = min(world_pos, room_size - world_pos);
	return mix(corner(d.x), 1.0, n.x) * mix(corner(d.y), 1.0, n.y) * mix(corner(d.z), 1.0, n.z);
}

void fragment() {
	vec4 c = albedo;
	if (use_tex) {
		c *= texture(tex, (atlas_cell + UV * uv_scale) / atlas_grid);
	}
	if (use_vcolor) {
		c.rgb *= COLOR.rgb;   // 引擎读进来时已经换成线性的了，不要再转一次
	}
	if (hemi > 0.0) {
		c.rgb *= mix(1.0 - 0.16 * hemi, 1.0, world_normal.y * 0.5 + 0.5) * mix(1.0, 0.9, hemi * abs(world_normal.x)) * room_ao();
	}
	vec3 lamp = vec3(0.0);
	// 贴图里窗玻璃那一格（8 列 × 4 行里的第 6 列、第 2 行）。同一栋楼、同一层、同一面一起亮
	if (city && city_night > 0.0 && UV.x > 0.625 && UV.x < 0.75 && UV.y > 0.25 && UV.y < 0.5) {
		vec3 o = MODEL_MATRIX[3].xyz;
		vec3 n = world_normal;
		float side = abs(n.x) > abs(n.z) ? sign(n.x) * 2.0 : sign(n.z);
		float h = hash13(vec3(floor(o.x) + side * 17.0, floor(o.z), floor((world_pos.y - o.y) / 3.6)));
		float on = step(0.42, h) * city_night;
		c.rgb = mix(c.rgb, vec3(0.06, 0.08, 0.17), city_night);
		lamp = mix(vec3(1.0, 0.7, 0.36), vec3(1.0, 0.88, 0.66), fract(h * 9.0)) * on * 0.9;
	}
	ALBEDO = c.rgb * shade.rgb;
	float k = mix(dot(normalize(world_normal), normalize(vec3(0.5, 0.75, 0.45))), 0.6, flat_light);
	EMISSION = c.rgb * (emission_amount + key * key_light * smoothstep(band - 0.5 - soft, band - 0.5 + soft, k)) + lamp;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	ndl = mix(ndl, 0.6, flat_light);
	float lit = smoothstep(band - 0.5 - soft, band - 0.5 + soft, ndl);
	// 不接影子的部位（脸）：在室外就当晒得到太阳，在室内就当晒不到
	float att = mix(room_size.x < 0.1 ? 1.0 : 0.0, smoothstep(0.3, 0.7, ATTENUATION), receive_shadow);
	if (!LIGHT_IS_DIRECTIONAL) {
		att = ATTENUATION;   // 灯：离得越远越暗
	}
	float l = lit * att;
	DIFFUSE_LIGHT += LIGHT_COLOR * l / shade.rgb / PI;
	// 迎光一侧的亮边
	float fres = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float r = smoothstep(0.66, 0.72, fres) * smoothstep(0.0, 0.4, ndl) * att;
	SPECULAR_LIGHT += LIGHT_COLOR * r * rim / PI;
	if (spec > 0.0) {
		vec3 h = normalize(LIGHT + VIEW);
		float s = smoothstep(spec_size, spec_size + 0.02, dot(NORMAL, h)) * l;
		SPECULAR_LIGHT += LIGHT_COLOR * s * spec / PI;
	}
}
