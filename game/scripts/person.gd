# 一个低多边形小人：用几何体拼出来，靠发型、配色、小配件区分六个人。
# 走路时手脚摆动，站着时轻轻呼吸。头顶可以显示名字、感叹号、表情气泡。
extends Node3D

const Cast := preload("res://scripts/cast.gd")

const SKIN := Color("#f3c9a5")
const PANTS := Color("#33304a")
const UNIFORM := Color("#f4f4f8")  # 校服白

# 发色、发型、身材
const LOOKS := {
	"me": {"hair": Color("#2b2030"), "style": "short", "scale": 1.0},
	"xiaoman": {"hair": Color("#5a3526"), "style": "ponytail", "scale": 0.95},
	"zhouye": {"hair": Color("#1f1a14"), "style": "messy", "scale": 1.02},
	"tingyu": {"hair": Color("#222a3a"), "style": "long", "scale": 0.94},
	"dazhuang": {"hair": Color("#1a1a1a"), "style": "buzz", "scale": 1.12},
	"suwan": {"hair": Color("#7a3b2e"), "style": "bob", "scale": 0.93},
}

var who := ""
var velocity_hint := Vector3.ZERO   # 外面每帧告诉它在往哪走
var _phase := 0.0
var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _body: Node3D
var _name_label: Label3D
var _mark: Label3D
var _bubble: Label3D
var _bubble_time := 0.0
var _font: Font


func setup(id: String, font: Font) -> void:
	who = id
	_font = font
	var look: Dictionary = LOOKS[id]
	var accent: Color = Cast.ME_COLOR if id == "me" else Cast.PEOPLE[id].color
	_body = Node3D.new()
	add_child(_body)
	scale = Vector3.ONE * look.scale

	# 腿
	for side in [-1, 1]:
		var hip := Node3D.new()
		hip.position = Vector3(0.1 * side, 0.55, 0)
		hip.add_child(_box(Vector3(0.15, 0.52, 0.17), Vector3(0, -0.27, 0), PANTS))
		hip.add_child(_box(Vector3(0.16, 0.08, 0.24), Vector3(0, -0.52, 0.03), Color("#2a2230")))
		_body.add_child(hip)
		_legs.append(hip)
	# 身体：白色校服 + 本人颜色的外套领口和袖子
	_body.add_child(_mesh(_cyl(0.2, 0.25, 0.52), Vector3(0, 0.82, 0), UNIFORM))
	_body.add_child(_box(Vector3(0.42, 0.12, 0.36), Vector3(0, 1.04, 0), accent))
	_body.add_child(_box(Vector3(0.36, 0.06, 0.3), Vector3(0, 0.6, 0), accent))
	# 手臂
	for side in [-1, 1]:
		var sh := Node3D.new()
		sh.position = Vector3(0.28 * side, 1.02, 0)
		sh.add_child(_box(Vector3(0.11, 0.36, 0.13), Vector3(0, -0.16, 0), accent))
		sh.add_child(_box(Vector3(0.1, 0.12, 0.11), Vector3(0, -0.4, 0), SKIN))
		_body.add_child(sh)
		_arms.append(sh)
	# 头
	var head := Node3D.new()
	head.position = Vector3(0, 1.38, 0)
	_body.add_child(head)
	head.add_child(_mesh(_sphere(0.3, 0.3), Vector3.ZERO, SKIN))
	for side in [-1, 1]:
		head.add_child(_box(Vector3(0.065, 0.12, 0.03), Vector3(0.11 * side, -0.05, 0.285), Color("#2b2030")))
		head.add_child(_box(Vector3(0.07, 0.03, 0.01), Vector3(0.14 * side, -0.1, 0.28), Color(1, 0.55, 0.55, 1)))
	_hair(head, look.style, look.hair, accent)
	if id == "dazhuang":
		_legs[0].add_child(_box(Vector3(0.18, 0.12, 0.2), Vector3(0, -0.42, 0), Color.WHITE))  # 脚踝绷带

	_name_label = _label(Cast.short_name(id) if id != "me" else "", 1.95, 26, Color.WHITE)
	_mark = _label("!", 2.25, 64, Color("#ffd166"))
	_mark.visible = false
	_bubble = _label("", 2.15, 44, Color("#2a2238"))
	_bubble.modulate = Color("#2a2238")
	_bubble.outline_modulate = Color.WHITE
	_bubble.outline_size = 18
	_bubble.visible = false


