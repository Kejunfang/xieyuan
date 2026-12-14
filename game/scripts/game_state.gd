# 会被存档的全部内容。
extends RefCounted

static var save_path := "user://save.json"   # 自动试玩时换成别的文件，不碰真存档
const VERSION := 1  # 改了存档结构就加一，旧存档不会读错

var day := 0          # 0 = 倒数第 30 天
var slot := 0         # 0 早上 1 下午 2 晚上
var loc := "classroom"
var rel := {"xiaoman": 0, "zhouye": 0, "tingyu": 0, "dazhuang": 0, "suwan": 0}  # 亲近度（不显示）
var love := {"me": 0, "zhou": 0}  # 隐藏：小满对你（假的）、小满对周野（真的）
var flags: Array = []
var done: Array = []   # 发生过的事件
var seen := {}         # 闲聊、日常同行看过几次
var notes := {}        # 手机通讯录备注 {who: [文字]}
var messages: Array = []  # 短信 [{who, text, day}]
var unread := 0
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


func add_note(who: String, text: String) -> bool:
	var list: Array = notes.get(who, [])
	if text in list:
		return false
	list.append(text)
	notes[who] = list
	return true


func to_dict() -> Dictionary:
	return {
		"v": VERSION, "day": day, "slot": slot, "loc": loc, "rel": rel, "love": love,
		"flags": flags, "done": done, "seen": seen, "notes": notes,
		"messages": messages, "unread": unread, "pending": pending,
	}


func from_dict(d: Dictionary) -> bool:
	if int(d.get("v", 0)) != VERSION:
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
	notes = d.notes
	messages = d.messages.map(func(m): return {"who": m.who, "text": m.text, "day": int(m.day)})
	unread = int(d.unread)
	pending = d.pending
	return true


func save() -> void:
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(to_dict()))


static func load_saved():
	if not FileAccess.file_exists(save_path):
		return null
	var d = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if typeof(d) != TYPE_DICTIONARY:
		return null
	var s = load("res://scripts/game_state.gd").new()
	return s if s.from_dict(d) else null


static func erase_saved() -> void:
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
