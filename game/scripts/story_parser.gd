# 读 story/ 里的剧本，变成程序能用的事件列表。格式说明见 story/怎么改.md。
extends RefCounted

const Cast := preload("res://scripts/cast.gd")

const HEADER_KEYS := ["类型", "人物", "地点", "时段", "天数", "星期", "需要", "没有", "之后", "约好", "关系", "物件", "群", "提醒", "邀请", "日期"]
const TYPES := ["固定", "同行", "偶发", "闲聊", "日常", "短信", "邀约", "下次", "尾声"]

var events: Array = []         # 按文件里的顺序
var by_id: Dictionary = {}
var schedule: Array = []       # [{who, slot, place, days, from, to, pinned}]  pinned：写了天数（那几天 TA 一定在那）
var errors: Array = []         # "文件:行: 说明"
var intro: Array = []          # 开场字卡 [{title, lines}]（开场.txt）

var _file := ""


func load_dir(dir_path: String) -> void:
	var names := []
	for f in DirAccess.get_files_at(dir_path):
		if f.ends_with(".txt"):
			names.append(f)
	names.sort()
	for f in names:
		var text := FileAccess.get_file_as_string(dir_path.path_join(f))
		if f == "日程.txt":
			parse_schedule(text, f)
		elif f == "开场.txt":
			parse_intro(text)
		else:
			parse_text(text, f)


func _err(line: int, msg: String) -> void:
	errors.append("%s:%d: %s" % [_file, line, msg])


static func _strip_comment(s: String) -> String:
	var i := s.find("#")
	# 只把行首或空格后的 # 当注释，免得误伤台词里的符号
	while i >= 0:
		if i == 0 or s[i - 1] == " " or s[i - 1] == "\t":
			return s.substr(0, i)
		i = s.find("#", i + 1)
	return s


static func _split_colon(s: String) -> Array:
	var a := s.find("：")
	var b := s.find(":")
	var i := a if b < 0 or (a >= 0 and a < b) else b
	if i < 0:
		return []
	return [s.substr(0, i).strip_edges(), s.substr(i + 1).strip_edges()]


# ---------- 开场字卡 ----------
# 一张卡一段，段和段之间空一行；第一行是标题，下面是正文
func parse_intro(text: String) -> void:
	var card := {}
	for raw in text.split("\n"):
		if raw.strip_edges() == "":
			card = {}   # 空行：下一行开始新的一张
			continue
		var s := _strip_comment(raw).strip_edges()
		if s == "":
			continue   # 整行是注释
		if card.is_empty():
			card = {"title": s, "lines": []}
			intro.append(card)
		else:
			card.lines.append(s)


# ---------- 日程 ----------
func parse_schedule(text: String, file := "日程.txt") -> void:
	_file = file
	var n := 0
	for raw in text.split("\n"):
		n += 1
		var s := _strip_comment(raw).strip_edges()
		if s == "":
			continue
		var parts := Array(s.split(" ", false))
		if parts.size() < 3:
			_err(n, "日程要写成：人物 时段 地点 [星期…] [天数:18]")
			continue
		var who := Cast.person_id(parts[0])
		var slot := Cast.slot_index(parts[1])
		var place := Cast.place_id(parts[2])
		if not Cast.PEOPLE.has(who):
			_err(n, "不认识的人：" + parts[0])
		if slot < 0:
			_err(n, "不认识的时段：" + parts[1])
		if place == "" and parts[2] != "不在":
			_err(n, "不认识的地点：" + parts[2])
		var days := []
		var from := 30
		var to := 1
		var pinned := false
		for d in parts.slice(3):
			var kv := _split_colon(d)
			if kv.size() == 2 and kv[0] == "天数":   # 只在这几天（倒数第几天），比如群里说了周野那天下午在商场
				var r: PackedStringArray = kv[1].split("-")
				from = int(r[0])
				to = int(r[1]) if r.size() > 1 else from
				if from < to or to < 1 or from > 30:
					_err(n, "天数写成 天数:18 或 天数:18-16（从大到小，倒数第几天）")
				pinned = true
				continue
			var w := Cast.weekdays(d)
			if w.is_empty():
				_err(n, "不认识的星期：" + d)
			days.append_array(w)
		schedule.append({"who": who, "slot": slot, "place": place, "days": days, "from": from, "to": to, "pinned": pinned})


