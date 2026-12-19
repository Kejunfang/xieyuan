# 按 places.gd 里的数据搭出一个 3D 地点：地板、墙、天花板、窗、门、家具、楼、碰撞。
# 方块类的东西全部合并成几个网格（顶点颜色），手机上画得动。
extends RefCounted

const Places := preload("res://scripts/places.gd")
const Toon := preload("res://scripts/toon.gd")

const LAYER_WALL := 1    # 墙、楼、天花板：人和镜头都会被挡住
const LAYER_PROP := 4    # 家具、看不见的边界：只挡人，镜头不躲

static var _models := {}
static var _patterns := {}
static var glass: ShaderMaterial   # 所有窗户玻璃共用，按时段换颜色（main.gd 设置）


# 返回 Node3D，meta 里有：
#   interactables: [{id, label, to, rect: Rect2(x,z), top}]
#   lamps: [Vector3]  晚上亮灯的位置
#   sea: 天台上远处的海（main.gd 决定哪天看得见）
static func build(map: String, font: Font) -> Node3D:
	var data: Dictionary = Places.PLACES[map]
	var root := Node3D.new()
	root.name = map
	var size: Vector2 = data.size
	var outdoor: bool = data.get("outdoor", false)
	var wall_h: float = data.get("wall_h", 3.0)
	var b := Batch.new()
	var walls := StaticBody3D.new()
	walls.collision_layer = LAYER_WALL
	walls.collision_mask = 0
	root.add_child(walls)
	var props := StaticBody3D.new()
	props.collision_layer = LAYER_PROP
	props.collision_mask = 0
	root.add_child(props)
	var interactables := []
	var lamps := []
	_ensure_materials()

	_floor(root, size, data.floor, data.get("floor_tex", "tile"))
	if outdoor:
		var gy: float = data.get("ground_y", -0.03)
		var g := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(400, 400)
		g.mesh = pm
		g.position = Vector3(size.x / 2, gy, size.y / 2)
		g.material_override = Toon.solid(data.get("ground", Color("#6f7d6a")), false)
		root.add_child(g)
		if data.get("sea", false):
			var sea := MeshInstance3D.new()
			var sm := PlaneMesh.new()
			sm.size = Vector2(900, 400)
			sea.mesh = sm
			# 从地面尽头开始，一直到天边：看过去就是一条细细的蓝线。不受夕阳和雾影响，不然会变成橙色
			sea.position = Vector3(size.x / 2, gy, size.y / 2 + 400)
			var sea_mat := StandardMaterial3D.new()
			sea_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			sea_mat.disable_fog = true
			sea_mat.albedo_color = Color("#6f9fce")
			sea.material_override = sea_mat
			root.add_child(sea)
			root.set_meta("sea", sea)
		# 看不见的边界（只挡人）
		_shape(props, Vector3(size.x, 4, 0.2), Vector3(size.x / 2, 2, -0.1))
		_shape(props, Vector3(size.x, 4, 0.2), Vector3(size.x / 2, 2, size.y + 0.1))
		_shape(props, Vector3(0.2, 4, size.y), Vector3(-0.1, 2, size.y / 2))
		_shape(props, Vector3(0.2, 4, size.y), Vector3(size.x + 0.1, 2, size.y / 2))
		if gy < -1:
			# 天台：楼顶边缘往下是楼身
			b.box(Vector3(size.x, -gy, size.y), Vector3(size.x / 2, gy / 2 - 0.05, size.y / 2), Color("#bdb8ae"), false)
	else:
		var wc: Color = data.wall
		var t := 0.2
		for w in [
			[Vector3(size.x + t * 2, wall_h, t), Vector3(size.x / 2, wall_h / 2, -t / 2)],
			[Vector3(size.x + t * 2, wall_h, t), Vector3(size.x / 2, wall_h / 2, size.y + t / 2)],
			[Vector3(t, wall_h, size.y), Vector3(-t / 2, wall_h / 2, size.y / 2)],
			[Vector3(t, wall_h, size.y), Vector3(size.x + t / 2, wall_h / 2, size.y / 2)],
		]:
			b.box(w[0], w[1], wc, false, 0.0, false)
			_shape(walls, w[0], w[1])
		# 墙裙、踢脚线
		var trim: Color = wc.darkened(0.3)
		b.box(Vector3(size.x, 0.12, 0.03), Vector3(size.x / 2, 0.06, 0.015), trim, false, 0.0, false)
		b.box(Vector3(size.x, 0.12, 0.03), Vector3(size.x / 2, 0.06, size.y - 0.015), trim, false, 0.0, false)
		b.box(Vector3(0.03, 0.12, size.y), Vector3(0.015, 0.06, size.y / 2), trim, false, 0.0, false)
		b.box(Vector3(0.03, 0.12, size.y), Vector3(size.x - 0.015, 0.06, size.y / 2), trim, false, 0.0, false)
		# 天花板 + 顶灯
		var ceil := Vector3(size.x + t * 2, 0.15, size.y + t * 2)
		b.box(ceil, Vector3(size.x / 2, wall_h + 0.075, size.y / 2), data.get("ceiling", Color("#eeeeee")), false, 0.0, false)
		_shape(walls, ceil, Vector3(size.x / 2, wall_h + 0.075, size.y / 2))
		for l: Vector2 in data.get("lights", []):
			b.box(Vector3(1.2, 0.06, 0.3), Vector3(l.x, wall_h - 0.03, l.y), Color("#fffaf0"), false, 1.0, false)
			lamps.append(Vector3(l.x, wall_h - 0.4, l.y))

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(map)
	for p in data.props:
		var fp := Places.footprint(p, size)
		var top := 1.0
		var solid: bool = p.get("solid", true)
		var x: float = p.get("x", 0.0)
		var z: float = p.get("z", 0.0)
		var r: float = deg_to_rad(p.get("r", 0.0))
		match p.k:
			"box":
				var bs: Vector3 = p.box
				var y: float = p.get("y", 0.0)
				var xf := Transform3D(Basis(Vector3.UP, r), Vector3(x, y + bs.y / 2, z))
				b.box_x(bs, xf, p.c, true, p.get("glow", 0.0))
				if p.get("stripes", false):
					# 白条要比底板高出一截，顶面一样高会互相抢着显示、一闪一闪
					for i in 7:
						b.box(Vector3(bs.x * 0.9, 0.03, 0.4), Vector3(x, 0.03, z - bs.z / 2 + 0.4 + i * 0.75), Color("#e8e4da"), false)
				top = y + bs.y
				if solid and y < 1.2:
					_shape(props, Vector3(fp.size.x, y + bs.y, fp.size.y), Vector3(fp.get_center().x, (y + bs.y) / 2, fp.get_center().y))
				if p.has("text"):
					var tl := _sign(font, p.text, 64, Color("#fff8e8"))
					tl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
					tl.position = Vector3(x, y + bs.y * 0.5, z + bs.z / 2 + 0.02)
					if z > size.y - 0.5:
						tl.position.z = z - bs.z / 2 - 0.02
						tl.rotation.y = PI
					root.add_child(tl)
			"m":
				var node := _model(p.m)
				var s = p.get("s", 1.0)
				node.scale = s if s is Vector3 else Vector3.ONE * s
				node.rotation.y = r
				node.position = Vector3(x, p.get("y", 0.0), z)
				root.add_child(node)
				Toon.apply_env(node)
				var aabb := _aabb_of(node)
				top = aabb.end.y
				fp = Rect2(aabb.position.x, aabb.position.z, aabb.size.x, aabb.size.z)
				if solid and p.get("y", 0.0) < 0.5:
					_shape(props, aabb.size, aabb.get_center())
			"desk":
				top = 0.75
				_desk(b, props, x, z, r, p.get("chair", true))
			"shelf":
				top = p.h
				_shelf(b, walls, p, rng)   # 书架比人高：镜头不能穿过去
			"table":
				var h: float = p.get("h", 0.75)
				top = h
				_table(b, props, x, z, p.w, p.get("d", 0.9), h, p.get("c", Color("#c9b291")), r)
			"bench":
				top = 0.45
				_bench(b, props, x, z, p.w, r)
			"door":
				top = 2.3
				_door(b, root, font, p, size)
			"window":
				_window(b, p, size)
			"gate":
				top = 0.4
				b.box(Vector3(p.w, 0.03, p.d), Vector3(x, 0.015, z), Color("#ffd166"), false, 0.9)
				var gl := _sign(font, "→ " + p.label, 36, Color("#ffd166"))
				gl.position = Vector3(x, 1.6, z)
				root.add_child(gl)
			"shop":
				top = 2.0
				_shop(b, props, root, font, p)
			"building":
				top = p.h
				_building(b, walls, root, font, p, size)
			"fence":
				_fence(b, props, p)
				top = p.h
			"tree":
				_tree(root, props, x, z, p.get("s", 1.0))
				top = 3.0
			"hoop":
				_hoop(b, props, x, z, r)
				top = 3.2
			"lamp_post":
				b.box(Vector3(0.12, 4.6, 0.12), Vector3(x, 2.3, z), Color("#5a5f6a"))
				b.box(Vector3(0.1, 0.1, 1.2), Vector3(x, 4.55, z + (0.6 if z < size.y / 2 else -0.6)), Color("#5a5f6a"))
				b.box(Vector3(0.4, 0.12, 0.5), Vector3(x, 4.45, z + (1.1 if z < size.y / 2 else -1.1)), Color("#fff2c8"), false, 0.8)
				_shape(props, Vector3(0.3, 3, 0.3), Vector3(x, 1.5, z))
				lamps.append(Vector3(x, 4.1, z + (1.1 if z < size.y / 2 else -1.1)))
		if p.get("lamp", false) and p.k != "lamp_post":
			lamps.append(Vector3(x, top + 0.2, z))
		if p.has("id") or p.has("to"):
			interactables.append({
				"id": p.get("id", "to-" + p.get("to", "")), "label": p.get("label", ""), "to": p.get("to", ""),
				"rect": fp, "top": top,
			})
	b.build(root, glass)
	root.set_meta("interactables", interactables)
	root.set_meta("lamps", lamps)
	return root


