# 按 places.gd 里的数据搭出一个 3D 地点：地板、墙、天花板、窗、门、家具、楼、碰撞。
# 方块类的东西全部合并成几个网格（顶点颜色），手机上画得动。
extends RefCounted

const Places := preload("res://scripts/places.gd")
const Cast := preload("res://scripts/cast.gd")
const Toon := preload("res://scripts/toon.gd")
const Scenery := preload("res://scripts/scenery.gd")
const WINDOW := preload("res://assets/shaders/window.gdshader")
const PANE := preload("res://assets/shaders/pane.gdshader")
const SEA := preload("res://assets/shaders/sea.gdshader")

const LAYER_WALL := 1    # 墙、楼、天花板：人和镜头都会被挡住
const LAYER_PROP := 4    # 家具、看不见的边界：只挡人，镜头不躲
const LAYER_SIGHT := 16  # 人能穿过、但挡视线的东西（讲台上的电脑、吊着的横幅）：镜头挑机位时看会不会挡住脸
const LAYER_FENCE := 32  # 看不见的围栏（楼梯井边上）：只挡玩家角色，镜头可以伸过去

static var _models := {}
static var _patterns := {}
static var glass: ShaderMaterial   # 所有窗户玻璃共用，按时段换颜色（main.gd 设置）
static var panes: ShaderMaterial   # 楼上的窗玻璃，同上


# 返回 Node3D，meta 里有：
#   interactables: [{id, label, to, rect: Rect2(x,z), top}]
#   lamps: [Vector3]  晚上亮灯的位置
#   sea: 天台上远处的海（main.gd 决定哪天看得见）
#   seats: [{rect: Rect2(x,z), yaws: [弧度]}]  能坐的地方，坐下的人可以朝哪几个方向（seat_yaw 用）
#   switch: 能开关的那盏灯（纸板灯塔的塔顶、听雨家的窗）{mesh, on, off, light}（main.gd 的 > 灯 亮 / 灭 用）
# left、slot：今天是第几天（倒数）、哪个时段，黑板上的字按这个写；left = 0 不写（测试）
static func build(map: String, font: Font, left := 0, slot := 0) -> Node3D:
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
	var fence := StaticBody3D.new()
	fence.collision_layer = LAYER_FENCE
	fence.collision_mask = 0
	root.add_child(fence)
	var plist: Array = Places.props_of(map, left, slot)
	var sight := StaticBody3D.new()
	sight.collision_layer = LAYER_SIGHT
	sight.collision_mask = 0
	root.add_child(sight)
	var interactables := []
	var lamps := []
	var seats := []
	_ensure_materials()
	RenderingServer.global_shader_parameter_set("room_size", Vector3.ZERO if outdoor else Vector3(size.x, wall_h, size.y))

	_floor(root, size, data.floor, data.get("floor_tex", "tile"), data.get("floor_cut", Rect2()))
	if outdoor:
		var gy: float = data.get("ground_y", -0.03)
		var g := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(400, 400)
		g.mesh = pm
		g.position = Vector3(size.x / 2, gy, size.y / 2)
		if data.has("ocean"):
			# 海边：陆地只铺到岸线（地图的南边），再往南是会动的海
			g.position.z = size.y - 200
			var sea := MeshInstance3D.new()
			var sm := PlaneMesh.new()
			sm.size = Vector2(700, 400)
			sm.subdivide_width = 140
			sm.subdivide_depth = 80
			sea.mesh = sm
			sea.position = Vector3(size.x / 2, -0.06, size.y - 1.0 + 200)
			var mat := ShaderMaterial.new()
			mat.shader = SEA
			mat.set_shader_parameter("shore", size.y)
			sea.material_override = mat
			sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(sea)
			root.set_meta("ocean", mat)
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
		for side in ["n", "s", "w", "e"]:
			_wall(b, walls, side, size, wall_h, t, wc, plist.filter(func(q): return q.k == "window" and q.wall == side), data.get("dado", Color.TRANSPARENT))
		# 墙裙、踢脚线
		var trim: Color = wc.darkened(0.3)
		b.box(Vector3(size.x, 0.12, 0.03), Vector3(size.x / 2, 0.06, 0.015), trim, false, 0.0, false)
		b.box(Vector3(size.x, 0.12, 0.03), Vector3(size.x / 2, 0.06, size.y - 0.015), trim, false, 0.0, false)
		b.box(Vector3(0.03, 0.12, size.y), Vector3(0.015, 0.06, size.y / 2), trim, false, 0.0, false)
		b.box(Vector3(0.03, 0.12, size.y), Vector3(size.x - 0.015, 0.06, size.y / 2), trim, false, 0.0, false)
		# 天花板 + 顶灯
		var ceil := Vector3(size.x + t * 2, 0.15, size.y + t * 2)
		b.box(ceil, Vector3(size.x / 2, wall_h + 0.075, size.y / 2), data.get("ceiling", Color("#eeeeee")), false)
		_shape(walls, ceil, Vector3(size.x / 2, wall_h + 0.075, size.y / 2))
		for l: Vector2 in data.get("lights", []):
			b.box(Vector3(1.3, 0.05, 0.34), Vector3(l.x, wall_h - 0.025, l.y), Color("#dfe3e8"), false)
			b.box(Vector3(1.2, 0.04, 0.24), Vector3(l.x, wall_h - 0.06, l.y), Color("#fffaf0"), false, 1.0, false)
			lamps.append(Vector3(l.x, wall_h - 0.4, l.y))

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(map)
	for p in plist:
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
				if p.get("sky", false):
					b.add_glass(bs, xf)   # 窗外很远的天：用窗玻璃那一套画天空和远处的楼
					continue
				if p.get("clear", false):
					# 店面的玻璃：看得穿。碰撞放在 fence 上：只挡玩家角色，镜头挑机位时不算挡脸（隔着玻璃拍里面的人）
					b.add_clear(bs, xf)
					_shape(fence, Vector3(fp.size.x, bs.y, fp.size.y), Vector3(fp.get_center().x, y + bs.y / 2, fp.get_center().y))
					continue
				b.box_x(bs, xf, p.c, true, p.get("glow", 0.0))
				if p.get("stripes", false):
					# 白条要比底板高出一截，顶面一样高会互相抢着显示、一闪一闪
					for i in 7:
						b.box(Vector3(bs.x * 0.9, 0.03, 0.4), Vector3(x, 0.03, z - bs.z / 2 + 0.4 + i * 0.75), Color("#e8e4da"), false)
				top = y + bs.y
				if p.get("wall", false):
					_shape(walls, bs, xf.origin, r, false)   # 像墙一样，人和镜头都挡（店铺的隔墙、店里的天花板）
				elif solid and y < 1.2:
					_shape(props, Vector3(fp.size.x, y + bs.y, fp.size.y), Vector3(fp.get_center().x, (y + bs.y) / 2, fp.get_center().y))
				elif top > 0.3:
					_shape(sight, Vector3(fp.size.x, bs.y, fp.size.y), Vector3(fp.get_center().x, y + bs.y / 2, fp.get_center().y), 0.0, false)
				if p.get("id", "") == "blackboard" and left > 0:
					_chalk(root, font, left, slot, Vector3(x, y, z + bs.z / 2 + 0.005), bs)
				if p.has("text"):
					# 字贴在朝南的一面（贴着南墙的贴在朝北的一面），跟着方块一起转。ts：字号（横幅的大字）
					var tl := _sign(font, p.text, p.get("ts", 64), p.get("tc", Color("#fff8e8")))
					tl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
					var back := z > size.y - 0.5 and r == 0.0
					var face := Basis(Vector3.UP, r + (PI if back else 0.0))
					tl.transform = Transform3D(face, Vector3(x, y + bs.y * 0.5, z) + face * Vector3(0, 0, bs.z / 2 + 0.02))
					root.add_child(tl)
			"m":
				var node := _model(p.m)
				var s = Places.model_scale(p)
				var y: float = p.get("y", 0.0)
				node.scale = s if s is Vector3 else Vector3.ONE * s
				node.rotation.y = r
				node.position = Vector3(x, y, z)
				root.add_child(node)
				Toon.apply_env(node, p.m.begins_with("kenney/commercial/"))   # 城市包的楼：晚上窗户亮灯
				if not p.get("shadow", true):
					for mi in Toon._meshes(node):
						mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var aabb := _aabb_of(node)
				top = aabb.end.y
				fp = Rect2(aabb.position.x, aabb.position.z, aabb.size.x, aabb.size.z)
				if solid and y < 0.5 and y > -1:
					_shape(walls if p.get("wall", false) else props, aabb.size, aabb.get_center())
				elif y > -1 and top > 0.3:
					_shape(sight, aabb.size, aabb.get_center(), 0.0, false)
			"desk":
				top = 0.75
				_desk(b, props, x, z, r, p.get("chair", true), rng)
			"shelf":
				top = p.h
				_shelf(b, walls, p, rng)   # 书架比人高：镜头不能穿过去
			"table":
				var h: float = p.get("h", 0.75)
				top = h
				_table(b, props, x, z, p.w, p.get("d", 0.9), h, p.get("c", Color("#c9b291")), r)
			"bench":
				top = 0.45
				_bench(b, props, x, z, p.w, r, p.get("c", Color("#c9a77c")))
			"door":
				top = 2.3
				_door(b, root, font, p, size)
			"window":
				_window(b, p, size)
			"decor":
				_decor(b, root, font, p)
			"gate":
				top = 1.6   # 只是一块能按"进入"的地方（小区门、商场门、教学楼门口），门和楼在 places.gd 里另外搭；▼ 浮在头顶高度
			"shop":
				top = 2.0
				_shop(b, props, root, font, p, rng)
			"building":
				top = p.h
				_building(b, walls, root, font, p, size, rng)
				if p.has("text"):
					lamps.push_front(Vector3(x, 2.2, z + p.d / 2 + 1.5))   # 店里的光照到门口
			"fence":
				_fence(b, props, p)
				top = p.h
			"bed", "cabinet", "chair", "sofa", "tank", "planter", "pot", "cat":
				var hull: Vector3 = Scenery.furniture(b, root, p)
				top = maxf(hull.y, 0.4)
				if hull.y > 0:
					_shape(props, hull, Vector3(x, hull.y / 2, z), r)
			"tree":
				Scenery.tree(root, x, z, p.get("s", 1.0))
				_shape(props, Vector3(0.4, 2, 0.4) * float(p.get("s", 1.0)), Vector3(x, 1, z))
				top = 3.0
			"hoop":
				_hoop(b, props, sight, x, z, r)
				top = 3.2
			"block":
				_shape(fence, Vector3(p.w, 2.0, p.d), Vector3(x, 1.0, z))
				if p.get("sight", false):   # 还挡视线（画架这种细腿的东西）：镜头挑机位时绕开
					_shape(sight, Vector3(p.w, 2.0, p.d), Vector3(x, 1.0, z))
			"seats":
				top = 0.95
				_seats(b, props, p)
			"steps":
				top = p.get("y", 0.0) + p.n * p.rise
				_steps(b, props, p)
			"litwin":
				_lit_window(b, root, p)
			"lighthouse":
				top = p.get("y", 0.0) + 2.9 * p.get("s", 1.0)
				_lighthouse(b, root, p)
				if p.get("y", 0.0) < 0.5:
					_shape(props, Vector3(0.9, 2.0, 0.9) * p.get("s", 1.0), Vector3(x, 1.0, z))
			"lamp_post":
				# Kenney 的弯头路灯（灯杆在原点，灯头往 -z 伸 0.2 格）。灯头朝场地中间
				var post: Node3D = load("res://assets/models/kenney/roads/light-curved.glb").instantiate()
				var inward := 1.0 if z < size.y / 2 else -1.0
				post.scale = Vector3.ONE * 7.0
				post.rotation.y = PI if inward > 0 else 0.0
				post.position = Vector3(x, 0, z)
				root.add_child(post)
				Toon.apply_env(post)
				b.box(Vector3(0.3, 0.05, 0.42), Vector3(x, 4.36, z + inward * 1.22), Color("#fff2c8"), false, 0.9, false)
				_shape(props, Vector3(0.3, 3, 0.3), Vector3(x, 1.5, z))
				lamps.append(Vector3(x, 4.0, z + inward * 1.22))
		seats.append_array(seats_in_row(p) if p.k == "seats" else _seats_of(p, fp))
		if p.get("lamp", false) and p.k != "lamp_post":
			lamps.append(Vector3(x, top + 0.2, z))
		if p.has("id") or p.has("to"):
			interactables.append({
				"id": p.get("id", "to-" + p.get("to", "")), "label": p.get("label", ""), "to": p.get("to", ""),
				"rect": fp, "top": top,
			})
	b.build(root, glass, panes)
	root.set_meta("interactables", interactables)
	root.set_meta("lamps", lamps)
	root.set_meta("seats", seats)
	return root


