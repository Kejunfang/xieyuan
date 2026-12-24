# 手里拿的小东西（剧本里的 > 拿 某人 东西）。都用方块、圆柱拼出来，原点在手握住的地方，单位米。
extends RefCounted

const Toon := preload("res://scripts/toon.gd")

# 每样东西怎么拿。both：两只手捧在身前（托在手上）；one：右手拿着，手可以照常动
const ITEMS := {
	"关东煮": "both", "奶茶": "one", "汽水": "one", "水": "one", "饭团": "both", "麻辣烫": "both", "手机": "both", "信": "both",
	"本子": "both", "书": "both", "摄影集": "both", "练习册": "both", "清单": "both", "卷子": "both", "零食": "both", "糖盒": "both", "颜料": "both",
	"篮球": "both", "蛋糕": "both", "黄伞": "one", "黑伞": "one", "蓝伞": "one", "黄伞开": "one", "黑伞开": "one", "蓝伞开": "one", "拐杖": "one", "袋子": "one", "板擦": "one", "橡皮": "one", "保温桶": "one",
}
# 本子和书：捧着的时候是翻开的，拎着是合上的。[封面颜色, 宽, 高, 厚]
const BOOKS := {"本子": [Color("#5b7896"), 0.14, 0.2, 0.014],   # 蓝皮（周野的旧本子）
	 "书": [Color("#5c6f94"), 0.14, 0.2, 0.022],
	"摄影集": [Color("#2f6f9a"), 0.22, 0.24, 0.02], "练习册": [Color("#c9473d"), 0.19, 0.26, 0.014]}
const PAPER := Color("#fbfaf5")
# 单手握着的杯子、瓶子：握在杯身中间，杯子中心离手心多远（差不多是半径）
const CUPS := {"奶茶": 0.045, "汽水": 0.036, "水": 0.035}
const UMBRELLAS := {"黄伞": Color("#f0cf57"), "黑伞": Color("#2a2d38"), "蓝伞": Color("#4a6fa5")}


# 这样东西最低的地方在原点下面多少（托在手上时，底下贴着手）
static func low(root: Node3D) -> float:
	var y := 0.0
	for m in root.find_children("*", "MeshInstance3D", true, false):
		var xf := Transform3D.IDENTITY
		var n: Node = m
		while n != root:
			xf = n.transform * xf
			n = n.get_parent()
		y = minf(y, (xf * m.get_aabb()).position.y)
	return y