# ---------------------------------------------------------------- 各种东西
static func _desk(b: Batch, body: StaticBody3D, x: float, z: float, r: float, chair: bool) -> void:
	var basis := Basis(Vector3.UP, r)
	var o := Vector3(x, 0, z)
	var wood := Color("#d2b48a")
	var metal := Color("#7d8794")
	b.box_x(Vector3(0.66, 0.03, 0.48), Transform3D(basis, o + basis * Vector3(0, 0.735, 0)), wood)
	b.box_x(Vector3(0.6, 0.1, 0.42), Transform3D(basis, o + basis * Vector3(0, 0.64, 0)), Color("#9aa3ad"), false)
	for dx in [-0.3, 0.3]:
		for dz in [-0.2, 0.2]:
			b.box_x(Vector3(0.03, 0.72, 0.03), Transform3D(basis, o + basis * Vector3(dx, 0.36, dz)), metal, false)
	_shape(body, Vector3(0.66, 0.76, 0.48), o + Vector3(0, 0.38, 0), r)
	if chair:
		var c := o + basis * Vector3(0, 0, 0.45)
		b.box_x(Vector3(0.4, 0.03, 0.4), Transform3D(basis, c + Vector3(0, 0.44, 0)), wood)
		b.box_x(Vector3(0.4, 0.3, 0.03), Transform3D(basis, c + basis * Vector3(0, 0.7, 0.19)), wood)
		for dx in [-0.18, 0.18]:
			for dz in [-0.18, 0.18]:
				b.box_x(Vector3(0.025, 0.44, 0.025), Transform3D(basis, c + basis * Vector3(dx, 0.22, dz)), metal, false)
			b.box_x(Vector3(0.025, 0.3, 0.025), Transform3D(basis, c + basis * Vector3(dx, 0.57, 0.19)), metal, false)
		_shape(body, Vector3(0.42, 0.86, 0.42), c + Vector3(0, 0.43, 0), r)


