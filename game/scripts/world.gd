# 游戏规则：什么时候能去哪、谁在哪、哪些事件能发生、怎么播一个事件。
# 不碰画面，测试里可以直接用。
extends RefCounted

const Cast := preload("res://scripts/cast.gd")

const PLAYABLE_DAYS := 30     # 倒数第 30 天到第 1 天
const RANDOM_CHANCE := 0.3    # 每个时段开始时撞上偶发事件的概率
const ONCE_TYPES := ["固定", "同行", "偶发", "短信", "邀约", "尾声"]  # 发生过就不再发生；闲聊、日常同行可以重复

var story   # story_parser.gd
var state   # game_state.gd
var rng := RandomNumberGenerator.new()


func _init(story_, state_) -> void:
	story = story_
	state = state_


# ---------- 时间和地点 ----------
func is_school_time() -> bool:
	return state.weekday() < 5 and state.slot < 2


func place_open(map: String) -> bool:
	var weekday: int = state.weekday()
	match map:
		"classroom", "corridor", "library", "rooftop", "playground", "cafeteria", "hall":
			return is_school_time()
		"road", "bedroom":
			return not (weekday < 5 and state.slot == 0)
		"mall":
			return not (weekday < 5 and state.slot == 0) and not (state.slot == 2 and state.left() % 4 == 0)
	return false


func closed_reason(map: String) -> String:
	if map == "mall" and state.slot == 2:
		return "商场已经打烊了。"
	if map in ["classroom", "corridor", "library", "rooftop", "playground", "cafeteria", "hall"]:
		return "学校已经关门了。" if state.weekday() < 5 else "周末学校不开门。"
	return "现在还在上课，去不了。"


func open_places() -> Array:
	return Cast.PLACE_ORDER.filter(func(m): return place_open(m))


# 每个时段开始时玩家角色在哪。上学日：早上、下午在学校，晚上在家。周末：上午在家，下午在商场，晚上在家。
func default_place() -> String:
	if state.weekday() < 5:
		return ["classroom", "classroom", "bedroom"][state.slot]
	return ["bedroom", "mall", "bedroom"][state.slot]


# 剧本里写 [标记 结局] 就是播完结局了
func is_last_day_over() -> bool:
	return state.day >= PLAYABLE_DAYS or state.has_flag("结局")


# ---------- 事件条件 ----------
func available(ev: Dictionary, map := "") -> bool:
	if ev.type in ONCE_TYPES and ev.id in state.done:
		return false
	if map != "" and ev.map != "" and ev.map != map:
		return false
	if state.slot not in ev.slots:
		return false
	var left: int = state.left()
	if left > ev.from or left < ev.to:
		return false
	if not ev.weekdays.is_empty() and state.weekday() not in ev.weekdays:
		return false
	return _conds(ev)


# 和日子、时段无关的那些条件：标记、看过的事件、约好的事、关系
func _conds(ev: Dictionary) -> bool:
	for f in ev.need:
		if not state.has_flag(f):
			return false
	for f in ev.lack:
		if state.has_flag(f):
			return false
	for e in ev.after:
		if e not in state.done:
			return false
	for e in ev.dated:   # 短信里答应了、还没去的约
		if e not in state.dates:
			return false
	for who in ev.rel:
		if state.rel[who] < ev.rel[who]:
			return false
	return true


func _of_type(t: String) -> Array:
	return story.events.filter(func(e): return e.type == t)


# 结局播完以后要播的尾声（按文件顺序）。这时三十天已经过完了，只看标记、看过的事件和关系
func epilogues() -> Array:
	return _of_type("尾声").filter(func(e): return e.id not in state.done and _conds(e))


# 一进时段就自动播的固定剧情。学校关门了也照样播（彩排夜、毕业晚会在晚上）
func autos() -> Array:
	return _of_type("固定").filter(func(e): return available(e))


func randoms() -> Array:
	return _of_type("偶发").filter(func(e): return e.map != "" and place_open(e.map) and available(e))


func messages_due() -> Array:
	return _of_type("短信").filter(func(e): return available(e))


# 现在该赴的约（没有就是 null）
func date_due():
	for id in state.dates:
		if available(story.by_id[id]):
			return story.by_id[id]
	return null


# 过了日子还没赴的约（同一个时段答应了两个，只去了先答应的那个）：新的一天开始时清掉，返回清掉的
func drop_missed_dates() -> Array:
	var missed: Array = state.dates.filter(func(id): return state.left() < story.by_id[id].to)
	state.dates = state.dates.filter(func(id): return id not in missed)
	return missed


