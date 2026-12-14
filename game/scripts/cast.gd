# 人物、地点、时段这些固定的名字。剧本里写中文，这里负责翻成程序用的 id。
extends RefCounted

# 剧本里说话人写"简称"或"全名"都行。
const PEOPLE := {
	"xiaoman": {"short": "小满", "full": "林小满", "color": Color("#f2849e")},
	"zhouye": {"short": "周野", "full": "周野", "color": Color("#67b26f")},
	"tingyu": {"short": "听雨", "full": "沈听雨", "color": Color("#9a8cc9")},
	"dazhuang": {"short": "大壮", "full": "陈大壮", "color": Color("#e0883a")},
	"suwan": {"short": "苏晚", "full": "苏晚", "color": Color("#4cb5b0")},
}
const ME_COLOR := Color("#4d7cc1")

# 不在地图上出现、只说话的人。要加新的，写在这里。
const EXTRAS := ["班主任", "妈妈", "店员", "教练", "同学", "广播", "摄影师", "老板"]

const PLACES := {
	"classroom": "教室",
	"corridor": "走廊",
	"cafeteria": "食堂",
	"library": "图书馆",
	"playground": "操场",
	"rooftop": "天台",
	"road": "放学路上",
	"mall": "商场",
	"bedroom": "自己的房间",
}
# 地图里地点栏的顺序
const PLACE_ORDER := ["classroom", "corridor", "library", "rooftop", "playground", "cafeteria", "road", "mall", "bedroom"]

const SLOT_NAMES := ["早上", "下午", "晚上"]
const WEEK := ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

# 头顶气泡：剧本里写 小满[笑]：……
const MOODS := {"笑": "♪", "惊": "！", "疑": "？", "汗": "；", "沉默": "……", "怒": "＃", "羞": "///", "叹": "～", "亮": "☆"}


static func person_id(name: String) -> String:
	if name == "我":
		return "me"
	if name == "旁白" or name == "":
		return ""
	for id in PEOPLE:
		if PEOPLE[id].short == name or PEOPLE[id].full == name:
			return id
	if name in EXTRAS:
		return "extra:" + name
	return "?"


static func display_name(who: String) -> String:
	if who == "me":
		return "我"
	if who.begins_with("extra:"):
		return who.substr(6)
	if PEOPLE.has(who):
		return PEOPLE[who].full
	return ""


static func short_name(who: String) -> String:
	return PEOPLE[who].short if PEOPLE.has(who) else display_name(who)


static func place_id(name: String) -> String:
	if name == "房间" or name == "家":
		return "bedroom"
	for id in PLACES:
		if PLACES[id] == name:
			return id
	return ""


static func slot_index(name: String) -> int:
	match name:
		"早上", "上午":
			return 0
		"下午", "放学后":
			return 1
		"晚上":
			return 2
	return -1


static func weekdays(name: String) -> Array:
	match name:
		"上学日":
			return [0, 1, 2, 3, 4]
		"周末":
			return [5, 6]
	var i := WEEK.find(name)
	return [i] if i >= 0 else []