static func _shelf(b: Batch, body: StaticBody3D, p: Dictionary, rng: RandomNumberGenerator) -> void:
	var w: float = p.w
	var h: float = p.h
	var d: float = p.get("d", 0.4)
	var two: bool = p.get("two", false)
	var r: float = deg_to_rad(p.get("r", 0.0))
	var basis := Basis(Vector3.UP, r)
	var o := Vector3(p.x, 0, p.z)
	var wood := Color("#6f4e37")
	b.box_x(Vector3(w, h, d), Transform3D(basis, o + Vector3(0, h / 2, 0)), wood)
	_shape(body, Vector3(w, h, d), o + Vector3(0, h / 2, 0), r)
	var colors := [Color("#c0504d"), Color("#4f81bd"), Color("#9bbb59"), Color("#e8c26a"), Color("#8064a2"),
		Color("#f2f0e6"), Color("#4bacc6"), Color("#d99a6c"), Color("#3c4a6e")]
	var rows := int(h / 0.42)
	for side in ([1, -1] if two else [1]):
		for row in rows:
			var y := 0.08 + row * (h - 0.1) / rows
			var shelf_h := (h - 0.1) / rows - 0.04
			# 隔板挖空的样子：前面贴一块深色背板，再摆书
			b.box_x(Vector3(w - 0.08, shelf_h, 0.02), Transform3D(basis, o + basis * Vector3(0, y + shelf_h / 2, side * (d / 2 + 0.001))), wood.darkened(0.45), false)
			var cx := -w / 2 + 0.06
			while cx < w / 2 - 0.1:
				var bw := rng.randf_range(0.03, 0.07)
				var bh := shelf_h * rng.randf_range(0.65, 0.95)
				if rng.randf() < 0.08:
					cx += 0.08
					continue
				var col: Color = colors[rng.randi() % colors.size()]
				b.box_x(Vector3(bw, bh, 0.05), Transform3D(basis, o + basis * Vector3(cx + bw / 2, y + bh / 2, side * (d / 2 + 0.02))), col, false)
				cx += bw + 0.004
	# 隔板的横条
	for side in ([1, -1] if two else [1]):
		for row in rows + 1:
			var y := 0.06 + row * (h - 0.1) / rows
			b.box_x(Vector3(w, 0.03, 0.06), Transform3D(basis, o + basis * Vector3(0, y, side * (d / 2 + 0.03))), wood.lightened(0.1), false)