# 能坐的地方，坐下的人朝哪。几个方向都能坐的（长凳两面），由 seat_yaw 挑。
# places.gd 里可以写 seat: [度数…] 指定（看台这种方块），长凳写 face: 度数 只让坐一面
static func _seats_of(p: Dictionary, fp: Rect2) -> Array:
	var r: float = deg_to_rad(p.get("r", 0.0))
	if p.has("seat"):
		return [{"rect": fp, "yaws": p.seat.map(func(d): return deg_to_rad(d))}]
	match p.k:
		"desk":
			if p.get("chair", true):
				var c := Vector3(p.x, 0, p.z) + Basis(Vector3.UP, r) * Vector3(0, 0, 0.45)
				return [{"rect": Rect2(c.x - 0.22, c.z - 0.22, 0.44, 0.44), "yaws": [r + PI]}]
		"bench":
			return [{"rect": fp, "yaws": [deg_to_rad(p.face)] if p.has("face") else [r, r + PI]}]
		"chair":
			return [{"rect": fp, "yaws": [r + PI]}]   # 椅背在南边，人朝北坐
		"sofa":
			return [{"rect": fp, "yaws": [r]}]        # 人朝南坐
		"bed":
			return [{"rect": fp, "yaws": [r + PI / 2, r - PI / 2]}]   # 坐在床边
		"m":
			var file: String = (p.m as String).get_file().to_lower()
			for k in ["chair", "sofa", "stool", "bench"]:
				if k in file:
					return [{"rect": fp, "yaws": [r]}]   # Kenney 的椅子、沙发正面朝南
	return []


# 人坐在 at：该朝哪个方向（弧度，和 rotation.y 一样）。不在任何座位上返回 null。
# 几个方向都能坐的：面朝桌子的优先，腿伸出去会碰到东西的不要，剩下的挑最接近现在朝向 now 的
static func seat_yaw(root: Node3D, at: Vector3, now: float):
	var seat = seat_at(root, at)
	if seat == null:
		return null
	if seat.yaws.size() == 1:
		return seat.yaws[0]
	var space := root.get_world_3d().direct_space_state
	var best = null
	var best_score := INF
	for y: float in seat.yaws:
		var f := Vector3(sin(y), 0, cos(y))
		var score := absf(angle_difference(now, y))
		if _solid(space, at + f * 0.45 + Vector3.UP * 0.68):
			score -= 4.0    # 面朝桌子
		elif _solid(space, at + f * 0.5 + Vector3.UP * 0.25):
			score += 8.0    # 腿会伸进东西里
		if score < best_score - 0.05:   # 差不多的话要前一个，两个人坐一条长凳才会朝同一边
			best = y
			best_score = score
	return best


