# 九个地点的布局，按真实尺寸（米）。第三人称镜头在人身后，所以室内是四面墙 + 天花板。
# 坐标：x 向东（右），z 向南；北墙在 z=0，南墙在 z=size.y，西墙 x=0，东墙 x=size.x。
#
# props 里每一项是一个东西，k 是种类：
#   box      方块            box: Vector3(宽, 高, 深)  c: 颜色  y: 离地高度  r: 绕竖轴转几度
#   m        KayKit 模型     m: assets/models/kaykit/ 下的路径  s: 缩放  r: 转角
#   desk     课桌+椅子       r: 朝向（0 = 人面朝北坐）  chair: false 不要椅子
#   shelf    书架            w h d：宽高深  r: 0 = 书朝南
#   table    长桌            w d h  c
#   bench    长凳            w  r
#   door     墙上的门        wall: n/s/e/w  at: 沿墙的位置  to: 通往哪张地图
#   window   墙上的窗        wall  at  w  h  y
#   gate     室外出口（地上一块发光的地方 + 牌子）  w d  to
#   shop     商店门面（贴北墙）  w  c  text
#   building 楼              w d h  c  y: 底部高度（天台用负数）  win: 窗户颜色
#   fence    栏杆            a: Vector2  b: Vector2（两端）  h
#   tree     树              s
#   hoop     篮球架          r
#   lamp_post 路灯
# 通用：id（能查看的物件，剧本 物件：xxx 用）label（按钮上的名字）solid（false = 能穿过）
#       text（贴在上面的字）lamp（晚上这里亮灯）
# spots：某人在这张图里站哪。from：从某张图过来时站哪（没写用 spawn）。
# marks：过场走位用的位置名（剧本 > 站 / > 走 / > 看 用）。Vector3 的 y 是脚离地多高（讲台上、看台上）。
# wide_south：全景只从南边拍（北边是店面，镜头会卡在遮阳棚里）。
# extras：背景里的路人同学 {m: student_m/student_f, x, z, r, sit}，只在上学日白天出现。
extends RefCounted

const WOOD := Color("#b98a5a")
const NAVY := Color("#2b3356")


static func desks(xs: Array, zs: Array, special := {}) -> Array:
	var out := []
	for z in zs:
		for x in xs:
			var d := {"k": "desk", "x": x, "z": z}
			var key := Vector2(x, z)
			if special.has(key):
				d.merge(special[key], true)
			out.append(d)
	return out


static func _flat(list: Array) -> Array:
	var out := []
	for item in list:
		if item is Array:
			out.append_array(item)
		else:
			out.append(item)
	return out


# 一个东西在地面上占的范围（小地图、互动判定用）
static func footprint(p: Dictionary, size: Vector2) -> Rect2:
	var x: float = p.get("x", 0.0)
	var z: float = p.get("z", 0.0)
	match p.k:
		"box":
			var b: Vector3 = p.box
			var w := b.x
			var d := b.z
			if posmod(int(p.get("r", 0)), 180) == 90:
				w = b.z
				d = b.x
			return Rect2(x - w / 2, z - d / 2, w, d)
		"desk":
			if posmod(int(p.get("r", 0)), 180) == 90:
				return Rect2(x - 0.25, z - 0.33, 0.5, 0.66)
			return Rect2(x - 0.33, z - 0.25, 0.66, 0.5)
		"shelf", "table":
			var w: float = p.w
			var d: float = p.get("d", 0.4 if p.k == "shelf" else 0.9)
			if posmod(int(p.get("r", 0)), 180) == 90:
				return Rect2(x - d / 2, z - w / 2, d, w)
			return Rect2(x - w / 2, z - d / 2, w, d)
		"bench":
			var w: float = p.w
			if posmod(int(p.get("r", 0)), 180) == 90:
				return Rect2(x - 0.2, z - w / 2, 0.4, w)
			return Rect2(x - w / 2, z - 0.2, w, 0.4)
		"door":
			var at: float = p.get("at", 0.0)
			match p.wall:
				"box": return Rect2(x - 0.6, z, 1.2, 0.5)
				"n": return Rect2(at - 0.6, 0.0, 1.2, 0.5)
				"s": return Rect2(at - 0.6, size.y - 0.5, 1.2, 0.5)
				"w": return Rect2(0.0, at - 0.6, 0.5, 1.2)
				_: return Rect2(size.x - 0.5, at - 0.6, 0.5, 1.2)
		"gate":
			return Rect2(x - p.w / 2, z - p.d / 2, p.w, p.d)
		"shop":
			return Rect2(x - p.w / 2, 0.0, p.w, 1.2)
		"building":
			return Rect2(x - p.w / 2, z - p.d / 2, p.w, p.d)
		"hoop":
			return Rect2(x - 0.5, z - 0.5, 1.0, 1.0)
		"tree", "lamp_post":
			return Rect2(x - 0.3, z - 0.3, 0.6, 0.6)
		"fence":
			var a: Vector2 = p.a
			var b: Vector2 = p.b
			return Rect2(a, Vector2.ZERO).expand(b).grow(0.06)
		"m":
			var sc = p.get("s", 1.0)
			var k: float = sc.x if sc is Vector3 else sc
			var e: float = p.get("fp", 0.9 * k)
			return Rect2(x - e / 2, z - e / 2, e, e)
	return Rect2(x - 0.3, z - 0.3, 0.6, 0.6)