static func _table(b: Batch, body: StaticBody3D, x: float, z: float, w: float, d: float, h: float, c: Color, r := 0.0) -> void:
	var basis := Basis(Vector3.UP, r)
	var o := Vector3(x, 0, z)
	b.box_x(Vector3(w, 0.05, d), Transform3D(basis, o + Vector3(0, h - 0.025, 0)), c)
	for dx in [-w / 2 + 0.08, w / 2 - 0.08]:
		for dz in [-d / 2 + 0.08, d / 2 - 0.08]:
			b.box_x(Vector3(0.05, h - 0.05, 0.05), Transform3D(basis, o + basis * Vector3(dx, (h - 0.05) / 2, dz)), c.darkened(0.35), false)
	_shape(body, Vector3(w, h, d), o + Vector3(0, h / 2, 0), r)


static func _bench(b: Batch, body: StaticBody3D, x: float, z: float, w: float, r := 0.0) -> void:
	var basis := Basis(Vector3.UP, r)
	var o := Vector3(x, 0, z)
	b.box_x(Vector3(w, 0.05, 0.34), Transform3D(basis, o + Vector3(0, 0.43, 0)), Color("#b98a5a"))
	for dx in [-w / 2 + 0.15, w / 2 - 0.15]:
		b.box_x(Vector3(0.06, 0.4, 0.28), Transform3D(basis, o + basis * Vector3(dx, 0.2, 0)), Color("#5a5f6a"), false)
	_shape(body, Vector3(w, 0.46, 0.36), o + Vector3(0, 0.23, 0), r)