# ---------- 剧本 ----------
func parse_text(text: String, file: String) -> void:
	_file = file
	var lines := text.split("\n")
	var ev = null
	var in_header := false
	var items := []
	var n := 0
	for raw in lines:
		n += 1
		var no_comment := _strip_comment(raw.replace("\t", "  ").replace("\r", ""))
		var s := no_comment.strip_edges()
		if s.begins_with("==="):
			if ev != null:
				_finish(ev, items)
			var id := s.substr(3).strip_edges()
			ev = _new_event(id, n)
			items = []
			in_header = true
			continue
		if s == "":
			continue
		if ev == null:
			_err(n, "这一行不在任何事件里（事件要以 === 名字 开头）")
			continue
		if in_header:
			var kv := _split_colon(s)
			if kv.size() == 2 and kv[0] in HEADER_KEYS:
				_header(ev, kv[0], kv[1], n)
				continue
			in_header = false
		var indent := no_comment.length() - no_comment.lstrip(" ").length()
		items.append({"indent": indent, "text": s, "line": n})
	if ev != null:
		_finish(ev, items)


func _new_event(id: String, line: int) -> Dictionary:
	if id == "":
		_err(line, "=== 后面要写事件名")
	if by_id.has(id):
		_err(line, "事件名重复：" + id)
	return {
		"id": id, "type": "同行", "cast": [], "map": "", "slots": [0, 1, 2],
		"from": 30, "to": 1, "weekdays": [], "need": [], "lack": [], "after": [], "dated": [],
		"rel": {}, "obj": "", "group": "", "remind": "", "invite": "", "date": "", "body": [], "file": _file, "line": line,
	}


func _header(ev: Dictionary, key: String, value: String, n: int) -> void:
	var words := Array(value.split(" ", false))
	match key:
		"类型":
			if value not in TYPES:
				_err(n, "类型只能是：" + " ".join(TYPES))
			ev.type = value
		"人物":
			for w in words:
				var who := Cast.person_id(w)
				if not Cast.PEOPLE.has(who) and not Cast.MODELED.has(w):
					_err(n, "不认识的人：" + w + ("（配角要在 cast.gd 的 MODELED 里有模型才能写进 人物）" if who.begins_with("extra:") else ""))
				ev.cast.append(who)
		"地点":
			ev.map = Cast.place_id(value)
			if ev.map == "":
				_err(n, "不认识的地点：" + value)
		"时段":
			ev.slots = []
			for w in words:
				var i := Cast.slot_index(w)
				if i < 0:
					_err(n, "不认识的时段：" + w)
				ev.slots.append(i)
		"天数":
			var r := value.split("-")
			ev.from = int(r[0])
			ev.to = int(r[1]) if r.size() > 1 else ev.from
			if ev.from < ev.to or ev.to < 1 or ev.from > 30:
				_err(n, "天数写成 30-24 这样（从大到小，倒数第几天）")
		"星期":
			for w in words:
				var d := Cast.weekdays(w)
				if d.is_empty():
					_err(n, "不认识的星期：" + w)
				ev.weekdays.append_array(d)
		"需要":
			ev.need.append_array(words)
		"没有":
			ev.lack.append_array(words)
		"之后":
			ev.after.append_array(words)
		"约好":
			ev.dated.append_array(words)
		"关系":
			if words.size() % 2 != 0:
				_err(n, "关系写成：小满 3 周野 2")
			for i in range(0, words.size() - 1, 2):
				var who := Cast.person_id(words[i])
				if not Cast.PEOPLE.has(who):
					_err(n, "不认识的人：" + words[i])
				ev.rel[who] = int(words[i + 1])
		"物件":
			ev.obj = value
		"群":
			ev.group = value
		"提醒":
			ev.remind = value
		"邀请":   # 问"要一起度过吗"时，由 TA 说的这一句代替通用的问法
			ev.invite = value
		"日期":   # 尾声前那张日期卡上的字
			ev.date = value


func _finish(ev: Dictionary, items: Array) -> void:
	if ev.invite != "" and ev.type not in ["同行", "日常"]:
		_err(ev.line, "邀请：只能写在同行、日常事件里（问要不要一起度过的时候用）")
	if ev.type == "尾声" and ev.date == "":
		_err(ev.line, "尾声要写 日期：（播之前那张卡片上的字，比如 七月 · 高考后）")
	var r := _block(items, 0, items[0].indent if items.size() > 0 else 0)
	ev.body = r[0]
	if r[1] < items.size():
		_err(items[r[1]].line, "缩进不对")
	events.append(ev)
	by_id[ev.id] = ev


