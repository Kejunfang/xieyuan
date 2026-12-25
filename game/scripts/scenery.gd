# 布景：楼面、店面、树和盆栽、家具、路边的小东西。都是用方块和叶片拼的，place_builder.gd 调用。
# 约定：xf 是"贴着墙面、正对外面"的坐标：x 向右，y 向上，z 朝外，原点在底边中间。
extends RefCounted

const Toon := preload("res://scripts/toon.gd")
const METAL := Color("#9aa4ae")
const DARK := Color("#454c58")
const WHITE := Color("#f4f4f0")
# 书、商品的颜色：饱和度压低，放在一起不吵
const GOODS := [Color("#d98b7a"), Color("#7fa3c7"), Color("#8fb59a"), Color("#e6c47c"), Color("#f2efe6"), Color("#b59cc0"), Color("#5c6f94"), Color("#e7b7b0"), Color("#86b9bd")]
const TEA := [Color("#d9b48c"), Color("#c99470"), Color("#ead2b0"), Color("#b8cf98"), Color("#e9b4b9")]   # 奶茶、红茶、椰奶、抹茶、草莓
const SIGNS := [Color("#4f7f8f"), Color("#c9705c"), Color("#d9a54a"), Color("#6f8f6a"), Color("#5c6f94")]

static var _crown: ArrayMesh


# ---------------------------------------------------------------- 楼
# 一面楼：每层的腰线、窗（玻璃、窗框、窗台）、空调外机。ground：底层是 window 窗 / shops 卷帘门和小店 / none 空着
static func facade(b, xf: Transform3D, w: float, h: float, c: Color, ground: String, detail: bool, rng: RandomNumberGenerator) -> void:
	var put := func(sz: Vector3, at: Vector3, col: Color) -> void:
		b.box_x(sz, xf * Transform3D(Basis(), at), col, false)
	var floors := int(h / 3.2)
	var cols := maxi(1, int(w / 2.6))
	for fl in floors:
		var y := fl * 3.2
		if detail and fl > 0:
			put.call(Vector3(w, 0.16, 0.12), Vector3(0, y + 0.1, 0.06), c.lightened(0.35))
		if fl == 0 and ground != "window":
			continue
		for i in cols:
			var x := -w / 2 + (i + 0.5) * w / cols
			b.pane(Vector2(1.5, 1.6), xf * Transform3D(Basis(), Vector3(x, y + 1.85, 0.03)), Color("#9dbccb"), rng.randf())
			if not detail:
				continue
			put.call(Vector3(1.7, 0.07, 0.18), Vector3(x, y + 1.02, 0.09), WHITE)
			put.call(Vector3(1.6, 0.06, 0.08), Vector3(x, y + 2.67, 0.04), WHITE)
			for dx in [-0.77, 0.0, 0.77]:
				put.call(Vector3(0.05, 1.6, 0.07), Vector3(x + dx, y + 1.85, 0.035), WHITE)
			if ground != "window" and rng.randf() < 0.4:
				var at := Vector3(x + 0.35, y + 0.62, 0.22)
				put.call(Vector3(0.78, 0.54, 0.32), at, Color("#e6e8e8"))
				put.call(Vector3(0.42, 0.42, 0.02), at + Vector3(-0.12, 0, 0.165), Color("#a9b0b6"))
	if ground != "shops":
		return
	var bays := maxi(1, int(w / 3.6))
	for i in bays:
		var bw := w / bays
		var x := -w / 2 + (i + 0.5) * bw
		var sc: Color = SIGNS[rng.randi() % SIGNS.size()]
		put.call(Vector3(bw - 0.3, 0.62, 0.16), Vector3(x, 2.86, 0.08), sc)
		put.call(Vector3(bw - 0.3, 0.05, 0.2), Vector3(x, 2.53, 0.1), WHITE)
		if i % 3 == 1:
			# 楼门：玻璃门、雨篷、两级台阶
			b.pane(Vector2(1.5, 2.3), xf * Transform3D(Basis(), Vector3(x, 1.25, 0.04)), Color("#9dbccb"), 0.9)
			for dx in [-0.78, 0.0, 0.78]:
				put.call(Vector3(0.06, 2.4, 0.1), Vector3(x + dx, 1.2, 0.05), DARK)
			put.call(Vector3(2.0, 0.1, 0.3), Vector3(x, 0.05, 0.15), Color("#c9c7c0"))
		else:
			# 拉下来的卷帘门
			put.call(Vector3(bw - 0.6, 2.45, 0.04), Vector3(x, 1.25, 0.03), Color("#cfd4d6"))
			for k in 12:
				put.call(Vector3(bw - 0.6, 0.025, 0.02), Vector3(x, 0.2 + k * 0.2, 0.06), Color("#aeb5b9"))