# at 这个位置在哪个座位上（离得最近的那个），不在座位上返回 null
static func seat_at(root: Node3D, at: Vector3):
	var seat = null
	var near := INF
	for s in root.get_meta("seats", []):
		var d: float = s.rect.get_center().distance_to(Vector2(at.x, at.z))
		if s.rect.grow(0.12).has_point(Vector2(at.x, at.z)) and d < near:
			seat = s
			near = d
	return seat


static func _solid(space: PhysicsDirectSpaceState3D, at: Vector3) -> bool:
	var q := PhysicsPointQueryParameters3D.new()
	q.collision_mask = LAYER_WALL | LAYER_PROP
	q.position = at
	return not space.intersect_point(q, 1).is_empty()


# ---------------------------------------------------------------- 各种东西
# 一面墙：有窗的地方留洞，阳光才照得进来。dado：下半截刷漆的颜色（透明 = 没有）
static func _wall(b: Batch, body: StaticBody3D, side: String, size: Vector2, h: float, t: float, color: Color, windows: Array, dado: Color) -> void:
	var along_x := side in ["n", "s"]
	var length := size.x if along_x else size.y
	var off := -t / 2 if side in ["n", "w"] else (size.y if side == "s" else size.x) + t / 2
	var inner := 1.0 if side in ["n", "w"] else -1.0
	var put := func(from: float, to: float, y0: float, y1: float, c: Color, thick: float, at: float) -> void:
		if to - from < 0.01 or y1 - y0 < 0.01:
			return
		var mid := (from + to) / 2
		if along_x:
			b.box(Vector3(to - from, y1 - y0, thick), Vector3(mid, (y0 + y1) / 2, at), c, false)
		else:
			b.box(Vector3(thick, y1 - y0, to - from), Vector3(at, (y0 + y1) / 2, mid), c, false)
	windows.sort_custom(func(p, q): return p.at < q.at)
	var cur := -t
	for w in windows:
		put.call(cur, w.at - w.w / 2, 0.0, h, color, t, off)
		put.call(w.at - w.w / 2, w.at + w.w / 2, 0.0, w.y, color, t, off)
		put.call(w.at - w.w / 2, w.at + w.w / 2, w.y + w.h, h, color, t, off)
		cur = w.at + w.w / 2
	put.call(cur, length + t, 0.0, h, color, t, off)
	if dado.a > 0:
		var face := off + inner * (t / 2 + 0.006)
		put.call(0.0, length, 0.0, 0.9, dado, 0.012, face)
		put.call(0.0, length, 0.9, 0.925, dado.darkened(0.25), 0.02, face)
	# 碰撞还是整面墙，人和镜头都出不去
	if along_x:
		_shape(body, Vector3(length + t * 2, h, t), Vector3(length / 2, h / 2, off))
	else:
		_shape(body, Vector3(t, h, length), Vector3(off, h / 2, length / 2))


const BOOKS := [Color("#e9e4d6"), Color("#7fa3c7"), Color("#d98b7a"), Color("#8fb59a"), Color("#e3c27a"), Color("#5c6f94"), Color("#f4f2ec"), Color("#b59cc0")]
const BAGS := [Color("#2f3a55"), Color("#6d7f95"), Color("#a8574f"), Color("#46605a"), Color("#c9b48f"), Color("#3a3a42")]


static func _desk(b: Batch, body: StaticBody3D, x: float, z: float, r: float, chair: bool, rng: RandomNumberGenerator) -> void:
	var basis := Basis(Vector3.UP, r)
	var o := Vector3(x, 0, z)
	var wood := Color("#dcc09a")
	var metal := Color("#aab4c0")
	var put := func(sz: Vector3, at: Vector3, c: Color, bevel := false, tilt := 0.0) -> void:
		b.box_x(sz, Transform3D(basis * Basis(Vector3.UP, tilt), o + basis * at), c, bevel)
	put.call(Vector3(0.66, 0.03, 0.48), Vector3(0, 0.735, 0), wood, true)
	# 桌肚：底板、两边、前挡板，后面敞开
	put.call(Vector3(0.6, 0.015, 0.4), Vector3(0, 0.645, 0), metal)
	for dx in [-0.295, 0.295]:
		put.call(Vector3(0.015, 0.085, 0.4), Vector3(dx, 0.68, 0), metal)
		# 工字形的腿
		for dz in [-0.17, 0.17]:
			put.call(Vector3(0.035, 0.7, 0.035), Vector3(dx, 0.36, dz), metal, true)
		put.call(Vector3(0.04, 0.03, 0.46), Vector3(dx, 0.015, 0), metal.darkened(0.15), true)
	put.call(Vector3(0.6, 0.2, 0.015), Vector3(0, 0.62, -0.2), metal)
	put.call(Vector3(0.56, 0.025, 0.025), Vector3(0, 0.16, -0.17), metal)
	_shape(body, Vector3(0.66, 0.76, 0.48), o + Vector3(0, 0.38, 0), r)
	# 高三的桌子：左前角一摞书，桌边挂着书包，偶尔一个水杯
	var y := 0.75
	for i in rng.randi_range(2, 7):
		var bh := rng.randf_range(0.016, 0.04)
		put.call(Vector3(rng.randf_range(0.17, 0.2), bh, rng.randf_range(0.24, 0.27)), Vector3(-0.21, y + bh / 2, -0.08), BOOKS[rng.randi() % BOOKS.size()], false, rng.randf_range(-0.12, 0.12))
		y += bh
	if rng.randf() < 0.6:
		put.call(Vector3(0.21, 0.006, 0.29), Vector3(0.08, 0.753, 0.06), Color("#fbfaf5"), false, rng.randf_range(-0.2, 0.2))
	if rng.randf() < 0.35:
		put.call(Vector3(0.06, 0.19, 0.06), Vector3(0.26, 0.845, -0.16), [Color("#9ccbd6"), Color("#e7b7b0"), Color("#d9dde2")][rng.randi() % 3], true)
	if rng.randf() < 0.7:
		var bag: Color = BAGS[rng.randi() % BAGS.size()]
		put.call(Vector3(0.12, 0.36, 0.28), Vector3(0.38, 0.42, 0), bag, true)
		put.call(Vector3(0.05, 0.18, 0.22), Vector3(0.45, 0.36, 0), bag.lightened(0.12), true)
	if chair:
		var c := Vector3(0, 0, 0.45)
		put.call(Vector3(0.4, 0.025, 0.38), c + Vector3(0, 0.44, 0), wood, true)
		put.call(Vector3(0.38, 0.2, 0.025), c + Vector3(0, 0.74, 0.19), wood, true)
		for dx in [-0.18, 0.18]:
			put.call(Vector3(0.028, 0.44, 0.028), c + Vector3(dx, 0.22, -0.15), metal)
			put.call(Vector3(0.028, 0.84, 0.028), c + Vector3(dx, 0.42, 0.175), metal)
			put.call(Vector3(0.03, 0.025, 0.38), c + Vector3(dx, 0.02, 0.01), metal)
		_shape(body, Vector3(0.42, 0.86, 0.42), o + basis * c + Vector3(0, 0.43, 0), r)