# 一段同样缩进的内容。返回 [节点列表, 下一个没读的位置]
func _block(items: Array, i: int, indent: int) -> Array:
	var nodes := []
	var last_choice := false
	while i < items.size():
		var it: Dictionary = items[i]
		if it.indent < indent:
			break
		if it.indent > indent:
			_err(it.line, "缩进不对（多了空格？）")
			i += 1
			continue
		var s: String = it.text
		i += 1
		var child_indent: int = items[i].indent if i < items.size() and items[i].indent > indent else -1
		if s.begins_with("*"):
			var t := _take_fx(s.substr(1).strip_edges(), it.line)
			var opt := {"text": t[0], "fx": t[1], "body": []}
			if child_indent >= 0:
				var r := _block(items, i, child_indent)
				opt.body = r[0]
				i = r[1]
			if last_choice:
				nodes.back().options.append(opt)
			else:
				nodes.append({"k": "choose", "options": [opt], "line": it.line})
			last_choice = true
			continue
		last_choice = false
		if s.begins_with("?") or s.begins_with("？"):
			var node := {"k": "if", "cond": _cond(s.substr(1).strip_edges(), it.line), "body": [], "line": it.line}
			if child_indent >= 0:
				var r := _block(items, i, child_indent)
				node.body = r[0]
				i = r[1]
			nodes.append(node)
		elif s.begins_with(">"):
			var w := Array(s.substr(1).strip_edges().split(" ", false))
			nodes.append({"k": "cmd", "name": w[0] if w.size() > 0 else "", "args": w.slice(1), "line": it.line})
		else:
			_line(s, it.line, nodes)
		if child_indent >= 0 and i < items.size() and items[i].indent == child_indent:
			_err(items[i].line, "只有 * 选项 和 ? 条件 下面可以缩进")
			while i < items.size() and items[i].indent > indent:
				i += 1
	return [nodes, i]


func _cond(s: String, n: int) -> Dictionary:
	var w := Array(s.split(" ", false))
	if w.size() != 2 or w[0] not in ["有", "没有", "去过", "没去过"]:
		_err(n, "条件写成：? 有 标记 / ? 没有 标记 / ? 去过 事件 / ? 没去过 事件")
		return {"kind": "flag", "neg": false, "name": ""}
	return {"kind": "flag" if w[0] in ["有", "没有"] else "done", "neg": w[0].begins_with("没"), "name": w[1]}


func _line(s: String, n: int, nodes: Array) -> void:
	var t := _take_fx(s, n)
	if t[0] != "":
		_speech(t[0], s, n, nodes)
	# 行尾的效果在这句台词之后生效
	if t[1].size() > 0:
		nodes.append({"k": "fx", "fx": t[1], "line": n})


func _speech(text: String, s: String, n: int, nodes: Array) -> void:
	var kv := _split_colon(text)
	if kv.size() != 2:
		_err(n, "看不懂这一行（台词要写成 名字：内容）：" + s)
		return
	var who_part: String = kv[0]
	var mood := ""
	var b := who_part.find("[")
	if b >= 0 and who_part.ends_with("]"):
		mood = who_part.substr(b + 1, who_part.length() - b - 2)
		who_part = who_part.substr(0, b)
		if not Cast.MOODS.has(mood):
			_err(n, "不认识的表情：" + mood + "（可用：" + " ".join(Cast.MOODS) + "）")
	var who := Cast.person_id(who_part)
	if who == "?":
		_err(n, "不认识的说话人：" + who_part)
	nodes.append({"k": "line", "who": who, "mood": mood, "text": kv[1], "line": n})


# 把行尾的 [效果] 拿下来。返回 [剩下的文字, 效果列表]
func _take_fx(s: String, n: int) -> Array:
	var fx := []
	s = s.strip_edges()
	while s.ends_with("]"):
		var open := s.rfind("[")
		if open < 0:
			break
		var inner := s.substr(open + 1, s.length() - open - 2)
		var e := _fx(inner, n)
		if e.is_empty():
			break
		fx.push_front(e)
		s = s.substr(0, open).strip_edges()
	return [s, fx]


func _fx(inner: String, n: int) -> Dictionary:
	var w := Array(inner.split(" ", false))
	if w.is_empty():
		return {}
	match w[0]:
		"小满对你", "小满对周野":
			if w.size() != 2:
				_err(n, "写成 [小满对你 +8]")
				return {}
			return {"op": "love", "target": "me" if w[0] == "小满对你" else "zhou", "n": int(w[1])}
		"亲近":
			if w.size() == 2:
				return {"op": "close", "who": "", "n": int(w[1])}
			if w.size() == 3:
				var who := Cast.person_id(w[1])
				if not Cast.PEOPLE.has(who):
					_err(n, "不认识的人：" + w[1])
				return {"op": "close", "who": who, "n": int(w[2])}
			_err(n, "写成 [亲近 +1] 或 [亲近 听雨 +1]")
			return {}
		"标记", "去掉标记":
			if w.size() != 2:
				_err(n, "写成 [标记 名字]")
				return {}
			return {"op": "flag" if w[0] == "标记" else "unflag", "name": w[1]}
		"赴约":
			if w.size() != 2:
				_err(n, "写成 [赴约 事件名]")
				return {}
			return {"op": "date", "name": w[1]}
		"卡片":   # 印在最后谢幕卡片上的一行字（真结局用）
			if w.size() < 2:
				_err(n, "写成 [卡片 一行字]")
				return {}
			return {"op": "card", "text": " ".join(w.slice(1))}
	return {}