# 一面亮着灯的店面。kind：goods 货架 / books 书 / tea 奶茶 / claw 空的（机器另外摆）
static func storefront(b, xf: Transform3D, w: float, h: float, kind: String, frame: Color, rng: RandomNumberGenerator) -> void:
	var lit := func(sz: Vector3, at: Vector3, col: Color) -> void:
		b.box_x(sz, xf * Transform3D(Basis(), at), col, false, 0.3)
	var put := func(sz: Vector3, at: Vector3, col: Color) -> void:
		b.box_x(sz, xf * Transform3D(Basis(), at), col, false)
	lit.call(Vector3(w, h, 0.02), Vector3(0, h / 2, 0.01), Color("#efe8d8"))
	lit.call(Vector3(w, 0.1, 0.04), Vector3(0, h - 0.12, 0.04), Color("#ffffff"))
	if kind in ["goods", "books"]:
		var rows := int((h - 0.4) / 0.42)
		for row in rows:
			var y := 0.2 + row * 0.42
			lit.call(Vector3(w - 0.1, 0.03, 0.09), Vector3(0, y, 0.06), Color("#d9cfba") if kind == "books" else Color("#ffffff"))
			var x := -w / 2 + 0.1
			while x < w / 2 - 0.25:
				var bw := rng.randf_range(0.04, 0.08) if kind == "books" else rng.randf_range(0.09, 0.2)
				# 一样的商品会连着摆几个
				var col: Color = GOODS[rng.randi() % GOODS.size()]
				var bh := rng.randf_range(0.22, 0.34) if kind == "books" else rng.randf_range(0.14, 0.32)
				for n in (1 if kind == "books" else rng.randi_range(1, 3)):
					if absf(x) > 0.85 and x < w / 2 - 0.2:   # 中间是门，看进去是过道
						lit.call(Vector3(bw, bh, 0.06), Vector3(x + bw / 2, y + 0.015 + bh / 2, 0.06), col)
					x += bw + 0.012
	elif kind == "tea":
		for i in 4:
			lit.call(Vector3(w / 4 - 0.15, 0.7, 0.04), Vector3((i - 1.5) * w / 4, h - 0.65, 0.05), Color("#5a4536") if i % 2 else Color("#fbf6ea"))
			for k in 4:
				lit.call(Vector3(w / 4 - 0.5, 0.03, 0.01), Vector3((i - 1.5) * w / 4, h - 0.45 - k * 0.13, 0.08), Color("#d9b98c"))
		lit.call(Vector3(w - 0.2, 0.04, 0.12), Vector3(0, 1.2, 0.07), Color("#c9a77c"))
		# 一排做好的样品杯：一样高的杯子，颜色是茶的颜色，白盖子
		for i in int(w / 0.22):
			var cx := -w / 2 + 0.2 + i * 0.22
			lit.call(Vector3(0.1, 0.17, 0.08), Vector3(cx, 1.22 + 0.085, 0.08), TEA[rng.randi() % TEA.size()])
			lit.call(Vector3(0.11, 0.025, 0.09), Vector3(cx, 1.405, 0.08), Color("#fbfaf6"))
	# 玻璃的框
	var n := maxi(2, int(round(w / 1.5)))
	if n % 2 == 1:
		n += 1
	for i in n + 1:
		put.call(Vector3(0.06, h, 0.1), Vector3(-w / 2 + i * w / n, h / 2, 0.15), frame)
	put.call(Vector3(w + 0.06, 0.08, 0.12), Vector3(0, h, 0.15), frame)
	if kind != "tea":
		for s in [-1, 1]:
			put.call(Vector3(w / 2 - 0.8, 0.22, 0.1), Vector3(s * (w / 4 + 0.4), 0.11, 0.15), frame)
			put.call(Vector3(0.05, h, 0.1), Vector3(s * 0.8, h / 2, 0.15), frame)
			put.call(Vector3(0.03, 0.4, 0.04), Vector3(s * 0.08, 1.05, 0.21), METAL)


# ---------------------------------------------------------------- 树
# 树冠：里面几团深色，外面铺一层叶片。叶片的法线朝着球心外面，光影就是一整团的
static func crown() -> ArrayMesh:
	if _crown:
		return _crown
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var puffs := [[Vector3(0, 0.05, 0), 0.62], [Vector3(0.5, -0.12, 0.2), 0.44], [Vector3(-0.48, -0.08, -0.12), 0.46],
		[Vector3(0.08, 0.5, 0.02), 0.44], [Vector3(-0.14, -0.1, 0.5), 0.43], [Vector3(0.1, -0.08, -0.5), 0.43]]
	var low := Color("#3f6b46")
	var high := Color("#9cc46a")
	var tint := func(p: Vector3, d: Vector3) -> Color:
		return low.lerp(high, clampf(0.36 + d.y * 0.34 + p.y * 0.3 + rng.randf_range(-0.12, 0.12), 0, 1))
	var tri := func(pts: Array, cols: Array, norms: Array, out: Vector3) -> void:
		var order := [0, 1, 2]
		if (pts[1] - pts[0]).cross(pts[2] - pts[0]).dot(out) > 0:
			order = [0, 2, 1]
		for i in order:
			st.set_color(cols[i])
			st.set_normal(norms[i])
			st.add_vertex(pts[i])
	for puff: Array in puffs:
		var c: Vector3 = puff[0]
		var r: float = puff[1]
		var at := func(i: int, j: int) -> Vector3:
			var a := PI * j / 5.0
			return Vector3(sin(a) * cos(TAU * i / 8.0), cos(a), sin(a) * sin(TAU * i / 8.0))
		for i in 8:
			for j in 5:
				var q := [at.call(i, j), at.call(i + 1, j), at.call(i + 1, j + 1), at.call(i, j + 1)]
				for f in [[0, 1, 2], [0, 2, 3]]:
					var d := [q[f[0]], q[f[1]], q[f[2]]]
					if (d[1] - d[0]).cross(d[2] - d[0]).length() < 0.001:
						continue
					tri.call(d.map(func(v): return c + v * r * 0.9), d.map(func(v): return low.lerp(high, clampf(0.2 + v.y * 0.3, 0, 1))), d, d[0] + d[1] + d[2])
		for i in int(150 * r):
			var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
			var p := c + d * r * rng.randf_range(0.9, 1.05)
			if puffs.any(func(o): return o != puff and p.distance_to(o[0]) < o[1] * 0.88):
				continue
			var n := (d + Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 0.35).normalized()
			var u := n.cross(Vector3(rng.randfn(), rng.randfn(), rng.randfn())).normalized()
			var v := n.cross(u)
			var s := rng.randf_range(0.09, 0.15)
			var col: Color = tint.call(p, d)
			tri.call([p - u * s * 1.4, p + v * s * 0.8, p + u * s * 1.4], [col, col, col], [d, d, d], n)
			tri.call([p - u * s * 1.4, p - v * s * 0.8, p + u * s * 1.4], [col, col, col], [d, d, d], n)
	_crown = st.commit()
	return _crown