static func _door(b: Batch, root: Node3D, font: Font, p: Dictionary, size: Vector2) -> void:
	# 门板贴在墙上（不挖洞），门框 + 门上小窗 + 门牌
	var at: float = p.get("at", 0.0)
	var pos: Vector3
	var yaw := 0.0
	match p.wall:
		"n":
			pos = Vector3(at, 0, 0.0)
		"s":
			pos = Vector3(at, 0, size.y)
			yaw = PI
		"w":
			pos = Vector3(0.0, 0, at)
			yaw = PI / 2
		"e":
			pos = Vector3(size.x, 0, at)
			yaw = -PI / 2
		"box":
			pos = Vector3(p.x, 0, p.z)
	var basis := Basis(Vector3.UP, yaw)
	var frame := Color("#6a4a33")
	b.box_x(Vector3(1.0, 2.1, 0.06), Transform3D(basis, pos + basis * Vector3(0, 1.05, 0.04)), Color("#9b6b47"))
	b.box_x(Vector3(0.36, 0.5, 0.02), Transform3D(basis, pos + basis * Vector3(0.12, 1.5, 0.075)), Color("#bcd8f0"), false, 0.3)
	b.box_x(Vector3(0.06, 0.04, 0.05), Transform3D(basis, pos + basis * Vector3(-0.38, 1.0, 0.09)), Color("#d8c48a"), false)
	for dx in [-0.56, 0.56]:
		b.box_x(Vector3(0.1, 2.2, 0.1), Transform3D(basis, pos + basis * Vector3(dx, 1.1, 0.05)), frame)
	b.box_x(Vector3(1.22, 0.1, 0.1), Transform3D(basis, pos + basis * Vector3(0, 2.2, 0.05)), frame)
	var l := _sign(font, p.label, 40, Color("#fff4d6"))
	l.position = pos + basis * Vector3(0, 2.45, 0.2)
	root.add_child(l)


static func _window(b: Batch, p: Dictionary, size: Vector2) -> void:
	var at: float = p.at
	var w: float = p.w
	var h: float = p.h
	var y: float = p.y
	var pos: Vector3
	var yaw := 0.0
	match p.wall:
		"n":
			pos = Vector3(at, y, 0.0)
		"s":
			pos = Vector3(at, y, size.y)
			yaw = PI
		"w":
			pos = Vector3(0.0, y, at)
			yaw = PI / 2
		"e":
			pos = Vector3(size.x, y, at)
			yaw = -PI / 2
	var basis := Basis(Vector3.UP, yaw)
	b.add_glass(Vector3(w, h, 0.02), Transform3D(basis, pos + basis * Vector3(0, h / 2, 0.02)))
	var frame := Color("#e9e6de")
	b.box_x(Vector3(w + 0.1, 0.08, 0.08), Transform3D(basis, pos + basis * Vector3(0, 0, 0.04)), frame)
	b.box_x(Vector3(w + 0.1, 0.08, 0.08), Transform3D(basis, pos + basis * Vector3(0, h, 0.04)), frame)
	for dx in [-w / 2, 0.0, w / 2]:
		b.box_x(Vector3(0.06, h, 0.06), Transform3D(basis, pos + basis * Vector3(dx, h / 2, 0.04)), frame, false)
	b.box_x(Vector3(w + 0.16, 0.05, 0.18), Transform3D(basis, pos + basis * Vector3(0, -0.03, 0.09)), frame)


static func _shop(b: Batch, body: StaticBody3D, root: Node3D, font: Font, p: Dictionary) -> void:
	var x: float = p.x
	var w: float = p.w
	var c: Color = p.c
	b.box(Vector3(w, 3.4, 0.3), Vector3(x, 1.7, 0.15), c.darkened(0.15))
	b.add_glass(Vector3(w - 1.6, 1.7, 0.02), Transform3D(Basis(), Vector3(x - 0.5, 1.45, 0.32)))
	b.box(Vector3(1.0, 2.2, 0.04), Vector3(x + w / 2 - 0.8, 1.1, 0.32), c.darkened(0.4))
	# 遮阳棚：两种颜色相间
	var n := 8
	for i in n:
		b.box(Vector3(w / n, 0.12, 0.9), Vector3(x - w / 2 + (i + 0.5) * w / n, 2.75, 0.75), c if i % 2 == 0 else Color("#fff4e0"))
	b.box(Vector3(w * 0.7, 0.6, 0.1), Vector3(x, 3.3, 0.36), Color("#2f2a3a"))
	var t := _sign(font, p.text, 110, Color("#fff4d6"))
	t.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	t.position = Vector3(x, 3.3, 0.43)
	root.add_child(t)
	# 柜台
	b.box(Vector3(w * 0.5, 0.95, 0.5), Vector3(x - 0.4, 0.475, 0.75), Color("#efe6d6"))
	_shape(body, Vector3(w, 1.2, 1.0), Vector3(x, 0.6, 0.5))