# 查看物件触发的事件（不是偶发的那种）
func object_event(obj: String, map: String):
	for e in story.events:
		if e.obj == obj and e.type == "同行" and e.cast.is_empty() and available(e, map):
			return e
	return null


# ---------- 谁在哪 ----------
# 一个人同一时刻只出现在一处。先排有剧情的同行事件（文件里的顺序先到先得），再按日程。
# 例外：日程里写了天数的行（群里、短信里说了 TA 那天在哪）比剧情优先，TA 一定在那儿，别处的剧情留到以后。
# 返回 { 地图: [{who, ev}] }，ev 是此处能触发的剧情（没有就是 null）。
func placement() -> Dictionary:
	var by_map := {}
	var used := {}
	for e in story.events:
		if e.type != "同行" or e.cast.size() != 1 or e.map == "":
			continue
		var who: String = e.cast[0]
		if used.has(who) or not place_open(e.map) or not available(e, e.map):
			continue
		var row = _schedule_row(who)
		if row != null and row.pinned and row.place != e.map:
			continue
		used[who] = true
		by_map.get_or_add(e.map, []).append({"who": who, "ev": e})
	for who in Cast.PEOPLE:
		if used.has(who):
			continue
		var place := scheduled_place(who)
		if place != "" and place_open(place):
			by_map.get_or_add(place, []).append({"who": who, "ev": null})
	return by_map


func scheduled_place(who: String) -> String:
	var row = _schedule_row(who)
	return row.place if row != null else ""


# 日程里对上现在（时段、星期、天数）的那一行：写了天数的行先算，再按顺序找第一条；没有就是 null
func _schedule_row(who: String):
	var left: int = state.left()
	var first = null
	for row in story.schedule:
		if row.who == who and row.slot == state.slot and (row.days.is_empty() or state.weekday() in row.days) \
				and left <= row.from and left >= row.to:
			if row.pinned:
				return row
			if first == null:
				first = row
	return first


# ---------- 闲聊和同行 ----------
func pick_chat(who: String, map: String):
	var pool: Array = _of_type("闲聊").filter(func(e): return who in e.cast and available(e, map))
	# 越具体的越先说：约好的提醒最先，天数越窄越靠前，一样宽的按文件顺序。兜底的那句最后才轮到
	var order := {}
	for i in pool.size():
		order[pool[i].id] = i
	var width := func(e): return -1 if not e.dated.is_empty() else e.from - e.to
	pool.sort_custom(func(a, b):
		var wa: int = width.call(a)
		var wb: int = width.call(b)
		return wa < wb or (wa == wb and order[a.id] < order[b.id]))
	return _least_seen(pool, true)


# 问"要一起度过吗"时选了"下次吧"，对方回的话
func pick_decline(who: String, map: String):
	var pool: Array = _of_type("下次").filter(func(e): return who in e.cast and available(e, map))
	return _least_seen(pool, true)


# 查看物件时的描述（闲聊类型、写了 物件：，没写人物）
func pick_object_chat(obj: String, map: String):
	var pool: Array = _of_type("闲聊").filter(func(e): return e.obj == obj and e.cast.is_empty() and available(e, map))
	return _least_seen(pool, true)


# 和某人一起度过这个时段，有哪些选择。
#   story：TA 的关系线（头顶有感叹号的那种）
#   group：可以叫上另一个人的多人事件（三人行）
#   daily：没有新剧情时的日常同行，同一个人一天最多一次
func hangout_options(who: String, map: String, story_ev) -> Dictionary:
	var group = null
	for e in story.events:
		if e.type == "同行" and e.cast.size() > 1 and who in e.cast and available(e) and place_open(e.map):
			group = e
			break
	var daily = null
	if story_ev == null and int(state.daily.get(who, -1)) != state.day:
		var pool: Array = _of_type("日常").filter(func(e): return who in e.cast and available(e, map))
		daily = _least_seen(pool, false)
	return {"story": story_ev, "group": group, "daily": daily}


# 看得最少的那些里，按文件顺序取第一个（first=true）或随机取一个
func _least_seen(pool: Array, first: bool):
	if pool.is_empty():
		return null
	var low := 1 << 30
	for e in pool:
		low = mini(low, int(state.seen.get(e.id, 0)))
	var best := pool.filter(func(e): return int(state.seen.get(e.id, 0)) == low)
	return best[0] if first else best[rng.randi_range(0, best.size() - 1)]