static func foliage(root: Node3D, at: Vector3, size: Vector3, yaw := 0.0) -> void:
	var m := MeshInstance3D.new()
	m.mesh = crown()
	m.position = at
	m.rotation.y = yaw
	m.scale = size
	m.material_override = Toon.vertex_color()
	root.add_child(m)


static func tree(root: Node3D, x: float, z: float, s: float) -> void:
	for t: Array in [[Vector3(0, 1.1, 0), Vector3.ZERO, 0.15, 2.4], [Vector3(0.28, 2.35, 0.1), Vector3(0.2, 0, -0.5), 0.07, 1.0], [Vector3(-0.26, 2.3, -0.1), Vector3(-0.2, 0, 0.5), 0.07, 1.0]]:
		var trunk := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = t[2] * 0.7 * s
		cm.bottom_radius = t[2] * 1.1 * s
		cm.height = t[3] * s
		cm.radial_segments = 8
		trunk.mesh = cm
		trunk.position = Vector3(x, 0, z) + t[0] * s
		trunk.rotation = t[1]
		trunk.material_override = Toon.solid(Color("#8a6f5a"))
		root.add_child(trunk)
	foliage(root, Vector3(x, 3.1 * s, z), Vector3(1.55, 1.35, 1.55) * s, x * 1.7 + z)


# ---------------------------------------------------------------- 圆的东西
static func cylinder(root: Node3D, at: Vector3, r: float, h: float, c: Color, top_r := -1.0) -> void:
	var m := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.bottom_radius = r
	cm.top_radius = r if top_r < 0 else top_r
	cm.height = h
	cm.radial_segments = 20
	m.mesh = cm
	m.position = at
	m.material_override = Toon.solid(c, false)
	root.add_child(m)


static func ball(root: Node3D, at: Vector3, size: Vector3, c: Color) -> void:
	var m := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 14
	sm.rings = 8
	m.mesh = sm
	m.position = at
	m.scale = size
	m.material_override = Toon.solid(c, false)
	root.add_child(m)


