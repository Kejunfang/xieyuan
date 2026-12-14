# 九个地点的布局。单位是米：x 向右，z 向屏幕下方（镜头在 z 正方向斜着往下看）。
# 每个东西的 x、z 是它的中心点。
#   m:   模型（assets/models/kaykit/ 下的路径，不带 .gltf）   s: 缩放（数字或 Vector3）   r: 绕竖轴转多少度
#   box: 用方块代替模型时的大小 Vector3(宽, 高, 深)，c 是颜色，y 是离地高度
#   id:  能"查看"的物件（剧本里 物件：xxx 用的就是它）   label: 走近时按钮上显示的名字
#   to:  出口，走近按"进入"去那张地图
#   solid: false 表示能穿过（地毯之类）
# spots：某人在这张图里站的位置。from：从某张图走进来时站在哪（没写就用 spawn）。
extends RefCounted

const WOOD := Color("#b98a5a")
const DESK_S := Vector3(1.0, 0.75, 0.62)
const F := 0.7  # 家具统一缩小，和人的身高配套


static func desk(x: float, z: float, extra := {}) -> Array:
	var d := {"m": "furniture/table_small", "x": x, "z": z, "s": DESK_S}
	d.merge(extra, true)
	return [d, {"m": "furniture/chair_A_wood", "x": x, "z": z + 0.6, "s": 0.62, "r": 180}]


static func bookshelf(x: float, z: float, extra := {}) -> Array:
	var shelf := {"box": Vector3(1.7, 2.0, 0.5), "x": x, "z": z, "c": Color("#6f4e37")}
	shelf.merge(extra, true)
	var out := [shelf]
	for y in [0.42, 1.02, 1.62]:
		for dx in [-0.4, 0.4]:
			out.append({"m": "furniture/book_set", "x": x + dx, "z": z + 0.12, "y": y, "s": 0.85, "solid": false})
	return out


static func door(x: float, z: float, label: String, to: String, wall := "back") -> Dictionary:
	# 门：墙上的一块深色门板 + 门牌
	var size := Vector3(1.3, 2.2, 0.12) if wall == "back" else Vector3(0.12, 2.2, 1.3)
	return {"box": size, "x": x, "z": z, "c": Color("#7a5236"), "label": label, "to": to, "id": "to-" + to, "sign": true}


static func mat(x: float, z: float, w: float, d: float, label: String, to: String) -> Dictionary:
	# 地上的出口（没有墙的那一边）：一块浅色地垫 + 箭头牌子
	return {"box": Vector3(w, 0.04, d), "x": x, "z": z, "c": Color("#ffd166"), "label": label, "to": to, "id": "to-" + to, "solid": false, "sign": true}


static func _flat(list: Array) -> Array:
	var out := []
	for item in list:
		if item is Array:
			out.append_array(item)
		else:
			out.append(item)
	return out