static func _building(b: Batch, walls: StaticBody3D, root: Node3D, font: Font, p: Dictionary, size: Vector2) -> void:
	var x: float = p.x
	var z: float = p.z
	var w: float = p.w
	var d: float = p.d
	var h: float = p.h
	var y0: float = p.get("y", 0.0)
	var c: Color = p.c
	var win: Color = p.get("win", Color("#a8c4dc"))
	b.box(Vector3(w, h, d), Vector3(x, y0 + h / 2, z), c)
	b.box(Vector3(w + 0.3, 0.3, d + 0.3), Vector3(x, y0 + h + 0.15, z), c.darkened(0.2))
	if y0 > -1:
		_shape(walls, Vector3(w, h, d), Vector3(x, h / 2, z))
	if p.has("text"):
		# 店面：整面玻璃 + 招牌
		var front_z := z + d / 2 if z < size.y / 2 else z - d / 2
		var dir := 1.0 if z < size.y / 2 else -1.0
		b.glow_box(Vector3(w - 1.0, 2.4, 0.04), Vector3(x, 1.3, front_z + dir * 0.03), win)
		b.box(Vector3(w, 0.8, 0.2), Vector3(x, 3.1, front_z + dir * 0.1), p.get("sign", Color("#3fa38f")))
		var t := _sign(font, p.text, 120, Color("#ffffff"))
		t.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		t.position = Vector3(x, 3.1, front_z + dir * 0.22)
		if dir < 0:
			t.rotation.y = PI
		root.add_child(t)
		return
	# 窗户格子：朝着场地那几面
	var floors := int(h / 3.2)
	var cols := int(w / 2.6)
	var faces := []
	if z + d / 2 <= 0.5 or y0 < -1:
		faces.append(1.0)
	if z - d / 2 >= size.y - 0.5 or y0 < -1:
		faces.append(-1.0)
	for f: float in faces:
		var fz: float = z + f * (d / 2 + 0.03)
		for fl in floors:
			if fl == 0 and y0 > -1:
				continue
			for ci in cols:
				var wx := x - w / 2 + (ci + 0.5) * w / cols
				b.glow_box(Vector3(1.4, 1.5, 0.04), Vector3(wx, y0 + fl * 3.2 + 1.6, fz), win)


static func _fence(b: Batch, body: StaticBody3D, p: Dictionary) -> void:
	var a: Vector2 = p.a
	var e: Vector2 = p.b
	var h: float = p.h
	var len := a.distance_to(e)
	var yaw := atan2(e.x - a.x, e.y - a.y)
	var basis := Basis(Vector3.UP, yaw)
	var mid := Vector3((a.x + e.x) / 2, 0, (a.y + e.y) / 2)
	var col := Color("#8f9aa4")
	var n := maxi(1, int(len / 2.0))
	for i in n + 1:
		var t := float(i) / n
		var pp := Vector3(lerpf(a.x, e.x, t), h / 2, lerpf(a.y, e.y, t))
		b.box(Vector3(0.07, h, 0.07), pp, col.darkened(0.2))
	for y in [h - 0.04, h * 0.5, 0.12]:
		b.box_x(Vector3(0.04, 0.05, len), Transform3D(basis, mid + Vector3(0, y, 0)), col, false)
	# 细竖条
	var bars := int(len / 0.18)
	for i in bars:
		var t := (i + 0.5) / bars
		b.box(Vector3(0.018, h - 0.16, 0.018), Vector3(lerpf(a.x, e.x, t), h / 2 + 0.02, lerpf(a.y, e.y, t)), col, false)
	_shape(body, Vector3(0.1, 2.0, len), mid + Vector3(0, 1.0, 0), yaw)


