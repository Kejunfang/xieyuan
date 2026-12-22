# 把模型上的普通材质换成卡通材质（assets/shaders/toon.gdshader）+ 描边。
# 角色模型的材质名是"角色id_部位"（tools/make_characters.py 里起的），按部位决定阴影颜色、高光、描边。
extends RefCounted

const TOON := preload("res://assets/shaders/toon.gdshader")
const OUTLINE := preload("res://assets/shaders/outline.gdshader")

# 部位 → 参数。shade：阴影里乘的颜色；ow：描边粗细；od：描边颜色是底色的几成
const PARTS := {
	"skin": {"shade": Color(1.0, 0.92, 0.9), "band": 0.36, "flat": 0.5, "rim": 0.12, "ow": 0.0011, "od": 0.5, "rs": 0.5},
	"face": {"shade": Color(1.0, 0.93, 0.91), "band": 0.3, "flat": 1.0, "rim": 0.0, "ow": 0.0005, "od": 0.5, "rs": 0.0},
	"eyes": {"shade": Color(0.95, 0.9, 0.92), "band": 0.3, "flat": 1.0, "rim": 0.0, "ow": 0.0, "od": 0.5, "rs": 0.0},
	"hair": {"shade": Color(0.82, 0.78, 0.88), "band": 0.46, "soft": 0.08, "rim": 0.0, "spec": 0.1, "ow": 0.0008, "od": 0.12, "rs": 0.6},
	"blazer": {"shade": Color(0.8, 0.82, 0.94), "band": 0.48, "soft": 0.06, "rim": 0.2, "ow": 0.0012, "od": 0.4},
	"cardigan": {"shade": Color(0.86, 0.83, 0.93), "band": 0.48, "soft": 0.06, "rim": 0.2, "ow": 0.0012, "od": 0.4},
	"shirt": {"shade": Color(0.86, 0.88, 0.98), "band": 0.48, "soft": 0.06, "rim": 0.12, "ow": 0.0012, "od": 0.4},
	"trousers": {"shade": Color(0.82, 0.82, 0.94), "band": 0.48, "soft": 0.06, "rim": 0.18, "ow": 0.0012, "od": 0.4},
	"skirt": {"shade": Color(0.82, 0.82, 0.94), "band": 0.48, "soft": 0.06, "rim": 0.18, "ow": 0.0012, "od": 0.4},
	"socks": {"shade": Color(0.82, 0.82, 0.94), "band": 0.48, "soft": 0.06, "rim": 0.15, "ow": 0.0012, "od": 0.4},
	"shoes": {"shade": Color(0.82, 0.78, 0.88), "band": 0.5, "rim": 0.2, "spec": 0.2, "ow": 0.0011, "od": 0.4},
	"cloth": {"shade": Color(0.83, 0.84, 0.95), "band": 0.48, "soft": 0.08, "rim": 0.16, "ow": 0.0012, "od": 0.4},
	"accent": {"shade": Color(0.72, 0.68, 0.86), "band": 0.46, "rim": 0.3, "ow": 0.002, "od": 0.4},
	"accent2": {"shade": Color(0.72, 0.68, 0.86), "band": 0.46, "rim": 0.3, "ow": 0.0024, "od": 0.4},
	"glasses": {"shade": Color(0.8, 0.8, 0.9), "band": 0.5, "rim": 0.0, "ow": 0.0, "od": 0.3},
	"bandage": {"shade": Color(0.8, 0.8, 0.92), "band": 0.46, "rim": 0.2, "ow": 0.002, "od": 0.5},
	"button": {"shade": Color(0.7, 0.62, 0.6), "band": 0.4, "rim": 0.2, "spec": 0.6, "ow": 0.0, "od": 0.4},
}
# 场景不描边，明暗过渡柔和
const ENV := {"shade": Color(0.96, 0.95, 0.98), "band": 0.5, "soft": 0.3, "rim": 0.0, "ow": 0.0, "od": 0.32, "hemi": 1.0}

static var _cache := {}
static var _outlines := {}


# 给角色换材质。返回脸的材质（换表情用）。
static func apply_character(root: Node) -> ShaderMaterial:
	var face: ShaderMaterial = null
	for mi in _meshes(root):
		for i in mi.mesh.get_surface_count():
			var src: Material = mi.get_active_material(i)
			var part := _part_of(src)
			var p: Dictionary = PARTS.get(part, PARTS.accent)
			var m := _toon(src, p)
			if part == "face" and mi.mesh.get_blend_shape_count() == 0:
				# 旧模型：表情画在一张 4×3 的贴图上。每个人的脸单独一份，各换各的（VRoid 的模型靠变形换表情）
				m = m.duplicate()
				m.set_shader_parameter("atlas_grid", Vector2(4, 3))
				m.set_shader_parameter("uv_scale", Vector2.ONE)
				face = m
			if part == "eyes":
				m = _overlay(m)
			elif part in ["cloth", "hair", "blazer", "skirt", "accent", "accent2", "shirt", "cardigan"]:
				m = _double_sided(m)
			mi.set_surface_override_material(i, m)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return face