# 挂在墙上、天花板上的小东西，只是好看。d：fan 吊扇 / clock 挂钟 / paper 贴的纸 / plant 盆栽 / chalk 粉笔盒和板擦 / cupboard 柜门
static func _decor(b: Batch, root: Node3D, font: Font, p: Dictionary) -> void:
	var at := Vector3(p.x, p.get("y", 0.0), p.z)
	var basis := Basis(Vector3.UP, deg_to_rad(p.get("r", 0.0)))
	var put := func(sz: Vector3, d: Vector3, c: Color, bevel := false, tilt := 0.0) -> void:
		b.box_x(sz, Transform3D(basis * Basis(Vector3.BACK, tilt), at + basis * d), c, bevel)
	match p.d:
		"fan":
			put.call(Vector3(0.03, 0.34, 0.03), Vector3(0, 0.22, 0), Color("#e6e9ec"))
			put.call(Vector3(0.2, 0.1, 0.2), Vector3.ZERO, Color("#eef0f2"), true)
			for i in 3:
				var turn := Basis(Vector3.UP, TAU * i / 3 + 0.4)
				b.box_x(Vector3(0.52, 0.012, 0.12), Transform3D(turn * Basis(Vector3.RIGHT, 0.2), at + turn * Vector3(0.36, 0, 0)), Color("#e3e7ea"), false)
		"clock":
			var disc := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.17
			cm.bottom_radius = 0.17
			cm.height = 0.04
			disc.mesh = cm
			disc.transform = Transform3D(basis * Basis(Vector3.RIGHT, PI / 2), at)
			disc.material_override = Toon.solid(Color("#2f3a55"), false)
			root.add_child(disc)
			var dial := disc.duplicate()
			dial.scale = Vector3(0.88, 1.1, 0.88)
			dial.material_override = Toon.solid(Color("#fbfaf6"), false)
			root.add_child(dial)
			put.call(Vector3(0.014, 0.09, 0.01), Vector3(-0.02, 0.03, 0.03), Color("#2f3a55"), false, 0.7)
			put.call(Vector3(0.01, 0.12, 0.01), Vector3(0.03, 0.05, 0.03), Color("#2f3a55"), false, -0.5)
		"paper":
			# 一张纸：标题 + 几行字的样子
			var w: float = p.w
			var h: float = p.h
			put.call(Vector3(w, h, 0.008), Vector3.ZERO, p.c, false, p.get("tilt", 0.0))
			if p.has("text"):
				var l := _sign(font, p.text, 48, Color("#2f3a55"))
				l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
				l.outline_size = 0
				l.pixel_size = 0.0016
				l.transform = Transform3D(basis, at + basis * Vector3(0, h / 2 - 0.07, 0.008))
				root.add_child(l)
			for i in int((h - 0.2) / 0.05):
				put.call(Vector3(w * (0.75 if i % 3 else 0.55), 0.01, 0.002), Vector3(-w * (0.02 if i % 3 else 0.12), h / 2 - 0.16 - i * 0.05, 0.005), Color("#a9b1c2"))
		"plant":
			put.call(Vector3(0.16, 0.14, 0.16), Vector3(0, 0.07, 0), Color("#e8e2d6"), true)
			for i in 9:
				var lean := Basis(Vector3.UP, TAU * i / 9) * Basis(Vector3.RIGHT, 0.25 + 0.12 * (i % 3))
				b.box_x(Vector3(0.05, 0.24, 0.008), Transform3D(lean, at + Vector3(0, 0.14, 0) + lean * Vector3(0, 0.12, 0)), Color("#6fa06a").lightened(0.06 * (i % 3)), false)
		"chalk":
			put.call(Vector3(0.16, 0.05, 0.08), Vector3.ZERO, Color("#f3efe4"), true)
			put.call(Vector3(0.15, 0.04, 0.06), Vector3(0.35, 0, 0), Color("#39445f"), true)
			put.call(Vector3(0.07, 0.012, 0.012), Vector3(-0.2, -0.015, 0.02), Color("#ffffff"))
		"cupboard":
			# 矮柜的一排门
			var n: int = p.n
			for i in n:
				var x: float = (i - (n - 1) / 2.0) * p.w / n
				put.call(Vector3(p.w / n - 0.03, p.h, 0.015), Vector3(x, 0, 0), p.c, true)
				put.call(Vector3(0.015, 0.1, 0.02), Vector3(x + p.w / n * 0.35, 0, 0.012), Color("#8794a5"))
		_:
			var r := RandomNumberGenerator.new()
			r.seed = hash(Vector2(p.x, p.z))   # 每次搭出来都一样（观众坐哪几个座位）
			Scenery.decor(b, root, p, r)


static func _shelf(b: Batch, body: StaticBody3D, p: Dictionary, rng: RandomNumberGenerator) -> void:
	var w: float = p.w
	var h: float = p.h
	var d: float = p.get("d", 0.4)
	var two: bool = p.get("two", false)
	var r: float = deg_to_rad(p.get("r", 0.0))
	var basis := Basis(Vector3.UP, r)
	var o := Vector3(p.x, 0, p.z)
	var wood: Color = p.get("c", Color("#b88f62"))
	b.box_x(Vector3(w, h, d), Transform3D(basis, o + Vector3(0, h / 2, 0)), wood)
	_shape(body, Vector3(w, h, d), o + Vector3(0, h / 2, 0), r)
	var colors := Scenery.GOODS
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
	b.box_x(Vector3(w, 0.04, d), Transform3D(basis, o + Vector3(0, h - 0.02, 0)), c)
	b.box_x(Vector3(w - 0.16, 0.06, 0.03), Transform3D(basis, o + Vector3(0, h - 0.07, 0)), Color("#8b949e"), false)
	for dx in [-w / 2 + 0.08, w / 2 - 0.08]:
		for dz in [-d / 2 + 0.08, d / 2 - 0.08]:
			b.box_x(Vector3(0.05, h - 0.05, 0.05), Transform3D(basis, o + basis * Vector3(dx, (h - 0.05) / 2, dz)), Color("#8b949e"))
	_shape(body, Vector3(w, h, d), o + Vector3(0, h / 2, 0), r)


static func _bench(b: Batch, body: StaticBody3D, x: float, z: float, w: float, r: float, c: Color) -> void:
	var basis := Basis(Vector3.UP, r)
	var o := Vector3(x, 0, z)
	b.box_x(Vector3(w, 0.05, 0.34), Transform3D(basis, o + Vector3(0, 0.43, 0)), c)
	for dx in [-w / 2 + 0.15, w / 2 - 0.15]:
		b.box_x(Vector3(0.06, 0.4, 0.28), Transform3D(basis, o + basis * Vector3(dx, 0.2, 0)), Color("#5a5f6a"), false)
	_shape(body, Vector3(w, 0.46, 0.36), o + Vector3(0, 0.23, 0), r)