static func _hoop(b: Batch, body: StaticBody3D, x: float, z: float, r: float) -> void:
	var basis := Basis(Vector3.UP, r)
	var o := Vector3(x, 0, z)
	b.box(Vector3(0.14, 3.3, 0.14), o + Vector3(0, 1.65, 0), Color("#d4d8de"))
	b.box_x(Vector3(0.1, 0.1, 0.9), Transform3D(basis, o + basis * Vector3(0, 3.1, 0.45)), Color("#d4d8de"))
	b.box_x(Vector3(1.8, 1.05, 0.05), Transform3D(basis, o + basis * Vector3(0, 3.35, 0.9)), Color("#f6f6f4"))
	b.box_x(Vector3(0.6, 0.45, 0.06), Transform3D(basis, o + basis * Vector3(0, 3.15, 0.92)), Color("#e05a3a"))
	b.box_x(Vector3(0.48, 0.03, 0.48), Transform3D(basis, o + basis * Vector3(0, 3.05, 1.18)), Color("#e05a3a"), false)
	_shape(body, Vector3(0.3, 3, 0.3), o + Vector3(0, 1.5, 0))


static func _tree(root: Node3D, body: StaticBody3D, x: float, z: float, s: float) -> void:
	var trunk := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.12 * s
	cm.bottom_radius = 0.18 * s
	cm.height = 2.2 * s
	cm.radial_segments = 7
	trunk.mesh = cm
	trunk.position = Vector3(x, 1.1 * s, z)
	trunk.material_override = Toon.solid(Color("#7a5a40"))
	root.add_child(trunk)
	for c in [[Vector3(0, 2.9, 0), 1.3], [Vector3(0.5, 2.4, 0.3), 0.9], [Vector3(-0.5, 2.5, -0.2), 0.95], [Vector3(0.1, 3.6, 0.1), 0.8]]:
		var m := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = c[1] * s
		sm.height = c[1] * s * 1.8
		sm.radial_segments = 10
		sm.rings = 6
		m.mesh = sm
		m.position = Vector3(x, 0, z) + c[0] * s
		m.material_override = Toon.solid(Color("#6f9e58"))
		root.add_child(m)
	_shape(body, Vector3(0.4, 2, 0.4) * s, Vector3(x, 1, z))


# ---------------------------------------------------------------- 地板花纹
static func _floor(root: Node3D, size: Vector2, color: Color, kind: String) -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = size
	mi.mesh = pm
	mi.position = Vector3(size.x / 2, 0, size.y / 2)
	var tile: float = {"wood": 2.0, "tile": 1.2, "marble": 2.0, "grass": 4.0, "concrete": 2.0, "paving": 1.0}.get(kind, 1.0)
	var m: ShaderMaterial = Toon.solid(color, false).duplicate()
	m.set_shader_parameter("tex", _pattern(kind))
	m.set_shader_parameter("use_tex", true)
	m.set_shader_parameter("uv_scale", size / tile)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


static func _pattern(kind: String) -> Texture2D:
	if _patterns.has(kind):
		return _patterns[kind]
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind)
	for y in n:
		for x in n:
			var v := 1.0
			match kind:
				"wood":
					# 木地板：一条条横着的板，接缝错开
					var row := y / 16
					var off := (row * 37) % 64
					var tone := 0.92 + 0.08 * fmod(row * 0.618, 1.0)
					v = tone
					if y % 16 == 0 or (x + off) % 64 == 0:
						v = 0.72
				"tile":
					v = 0.8 if (x % 64 < 2 or y % 64 < 2) else (0.97 if ((x / 64 + y / 64) % 2 == 0) else 0.92)
				"marble":
					v = 0.82 if (x % 128 < 2 or y % 128 < 2) else 0.98 - 0.04 * sin((x + y * 0.7) * 0.08)
				"concrete":
					v = 0.8 if (x % 128 < 2 or y % 128 < 2) else 0.95 + rng.randf_range(-0.03, 0.03)
				"paving":
					var row := y / 32
					v = 0.78 if (y % 32 < 2 or (x + (row % 2) * 32) % 64 < 2) else 0.96
				"grass":
					v = 0.92 + rng.randf_range(-0.06, 0.06)
			img.set_pixel(x, y, Color(v, v, v))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_patterns[kind] = tex
	return tex