# ---------------------------------------------------------------- 会挡人的家具。返回 [碰撞盒尺寸, 顶高]
static func furniture(b, root: Node3D, p: Dictionary) -> Vector3:
	var o := Vector3(p.x, 0, p.z)
	var basis := Basis(Vector3.UP, deg_to_rad(p.get("r", 0.0)))
	var c: Color = p.get("c", Color("#d8b98c"))
	var put := func(sz: Vector3, at: Vector3, col: Color) -> void:
		b.box_x(sz, Transform3D(basis, o + basis * at), col)
	match p.k:
		"bed":     # 床头朝北
			put.call(Vector3(p.w, 0.22, p.d), Vector3(0, 0.2, 0), c)
			put.call(Vector3(p.w, 0.85, 0.06), Vector3(0, 0.425, -p.d / 2), c)
			put.call(Vector3(p.w - 0.06, 0.16, p.d - 0.1), Vector3(0, 0.38, 0.02), Color("#fbfaf6"))
			put.call(Vector3(p.w, 0.1, p.d * 0.66), Vector3(0, 0.45, p.d * 0.17 - 0.01), Color("#8fa9bf"))
			put.call(Vector3(p.w, 0.11, 0.26), Vector3(0, 0.455, -p.d * 0.16), Color("#e9eef2"))
			put.call(Vector3(p.w * 0.6, 0.12, 0.36), Vector3(0, 0.51, -p.d * 0.37), Color("#f4f4f0"))
			return Vector3(p.w, 0.55, p.d)
		"cabinet":   # 矮书柜，开口朝南
			put.call(Vector3(p.w, 0.04, p.d), Vector3(0, p.h - 0.02, 0), c)
			put.call(Vector3(p.w, 0.05, p.d), Vector3(0, 0.05, 0), c)
			put.call(Vector3(p.w - 0.06, p.h - 0.08, 0.02), Vector3(0, p.h / 2, -p.d / 2 + 0.02), c.darkened(0.2))
			put.call(Vector3(p.w - 0.06, 0.03, p.d - 0.04), Vector3(0, p.h * 0.52, 0), c)
			for s in [-1, 1]:
				put.call(Vector3(0.035, p.h - 0.04, p.d), Vector3(s * (p.w / 2 - 0.018), p.h / 2, 0), c)
			var x: float = -p.w / 2 + 0.07
			for i in 9:
				var bh := 0.2 + 0.045 * ((i * 7) % 4)
				put.call(Vector3(0.045, bh, 0.2), Vector3(x + i * 0.052, 0.075 + bh / 2, 0.03), GOODS[(i * 5) % GOODS.size()])
			put.call(Vector3(p.w * 0.4, 0.2, 0.26), Vector3(p.w * 0.2, 0.18, 0.02), Color("#e6dfd0"))
			return Vector3(p.w, p.h, p.d)
		"chair":
			put.call(Vector3(0.42, 0.05, 0.4), Vector3(0, 0.44, 0), Color("#e9eef2"))
			put.call(Vector3(0.4, 0.3, 0.035), Vector3(0, 0.74, 0.2), c)
			for dx in [-0.18, 0.18]:
				put.call(Vector3(0.03, 0.42, 0.03), Vector3(dx, 0.21, -0.16), c)
				put.call(Vector3(0.03, 0.88, 0.03), Vector3(dx, 0.44, 0.19), c)
			return Vector3(0.44, 0.88, 0.44)
		"sofa":      # 坐的人朝南
			put.call(Vector3(p.w, 0.16, 0.86), Vector3(0, 0.2, 0.02), c.darkened(0.12))
			for s in [-1, 1]:
				put.call(Vector3(p.w / 2 - 0.16, 0.18, 0.72), Vector3(s * (p.w / 4 - 0.07), 0.37, 0.08), c.lightened(0.12))
				put.call(Vector3(p.w / 2 - 0.16, 0.42, 0.18), Vector3(s * (p.w / 4 - 0.07), 0.66, -0.28), c.lightened(0.06))
				put.call(Vector3(0.15, 0.5, 0.86), Vector3(s * (p.w / 2 - 0.075), 0.37, 0.02), c)
				put.call(Vector3(0.06, 0.12, 0.06), Vector3(s * (p.w / 2 - 0.15), 0.06, 0.35), DARK)
			put.call(Vector3(p.w, 0.66, 0.12), Vector3(0, 0.45, -0.4), c)
			put.call(Vector3(0.36, 0.34, 0.12), Vector3(-p.w / 2 + 0.36, 0.62, -0.1), Color("#d9a54a"))
			return Vector3(p.w, 0.86, 0.9)
		"tank":      # 不锈钢水箱
			for dx in [-0.75, 0.75]:
				for dz in [-0.75, 0.75]:
					put.call(Vector3(0.12, 0.9, 0.12), Vector3(dx, 0.45, dz), DARK)
			put.call(Vector3(2.1, 0.12, 2.1), Vector3(0, 0.95, 0), METAL)
			cylinder(root, o + Vector3(0, 2.0, 0), 0.98, 2.0, Color("#dfe4e8"))
			for y in [1.4, 2.0, 2.6]:
				cylinder(root, o + Vector3(0, y, 0), 1.01, 0.06, Color("#b9c2ca"))
			cylinder(root, o + Vector3(0, 3.12, 0), 0.98, 0.26, Color("#cdd5db"), 0.2)
			put.call(Vector3(0.08, 2.2, 0.08), Vector3(1.06, 1.1, 0), Color("#8fb0c4"))
			return Vector3(2.3, 3.2, 2.3)
		"planter":   # 花坛
			put.call(Vector3(p.w, 0.42, p.d), Vector3(0, 0.21, 0), Color("#cfcac0"))
			put.call(Vector3(p.w + 0.06, 0.06, p.d + 0.06), Vector3(0, 0.43, 0), Color("#e4e0d6"))
			var n := int(p.w / 0.55)
			for i in n:
				foliage(root, o + Vector3(-p.w / 2 + (i + 0.5) * p.w / n, 0.6, 0), Vector3(0.36, 0.27, 0.3), i * 2.0)
			for i in n * 3:
				put.call(Vector3(0.06, 0.06, 0.06), Vector3(-p.w / 2 + 0.2 + i * (p.w - 0.4) / (n * 3 - 1), 0.74 + 0.05 * (i % 3), 0.2 - 0.14 * (i % 3)), [Color("#f0b6bd"), Color("#fff3e4"), Color("#f2cf74")][i % 3])
			return Vector3(p.w, 0.45, p.d)
		"pot":       # 大盆栽
			var s: float = p.get("s", 1.0)
			cylinder(root, o + Vector3(0, 0.22 * s, 0), 0.17 * s, 0.44 * s, WHITE, 0.23 * s)
			cylinder(root, o + Vector3(0, 0.62 * s, 0), 0.03 * s, 0.5 * s, Color("#8a6f5a"))
			foliage(root, o + Vector3(0, 1.05 * s, 0), Vector3(0.4, 0.5, 0.4) * s, p.x)
			return Vector3(0.46 * s, 0.5 * s, 0.46 * s)
		"cat":
			var fur := Color("#e39a4c")
			ball(root, o + Vector3(0, 0.15, -0.04), Vector3(0.22, 0.28, 0.3), fur)
			ball(root, o + Vector3(0, 0.13, 0.06), Vector3(0.16, 0.22, 0.14), Color("#fbf1e2"))
			ball(root, o + Vector3(0, 0.34, 0.06), Vector3(0.2, 0.17, 0.18), fur)
			ball(root, o + Vector3(0, 0.315, 0.135), Vector3(0.09, 0.06, 0.05), Color("#fbf1e2"))
			for s in [-1, 1]:
				cylinder(root, o + Vector3(s * 0.06, 0.435, 0.05), 0.035, 0.08, fur.darkened(0.1), 0.0)
				ball(root, o + Vector3(s * 0.045, 0.35, 0.142), Vector3(0.026, 0.032, 0.016), Color("#2b2a30"))
				ball(root, o + Vector3(s * 0.05, 0.03, 0.12), Vector3(0.07, 0.06, 0.11), Color("#fbf1e2"))
			ball(root, o + Vector3(0.1, 0.04, 0.02), Vector3(0.09, 0.07, 0.3), fur.darkened(0.08))
			return Vector3.ZERO
	return Vector3.ZERO


