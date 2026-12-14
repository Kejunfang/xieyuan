# 把模型上的普通材质换成卡通材质（assets/shaders/toon.gdshader）+ 描边。
# 角色模型的材质名是"角色id_部位"（tools/make_characters.py 里起的），按部位决定阴影颜色、高光、描边。
extends RefCounted

const TOON := preload("res://assets/shaders/toon.gdshader")
const OUTLINE := preload("res://assets/shaders/outline.gdshader")

# 部位 → 参数。shade：阴影里乘的颜色；ow：描边粗细；od：描边颜色是底色的几成
const PARTS := {
	"skin": {"shade": Color(0.93, 0.74, 0.76), "band": 0.3, "flat": 0.6, "rim": 0.2, "ow": 0.0022, "od": 0.42, "rs": 0.3},
	"face": {"shade": Color(0.93, 0.74, 0.76), "band": 0.3, "flat": 0.6, "rim": 0.2, "ow": 0.0022, "od": 0.42, "rs": 0.3},
	"hair": {"shade": Color(0.62, 0.6, 0.8), "band": 0.5, "rim": 0.3, "spec": 0.14, "ow": 0.0028, "od": 0.3},
	"blazer": {"shade": Color(0.62, 0.64, 0.82), "band": 0.5, "rim": 0.4, "ow": 0.0028, "od": 0.35},
	"cardigan": {"shade": Color(0.74, 0.7, 0.84), "band": 0.5, "rim": 0.3, "ow": 0.0026, "od": 0.4},
	"shirt": {"shade": Color(0.78, 0.8, 0.94), "band": 0.46, "rim": 0.2, "ow": 0.0022, "od": 0.45},
	"trousers": {"shade": Color(0.66, 0.66, 0.84), "band": 0.5, "rim": 0.3, "ow": 0.0026, "od": 0.35},
	"skirt": {"shade": Color(0.66, 0.66, 0.84), "band": 0.5, "rim": 0.3, "ow": 0.0026, "od": 0.35},
	"socks": {"shade": Color(0.66, 0.66, 0.84), "band": 0.5, "rim": 0.3, "ow": 0.0024, "od": 0.35},
	"shoes": {"shade": Color(0.66, 0.62, 0.78), "band": 0.5, "rim": 0.3, "spec": 0.3, "ow": 0.0024, "od": 0.35},
	"accent": {"shade": Color(0.72, 0.68, 0.86), "band": 0.46, "rim": 0.3, "ow": 0.002, "od": 0.4},
	"accent2": {"shade": Color(0.72, 0.68, 0.86), "band": 0.46, "rim": 0.3, "ow": 0.0024, "od": 0.4},
	"glasses": {"shade": Color(0.8, 0.8, 0.9), "band": 0.5, "rim": 0.0, "ow": 0.0, "od": 0.3},
	"bandage": {"shade": Color(0.8, 0.8, 0.92), "band": 0.46, "rim": 0.2, "ow": 0.002, "od": 0.5},
	"button": {"shade": Color(0.7, 0.62, 0.6), "band": 0.4, "rim": 0.2, "spec": 0.6, "ow": 0.0, "od": 0.4},
}
const ENV := {"shade": Color(0.7, 0.7, 0.86), "band": 0.42, "rim": 0.08, "ow": 0.0016, "od": 0.32}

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
			if part == "face":
				# 每个人的脸单独一份，表情各换各的
				m = m.duplicate()
				m.set_shader_parameter("atlas_grid", Vector2(4, 3))
				m.set_shader_parameter("uv_scale", Vector2.ONE)
				face = m
			if part in ["hair", "blazer", "skirt", "accent", "accent2", "shirt", "cardigan"]:
				m = _double_sided(m)
			mi.set_surface_override_material(i, m)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return face


# 场景物件（KayKit 模型）换成卡通材质，描边细一点。
static func apply_env(root: Node) -> void:
	for mi in _meshes(root):
		for i in mi.mesh.get_surface_count():
			var src: Material = mi.get_active_material(i)
			mi.set_surface_override_material(i, _toon(src, ENV))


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
static func vertex_color(outline: bool, glow := 0.0) -> ShaderMaterial:
	var key := "vc:%s:%s" % [outline, glow]
	if _cache.has(key):
		return _cache[key]
	var p := ENV.duplicate()
	var m := _make(Color.WHITE, null, p)
	m.set_shader_parameter("use_vcolor", true)
	m.next_pass = null
	if glow > 0:
		m.set_shader_parameter("emission_amount", glow)
		m.set_shader_parameter("rim", 0.0)
	if outline:
		var o := ShaderMaterial.new()
		o.shader = OUTLINE
		o.set_shader_parameter("use_vcolor", true)
		o.set_shader_parameter("width", ENV.ow)
		m.next_pass = o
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
	m.set_shader_parameter("flat_light", p.get("flat", 0.0))
	m.set_shader_parameter("rim", p.rim)
	m.set_shader_parameter("spec", p.get("spec", 0.0))
	m.set_shader_parameter("receive_shadow", p.get("rs", 1.0))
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


static var _ds: Shader


static func _ds_shader() -> Shader:
	if _ds == null:
		_ds = Shader.new()
		_ds.code = TOON.code.replace("render_mode cull_back;", "render_mode cull_disabled;")
	return _ds