static func _door(b: Batch, root: Node3D, font: Font, p: Dictionary, size: Vector2) -> void:
	# 门板贴在墙上（不挖洞），门框 + 门上小窗 + 门牌。y：门槛多高（舞台侧台上的门）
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
	pos.y = p.get("y", 0.0)
	var basis := Basis(Vector3.UP, yaw)
	var frame := Color("#aeb6bd")
	var put := func(sz: Vector3, at_: Vector3, c: Color, bevel := true) -> void:
		b.box_x(sz, Transform3D(basis, pos + basis * at_), c, bevel)
	put.call(Vector3(1.0, 2.1, 0.06), Vector3(0, 1.05, 0.04), p.get("c", Color("#d2ab7c")))
	put.call(Vector3(0.26, 1.0, 0.02), Vector3(0.2, 1.42, 0.066), Color("#8f9aa3"), false)
	put.call(Vector3(0.2, 0.94, 0.02), Vector3(0.2, 1.42, 0.072), Color("#d3e4ec"), false)
	put.call(Vector3(0.98, 0.2, 0.01), Vector3(0, 0.12, 0.072), Color("#c3cad0"), false)
	put.call(Vector3(0.04, 0.34, 0.04), Vector3(-0.38, 1.05, 0.1), Color("#6f7983"))
	for dx in [-0.55, 0.55]:
		put.call(Vector3(0.08, 2.18, 0.1), Vector3(dx, 1.09, 0.05), frame)
	put.call(Vector3(1.18, 0.08, 0.1), Vector3(0, 2.18, 0.05), frame)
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
	if p.get("clear", false):
		# 落地玻璃：看得见外面真的街（商场），玻璃只淡淡地带一点蓝
		b.add_clear(Vector3(w, h, 0.02), Transform3D(basis, pos + basis * Vector3(0, h / 2, -0.1)))
	else:
		b.add_glass(Vector3(w, h, 0.02), Transform3D(basis, pos + basis * Vector3(0, h / 2, -0.14)))
	# 推拉窗：外框嵌在墙洞里，两扇错开一点
	var frame := Color("#f4f6f8")
	var put := func(sz: Vector3, at_: Vector3, c: Color, bevel := false) -> void:
		b.box_x(sz, Transform3D(basis, pos + basis * at_), c, bevel)
	for dy in [0.025, h - 0.025]:
		put.call(Vector3(w, 0.05, 0.1), Vector3(0, dy, -0.08), frame)
	for dx in [-w / 2 + 0.025, w / 2 - 0.025]:
		put.call(Vector3(0.05, h, 0.1), Vector3(dx, h / 2, -0.08), frame)
	var n := maxi(2, int(round(w / 1.1)))
	for i in range(1, n):
		put.call(Vector3(0.055, h, 0.05), Vector3(-w / 2 + i * w / n, h / 2, -0.07 - 0.02 * (i % 2)), frame)
	put.call(Vector3(w + 0.14, 0.04, 0.2), Vector3(0, -0.01, 0.05), Color("#eceae4"), true)
	if p.has("curtain"):
		var cc: Color = p.curtain
		put.call(Vector3(w + 0.5, 0.025, 0.025), Vector3(0, h + 0.12, 0.1), Color("#c8ced6"))
		for side in [-1.0, 1.0]:
			for i in 6:
				# 一道道褶子：薄片左右折着摆
				var fold := basis * Basis(Vector3.UP, 0.75 if i % 2 else -0.75)
				var at_ := Vector3(side * (w / 2 + 0.16 - i * 0.055), h / 2 - 0.02, 0.1)
				b.box_x(Vector3(0.078, h + 0.26, 0.008), Transform3D(fold, pos + basis * at_), cc if i % 2 else cc.darkened(0.06), false)


static func _shop(b: Batch, body: StaticBody3D, root: Node3D, font: Font, p: Dictionary, rng: RandomNumberGenerator) -> void:
	var x: float = p.x
	var w: float = p.w
	var c: Color = p.c
	# 白色的大框、一条发光招牌，里面是亮着的店
	b.box(Vector3(w, 3.5, 0.2), Vector3(x, 1.75, 0.1), Color("#e9e7e3"))
	for s in [-1, 1]:
		b.box(Vector3(0.3, 3.5, 0.45), Vector3(x + s * (w / 2 - 0.15), 1.75, 0.22), Color("#f7f6f3"))
	b.box(Vector3(w, 0.72, 0.5), Vector3(x, 3.2, 0.25), c)
	b.box(Vector3(w, 0.05, 0.54), Vector3(x, 2.82, 0.27), Color("#fffaf0"), false, 0.9, false)
	Scenery.storefront(b, Transform3D(Basis(), Vector3(x, 0, 0.2)), w - 0.6, 2.8, p.kind, Color("#59606b"), rng)
	var t := _sign(font, p.text, 110, Color("#ffffff"))
	t.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	t.outline_size = 0
	t.position = Vector3(x, 3.2, 0.52)
	root.add_child(t)
	if p.kind == "claw":
		for i in 4:
			Scenery.decor(b, root, {"d": "claw", "x": x + (i - 1.5) * 1.15, "z": 0.66, "c": [Color("#e7a3b4"), Color("#8fc0c9"), Color("#f0cf86"), Color("#b7a5d1")][i]}, rng)
	else:
		# 柜台：木头面板 + 白台面
		b.box(Vector3(w * 0.5, 0.9, 0.45), Vector3(x - 0.4, 0.45, 0.78), c.lightened(0.25))
		b.box(Vector3(w * 0.5 + 0.1, 0.05, 0.55), Vector3(x - 0.4, 0.925, 0.78), Color("#fbfaf7"))
	_shape(body, Vector3(w, 1.2, 1.0), Vector3(x, 0.6, 0.5))


static func _building(b: Batch, walls: StaticBody3D, root: Node3D, font: Font, p: Dictionary, size: Vector2, rng: RandomNumberGenerator) -> void:
	var x: float = p.x
	var z: float = p.z
	var w: float = p.w
	var d: float = p.d
	var h: float = p.h
	var y0: float = p.get("y", 0.0)
	var c: Color = p.c
	b.box(Vector3(w, h, d), Vector3(x, y0 + h / 2, z), c, false)
	# 女儿墙和楼顶的水箱、机房
	b.box(Vector3(w + 0.2, 0.5, d + 0.2), Vector3(x, y0 + h + 0.15, z), c.lightened(0.3), false)
	b.box(Vector3(w * 0.22, 1.6, d * 0.3), Vector3(x + w * 0.2, y0 + h + 1.0, z), c.darkened(0.08), false)
	if y0 > -1:
		_shape(walls, Vector3(w, h, d), Vector3(x, h / 2, z))
	if p.has("text"):
		# 便利店：整面玻璃、货架、三色招牌
		var front := Transform3D(Basis() if z < size.y / 2 else Basis(Vector3.UP, PI), Vector3(x, 0, z + d / 2 if z < size.y / 2 else z - d / 2))
		Scenery.storefront(b, front, w - 0.5, 2.6, "goods", Color("#e9ecec"), rng)
		for i in 3:
			b.box_x(Vector3(w, [0.5, 0.14, 0.14][i], 0.22), front * Transform3D(Basis(), Vector3(0, [3.28, 2.96, 2.82][i], 0.11)), [p.sign, Color("#ffffff"), Color("#e8934a")][i], false, 0.3)
		var t := _sign(font, p.text, 120, Color("#ffffff"))
		t.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		t.outline_size = 0
		t.transform = front * Transform3D(Basis(), Vector3(0, 3.28, 0.23))
		root.add_child(t)
		return
	# 朝着场地的几面才有窗。远处的楼只画玻璃，不画窗框
	var down := y0 < -1
	var near := Vector2(x, z).distance_to(size / 2) < 40
	var mid := size / 2
	for f: Array in [[Vector3(0, 0, 1), d, w, mid.y > z + d / 2], [Vector3(0, 0, -1), d, w, mid.y < z - d / 2], [Vector3(1, 0, 0), w, d, down and mid.x > x + w / 2], [Vector3(-1, 0, 0), w, d, down and mid.x < x - w / 2]]:
		if f[3]:
			var n: Vector3 = f[0]
			var xf := Transform3D(Basis(Vector3.UP, atan2(n.x, n.z)), Vector3(x, y0, z) + n * f[1] / 2)
			Scenery.facade(b, xf, f[2], h, c, p.get("ground", "window"), near, rng)


static func _fence(b: Batch, body: StaticBody3D, p: Dictionary) -> void:
	var a: Vector2 = p.a
	var e: Vector2 = p.b
	var h: float = p.h
	var len := a.distance_to(e)
	var yaw := atan2(e.x - a.x, e.y - a.y)
	var basis := Basis(Vector3.UP, yaw)
	var mid := Vector3((a.x + e.x) / 2, 0, (a.y + e.y) / 2)
	var col: Color = p.get("c", Color("#a9b3bb"))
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


