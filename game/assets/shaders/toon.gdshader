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

// 顶点颜色是按 sRGB 存的，Godot 不会自动转，要和 albedo（source_color）一样换成线性的，颜色才对得上
vec3 srgb_to_linear(vec3 c) {
	return mix(pow((c + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), c * (1.0 / 12.92), lessThan(c, vec3(0.04045)));
}

void fragment() {
	vec4 c = albedo;
	if (use_tex) {
		c *= texture(tex, (atlas_cell + UV * uv_scale) / atlas_grid);
	}
	if (use_vcolor) {
		c.rgb *= srgb_to_linear(COLOR.rgb);
	}
	ALBEDO = c.rgb * shade.rgb;
	EMISSION = c.rgb * emission_amount;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	ndl = mix(ndl, 0.6, flat_light);
	float lit = smoothstep(band - 0.5 - soft, band - 0.5 + soft, ndl);
	float att = mix(1.0, smoothstep(0.3, 0.7, ATTENUATION), receive_shadow);
	float l = min(lit, att);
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
