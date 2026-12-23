# 九个地点的布局，按真实尺寸（米）。第三人称镜头在人身后，所以室内是四面墙 + 天花板。
# 坐标：x 向东（右），z 向南；北墙在 z=0，南墙在 z=size.y，西墙 x=0，东墙 x=size.x。
#
# props 里每一项是一个东西，k 是种类：
#   box      方块            box: Vector3(宽, 高, 深)  c: 颜色  y: 离地高度  r: 绕竖轴转几度
#   m        现成模型        m: assets/models/kaykit/ 下的路径，或 kenney/名字（assets/models/kenney/，默认放大 2 倍）
#                            城市包是 kenney/commercial/、roads/、industrial/ 下的（默认放大 9 倍，正面朝南）
#                            s: 缩放  r: 转角  wall: true 挡镜头（楼）  shadow: false 不投影（远处的楼）
#   desk     课桌+椅子       r: 朝向（0 = 人面朝北坐）  chair: false 不要椅子
#   shelf    书架            w h d：宽高深  r: 0 = 书朝南
#   table    长桌            w d h  c
#   bench    长凳            w  r  face: 只能坐一面时人朝哪（度数，0 朝南）
#   door     墙上的门        wall: n/s/e/w  at: 沿墙的位置  to: 通往哪张地图
#   window   墙上的窗        wall  at  w  h  y  curtain: 窗帘颜色（不写就没有）
#   gate     室外出口（地上一块发光的地方 + 牌子）  w d  to
#   shop     商店门面（贴北墙）  w  c  text  kind: tea / books / claw
#   building 楼              w d h  c  y: 底部高度（天台用负数）  ground: 底层是 window 窗（默认）/ shops 卷帘门
#   fence    栏杆            a: Vector2  b: Vector2（两端）  h
#   tree     树              s
#   hoop     篮球架          r
#   lamp_post 路灯
#   bed / cabinet / sofa / planter(花坛)  w d；cabinet 还有 h。chair / pot(大盆栽) / tank(水箱) / cat
#   decor    只是好看的小东西（吊扇、挂钟、纸、盆栽……）  d: 哪一种（见 place_builder.gd 的 _decor 和 scenery.gd 的 decor）  x y z  r
# 通用：id（能查看的物件，剧本 物件：xxx 用）label（按钮上的名字）solid（false = 能穿过）
#       text（贴在上面的字）lamp（晚上这里亮灯）seat（能坐，坐下的人朝哪几个方向，度数）
# 能坐的东西（课桌椅、长凳、沙发、椅子、床、写了 seat 的）上坐下时，人会自动对正座位（place_builder.gd 的 seat_yaw）。
# spots：某人在这张图里站哪。seated：spots 里哪几个人是坐着的（坐在 spots 那个位置的座位上）。from：从某张图过来时站哪（没写用 spawn）。
# marks：过场走位用的位置名（剧本 > 站 / > 走 / > 看 用）。Vector3 的 y 是脚离地多高（讲台上、看台上）。
# wide_south：全景只从南边拍（北边是店面，镜头会卡在遮阳棚里）。
# dado：墙下半截刷漆的颜色（不写就没有）。
# extras：背景里的路人同学 {m: student_m/student_f, x, z, r, sit}，只在上学日白天出现。
#         剧本写 > 路人 来 的时候，晚上、周末也会照这个样子请过来。
# crowds：人多的大场面用的路人 {名字: [和 extras 一样]}。剧本写 > 路人 来 名字，就换成这一群（播完换回平时的）。
extends RefCounted

const KENNEY_SCALE := 2.0   # Kenney 家具大约是真实尺寸的一半
const CITY_SCALE := 9.0     # Kenney 城市包：一格约 9 米，一层楼约 3.6 米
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


# 现成模型放大几倍
static func model_scale(p: Dictionary):
	if p.has("s"):
		return p.s
	if p.m.begins_with("kenney/"):
		return CITY_SCALE if p.m.count("/") > 1 else KENNEY_SCALE
	return 1.0


# 一排远处的楼（天台往下看的城区）：在 z 这一行从 x0 摆到 x1，楼型、间距、朝向随机，固定种子每次都一样
static func town(z: float, x0: float, x1: float, y: float, models: Array, scale: float, seed: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var out := []
	var x := x0 + rng.randf_range(0, 8)
	while x < x1:
		out.append({"k": "m", "m": "kenney/commercial/" + models[rng.randi() % models.size()], "x": x, "z": z + rng.randf_range(-2.5, 2.5),
			"y": y, "s": scale, "r": 90 * rng.randi_range(0, 3), "solid": false, "shadow": false})
		x += rng.randf_range(15, 23) * scale / 9.0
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
		"shelf", "table", "bed", "cabinet", "sofa", "planter":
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
			# 按模型真实的大小算：放大、转过以后在地上占的那一块
			var sc = model_scale(p)
			var k: Vector3 = sc if sc is Vector3 else Vector3.ONE * sc
			var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(p.get("r", 0.0))) * Basis.from_scale(k), Vector3(x, 0, z))
			var a: AABB = xf * model_box(p.m)
			return Rect2(a.position.x, a.position.z, a.size.x, a.size.z)
	return Rect2(x - 0.3, z - 0.3, 0.6, 0.6)


# 现成模型没放大、没转的时候有多大（第一次用到时读一下模型，之后记住）
static var _model_boxes := {}


static func model_box(path: String) -> AABB:
	if not _model_boxes.has(path):
		var builder = load("res://scripts/place_builder.gd")   # place_builder 已经 preload 了这个文件，这里不能再 preload 回去
		var node: Node3D = builder._model(path)
		_model_boxes[path] = builder._aabb_of(node)
		node.free()
	return _model_boxes[path]


