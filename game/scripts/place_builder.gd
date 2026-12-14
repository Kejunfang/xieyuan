# 按 places.gd 里的数据搭出一个 3D 地点：地板、墙、家具、出口、碰撞。
extends RefCounted

const Places := preload("res://scripts/places.gd")
const Cast := preload("res://scripts/cast.gd")

const WALL_H := 3.0
const SIDE_H := 1.1  # 两侧的墙做矮一点，免得挡住镜头

static var _models := {}
static var _checker := {}


# 返回 Node3D，meta 里有：
#   interactables: [{id, label, to, rect: Rect2(x,z 平面), top: 高度}]
#   lamps: [Vector3]  晚上亮灯的位置
static func build(map: String, font: Font) -> Node3D:
	var data: Dictionary = Places.PLACES[map]
	var root := Node3D.new()
	root.name = map
	var size: Vector2 = data.size
	var outdoor: bool = data.get("outdoor", false)
	var interactables := []
	var lamps := []

	# 地面：外面再铺一大片，免得看到虚空
	var around := Color(data.floor).darkened(0.25) if outdoor else Color("#2a2433")
	_plane(root, Vector2(80, 80), Vector3(size.x / 2, -0.02, size.y / 2), around, false)
	_plane(root, size, Vector3(size.x / 2, 0, size.y / 2), data.floor, true)

	var body := StaticBody3D.new()
	root.add_child(body)
	if not outdoor:
		var wall: Color = data.wall
		_solid(root, body, Vector3(size.x + 0.4, WALL_H, 0.2), Vector3(size.x / 2, WALL_H / 2, -0.1), wall)
		_solid(root, body, Vector3(0.2, SIDE_H, size.y), Vector3(-0.1, SIDE_H / 2, size.y / 2), wall.darkened(0.12))
		_solid(root, body, Vector3(0.2, SIDE_H, size.y), Vector3(size.x + 0.1, SIDE_H / 2, size.y / 2), wall.darkened(0.12))
		# 后面两个墙角立一根柱子
		_box_mesh(root, Vector3(0.3, WALL_H, 0.3), Vector3(-0.1, WALL_H / 2, 0.05), wall.darkened(0.2))
		_box_mesh(root, Vector3(0.3, WALL_H, 0.3), Vector3(size.x + 0.1, WALL_H / 2, 0.05), wall.darkened(0.2))
		# 墙脚线
		_box_mesh(root, Vector3(size.x, 0.18, 0.04), Vector3(size.x / 2, 0.09, 0.02), wall.darkened(0.35))
	# 看不见的边界
	_shape(body, Vector3(size.x, 4, 0.2), Vector3(size.x / 2, 2, size.y + 0.1))
	_shape(body, Vector3(size.x, 4, 0.2), Vector3(size.x / 2, 2, -0.1))
	_shape(body, Vector3(0.2, 4, size.y), Vector3(-0.1, 2, size.y / 2))
	_shape(body, Vector3(0.2, 4, size.y), Vector3(size.x + 0.1, 2, size.y / 2))

	for p in data.props:
		var aabb: AABB
		var y: float = p.get("y", 0.0)
		if p.has("m"):
			var node := _model(p.m)
			var s = p.get("s", 1.0)
			node.scale = s if s is Vector3 else Vector3.ONE * s
			node.rotation_degrees.y = p.get("r", 0)
			node.position = Vector3(p.x, y, p.z)
			root.add_child(node)
			aabb = _aabb_of(node)
		else:
			var sz: Vector3 = p.box
			aabb = AABB(Vector3(p.x - sz.x / 2, y, p.z - sz.z / 2), sz)
			_box_mesh(root, sz, aabb.get_center(), p.c)
		if p.get("solid", true) and y < 0.5:
			_shape(body, aabb.size, aabb.get_center())
		if p.has("id"):
			interactables.append({
				"id": p.id, "label": p.get("label", ""), "to": p.get("to", ""),
				"rect": Rect2(aabb.position.x, aabb.position.z, aabb.size.x, aabb.size.z),
				"top": aabb.end.y,
			})
		if p.get("sign", false):
			var l := _sign(font, ("→ " + p.label) if p.get("solid", true) == false else p.label, 30)
			l.position = Vector3(aabb.get_center().x, (aabb.end.y + 0.3) if aabb.size.y > 1 else 0.9, aabb.get_center().z + 0.15)
			root.add_child(l)
		if p.has("text"):
			var t := _sign(font, p.text, 56)
			t.billboard = BaseMaterial3D.BILLBOARD_DISABLED
			t.position = Vector3(aabb.get_center().x, minf(aabb.end.y - 0.35, 1.5), aabb.end.z + 0.02)
			t.modulate = Color("#fff8e8")
			root.add_child(t)
		if p.get("lamp", false):
			lamps.append(Vector3(p.x, aabb.end.y - 0.1, p.z + 0.2))
	root.set_meta("interactables", interactables)
	root.set_meta("lamps", lamps)
	return root


static func _model(path: String) -> Node3D:
	if not _models.has(path):
		_models[path] = load("res://assets/models/kaykit/%s.gltf" % path)
	return _models[path].instantiate()


static func _aabb_of(node: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var stack: Array = [node]
	while stack:
		var n = stack.pop_back()
		stack.append_array(n.get_children())
		if n is MeshInstance3D and n.mesh:
			# 节点还没进场景树，自己把变换一层层乘上去
			var xf := Transform3D.IDENTITY
			var cur = n
			while cur != null and cur != node.get_parent():
				xf = cur.transform * xf
				cur = cur.get_parent()
			var box: AABB = xf * n.mesh.get_aabb()
			out = box if first else out.merge(box)
			first = false
	return out


static func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.95
	return m


static func _box_mesh(root: Node3D, size: Vector3, center: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.position = center
	mi.material_override = _mat(color)
	root.add_child(mi)
	return mi


static func _solid(root: Node3D, body: StaticBody3D, size: Vector3, center: Vector3, color: Color) -> void:
	_box_mesh(root, size, center, color)
	_shape(body, size, center)


static func _shape(body: StaticBody3D, size: Vector3, center: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(size.x, 0.05), maxf(size.y, 0.5), maxf(size.z, 0.05))
	cs.shape = box
	cs.position = Vector3(center.x, maxf(center.y, box.size.y / 2), center.z)
	body.add_child(cs)


# 地板：两种深浅的方格，一格一米
static func _plane(root: Node3D, size: Vector2, center: Vector3, color: Color, tiles: bool) -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = size
	mi.mesh = pm
	mi.position = center
	var m := _mat(color)
	if tiles:
		var key := color.to_html()
		if not _checker.has(key):
			var img := Image.create(2, 2, false, Image.FORMAT_RGB8)
			img.set_pixel(0, 0, Color.WHITE)
			img.set_pixel(1, 1, Color.WHITE)
			img.set_pixel(1, 0, Color(0.93, 0.93, 0.93))
			img.set_pixel(0, 1, Color(0.93, 0.93, 0.93))
			_checker[key] = ImageTexture.create_from_image(img)
		m.albedo_texture = _checker[key]
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		m.uv1_scale = Vector3(size.x / 2, size.y / 2, 1)
	mi.material_override = m
	root.add_child(mi)


static func _sign(font: Font, text: String, size: int) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = font
	l.font_size = size
	l.pixel_size = 0.006
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.outline_size = 10
	l.outline_modulate = Color(0, 0, 0, 0.75)
	l.modulate = Color("#ffd166")
	return l