# 场景物件（KayKit、Kenney 模型）换成卡通材质。city：Kenney 城市包的楼，晚上窗户亮灯
static func apply_env(root: Node, city := false) -> void:
	var p := ENV
	if city:
		p = ENV.duplicate()
		p.city = true
	for mi in _meshes(root):
		for i in mi.mesh.get_surface_count():
			var src: Material = mi.get_active_material(i)
			mi.set_surface_override_material(i, _toon(src, p))


# 纯色方块用的卡通材质
static func solid(color: Color, outline := true, emission := 0.0) -> ShaderMaterial:
	var key := "solid:%s:%s:%s" % [color.to_html(), outline, emission]
	if _cache.has(key):
		return _cache[key]
	var p := ENV.duplicate()
	if not outline:
		p.ow = 0.0
	var m := _make(color, null, p)
	if emission > 0:
		m.set_shader_parameter("emission_amount", emission)
	_cache[key] = m
	return m


# 合并网格（顶点颜色）用的材质
static func vertex_color(glow := 0.0) -> ShaderMaterial:
	var key := "vc:%s" % glow
	if _cache.has(key):
		return _cache[key]
	var p := ENV.duplicate()
	var m := _make(Color.WHITE, null, p)
	m.set_shader_parameter("use_vcolor", true)
	if glow > 0:
		m.set_shader_parameter("emission_amount", glow)
		m.set_shader_parameter("rim", 0.0)
	_cache[key] = m
	return m


static func _meshes(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	var stack: Array[Node] = [root]
	while stack:
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is MeshInstance3D and n.mesh:
			out.append(n)
	return out


static func _part_of(m: Material) -> String:
	if m == null:
		return ""
	var n := m.resource_name
	for part in PARTS:
		if n.ends_with("_" + part):
			return part
	return ""


static func _toon(src: Material, p: Dictionary) -> ShaderMaterial:
	var key := "%d:%s" % [src.get_instance_id() if src else 0, p]
	if _cache.has(key):
		return _cache[key]
	var color := Color.WHITE
	var tex: Texture2D = null
	if src is BaseMaterial3D:
		color = src.albedo_color
		tex = src.albedo_texture
	var m := _make(color, tex, p)
	_cache[key] = m
	return m


static func _make(color: Color, tex: Texture2D, p: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = TOON
	m.set_shader_parameter("albedo", color)
	if tex:
		m.set_shader_parameter("tex", tex)
		m.set_shader_parameter("use_tex", true)
	m.set_shader_parameter("shade", p.shade)
	m.set_shader_parameter("band", p.band)
	m.set_shader_parameter("soft", p.get("soft", 0.04))
	m.set_shader_parameter("hemi", p.get("hemi", 0.0))
	m.set_shader_parameter("key", 0.0 if p.has("hemi") else 1.0)
	m.set_shader_parameter("flat_light", p.get("flat", 0.0))
	m.set_shader_parameter("rim", p.rim)
	m.set_shader_parameter("spec", p.get("spec", 0.0))
	m.set_shader_parameter("receive_shadow", p.get("rs", 1.0))
	m.set_shader_parameter("city", p.get("city", false))
	if p.ow > 0:
		m.next_pass = _outline(color, p.ow, p.od)
	return m


static func _outline(base: Color, width: float, darkness: float) -> ShaderMaterial:
	var c := Color(base.r * darkness, base.g * darkness * 0.92, base.b * darkness * 1.05)
	var key := "%s:%s" % [c.to_html(), width]
	if not _outlines.has(key):
		var m := ShaderMaterial.new()
		m.shader = OUTLINE
		m.set_shader_parameter("color", c)
		m.set_shader_parameter("width", width)
		_outlines[key] = m
	return _outlines[key]


# 薄片衣服（外套、裙子、领带）里外两面都要画
static func _double_sided(m: ShaderMaterial) -> ShaderMaterial:
	var key := "ds:%d" % m.get_instance_id()
	if _cache.has(key):
		return _cache[key]
	var d: ShaderMaterial = m.duplicate()
	d.shader = _ds_shader()
	_cache[key] = d
	return d


# 眼睛、眉毛、嘴：一层层半透明的薄片贴在脸上，按模型里的先后画（tools/import_vroid.py 排好了）
static func _overlay(m: ShaderMaterial) -> ShaderMaterial:
	if _eyes == null:
		_eyes = Shader.new()
		_eyes.code = TOON.code.replace("render_mode cull_back;", "render_mode cull_disabled, depth_draw_never;").replace("	ROUGHNESS = 1.0;", "	ALPHA = c.a;\n	ROUGHNESS = 1.0;")
	var d: ShaderMaterial = m.duplicate()
	d.shader = _eyes
	return d


static var _ds: Shader
static var _eyes: Shader


static func _ds_shader() -> Shader:
	if _ds == null:
		_ds = Shader.new()
		# 发梢、领口这些贴图里透明的地方挖掉
		_ds.code = TOON.code.replace("render_mode cull_back;", "render_mode cull_disabled;").replace("	ROUGHNESS = 1.0;", "	if (use_tex && c.a < 0.5) {\n		discard;\n	}\n	ROUGHNESS = 1.0;")
	return _ds