static func _hoop(b: Batch, body: StaticBody3D, sight: StaticBody3D, x: float, z: float, r: float) -> void:
	var basis := Basis(Vector3.UP, r)
	var o := Vector3(x, 0, z)
	b.box(Vector3(0.14, 3.3, 0.14), o + Vector3(0, 1.65, 0), Color("#d4d8de"))
	b.box_x(Vector3(0.1, 0.1, 0.9), Transform3D(basis, o + basis * Vector3(0, 3.1, 0.45)), Color("#d4d8de"))
	b.box_x(Vector3(1.8, 1.05, 0.05), Transform3D(basis, o + basis * Vector3(0, 3.35, 0.9)), Color("#f6f6f4"))
	b.box_x(Vector3(0.6, 0.45, 0.06), Transform3D(basis, o + basis * Vector3(0, 3.15, 0.92)), Color("#e05a3a"))
	b.box_x(Vector3(0.48, 0.03, 0.48), Transform3D(basis, o + basis * Vector3(0, 3.05, 1.18)), Color("#e05a3a"), false)
	for i in 4:
		for k in 5:
			var at := Vector3(-0.2 + k * 0.1, 2.82, -0.22).rotated(Vector3.UP, i * PI / 2) + Vector3(0, 0, 1.18)
			b.box_x(Vector3(0.012, 0.42, 0.012), Transform3D(basis, o + basis * at), Color("#f4f4f0"), false)
	_shape(body, Vector3(0.3, 3, 0.3), o + Vector3(0, 1.5, 0))
	_shape(sight, Vector3(1.8, 1.05, 0.3), o + basis * Vector3(0, 3.35, 0.9), r, false)   # 篮板：镜头别钻进去


# ---------------------------------------------------------------- 地板花纹
# cut：地板上挖掉的一块（楼梯井），不写就是整块
# 礼堂的一排座椅：人朝北坐（r 转了就跟着转）。w 一排多长，n 几个座位，c 椅面颜色。整排一个碰撞盒，每个座位能坐
static func _seats(b: Batch, body: StaticBody3D, p: Dictionary) -> void:
	var n: int = p.n
	var w: float = p.w
	var yaw: float = deg_to_rad(p.get("r", 0.0))
	var basis := Basis(Vector3.UP, yaw)
	var o := Vector3(p.x, 0, p.z)
	var c: Color = p.get("c", Color("#b0413e"))
	var frame := Color("#5d626b")
	var put := func(sz: Vector3, at: Vector3, col: Color, tilt := 0.0) -> void:
		b.box_x(sz, Transform3D(basis * Basis(Vector3.RIGHT, tilt), o + basis * at), col, true)
	var step := w / n
	for i in n:
		var x := -w / 2 + (i + 0.5) * step
		put.call(Vector3(step - 0.08, 0.09, 0.42), Vector3(x, 0.44, -0.02), c)                 # 椅面
		put.call(Vector3(step - 0.08, 0.52, 0.07), Vector3(x, 0.74, 0.2), c, -0.18)            # 靠背，往后仰一点
		put.call(Vector3(step - 0.04, 0.6, 0.03), Vector3(x, 0.7, 0.25), frame, -0.18)         # 靠背后面的壳
		put.call(Vector3(0.05, 0.42, 0.36), Vector3(x - step / 2, 0.21, 0.02), frame)          # 两个座位中间的腿
		put.call(Vector3(0.06, 0.05, 0.4), Vector3(x - step / 2, 0.62, 0.0), frame)            # 扶手
	put.call(Vector3(0.05, 0.42, 0.36), Vector3(w / 2, 0.21, 0.02), frame)
	put.call(Vector3(0.06, 0.05, 0.4), Vector3(w / 2, 0.62, 0.0), frame)
	_shape(body, Vector3(w, 0.95, 0.56) if posmod(int(p.get("r", 0)), 180) == 0 else Vector3(0.56, 0.95, w), o + basis * Vector3(0, 0.475, 0.04))


# 座椅那一排上每个座位
static func seats_in_row(p: Dictionary) -> Array:
	var out := []
	var basis := Basis(Vector3.UP, deg_to_rad(p.get("r", 0.0)))
	var step: float = p.w / p.n
	for i in p.n:
		var c := Vector3(p.x, 0, p.z) + basis * Vector3(-p.w / 2 + (i + 0.5) * step, 0, 0)
		out.append({"rect": Rect2(c.x - 0.2, c.z - 0.2, 0.4, 0.4), "yaws": [deg_to_rad(p.get("r", 0.0)) + PI]})
	return out


# 一段台阶：从 (x, y, z) 开始往 r 的方向（0 = 往南）一级一级往上，n 级，每级高 rise、深 run，宽 w。
# fill：每级都实心到底（舞台的台阶、楼梯井里往下的那段）；不写就是悬空的梯段板。rail：l / r / lr 哪边有扶手
static func _steps(b: Batch, body: StaticBody3D, p: Dictionary) -> void:
	var basis := Basis(Vector3.UP, deg_to_rad(p.get("r", 0.0)))
	var o := Vector3(p.x, p.get("y", 0.0), p.z)
	var n: int = p.n
	var rise: float = p.rise
	var run: float = p.run
	var w: float = p.w
	var c: Color = p.get("c", Color("#d9d4ca"))
	var edge := c.darkened(0.18)
	var fill: bool = p.get("fill", false)
	for i in n:
		var top := (i + 1) * rise
		var h := top if fill else rise + 0.22
		b.box_x(Vector3(w, h, run), Transform3D(basis, o + basis * Vector3(0, top - h / 2, (i + 0.5) * run)), c, false)
		b.box_x(Vector3(w, 0.02, 0.05), Transform3D(basis, o + basis * Vector3(0, top + 0.005, i * run + 0.04)), edge, false)   # 防滑条
	var rail: String = p.get("rail", "")
	var slope := atan2(rise, run)
	var length := sqrt(pow(n * rise, 2) + pow(n * run, 2))
	for side in [["l", -1.0], ["r", 1.0]]:
		if side[0] not in rail:
			continue
		var sx: float = side[1] * (w / 2 - 0.05)
		var mid := Vector3(sx, n * rise / 2 + 0.92, n * run / 2)
		b.box_x(Vector3(0.06, 0.05, length), Transform3D(basis * Basis(Vector3.RIGHT, -slope), o + basis * mid), Color("#8a6444"), true)
		for k in range(0, n + 1, 2):
			var at := Vector3(sx, k * rise + 0.46, k * run + (0.0 if k < n else -0.1))
			b.box_x(Vector3(0.025, 0.92, 0.025), Transform3D(basis, o + basis * at), Color("#c3c9cf"), false)
	if fill and p.get("solid", true) and o.y > -0.5:
		var fp := Places.footprint(p, Vector2.ZERO)
		_shape(body, Vector3(fp.size.x, o.y + n * rise, fp.size.y), Vector3(fp.get_center().x, (o.y + n * rise) / 2, fp.get_center().y))