# ---------------------------------------------------------------- 只是好看的东西（decor 的另一些种类）
static func decor(b, root: Node3D, p: Dictionary, rng: RandomNumberGenerator) -> void:
	var at := Vector3(p.x, p.get("y", 0.0), p.z)
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(p.get("r", 0.0))), at)
	var put := func(sz: Vector3, d: Vector3, c: Color, bevel := false, glow := 0.0) -> void:
		b.box_x(sz, xf * Transform3D(Basis(), d), c, bevel, glow)
	match p.d:
		"store":
			storefront(b, xf, p.w, p.h, p.kind, p.get("c", DARK), rng)
		"vending":   # 饮料机：一排排亮着的瓶子。p.c 是机身颜色
			put.call(Vector3(1.02, 1.87, 0.06), Vector3(0, 0.935, 0.02), p.c, true)
			put.call(Vector3(0.84, 1.05, 0.02), Vector3(0, 1.22, 0.06), Color("#f7f5ee"), false, 0.3)
			for row in 3:
				put.call(Vector3(0.84, 0.02, 0.05), Vector3(0, 0.74 + row * 0.35, 0.08), WHITE, false, 0.3)
				for i in 7:
					var col: Color = GOODS[rng.randi() % GOODS.size()]
					put.call(Vector3(0.07, 0.2, 0.04), Vector3(-0.36 + i * 0.12, 0.85 + row * 0.35, 0.09), col, false, 0.3)
					put.call(Vector3(0.035, 0.05, 0.03), Vector3(-0.36 + i * 0.12, 0.975 + row * 0.35, 0.09), WHITE, false, 0.3)
			put.call(Vector3(0.6, 0.2, 0.03), Vector3(-0.08, 0.3, 0.055), DARK)
			put.call(Vector3(0.12, 0.3, 0.02), Vector3(0.36, 0.4, 0.06), WHITE)
		"lamp":      # 台灯
			put.call(Vector3(0.16, 0.02, 0.16), Vector3(0, 0.01, 0), WHITE, true)
			put.call(Vector3(0.02, 0.36, 0.02), Vector3(0, 0.19, -0.05), METAL)
			put.call(Vector3(0.26, 0.035, 0.08), Vector3(0, 0.37, 0.03), WHITE, true)
			put.call(Vector3(0.22, 0.01, 0.06), Vector3(0, 0.348, 0.03), Color("#fff3d0"), false, 0.9)
		"inner":     # 墙上的磨砂窗：外框 + 玻璃
			put.call(Vector3(p.w + 0.1, p.h + 0.1, 0.03), Vector3(0, 0, 0.01), Color("#c3cbd1"))
			var n := maxi(2, int(p.w / 0.9))
			for i in n:
				put.call(Vector3(p.w / n - 0.05, p.h - 0.04, 0.02), Vector3(-p.w / 2 + (i + 0.5) * p.w / n, 0, 0.022), Color("#dfeaf0"))
		"board":     # 公告栏：木框、软木板，贴着大小不一的纸
			put.call(Vector3(p.w + 0.1, p.h + 0.1, 0.03), Vector3(0, 0, 0.01), Color("#b7bfc6"))
			put.call(Vector3(p.w, p.h, 0.02), Vector3(0, 0, 0.022), Color("#8fb0a4"))
			var n := int(p.w / 0.3)
			for i in n:
				for row in 2:
					var sz := Vector3(rng.randf_range(0.18, 0.25), rng.randf_range(0.26, 0.4), 0.006)
					var d := Vector3(-p.w / 2 + (i + 0.5) * p.w / n, (0.24 if row else -0.26) * p.h, 0.036)
					put.call(sz, d, [WHITE, Color("#f6e7c8"), Color("#dbe8ef"), Color("#f3d9d4")][rng.randi() % 4])
					for k in 4:
						put.call(Vector3(sz.x * 0.7, 0.008, 0.002), d + Vector3(0, sz.y * 0.28 - k * 0.05, 0.005), Color("#a9b1c2"))
		"frame":     # 墙上的海报灯箱：一块底色和两条色带
			put.call(Vector3(p.w + 0.1, p.h + 0.1, 0.06), Vector3(0, 0, 0.02), DARK)
			put.call(Vector3(p.w, p.h, 0.02), Vector3(0, 0, 0.055), p.c, false, 0.2)
			put.call(Vector3(p.w, p.h * 0.28, 0.01), Vector3(0, -p.h * 0.25, 0.066), p.c.lightened(0.45), false, 0.2)
			put.call(Vector3(p.w * 0.5, p.h * 0.05, 0.01), Vector3(-p.w * 0.16, p.h * 0.3, 0.066), WHITE, false, 0.2)
		"strip":     # 长条灯
			put.call(Vector3(p.w, 0.04, p.get("h", 0.12)), Vector3.ZERO, Color("#fffaf0"), false, 0.9)
		"trays":     # 打饭窗口的菜盆和玻璃罩
			for i in 7:
				var x: float = (i - 3) * 1.05
				put.call(Vector3(0.92, 0.05, 0.5), Vector3(x, 0.02, 0), Color("#dfe4e8"), true)
				put.call(Vector3(0.8, 0.03, 0.4), Vector3(x, 0.045, 0), [Color("#c9705c"), Color("#8fb56a"), Color("#e6c47c"), Color("#a8714a"), Color("#f2efe6"), Color("#7fa35a"), Color("#d99a5c")][i])
			put.call(Vector3(7.6, 0.03, 0.42), Vector3(0, 0.5, 0.1), Color("#e8eef1"))
			for i in 5:
				put.call(Vector3(0.03, 0.5, 0.03), Vector3((i - 2) * 1.85, 0.25, 0.28), METAL)
		"rail":      # 路边的矮护栏
			var n := int(p.w / 1.6)
			for i in n + 1:
				put.call(Vector3(0.07, 0.62, 0.07), Vector3(-p.w / 2 + i * p.w / n, 0.31, 0), WHITE)
			for y in [0.34, 0.58]:
				put.call(Vector3(p.w, 0.05, 0.04), Vector3(0, y, 0), WHITE)
		"wires":     # 电线杆和电线，沿 x 方向。p.w 是总长，p.n 是几根杆
			var gap: float = p.w / (p.n - 1)
			for i in p.n:
				var px: float = -p.w / 2 + i * gap
				cylinder(root, xf * Vector3(px, 4.0, 0), 0.14, 8.0, Color("#b4b2ac"), 0.1)
				put.call(Vector3(0.08, 0.1, 1.5), Vector3(px, 7.3, 0), DARK)
				put.call(Vector3(0.36, 0.6, 0.36), Vector3(px + 0.28, 6.3, 0), Color("#a9b0b6"), true)
				if i == p.n - 1:
					break
				for dz in [-0.6, 0.0, 0.6]:
					for k in 8:
						var a := Vector3(px + gap * k / 8.0, 7.4 - 2.6 * (k / 8.0) * (1 - k / 8.0), dz)
						var e := Vector3(px + gap * (k + 1) / 8.0, 7.4 - 2.6 * ((k + 1) / 8.0) * (1 - (k + 1) / 8.0), dz)
						var tilt := Basis(Vector3.BACK, atan2(e.y - a.y, e.x - a.x))
						b.box_x(Vector3(a.distance_to(e), 0.02, 0.02), xf * Transform3D(tilt, (a + e) / 2), Color("#3c424c"), false)
		"goal":      # 足球门
			for dx in [-1.8, 1.8]:
				put.call(Vector3(0.08, 2.0, 0.08), Vector3(dx, 1.0, 0), WHITE)
				put.call(Vector3(0.05, 0.05, 1.0), Vector3(dx, 0.03, -0.5), WHITE)
			put.call(Vector3(3.68, 0.08, 0.08), Vector3(0, 2.0, 0), WHITE)
			for i in 12:
				put.call(Vector3(0.012, 2.0, 0.012), Vector3(-1.65 + i * 0.3, 1.0, -0.6), Color("#e6e8e8"))
			for i in 6:
				put.call(Vector3(3.6, 0.012, 0.012), Vector3(0, 0.3 + i * 0.32, -0.6), Color("#e6e8e8"))
		"fans":      # 空调外机的正面：几个风扇网
			for i in p.n:
				var x: float = (i - (p.n - 1) / 2.0) * p.w / p.n
				put.call(Vector3(p.w / p.n - 0.06, p.h, 0.03), Vector3(x, 0, 0), Color("#eef0f0"), true)
				put.call(Vector3(0.7, 0.7, 0.02), Vector3(x, 0, 0.02), Color("#8b949c"))
				for k in 6:
					put.call(Vector3(0.7, 0.02, 0.02), Vector3(x, -0.29 + k * 0.115, 0.035), Color("#d5dadd"))
		"bush":
			foliage(root, at, p.get("size", Vector3(0.9, 0.6, 0.7)), p.x)
		"screen":    # 电脑屏幕
			put.call(Vector3(0.2, 0.02, 0.16), Vector3(0, 0.01, 0), DARK)
			put.call(Vector3(0.03, 0.2, 0.03), Vector3(0, 0.1, 0), DARK)
			put.call(Vector3(0.52, 0.32, 0.03), Vector3(0, 0.32, 0), DARK, true)
			put.call(Vector3(0.48, 0.28, 0.01), Vector3(0, 0.32, 0.02), Color("#cfe2ee"), false, 0.3)
		"flags":     # 一串彩旗：从这里沿 x 方向拉 w 米，中间垂下来 sag 米
			var w: float = p.w
			var sag: float = p.get("sag", 0.35)
			var n := int(w / 0.34)
			var cols := [Color("#d9534f"), Color("#f2c94c"), Color("#4a7fc1"), Color("#6fb36a"), Color("#f4f1ea")]
			for k in 12:
				var t0 := k / 12.0
				var t1 := (k + 1) / 12.0
				var a := Vector3(w * t0 - w / 2, -sag * 4 * t0 * (1 - t0), 0)
				var e := Vector3(w * t1 - w / 2, -sag * 4 * t1 * (1 - t1), 0)
				b.box_x(Vector3(a.distance_to(e), 0.012, 0.012), xf * Transform3D(Basis(Vector3.BACK, atan2(e.y - a.y, e.x - a.x)), (a + e) / 2), DARK, false)
			for i in n:
				var t := (i + 0.5) / n
				var at_ := Vector3(w * t - w / 2, -sag * 4 * t * (1 - t) - 0.12, 0)
				b.box_x(Vector3(0.17, 0.17, 0.004), xf * Transform3D(Basis(Vector3.BACK, PI / 4), at_), cols[i % cols.size()], false)
		"balloons":  # 一束气球，绳子拴在 tie 高度（默认往下一米）
			var n: int = p.get("n", 5)
			var cols := [Color("#e86a6a"), Color("#f2c94c"), Color("#6aa7e8"), Color("#f4f1ea"), Color("#ef9fbc")]
			var tie: float = p.get("tie", -1.0)
			for i in n:
				var a: float = TAU * i / n + p.x
				var off := Vector3(cos(a) * 0.16, (i % 2) * 0.14, sin(a) * 0.16)
				ball(root, xf * off, Vector3(0.27, 0.33, 0.27), cols[(i + int(p.z)) % cols.size()])
				var low := Vector3(0, tie, 0)
				var top := off - Vector3(0, 0.16, 0)
				b.box_x(Vector3(0.006, top.distance_to(low), 0.006), xf * Transform3D(Basis(Vector3.BACK, -atan2(top.x - low.x, top.y - low.y)), (top + low) / 2), Color("#e8e4da"), false)
		"arch":      # 气球拱门：半圆，宽 w，两种颜色交替
			var r: float = p.w / 2
			var n := int(r * PI / 0.3)
			var cols := [p.get("c", Color("#d9534f")), p.get("c2", Color("#f4f1ea"))]
			for i in n + 1:
				var a := PI * i / n
				ball(root, xf * Vector3(cos(a) * r, sin(a) * r * p.get("hk", 1.0), 0), Vector3(0.42, 0.42, 0.42), cols[i % 2])
				ball(root, xf * Vector3(cos(a) * r, sin(a) * r * p.get("hk", 1.0), 0.22), Vector3(0.36, 0.36, 0.36), cols[(i + 1) % 2])
		"curtain":   # 舞台的大幕（收在两边的一束）：宽 w，从 y 往上 h 米，一道道褶子
			var w: float = p.w
			var h: float = p.h
			var c: Color = p.get("c", Color("#9b2d35"))
			var n := maxi(3, int(w / 0.16))
			for i in n:
				var fold := Basis(Vector3.UP, 0.7 if i % 2 else -0.7)
				b.box_x(Vector3(0.2, h, 0.012), xf * Transform3D(fold, Vector3(-w / 2 + (i + 0.5) * w / n, h / 2, 0)), c if i % 2 else c.darkened(0.12), false)
		"eyechart":  # 视力表：白板上一行行越来越小的 E
			put.call(Vector3(0.66, 1.05, 0.03), Vector3(0, 0, 0), DARK)
			put.call(Vector3(0.6, 0.99, 0.01), Vector3(0, 0, 0.02), WHITE, false, 0.15)
			for row in 7:
				var sz := 0.09 * pow(0.78, row)
				var k := row + 1
				for i in k:
					put.call(Vector3(sz, sz, 0.004), Vector3((i - (k - 1) / 2.0) * sz * 1.9, 0.38 - row * 0.12, 0.026), DARK)
		"scale":     # 身高体重秤：踏板、立柱、能上下滑的头板、一个读数
			put.call(Vector3(0.42, 0.07, 0.5), Vector3(0, 0.035, 0), WHITE, true)
			put.call(Vector3(0.36, 0.01, 0.4), Vector3(0, 0.075, 0.02), Color("#7d8a96"))
			put.call(Vector3(0.06, 2.0, 0.06), Vector3(0, 1.0, -0.22), METAL)
			put.call(Vector3(0.28, 0.025, 0.06), Vector3(0, 1.72, -0.12), WHITE, true)
			put.call(Vector3(0.18, 0.12, 0.05), Vector3(0, 1.15, -0.18), DARK)
			put.call(Vector3(0.14, 0.06, 0.01), Vector3(0, 1.16, -0.153), Color("#bfe6c8"), false, 0.6)
		"drape":     # 布帘隔间：四根立柱、顶上的轨道，南边的帘子拉开一半。w 宽，deep 深，c 帘子颜色
			var w: float = p.w
			var d: float = p.deep
			var c: Color = p.get("c", Color("#cfe3ea"))
			for cx in [-w / 2, w / 2]:
				for cz in [-d / 2, d / 2]:
					put.call(Vector3(0.04, 1.95, 0.04), Vector3(cx, 0.975, cz), METAL)
			put.call(Vector3(w, 0.03, 0.03), Vector3(0, 1.95, d / 2), METAL)
			put.call(Vector3(w, 0.03, 0.03), Vector3(0, 1.95, -d / 2), METAL)
			put.call(Vector3(0.03, 0.03, d), Vector3(-w / 2, 1.95, 0), METAL)
			put.call(Vector3(0.03, 0.03, d), Vector3(w / 2, 1.95, 0), METAL)
			var hang := func(from: Vector3, dir: Vector3, length: float) -> void:
				var n := maxi(2, int(length / 0.14))
				for i in n:
					var yaw := atan2(dir.x, dir.z) + PI / 2 + (0.6 if i % 2 else -0.6)
					b.box_x(Vector3(0.16, 1.6, 0.01), xf * Transform3D(Basis(Vector3.UP, yaw), from + dir * (i + 0.5) * length / n + Vector3(0, 1.05, 0)), c if i % 2 else c.darkened(0.08), false)
			hang.call(Vector3(-w / 2, 0, -d / 2), Vector3(0, 0, 1), d)    # 两边
			hang.call(Vector3(w / 2, 0, -d / 2), Vector3(0, 0, 1), d)
			hang.call(Vector3(-w / 2, 0, d / 2), Vector3(1, 0, 0), w * 0.45)   # 前面拉开一半
		"bike":      # 自行车，车头朝 +x
			for wx in [-0.48, 0.48]:
				var wheel := MeshInstance3D.new()
				var tm := TorusMesh.new()
				tm.inner_radius = 0.29
				tm.outer_radius = 0.33
				tm.rings = 18
				tm.ring_segments = 6
				wheel.mesh = tm
				wheel.transform = xf * Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(wx, 0.33, 0))
				wheel.material_override = Toon.solid(DARK, false)
				root.add_child(wheel)
			var bc: Color = p.get("c", Color("#3f7fbf"))
			var bar := func(a: Vector3, e: Vector3, c: Color, t := 0.035) -> void:
				var mid := (a + e) / 2
				var d := e - a
				b.box_x(Vector3(d.length(), t, t), xf * Transform3D(Basis(Vector3.BACK, atan2(d.y, d.x)), mid), c, false)
			bar.call(Vector3(-0.48, 0.33, 0), Vector3(-0.08, 0.36, 0), bc)
			bar.call(Vector3(-0.08, 0.36, 0), Vector3(0.36, 0.78, 0), bc)
			bar.call(Vector3(-0.18, 0.78, 0), Vector3(0.36, 0.78, 0), bc)
			bar.call(Vector3(-0.08, 0.36, 0), Vector3(-0.2, 0.86, 0), bc)
			bar.call(Vector3(0.48, 0.33, 0), Vector3(0.38, 0.9, 0), bc)
			put.call(Vector3(0.05, 0.03, 0.5), Vector3(0.38, 0.92, 0), DARK)
			put.call(Vector3(0.24, 0.05, 0.12), Vector3(-0.22, 0.9, 0), DARK, true)
			put.call(Vector3(0.3, 0.03, 0.16), Vector3(-0.5, 0.62, 0), METAL)   # 后座
		"spots":     # 舞台上方吊着的一排灯：一根横杆，下面挂着 n 个灯筒
			put.call(Vector3(p.w, 0.08, 0.08), Vector3.ZERO, DARK)
			for i in p.n:
				var x: float = -p.w / 2 + (i + 0.5) * p.w / p.n
				put.call(Vector3(0.02, 0.2, 0.02), Vector3(x, -0.1, 0), DARK)
				b.box_x(Vector3(0.22, 0.32, 0.22), xf * Transform3D(Basis(Vector3.RIGHT, 0.5), Vector3(x, -0.3, 0.04)), DARK, true)
				b.box_x(Vector3(0.16, 0.02, 0.16), xf * Transform3D(Basis(Vector3.RIGHT, 0.5), Vector3(x, -0.45, 0.12)), Color("#fff3d6"), false, 0.9)
		"easel":     # 画架和一张画（苏晚的"全班"）：画朝南。cloth: true 盖着床单
			for dx in [-0.42, 0.42]:
				b.box_x(Vector3(0.05, 1.9, 0.05), xf * Transform3D(Basis(Vector3.BACK, 0.1 * signf(dx)), Vector3(dx, 0.95, 0.05)), Color("#8a6444"), false)
			b.box_x(Vector3(0.05, 1.8, 0.05), xf * Transform3D(Basis(Vector3.RIGHT, -0.35), Vector3(0, 0.9, -0.3)), Color("#8a6444"), false)
			put.call(Vector3(1.1, 0.05, 0.1), Vector3(0, 0.78, 0.12), Color("#8a6444"))
			put.call(Vector3(1.3, 0.95, 0.04), Vector3(0, 1.3, 0.12), WHITE)
			if p.get("cloth", false):
				put.call(Vector3(1.4, 1.1, 0.03), Vector3(0, 1.28, 0.16), Color("#eef1f4"))
			else:
				# 画：一间教室，黑板、一排排桌子、窗户
				put.call(Vector3(1.2, 0.85, 0.01), Vector3(0, 1.3, 0.145), Color("#e9e1cf"))
				put.call(Vector3(0.6, 0.18, 0.01), Vector3(0, 1.6, 0.15), Color("#3c6b58"))
				put.call(Vector3(0.24, 0.5, 0.01), Vector3(0.46, 1.38, 0.15), Color("#bcd6e6"))
				for row in 3:
					for i in 5:
						put.call(Vector3(0.12, 0.05, 0.01), Vector3(-0.38 + i * 0.16, 1.38 - row * 0.12, 0.152), Color("#c8a77c"))
						put.call(Vector3(0.05, 0.07, 0.01), Vector3(-0.38 + i * 0.16, 1.43 - row * 0.12, 0.154), GOODS[(i + row * 5) % GOODS.size()])
		"audience":  # 远远坐满座位的观众（晚会的大场面）：只是一个个人影，几百个也画得动。
			# x z：第一排中间，w：一排多宽，n：一排几个座位，rows：几排，gap：排距，fill：坐满几成
			var step: float = p.w / p.n
			for row in p.rows:
				for i in p.n:
					if rng.randf() > p.get("fill", 0.75):
						continue
					var at_ := Vector3(-p.w / 2 + (i + 0.5) * step, 0, row * p.get("gap", 1.0))
					var shirt := WHITE if rng.randf() < 0.45 else Color("#2f3a55")
					put.call(Vector3(0.34, 0.44, 0.2), at_ + Vector3(0, 0.72, -0.02), shirt)
					# 脑袋和头发都用两三块错开的方块拼，轮廓是圆的，从后面看不像一块砖。
					# 每块的面都不和别的块贴在同一个平面上，不然会一闪一闪。脸朝 -z（舞台那头），后脑勺的头发在 +z
					var skin := Color("#e8c8ad")
					var hair := Color("#2b2a30")
					put.call(Vector3(0.17, 0.22, 0.18), at_ + Vector3(0, 1.08, 0.0), skin)
					put.call(Vector3(0.2, 0.15, 0.2), at_ + Vector3(0, 1.07, 0.0), skin)
					put.call(Vector3(0.19, 0.08, 0.22), at_ + Vector3(0, 1.17, 0.0), hair)
					put.call(Vector3(0.15, 0.05, 0.17), at_ + Vector3(0, 1.22, 0.01), hair)
					put.call(Vector3(0.21, 0.15, 0.06), at_ + Vector3(0, 1.115, 0.085), hair)
					if rng.randf() < 0.4:   # 长头发
						put.call(Vector3(0.19, 0.22, 0.05), at_ + Vector3(0, 0.95, 0.095), hair)
		"claw":      # 娃娃机
			put.call(Vector3(0.86, 1.95, 0.6), Vector3(0, 0.975, 0), p.c, true)
			put.call(Vector3(0.72, 0.85, 0.02), Vector3(0, 1.32, 0.3), Color("#fdf3ee"), false, 0.4)
			for i in 10:
				put.call(Vector3(0.13, 0.13, 0.03), Vector3(-0.28 + (i % 5) * 0.14, 0.98 + 0.12 * (i / 5) + 0.02 * (i % 2), 0.32), GOODS[(i * 4 + int(p.x * 7)) % GOODS.size()], true, 0.3)
			put.call(Vector3(0.03, 0.24, 0.03), Vector3(0.06, 1.62, 0.32), METAL)
			put.call(Vector3(0.16, 0.04, 0.03), Vector3(0.06, 1.5, 0.32), METAL)
			put.call(Vector3(0.76, 0.08, 0.2), Vector3(0, 0.84, 0.36), WHITE, true)
			put.call(Vector3(0.3, 0.26, 0.02), Vector3(-0.18, 0.4, 0.31), DARK)
