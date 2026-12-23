# 会被存档的全部内容。
extends RefCounted

static var save_path := "user://save.json"   # 自动试玩时换成别的文件，不碰真存档
const VERSION := 3  # 改了存档结构就加一，旧存档不会读错（from_dict 能读的旧版本在 OLD 里）
const OLD := [2]

var day := 0          # 0 = 倒数第 30 天
var slot := 0         # 0 早上 1 下午 2 晚上
var loc := "classroom"
var rel := {"xiaoman": 0, "zhouye": 0, "tingyu": 0, "dazhuang": 0, "suwan": 0}  # 亲近度（不显示）
var love := {"me": 0, "zhou": 0}  # 隐藏：小满对你（假的）、小满对周野（真的）
var flags: Array = []
var done: Array = []   # 发生过的事件
var seen := {}         # 闲聊、日常同行看过几次
var daily := {}        # 和谁最近一次日常同行是哪天 {who: day}（一天最多一次）
var guide := 0         # 新手引导做到第几步（main.gd 的 GUIDE；跳过或做完就不再出现）
var card: Array = []   # 印在最后谢幕卡片上的话（剧本 [卡片 …]）
var messages: Array = []  # 短信 [{chat, who, text, day, slot}]。chat：哪个会话（人的 id，或群名）；who 空 = 系统提示（撤回了一条消息）
var unread := {}       # {会话: 未读几条}
var dates: Array = []  # 答应了、还没赴的约（邀约事件的名字）
var pending := ""      # 偶发事件触发了还没播完，读档后接着播


func left() -> int:
	return 30 - day


func weekday() -> int:
	return day % 7


func has_flag(f: String) -> bool:
	return f in flags


func add_flag(f: String) -> void:
	if f not in flags:
		flags.append(f)


func unread_total() -> int:
	var n := 0
	for k in unread:
		n += unread[k]
	return n


func to_dict() -> Dictionary:
	return {
		"v": VERSION, "day": day, "slot": slot, "loc": loc, "rel": rel, "love": love,
		"flags": flags, "done": done, "seen": seen, "daily": daily, "guide": guide, "card": card,
		"messages": messages, "unread": unread, "dates": dates, "pending": pending,
	}


func from_dict(d: Dictionary) -> bool:
	if int(d.get("v", 0)) != VERSION and int(d.get("v", 0)) not in OLD:
		return false
	day = int(d.day)
	slot = int(d.slot)
	loc = d.loc
	for k in d.rel:
		rel[k] = int(d.rel[k])
	for k in d.love:
		love[k] = int(d.love[k])
	flags = d.flags
	done = d.done
	seen = {}
	for k in d.seen:
		seen[k] = int(d.seen[k])
	daily = {}
	var dd: Dictionary = d.get("daily", {})   # 旧存档没有这一项
	for k in dd:
		daily[k] = int(dd[k])
	guide = int(d.get("guide", 0))   # 第 2 版存档没有这两项（也不存通讯录了）
	card = d.get("card", [])
	messages = d.messages.map(func(m): return {"chat": m.chat, "who": m.who, "text": m.text, "day": int(m.day), "slot": int(m.slot)})
	unread = {}
	for k in d.unread:
		unread[k] = int(d.unread[k])
	dates = d.dates
	pending = d.pending
	return true


# ---------- 存档位：0 是自动存档（每个时段、每次换地方都存），1～6 是手动存的 ----------
const SLOTS := 6


# 手动存档和自动存档放在同一个文件夹（测试时把 save_path 换到别处，就碰不到真存档）
static func slot_path(i: int) -> String:
	return save_path if i == 0 else save_path.get_base_dir().path_join("slot%d.json" % i)


static func thumb_path(i: int) -> String:   # 手动存档的小截图
	return save_path.get_base_dir().path_join("slot%d.png" % i)


func save(path := "") -> void:
	var d := to_dict()
	d["at"] = Time.get_datetime_string_from_system(false, true).substr(0, 16)   # 存档时间，读档界面上显示
	var f := FileAccess.open(path if path != "" else save_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(d))


# 存档文件里的原样内容（读档界面显示日期、地点用）。没有或读不了返回空字典
static func peek(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY or (int(d.get("v", 0)) != VERSION and int(d.get("v", 0)) not in OLD):
		return {}
	return d


static func load_saved(path := ""):
	var d := peek(path if path != "" else save_path)
	if d.is_empty():
		return null
	var s = load("res://scripts/game_state.gd").new()
	return s if s.from_dict(d) else null


static func erase_saved() -> void:
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