static func build(id: String) -> Node3D:
	var root := Node3D.new()
	if BOOKS.has(id):
		_book(root, BOOKS[id])
		return root
	match id:
		"关东煮":
			_tube(root, Vector3.ZERO, 0.036, 0.046, 0.085, Color("#f6efe2"))
			_tube(root, Vector3(0, 0.012, 0), 0.0415, 0.0445, 0.022, Color("#c8463c"))
			_tube(root, Vector3(0, 0.036, 0), 0.04, 0.041, 0.016, Color("#b9803f"))
			_tube(root, Vector3(-0.018, 0.052, 0.008), 0.018, 0.018, 0.02, Color("#f3ead2"))       # 萝卜
			for i in 2:
				var at := Vector3(0.014, 0.055 + i * 0.03, -0.006 - i * 0.004)
				_ball(root, at, 0.0155, [Color("#f1e3cb"), Color("#e6b98a")][i])                  # 鱼丸
			_tube(root, Vector3(0.014, 0.085, -0.01), 0.0018, 0.0018, 0.12, Color("#d9b98a"))
			_tube(root, Vector3(-0.018, 0.085, 0.008), 0.0018, 0.0018, 0.08, Color("#d9b98a"))
		"奶茶":
			_tube(root, Vector3.ZERO, 0.03, 0.041, 0.12, Color("#d3a77c"))
			_tube(root, Vector3(0, -0.045, 0), 0.0305, 0.033, 0.03, Color("#4a3428"))              # 珍珠
			_tube(root, Vector3(0, 0.0, 0), 0.0365, 0.0375, 0.036, Color("#fbf6ec"))              # 杯套
			_tube(root, Vector3(0, 0.064, 0), 0.044, 0.042, 0.01, PAPER)
			_tube(root, Vector3(0.008, 0.1, 0), 0.005, 0.005, 0.085, Color("#3c5a78"))
		"蛋糕":   # 巴掌大的奶油蛋糕，一圈草莓，五根点着的蜡烛
			_tube(root, Vector3(0, 0.004, 0), 0.1, 0.1, 0.008, Color("#f2d9a6"))                  # 底下的纸托
			_tube(root, Vector3(0, 0.043, 0), 0.082, 0.082, 0.07, Color("#fbf4ea"))
			_tube(root, Vector3(0, 0.02, 0), 0.0835, 0.0835, 0.012, Color("#f3b6c2"))           # 一圈粉色奶油边
			for i in 6:
				var a := TAU * i / 6.0
				_ball(root, Vector3(cos(a) * 0.058, 0.084, sin(a) * 0.058), 0.011, Color("#d9384a"))
			for i in 5:
				var a := TAU * i / 5.0 + 0.3
				var at := Vector3(cos(a) * 0.03, 0.1, sin(a) * 0.03)
				_tube(root, at, 0.0028, 0.0028, 0.035, [Color("#7fb6e0"), Color("#f2c84b"), Color("#f08aa0")][i % 3])
				var flame := SphereMesh.new()
				flame.radius = 0.005
				flame.height = 0.016
				_put(root, flame, at + Vector3(0, 0.026, 0), Color("#ffd27a"), 2.0)
		"汽水":
			_tube(root, Vector3.ZERO, 0.031, 0.031, 0.105, Color("#ef8a33"))
			_tube(root, Vector3(0, 0.004, 0), 0.0315, 0.0315, 0.03, PAPER)
			_tube(root, Vector3(0, 0.055, 0), 0.031, 0.026, 0.008, Color("#ccd3da"))
		"水":
			_tube(root, Vector3.ZERO, 0.03, 0.03, 0.14, Color("#bfdcec"))
			_tube(root, Vector3(0, 0.0, 0), 0.0305, 0.0305, 0.045, Color("#3f7fc0"))
			_tube(root, Vector3(0, 0.085, 0), 0.03, 0.013, 0.03, Color("#bfdcec"))
			_tube(root, Vector3(0, 0.108, 0), 0.015, 0.015, 0.018, PAPER)
		"饭团":
			var pm := PrismMesh.new()
			pm.size = Vector3(0.085, 0.075, 0.034)
			_put(root, pm, Vector3(0, 0.01, 0), PAPER)
			_box(root, Vector3(0.034, 0.034, 0.037), Vector3(0, -0.011, 0), Color("#24322c"))
		"麻辣烫":
			_tube(root, Vector3.ZERO, 0.045, 0.085, 0.07, PAPER)
			_tube(root, Vector3(0, 0.022, 0), 0.072, 0.08, 0.016, Color("#c8463c"))
			_tube(root, Vector3(0, 0.034, 0), 0.078, 0.078, 0.006, Color("#b5472c"))
			for i in 5:
				_ball(root, Vector3(cos(i * 1.3) * 0.045, 0.04, sin(i * 1.3) * 0.045), 0.015, [Color("#f1e3cb"), Color("#7fa85a"), Color("#e6b98a")][i % 3])
			for dx in [0.02, 0.032]:
				_tube(root, Vector3(dx, 0.085, 0.02), 0.0025, 0.0025, 0.13, Color("#d9b98a"))
		"手机":
			_box(root, Vector3(0.072, 0.15, 0.008), Vector3.ZERO, Color("#23262f"))
			_box(root, Vector3(0.065, 0.138, 0.002), Vector3(0, 0, -0.0045), Color("#dfeaf6"), 0.6)
		"信":
			_box(root, Vector3(0.17, 0.11, 0.003), Vector3.ZERO, PAPER)
			_box(root, Vector3(0.1, 0.004, 0.001), Vector3(0, 0, -0.002), Color("#6b7184"))
		"清单":
			_box(root, Vector3(0.2, 0.27, 0.006), Vector3.ZERO, Color("#8a6a4a"))
			_box(root, Vector3(0.18, 0.24, 0.002), Vector3(0, -0.006, -0.004), PAPER)
			_box(root, Vector3(0.07, 0.02, 0.008), Vector3(0, 0.125, -0.004), Color("#aab4c0"))
			for i in 6:
				_box(root, Vector3(0.13, 0.004, 0.001), Vector3(0, 0.08 - i * 0.032, -0.0056), Color("#9aa0ad"))
		"卷子":   # 一张 A4 卷子，对折过一次，有字
			_box(root, Vector3(0.21, 0.297, 0.002), Vector3.ZERO, PAPER)
			_box(root, Vector3(0.2, 0.002, 0.0025), Vector3.ZERO, Color("#e3e1d8"))
			for i in 12:
				_box(root, Vector3(0.16 - (i % 3) * 0.02, 0.003, 0.003), Vector3(-0.01, 0.12 - i * 0.021, -0.0003), Color("#7d8494"))
		"零食":
			_box(root, Vector3(0.13, 0.17, 0.045), Vector3.ZERO, Color("#e0a23a"))
			_box(root, Vector3(0.1, 0.05, 0.047), Vector3(0, 0.02, 0), Color("#c8463c"))
		"糖盒":
			_box(root, Vector3(0.075, 0.05, 0.02), Vector3.ZERO, Color("#f2cf62"))
			_box(root, Vector3(0.05, 0.02, 0.022), Vector3.ZERO, PAPER)
		"颜料":
			for i in 5:
				_tube(root, Vector3((i - 2) * 0.03, 0.01 * (i % 2), 0.01 * (i % 2)), 0.013, 0.011, 0.11,
					[Color("#7fb9e0"), Color("#2f8fb0"), Color("#1f47b0"), Color("#5a6fc0"), Color("#35507c")][i])
				_tube(root, Vector3((i - 2) * 0.03, 0.01 * (i % 2) + 0.062, 0.01 * (i % 2)), 0.007, 0.007, 0.016, PAPER)
		"篮球":
			_ball(root, Vector3(0, 0.02, 0.07), 0.118, Color("#d9742f"))
		"黄伞", "黑伞", "蓝伞":
			var c: Color = UMBRELLAS[id]
			_tube(root, Vector3.ZERO, 0.011, 0.011, 0.1, Color("#b98a5a"))
			_tube(root, Vector3(0, -0.29, 0), 0.01, 0.034, 0.48, c)
			_tube(root, Vector3(0, -0.55, 0), 0.004, 0.006, 0.06, Color("#8a8f9c"))
		"黄伞开", "黑伞开", "蓝伞开":   # 撑开的：伞柄往上，伞面在头顶
			var c: Color = UMBRELLAS[id.trim_suffix("开")]
			_tube(root, Vector3.ZERO, 0.011, 0.011, 0.1, Color("#b98a5a"))
			_tube(root, Vector3(0, 0.55, 0), 0.006, 0.006, 1.0, Color("#8a8f9c"))
			for part in [[0.54, 0.46, 0.06, 1.03], [0.46, 0.05, 0.17, 1.145]]:   # 伞面：八片，外圈往下垂一点
				var m := CylinderMesh.new()
				m.bottom_radius = part[0]
				m.top_radius = part[1]
				m.height = part[2]
				m.radial_segments = 8
				m.rings = 0
				_put(root, m, Vector3(0, part[3], 0), c)
			_tube(root, Vector3(0, 1.25, 0), 0.006, 0.004, 0.06, Color("#8a8f9c"))
		"拐杖":   # 医院借的铝拐：手握在横把上，拐头着地，上面一截托着小臂
			_box(root, Vector3(0.03, 0.03, 0.11), Vector3.ZERO, Color("#3a3d45"))
			_tube(root, Vector3(0, -0.42, 0), 0.012, 0.012, 0.84, Color("#c4c9d1"))
			_tube(root, Vector3(0, -0.85, 0), 0.018, 0.016, 0.04, Color("#2a2d33"))
			_tube(root, Vector3(0, 0.1, -0.03), 0.011, 0.011, 0.2, Color("#c4c9d1"))
			_box(root, Vector3(0.07, 0.06, 0.03), Vector3(0, 0.21, -0.05), Color("#3a3d45"))
			_box(root, Vector3(0.026, 0.04, 0.002), Vector3(0, -0.2, 0.013), PAPER)   # "三楼骨科"的标签
		"袋子":
			_box(root, Vector3(0.17, 0.2, 0.1), Vector3(0, -0.22, 0), Color("#f3f5f2"))
			for s in [-1, 1]:
				_box(root, Vector3(0.012, 0.12, 0.004), Vector3(s * 0.03, -0.06, 0), Color("#f3f5f2"))
		"保温桶":   # 拎着提手：下面一个枣红的桶，米色的盖
			_tube(root, Vector3(0, -0.2, 0), 0.075, 0.075, 0.19, Color("#b9554f"))
			_tube(root, Vector3(0, -0.095, 0), 0.07, 0.066, 0.03, Color("#ece4d4"))
			for s in [-1, 1]:
				_box(root, Vector3(0.008, 0.07, 0.008), Vector3(s * 0.05, -0.045, 0), Color("#8a8f9c"))
			_box(root, Vector3(0.108, 0.008, 0.008), Vector3(0, -0.008, 0), Color("#8a8f9c"))
		"板擦":
			_box(root, Vector3(0.05, 0.14, 0.02), Vector3(0, 0.02, 0.01), Color("#c79a66"))
			_box(root, Vector3(0.05, 0.14, 0.022), Vector3(0, 0.02, 0.03), Color("#55606e"))
		"橡皮":
			_box(root, Vector3(0.024, 0.045, 0.013), Vector3(0, 0.01, 0.02), PAPER)
			_box(root, Vector3(0.026, 0.028, 0.015), Vector3(0, 0.0, 0.02), Color("#3f7fc0"))
	return root