# 远处楼上一扇能开关灯的窗（听雨家）：w h 窗的大小，curtain 窗帘颜色（拉着一半）。朝南（r 转）。剧本 > 灯 亮
static func _lit_window(b: Batch, root: Node3D, p: Dictionary) -> void:
	var basis := Basis(Vector3.UP, deg_to_rad(p.get("r", 0.0)))
	var o := Vector3(p.x, p.y, p.z)
	var w: float = p.w
	var h: float = p.h
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w, h, 0.04)
	mi.mesh = bm
	mi.transform = Transform3D(basis, o)
	var off := Toon.solid(Color("#3d4a5c"), false)
	mi.material_override = off
	root.add_child(mi)
	var cc: Color = p.get("curtain", Color("#6f9f6a"))
	for i in 5:
		var fold := Basis(Vector3.UP, 0.6 if i % 2 else -0.6)
		b.box_x(Vector3(0.12, h - 0.08, 0.01), Transform3D(basis * fold, o + basis * Vector3(-w / 2 + 0.08 + i * 0.1, 0, 0.05)), cc if i % 2 else cc.darkened(0.1), false)
	for dy in [-h / 2, h / 2]:
		b.box_x(Vector3(w + 0.1, 0.06, 0.1), Transform3D(basis, o + basis * Vector3(0, dy, 0.03)), Color("#f0ece4"), false)
	# 灯亮了才看得见的人影：窗帘没遮住的右半边，贴着玻璃两个深色的半身人影（远处的窗不用真的打光）
	var figures := Node3D.new()
	figures.visible = false
	root.add_child(figures)
	var shade := Toon.solid(Color("#5a4a44"), false)
	for f in [[0.18, 1.0], [0.5, 0.9]]:   # [离窗中间多远, 个子]
		var k: float = f[1]
		for part in [[Vector3(0.3, 0.55, 0.01), -h / 2 + 0.275 * k], [Vector3(0.17, 0.2, 0.01), -h / 2 + (0.55 + 0.12) * k]]:
			var body := MeshInstance3D.new()
			var bb := BoxMesh.new()
			bb.size = part[0] * Vector3(k, k, 1)
			body.mesh = bb
			body.material_override = shade
			body.transform = Transform3D(basis, o + basis * Vector3(f[0], part[1], 0.03))
			figures.add_child(body)
	root.set_meta("switch", {"mesh": mi, "off": off, "on": Toon.solid(Color("#ffe2a8"), false, 1.0), "light": figures})


# 纸板灯塔（高三二班晚会的道具）：红白条纹，上面一圈平台、灯室、尖顶，塔尖有点歪。
# stage：half = 做了一半（只有下面两截，旁边堆着纸板和胶带），不写就是做好了的。灯默认不亮（> 灯 亮）
static func _lighthouse(b: Batch, root: Node3D, p: Dictionary) -> void:
	var s: float = p.get("s", 1.0)
	var o := Vector3(p.x, p.get("y", 0.0), p.z)
	var red := Color("#d2473f") if not p.get("faded", false) else Color("#dd918b")   # faded：海边那座老灯塔，红的褪成了粉
	var white := Color("#f3eee4")
	var bands := 5 if p.get("stage", "") != "half" else 2
	var cyl := func(at: Vector3, r0: float, r1: float, h: float, c: Color, glow := 0.0) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.bottom_radius = r0 * s
		cm.top_radius = r1 * s
		cm.height = h * s
		cm.radial_segments = 10
		mi.mesh = cm
		mi.position = o + at * s
		mi.material_override = Toon.solid(c, true, glow)
		root.add_child(mi)
		return mi
	for i in bands:
		var r0 := 0.46 - i * 0.035
		cyl.call(Vector3(0, 0.2 + i * 0.4, 0), r0, r0 - 0.035, 0.4, red if i % 2 == 0 else white)
	if bands < 5:
		# 还没装上去的几截：压扁的纸板、一卷胶带、两罐颜料
		var put := func(sz: Vector3, at: Vector3, yaw: float, tilt: float, c: Color) -> void:
			b.box_x(sz * s, Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, tilt), o + at * s), c, false)
		put.call(Vector3(1.1, 0.02, 0.7), Vector3(0.9, 0.01, 0.3), 0.3, 0.0, Color("#cdb08a"))
		put.call(Vector3(0.9, 0.02, 0.6), Vector3(0.85, 0.03, 0.25), 0.7, 0.0, Color("#d8bd95"))
		put.call(Vector3(0.02, 0.8, 0.6), Vector3(-0.62, 0.4, 0.2), 0.2, 0.25, Color("#cdb08a"))
		cyl.call(Vector3(-0.3, 0.12, 0.6), 0.1, 0.1, 0.24, Color("#c94a3f"))
		cyl.call(Vector3(-0.08, 0.12, 0.66), 0.1, 0.1, 0.24, Color("#f2efe8"))
		cyl.call(Vector3(0.55, 0.03, -0.5), 0.07, 0.07, 0.05, Color("#e8d9a8"))
		return
	cyl.call(Vector3(0, 2.04, 0), 0.38, 0.38, 0.06, Color("#3a3f4a"))              # 平台
	for k in 8:
		var a := TAU * k / 8
		b.box_x(Vector3(0.02, 0.2, 0.02) * s, Transform3D(Basis(), o + Vector3(sin(a) * 0.35, 2.17, cos(a) * 0.35) * s), Color("#3a3f4a"), false)
	var lamp: MeshInstance3D = cyl.call(Vector3(0, 2.25, 0), 0.2, 0.2, 0.36, Color("#fff3c4"))
	var roof: MeshInstance3D = cyl.call(Vector3(0, 2.58, 0), 0.27, 0.02, 0.32, red)
	roof.rotation.z = 0.14   # 歪的
	var light := OmniLight3D.new()
	light.light_color = Color("#fff2cc")
	light.light_energy = 0.25   # 只是一盏自行车灯：再亮，站在灯塔旁边的人脸就白成一片了
	light.omni_range = 7.0
	light.position = o + Vector3(0, 2.3, 0) * s
	light.visible = false
	root.add_child(light)
	root.set_meta("switch", {"mesh": lamp, "off": lamp.material_override, "on": Toon.solid(Color("#fffbe8"), false, 1.0), "light": light})


static func _floor(root: Node3D, size: Vector2, color: Color, kind: String, cut := Rect2()) -> void:
	var rects: Array[Rect2] = [Rect2(Vector2.ZERO, size)]
	if cut.has_area():
		var c := cut.intersection(rects[0])
		rects = [Rect2(0, 0, size.x, c.position.y), Rect2(0, c.end.y, size.x, size.y - c.end.y),
			Rect2(0, c.position.y, c.position.x, c.size.y), Rect2(c.end.x, c.position.y, size.x - c.end.x, c.size.y)]
	var tile: float = {"wood": 2.0, "tile": 1.2, "marble": 2.0, "grass": 4.0, "concrete": 2.0, "paving": 1.0, "terrazzo": 1.6, "carpet": 3.0, "sand": 3.0}.get(kind, 1.0)
	for r in rects:
		if r.size.x < 0.01 or r.size.y < 0.01:
			continue
		var mi := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = r.size
		mi.mesh = pm
		mi.position = Vector3(r.get_center().x, 0, r.get_center().y)
		var m: ShaderMaterial = Toon.solid(color, false).duplicate()
		m.set_shader_parameter("tex", _pattern(kind))
		m.set_shader_parameter("use_tex", true)
		m.set_shader_parameter("uv_scale", r.size / tile)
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
				"terrazzo":
					# 水磨石：浅底子上撒一点点深浅小石子，大块分格
					v = 0.86 if (x % 128 < 1 or y % 128 < 1) else 0.97 - (rng.randf_range(0.05, 0.16) if rng.randf() < 0.07 else 0.0)
				"marble":
					v = 0.82 if (x % 128 < 2 or y % 128 < 2) else 0.98 - 0.04 * sin((x + y * 0.7) * 0.08)
				"concrete":
					v = 0.8 if (x % 128 < 2 or y % 128 < 2) else 0.95 + rng.randf_range(-0.03, 0.03)
				"paving":
					var row := y / 32
					v = 0.78 if (y % 32 < 2 or (x + (row % 2) * 32) % 64 < 2) else 0.96
				"grass":
					v = 0.92 + rng.randf_range(-0.06, 0.06)
				"carpet":
					v = 0.9 + rng.randf_range(-0.03, 0.03) - (0.05 if (x / 8 + y / 8) % 2 == 0 else 0.0)
				"sand":
					v = 0.93 + rng.randf_range(-0.05, 0.05) + 0.03 * sin(x * 0.2 + y * 0.05)
			img.set_pixel(x, y, Color(v, v, v))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_patterns[kind] = tex
	return tex


# ---------------------------------------------------------------- 小工具
static func _ensure_materials() -> void:
	if glass == null:
		glass = ShaderMaterial.new()
		glass.shader = WINDOW
		panes = ShaderMaterial.new()
		panes.shader = PANE


