# 运行：/Applications/Godot.app/Contents/MacOS/Godot --headless --path game -s res://tests/run_tests.gd
# 检查剧本有没有写错、守初衷的规则、机器人随机玩很多遍会不会卡住、字体缺不缺字。
extends SceneTree

const Parser := preload("res://scripts/story_parser.gd")
const GameState := preload("res://scripts/game_state.gd")
const World := preload("res://scripts/world.gd")
const Cast := preload("res://scripts/cast.gd")
const Places := preload("res://scripts/places.gd")
const Person := preload("res://scripts/person.gd")
const Items := preload("res://scripts/items.gd")
const PlaceBuilder := preload("res://scripts/place_builder.gd")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check_slots() -> void:
	var real := GameState.save_path
	GameState.save_path = "user://_test_saves/save.json"
	DirAccess.make_dir_recursive_absolute("user://_test_saves")
	var s = GameState.new()
	s.day = 12
	s.slot = 2
	s.loc = "rooftop"
	s.add_flag("trio")
	s.save(GameState.slot_path(3))
	s.save()
	var d := GameState.peek(GameState.slot_path(3))
	_ok(d.get("at", "") != "", "存档里没有存档时间")
	var back = GameState.load_saved(GameState.slot_path(3))
	_ok(back != null and back.day == 12 and back.slot == 2 and back.loc == "rooftop" and back.has_flag("trio"), "存档位 3 读出来和存进去的不一样")
	_ok(GameState.load_saved() != null, "自动存档读不出来")
	_ok(GameState.peek(GameState.slot_path(4)).is_empty(), "空的存档位不该读出东西")
	_ok(GameState.slot_path(3).begins_with("user://_test_saves/"), "手动存档没有跟着自动存档放在同一个文件夹")
	for f in DirAccess.get_files_at("user://_test_saves"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://_test_saves/" + f))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://_test_saves"))
	GameState.save_path = real


func _ok(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("  ✗ " + msg)


func _run() -> void:
	print("0. 脚本都能编译（下面的检查只用到一部分脚本，别的写错了这里才查得出来）")
	for f in DirAccess.get_files_at("res://scripts"):
		if f.ends_with(".gd"):
			var sc = load("res://scripts/" + f)
			_ok(sc != null and sc.can_instantiate(), "scripts/%s 编译不过，游戏打不开（错误信息在上面）" % f)

	print("0b. 存档位：存进去、读出来一样（放在临时文件夹，不碰真存档）")
	_check_slots()

	var story = Parser.new()
	story.load_dir("res://story")
	print("剧本：%d 个事件，%d 行日程" % [story.events.size(), story.schedule.size()])

	print("1. 剧本格式")
	for e in story.errors:
		_ok(false, e)

	print("2. 引用检查")
	_check_refs(story)
	_check_dark_end(story)

	print("3. 守初衷：小满对你 只在三人事件或照周野提示做的事件里上涨")
	for ev in story.events:
		if _has_love_me(ev.body):
			var trio: bool = "xiaoman" in ev.cast and "zhouye" in ev.cast
			var tip: bool = ev.need.any(func(f): return f.begins_with("tip"))
			_ok(trio or tip, "%s:%d %s 里有 [小满对你]，但它既不是三人事件，也不需要 tip 开头的标记" % [ev.file, ev.line, ev.id])

	print("4. 机器人随机玩 200 遍")
	await _bots(story, 200)

	print("5. 字体")
	_check_font(story)

	print("6. 解析器自测")
	_parser_selftest()

	print("7. 地图：出生点、人站的位置不在墙里、家具里")
	await _check_places()

	print("8. 过场：人名、位置、动作写对了没有，走的路上有没有东西挡着，人有没有叠在一起、陷进家具里")
	await _check_staging(story)

	print("9. 角色模型")
	_check_models()

	if failures == 0:
		print("全部通过")
	else:
		printerr("%d 处失败" % failures)
	quit(1 if failures else 0)


func _has_love_me(nodes: Array) -> bool:
	for n in nodes:
		if n.k == "fx" and n.fx.any(func(e): return e.op == "love" and e.target == "me"):
			return true
		if n.k == "choose":
			for o in n.options:
				if o.fx.any(func(e): return e.op == "love" and e.target == "me") or _has_love_me(o.body):
					return true
		if n.k == "if" and _has_love_me(n.body):
			return true
	return false


func _collect(nodes: Array, out: Dictionary) -> void:
	for n in nodes:
		var fxs: Array = []
		if n.k == "fx":
			fxs = n.fx
		elif n.k == "choose":
			for o in n.options:
				fxs.append_array(o.fx)
				_collect(o.body, out)
		elif n.k == "if":
			out.conds.append(n.cond)
			_collect(n.body, out)
		elif n.k == "cmd":
			out.cmds.append(n)
			if n.name == "罚球":   # 小游戏投得好会设 shotGood（main.gd）
				out.flags["shotGood"] = true
		for e in fxs:
			if e.op == "flag":
				out.flags[e.name] = true


# 黑着屏播完、又不结束这个时段的话，玩家接着在黑屏里走，看着像卡死了（第 1 天毕业典礼）。
# 只有紧接着播、一开头先 > 亮屏 的固定剧情（之后：这一个）可以黑着交过去
func _check_dark_end(story) -> void:
	for ev in story.events:
		if ev.type == "尾声":   # 尾声一段接一段，每段前面自己会黑屏、亮屏
			continue
		var out := {"flags": {}, "conds": [], "cmds": []}
		_collect(ev.body, out)
		var last := ""
		for c in out.cmds:
			if c.name in ["黑屏", "亮屏"]:
				last = c.name
		if last != "黑屏" or out.flags.has("结束时段") or out.flags.has("到晚上") or out.flags.has("结局"):
			continue
		var handed: bool = story.events.any(func(e): return ev.id in e.after and _lights_up(e))
		_ok(handed, "%s:%d %s 播完屏幕还是黑的，玩家会在黑屏里接着走。结尾加 > 亮屏，或者 [标记 结束时段]" % [ev.file, ev.line, ev.id])


func _lights_up(ev: Dictionary) -> bool:
	for n in ev.body:
		if n.k == "line":
			return false
		if n.k == "cmd" and n.name == "亮屏":
			return true
	return false


func _check_refs(story) -> void:
	var out := {"flags": {}, "conds": [], "cmds": []}
	for ev in story.events:
		_collect(ev.body, out)
	var objs := {}
	for m in Places.PLACES:
		for p in Places.PLACES[m].props:
			if p.has("id"):
				objs[p.id] = true
	for ev in story.events:
		for f in ev.need + ev.lack:
			_ok(out.flags.has(f), "%s 需要的标记 %s 没有任何地方会设置" % [ev.id, f])
		for a in ev.after:
			_ok(story.by_id.has(a), "%s 的 之后：%s 不存在" % [ev.id, a])
		for a in ev.dated:
			_ok(story.by_id.has(a) and story.by_id[a].type == "邀约", "%s 的 约好：%s 不是邀约事件" % [ev.id, a])
		if ev.obj != "":
			_ok(objs.has(ev.obj), "%s 的 物件：%s 在地图里找不到" % [ev.id, ev.obj])
		if ev.type in ["同行", "日常", "闲聊", "下次"] and ev.obj == "":
			_ok(not ev.cast.is_empty(), "%s 是%s，要写 人物：" % [ev.id, ev.type])
		if ev.type in ["固定", "偶发"] or (ev.type == "同行" and not ev.cast.is_empty()):
			_ok(ev.map != "", "%s 是%s，要写 地点：" % [ev.id, ev.type])
		if ev.type == "短信":
			_ok(ev.cast.size() == 1, "%s 是短信，人物 写发信的那一个人" % ev.id)
			for n in ev.body:
				_ok(n.k in ["line", "fx", "choose"], "%s:%d %s 是短信，不能有条件和指令" % [ev.file, n.get("line", ev.line), ev.id])
			if World.is_invite(ev):
				_check_invite(story, ev)
		if ev.type == "邀约":
			_ok(ev.map != "", "%s 是邀约，要写 地点：" % ev.id)
			_ok(story.events.any(func(m): return m.type == "短信" and ev.id in _date_targets(m)), "%s 是邀约，但没有短信用 [赴约 %s]" % [ev.id, ev.id])
	for c in out.conds:
		if c.kind == "flag":
			_ok(out.flags.has(c.name), "条件里的标记 %s 没有任何地方会设置" % c.name)
		else:
			_ok(story.by_id.has(c.name), "条件里的事件 %s 不存在" % c.name)


func _date_targets(m: Dictionary) -> Array:
	var out := []
	for n in m.body:
		if n.k == "choose":
			for o in n.options:
				for e in o.fx:
					if e.op == "date":
						out.append(e.name)
	return out


# 约人的短信：能答应也能拒绝；约的事件存在、时间对得上；约在以后的要写 提醒
func _check_invite(story, m: Dictionary) -> void:
	var targets := _date_targets(m)
	var options := 0
	for n in m.body:
		if n.k == "choose":
			options += n.options.size()
	_ok(not targets.is_empty(), "%s 有选项，但没有一项写 [赴约 事件名]" % m.id)
	_ok(options > targets.size(), "%s 没有拒绝的选项" % m.id)
	for id in targets:
		if not story.by_id.has(id):
			_ok(false, "%s 的 [赴约 %s]：没有这个事件" % [m.id, id])
			continue
		var ev: Dictionary = story.by_id[id]
		_ok(ev.type == "邀约", "%s 是用短信约的，类型要写 邀约" % id)
		var sent: int = (30 - m.to) * 3 + m.slots.max()       # 最晚什么时候收到
		var first: int = (30 - ev.from) * 3 + ev.slots.min()  # 事件最早、最晚什么时候
		var last: int = (30 - ev.to) * 3 + ev.slots.max()
		_ok(last >= sent, "%s 收到短信的时候，%s 已经过了" % [m.id, id])
		if first > sent:
			_ok(ev.remind != "", "%s 约在以后，要写 提醒：" % id)


# 每个过场指令需要几个参数（第一个总是人，路人/音乐/等待 除外）
const CMDS := {"镜头": 1, "等待": 0, "音乐": 0, "黑屏": 0, "亮屏": 0, "路人": 1, "全景": 0, "操控": 2, "藏": 1,
	"站": 2, "走": 2, "跑": 2, "看": 2, "动作": 2, "特写": 1, "背影": 1, "双人": 2, "过肩": 1,
	"拿": 2, "表情": 2, "烟花": 1, "灯": 1, "地点": 1, "天色": 1, "罚球": 0, "下雨": 1}


# 照着剧本走一遍：选项的每一支都从同样的站位开始走
# 剧本中途写了 > 地点 的事件，按地点切成几段，每段当作在那张地图上的一个事件检查
func _parts(ev: Dictionary) -> Array:
	var out := []
	var cur := ev.duplicate()
	cur.body = []
	for n in ev.body:
		if n.k == "cmd" and n.name == "地点":
			out.append(cur)
			cur = ev.duplicate()
			cur.map = Cast.place_id(n.args[0]) if n.args else ""
			cur.body = []
			_ok(cur.map != "", "%s:%d 没有叫 %s 的地点" % [ev.file, n.line, n.args[0] if n.args else ""])
			if cur.map == "":
				cur.map = ev.map
			continue
		cur.body.append(n)
	out.append(cur)
	return out


func _check_staging(story) -> void:
	var font: Font = load("res://assets/fonts/NotoSansSC-Game.otf")
	for ev in story.events.reduce(func(acc, e): return acc + _parts(e), []):
		var out := {"flags": {}, "conds": [], "cmds": []}
		_collect(ev.body, out)
		if out.cmds.is_empty():
			continue
		var node := PlaceBuilder.build(ev.map if ev.map != "" else "bedroom", font, ev.from, ev.slots[0] if ev.slots else 0)
		root.add_child(node)
		await physics_frame
		await physics_frame
		_walk_through(ev, out.cmds, node)
		_check_sight(ev, node)
		node.queue_free()
		await process_frame


# 每句台词播出来的时候看一眼台上：两个人（或人和路人）叠在一起、站着的人陷进家具里、
# 人物里有人没安排（剧本开头就是指令的话，人物里的人都在场，没写 > 站 就随便站在哪）
var _sight_said := {}   # 同一个问题只报一次


func _check_sight(ev: Dictionary, node: Node3D) -> void:
	if ev.map == "":
		return
	_sight_said = {}
	var st := {"at": {}, "hidden": {}, "seat": {}, "extras": _extras_at_start(ev), "extras_on": true, "shot": "", "dark": false, "moved": false,
		"cast_checked": ev.body.is_empty() or ev.body[0].k != "cmd",
		"started": false,   # 黑屏以后已经亮着播过台词了：这时候再 > 站 到别处就是当着镜头瞬移
		"walked": {},       # 谁最后一次挪动是走过去的（走到门口再 > 藏 是离开，不是凭空消失）
		"hold": {},         # 谁手里拿着什么
		"framed": []}       # 特写、双人镜头对着谁（说话的人不在里面就是画外音）
	_sight_walk(ev, ev.body, st, node)


func _sight_say(key: String, msg: String) -> void:
	if not _sight_said.has(key):
		_sight_said[key] = true
		_ok(false, msg)


# 选项的每一支都从选之前的站位开始；选完以后接着第一支的站位往下走。? 条件块不一定播，播完回到之前的站位
func _sight_walk(ev: Dictionary, nodes: Array, st: Dictionary, node: Node3D) -> Dictionary:
	for n in nodes:
		match n.k:
			"cmd":
				_sight_cmd(ev, n, st)
			"line":
				_sight_look(ev, n, st, node)
			"choose":
				var after = null
				for o in n.options:
					var branch := _sight_walk(ev, o.body, st.duplicate(true), node)
					if after == null:
						after = branch
				st = after
			"if":
				_sight_walk(ev, n.body, st.duplicate(true), node)
	return st


func _sight_cmd(ev: Dictionary, c: Dictionary, st: Dictionary) -> void:
	var data: Dictionary = Places.PLACES[ev.map]
	var marks: Dictionary = data.get("marks", {})
	var a: Array = c.args
	if c.name == "路人" and a.size() > 0:
		if a.size() > 1:
			st.extras = data.get("crowds", {}).get(a[1], [])
		elif a[0] == "来" and st.extras.is_empty():
			st.extras = data.get("extras", [])
		st.extras_on = a[0] == "来"
		return
	# 镜头不会自己变：黑屏换了一幕、人都挪了，镜头还对着上一幕的地方。
	# fixed：特写、全景这些；talk：过肩（换一个人说话才重新取景，旁白和"我"说话不动）
	if c.name in ["特写", "背影", "双人", "全景"]:
		st.shot = "fixed"
		if c.name == "全景":
			st.framed = ["全景"]
		elif c.name == "背影" or a.is_empty():
			st.framed = []
		else:
			st.framed = a.slice(0, 2 if c.name == "双人" else 1).map(func(n): return Cast.person_id(n))
	elif c.name == "过肩":
		st.shot = "talk"
	elif c.name == "镜头":
		st.shot = ""
	elif c.name == "黑屏" and st.shot in ["fixed", "talk"]:
		st.shot += "_old"
		st.moved = false   # 黑屏只是过了一会儿、谁都没挪的话，镜头还对得上
	if c.name in ["黑屏", "亮屏"]:
		st.dark = c.name == "黑屏"   # 黑着屏的旁白看不到画面，镜头对着哪儿都行
	if c.name == "黑屏":
		st.started = false
	if c.name == "拿" and a.size() > 1:
		_sight_hold(ev, c, st)
	if a.is_empty() or c.name not in ["站", "走", "跑", "藏", "动作", "操控"]:
		return
	var who := Cast.person_id(a[0])
	if c.name != "动作":
		st.moved = true
	var where := "%s:%d" % [ev.file, c.line]
	var on_stage: bool = st.at.has(who) and not st.hidden.has(who) and st.started and not st.dark
	match c.name:
		"站":
			if a.size() > 1 and marks.has(a[1]):
				var jump := Vector2(st.at[who].x - marks[a[1]].x, st.at[who].z - marks[a[1]].z).length() if st.at.has(who) else 0.0
				# 坐着的人站起来，往前挪一步不算瞬移
				if on_stage and jump > (1.3 if st.seat.has(who) else 0.8):
					_sight_say("%s 瞬移 %d" % [ev.id, c.line], "%s %s 当着镜头瞬移到了 %s。用 > 走 过去，或者先 > 黑屏 换一幕" % [where, Cast.short_name(who), a[1]])
				st.at[who] = marks[a[1]]
			st.hidden.erase(who)
			st.seat.erase(who)
			st.walked.erase(who)
		"走", "跑":
			var stops := a.slice(1).filter(func(s): return s != "不等")
			if who == "me" and not st.cast_checked and ev.type in ["同行", "日常"]:
				_sight_say("%s 走来" % ev.id, "%s 一起度过的事件，一开始你们就已经在一起了，\"我\"不要再从别处走过来（像是碰巧遇上）" % where)
			_sight_path(ev, c, who, stops, marks, st)
			if not stops.is_empty() and marks.has(stops.back()):
				st.at[who] = marks[stops.back()]
			st.seat.erase(who)
			st.walked[who] = true
		"操控":
			if a.size() > 1 and marks.has(a[1]):
				st.at[who] = marks[a[1]]
		"藏":
			if on_stage and not st.walked.has(who):
				_sight_say("%s 消失 %d" % [ev.id, c.line], "%s %s 当着镜头凭空消失了。先 > 走 到门口、路口再藏，或者先 > 黑屏" % [where, Cast.short_name(who)])
			st.hidden[who] = true
		"动作":
			if a.size() > 1 and a[1] == "坐":
				st.seat[who] = true
			elif a.size() > 1 and a[1] == "停":
				st.seat.erase(who)


# 走的路线不能穿过站在那儿的人（路人也算）。只查一段一段的直线，和 main.gd 走法一样
func _sight_path(ev: Dictionary, c: Dictionary, who: String, stops: Array, marks: Dictionary, st: Dictionary) -> void:
	if not st.at.has(who) or "不等" in c.args:
		return
	var others := []   # [名字, Vector2, 脚离地多高]
	for w in st.at:
		if w != who and not st.hidden.has(w):
			others.append([Cast.short_name(w), Vector2(st.at[w].x, st.at[w].z), st.at[w].y])
	if st.extras_on:
		for e in st.extras:
			others.append(["路人", Vector2(e.x, e.z), e.get("y", 0.0)])
	var from := Vector2(st.at[who].x, st.at[who].z)
	var from_y: float = st.at[who].y
	for s in stops:
		if not marks.has(s):
			return
		var to := Vector2(marks[s].x, marks[s].z)
		var to_y: float = marks[s].y
		for o in others:
			var p: Vector2 = o[1]
			var near := Geometry2D.get_closest_point_to_segment(p, from, to)
			# 楼梯间里上下差了半层以上（一个在楼梯上，一个在底下的平台上）碰不到
			var t := 0.0 if from.is_equal_approx(to) else near.distance_to(from) / from.distance_to(to)
			if absf(lerpf(from_y, to_y, t) - o[2]) > 1.2:
				continue
			# 走到某人身边停下（终点挨着 TA）不算穿过
			if near.distance_to(p) < 0.4 and near.distance_to(to) > 0.3:
				_sight_say("%s 穿人 %d %s" % [ev.id, c.line, o[0]], "%s %s 走到 %s 的路上从 %s 身上穿过去了。加一个绕开的中间点" % ["%s:%d" % [ev.file, c.line], Cast.short_name(who), s, o[0]])
		from = to
		from_y = to_y


# 独一份的东西不能同时在两个人手里（藏起来的人手里的不算）
const UNIQUE := ["篮球", "摄影集", "信", "蛋糕"]


func _sight_hold(ev: Dictionary, c: Dictionary, st: Dictionary) -> void:
	var who := Cast.person_id(c.args[0])
	var item: String = c.args[1]
	st.hold.erase(who)
	if item == "空":
		return
	if item in UNIQUE:
		for w in st.hold:
			if st.hold[w] == item and not st.hidden.has(w):
				_sight_say("%s 两个%s %d" % [ev.id, item, c.line], "%s %s 和 %s 手里同时有%s。先 > 拿 %s 空（或者写递过去）" % ["%s:%d" % [ev.file, c.line], Cast.short_name(who), Cast.short_name(w), item, Cast.short_name(w)])
	st.hold[who] = item


func _sight_look(ev: Dictionary, n: Dictionary, st: Dictionary, node: Node3D) -> void:
	var line: int = n.line
	var where := "%s:%d" % [ev.file, line]
	if not st.dark:
		st.started = true
	# 特写、双人、全景镜头外的人说话：main.gd 的 show_line 会切到对着 TA 的过肩镜头（和下面"换人说话"一样算重新取景）
	if st.shot in ["fixed", "fixed_old"] and not st.framed.is_empty() and Cast.PEOPLE.has(n.who) and not st.hidden.has(n.who) and n.who not in st.framed:
		st.shot = "talk"
		st.framed = []
	# 人物里看得见的人说话：过肩镜头转过去对着 TA（main.gd 的 show_line）
	var reframes: bool = Cast.PEOPLE.has(n.who) and not st.hidden.has(n.who) and st.shot in ["", "talk", "talk_old"]
	if st.shot.ends_with("_old") and not st.dark and st.moved and not reframes:
		_sight_say("%s 旧镜头 %d" % [ev.id, line], "%s 黑屏换了一幕，镜头还停在上一幕的地方。亮屏前写一个新镜头（> 全景、> 双人 或 > 过肩 某人）" % where)
	if st.shot.ends_with("_old") and not st.dark:
		st.shot = st.shot.trim_suffix("_old")   # 一幕只报一次
	if reframes:
		st.shot = "talk"
	if not st.cast_checked:
		st.cast_checked = true
		for who in ev.cast + ["me"]:
			if not st.at.has(who) and not st.hidden.has(who):
				_sight_say("%s 没安排 %s" % [ev.id, who], "%s %s 在场，但第一句之前没写 > 站 %s 某处（这一幕不出现就写 > 藏 %s）" % [where, Cast.short_name(who), Cast.short_name(who), Cast.short_name(who)])
	var here := []   # [名字, 位置]
	for who in st.at:
		if not st.hidden.has(who):
			here.append([Cast.short_name(who), st.at[who]])
	if st.extras_on:
		for e in st.extras:
			here.append(["路人", Vector3(e.x, e.get("y", 0.0), e.z)])
	for i in here.size():
		for j in range(i + 1, here.size()):
			if here[i][0] == "路人" and here[j][0] == "路人":
				continue
			var p: Vector3 = here[i][1]
			var q: Vector3 = here[j][1]
			if Vector2(p.x - q.x, p.z - q.z).length() < 0.5:
				_sight_say("%s 叠 %s %s %s" % [ev.id, here[i][0], here[j][0], p], "%s %s 和 %s 站在同一个地方 (%.1f, %.1f)，会叠成一个人" % [where, here[i][0], here[j][0], p.x, p.z])
	# 站着的人：身子不能陷进桌椅、台阶、箱子里（坐着的本来就在椅子上）
	var shape := CapsuleShape3D.new()
	shape.radius = 0.22
	shape.height = 1.3
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = 1 | 4
	for who in st.at:
		if st.hidden.has(who) or st.seat.has(who):
			continue
		q.transform = Transform3D(Basis(), st.at[who] + Vector3(0, 0.9, 0))
		if not node.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty():
			var p: Vector3 = st.at[who]
			_sight_say("%s 陷 %s %s" % [ev.id, who, p], "%s %s 站着陷进了家具里 (%.1f, %.1f)。本来该坐的话加 > 动作 %s 坐，不然换个位置" % [where, Cast.short_name(who), p.x, p.z, Cast.short_name(who)])
	# 坐着的人：得坐在座位上（课桌椅、长凳、沙发、床、写了 seat 的台阶），坐下时才会自动对正
	for who in st.seat:
		if st.hidden.has(who) or not st.at.has(who):
			continue
		if PlaceBuilder.seat_at(node, st.at[who]) == null:
			var p: Vector3 = st.at[who]
			_sight_say("%s 空坐 %s %s" % [ev.id, who, p], "%s %s 坐的地方不是座位 (%.1f, %.1f)。坐到椅子、长凳、沙发上，或者在 places.gd 给那样东西写 seat" % [where, Cast.short_name(who), p.x, p.z])


# 事件开头场上有没有路人：上学日早上下午有 extras，周末下午有 weekend_extras（和 main.gd 一样）
func _extras_at_start(ev: Dictionary) -> Array:
	var data: Dictionary = Places.PLACES[ev.map]
	var school := false
	var weekend := false
	for left in range(ev.to, ev.from + 1):
		var wd := (30 - left) % 7
		if not ev.weekdays.is_empty() and wd not in ev.weekdays:
			continue
		for s in ev.slots:
			school = school or (wd < 5 and s < 2)
			weekend = weekend or (wd >= 5 and s == 1)
	var out := []
	if school:
		out.append_array(data.get("extras", []))
	if weekend:
		out.append_array(data.get("weekend_extras", []))
	return out


func _walk_through(ev: Dictionary, cmds: Array, node: Node3D) -> void:
	var marks: Dictionary = Places.PLACES[ev.map].get("marks", {}) if ev.map != "" else {}
	var at := {}   # 谁在哪
	var seat := {}   # 谁坐着：坐在哪
	var who_ok := func(name: String) -> bool:
		var id := Cast.person_id(name)
		return id == "me" or id in ev.cast
	for c in cmds:
		var where := "%s:%d" % [ev.file, c.line]
		if not CMDS.has(c.name):
			_ok(false, "%s 不认识的指令 %s" % [where, c.name])
			continue
		if c.args.size() < CMDS[c.name]:
			_ok(false, "%s > %s 后面写少了" % [where, c.name])
			continue
		if c.name in ["等待", "音乐", "黑屏", "亮屏", "全景", "镜头", "罚球"]:
			continue
		if c.name == "路人":
			_ok(c.args[0] in ["来", "走"], "%s 写成 > 路人 来 或 > 路人 走" % where)
			var data: Dictionary = Places.PLACES[ev.map] if ev.map != "" else {}
			if c.args.size() > 1:
				_ok(c.args[0] == "来" and data.get("crowds", {}).has(c.args[1]), "%s 这张地图没有叫 %s 的一群路人（places.gd 的 crowds）" % [where, c.args[1]])
			elif c.args[0] == "来":
				_ok(data.has("extras"), "%s 这张地图平时没有路人，写 > 路人 来 也不会有人。在 places.gd 的 crowds 里加一群，写 > 路人 来 名字" % where)
			continue
		if c.name == "烟花":
			_ok(c.args[0] in ["来", "最后", "停"], "%s 烟花只能写 来 / 最后 / 停" % where)
			continue
		if c.name == "灯":
			_ok(c.args[0] in ["亮", "灭"], "%s 灯只能写 亮 / 灭" % where)
			continue
		if c.name == "下雨":
			_ok(c.args[0] in ["来", "停"], "%s 下雨只能写 来 / 停" % where)
			continue
		if c.name == "天色":
			_ok(c.args[0] in ["白天", "傍晚", "晚上"], "%s 天色只能写 白天 / 傍晚 / 晚上" % where)
			continue
		if c.name == "地点":   # 分段检查时已经从这里切开了，还剩下的就是写在选项、条件块里的
			_ok(false, "%s > 地点 只能写在最外层（不能在选项、? 条件块里）" % where)
			continue
		_ok(who_ok.call(c.args[0]), "%s %s 不在这个事件的 人物 里" % [where, c.args[0]])
		if c.name == "过肩":
			_ok(Cast.person_id(c.args[0]) != "me", "%s > 过肩 要写对面那个人（从你肩后看 TA），不能写 我" % where)
		if c.name == "双人":
			_ok(who_ok.call(c.args[1]), "%s %s 不在这个事件的 人物 里" % [where, c.args[1]])
		if c.name == "拿":
			_ok(c.args[1] == "空" or Items.ITEMS.has(c.args[1]), "%s 没有这样东西 %s（可用：%s 空）" % [where, c.args[1], " ".join(Items.ITEMS.keys())])
		if c.name == "表情":
			_ok(Cast.MOODS.has(c.args[1]), "%s 不认识的表情 %s" % [where, c.args[1]])
		if c.name == "动作":
			_ok(c.args[1] == "停" or Person.POSES.has(c.args[1]), "%s 不认识的动作 %s（可用：%s 停）" % [where, c.args[1], " ".join(Person.POSES.keys())])
		if c.name == "动作":
			_ok(c.args[1] in ["坐", "停"] or not seat.has(c.args[0]), "%s %s 还坐着，做这个动作会直接站起来。先写 > 动作 %s 停" % [where, c.args[0], c.args[0]])
			if c.args[1] == "坐":
				seat[c.args[0]] = at.get(c.args[0])
			else:
				seat.erase(c.args[0])
		if c.name == "操控":
			_ok(Cast.person_id(c.args[0]) != "me", "%s 操控的是别人，不用写我" % where)
			_ok(marks.has(c.args[1]), "%s 这张地图里没有位置 %s" % [where, c.args[1]])
			_ok(at.has(c.args[0]), "%s 操控之前要先用 > 站 说明 %s 在哪" % [where, c.args[0]])
			if marks.has(c.args[1]):
				at[c.args[0]] = marks[c.args[1]]
			continue
		if c.name in ["站", "走", "跑", "看"]:
			for i in range(1, c.args.size()):
				var place: String = c.args[i]
				if c.name in ["走", "跑"] and place == "不等" and i == c.args.size() - 1:
					continue
				if not marks.has(place):
					_ok((c.name == "看" or (c.name == "站" and i == 2)) and who_ok.call(place), "%s 这张地图里没有位置 %s" % [where, place])
					continue
				if c.name == "站" and i == 1:
					seat.erase(c.args[0])
					at[c.args[0]] = marks[place]
				elif c.name in ["走", "跑"]:
					_ok(at.has(c.args[0]), "%s 走之前要先用 > 站 说明 %s 在哪" % [where, c.args[0]])
					if at.has(c.args[0]):
						_ok(_clear_path(node, at[c.args[0]], marks[place]), "%s %s 走到 %s 的路上有东西挡着" % [where, c.args[0], place])
					at[c.args[0]] = marks[place]


# 从座位上站起来走、走过去坐下：起点、终点在长凳、椅子里面，头尾 0.6 米不查
func _clear_path(node: Node3D, a: Vector3, b: Vector3) -> bool:
	var skip_a := 0.6 if PlaceBuilder.seat_at(node, a) != null else 0.0
	var skip_b := 0.6 if PlaceBuilder.seat_at(node, b) != null else 0.0
	var shape := CapsuleShape3D.new()
	shape.radius = 0.24   # 比站着时窄一点：过道里走，蹭到桌边没关系
	shape.height = 1.4
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = 1 | 4
	var steps := int(a.distance_to(b) / 0.15) + 1
	for i in range(1, steps + 1):
		var at := a.lerp(b, float(i) / steps)
		if at.distance_to(a) < skip_a or at.distance_to(b) < skip_b:
			continue
		q.transform = Transform3D(Basis(), at + Vector3(0, 0.95, 0))
		if not node.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty():
			return false
	return true


# 不显示画面的 presenter：随机选
class Bot:
	var rng: RandomNumberGenerator
	var lines := 0
	func _init(r): rng = r
	func show_line(_who, _mood, _text): lines += 1
	func show_choices(texts: Array) -> int: return rng.randi_range(0, texts.size() - 1)
	func run_command(_n, _a): pass
	func toast(_t): pass


func _bots(story, runs: int) -> void:
	var finished := 0
	var max_love_me := 0
	var events_seen := {}
	for r in runs:
		var state = GameState.new()
		var world = World.new(story, state)
		world.rng.seed = r
		var bot := Bot.new(world.rng)
		var clashed := {}
		var guard := 0
		while not world.is_last_day_over() and guard < 1000:
			guard += 1
			state.loc = world.default_place()
			var autos: Array = world.autos()
			var played := 0
			while not autos.is_empty():   # 一个接一个，前一个播完后一个才满足"之后"
				await world.run(autos[0], bot)
				played += 1
				if state.has_flag("结束时段") or world.is_last_day_over():
					break
				autos = world.autos()
			if world.is_last_day_over():
				break
			# 剧本写了 [标记 结束时段]：这个时段到此为止（比如彩排夜、转折点）
			var slot_over: bool = state.has_flag("结束时段")
			state.flags.erase("结束时段")
			if played == 0 and state.left() < 30 and world.rng.randf() < World.RANDOM_CHANCE:
				var pool: Array = world.randoms()
				if not pool.is_empty():
					await world.run(pool[world.rng.randi_range(0, pool.size() - 1)], bot)
			for ev in world.messages_due():
				if World.is_invite(ev):
					await world.run(ev, bot)
				else:
					world.receive_messages(ev, bot)
			# 答应了的约：到时间直接去，这个时段就用掉了
			var date = null if slot_over else world.date_due()
			if date:
				for id in state.dates:   # 同一个时段还答应了别的约：那个是撞约错过的，不算剧本的错
					if id != date.id and world.available(story.by_id[id]):
						clashed[id] = true
				events_seen[date.id] = true
				await world.run(date, bot)
				if state.has_flag("到晚上"):   # 一整天在外面，下午也过去了
					state.flags.erase("到晚上")
					state.slot = maxi(state.slot, 1)
			# 随便逛几下：去个地方，和在场的某人聊天，有时一起度过
			var spent := false
			for step in (0 if date or slot_over else 4):
				var places: Array = world.open_places()
				state.loc = places[world.rng.randi_range(0, places.size() - 1)]
				var here: Array = world.placement().get(state.loc, [])
				if here.is_empty():
					continue
				var p: Dictionary = here[world.rng.randi_range(0, here.size() - 1)]
				var chat = world.pick_chat(p.who, state.loc)
				if chat:
					await world.run(chat, bot)
				var opt: Dictionary = world.hangout_options(p.who, state.loc, p.ev)
				var choices := []
				for k in ["story", "group", "daily"]:
					if opt[k]:
						choices.append(opt[k])
				if choices.is_empty():
					continue
				if world.rng.randf() < 0.3:   # 选"下次吧"
					var decline = world.pick_decline(p.who, state.loc)
					if decline:
						await world.run(decline, bot)
					continue
				var ev: Dictionary = choices[world.rng.randi_range(0, choices.size() - 1)]
				events_seen[ev.id] = true
				await world.run(ev, bot)
				spent = true
				break
			state.slot += 1
			if state.slot > 2:
				state.slot = 0
				state.day += 1
				for id in world.drop_missed_dates():
					_ok(clashed.has(id), "第 %d 遍：答应了 %s，可是到时间了一次也没去成（不是撞约）" % [r, id])
		_ok(guard < 1000, "第 %d 遍卡住了" % r)
		_ok(state.dates.is_empty(), "第 %d 遍：答应了却没赴的约 %s" % [r, state.dates])
		if world.is_last_day_over():
			finished += 1
		max_love_me = maxi(max_love_me, state.love.me)
		# 存档读档来回一遍应该一样
		var copy = GameState.new()
		_ok(copy.from_dict(JSON.parse_string(JSON.stringify(state.to_dict()))), "读档失败")
		if JSON.stringify(copy.to_dict()) != JSON.stringify(state.to_dict()):
			_ok(false, "第 %d 遍：存档读档前后不一致\n  %s\n  %s" % [r, JSON.stringify(state.to_dict()), JSON.stringify(copy.to_dict())])
			break
	_ok(finished == runs, "只有 %d/%d 遍走到了结局" % [finished, runs])
	var never := []
	for ev in story.events:
		if ev.type in ["同行", "邀约"] and not events_seen.has(ev.id):
			never.append(ev.id)
	print("  走完 %d 遍；小满对你 最高 %d；从没被机器人碰到的同行、邀约事件：%s" % [finished, max_love_me, ", ".join(never) if never else "无"])


func _check_font(story) -> void:
	var font: FontFile = load("res://assets/fonts/NotoSansSC-Game.otf")
	var missing := {}
	var texts := []
	for f in DirAccess.get_files_at("res://story"):
		if f.ends_with(".txt"):
			texts.append(FileAccess.get_file_as_string("res://story/" + f))
	for d in ["res://scripts", "res://"]:
		for f in DirAccess.get_files_at(d):
			if f.ends_with(".gd"):
				texts.append(FileAccess.get_file_as_string(d.path_join(f)))
	for t: String in texts:
		for i in t.length():
			var c := t.unicode_at(i)
			if c > 127 and not font.has_char(c):
				missing[char(c)] = true
	_ok(missing.is_empty(), "字体里缺这些字（运行 python3 tools/subset_font.py 重新生成）：" + "".join(missing.keys()))


func _parser_selftest() -> void:
	var p = Parser.new()
	p.parse_text("""=== a
类型：同行
人物：小满
地点：商场
时段：下午 晚上
天数：30-24
需要：tipX

旁白：开头。
小满[笑]：你好。 [标记 tipX]
* 选一 [小满对你 +8] [亲近 +2]
  小满：一。
  ? 有 tipX
    我：有。
* 选二
  小满：二。
> 等待 1
""", "selftest")
	_ok(p.errors.is_empty(), "自测解析出错：" + str(p.errors))
	var e: Dictionary = p.by_id.a
	_ok(e.map == "mall" and e.slots == [1, 2] and e.from == 30 and e.to == 24, "自测：头部解析错")
	_ok(e.body.size() == 5, "自测：正文节点数应为 5，实际 %d" % e.body.size())
	_ok(e.body[1].mood == "笑" and e.body[2].k == "fx", "自测：表情或效果解析错（效果要排在这句台词后面）")
	_ok(e.body[3].k == "choose" and e.body[3].options.size() == 2, "自测：选项没合并")
	_ok(e.body[3].options[0].body[1].k == "if", "自测：条件块")
	var bad = Parser.new()
	bad.parse_text("=== b\n路人甲：你好\n小满：好\n  缩进错\n", "bad")
	_ok(bad.errors.size() == 2, "自测：应报 2 个错，实际 %s" % str(bad.errors))


func _check_places() -> void:
	var font: Font = load("res://assets/fonts/NotoSansSC-Game.otf")
	var shape := CapsuleShape3D.new()
	shape.radius = 0.3   # 和游戏里一样：玩家角色 0.28，人 0.3，取大的
	shape.height = 1.5
	for m in Places.PLACES:
		var data: Dictionary = Places.PLACES[m]
		var node := PlaceBuilder.build(m, font)
		root.add_child(node)
		await physics_frame
		await physics_frame
		var space := node.get_world_3d().direct_space_state
		var entries := {"spawn": data.spawn}
		for k in data.get("from", {}):
			entries["from " + k] = data.from[k]
		var standing := {}   # 站着的人（坐着的人本来就在椅子上）
		for k in data.get("spots", {}):
			if k in data.get("seated", []):
				_ok(PlaceBuilder.seat_at(node, Vector3(data.spots[k].x, 0, data.spots[k].y)) != null, "%s 的 %s 写了坐着，但那儿没有座位" % [m, k])
			else:
				standing[k] = data.spots[k]
		var crowds: Array = []
		for k in data.get("crowds", {}):
			crowds.append_array(data.crowds[k])
		var lift := {}   # 站在台上的路人（合唱）脚离地多高
		for e in data.get("extras", []) + data.get("weekend_extras", []) + crowds:
			if not e.get("sit", false):
				standing["路人 %s,%s" % [e.x, e.z]] = Vector2(e.x, e.z)
				lift["路人 %s,%s" % [e.x, e.z]] = e.get("y", 0.0)
		# 玩家角色进门的地方不能和人站在一起（0.28 + 0.3）
		for a in entries:
			for b in standing:
				_ok(entries[a].distance_to(standing[b]) >= 0.58, "%s 的 %s 和 %s 站在一起" % [m, a, b])
		var points := entries.merged(standing)
		for k in points:
			var p: Vector2 = points[k]
			_ok(p.x > 0.2 and p.y > 0.2 and p.x < data.size.x - 0.2 and p.y < data.size.y - 0.2, "%s 的 %s %s 在地图外面" % [m, k, p])
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = shape
			q.transform = Transform3D(Basis(), Vector3(p.x, 0.85 + lift.get(k, 0.0), p.y))
			q.collision_mask = 1 | 4
			var hits := space.intersect_shape(q, 1)
			_ok(hits.is_empty(), "%s 的 %s %s 卡在东西里" % [m, k, p])
		for it in node.get_meta("interactables"):
			_ok(it.rect.size.x > 0 and it.rect.size.y > 0, "%s 的 %s 没有大小" % [m, it.id])
		node.queue_free()
		await process_frame


func _check_models() -> void:
	var ids := ["me", "xiaoman", "zhouye", "tingyu", "dazhuang", "suwan", "student_m", "student_f"]
	for id in ids + ids.map(func(i): return i + "_casual"):   # 校服和便服各一套
		var path := "res://assets/characters/%s.glb" % id
		if not ResourceLoader.exists(path):
			_ok(false, "缺角色模型 %s（运行 blender -b --factory-startup -P tools/make_characters.py）" % path)
			continue
		var n: Node = load(path).instantiate()
		var ap: AnimationPlayer = n.find_child("AnimationPlayer", true, false)
		_ok(ap != null, "%s 没有动画" % id)
		if ap:
			for a in ["idle", "walk", "run", "talk"] + Person.POSES.values():
				_ok(ap.has_animation(a), "%s 缺动画 %s" % [id, a])
		var face := false
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			for i in mi.mesh.get_surface_count():
				var mat: Material = mi.mesh.surface_get_material(i)
				if mat and mat.resource_name.ends_with("_face"):
					face = true
		_ok(face, "%s 没有脸的材质" % id)
		n.free()