# 合上的和翻开的各做一个，person.gd 看姿势显示哪个
static func _book(root: Node3D, spec: Array) -> void:
	var w: float = spec[1]
	var h: float = spec[2]
	var t: float = spec[3]
	var shut := Node3D.new()
	shut.name = "shut"
	root.add_child(shut)
	_box(shut, Vector3(w, h, t), Vector3.ZERO, spec[0])
	_box(shut, Vector3(w, h - 0.008, t - 0.005), Vector3(0.003, 0, 0), PAPER)
	var open := Node3D.new()
	open.name = "open"
	root.add_child(open)
	for s in [-1, 1]:
		var half := Node3D.new()
		half.rotation.y = s * 0.22
		open.add_child(half)
		_box(half, Vector3(w, h, 0.004), Vector3(s * w / 2, 0, 0.004), spec[0])
		_box(half, Vector3(w - 0.006, h - 0.008, t / 2), Vector3(s * w / 2, 0, -t / 4), PAPER)
		for i in 6:
			_box(half, Vector3(w * 0.7, 0.003, 0.001), Vector3(s * w / 2, h * 0.32 - i * h * 0.12, -t / 2 - 0.0005), Color("#a9afbb"))


static func _put(root: Node3D, mesh: Mesh, at: Vector3, c: Color, glow := 0.0) -> void:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.position = at
	m.material_override = Toon.solid(c, false, glow)
	root.add_child(m)


static func _box(root: Node3D, size: Vector3, at: Vector3, c: Color, glow := 0.0) -> void:
	var m := BoxMesh.new()
	m.size = size
	_put(root, m, at, c, glow)


static func _tube(root: Node3D, at: Vector3, bottom: float, top: float, h: float, c: Color) -> void:
	var m := CylinderMesh.new()
	m.bottom_radius = bottom
	m.top_radius = top
	m.height = h
	m.radial_segments = 16
	m.rings = 0
	_put(root, m, at, c)


static func _ball(root: Node3D, at: Vector3, r: float, c: Color) -> void:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2
	m.radial_segments = 16
	m.rings = 8
	_put(root, m, at, c)