func _hair(head: Node3D, style: String, color: Color, accent: Color) -> void:
	var cap := _mesh(_sphere(0.33, 0.33, true), Vector3(0, 0.02, -0.02), color)
	head.add_child(cap)
	head.add_child(_box(Vector3(0.56, 0.1, 0.1), Vector3(0, 0.2, 0.25), color))  # 刘海
	match style:
		"short":
			head.add_child(_box(Vector3(0.6, 0.3, 0.3), Vector3(0, 0.02, -0.16), color))
		"ponytail":
			head.add_child(_box(Vector3(0.6, 0.32, 0.3), Vector3(0, 0.0, -0.16), color))
			head.add_child(_box(Vector3(0.1, 0.08, 0.1), Vector3(0, 0.12, -0.36), accent))
			var tail := _mesh(_sphere(0.12, 0.3), Vector3(0, -0.08, -0.42), color)
			head.add_child(tail)
		"messy":
			head.add_child(_box(Vector3(0.6, 0.3, 0.3), Vector3(0, 0.02, -0.16), color))
			for p in [Vector3(-0.15, 0.33, 0.05), Vector3(0.05, 0.36, -0.05), Vector3(0.2, 0.31, 0.08), Vector3(-0.02, 0.3, 0.2)]:
				var spike := _box(Vector3(0.1, 0.14, 0.1), p, color)
				spike.rotation = Vector3(randf_range(-0.5, 0.5), 0, randf_range(-0.6, 0.6))
				head.add_child(spike)
		"long":
			head.add_child(_box(Vector3(0.64, 0.75, 0.3), Vector3(0, -0.2, -0.17), color))
			head.add_child(_box(Vector3(0.12, 0.5, 0.2), Vector3(-0.29, -0.15, 0.05), color))
			head.add_child(_box(Vector3(0.12, 0.5, 0.2), Vector3(0.29, -0.15, 0.05), color))
			for side in [-1, 1]:  # 眼镜
				head.add_child(_box(Vector3(0.13, 0.1, 0.01), Vector3(0.1 * side, -0.02, 0.305), Color(0.2, 0.2, 0.3, 1)))
		"buzz":
			head.add_child(_box(Vector3(0.6, 0.22, 0.28), Vector3(0, 0.06, -0.16), color))
			head.add_child(_mesh(_cyl(0.315, 0.315, 0.07), Vector3(0, 0.12, 0), Color("#e94b3c")))  # 发带
		"bob":
			head.add_child(_box(Vector3(0.68, 0.42, 0.42), Vector3(0, -0.06, -0.08), color))
			var beret := _mesh(_cyl(0.26, 0.3, 0.08), Vector3(0.04, 0.32, -0.02), Color("#3b3f6b"))
			beret.rotation.z = -0.25
			head.add_child(beret)


func _label(text: String, y: float, size: int, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = _font
	l.font_size = size
	l.pixel_size = 0.0085
	l.position.y = y
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.modulate = color
	l.outline_size = 10
	l.outline_modulate = Color(0, 0, 0, 0.7)
	l.render_priority = 10
	l.outline_render_priority = 9
	add_child(l)
	return l


static func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	return m


func _mesh(mesh: Mesh, pos: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = _mat(color)
	return mi


func _box(size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _mesh(b, pos, color)


static func _cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = 8
	c.rings = 1
	return c


static func _sphere(r: float, _h: float, half := false) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2 if not half else r
	s.is_hemisphere = half
	s.radial_segments = 10
	s.rings = 5
	return s


func show_mark(on: bool) -> void:
	_mark.visible = on


func bubble(text: String) -> void:
	_bubble.text = text
	_bubble.visible = text != ""
	_bubble_time = 2.4


func face(target: Vector3) -> void:
	var d := target - global_position
	d.y = 0
	if d.length() > 0.05:
		rotation.y = atan2(d.x, d.z)


func _process(delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	if _mark.visible:
		_mark.modulate.a = 0.45 + 0.55 * (sin(t * 5.5) + 1) / 2
		_mark.position.y = 2.25 + sin(t * 3) * 0.05
	if _bubble.visible:
		_bubble_time -= delta
		if _bubble_time <= 0:
			_bubble.visible = false
	var v := velocity_hint
	v.y = 0
	var moving := v.length() > 0.2
	if moving:
		var target := atan2(v.x, v.z)
		rotation.y = lerp_angle(rotation.y, target, minf(1, delta * 14))
		_phase += delta * 11
		var swing := sin(_phase) * 0.7
		_legs[0].rotation.x = swing
		_legs[1].rotation.x = -swing
		_arms[0].rotation.x = -swing * 0.8
		_arms[1].rotation.x = swing * 0.8
		_body.position.y = absf(cos(_phase)) * 0.05
	else:
		for n in _legs + _arms:
			n.rotation.x = lerpf(n.rotation.x, 0, minf(1, delta * 12))
		_body.position.y = sin(t * 2.2 + hash(who) % 7) * 0.012