static var PLACES := {
	"classroom": {
		"size": Vector2(10, 8.6), "wall_h": 3.0, "floor": Color("#c49a6c"), "floor_tex": "wood",
		"wall": Color("#ddd3c0"), "ceiling": Color("#f2efe8"),
		"spawn": Vector2(9.0, 7.6), "from": {"corridor": Vector2(9.0, 7.6)},
		"spots": {"xiaoman": Vector2(4.4, 1.7), "zhouye": Vector2(8.7, 6.4)},
		"marks": {
			"黑板": Vector3(6.3, 0, 0), "黑板前": Vector3(6.3, 0.16, 0.5), "讲台边": Vector3(6.4, 0, 1.9), "讲台前": Vector3(5.0, 0, 1.9),
			"中间过道": Vector3(5.0, 0, 5.0), "过道前": Vector3(2.6, 0, 2.2), "过道后": Vector3(2.6, 0, 6.9),
			"右过道前": Vector3(7.4, 0, 2.2), "黑板右": Vector3(7.1, 0.16, 0.5), "前门": Vector3(9.2, 0, 1.6), "后门": Vector3(9.0, 0, 7.6),
			"名单桌": Vector3(6.7, 0, 4.75), "名单桌对面": Vector3(6.7, 0, 3.45),
			"我的座位": Vector3(1.9, 0, 7.35), "前桌": Vector3(1.9, 0, 6.05), "周野座位": Vector3(8.1, 0, 6.05),
		},
		"lights": [Vector2(3, 3), Vector2(7, 3), Vector2(3, 6.2), Vector2(7, 6.2)],
		"props": _flat([
			{"k": "box", "box": Vector3(4.2, 1.25, 0.06), "x": 5.0, "z": 0.04, "y": 0.85, "c": Color("#2f5d47"), "id": "blackboard", "label": "黑板", "solid": false},
			{"k": "box", "box": Vector3(4.4, 0.05, 0.12), "x": 5.0, "z": 0.1, "y": 0.82, "c": Color("#8c7a62"), "solid": false},
			{"k": "box", "box": Vector3(4.6, 0.16, 1.3), "x": 5.0, "z": 0.75, "c": Color("#a07a52"), "solid": false},
			{"k": "box", "box": Vector3(1.1, 1.0, 0.55), "x": 5.0, "z": 1.0, "y": 0.16, "c": Color("#8a6444")},
			{"k": "box", "box": Vector3(1.9, 1.1, 0.05), "x": 7.6, "z": 8.56, "y": 0.9, "c": Color("#e9a0a0"), "id": "birthday", "label": "生日墙", "solid": false, "text": "生日"},
			{"k": "box", "box": Vector3(3.6, 1.2, 0.45), "x": 3.2, "z": 8.35, "c": Color("#9aa7b5")},
			{"k": "window", "wall": "w", "at": 2.2, "w": 2.2, "h": 1.5, "y": 0.95},
			{"k": "window", "wall": "w", "at": 5.0, "w": 2.2, "h": 1.5, "y": 0.95},
			{"k": "window", "wall": "w", "at": 7.6, "w": 1.6, "h": 1.5, "y": 0.95},
			desks([1.9, 3.3, 6.7, 8.1], [3.0, 4.3, 5.6], {}),
			desks([1.9], [6.9], {Vector2(1.9, 6.9): {"id": "mydesk", "label": "我的座位"}}),
			desks([3.3, 6.7], [6.9], {}),
			{"k": "door", "wall": "e", "at": 7.6, "to": "corridor", "label": "走廊"},
			{"k": "door", "wall": "e", "at": 1.4, "to": "corridor", "label": "走廊"},
			{"k": "box", "box": Vector3(0.5, 0.3, 0.5), "x": 9.6, "z": 4.4, "y": 2.3, "c": Color("#3a3f4a"), "solid": false},
		]),
		"extras": [
			{"m": "student_m", "x": 3.3, "z": 3.45, "r": 180, "sit": true},
			{"m": "student_f", "x": 6.7, "z": 4.75, "r": 180, "sit": true},
			{"m": "student_f", "x": 8.1, "z": 3.45, "r": 180, "sit": true},
			{"m": "student_m", "x": 6.4, "z": 7.9, "r": -60},
		],
	},
	"corridor": {
		"size": Vector2(30, 4.6), "wall_h": 3.0, "floor": Color("#d6d0c2"), "floor_tex": "tile",
		"wall": Color("#e4dccb"), "ceiling": Color("#efece4"),
		"spawn": Vector2(15, 2.3),
		"from": {"classroom": Vector2(4, 1.1), "library": Vector2(11, 1.1), "cafeteria": Vector2(18, 1.1),
			"rooftop": Vector2(26, 1.1), "playground": Vector2(28.8, 2.3)},
		"spots": {"suwan": Vector2(7.6, 2.8)},
		"marks": {
			"走廊西": Vector3(1.4, 0, 2.0), "画架": Vector3(3.0, 0, 3.8), "画架前": Vector3(3.1, 0, 2.9), "画架旁": Vector3(2.0, 0, 3.6),
			"走廊中": Vector3(11.5, 0, 2.4), "走廊中东": Vector3(12.8, 0, 1.6), "公告栏旁": Vector3(6.4, 0, 2.4), "公告栏东": Vector3(7.8, 0, 2.2), "画架边": Vector3(4.4, 0, 1.7), "走廊东": Vector3(24.6, 0, 2.6),
			"楼梯口": Vector3(26.0, 0, 1.0), "门边左": Vector3(27.4, 0, 1.7), "门边右": Vector3(27.2, 0, 3.0), "操场门": Vector3(29.4, 0, 2.3),
		},
		"lights": [Vector2(5, 2.3), Vector2(15, 2.3), Vector2(25, 2.3)],
		"props": [
			{"k": "door", "wall": "n", "at": 4.0, "to": "classroom", "label": "教室"},
			{"k": "door", "wall": "n", "at": 11.0, "to": "library", "label": "图书馆"},
			{"k": "door", "wall": "n", "at": 18.0, "to": "cafeteria", "label": "食堂"},
			{"k": "door", "wall": "n", "at": 26.0, "to": "rooftop", "label": "楼梯·天台"},
			{"k": "door", "wall": "e", "at": 2.3, "to": "playground", "label": "操场"},
			{"k": "box", "box": Vector3(1.8, 1.1, 0.05), "x": 7.6, "z": 0.04, "y": 1.0, "c": Color("#e9d8a6"), "id": "notice", "label": "公告栏", "solid": false},
			{"k": "window", "wall": "s", "at": 3.0, "w": 2.4, "h": 1.4, "y": 1.0},
			{"k": "window", "wall": "s", "at": 7.5, "w": 2.4, "h": 1.4, "y": 1.0},
			{"k": "window", "wall": "s", "at": 12.0, "w": 2.4, "h": 1.4, "y": 1.0},
			{"k": "window", "wall": "s", "at": 16.5, "w": 2.4, "h": 1.4, "y": 1.0},
			{"k": "window", "wall": "s", "at": 21.0, "w": 2.4, "h": 1.4, "y": 1.0},
			{"k": "window", "wall": "s", "at": 25.5, "w": 2.4, "h": 1.4, "y": 1.0},
			{"k": "box", "box": Vector3(0.95, 0.7, 0.04), "x": 3.0, "z": 3.8, "y": 0.85, "c": Color("#f6f2e8")},
			{"k": "box", "box": Vector3(0.05, 1.7, 0.05), "x": 2.6, "z": 3.86, "c": Color("#8a6444"), "solid": false},
			{"k": "box", "box": Vector3(0.05, 1.7, 0.05), "x": 3.4, "z": 3.86, "c": Color("#8a6444"), "solid": false},
			{"k": "box", "box": Vector3(4.0, 1.8, 0.4), "x": 14.5, "z": 0.22, "c": Color("#8d98a6")},
			{"k": "m", "m": "furniture/cactus_medium_A", "x": 21.5, "z": 0.45, "s": 0.8, "solid": false},
		],
		"extras": [
			{"m": "student_f", "x": 13.0, "z": 3.6, "r": 150},
			{"m": "student_m", "x": 13.6, "z": 3.1, "r": -110},
			{"m": "student_m", "x": 22.5, "z": 1.0, "r": 20},
		],
	},
	"cafeteria": {
		"size": Vector2(16, 12), "wall_h": 3.6, "floor": Color("#e2d6be"), "floor_tex": "tile",
		"wall": Color("#d8b48a"), "ceiling": Color("#f0ebe0"),
		"spawn": Vector2(8, 10.8), "from": {"corridor": Vector2(8, 10.8)},
		"spots": {"xiaoman": Vector2(7.3, 5.6), "zhouye": Vector2(8.7, 5.6)},
		"marks": {
			"饮料机": Vector3(13.2, 0, 0.4), "饮料机前": Vector3(13.2, 0, 1.5), "饮料机外": Vector3(12.9, 0, 2.6), "饮料机左": Vector3(12.2, 0, 2.0), "饮料机右": Vector3(14.2, 0, 2.0),
			"食堂过道": Vector3(9.4, 0, 2.3), "食堂中间": Vector3(8.0, 0, 5.4), "食堂东角": Vector3(10.2, 0, 5.4), "食堂东南": Vector3(10.2, 0, 9.0), "食堂西南": Vector3(5.9, 0, 9.0), "食堂西角": Vector3(5.9, 0, 5.4),
			"桌北左": Vector3(7.4, 0, 6.3), "桌北右": Vector3(8.6, 0, 6.3), "桌南": Vector3(6.9, 0, 7.7),
		},
		"lights": [Vector2(4, 4), Vector2(12, 4), Vector2(4, 8.5), Vector2(12, 8.5)],
		"props": [
			{"k": "box", "box": Vector3(8.0, 1.0, 0.9), "x": 6.0, "z": 0.75, "c": Color("#b7bcc4"), "id": "counter", "label": "打饭窗口"},
			{"k": "box", "box": Vector3(8.0, 0.08, 0.5), "x": 6.0, "z": 0.65, "y": 1.6, "c": Color("#e9e2d2"), "solid": false},
			{"k": "box", "box": Vector3(6.0, 1.0, 0.05), "x": 6.0, "z": 0.03, "y": 2.0, "c": Color("#3d4a3e"), "solid": false, "text": "今日菜单"},
			{"k": "box", "box": Vector3(1.0, 1.85, 0.8), "x": 13.2, "z": 0.45, "c": Color("#d9534f"), "id": "drink", "label": "饮料机"},
			{"k": "box", "box": Vector3(0.8, 0.9, 0.04), "x": 13.2, "z": 0.87, "y": 0.75, "c": Color("#ffe9b0"), "solid": false, "glow": 0.6},
			{"k": "table", "x": 4.0, "z": 4.0, "w": 3.2, "d": 0.9}, {"k": "bench", "x": 4.0, "z": 3.3, "w": 3.0}, {"k": "bench", "x": 4.0, "z": 4.7, "w": 3.0},
			{"k": "table", "x": 12.0, "z": 4.0, "w": 3.2, "d": 0.9}, {"k": "bench", "x": 12.0, "z": 3.3, "w": 3.0}, {"k": "bench", "x": 12.0, "z": 4.7, "w": 3.0},
			{"k": "table", "x": 8.0, "z": 7.0, "w": 3.2, "d": 0.9}, {"k": "bench", "x": 8.0, "z": 6.3, "w": 3.0}, {"k": "bench", "x": 8.0, "z": 7.7, "w": 3.0},
			{"k": "table", "x": 3.5, "z": 8.6, "w": 3.2, "d": 0.9}, {"k": "bench", "x": 3.5, "z": 7.9, "w": 3.0}, {"k": "bench", "x": 3.5, "z": 9.3, "w": 3.0},
			{"k": "table", "x": 12.5, "z": 8.6, "w": 3.2, "d": 0.9}, {"k": "bench", "x": 12.5, "z": 7.9, "w": 3.0}, {"k": "bench", "x": 12.5, "z": 9.3, "w": 3.0},
			{"k": "window", "wall": "e", "at": 3.5, "w": 2.6, "h": 1.6, "y": 1.0},
			{"k": "window", "wall": "e", "at": 7.5, "w": 2.6, "h": 1.6, "y": 1.0},
			{"k": "window", "wall": "w", "at": 5.5, "w": 2.6, "h": 1.6, "y": 1.0},
			{"k": "door", "wall": "s", "at": 8.0, "to": "corridor", "label": "走廊"},
			{"k": "m", "m": "restaurant/plate", "x": 4.0, "z": 4.0, "y": 0.75, "s": 0.5, "solid": false},
			{"k": "m", "m": "restaurant/plate", "x": 12.4, "z": 8.6, "y": 0.75, "s": 0.5, "solid": false},
		],
		"extras": [
			{"m": "student_m", "x": 3.2, "z": 3.3, "r": 0, "sit": true},
			{"m": "student_f", "x": 4.6, "z": 4.7, "r": 180, "sit": true},
			{"m": "student_f", "x": 12.2, "z": 9.3, "r": 180, "sit": true},
			{"m": "student_m", "x": 5.0, "z": 1.7, "r": 180},
		],
	},
	"library": {
		"size": Vector2(16, 12), "wall_h": 3.4, "floor": Color("#a8805e"), "floor_tex": "wood",
		"wall": Color("#d9c8a8"), "ceiling": Color("#efe8da"),
		"spawn": Vector2(8, 10.8), "from": {"corridor": Vector2(8, 10.8)},
		"spots": {"tingyu": Vector2(12.4, 8.1)},
		"marks": {
			"听雨座位": Vector3(12.5, 0, 5.85), "对面座位": Vector3(12.5, 0, 7.35), "桌边": Vector3(10.7, 0, 6.6), "窗": Vector3(16.0, 0, 6.6),
			"书架": Vector3(13.8, 0, 0.3), "书架前": Vector3(13.4, 0, 1.4), "书架旁": Vector3(14.4, 0, 1.4), "图书馆门口": Vector3(8.0, 0, 10.6), "馆中间": Vector3(10.4, 0, 9.2),
		},
		"lights": [Vector2(4, 4), Vector2(12, 4), Vector2(4, 8.5), Vector2(12, 8.5)],
		"props": [
			{"k": "shelf", "x": 2.4, "z": 0.25, "w": 3.6, "h": 2.4, "id": "shelf", "label": "书架"},
			{"k": "shelf", "x": 6.2, "z": 0.25, "w": 3.6, "h": 2.4},
			{"k": "shelf", "x": 10.0, "z": 0.25, "w": 3.6, "h": 2.4},
			{"k": "shelf", "x": 13.8, "z": 0.25, "w": 3.2, "h": 2.4},
			{"k": "shelf", "x": 3.4, "z": 3.0, "w": 4.2, "h": 1.9, "d": 0.6, "two": true},
			{"k": "shelf", "x": 9.6, "z": 3.0, "w": 4.2, "h": 1.9, "d": 0.6, "two": true},
			{"k": "table", "x": 4.0, "z": 7.0, "w": 2.8, "d": 1.1, "c": Color("#8a6444")},
			{"k": "table", "x": 8.4, "z": 7.0, "w": 2.8, "d": 1.1, "c": Color("#8a6444")},
			{"k": "table", "x": 12.6, "z": 6.6, "w": 2.4, "d": 1.1, "c": Color("#8a6444")},
			{"k": "table", "x": 4.0, "z": 9.4, "w": 2.8, "d": 1.1, "c": Color("#8a6444")},
			{"k": "bench", "x": 4.0, "z": 6.25, "w": 2.4}, {"k": "bench", "x": 8.4, "z": 7.75, "w": 2.4},
			{"k": "bench", "x": 12.6, "z": 5.85, "w": 2.0}, {"k": "bench", "x": 12.6, "z": 7.35, "w": 2.0},
			{"k": "m", "m": "furniture/book_set", "x": 12.2, "z": 6.6, "y": 0.75, "s": 0.4, "solid": false},
			{"k": "m", "m": "furniture/lamp_table", "x": 13.4, "z": 6.4, "y": 0.75, "s": 0.35, "solid": false},
			{"k": "window", "wall": "e", "at": 5.0, "w": 2.6, "h": 1.8, "y": 0.9},
			{"k": "window", "wall": "e", "at": 8.6, "w": 2.6, "h": 1.8, "y": 0.9},
			{"k": "door", "wall": "s", "at": 8.0, "to": "corridor", "label": "走廊"},
			{"k": "box", "box": Vector3(1.8, 1.0, 0.7), "x": 13.6, "z": 10.6, "c": Color("#7a5a40")},
		],
		"extras": [
			{"m": "student_f", "x": 3.4, "z": 6.35, "r": 0, "sit": true},
			{"m": "student_m", "x": 8.9, "z": 7.65, "r": 180, "sit": true},
		],
	},
	"playground": {
		"size": Vector2(40, 28), "outdoor": true, "floor": Color("#8fae72"), "floor_tex": "grass",
		"ground": Color("#7d9a64"),
		"spawn": Vector2(20, 3.8), "from": {"corridor": Vector2(20, 3.8)},
		"spots": {"dazhuang": Vector2(31.5, 9.5)},
		"marks": {
			"器材箱北": Vector3(13.7, 0, 7.0), "器材箱": Vector3(15, 0, 12), "器材箱左": Vector3(13.7, 0, 12.6), "器材箱右": Vector3(16.3, 0, 12.6),
			"跑道左": Vector3(13.2, 0, 19.0), "跑道右": Vector3(14.8, 0, 19.0),
			"看台左": Vector3(6.4, 0, 9.25), "看台右": Vector3(7.6, 0, 9.25), "看台前": Vector3(7.0, 0, 11.0),
			"篮筐": Vector3(37.4, 0, 9.5), "罚球线": Vector3(33.2, 0, 9.5), "篮下": Vector3(36.0, 0, 11.2), "球场中": Vector3(31.0, 0, 10.6), "球场西": Vector3(27.6, 0, 12.4),
			"场边左": Vector3(31.0, 0, 14.9), "场边右": Vector3(32.1, 0, 14.9),
		},
		"props": [
			{"k": "building", "x": 20, "z": -4.0, "w": 44, "d": 8, "h": 13, "c": Color("#e8e0d0"), "win": Color("#9ec3df")},
			{"k": "gate", "x": 20, "z": 0.6, "w": 3.0, "d": 1.2, "to": "corridor", "label": "教学楼"},
			{"k": "box", "box": Vector3(36, 0.03, 5.0), "x": 20, "z": 21.5, "c": Color("#c0644a"), "solid": false},
			{"k": "box", "box": Vector3(36, 0.035, 0.08), "x": 20, "z": 20.3, "c": Color("#f4f1ea"), "solid": false},
			{"k": "box", "box": Vector3(36, 0.035, 0.08), "x": 20, "z": 21.5, "c": Color("#f4f1ea"), "solid": false},
			{"k": "box", "box": Vector3(36, 0.035, 0.08), "x": 20, "z": 22.7, "c": Color("#f4f1ea"), "solid": false},
			{"k": "box", "box": Vector3(13, 0.03, 9), "x": 31.5, "z": 9.5, "c": Color("#c98d5a"), "solid": false},
			{"k": "box", "box": Vector3(13, 0.035, 0.08), "x": 31.5, "z": 5.0, "c": Color("#f4f1ea"), "solid": false},
			{"k": "box", "box": Vector3(13, 0.035, 0.08), "x": 31.5, "z": 14.0, "c": Color("#f4f1ea"), "solid": false},
			{"k": "bench", "x": 31.5, "z": 14.9, "w": 2.6},
			{"k": "hoop", "x": 25.6, "z": 9.5, "r": 90},
			{"k": "hoop", "x": 37.4, "z": 9.5, "r": -90, "id": "hoop", "label": "篮筐"},
			{"k": "box", "box": Vector3(8, 0.45, 1.0), "x": 7, "z": 9.0, "c": Color("#8d6a4f"), "id": "stands", "label": "看台"},
			{"k": "box", "box": Vector3(8, 0.9, 1.0), "x": 7, "z": 8.0, "c": Color("#7b5b43")},
			{"k": "box", "box": Vector3(8, 1.35, 1.0), "x": 7, "z": 7.0, "c": Color("#6b4d38")},
			{"k": "m", "m": "restaurant/crate", "x": 15.0, "z": 12.0, "s": 0.55, "label": "器材箱", "id": "gear", "fp": 1.1},
			{"k": "tree", "x": 2, "z": 16, "s": 1.2}, {"k": "tree", "x": 2, "z": 24, "s": 1.0},
			{"k": "tree", "x": 38, "z": 18, "s": 1.1}, {"k": "tree", "x": 38, "z": 25, "s": 1.3},
			{"k": "tree", "x": 12, "z": 27, "s": 1.0}, {"k": "tree", "x": 28, "z": 27, "s": 1.2},
			{"k": "fence", "a": Vector2(0, 0), "b": Vector2(0, 28), "h": 2.2},
			{"k": "fence", "a": Vector2(40, 0), "b": Vector2(40, 28), "h": 2.2},
			{"k": "fence", "a": Vector2(0, 28), "b": Vector2(40, 28), "h": 2.2},
		],
	},
	"rooftop": {
		"size": Vector2(16, 12), "outdoor": true, "floor": Color("#b6b6be"), "floor_tex": "concrete",
		"ground": Color("#6f7d6a"), "ground_y": -14.0, "sea": true,
		"spawn": Vector2(2.6, 4.2), "from": {"corridor": Vector2(2.6, 4.2)},
		"spots": {"zhouye": Vector2(8.6, 10.6)},
		"marks": {
			"天台西边": Vector3(2.6, 0, 7.0), "天台中间": Vector3(6.4, 0, 9.6), "栏杆左": Vector3(7.7, 0, 11.42), "栏杆右": Vector3(8.9, 0, 11.42),
			"海": Vector3(8.3, 0, 40),
			"楼梯口": Vector3(2.6, 0, 4.3), "长椅左": Vector3(7.3, 0, 8.0), "长椅中": Vector3(8.0, 0, 8.0), "长椅右": Vector3(8.7, 0, 8.0), "长椅前": Vector3(8.0, 0, 9.6),
		},
		"props": [
			{"k": "box", "box": Vector3(3.2, 2.8, 3.0), "x": 2.6, "z": 1.6, "c": Color("#c7c4bc")},
			{"k": "box", "box": Vector3(3.4, 0.15, 3.2), "x": 2.6, "z": 1.6, "y": 2.8, "c": Color("#9a978f")},
			{"k": "door", "wall": "box", "x": 2.6, "z": 3.12, "to": "corridor", "label": "楼梯"},
			{"k": "fence", "a": Vector2(0.1, 11.9), "b": Vector2(15.9, 11.9), "h": 1.5, "id": "fence", "label": "栏杆"},
			{"k": "fence", "a": Vector2(0.1, 0.1), "b": Vector2(0.1, 11.9), "h": 1.5},
			{"k": "fence", "a": Vector2(15.9, 0.1), "b": Vector2(15.9, 11.9), "h": 1.5},
			{"k": "fence", "a": Vector2(4.4, 0.1), "b": Vector2(15.9, 0.1), "h": 1.5},
			{"k": "m", "m": "city/watertower", "x": 13.2, "z": 2.8, "s": 4.5, "label": "水塔", "fp": 2.4},
			{"k": "box", "box": Vector3(2.6, 1.2, 1.4), "x": 9.0, "z": 1.2, "c": Color("#9aa0a6")},
			{"k": "bench", "x": 8.0, "z": 8.0, "w": 2.2, "id": "bench", "label": "长椅"},
			{"k": "building", "x": -16, "z": -8, "w": 14, "d": 12, "h": 30, "y": -14, "c": Color("#c9c3b8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 34, "z": -4, "w": 12, "d": 14, "h": 26, "y": -14, "c": Color("#b8c2c8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 8, "z": -26, "w": 20, "d": 10, "h": 22, "y": -14, "c": Color("#d8cfc0"), "win": Color("#a8c4dc")},
			{"k": "building", "x": -24, "z": 18, "w": 10, "d": 10, "h": 12, "y": -14, "c": Color("#d4c2a8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 40, "z": 20, "w": 12, "d": 10, "h": 10, "y": -14, "c": Color("#c8d0c0"), "win": Color("#a8c4dc")},
			# 楼下的城区：从天台往南看，一直铺到海边
			{"k": "building", "x": -71, "z": 42, "w": 10, "d": 11, "h": 7.0, "y": -14, "c": Color("#c9c3b8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": -47, "z": 39, "w": 9, "d": 11, "h": 8.0, "y": -14, "c": Color("#b8c2c8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": -22, "z": 41, "w": 14, "d": 10, "h": 5.0, "y": -14, "c": Color("#d8cfc0"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 8, "z": 41, "w": 9, "d": 10, "h": 6.5, "y": -14, "c": Color("#c9c3b8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 32, "z": 42, "w": 13, "d": 10, "h": 4.0, "y": -14, "c": Color("#c8d0c0"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 61, "z": 48, "w": 15, "d": 12, "h": 5.0, "y": -14, "c": Color("#c9c3b8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 85, "z": 45, "w": 13, "d": 8, "h": 8.0, "y": -14, "c": Color("#b8c2c8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": -74, "z": 64, "w": 13, "d": 12, "h": 5.0, "y": -14, "c": Color("#d4c2a8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": -44, "z": 69, "w": 13, "d": 11, "h": 7.0, "y": -14, "c": Color("#c9c3b8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": -23, "z": 64, "w": 13, "d": 8, "h": 4.0, "y": -14, "c": Color("#d8cfc0"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 5, "z": 70, "w": 13, "d": 12, "h": 8.0, "y": -14, "c": Color("#cfc4cc"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 29, "z": 71, "w": 14, "d": 9, "h": 9.5, "y": -14, "c": Color("#c9c3b8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 47, "z": 66, "w": 12, "d": 11, "h": 6.5, "y": -14, "c": Color("#c9c3b8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 75, "z": 66, "w": 14, "d": 12, "h": 5.0, "y": -14, "c": Color("#b8c2c8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": -73, "z": 86, "w": 12, "d": 10, "h": 8.0, "y": -14, "c": Color("#c8d0c0"), "win": Color("#a8c4dc")},
			{"k": "building", "x": -49, "z": 87, "w": 14, "d": 9, "h": 6.5, "y": -14, "c": Color("#d4c2a8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": -30, "z": 86, "w": 14, "d": 8, "h": 6.5, "y": -14, "c": Color("#cfc4cc"), "win": Color("#a8c4dc")},
			{"k": "building", "x": -3, "z": 86, "w": 14, "d": 10, "h": 6.5, "y": -14, "c": Color("#c9c3b8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 20, "z": 95, "w": 10, "d": 10, "h": 8.0, "y": -14, "c": Color("#c9c3b8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 43, "z": 90, "w": 11, "d": 10, "h": 7.0, "y": -14, "c": Color("#c8d0c0"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 60, "z": 91, "w": 9, "d": 10, "h": 4.0, "y": -14, "c": Color("#d4c2a8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 82, "z": 91, "w": 14, "d": 10, "h": 8.0, "y": -14, "c": Color("#d8cfc0"), "win": Color("#a8c4dc")},
			{"k": "building", "x": -67, "z": 119, "w": 15, "d": 9, "h": 4.0, "y": -14, "c": Color("#d8cfc0"), "win": Color("#a8c4dc")},
			{"k": "building", "x": -54, "z": 116, "w": 11, "d": 12, "h": 9.5, "y": -14, "c": Color("#c9c3b8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": -34, "z": 124, "w": 16, "d": 12, "h": 5.0, "y": -14, "c": Color("#b8c2c8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": -14, "z": 117, "w": 13, "d": 11, "h": 9.5, "y": -14, "c": Color("#c9c3b8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 13, "z": 119, "w": 12, "d": 11, "h": 7.0, "y": -14, "c": Color("#d4c2a8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 26, "z": 119, "w": 15, "d": 11, "h": 5.0, "y": -14, "c": Color("#cfc4cc"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 52, "z": 119, "w": 16, "d": 9, "h": 4.0, "y": -14, "c": Color("#d8cfc0"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 70, "z": 120, "w": 12, "d": 12, "h": 5.0, "y": -14, "c": Color("#c9c3b8"), "win": Color("#a8c4dc")},
			{"k": "building", "x": 92, "z": 120, "w": 11, "d": 10, "h": 4.0, "y": -14, "c": Color("#b8c2c8"), "win": Color("#a8c4dc")},
		],
	},
	"road": {
		"size": Vector2(40, 12), "outdoor": true, "wide_south": true, "floor": Color("#a7a7ae"), "floor_tex": "paving",
		"ground": Color("#5e6066"),
		"spawn": Vector2(20, 2.6),
		"from": {"mall": Vector2(38.2, 2.2), "bedroom": Vector2(1.8, 2.2)},
		"spots": {"xiaoman": Vector2(15.5, 2.2), "zhouye": Vector2(23.6, 1.8)},
		"marks": {
			"便利店": Vector3(22.0, 0, 0.0), "店门口": Vector3(22.0, 0, 1.0), "店前左": Vector3(20.8, 0, 2.0), "店前右": Vector3(22.4, 0, 2.0), "长凳左": Vector3(17.9, 0, 0.6), "长凳右": Vector3(18.9, 0, 0.6), "广告牌": Vector3(24.0, 0, 13.9),
			"路东里": Vector3(16.5, 0, 1.8), "路东外": Vector3(16.5, 0, 2.7), "路西里": Vector3(6.5, 0, 1.8), "路西外": Vector3(6.5, 0, 2.7), "小区门口": Vector3(2.6, 0, 2.0), "路最东": Vector3(28.0, 0, 2.2),
			"路灯": Vector3(9.0, 0, 0.6), "灯下左": Vector3(8.2, 0, 1.8), "灯下右": Vector3(9.8, 0, 1.8), "猫": Vector3(11.6, 0, 0.9), "猫前": Vector3(11.6, 0, 2.0), "花坛东": Vector3(14.2, 0, 1.8),
		},
		"props": [
			{"k": "box", "box": Vector3(40, 0.02, 5.6), "x": 20, "z": 6.2, "c": Color("#4a4c54"), "solid": false},
			{"k": "box", "box": Vector3(1.6, 0.025, 0.14), "x": 4, "z": 6.2, "c": Color("#e8e4da"), "solid": false},
			{"k": "box", "box": Vector3(1.6, 0.025, 0.14), "x": 10, "z": 6.2, "c": Color("#e8e4da"), "solid": false},
			{"k": "box", "box": Vector3(1.6, 0.025, 0.14), "x": 16, "z": 6.2, "c": Color("#e8e4da"), "solid": false},
			{"k": "box", "box": Vector3(1.6, 0.025, 0.14), "x": 28, "z": 6.2, "c": Color("#e8e4da"), "solid": false},
			{"k": "box", "box": Vector3(1.6, 0.025, 0.14), "x": 34, "z": 6.2, "c": Color("#e8e4da"), "solid": false},
			{"k": "box", "box": Vector3(4.0, 0.025, 5.4), "x": 22, "z": 6.2, "c": Color("#5a5c64"), "solid": false, "stripes": true},
			{"k": "building", "x": 6, "z": -4, "w": 10, "d": 8, "h": 9, "c": Color("#d8c8b0"), "win": Color("#ffe4a8")},
			{"k": "building", "x": 13.5, "z": -4, "w": 5, "d": 8, "h": 12, "c": Color("#b8b0c8"), "win": Color("#ffe4a8")},
			{"k": "building", "x": 22, "z": -4, "w": 10, "d": 8, "h": 4.2, "c": Color("#f2f2ee"), "win": Color("#fff6d8"), "id": "store", "label": "便利店", "text": "便利店", "sign": Color("#3fa38f")},
			{"k": "building", "x": 32, "z": -4, "w": 8, "d": 8, "h": 10, "c": Color("#c8b8a8"), "win": Color("#ffe4a8")},
			{"k": "building", "x": 38.5, "z": -4, "w": 5, "d": 8, "h": 7, "c": Color("#d0c8b8"), "win": Color("#ffe4a8")},
			{"k": "building", "x": 8, "z": 18, "w": 16, "d": 8, "h": 8, "c": Color("#c8c0b0"), "win": Color("#ffe4a8")},
			{"k": "building", "x": 30, "z": 18, "w": 18, "d": 8, "h": 11, "c": Color("#bcb8c4"), "win": Color("#ffe4a8")},
			{"k": "bench", "x": 18.4, "z": 0.6, "w": 2.2},
			{"k": "box", "box": Vector3(6.4, 1.9, 0.08), "x": 24, "z": 13.9, "y": 2.6, "c": Color("#2f5f96"), "solid": false, "glow": 0.5, "text": "坐火车，去远方"},
			{"k": "lamp_post", "x": 9, "z": 0.6, "lamp": true}, {"k": "lamp_post", "x": 31, "z": 0.6, "lamp": true},
			{"k": "lamp_post", "x": 20, "z": 11.4, "lamp": true},
			{"k": "tree", "x": 4, "z": 11.2, "s": 0.8}, {"k": "tree", "x": 14, "z": 11.2, "s": 0.8}, {"k": "tree", "x": 27, "z": 11.2, "s": 0.8}, {"k": "tree", "x": 36, "z": 11.2, "s": 0.8},
			{"k": "box", "box": Vector3(0.55, 0.3, 0.32), "x": 11.6, "z": 0.9, "c": Color("#e08a3a"), "id": "cat", "label": "猫", "solid": false},
			{"k": "box", "box": Vector3(0.7, 0.45, 0.5), "x": 12.4, "z": 0.6, "c": Color("#b39167")},
			{"k": "m", "m": "city/car_sedan", "x": 8, "z": 4.6, "s": 5.0, "r": 90, "fp": 2.0},
			{"k": "m", "m": "city/car_hatchback", "x": 33, "z": 7.9, "s": 5.0, "r": -90, "fp": 2.0},
			{"k": "gate", "x": 39.2, "z": 2.2, "w": 1.2, "d": 3.0, "to": "mall", "label": "商场"},
			{"k": "gate", "x": 0.8, "z": 2.2, "w": 1.2, "d": 3.0, "to": "bedroom", "label": "回家"},
		],
	},
	"mall": {
		"size": Vector2(24, 14), "wide_south": true, "wall_h": 5.0, "floor": Color("#bfbfcc"), "floor_tex": "marble",
		"wall": Color("#c9c0d8"), "ceiling": Color("#ece8f2"),
		"spawn": Vector2(12, 12.6), "from": {"road": Vector2(12, 12.6)},
		"spots": {"xiaoman": Vector2(5, 2.9), "tingyu": Vector2(12, 2.9), "suwan": Vector2(19.2, 3.4)},
		"marks": {
			"奶茶店": Vector3(4.6, 0, 0.8), "奶茶前左": Vector3(4.0, 0, 2.3), "奶茶前右": Vector3(5.2, 0, 2.3), "商场西": Vector3(6.9, 0, 3.4), "书店": Vector3(12.6, 0, 0.8), "书店前": Vector3(12.6, 0, 2.4), "书店旁": Vector3(13.6, 0, 2.6),
			"书架": Vector3(10.2, 0, 4.6), "书架后左": Vector3(9.7, 0, 3.6), "书架后右": Vector3(10.8, 0, 3.6), "打折筐": Vector3(15.5, 0, 2.0), "筐前左": Vector3(15.0, 0, 3.2), "筐前右": Vector3(16.2, 0, 3.2),
			"沙发左": Vector3(14.6, 0, 8.1), "沙发右": Vector3(15.4, 0, 8.1), "沙发前": Vector3(15.0, 0, 9.8), "沙发旁": Vector3(16.8, 0, 9.0), "商场入口": Vector3(12.0, 0, 11.6),
		},
		"lights": [Vector2(6, 5), Vector2(18, 5), Vector2(6, 10), Vector2(18, 10)],
		"props": [
			{"k": "shop", "x": 5, "w": 5.6, "c": Color("#e0a458"), "text": "奶茶", "id": "tea", "label": "奶茶店"},
			{"k": "shop", "x": 12, "w": 5.6, "c": Color("#5b8e7d"), "text": "书店", "id": "books", "label": "书店"},
			{"k": "shop", "x": 19, "w": 5.6, "c": Color("#bc5f8a"), "text": "娃娃机", "id": "claw", "label": "娃娃机"},
			{"k": "shelf", "x": 10.2, "z": 4.6, "w": 2.2, "h": 1.7, "d": 0.5, "two": true},
			{"k": "box", "box": Vector3(1.3, 0.8, 0.7), "x": 15.5, "z": 2.0, "c": Color("#4cb5b0"), "text": "颜料七折"},
			{"k": "m", "m": "furniture/couch_pillows", "x": 9.0, "z": 8.0, "s": 0.75, "label": "长椅", "id": "seat", "fp": 2.2},
			{"k": "m", "m": "furniture/cactus_medium_A", "x": 12.0, "z": 8.0, "s": 1.3, "solid": true},
			{"k": "m", "m": "furniture/couch_pillows", "x": 15.0, "z": 8.0, "s": 0.75, "fp": 2.2},
			{"k": "box", "box": Vector3(0.6, 5.0, 0.6), "x": 3.0, "z": 9.0, "c": Color("#d8d2e2")},
			{"k": "box", "box": Vector3(0.6, 5.0, 0.6), "x": 21.0, "z": 9.0, "c": Color("#d8d2e2")},
			{"k": "door", "wall": "s", "at": 12.0, "to": "road", "label": "出口"},
			{"k": "window", "wall": "s", "at": 5.0, "w": 5.0, "h": 2.6, "y": 0.4},
			{"k": "window", "wall": "s", "at": 19.0, "w": 5.0, "h": 2.6, "y": 0.4},
		],
		"weekend_extras": [
			{"m": "student_f", "x": 6.4, "z": 6.0, "r": 200},
			{"m": "student_m", "x": 17.0, "z": 11.0, "r": 30},
			{"m": "student_f", "x": 9.4, "z": 8.1, "r": 0, "sit": true},
		],
	},
	"bedroom": {
		"size": Vector2(5.6, 4.8), "wall_h": 2.6, "floor": Color("#c4ab8a"), "floor_tex": "wood",
		"wall": Color("#e6dcc8"), "ceiling": Color("#f2ede4"),
		"spawn": Vector2(2.9, 3.6), "from": {"road": Vector2(2.9, 3.9)},
		"lights": [Vector2(2.8, 2.4)],
		"marks": {
			"床边": Vector3(1.6, 0, 1.9), "书桌": Vector3(4.4, 0, 0.4), "书桌前": Vector3(4.4, 0, 1.2), "书架": Vector3(2.4, 0, 0.3), "书架前": Vector3(2.4, 0, 1.2),
			"窗": Vector3(3.4, 0, 0), "窗前": Vector3(3.25, 0, 0.9), "房门": Vector3(2.9, 0, 4.8), "门前": Vector3(2.9, 0, 3.9), "房间中": Vector3(3.0, 0, 2.4),
		},
		"props": [
			{"k": "m", "m": "furniture/bed_single_A", "x": 0.95, "z": 1.7, "s": 0.95, "id": "bed", "label": "床", "fp": 1.5},
			{"k": "m", "m": "furniture/cabinet_small", "x": 2.4, "z": 0.3, "s": 0.85, "id": "diary", "label": "书架", "fp": 0.85},
			{"k": "m", "m": "furniture/book_set", "x": 2.4, "z": 0.3, "y": 0.86, "s": 0.5, "solid": false},
			{"k": "table", "x": 4.4, "z": 0.45, "w": 1.6, "d": 0.65, "h": 0.74, "c": Color("#c9a77c"), "id": "study", "label": "书桌"},
			{"k": "m", "m": "furniture/chair_A_wood", "x": 4.4, "z": 1.25, "s": 0.7, "r": 180, "fp": 0.5},
			{"k": "m", "m": "furniture/lamp_table", "x": 5.0, "z": 0.3, "y": 0.74, "s": 0.32, "solid": false, "lamp": true},
			{"k": "m", "m": "furniture/rug_rectangle_A", "x": 3.2, "z": 2.8, "s": 0.8, "solid": false},
			{"k": "window", "wall": "n", "at": 3.6, "w": 1.6, "h": 1.2, "y": 1.0},
			{"k": "door", "wall": "s", "at": 2.9, "to": "road", "label": "出门"},
		],
	},
}