static func _model(path: String) -> Node3D:
	var kenney := path.begins_with("kenney/")
	if not _models.has(path):
		_models[path] = load(("res://assets/models/%s.glb" if kenney else "res://assets/models/kaykit/%s.gltf") % path)
	var node: Node3D = _models[path].instantiate()
	if not kenney:
		return node
	# Kenney 家具的原点在一个角上：包一层，让底面中心对准原点，摆放和转向都按中心算
	var a := _aabb_of(node)
	node.position = -Vector3(a.get_center().x, a.position.y, a.get_center().z)
	var pivot := Node3D.new()
	pivot.add_child(node)
	return pivot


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


# floor：形状最矮 0.3 米、底不低于地面（挡人的东西都从地上长起来）；挡视线的东西可以悬在半空
static func _shape(body: StaticBody3D, size: Vector3, center: Vector3, yaw := 0.0, floor := true) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(size.x, 0.05), maxf(size.y, 0.3 if floor else 0.02), maxf(size.z, 0.05))
	cs.shape = box
	cs.position = Vector3(center.x, maxf(center.y, box.size.y / 2) if floor else center.y, center.z)
	cs.rotation.y = yaw
	body.add_child(cs)


# 黑板上的粉笔字：左上角日期，右边高考倒计时（6 月 7 日高考，第 1 天是 6 月 2 日），
# 彩排夜（第 13 天晚上，小满生日）中间写"班长 生日快乐"。front：黑板正面底边中点
static func _chalk(root: Node3D, font: Font, left: int, slot: int, front: Vector3, size: Vector3) -> void:
	var lines := [
		["%s %s" % [Cast.date_text(left), Cast.WEEK[(30 - left) % 7]], 34, Vector2(-size.x / 2 + 0.55, size.y - 0.16), Color("#f4f1e6")],
		["距高考", 36, Vector2(size.x / 2 - 0.62, size.y - 0.2), Color("#f4f1e6")],
		[str(left + 4), 96, Vector2(size.x / 2 - 0.62, size.y - 0.5), Color("#f2dc8a")],
		["天", 36, Vector2(size.x / 2 - 0.62, size.y - 0.8), Color("#f4f1e6")],
	]
	if left == 13 and slot == 2:
		lines.append(["班长 生日快乐！", 84, Vector2(-0.25, size.y * 0.5), Color("#f0b8c4")])
	for l in lines:
		var t := _sign(font, l[0], l[1], l[3])
		t.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		t.outline_size = 0
		t.position = front + Vector3(l[2].x, l[2].y, 0)
		root.add_child(t)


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


# 把很多方块合成一个网格（顶点颜色）。分三类：普通（投影）、发光、不投影。
# bevel：棱边削掉一点，边缘会接到光，不像积木
class Batch:
	var groups := {}   # key -> SurfaceTool
	var glass_st: SurfaceTool
	var pane_st: SurfaceTool

	func _st(key: String) -> SurfaceTool:
		if not groups.has(key):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			groups[key] = st
		return groups[key]

	func box(size: Vector3, center: Vector3, color: Color, bevel := true, glow := 0.0, shadow := true) -> void:
		box_x(size, Transform3D(Basis(), center), color, bevel, glow, shadow)

	# 楼上的一块窗玻璃。lit：0～1，晚上亮不亮（存在顶点颜色的透明度里）
	func pane(size: Vector2, xf: Transform3D, color: Color, lit: float) -> void:
		if pane_st == null:
			pane_st = SurfaceTool.new()
			pane_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for uv: Vector2 in [Vector2(0, 0), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), Vector2(0, 1), Vector2(1, 1)]:
			pane_st.set_color(Color(color, lit))
			pane_st.set_uv(uv)
			pane_st.set_normal(xf.basis.z)
			pane_st.add_vertex(xf * Vector3((uv.x - 0.5) * size.x, (uv.y - 0.5) * size.y, 0))

	var clear_st: SurfaceTool

	func add_clear(size: Vector3, xf: Transform3D) -> void:
		if clear_st == null:
			clear_st = SurfaceTool.new()
			clear_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_add(clear_st, size, xf, Color.WHITE)

	func add_glass(size: Vector3, xf: Transform3D) -> void:
		if glass_st == null:
			glass_st = SurfaceTool.new()
			glass_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_add(glass_st, size, xf, Color.WHITE)

	func box_x(size: Vector3, xf: Transform3D, color: Color, bevel := true, glow := 0.0, shadow := true) -> void:
		var key := "n"
		if glow > 0:
			key = "g%.1f" % glow
		elif not shadow:
			key = "w"
		var cut := clampf(minf(size.x, minf(size.y, size.z)) * 0.3, 0.0, 0.015)
		if bevel and cut > 0.003:
			_add_bevel(_st(key), size, xf, color, cut)
		else:
			_add(_st(key), size, xf, color)

	# 削了棱的方块：6 个面 + 12 条斜边 + 8 个角
	static func _add_bevel(st: SurfaceTool, size: Vector3, xf: Transform3D, color: Color, c: float) -> void:
		var h := size / 2
		var quad := func(pts: Array, n: Vector3) -> void:
			# 让正面朝外（Godot 顺时针是正面）
			if (pts[1] - pts[0]).cross(pts[2] - pts[0]).dot(n) > 0:
				pts.reverse()
			var wn := (xf.basis * n).normalized()
			for i in ([0, 1, 2, 0, 2, 3] if pts.size() == 4 else [0, 1, 2]):
				st.set_color(color)
				st.set_normal(wn)
				st.add_vertex(xf * pts[i])
		for a in 3:
			var u := (a + 1) % 3
			var v := (a + 2) % 3
			for s: float in [-1.0, 1.0]:
				var n := Vector3.ZERO
				n[a] = s
				var pts := []
				for k in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
					var q := Vector3.ZERO
					q[a] = s * h[a]
					q[u] = k[0] * (h[u] - c)
					q[v] = k[1] * (h[v] - c)
					pts.append(q)
				quad.call(pts, n)
				for s2: float in [-1.0, 1.0]:
					# a 面和 u 面之间的斜边，沿着 v 走
					var e := []
					for k in [[0, -1], [0, 1], [1, 1], [1, -1]]:
						var q := Vector3.ZERO
						q[a] = s * (h[a] - (c if k[0] else 0.0))
						q[u] = s2 * (h[u] - (0.0 if k[0] else c))
						q[v] = k[1] * (h[v] - c)
						e.append(q)
					var en := Vector3.ZERO
					en[a] = s
					en[u] = s2
					quad.call(e, en.normalized())
		for sx: float in [-1.0, 1.0]:
			for sy: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					var sg := Vector3(sx, sy, sz)
					var pts := []
					for a in 3:
						var q := (h - Vector3.ONE * c) * sg
						q[a] = h[a] * sg[a]
						pts.append(q)
					quad.call(pts, sg.normalized())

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

	func build(root: Node3D, glass_mat: Material, pane_mat: Material) -> void:
		for key in groups:
			var st: SurfaceTool = groups[key]
			var mi := MeshInstance3D.new()
			mi.mesh = st.commit()
			var glow := 0.0
			if key.begins_with("g"):
				glow = float(key.substr(1))
			var m := Toon.vertex_color(glow)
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
		if clear_st:
			var cm := MeshInstance3D.new()
			cm.mesh = clear_st.commit()
			var clear := StandardMaterial3D.new()
			clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			clear.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			clear.albedo_color = Color(0.82, 0.92, 0.97, 0.12)
			cm.material_override = clear
			cm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(cm)
		if pane_st:
			var pm := MeshInstance3D.new()
			pm.mesh = pane_st.commit()
			pm.material_override = pane_mat
			pm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(pm)