static var PLACES := {
	"classroom": {
		"size": Vector2(14, 10), "floor": Color("#c9a876"), "wall": Color("#e8e0cf"),
		"spawn": Vector2(1.4, 8.6),
		"spots": {"xiaoman": Vector2(9.6, 2.2), "zhouye": Vector2(12.6, 8.9)},
		"props": _flat([
			{"box": Vector3(6, 1.3, 0.08), "x": 7, "z": 0.06, "y": 0.8, "c": Color("#2f5d47"), "id": "blackboard", "label": "黑板"},
			{"box": Vector3(2, 0.9, 0.7), "x": 7, "z": 1.3, "c": WOOD},
			{"box": Vector3(2, 1.1, 0.06), "x": 12.3, "z": 0.05, "y": 0.9, "c": Color("#d98c8c"), "id": "birthday", "label": "生日墙"},
			{"box": Vector3(0.06, 1.4, 2.4), "x": 13.96, "z": 3.5, "y": 0.9, "c": Color("#bfe3f5"), "solid": false},
			{"box": Vector3(0.06, 1.4, 2.4), "x": 13.96, "z": 7, "y": 0.9, "c": Color("#bfe3f5"), "solid": false},
			desk(2.5, 3.4), desk(5.3, 3.4), desk(8.7, 3.4), desk(11.5, 3.4),
			desk(2.5, 5.6, {"id": "mydesk", "label": "我的座位"}), desk(5.3, 5.6), desk(8.7, 5.6), desk(11.5, 5.6),
			desk(5.3, 7.8), desk(8.7, 7.8), desk(11.5, 7.8),
			door(0.06, 8.4, "走廊", "corridor", "left"),
		]),
	},
	"corridor": {
		"size": Vector2(18, 6), "floor": Color("#d9d3c4"), "wall": Color("#cfc7b2"),
		"spawn": Vector2(9, 3),
		"from": {"classroom": Vector2(3, 1.3), "library": Vector2(7.5, 1.3), "cafeteria": Vector2(11.5, 1.3), "rooftop": Vector2(15.8, 1.3), "playground": Vector2(9, 4.6)},
		"spots": {"suwan": Vector2(5.4, 3.4)},
		"props": [
			door(3, 0.06, "教室", "classroom"),
			door(7.5, 0.06, "图书馆", "library"),
			door(11.5, 0.06, "食堂", "cafeteria"),
			door(15.8, 0.06, "楼梯·天台", "rooftop"),
			{"box": Vector3(7.8, 1.0, 0.1), "x": 3.9, "z": 5.95, "c": Color("#9aa3ad")},
			{"box": Vector3(7.8, 1.0, 0.1), "x": 14.1, "z": 5.95, "c": Color("#9aa3ad")},
			mat(9, 5.6, 2, 0.7, "操场", "playground"),
			{"box": Vector3(1.6, 1.0, 0.06), "x": 5.2, "z": 0.05, "y": 1.0, "c": Color("#e9d8a6"), "id": "notice", "label": "公告栏"},
		],
	},
	"cafeteria": {
		"size": Vector2(14, 8), "floor": Color("#e3d7c0"), "wall": Color("#b88d5e"),
		"spawn": Vector2(7, 6.8),
		"spots": {"xiaoman": Vector2(6.3, 4.9), "zhouye": Vector2(7.7, 4.9)},
		"props": [
			{"m": "restaurant/kitchencounter_straight_A_decorated", "x": 2.6, "z": 0.8, "s": F},
			{"m": "restaurant/kitchencounter_straight_A_decorated", "x": 4.0, "z": 0.8, "s": F},
			{"m": "restaurant/kitchencounter_straight_A", "x": 5.4, "z": 0.8, "s": F, "label": "打饭窗口", "id": "counter"},
			{"m": "restaurant/fridge_A", "x": 11, "z": 0.7, "s": 0.5, "id": "drink", "label": "饮料机"},
			{"m": "restaurant/kitchentable_A_large", "x": 3.4, "z": 3.6, "s": F},
			{"m": "restaurant/kitchentable_A_large", "x": 10.4, "z": 3.6, "s": F},
			{"m": "restaurant/kitchentable_A_large", "x": 3.4, "z": 6.0, "s": F},
			{"m": "restaurant/kitchentable_A_large", "x": 10.6, "z": 6.0, "s": F},
			{"m": "restaurant/menu", "x": 8.2, "z": 0.4, "s": 1.0},
			mat(7, 7.6, 2.2, 0.7, "走廊", "corridor"),
		],
	},
	"library": {
		"size": Vector2(14, 9), "floor": Color("#c8b58f"), "wall": Color("#8c6d4a"),
		"spawn": Vector2(7, 7.8),
		"spots": {"tingyu": Vector2(10.6, 5.1)},
		"props": _flat([
			bookshelf(1.6, 0.3, {"id": "shelf", "label": "书架"}), bookshelf(3.4, 0.3),
			bookshelf(6.1, 0.3), bookshelf(7.9, 0.3),
			bookshelf(10.6, 0.3), bookshelf(12.4, 0.3),
			{"m": "furniture/table_medium_long", "x": 3.2, "z": 3.6, "s": Vector3(0.7, 0.7, 0.55)},
			{"m": "furniture/table_medium_long", "x": 7.0, "z": 3.6, "s": Vector3(0.7, 0.7, 0.55)},
			{"m": "furniture/table_medium_long", "x": 10.8, "z": 3.6, "s": Vector3(0.7, 0.7, 0.55)},
			{"m": "furniture/table_medium_long", "x": 4.2, "z": 6.3, "s": Vector3(0.7, 0.7, 0.55)},
			{"m": "furniture/table_medium_long", "x": 10.4, "z": 6.3, "s": Vector3(0.7, 0.7, 0.55)},
			{"m": "furniture/book_set", "x": 6.6, "z": 3.6, "s": 0.6, "solid": false, "y": 0.85},
			mat(7, 8.6, 2.2, 0.7, "走廊", "corridor"),
		]),
	},
	"playground": {
		"size": Vector2(18, 10), "floor": Color("#7fae6b"), "outdoor": true,
		"spawn": Vector2(9, 8.8),
		"spots": {"dazhuang": Vector2(13.4, 4.6)},
		"props": [
			{"box": Vector3(18, 0.02, 2.2), "x": 9, "z": 7.0, "c": Color("#c46a4a"), "solid": false},
			{"box": Vector3(0.15, 3.0, 0.15), "x": 16.3, "z": 3.0, "c": Color("#d0d0d0"), "id": "hoop", "label": "篮筐"},
			{"box": Vector3(0.1, 1.0, 1.6), "x": 16.15, "z": 3.0, "y": 2.4, "c": Color("#f4f4f4"), "solid": false},
			{"box": Vector3(0.5, 0.05, 0.5), "x": 15.8, "z": 3.0, "y": 2.6, "c": Color("#e0562d"), "solid": false},
			{"box": Vector3(4, 0.5, 0.8), "x": 3.6, "z": 2.0, "c": Color("#8d6a4f"), "id": "stands", "label": "看台"},
			{"box": Vector3(4, 0.5, 0.8), "x": 3.6, "z": 1.2, "y": 0.5, "c": Color("#7b5b43"), "solid": false},
			{"m": "restaurant/crate", "x": 6.6, "z": 5.4, "s": 0.4, "label": "器材箱", "id": "gear"},
			{"box": Vector3(18, 2.0, 0.08), "x": 9, "z": 0.04, "c": Color("#5e7a52")},
			{"m": "city/bush", "x": 9, "z": 0.6, "s": 3.0},
			{"m": "city/bush", "x": 11.5, "z": 0.6, "s": 3.0},
			mat(9, 9.6, 2.6, 0.7, "教学楼", "corridor"),
		],
	},
	"rooftop": {
		"size": Vector2(12, 7), "floor": Color("#b9b9c4"), "outdoor": true,
		"spawn": Vector2(1.6, 2.8),
		"spots": {"zhouye": Vector2(5.2, 2.6)},
		"props": [
			{"box": Vector3(9.4, 1.1, 0.08), "x": 7.3, "z": 0.05, "c": Color("#8a8a99"), "id": "fence", "label": "栏杆"},
			{"m": "city/watertower", "x": 9.6, "z": 2.4, "s": 3.0, "label": "水塔"},
			{"m": "city/bench", "x": 5.2, "z": 4.6, "s": 4.5, "id": "bench", "label": "长椅"},
			{"box": Vector3(2.4, 2.6, 1.6), "x": 1.4, "z": 1.0, "c": Color("#9a9aa8")},
			door(1.4, 1.86, "楼梯", "corridor"),
		],
	},
	"road": {
		"size": Vector2(22, 6), "floor": Color("#a2a5ae"), "outdoor": true,
		"spawn": Vector2(11, 4),
		"from": {"mall": Vector2(20.4, 3), "bedroom": Vector2(1.6, 3)},
		"spots": {"xiaoman": Vector2(8, 3.4), "zhouye": Vector2(14.4, 2.2)},
		"props": [
			{"m": "city/building_A", "x": 3, "z": -2.6, "s": 2.6},
			{"m": "city/building_C", "x": 8, "z": -2.6, "s": 2.4},
			{"m": "city/building_E", "x": 13.5, "z": -2.6, "s": 2.6, "id": "store", "label": "便利店"},
			{"box": Vector3(3.0, 0.5, 0.1), "x": 13.5, "z": 0.06, "y": 2.2, "c": Color("#4f9d8f"), "solid": false, "text": "便利店"},
			{"m": "city/building_D", "x": 19, "z": -2.6, "s": 2.4},
			{"m": "city/streetlight", "x": 4.4, "z": 0.5, "s": 3.4, "r": 90, "lamp": true},
			{"m": "city/streetlight", "x": 17.4, "z": 0.5, "s": 3.4, "r": 90, "lamp": true},
			{"m": "city/firehydrant", "x": 10.5, "z": 0.6, "s": 3.0},
			{"box": Vector3(0.6, 0.35, 0.3), "x": 5.2, "z": 1.4, "c": Color("#e08a3a"), "id": "cat", "label": "猫", "solid": false},
			{"box": Vector3(0.6, 0.35, 0.5), "x": 5.2, "z": 1.0, "c": Color("#7d8a63"), "solid": false},
			{"m": "city/road_straight", "x": 3, "z": 8.0, "s": 3.0, "r": 90, "solid": false},
			{"m": "city/road_straight", "x": 9, "z": 8.0, "s": 3.0, "r": 90, "solid": false},
			{"m": "city/road_straight_crossing", "x": 15, "z": 8.0, "s": 3.0, "r": 90, "solid": false},
			{"m": "city/road_straight", "x": 21, "z": 8.0, "s": 3.0, "r": 90, "solid": false},
			{"m": "city/car_sedan", "x": 6.5, "z": 7.6, "s": 3.0, "r": 90, "solid": false},
			mat(21.6, 3, 0.7, 2, "商场", "mall"),
			mat(0.4, 3, 0.7, 2, "回家", "bedroom"),
		],
	},
	"mall": {
		"size": Vector2(20, 9), "floor": Color("#d7d7e0"), "wall": Color("#8e86a8"),
		"spawn": Vector2(10, 7.6),
		"spots": {"xiaoman": Vector2(4, 2.4), "tingyu": Vector2(11.2, 2.4), "suwan": Vector2(15.2, 4.6)},
		"props": [
			{"box": Vector3(4, 2.0, 1.2), "x": 3.5, "z": 0.6, "c": Color("#e0a458"), "id": "tea", "label": "奶茶店", "text": "奶茶"},
			{"box": Vector3(4.2, 0.12, 0.5), "x": 3.5, "z": 1.35, "y": 1.9, "c": Color("#fff1d6"), "solid": false},
			{"box": Vector3(4, 2.0, 1.2), "x": 10, "z": 0.6, "c": Color("#5b8e7d"), "id": "books", "label": "书店", "text": "书店"},
			{"box": Vector3(4.2, 0.12, 0.5), "x": 10, "z": 1.35, "y": 1.9, "c": Color("#fff1d6"), "solid": false},
			{"box": Vector3(4, 2.0, 1.2), "x": 16.5, "z": 0.6, "c": Color("#bc5f8a"), "id": "claw", "label": "娃娃机", "text": "娃娃机"},
			{"box": Vector3(4.2, 0.12, 0.5), "x": 16.5, "z": 1.35, "y": 1.9, "c": Color("#fff1d6"), "solid": false},
			{"m": "furniture/couch_pillows", "x": 7.2, "z": 4.8, "s": 0.55, "label": "长椅", "id": "seat"},
			{"m": "furniture/cactus_medium_A", "x": 12.6, "z": 4.8, "s": 1.0},
			{"m": "furniture/lamp_standing", "x": 1.0, "z": 8.0, "s": 0.8},
			{"m": "furniture/lamp_standing", "x": 19.0, "z": 8.0, "s": 0.8},
			mat(10, 8.6, 2.2, 0.7, "出口", "road"),
		],
	},
	"bedroom": {
		"size": Vector2(10, 8), "floor": Color("#c9b79c"), "wall": Color("#e6d9c3"),
		"spawn": Vector2(5, 5.6),
		"props": [
			{"m": "furniture/bed_single_A", "x": 1.4, "z": 1.6, "s": F, "id": "bed", "label": "床"},
			{"m": "furniture/cabinet_small", "x": 4.4, "z": 0.45, "s": 0.8, "id": "diary", "label": "书架"},
			{"m": "furniture/book_set", "x": 4.4, "z": 0.45, "s": 0.6, "y": 0.9, "solid": false},
			{"m": "furniture/table_medium", "x": 7.6, "z": 1.0, "s": Vector3(0.75, 0.7, 0.55), "id": "study", "label": "书桌"},
			{"m": "furniture/chair_A_wood", "x": 7.6, "z": 1.9, "s": 0.62, "r": 180},
			{"m": "furniture/lamp_table", "x": 8.3, "z": 0.8, "s": 0.3, "y": 0.7, "solid": false, "lamp": true},
			{"m": "furniture/rug_rectangle_A", "x": 5, "z": 4.6, "s": 0.8, "solid": false},
			{"box": Vector3(2.4, 1.4, 0.06), "x": 6.4, "z": 0.05, "y": 1.0, "c": Color("#bfe3f5"), "solid": false},
			mat(5, 7.6, 2.0, 0.7, "出门", "road"),
		],
	},
}