static var PLACES := {
	"classroom": {
		"size": Vector2(10, 8.6), "wall_h": 3.0, "floor": Color("#d9c3a0"), "floor_tex": "wood",
		"wall": Color("#f3f1ea"), "ceiling": Color("#f7f7f4"), "dado": Color("#bcd3cb"),
		"spawn": Vector2(9.0, 7.6), "from": {"corridor": Vector2(9.0, 7.6)},
		"spots": {"xiaoman": Vector2(4.4, 1.7), "zhouye": Vector2(8.1, 6.05)}, "seated": ["zhouye"],   # 周野坐在自己座位上，不挡后门的路
		"marks": {
			"黑板": Vector3(6.3, 0, 0), "黑板前": Vector3(6.3, 0.16, 0.5), "讲台边": Vector3(6.4, 0, 1.9), "讲台前": Vector3(5.0, 0, 1.9),
			"中间过道": Vector3(5.0, 0, 5.0), "过道前": Vector3(2.6, 0, 2.2), "过道后": Vector3(2.6, 0, 6.7), "过道前东": Vector3(3.4, 0, 2.1), "讲台下": Vector3(5.0, 0, 3.1),
			"右过道前": Vector3(7.4, 0, 2.2), "黑板右": Vector3(7.1, 0.16, 0.5), "前门": Vector3(9.2, 0, 1.6), "后门": Vector3(9.0, 0, 7.6),
			"名单桌": Vector3(6.7, 0, 4.75), "名单桌对面": Vector3(6.7, 0, 3.45), "名单桌旁": Vector3(7.4, 0, 4.75), "右过道后": Vector3(7.4, 0, 7.9),
			"我的座位": Vector3(1.9, 0, 7.35), "前桌": Vector3(1.9, 0, 6.05), "周野座位": Vector3(8.1, 0, 6.05),
			"我的座位旁": Vector3(2.6, 0, 7.35), "周野座位旁": Vector3(7.4, 0, 6.05),
		},
		"lights": [Vector2(3, 3), Vector2(7, 3), Vector2(3, 6.2), Vector2(7, 6.2)],
		"props": _flat([
			{"k": "box", "box": Vector3(4.2, 1.25, 0.06), "x": 5.0, "z": 0.04, "y": 0.85, "c": Color("#3c6b58"), "id": "blackboard", "label": "黑板", "solid": false},
			# 黑板的铝合金边
			{"k": "box", "box": Vector3(4.4, 0.05, 0.12), "x": 5.0, "z": 0.1, "y": 0.82, "c": Color("#cdd4da"), "solid": false},
			{"k": "box", "box": Vector3(4.3, 0.05, 0.08), "x": 5.0, "z": 0.05, "y": 2.09, "c": Color("#cdd4da"), "solid": false},
			{"k": "box", "box": Vector3(0.05, 1.3, 0.08), "x": 2.88, "z": 0.05, "y": 0.83, "c": Color("#cdd4da"), "solid": false},
			{"k": "box", "box": Vector3(0.05, 1.3, 0.08), "x": 7.12, "z": 0.05, "y": 0.83, "c": Color("#cdd4da"), "solid": false},
			{"k": "decor", "d": "chalk", "x": 6.2, "y": 0.89, "z": 0.12},
			{"k": "decor", "d": "clock", "x": 5.0, "y": 2.6, "z": 0.03},
			{"k": "decor", "d": "paper", "x": 8.0, "y": 1.6, "z": 0.01, "w": 0.6, "h": 0.8, "c": Color("#fbfaf5"), "text": "课程表"},
			{"k": "decor", "d": "paper", "x": 2.2, "y": 1.6, "z": 0.01, "w": 0.45, "h": 0.6, "c": Color("#fbfaf5"), "text": "班级公约"},
			{"k": "box", "box": Vector3(4.6, 0.16, 1.3), "x": 5.0, "z": 0.75, "c": Color("#c9b08c"), "solid": false},
			{"k": "box", "box": Vector3(1.1, 1.0, 0.55), "x": 5.0, "z": 1.0, "y": 0.16, "c": Color("#d8bd95")},
			{"k": "box", "box": Vector3(1.2, 0.04, 0.62), "x": 5.0, "z": 1.0, "y": 1.16, "c": Color("#eadcc2"), "solid": false},
			{"k": "box", "box": Vector3(1.9, 1.1, 0.05), "x": 7.6, "z": 8.56, "y": 0.9, "c": Color("#f0b9b4"), "id": "birthday", "label": "生日墙", "solid": false, "text": "生日"},
			{"k": "box", "box": Vector3(3.6, 1.2, 0.45), "x": 3.2, "z": 8.35, "c": Color("#dfe5ea")},
			{"k": "decor", "d": "cupboard", "x": 3.2, "y": 0.62, "z": 8.12, "r": 180, "w": 3.5, "h": 1.02, "n": 6, "c": Color("#eef2f4")},
			{"k": "decor", "d": "plant", "x": 3.3, "y": 1.2, "z": 8.35},
			{"k": "decor", "d": "plant", "x": 4.7, "y": 1.2, "z": 8.35},
			{"k": "decor", "d": "paper", "x": 2.3, "y": 1.95, "z": 8.59, "r": 180, "w": 0.6, "h": 0.8, "c": Color("#fbfaf5"), "text": "值日表"},
			{"k": "decor", "d": "paper", "x": 3.2, "y": 1.95, "z": 8.59, "r": 180, "w": 0.6, "h": 0.8, "c": Color("#eaf1f6"), "text": "篮球赛报名"},
			{"k": "decor", "d": "paper", "x": 4.1, "y": 1.95, "z": 8.59, "r": 180, "w": 0.6, "h": 0.8, "c": Color("#fbf1e4"), "text": "晚会节目"},
			{"k": "decor", "d": "fan", "x": 3.0, "y": 2.55, "z": 4.6},
			{"k": "decor", "d": "fan", "x": 7.0, "y": 2.55, "z": 4.6},
			{"k": "window", "wall": "w", "at": 2.2, "w": 2.2, "h": 1.5, "y": 0.95, "curtain": Color("#cfe0ea")},
			{"k": "window", "wall": "w", "at": 5.0, "w": 2.2, "h": 1.5, "y": 0.95, "curtain": Color("#cfe0ea")},
			{"k": "window", "wall": "w", "at": 7.6, "w": 1.6, "h": 1.5, "y": 0.95, "curtain": Color("#cfe0ea")},
			desks([1.9, 3.3, 6.7, 8.1], [3.0, 4.3, 5.6], {}),
			desks([1.9], [6.9], {Vector2(1.9, 6.9): {"id": "mydesk", "label": "我的座位"}}),
			desks([3.3, 6.7], [6.9], {}),
			{"k": "door", "wall": "e", "at": 7.6, "to": "corridor", "label": "走廊"},
			{"k": "door", "wall": "e", "at": 1.4, "to": "corridor", "label": "走廊"},
			{"k": "box", "box": Vector3(0.5, 0.3, 0.5), "x": 9.6, "z": 4.4, "y": 2.3, "c": Color("#f1f3f5"), "solid": false},
			# 讲台上的电脑、黑板两边的音箱、前门边的饮水机、后门边的垃圾桶，教室后面角落里装旧卷子的纸箱
			# 电脑放在讲台西头：人多半站在黑板右半边（黑板前、讲台边），放中间会挡住从台下看过去的镜头
			{"k": "m", "m": "kenney/computerScreen", "x": 4.6, "z": 0.95, "y": 1.2, "s": 1.1, "r": 180, "solid": false},
			{"k": "m", "m": "kenney/speakerSmall", "x": 2.4, "z": 0.12, "y": 2.25, "s": 1.6, "solid": false},
			{"k": "m", "m": "kenney/speakerSmall", "x": 7.6, "z": 0.12, "y": 2.25, "s": 1.6, "solid": false},
			{"k": "box", "box": Vector3(0.34, 0.95, 0.34), "x": 9.7, "z": 3.2, "c": Color("#eef1f3")},
			{"k": "box", "box": Vector3(0.26, 0.42, 0.26), "x": 9.7, "z": 3.2, "y": 0.95, "c": Color("#9fcbe6"), "solid": false},
			{"k": "m", "m": "kenney/trashcan", "x": 9.6, "z": 6.3, "s": 1.4},
			{"k": "m", "m": "kenney/cardboardBoxOpen", "x": 0.55, "z": 8.2, "s": 1.6},
			{"k": "m", "m": "kenney/cardboardBoxClosed", "x": 0.5, "z": 7.55, "s": 1.4, "r": 15},
		]),
		"extras": [
			{"m": "student_m", "x": 3.3, "z": 3.45, "r": 180, "sit": true},
			{"m": "student_f", "x": 3.3, "z": 4.75, "r": 180, "sit": true},   # "名单桌"是小满的座位，路人不坐那儿
			{"m": "student_f", "x": 8.1, "z": 3.45, "r": 180, "sit": true},
			{"m": "student_m", "x": 6.4, "z": 7.9, "r": -60},
		],
	},
	"corridor": {
		"size": Vector2(30, 4.6), "wall_h": 3.0, "floor": Color("#dcd8cf"), "floor_tex": "terrazzo",
		"wall": Color("#f3f1ea"), "ceiling": Color("#f7f7f4"), "dado": Color("#bcd3cb"),
		"spawn": Vector2(15, 2.3),
		"from": {"classroom": Vector2(4, 1.1), "library": Vector2(11, 1.1), "cafeteria": Vector2(18, 1.1),
			"rooftop": Vector2(26, 1.1), "playground": Vector2(28.8, 2.3)},
		"spots": {"suwan": Vector2(7.6, 2.8)},
		"marks": {
			"走廊西": Vector3(1.4, 0, 2.0), "画架": Vector3(3.0, 0, 3.8), "画架前": Vector3(3.1, 0, 2.9), "画架旁": Vector3(2.0, 0, 3.6),
			"走廊中": Vector3(11.5, 0, 2.4), "走廊中西": Vector3(10.2, 0, 2.6), "走廊中东": Vector3(12.8, 0, 1.6), "公告栏旁": Vector3(6.4, 0, 2.4), "公告栏东": Vector3(7.8, 0, 2.2), "画架边": Vector3(4.4, 0, 1.7), "画架前东": Vector3(3.9, 0, 3.0), "走廊东": Vector3(24.6, 0, 2.6),
			"楼梯口": Vector3(26.0, 0, 1.0), "门边左": Vector3(27.4, 0, 1.7), "门边右": Vector3(27.2, 0, 3.0), "门边中": Vector3(27.0, 0, 2.35), "操场门": Vector3(29.4, 0, 2.3),
		},
		"lights": [Vector2(3, 2.3), Vector2(11, 2.3), Vector2(19, 2.3), Vector2(27, 2.3), Vector2(7, 2.3), Vector2(15, 2.3), Vector2(23, 2.3)],
		"props": [
			{"k": "door", "wall": "n", "at": 4.0, "to": "classroom", "label": "教室"},
			{"k": "door", "wall": "n", "at": 11.0, "to": "library", "label": "图书馆"},
			{"k": "door", "wall": "n", "at": 18.0, "to": "cafeteria", "label": "食堂"},
			{"k": "door", "wall": "n", "at": 26.0, "to": "rooftop", "label": "楼梯·天台"},
			{"k": "door", "wall": "e", "at": 2.3, "to": "playground", "label": "操场"},
			{"k": "box", "box": Vector3(1.8, 1.1, 0.05), "x": 7.6, "z": 0.04, "y": 1.0, "c": Color("#8fb0a4"), "id": "notice", "label": "公告栏", "solid": false},
			{"k": "decor", "d": "board", "x": 7.6, "y": 1.55, "z": 0.06, "w": 2.1, "h": 1.1},
			{"k": "window", "wall": "s", "at": 3.0, "w": 2.4, "h": 1.4, "y": 1.0},
			{"k": "window", "wall": "s", "at": 7.5, "w": 2.4, "h": 1.4, "y": 1.0},
			{"k": "window", "wall": "s", "at": 12.0, "w": 2.4, "h": 1.4, "y": 1.0},
			{"k": "window", "wall": "s", "at": 16.5, "w": 2.4, "h": 1.4, "y": 1.0},
			{"k": "window", "wall": "s", "at": 21.0, "w": 2.4, "h": 1.4, "y": 1.0},
			{"k": "window", "wall": "s", "at": 25.5, "w": 2.4, "h": 1.4, "y": 1.0},
			{"k": "box", "box": Vector3(0.95, 0.7, 0.04), "x": 3.0, "z": 3.8, "y": 0.85, "c": Color("#f6f2e8")},
			{"k": "box", "box": Vector3(0.05, 1.7, 0.05), "x": 2.6, "z": 3.86, "c": Color("#8a6444"), "solid": false},
			{"k": "box", "box": Vector3(0.05, 1.7, 0.05), "x": 3.4, "z": 3.86, "c": Color("#8a6444"), "solid": false},
			{"k": "box", "box": Vector3(4.0, 1.8, 0.4), "x": 14.5, "z": 0.22, "c": Color("#c9d2d8")},
			{"k": "decor", "d": "cupboard", "x": 14.5, "y": 1.35, "z": 0.43, "w": 3.96, "h": 0.8, "n": 9, "c": Color("#e6ebee")},
			{"k": "decor", "d": "cupboard", "x": 14.5, "y": 0.49, "z": 0.43, "w": 3.96, "h": 0.8, "n": 9, "c": Color("#e6ebee")},
			{"k": "decor", "d": "inner", "x": 1.7, "y": 1.9, "z": 0, "w": 2.6, "h": 0.9},
			{"k": "decor", "d": "inner", "x": 14.5, "y": 2.35, "z": 0, "w": 3.8, "h": 0.6},
			{"k": "decor", "d": "inner", "x": 22.6, "y": 1.9, "z": 0, "w": 3.6, "h": 0.9},
			{"k": "decor", "d": "paper", "x": 9.6, "y": 1.65, "z": 0.01, "w": 0.5, "h": 0.7, "c": Color("#eaf1f6"), "text": "毕业晚会"},
			{"k": "decor", "d": "paper", "x": 19.8, "y": 1.65, "z": 0.01, "w": 0.5, "h": 0.7, "c": Color("#fbf1e4"), "text": "三模考场"},
			{"k": "pot", "x": 21.5, "z": 0.45, "s": 0.8},
			# 两个垃圾桶、墙上的消防栓箱、窗边一盆绿植
			{"k": "m", "m": "kenney/trashcan", "x": 9.45, "z": 4.3, "s": 1.5},
			{"k": "m", "m": "kenney/trashcan", "x": 10.05, "z": 4.3, "s": 1.5},
			{"k": "box", "box": Vector3(0.75, 0.95, 0.16), "x": 19.0, "z": 0.08, "y": 0.45, "c": Color("#c8433a"), "text": "消防"},
			{"k": "m", "m": "kenney/pottedPlant", "x": 5.25, "z": 4.25},
		],
		"extras": [
			{"m": "student_f", "x": 13.0, "z": 3.6, "r": 150},
			{"m": "student_m", "x": 13.6, "z": 3.1, "r": -110},
			{"m": "student_m", "x": 22.5, "z": 1.0, "r": 20},
		],
	},
	"cafeteria": {
		"size": Vector2(16, 12), "wall_h": 3.6, "floor": Color("#e0dcd2"), "floor_tex": "terrazzo", "wide_south": true,
		"wall": Color("#f6f2e8"), "ceiling": Color("#f8f7f3"), "dado": Color("#e8cfa4"),
		"spawn": Vector2(8, 10.8), "from": {"corridor": Vector2(8, 10.8)},
		"spots": {"xiaoman": Vector2(7.3, 5.6), "zhouye": Vector2(8.7, 5.6)},
		"marks": {
			"饮料机": Vector3(13.2, 0, 0.4), "饮料机前": Vector3(13.2, 0, 1.5), "饮料机外": Vector3(12.9, 0, 2.6), "饮料机左": Vector3(12.2, 0, 2.0), "饮料机右": Vector3(14.2, 0, 2.0),
			"食堂过道": Vector3(9.4, 0, 2.3), "食堂中间": Vector3(8.0, 0, 5.4), "食堂东角": Vector3(10.2, 0, 5.4), "食堂东南": Vector3(10.2, 0, 9.0), "食堂西南": Vector3(5.9, 0, 9.0), "食堂西角": Vector3(5.9, 0, 5.4),
			"桌北左": Vector3(7.4, 0, 6.3), "桌北右": Vector3(8.6, 0, 6.3), "桌南": Vector3(6.9, 0, 7.7),
		},
		"lights": [Vector2(4, 4), Vector2(12, 4), Vector2(4, 8.5), Vector2(12, 8.5)],
		"props": [
			{"k": "box", "box": Vector3(8.0, 1.0, 0.9), "x": 6.0, "z": 0.75, "c": Color("#cdd4d9"), "id": "counter", "label": "打饭窗口"},
			{"k": "decor", "d": "trays", "x": 6.0, "y": 1.0, "z": 0.8},
			{"k": "box", "box": Vector3(8.0, 0.34, 0.03), "x": 6.0, "z": 1.21, "y": 0.5, "c": Color("#e0934f"), "solid": false},
			{"k": "box", "box": Vector3(8.4, 0.3, 0.9), "x": 6.0, "z": 0.45, "y": 2.95, "c": Color("#e0934f"), "solid": false},
			{"k": "decor", "d": "strip", "x": 6.0, "y": 2.93, "z": 0.6, "w": 8.0},
			{"k": "box", "box": Vector3(6.0, 1.0, 0.05), "x": 6.0, "z": 0.03, "y": 1.85, "c": Color("#3f4a48"), "solid": false, "text": "今日菜单"},
			{"k": "box", "box": Vector3(1.0, 1.85, 0.8), "x": 13.2, "z": 0.45, "c": Color("#e6ebee"), "id": "drink", "label": "饮料机"},
			{"k": "decor", "d": "vending", "x": 13.2, "z": 0.86, "c": Color("#5f93b5")},
			{"k": "table", "x": 4.0, "z": 4.0, "w": 3.2, "d": 0.9, "c": Color("#f3efe6")}, {"k": "bench", "x": 4.0, "z": 3.3, "w": 3.0, "c": Color("#e3a765")}, {"k": "bench", "x": 4.0, "z": 4.7, "w": 3.0, "c": Color("#e3a765")},
			{"k": "table", "x": 12.0, "z": 4.0, "w": 3.2, "d": 0.9, "c": Color("#f3efe6")}, {"k": "bench", "x": 12.0, "z": 3.3, "w": 3.0, "c": Color("#e3a765")}, {"k": "bench", "x": 12.0, "z": 4.7, "w": 3.0, "c": Color("#e3a765")},
			{"k": "table", "x": 8.0, "z": 7.0, "w": 3.2, "d": 0.9, "c": Color("#f3efe6")}, {"k": "bench", "x": 8.0, "z": 6.3, "w": 3.0, "c": Color("#e3a765")}, {"k": "bench", "x": 8.0, "z": 7.7, "w": 3.0, "c": Color("#e3a765")},
			{"k": "table", "x": 3.5, "z": 8.6, "w": 3.2, "d": 0.9, "c": Color("#f3efe6")}, {"k": "bench", "x": 3.5, "z": 7.9, "w": 3.0, "c": Color("#e3a765")}, {"k": "bench", "x": 3.5, "z": 9.3, "w": 3.0, "c": Color("#e3a765")},
			{"k": "table", "x": 12.5, "z": 8.6, "w": 3.2, "d": 0.9, "c": Color("#f3efe6")}, {"k": "bench", "x": 12.5, "z": 7.9, "w": 3.0, "c": Color("#e3a765")}, {"k": "bench", "x": 12.5, "z": 9.3, "w": 3.0, "c": Color("#e3a765")},
			{"k": "pot", "x": 15.4, "z": 11.3, "s": 1.1}, {"k": "pot", "x": 0.6, "z": 11.3, "s": 1.1},
			{"k": "window", "wall": "e", "at": 3.5, "w": 2.6, "h": 1.6, "y": 1.0},
			{"k": "window", "wall": "e", "at": 7.5, "w": 2.6, "h": 1.6, "y": 1.0},
			{"k": "window", "wall": "w", "at": 5.5, "w": 2.6, "h": 1.6, "y": 1.0},
			{"k": "door", "wall": "s", "at": 8.0, "to": "corridor", "label": "走廊"},
			{"k": "m", "m": "restaurant/plate", "x": 4.0, "z": 4.0, "y": 0.75, "s": 0.5, "solid": false},
			{"k": "m", "m": "restaurant/plate", "x": 12.4, "z": 8.6, "y": 0.75, "s": 0.5, "solid": false},
			# 饮料机旁边的冰柜，门口的垃圾桶和放餐盘的推车
			{"k": "m", "m": "kenney/kitchenFridge", "x": 14.4, "z": 0.4},
			{"k": "m", "m": "kenney/trashcan", "x": 6.6, "z": 11.5, "s": 1.6},
			{"k": "table", "x": 9.8, "z": 11.4, "w": 1.0, "d": 0.5, "h": 0.9, "c": Color("#cdd4d9")},
			{"k": "box", "box": Vector3(0.45, 0.14, 0.34), "x": 9.6, "z": 11.4, "y": 0.9, "c": Color("#e0934f"), "solid": false},
			# 门上的挂钟、两个吊扇、门口另一边的垃圾桶
			{"k": "decor", "d": "clock", "x": 8.0, "y": 2.95, "z": 11.97, "r": 180},
			{"k": "decor", "d": "fan", "x": 8.0, "y": 3.15, "z": 4.0},
			{"k": "decor", "d": "fan", "x": 8.0, "y": 3.15, "z": 8.6},
			{"k": "m", "m": "kenney/trashcan", "x": 11.2, "z": 11.5, "s": 1.6},
		],
		"extras": [
			{"m": "student_m", "x": 3.2, "z": 3.3, "r": 0, "sit": true},
			{"m": "student_f", "x": 4.6, "z": 4.7, "r": 180, "sit": true},
			{"m": "student_f", "x": 12.2, "z": 9.3, "r": 180, "sit": true},
			{"m": "student_m", "x": 5.0, "z": 1.7, "r": 180},
		],
	},
	"library": {
		"size": Vector2(16, 12), "wall_h": 3.4, "floor": Color("#d0ad84"), "floor_tex": "wood",
		"wall": Color("#f4f0e6"), "ceiling": Color("#f8f6f0"),
		"spawn": Vector2(8, 10.8), "from": {"corridor": Vector2(8, 10.8)},
		"spots": {"tingyu": Vector2(12.4, 8.1)},
		"marks": {
			"听雨座位": Vector3(12.5, 0, 5.85), "对面座位": Vector3(12.5, 0, 7.35), "桌边": Vector3(10.7, 0, 6.6), "长桌东头": Vector3(13.4, 0, 5.85),
			"长桌西北": Vector3(10.9, 0, 5.25), "长桌东北": Vector3(13.4, 0, 5.25), "听雨座位旁": Vector3(11.85, 0, 5.25), "窗": Vector3(16.0, 0, 6.6),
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
			{"k": "table", "x": 4.0, "z": 7.0, "w": 2.8, "d": 1.1, "c": Color("#e2c498")},
			{"k": "table", "x": 8.4, "z": 7.0, "w": 2.8, "d": 1.1, "c": Color("#e2c498")},
			{"k": "table", "x": 12.6, "z": 6.6, "w": 2.4, "d": 1.1, "c": Color("#e2c498")},
			{"k": "table", "x": 4.0, "z": 9.4, "w": 2.8, "d": 1.1, "c": Color("#e2c498")},
			{"k": "bench", "x": 4.0, "z": 6.25, "w": 2.4, "c": Color("#7f9f95")}, {"k": "bench", "x": 8.4, "z": 7.75, "w": 2.4, "c": Color("#7f9f95")},
			{"k": "bench", "x": 12.6, "z": 5.85, "w": 2.0, "c": Color("#7f9f95")}, {"k": "bench", "x": 12.6, "z": 7.35, "w": 2.0, "c": Color("#7f9f95")},
			{"k": "m", "m": "furniture/book_set", "x": 12.2, "z": 6.6, "y": 0.75, "s": 0.4, "solid": false},
			{"k": "decor", "d": "lamp", "x": 11.6, "z": 6.95, "y": 0.75, "r": 60},
			{"k": "window", "wall": "e", "at": 5.0, "w": 2.6, "h": 1.8, "y": 0.9},
			{"k": "window", "wall": "e", "at": 8.6, "w": 2.6, "h": 1.8, "y": 0.9},
			{"k": "door", "wall": "s", "at": 8.0, "to": "corridor", "label": "走廊"},
			{"k": "box", "box": Vector3(1.8, 1.0, 0.7), "x": 13.6, "z": 10.6, "c": Color("#c9a273")},
			{"k": "decor", "d": "screen", "x": 13.9, "y": 1.0, "z": 10.6, "r": 150},
			{"k": "pot", "x": 15.4, "z": 11.2, "s": 1.2}, {"k": "pot", "x": 0.6, "z": 11.2, "s": 1.2}, {"k": "pot", "x": 15.5, "z": 6.8, "s": 0.9},
			{"k": "box", "box": Vector3(1.0, 0.26, 0.04), "x": 2.4, "z": 0.44, "y": 2.42, "c": Color("#4f7f8f"), "solid": false, "text": "文学"},
			{"k": "box", "box": Vector3(1.0, 0.26, 0.04), "x": 6.2, "z": 0.44, "y": 2.42, "c": Color("#4f7f8f"), "solid": false, "text": "历史"},
			{"k": "box", "box": Vector3(1.0, 0.26, 0.04), "x": 10.0, "z": 0.44, "y": 2.42, "c": Color("#4f7f8f"), "solid": false, "text": "科学"},
			{"k": "box", "box": Vector3(1.0, 0.26, 0.04), "x": 13.8, "z": 0.44, "y": 2.42, "c": Color("#4f7f8f"), "solid": false, "text": "艺术"},
			# 桌上的台灯和书，借书台后面的椅子，门边的还书车，墙上的"保持安静"
			{"k": "m", "m": "kenney/lampRoundTable", "x": 5.1, "z": 6.8, "y": 0.75, "s": 1.4, "solid": false},
			{"k": "m", "m": "kenney/lampRoundTable", "x": 9.5, "z": 6.8, "y": 0.75, "s": 1.4, "solid": false},
			{"k": "m", "m": "kenney/lampRoundTable", "x": 5.1, "z": 9.2, "y": 0.75, "s": 1.4, "solid": false},
			{"k": "m", "m": "kenney/books", "x": 3.3, "z": 7.1, "y": 0.75, "s": 1.6, "r": 20, "solid": false},
			{"k": "m", "m": "kenney/books", "x": 7.6, "z": 6.9, "y": 0.75, "s": 1.6, "r": -10, "solid": false},
			{"k": "m", "m": "kenney/chairDesk", "x": 13.6, "z": 11.45, "r": 180},
			{"k": "table", "x": 11.0, "z": 11.3, "w": 1.0, "d": 0.5, "h": 0.8, "c": Color("#c9a273")},
			{"k": "m", "m": "kenney/books", "x": 10.8, "z": 11.3, "y": 0.8, "s": 1.8, "solid": false},
			{"k": "m", "m": "kenney/books", "x": 11.25, "z": 11.3, "y": 0.8, "s": 1.8, "r": 90, "solid": false},
			{"k": "decor", "d": "paper", "x": 4.0, "y": 1.8, "z": 11.99, "r": 180, "w": 0.8, "h": 0.4, "c": Color("#fbfaf5"), "text": "保持安静"},
		],
		"extras": [
			{"m": "student_f", "x": 3.4, "z": 6.35, "r": 0, "sit": true},
			{"m": "student_m", "x": 8.9, "z": 7.65, "r": 180, "sit": true},
		],
		"crowds": {
			# 三个人来自习那天：长桌另一头坐着一个戴耳机的高一女生
			"自习": [
				{"m": "student_f", "x": 3.4, "z": 6.35, "r": 0, "sit": true},
				{"m": "student_m", "x": 8.9, "z": 7.65, "r": 180, "sit": true},
				{"m": "student_f", "x": 11.8, "z": 7.35, "r": 180, "sit": true},
			],
		},
	},
	"playground": {
		"size": Vector2(40, 28), "outdoor": true, "floor": Color("#93b877"), "floor_tex": "grass",
		"ground": Color("#8fae78"),
		"spawn": Vector2(20, 3.8), "from": {"corridor": Vector2(20, 3.8)},
		"spots": {"dazhuang": Vector2(31.5, 9.5)},
		"marks": {
			"器材箱北": Vector3(13.7, 0, 7.0), "器材箱": Vector3(15, 0, 12), "器材箱左": Vector3(13.7, 0, 12.6), "器材箱右": Vector3(16.3, 0, 12.6),
			"跑道左": Vector3(13.2, 0, 19.0), "跑道右": Vector3(14.8, 0, 19.0),
			"看台左": Vector3(6.4, 0, 9.25), "看台右": Vector3(7.6, 0, 9.25), "看台前": Vector3(7.0, 0, 11.0),
			# 看台左、看台右是坐的位置；站在看台上用 台上前排（第一级）、台上后排（第三级），台下站在 台前左、台前右
			"台上前排": Vector3(6.4, 0.45, 9.1), "台上后排": Vector3(8.4, 1.35, 7.0), "台前左": Vector3(6.2, 0, 9.9), "台前右": Vector3(7.8, 0, 9.9),
			"篮筐": Vector3(37.4, 0, 9.5), "罚球线": Vector3(33.2, 0, 9.5), "篮下": Vector3(36.0, 0, 11.2), "球场中": Vector3(31.0, 0, 10.6), "球场西": Vector3(27.6, 0, 12.4),
			"场边左": Vector3(31.0, 0, 14.9), "场边右": Vector3(32.1, 0, 14.9),   # 记分台的长凳，坐的位置
			"场边西": Vector3(29.4, 0, 14.6), "场边前": Vector3(31.6, 0, 14.2), "罚球线旁": Vector3(32.2, 0, 10.6), "教学楼门口": Vector3(20.0, 0, 2.4), "看台东": Vector3(12.2, 0, 10.0),
			# 毕业照：一排七个位置，从左到右，摄影师在南边
			"合影1": Vector3(17.0, 0, 16.5), "合影2": Vector3(18.0, 0, 16.5), "合影3": Vector3(19.0, 0, 16.5), "合影4": Vector3(20.0, 0, 16.5),
			"合影5": Vector3(21.0, 0, 16.5), "合影6": Vector3(22.0, 0, 16.5), "合影7": Vector3(23.6, 0, 16.5), "合影6前": Vector3(22.0, 0, 15.9), "队伍边": Vector3(15.0, 0, 15.6), "摄影师": Vector3(20.0, 0, 19.5),
		},
		"props": [
			{"k": "building", "x": 20, "z": -4.0, "w": 44, "d": 8, "h": 13, "c": Color("#f1e9da")},
			{"k": "gate", "x": 20, "z": 0.6, "w": 3.0, "d": 1.2, "to": "corridor", "label": "教学楼"},
			{"k": "box", "box": Vector3(36, 0.03, 5.0), "x": 20, "z": 21.5, "c": Color("#c96a52"), "solid": false},
			{"k": "box", "box": Vector3(36, 0.035, 0.08), "x": 20, "z": 20.3, "c": Color("#f4f1ea"), "solid": false},
			{"k": "box", "box": Vector3(36, 0.035, 0.08), "x": 20, "z": 21.5, "c": Color("#f4f1ea"), "solid": false},
			{"k": "box", "box": Vector3(36, 0.035, 0.08), "x": 20, "z": 22.7, "c": Color("#f4f1ea"), "solid": false},
			{"k": "box", "box": Vector3(13, 0.03, 9), "x": 31.5, "z": 9.5, "c": Color("#6fa08f"), "solid": false},
			{"k": "box", "box": Vector3(13, 0.035, 0.08), "x": 31.5, "z": 5.0, "c": Color("#f4f1ea"), "solid": false},
			{"k": "box", "box": Vector3(13, 0.035, 0.08), "x": 31.5, "z": 14.0, "c": Color("#f4f1ea"), "solid": false},
			{"k": "bench", "x": 31.5, "z": 14.9, "w": 2.6, "face": 180},   # 记分台的长凳，朝球场
			{"k": "hoop", "x": 25.6, "z": 9.5, "r": 90},
			{"k": "hoop", "x": 37.4, "z": 9.5, "r": -90, "id": "hoop", "label": "篮筐"},
			{"k": "box", "box": Vector3(8, 0.45, 1.0), "x": 7, "z": 9.0, "c": Color("#d5d6d2"), "id": "stands", "label": "看台", "seat": [0]},
			{"k": "box", "box": Vector3(8, 0.9, 1.0), "x": 7, "z": 8.0, "c": Color("#cccdc9"), "seat": [0]},
			{"k": "box", "box": Vector3(8, 1.35, 1.0), "x": 7, "z": 7.0, "c": Color("#c2c4c1"), "seat": [0]},
			{"k": "box", "box": Vector3(7.8, 0.04, 0.4), "x": 7, "z": 9.25, "y": 0.44, "c": Color("#5f93b5"), "solid": false},
			{"k": "box", "box": Vector3(7.8, 0.04, 0.4), "x": 7, "z": 8.25, "y": 0.89, "c": Color("#5f93b5"), "solid": false},
			{"k": "box", "box": Vector3(7.8, 0.04, 0.4), "x": 7, "z": 7.25, "y": 1.34, "c": Color("#5f93b5"), "solid": false},
			{"k": "box", "box": Vector3(4.6, 0.2, 2.0), "x": 20, "z": 0.8, "y": 2.8, "c": Color("#f7f5ef"), "solid": false},
			{"k": "box", "box": Vector3(0.2, 2.8, 0.2), "x": 17.9, "z": 1.6, "c": Color("#f7f5ef")},
			{"k": "box", "box": Vector3(0.2, 2.8, 0.2), "x": 22.1, "z": 1.6, "c": Color("#f7f5ef")},
			{"k": "box", "box": Vector3(3.0, 2.5, 0.1), "x": 20, "z": 0.06, "c": Color("#c3d4de"), "solid": false},
			{"k": "decor", "d": "goal", "x": 4.0, "z": 15.5, "r": 90},
			{"k": "planter", "x": 11.5, "z": 0.7, "w": 8.0, "d": 0.8}, {"k": "planter", "x": 29.5, "z": 0.7, "w": 10.0, "d": 0.8},
			{"k": "tree", "x": -3, "z": 4, "s": 1.5},
			{"k": "tree", "x": -4, "z": 11, "s": 1.2},
			{"k": "tree", "x": -3, "z": 20, "s": 1.6},
			{"k": "tree", "x": 5, "z": 31, "s": 1.4},
			{"k": "tree", "x": 17, "z": 32, "s": 1.6},
			{"k": "tree", "x": 23, "z": 31, "s": 1.2},
			{"k": "tree", "x": 34, "z": 32, "s": 1.5},
			{"k": "tree", "x": 43, "z": 5, "s": 1.4},
			{"k": "tree", "x": 44, "z": 13, "s": 1.6},
			{"k": "tree", "x": 43, "z": 22, "s": 1.3},
			{"k": "m", "m": "restaurant/crate", "x": 15.0, "z": 12.0, "s": 0.55, "label": "器材箱", "id": "gear"},
			{"k": "tree", "x": 2, "z": 16, "s": 1.2}, {"k": "tree", "x": 2, "z": 24, "s": 1.0},
			{"k": "tree", "x": 38, "z": 18, "s": 1.1}, {"k": "tree", "x": 38, "z": 25, "s": 1.3},
			{"k": "tree", "x": 12, "z": 27, "s": 1.0}, {"k": "tree", "x": 28, "z": 27, "s": 1.2},
			{"k": "fence", "a": Vector2(0, 0), "b": Vector2(0, 28), "h": 2.2},
			{"k": "fence", "a": Vector2(40, 0), "b": Vector2(40, 28), "h": 2.2},
			{"k": "fence", "a": Vector2(0, 28), "b": Vector2(40, 28), "h": 2.2},
			# 围墙外面的居民楼：南边一排，东西两边各两栋，正面都朝着操场
			{"k": "m", "m": "kenney/commercial/building-l", "x": 4, "z": 45, "r": 180, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/commercial/building-j", "x": 21, "z": 44, "r": 180, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/commercial/building-h", "x": 36, "z": 43, "r": 180, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/commercial/building-k", "x": 57, "z": 7, "r": -90, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/commercial/building-g", "x": 55, "z": 24, "r": -90, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/commercial/building-n", "x": -19, "z": 6, "r": 90, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/commercial/building-b", "x": -15, "z": 25, "r": 90, "solid": false, "shadow": false},
		],
		"crowds": {
			# 篮球赛：围在球场南北两边看，南边中间留给记分台的长凳
			"篮球赛": [
				{"m": "student_m", "x": 26.8, "z": 15.4, "r": 160},
				{"m": "student_f", "x": 27.9, "z": 15.6, "r": 185},
				{"m": "student_m", "x": 34.6, "z": 15.4, "r": 200},
				{"m": "student_f", "x": 35.7, "z": 15.5, "r": 175},
				{"m": "student_f", "x": 28.2, "z": 4.3, "r": 10},
				{"m": "student_m", "x": 29.4, "z": 4.1, "r": -15},
				{"m": "student_m", "x": 33.0, "z": 4.3, "r": 5},
				{"m": "student_f", "x": 34.1, "z": 4.2, "r": 20},
			],
			# 毕业晚会：看台当舞台，台口朝东（剧本里小满在"看台前"面朝器材箱唱），
			# 观众站在看台和器材箱之间，面朝西看台上。"看台前""器材箱左"留出来给人站
			"晚会": [
				{"m": "student_f", "x": 9.4, "z": 10.0, "r": -80},
				{"m": "student_m", "x": 9.5, "z": 11.0, "r": -95},
				{"m": "student_f", "x": 9.4, "z": 12.3, "r": -100},
				{"m": "student_m", "x": 9.6, "z": 13.5, "r": -85},
				{"m": "student_m", "x": 10.7, "z": 10.4, "r": -90},
				{"m": "student_f", "x": 10.6, "z": 11.7, "r": -75},
				{"m": "student_m", "x": 10.8, "z": 13.0, "r": -105},
				{"m": "student_f", "x": 11.9, "z": 10.9, "r": -90},
			],
			# 毕业照：同学站在"合影1～7"后面一排（错开半个人，脸露出来）和前排两头。合影6 空着，剧本要用
			"合影": [
				{"m": "student_m", "x": 17.5, "z": 15.6, "r": 0},
				{"m": "student_f", "x": 18.5, "z": 15.6, "r": 5},
				{"m": "student_m", "x": 19.5, "z": 15.6, "r": -5},
				{"m": "student_f", "x": 20.5, "z": 15.6, "r": 0},
				{"m": "student_m", "x": 21.5, "z": 15.6, "r": 5},
				{"m": "student_f", "x": 22.6, "z": 15.6, "r": -5},
				{"m": "student_f", "x": 16.0, "z": 16.5, "r": 10},
				{"m": "student_m", "x": 24.6, "z": 16.5, "r": -10},
			],
		},
	},
	"rooftop": {
		"size": Vector2(16, 12), "outdoor": true, "floor": Color("#cfccc6"), "floor_tex": "concrete",
		"ground": Color("#9fb08f"), "ground_y": -14.0, "sea": true,
		"spawn": Vector2(2.6, 4.2), "from": {"corridor": Vector2(2.6, 4.2)},
		"spots": {"zhouye": Vector2(8.6, 10.6)},
		"marks": {
			"天台西边": Vector3(2.6, 0, 7.0), "天台中间": Vector3(6.4, 0, 9.6), "栏杆左": Vector3(7.7, 0, 11.42), "栏杆右": Vector3(8.9, 0, 11.42),
			"海": Vector3(8.3, 0, 40),
			"楼梯口": Vector3(2.6, 0, 4.3), "长椅左": Vector3(7.3, 0, 8.0), "长椅中": Vector3(8.0, 0, 8.0), "长椅右": Vector3(8.7, 0, 8.0), "长椅前": Vector3(8.0, 0, 9.6),
		},
		"props": _flat([
			{"k": "box", "box": Vector3(3.2, 2.8, 3.0), "x": 2.6, "z": 1.6, "c": Color("#f0ece2")},
			{"k": "box", "box": Vector3(3.4, 0.15, 3.2), "x": 2.6, "z": 1.6, "y": 2.8, "c": Color("#d5d2ca")},
			{"k": "door", "wall": "box", "x": 2.6, "z": 3.12, "to": "corridor", "label": "楼梯"},
			{"k": "fence", "a": Vector2(0.1, 11.9), "b": Vector2(15.9, 11.9), "h": 1.15, "c": Color("#e4e8ea"), "id": "fence", "label": "栏杆"},
			{"k": "fence", "a": Vector2(0.1, 0.1), "b": Vector2(0.1, 11.9), "h": 1.15, "c": Color("#e4e8ea")},
			{"k": "fence", "a": Vector2(15.9, 0.1), "b": Vector2(15.9, 11.9), "h": 1.15, "c": Color("#e4e8ea")},
			{"k": "fence", "a": Vector2(4.4, 0.1), "b": Vector2(15.9, 0.1), "h": 1.15, "c": Color("#e4e8ea")},
			{"k": "tank", "x": 13.2, "z": 2.8, "label": "水箱"},
			{"k": "box", "box": Vector3(2.6, 1.2, 1.4), "x": 9.0, "z": 1.2, "c": Color("#d9dddf")},
			{"k": "decor", "d": "fans", "x": 9.0, "y": 0.62, "z": 1.92, "w": 2.5, "h": 1.0, "n": 2},
			{"k": "box", "box": Vector3(15.9, 0.16, 0.22), "x": 8, "z": 11.88, "c": Color("#e2dfd8"), "solid": false},
			{"k": "box", "box": Vector3(0.22, 0.16, 11.8), "x": 0.12, "z": 6, "c": Color("#e2dfd8"), "solid": false},
			{"k": "box", "box": Vector3(0.22, 0.16, 11.8), "x": 15.88, "z": 6, "c": Color("#e2dfd8"), "solid": false},
			{"k": "box", "box": Vector3(0.1, 0.1, 6.0), "x": 14.8, "z": 7.0, "y": 0.08, "c": Color("#b9c2ca"), "solid": false},
			{"k": "box", "box": Vector3(0.1, 0.1, 6.0), "x": 14.6, "z": 7.0, "y": 0.08, "c": Color("#b9c2ca"), "solid": false},
			{"k": "bench", "x": 8.0, "z": 8.0, "w": 2.2, "id": "bench", "label": "长椅", "face": 0},   # 朝南，看海
			# 学校周围几栋高楼（不在往南看海的方向上）
			{"k": "m", "m": "kenney/commercial/building-m", "x": -16, "z": -8, "y": -14, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/commercial/building-skyscraper-a", "x": 34, "z": -4, "y": -14, "r": 90, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/commercial/building-n", "x": 8, "z": -26, "y": -14, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/commercial/building-i", "x": -24, "z": 18, "y": -14, "r": 90, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/commercial/building-a", "x": 40, "z": 20, "y": -14, "r": -90, "solid": false, "shadow": false},
			# 楼下的城区：从天台往南看，一直铺到海边。越远越矮，不能挡住天边那条海
			town(42.0, -78, 96, -14, ["building-a", "building-b", "building-c", "building-d", "building-e", "building-h"], 9.0, 1),
			town(66.0, -82, 96, -14, ["building-c", "building-e", "building-k"], 8.0, 2),
			town(90.0, -78, 96, -14, ["building-c", "building-e"], 7.5, 3),
			town(118.0, -86, 100, -14, ["building-c", "building-e", "low-detail-building-wide-a", "low-detail-building-wide-b"], 5.5, 4),
			town(146.0, -90, 104, -14, ["low-detail-building-n", "low-detail-building-wide-a", "building-e"], 4.0, 5),
			# 城区中间的马路
			{"k": "box", "box": Vector3(220, 0.02, 7), "x": 8, "z": 54, "y": -13.99, "c": Color("#8a8c90"), "solid": false},
			{"k": "box", "box": Vector3(220, 0.02, 7), "x": 8, "z": 78, "y": -13.99, "c": Color("#8a8c90"), "solid": false},
			{"k": "box", "box": Vector3(220, 0.02, 6), "x": 8, "z": 104, "y": -13.99, "c": Color("#8a8c90"), "solid": false},
			{"k": "box", "box": Vector3(220, 0.02, 6), "x": 8, "z": 132, "y": -13.99, "c": Color("#8a8c90"), "solid": false},
			# 海边的码头：仓库、油罐、集装箱、烟囱
			{"k": "m", "m": "kenney/industrial/building-p", "x": -46, "z": 172, "y": -14, "s": 6.0, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/industrial/building-s", "x": -24, "z": 176, "y": -14, "s": 6.0, "r": 180, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/industrial/building-k", "x": 52, "z": 174, "y": -14, "s": 6.0, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/industrial/detail-tank-large", "x": 30, "z": 170, "y": -14, "s": 4.0, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/industrial/detail-tank-large", "x": 38, "z": 178, "y": -14, "s": 4.0, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/industrial/chimney-medium", "x": 62, "z": 182, "y": -14, "s": 5.0, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/industrial/shipping-container-a", "x": -4, "z": 186, "y": -14, "s": 2.2, "r": 90, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/industrial/shipping-container-b", "x": 4, "z": 186, "y": -14, "s": 2.2, "r": 90, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/industrial/shipping-container-c", "x": 0, "z": 186, "y": -11.2, "s": 2.2, "r": 90, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/industrial/shipping-container-c", "x": 12, "z": 190, "y": -14, "s": 2.2, "r": 90, "solid": false, "shadow": false},
			{"k": "m", "m": "kenney/industrial/shipping-container-a", "x": 18, "z": 184, "y": -14, "s": 2.2, "solid": false, "shadow": false},
		]),
	},
	"road": {
		"size": Vector2(40, 12), "outdoor": true, "wide_south": true, "floor": Color("#c9c5bf"), "floor_tex": "paving",
		"ground": Color("#a9aaa6"),
		"spawn": Vector2(20, 2.6),
		"from": {"mall": Vector2(38.2, 2.2), "bedroom": Vector2(1.8, 2.2)},
		"spots": {"xiaoman": Vector2(15.5, 2.2), "zhouye": Vector2(23.6, 1.8)},
		"marks": {
			"便利店": Vector3(22.0, 0, 0.0), "店门口": Vector3(22.0, 0, 1.0), "店前左": Vector3(20.8, 0, 2.0), "店前右": Vector3(22.4, 0, 2.0), "长凳左": Vector3(17.9, 0, 0.6), "长凳右": Vector3(18.9, 0, 0.6), "广告牌": Vector3(24.0, 0, 13.9),
			"路东里": Vector3(16.5, 0, 1.8), "路东外": Vector3(16.5, 0, 2.7), "路西里": Vector3(6.5, 0, 1.8), "路西外": Vector3(6.5, 0, 2.7), "小区门口": Vector3(2.6, 0, 2.0), "路最东": Vector3(28.0, 0, 2.2),
			"路灯": Vector3(9.0, 0, 0.6), "灯下左": Vector3(8.2, 0, 1.8), "灯下右": Vector3(9.8, 0, 1.8), "猫": Vector3(11.6, 0, 0.9), "猫前": Vector3(11.6, 0, 2.0), "花坛东": Vector3(14.2, 0, 1.8), "花坛东外": Vector3(14.2, 0, 2.7), "长凳前": Vector3(18.4, 0, 1.6),
		},
		"props": [
			{"k": "box", "box": Vector3(40, 0.02, 5.6), "x": 20, "z": 6.2, "c": Color("#70747c"), "solid": false},
			{"k": "box", "box": Vector3(1.6, 0.025, 0.14), "x": 4, "z": 6.2, "c": Color("#e8e4da"), "solid": false},
			{"k": "box", "box": Vector3(1.6, 0.025, 0.14), "x": 10, "z": 6.2, "c": Color("#e8e4da"), "solid": false},
			{"k": "box", "box": Vector3(1.6, 0.025, 0.14), "x": 16, "z": 6.2, "c": Color("#e8e4da"), "solid": false},
			{"k": "box", "box": Vector3(1.6, 0.025, 0.14), "x": 28, "z": 6.2, "c": Color("#e8e4da"), "solid": false},
			{"k": "box", "box": Vector3(1.6, 0.025, 0.14), "x": 34, "z": 6.2, "c": Color("#e8e4da"), "solid": false},
			{"k": "box", "box": Vector3(4.0, 0.025, 5.4), "x": 22, "z": 6.2, "c": Color("#70747c"), "solid": false, "stripes": true},
			# 路北：一排老居民楼，底层是店面，中间夹着便利店。楼的正面贴着 z=0
			{"k": "m", "m": "kenney/commercial/building-c", "x": -4.6, "z": -4.95, "wall": true},
			{"k": "m", "m": "kenney/commercial/building-h", "x": 3.9, "z": -4.6, "wall": true},
			{"k": "m", "m": "kenney/commercial/building-g", "x": 12.6, "z": -4.2, "wall": true},
			{"k": "building", "x": 22, "z": -4, "w": 10, "d": 8, "h": 4.2, "c": Color("#f7f6f1"), "id": "store", "label": "便利店", "text": "便利店", "sign": Color("#3f9a86")},
			{"k": "m", "m": "kenney/commercial/building-b", "x": 31.6, "z": -4.3, "wall": true},
			{"k": "m", "m": "kenney/commercial/building-d", "x": 40.2, "z": -4.1, "wall": true},
			{"k": "m", "m": "kenney/commercial/building-f", "x": 48.4, "z": -4.7, "wall": true},
			# 路南：隔着马路的另一排，正面朝北
			{"k": "m", "m": "kenney/commercial/building-e", "x": -6.0, "z": 19.2, "r": 180, "wall": true},
			{"k": "m", "m": "kenney/commercial/building-j", "x": 8.4, "z": 20.7, "r": 180, "wall": true},
			{"k": "m", "m": "kenney/commercial/building-l", "x": 27.0, "z": 20.9, "r": 180, "wall": true},
			{"k": "m", "m": "kenney/commercial/building-a", "x": 39.6, "z": 18.9, "r": 180, "wall": true},
			{"k": "m", "m": "kenney/commercial/building-i", "x": 52.0, "z": 20.5, "r": 180, "wall": true},
			# 斑马线两头的红绿灯，路口的路牌
			{"k": "m", "m": "kenney/roads/traffic-light", "x": 24.7, "z": 3.15, "s": 7.0, "r": 90, "solid": false},
			{"k": "m", "m": "kenney/roads/traffic-light", "x": 19.3, "z": 9.25, "s": 7.0, "r": -90, "solid": false},
			{"k": "m", "m": "kenney/roads/road-sign-street", "x": 1.6, "z": 3.1, "s": 6.0, "solid": false},
			{"k": "m", "m": "kenney/roads/road-sign-warning", "x": 34.5, "z": 9.25, "s": 6.0, "r": 180, "solid": false},
			{"k": "bench", "x": 18.4, "z": 0.6, "w": 2.2, "c": Color("#c9a77c"), "face": 0},   # 背靠着楼，朝马路
			{"k": "box", "box": Vector3(6.4, 1.9, 0.08), "x": 24, "z": 13.9, "y": 2.6, "c": Color("#2f5f96"), "solid": false, "glow": 0.5, "text": "坐火车，去远方"},
			{"k": "lamp_post", "x": 9, "z": 0.6, "lamp": true}, {"k": "lamp_post", "x": 31, "z": 0.6, "lamp": true},
			{"k": "lamp_post", "x": 20, "z": 11.4, "lamp": true},
			{"k": "tree", "x": 4, "z": 11.2, "s": 0.8}, {"k": "tree", "x": 14, "z": 11.2, "s": 0.8}, {"k": "tree", "x": 27, "z": 11.2, "s": 0.8}, {"k": "tree", "x": 36, "z": 11.2, "s": 0.8},
			{"k": "cat", "x": 11.6, "z": 0.9, "id": "cat", "label": "猫"},
			{"k": "planter", "x": 12.4, "z": 0.4, "w": 3.2, "d": 0.6},
			{"k": "decor", "d": "vending", "x": 27.8, "z": 0.5, "c": Color("#e6ebee")},
			{"k": "box", "box": Vector3(1.0, 1.85, 0.46), "x": 27.8, "z": 0.26, "c": Color("#d5dbdf")},
			{"k": "box", "box": Vector3(19.6, 0.1, 0.24), "x": 9.9, "z": 3.3, "c": Color("#e4e1da"), "solid": false},
			{"k": "box", "box": Vector3(15.6, 0.1, 0.24), "x": 32.1, "z": 3.3, "c": Color("#e4e1da"), "solid": false},
			{"k": "box", "box": Vector3(19.6, 0.1, 0.24), "x": 9.9, "z": 9.1, "c": Color("#e4e1da"), "solid": false},
			{"k": "box", "box": Vector3(15.6, 0.1, 0.24), "x": 32.1, "z": 9.1, "c": Color("#e4e1da"), "solid": false},
			{"k": "box", "box": Vector3(40, 0.015, 0.3), "x": 20, "z": 2.85, "c": Color("#e3c16f"), "solid": false},
			{"k": "box", "box": Vector3(40, 0.025, 0.1), "x": 20, "z": 3.7, "c": Color("#e8e4da"), "solid": false},
			{"k": "box", "box": Vector3(40, 0.025, 0.1), "x": 20, "z": 8.7, "c": Color("#e8e4da"), "solid": false},
			{"k": "decor", "d": "rail", "x": 8.5, "z": 9.5, "w": 12.8}, {"k": "decor", "d": "rail", "x": 32.5, "z": 9.5, "w": 12.8},
			{"k": "decor", "d": "wires", "x": 20, "z": 11.6, "w": 48, "n": 4},
			{"k": "m", "m": "city/car_sedan", "x": 8, "z": 4.6, "s": 5.0, "r": 90},
			{"k": "m", "m": "city/car_hatchback", "x": 33, "z": 7.9, "s": 5.0, "r": -90},
			{"k": "gate", "x": 39.2, "z": 2.2, "w": 1.2, "d": 3.0, "to": "mall", "label": "商场"},
			{"k": "gate", "x": 0.8, "z": 2.2, "w": 1.2, "d": 3.0, "to": "bedroom", "label": "回家"},
		],
	},
	"mall": {
		"size": Vector2(24, 14), "wide_south": true, "wall_h": 5.0, "floor": Color("#e4e0da"), "floor_tex": "marble",
		"wall": Color("#f5f2ed"), "ceiling": Color("#faf9f6"),
		"spawn": Vector2(12, 12.6), "from": {"road": Vector2(12, 12.6)},
		"spots": {"xiaoman": Vector2(5, 2.9), "tingyu": Vector2(12, 2.9), "suwan": Vector2(19.2, 3.4)},
		"marks": {
			"奶茶店": Vector3(4.6, 0, 0.8), "奶茶前左": Vector3(4.0, 0, 2.3), "奶茶前右": Vector3(5.2, 0, 2.3), "商场西": Vector3(6.9, 0, 3.4), "奶茶后": Vector3(4.6, 0, 3.3), "书店": Vector3(12.6, 0, 0.8), "书店前": Vector3(12.6, 0, 2.4), "书店旁": Vector3(13.6, 0, 2.6),
			"书架": Vector3(10.2, 0, 3.4), "书架后左": Vector3(9.7, 0, 2.4), "书架后右": Vector3(10.8, 0, 2.4), "打折筐": Vector3(15.5, 0, 2.0), "筐前左": Vector3(15.0, 0, 3.2), "筐前右": Vector3(16.2, 0, 3.2),
			"沙发左": Vector3(14.6, 0, 8.1), "沙发右": Vector3(15.4, 0, 8.1), "沙发前": Vector3(15.0, 0, 9.8), "沙发旁": Vector3(16.8, 0, 9.0), "沙发西": Vector3(13.3, 0, 9.0), "对面沙发": Vector3(15.0, 0, 10.8), "沙发东南": Vector3(16.8, 0, 12.1), "商场入口": Vector3(12.0, 0, 11.6),
		},
		"lights": [Vector2(6, 5), Vector2(18, 5), Vector2(6, 10), Vector2(18, 10)],
		"props": [
			{"k": "shop", "x": 5, "w": 5.6, "c": Color("#d99a5c"), "kind": "tea", "text": "奶茶", "id": "tea", "label": "奶茶店"},
			{"k": "shop", "x": 12, "w": 5.6, "c": Color("#5b8e7d"), "kind": "books", "text": "书店", "id": "books", "label": "书店"},
			{"k": "shop", "x": 19, "w": 5.6, "c": Color("#d98299"), "kind": "claw", "text": "娃娃机", "id": "claw", "label": "娃娃机"},
			{"k": "shelf", "x": 10.2, "z": 3.4, "w": 2.0, "h": 1.5, "d": 0.5, "two": true},   # 书店摆到门口的书架
			{"k": "box", "box": Vector3(1.3, 0.8, 0.7), "x": 15.5, "z": 2.0, "c": Color("#5fa9a5"), "text": "颜料七折"},
			{"k": "bench", "x": 9.0, "z": 8.0, "w": 2.4, "c": Color("#c9a77c"), "label": "长椅", "id": "seat"},
			{"k": "pot", "x": 12.0, "z": 8.0, "s": 1.6}, {"k": "pot", "x": 1.0, "z": 12.8, "s": 1.4}, {"k": "pot", "x": 23.0, "z": 12.8, "s": 1.4},
			{"k": "sofa", "x": 15.0, "z": 8.0, "w": 2.3, "d": 0.9, "c": Color("#8fa6a0")},
			{"k": "sofa", "x": 15.0, "z": 10.9, "w": 2.3, "d": 0.9, "r": 180, "c": Color("#8fa6a0")},   # 中庭两张沙发面对面，中间一张茶几
			{"k": "m", "m": "kenney/tableCoffee", "x": 15.0, "z": 9.45, "s": 1.6},
			# 奶茶店：台面上的雪克机、咖啡机，门口一张高脚桌
			{"k": "m", "m": "kenney/kitchenBlender", "x": 3.55, "z": 0.72, "y": 0.95, "s": 1.6, "solid": false},
			{"k": "m", "m": "kenney/kitchenBlender", "x": 3.9, "z": 0.72, "y": 0.95, "s": 1.6, "solid": false},
			{"k": "m", "m": "kenney/kitchenCoffeeMachine", "x": 5.6, "z": 0.74, "y": 0.95, "s": 1.6, "solid": false},
			{"k": "m", "m": "kenney/kitchenFridgeSmall", "x": 6.9, "z": 0.75, "s": 1.9},
			{"k": "table", "x": 2.0, "z": 4.4, "w": 0.7, "d": 0.7, "h": 1.0, "c": Color("#f3efe6")},
			{"k": "m", "m": "kenney/stoolBar", "x": 1.35, "z": 4.4, "r": 90},
			{"k": "m", "m": "kenney/stoolBar", "x": 2.65, "z": 4.4, "r": -90},
			{"k": "m", "m": "kenney/trashcan", "x": 3.7, "z": 9.0, "s": 1.5},
			{"k": "m", "m": "kenney/trashcan", "x": 20.3, "z": 9.0, "s": 1.5},
			{"k": "m", "m": "kenney/pottedPlant", "x": 23.3, "z": 2.4},
			{"k": "m", "m": "kenney/pottedPlant", "x": 0.7, "z": 2.4},
			{"k": "box", "box": Vector3(0.6, 5.0, 0.6), "x": 3.0, "z": 9.0, "c": Color("#f7f5f1")},
			{"k": "box", "box": Vector3(0.6, 5.0, 0.6), "x": 21.0, "z": 9.0, "c": Color("#f7f5f1")},
			# 二楼的走廊边：白色楼板、灯带、玻璃栏板
			{"k": "box", "box": Vector3(24, 0.3, 0.9), "x": 12, "z": 0.45, "y": 3.62, "c": Color("#fbfaf7"), "solid": false},
			{"k": "decor", "d": "strip", "x": 12, "y": 3.6, "z": 0.8, "w": 23.6},
			{"k": "box", "box": Vector3(24, 0.8, 0.04), "x": 12, "z": 0.86, "y": 3.94, "c": Color("#cfe0e6"), "solid": false},
			{"k": "box", "box": Vector3(24, 0.05, 0.08), "x": 12, "z": 0.86, "y": 4.74, "c": Color("#8b949e"), "solid": false},
			{"k": "decor", "d": "frame", "x": 0.0, "y": 2.0, "z": 4.2, "r": 90, "w": 1.8, "h": 2.6, "c": Color("#7fa3b5")},
			{"k": "decor", "d": "frame", "x": 0.0, "y": 2.0, "z": 7.0, "r": 90, "w": 1.8, "h": 2.6, "c": Color("#d9a07a")},
			{"k": "decor", "d": "frame", "x": 24.0, "y": 2.0, "z": 5.0, "r": -90, "w": 1.8, "h": 2.6, "c": Color("#8fb09a")},
			{"k": "decor", "d": "frame", "x": 24.0, "y": 2.0, "z": 8.0, "r": -90, "w": 1.8, "h": 2.6, "c": Color("#c98f9b")},
			{"k": "decor", "d": "strip", "x": 12, "y": 4.97, "z": 4.0, "w": 20.0, "h": 0.2}, {"k": "decor", "d": "strip", "x": 12, "y": 4.97, "z": 11.0, "w": 20.0, "h": 0.2},
			{"k": "door", "wall": "s", "at": 12.0, "to": "road", "label": "出口"},
			{"k": "window", "wall": "s", "at": 5.0, "w": 5.0, "h": 2.6, "y": 0.4},
			{"k": "window", "wall": "s", "at": 19.0, "w": 5.0, "h": 2.6, "y": 0.4},
			# 门口两边靠窗的休息区，天花板吊着毕业季的横幅
			{"k": "m", "m": "kenney/loungeSofa", "x": 5.6, "z": 13.25, "r": 180},
			{"k": "m", "m": "kenney/tableCoffee", "x": 5.6, "z": 12.0, "s": 1.6},
			{"k": "m", "m": "kenney/loungeChair", "x": 17.6, "z": 13.1, "r": 180},
			{"k": "m", "m": "kenney/loungeChair", "x": 19.4, "z": 13.1, "r": 180},
			{"k": "m", "m": "kenney/sideTable", "x": 18.5, "z": 13.2, "s": 1.4},
			{"k": "box", "box": Vector3(3.2, 0.9, 0.04), "x": 7.5, "z": 5.5, "y": 2.8, "c": Color("#d9534f"), "solid": false, "glow": 0.15, "text": "毕业季"},
			{"k": "box", "box": Vector3(0.02, 1.3, 0.02), "x": 6.1, "z": 5.5, "y": 3.7, "c": Color("#9aa3ab"), "solid": false},
			{"k": "box", "box": Vector3(0.02, 1.3, 0.02), "x": 8.9, "z": 5.5, "y": 3.7, "c": Color("#9aa3ab"), "solid": false},
			{"k": "box", "box": Vector3(3.2, 0.9, 0.04), "x": 16.5, "z": 5.5, "y": 2.8, "c": Color("#3f6fa8"), "solid": false, "glow": 0.15, "text": "毕业快乐"},
			{"k": "box", "box": Vector3(0.02, 1.3, 0.02), "x": 15.1, "z": 5.5, "y": 3.7, "c": Color("#9aa3ab"), "solid": false},
			{"k": "box", "box": Vector3(0.02, 1.3, 0.02), "x": 17.9, "z": 5.5, "y": 3.7, "c": Color("#9aa3ab"), "solid": false},
		],
		"weekend_extras": [
			{"m": "student_f", "x": 6.4, "z": 6.0, "r": 200},
			{"m": "student_m", "x": 17.0, "z": 11.0, "r": 30},
			{"m": "student_f", "x": 9.4, "z": 8.1, "r": 0, "sit": true},
		],
	},
	"bedroom": {
		"size": Vector2(5.6, 4.8), "wall_h": 2.6, "floor": Color("#dcc3a0"), "floor_tex": "wood",
		"wall": Color("#f3f0e8"), "ceiling": Color("#f8f6f1"),
		"spawn": Vector2(2.9, 3.6), "from": {"road": Vector2(2.9, 3.9)},
		"lights": [Vector2(2.8, 2.4)],
		"marks": {
			"床边": Vector3(1.6, 0, 1.9), "书桌": Vector3(4.4, 0, 0.4), "书桌前": Vector3(4.4, 0, 1.2), "书架": Vector3(2.4, 0, 0.3), "书架前": Vector3(2.4, 0, 1.2),
			"窗": Vector3(3.4, 0, 0), "窗前": Vector3(3.25, 0, 0.9), "房门": Vector3(2.9, 0, 4.8), "门前": Vector3(2.9, 0, 3.9), "房间中": Vector3(3.0, 0, 2.4),
		},
		"props": [
			{"k": "bed", "x": 0.85, "z": 1.3, "w": 1.3, "d": 2.1, "id": "bed", "label": "床"},
			{"k": "cabinet", "x": 2.4, "z": 0.24, "w": 0.95, "d": 0.36, "h": 0.86, "id": "diary", "label": "书架"},
			{"k": "m", "m": "furniture/book_set", "x": 2.4, "z": 0.3, "y": 0.86, "s": 0.5, "solid": false},
			{"k": "table", "x": 4.4, "z": 0.45, "w": 1.6, "d": 0.65, "h": 0.74, "c": Color("#e2c498"), "id": "study", "label": "书桌"},
			{"k": "chair", "x": 4.4, "z": 1.25, "c": Color("#c9a273")},
			{"k": "decor", "d": "lamp", "x": 4.95, "z": 0.32, "y": 0.74, "r": -25, "lamp": true},
			{"k": "box", "box": Vector3(2.0, 0.02, 1.5), "x": 3.1, "z": 2.8, "c": Color("#b9c9cc"), "solid": false},
			{"k": "box", "box": Vector3(1.84, 0.025, 1.34), "x": 3.1, "z": 2.8, "c": Color("#d3dedd"), "solid": false},
			{"k": "window", "wall": "n", "at": 3.6, "w": 1.6, "h": 1.2, "y": 1.0, "curtain": Color("#c3d2d6")},
			{"k": "door", "wall": "s", "at": 2.9, "to": "road", "label": "出门"},
			# 住了好几年的房间：衣柜上堆着纸箱，桌上有电脑和一盆小绿植，床头墙上贴着海报
			{"k": "m", "m": "kenney/bookcaseClosedDoors", "x": 5.33, "z": 2.75, "r": -90},
			{"k": "m", "m": "kenney/bookcaseClosedDoors", "x": 5.33, "z": 3.55, "r": -90},
			{"k": "m", "m": "kenney/cardboardBoxClosed", "x": 5.3, "z": 3.3, "y": 1.7, "s": 1.6, "r": 10, "solid": false},
			{"k": "m", "m": "kenney/cabinetBedDrawerTable", "x": 0.4, "z": 2.7},
			{"k": "m", "m": "kenney/books", "x": 0.4, "z": 2.7, "y": 0.52, "s": 1.6, "r": 15, "solid": false},
			{"k": "m", "m": "kenney/laptop", "x": 4.05, "z": 0.42, "y": 0.74, "s": 1.5, "solid": false},
			{"k": "m", "m": "kenney/plantSmall2", "x": 3.78, "z": 0.25, "y": 0.74, "s": 2.2, "solid": false},
			{"k": "m", "m": "kenney/trashcan", "x": 5.3, "z": 1.15, "s": 1.2},
			{"k": "m", "m": "kenney/coatRackStanding", "x": 4.3, "z": 4.45},
			{"k": "decor", "d": "frame", "x": 0.0, "y": 1.55, "z": 1.0, "r": 90, "w": 0.6, "h": 0.85, "c": Color("#6f8fb3")},
			{"k": "decor", "d": "frame", "x": 0.0, "y": 1.45, "z": 1.8, "r": 90, "w": 0.45, "h": 0.6, "c": Color("#e2a36f")},
			# 门边的矮书架（上面一只音箱），床头柜上的台灯
			{"k": "m", "m": "kenney/bookcaseOpenLow", "x": 1.2, "z": 4.5, "r": 180},
			{"k": "m", "m": "kenney/books", "x": 1.05, "z": 4.5, "y": 0.42, "s": 1.6, "solid": false},
			{"k": "m", "m": "kenney/speakerSmall", "x": 1.45, "z": 4.5, "y": 0.8, "s": 1.6, "r": 180, "solid": false},
			{"k": "m", "m": "kenney/lampRoundTable", "x": 0.3, "z": 2.5, "y": 0.52, "s": 1.4, "solid": false},
		],
	},
}