# ---------------------------------------------------------------- 小工具
static func _ensure_materials() -> void:
	if glass == null:
		glass = Toon.solid(Color("#bcd8f0"), false, 0.9).duplicate()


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
			var xf := Transform3D.IDENTITY
			var cur = n
			while cur != null and cur != node.get_parent():
				xf = cur.transform * xf
				cur = cur.get_parent()
			var box: AABB = xf * n.mesh.get_aabb()
			out = box if first else out.merge(box)
			first = false
	return out


static func _shape(body: StaticBody3D, size: Vector3, center: Vector3, yaw := 0.0) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(size.x, 0.05), maxf(size.y, 0.3), maxf(size.z, 0.05))
	cs.shape = box
	cs.position = Vector3(center.x, maxf(center.y, box.size.y / 2), center.z)
	cs.rotation.y = yaw
	body.add_child(cs)


static func _sign(font: Font, text: String, size: int, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = font
	l.font_size = size
	l.pixel_size = 0.004
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.outline_size = 12
	l.outline_modulate = Color(0, 0, 0, 0.6)
	l.modulate = color
	return l


# 把很多方块合成一个网格（顶点颜色）。分三类：普通（投影、有描边）、发光、不投影（墙、天花板）
class Batch:
	var groups := {}   # key -> SurfaceTool
	var glass_st: SurfaceTool

	func _st(key: String) -> SurfaceTool:
		if not groups.has(key):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			groups[key] = st
		return groups[key]

	func box(size: Vector3, center: Vector3, color: Color, outline := true, glow := 0.0, shadow := true) -> void:
		box_x(size, Transform3D(Basis(), center), color, outline, glow, shadow)

	func glow_box(size: Vector3, center: Vector3, color: Color) -> void:
		box_x(size, Transform3D(Basis(), center), color, false, 0.7)

	func add_glass(size: Vector3, xf: Transform3D) -> void:
		if glass_st == null:
			glass_st = SurfaceTool.new()
			glass_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_add(glass_st, size, xf, Color.WHITE)

	func box_x(size: Vector3, xf: Transform3D, color: Color, outline := true, glow := 0.0, shadow := true) -> void:
		var key := "o" if outline else "n"
		if glow > 0:
			key = "g%.1f" % glow
		elif not shadow:
			key = "w"
		_add(_st(key), size, xf, color)

	static func _add(st: SurfaceTool, size: Vector3, xf: Transform3D, color: Color) -> void:
		var h := size / 2
		var faces := [
			[Vector3.RIGHT, Vector3(h.x, -h.y, h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z)],
			[Vector3.LEFT, Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, -h.y, h.z), Vector3(-h.x, h.y, h.z), Vector3(-h.x, h.y, -h.z)],
			[Vector3.UP, Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z)],
			[Vector3.DOWN, Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z)],
			[Vector3.BACK, Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)],
			[Vector3.FORWARD, Vector3(h.x, -h.y, -h.z), Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z)],
		]
		for f in faces:
			var n: Vector3 = (xf.basis * f[0]).normalized()
			var v := [xf * f[1], xf * f[2], xf * f[3], xf * f[4]]
			for i in [0, 2, 1, 0, 3, 2]:
				st.set_color(color)
				st.set_normal(n)
				st.add_vertex(v[i])

	func build(root: Node3D, glass_mat: Material) -> void:
		for key in groups:
			var st: SurfaceTool = groups[key]
			var mi := MeshInstance3D.new()
			mi.mesh = st.commit()
			var glow := 0.0
			if key.begins_with("g"):
				glow = float(key.substr(1))
			var m := Toon.vertex_color(key == "o", glow)
			mi.material_override = m
			if key == "w" or glow > 0:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mi)
		if glass_st:
			var gm := MeshInstance3D.new()
			gm.mesh = glass_st.commit()
			gm.material_override = glass_mat
			gm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(gm)