# ---------- 播放事件 ----------
# presenter 负责显示：
#   await show_line(who, mood, text)
#   await show_choices(texts) -> 选了第几个
#   await run_command(name, args)
#   toast(text)
func run(ev: Dictionary, presenter) -> void:
	await _nodes(ev.body, ev, presenter)
	if ev.type in ONCE_TYPES:
		if ev.id not in state.done:
			state.done.append(ev.id)
	else:
		state.seen[ev.id] = int(state.seen.get(ev.id, 0)) + 1
	state.dates.erase(ev.id)
	if ev.type in ["同行", "日常", "邀约"]:
		for who in ev.cast:
			if state.rel.has(who):   # 有模型的配角（奶奶）不算
				state.rel[who] += 1
	if ev.type == "日常":
		for who in ev.cast:
			state.daily[who] = state.day


func _nodes(nodes: Array, ev: Dictionary, presenter) -> void:
	for node in nodes:
		match node.k:
			"line":
				await presenter.show_line(node.who, node.mood, node.text)
			"fx":
				apply_fx(node.fx, ev, presenter)
			"choose":
				var texts := []
				for o in node.options:
					texts.append(o.text)
				var clash := _clash_note(node.options)
				if clash != "":
					await presenter.show_line("", "", clash)
				var i: int = await presenter.show_choices(texts)
				var opt: Dictionary = node.options[i]
				apply_fx(opt.fx, ev, presenter)
				await _nodes(opt.body, ev, presenter)
			"if":
				if check(node.cond):
					await _nodes(node.body, ev, presenter)
			"cmd":
				await presenter.run_command(node.name, node.args)


# 回短信的选项里有赴约，而那个时段已经答应了别人：回复之前先提示一句。还是可以答应，到时候只去先答应的那个
func _clash_note(options: Array) -> String:
	for o in options:
		for e in o.fx:
			if e.op != "date":
				continue
			var a: Dictionary = story.by_id[e.name]
			for id in state.dates:
				var b: Dictionary = story.by_id[id]
				# 两个约重叠、又还没过去的日子：倒数第 last 天到第 maxi(a.to, b.to) 天
				var last: int = mini(mini(a.from, b.from), state.left())
				if id != e.name and a.slots.any(func(s): return s in b.slots) and last >= maxi(a.to, b.to):
					return "提示：那个时段你已经答应了%s。" % "和".join(PackedStringArray(b.cast.map(Cast.short_name)))
	return ""


func check(cond: Dictionary) -> bool:
	var yes: bool = state.has_flag(cond.name) if cond.kind == "flag" else cond.name in state.done
	return yes != cond.neg


func apply_fx(fx: Array, ev: Dictionary, presenter) -> void:
	for e in fx:
		match e.op:
			"love":
				state.love[e.target] += e.n
			"close":
				var whos: Array = [e.who] if e.who != "" else ev.cast
				for w in whos:
					if state.rel.has(w):   # 有模型的配角（奶奶）不算
						state.rel[w] += e.n
			"flag":
				state.add_flag(e.name)
			"unflag":
				state.flags.erase(e.name)
			"date":
				state.dates.append(e.name)
			"card":
				if e.text not in state.card:
					state.card.append(e.text)


# 短信：台词进手机，"我"说的话是你的回复，旁白是系统提示（"撤回了一条消息"）。
# 有选项的短信是邀约（is_invite），要当场回复；没有选项的直接收下。
static func is_invite(ev: Dictionary) -> bool:
	return ev.body.any(func(n): return n.k == "choose")


static func chat_of(ev: Dictionary) -> String:
	return ev.group if ev.group != "" else ev.cast[0]


func receive_messages(ev: Dictionary, presenter) -> void:
	for node in ev.body:
		if node.k == "line":
			add_message(chat_of(ev), node.who, node.text)
			if node.who != "me":
				state.unread[chat_of(ev)] = state.unread.get(chat_of(ev), 0) + 1
		elif node.k == "fx":
			apply_fx(node.fx, ev, presenter)
	state.done.append(ev.id)


func add_message(chat: String, who: String, text: String) -> void:
	state.messages.append({"chat": chat, "who": who, "text": text, "day": state.left(), "slot": state.slot})
