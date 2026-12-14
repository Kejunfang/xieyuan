# 运行：/Applications/Godot.app/Contents/MacOS/Godot --headless --path game -s res://tests/run_tests.gd
# 检查剧本有没有写错、守初衷的规则、机器人随机玩很多遍会不会卡住、字体缺不缺字。
extends SceneTree

const Parser := preload("res://scripts/story_parser.gd")
const GameState := preload("res://scripts/game_state.gd")
const World := preload("res://scripts/world.gd")
const Cast := preload("res://scripts/cast.gd")
const Places := preload("res://scripts/places.gd")
const PlaceBuilder := preload("res://scripts/place_builder.gd")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _ok(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("  ✗ " + msg)


func _run() -> void:
	var story = Parser.new()
	story.load_dir("res://story")
	print("剧本：%d 个事件，%d 行日程" % [story.events.size(), story.schedule.size()])

	print("1. 剧本格式")
	for e in story.errors:
		_ok(false, e)

	print("2. 引用检查")
	_check_refs(story)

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

	print("8. 角色模型")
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
		for e in fxs:
			if e.op == "flag":
				out.flags[e.name] = true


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
		if ev.obj != "":
			_ok(objs.has(ev.obj), "%s 的 物件：%s 在地图里找不到" % [ev.id, ev.obj])
		if ev.type in ["同行", "日常", "闲聊"] and ev.obj == "":
			_ok(not ev.cast.is_empty(), "%s 是%s，要写 人物：" % [ev.id, ev.type])
		if ev.type in ["固定", "偶发"] or (ev.type == "同行" and not ev.cast.is_empty()):
			_ok(ev.map != "", "%s 是%s，要写 地点：" % [ev.id, ev.type])
		if ev.type == "短信":
			_ok(ev.cast.size() == 1, "%s 是短信，人物 写发信的那一个人" % ev.id)
			for n in ev.body:
				_ok(n.k in ["line", "fx"], "%s:%d %s 是短信，只能写台词和效果，不能有选项、条件、指令" % [ev.file, n.get("line", ev.line), ev.id])
	for c in out.conds:
		if c.kind == "flag":
			_ok(out.flags.has(c.name), "条件里的标记 %s 没有任何地方会设置" % c.name)
		else:
			_ok(story.by_id.has(c.name), "条件里的事件 %s 不存在" % c.name)
	for c in out.cmds:
		_ok(c.name in ["镜头", "等待", "音乐", "黑屏", "亮屏"], "第 %d 行：不认识的指令 %s" % [c.line, c.name])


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
		var guard := 0
		while not world.is_last_day_over() and guard < 1000:
			guard += 1
			state.loc = world.default_place()
			var autos: Array = world.autos()
			for ev in autos:
				await world.run(ev, bot)
			if autos.is_empty() and state.left() < 30 and world.rng.randf() < World.RANDOM_CHANCE:
				var pool: Array = world.randoms()
				if not pool.is_empty():
					await world.run(pool[world.rng.randi_range(0, pool.size() - 1)], bot)
			for ev in world.messages_due():
				world.receive_messages(ev, bot)
			# 随便逛几下：去个地方，和在场的某人聊天，有时一起度过
			var spent := false
			for step in 4:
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
				if choices.is_empty() or world.rng.randf() < 0.3:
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
		_ok(guard < 1000, "第 %d 遍卡住了" % r)
		if world.is_last_day_over():
			finished += 1
		max_love_me = maxi(max_love_me, state.love.me)
		# 存档读档来回一遍应该一样
		var copy = GameState.new()
		_ok(copy.from_dict(JSON.parse_string(JSON.stringify(state.to_dict()))), "读档失败")
		if JSON.stringify(copy.to_dict()) != JSON.stringify(state.to_dict()):
			_ok(false, "第 %d 遍：存档读档前后不一致\n  %s\n  %s" % [r, JSON.stringify(state.to_dict()), JSON.stringify(copy.to_dict())])
			break
	_ok(finished == runs, "只有 %d/%d 遍走到了第一周结束" % [finished, runs])
	var never := []
	for ev in story.events:
		if ev.type == "同行" and not events_seen.has(ev.id):
			never.append(ev.id)
	print("  走完 %d 遍；小满对你 最高 %d；从没被机器人碰到的同行事件：%s" % [finished, max_love_me, ", ".join(never) if never else "无"])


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
			standing[k] = data.spots[k]
		for e in data.get("extras", []) + data.get("weekend_extras", []):
			if not e.get("sit", false):
				standing["路人 %s,%s" % [e.x, e.z]] = Vector2(e.x, e.z)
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
			q.transform = Transform3D(Basis(), Vector3(p.x, 0.85, p.y))
			q.collision_mask = 1 | 4
			var hits := space.intersect_shape(q, 1)
			_ok(hits.is_empty(), "%s 的 %s %s 卡在东西里" % [m, k, p])
		for it in node.get_meta("interactables"):
			_ok(it.rect.size.x > 0 and it.rect.size.y > 0, "%s 的 %s 没有大小" % [m, it.id])
		node.queue_free()
		await process_frame


func _check_models() -> void:
	for id in ["me", "xiaoman", "zhouye", "tingyu", "dazhuang", "suwan", "student_m", "student_f"]:
		var path := "res://assets/characters/%s.glb" % id
		if not ResourceLoader.exists(path):
			_ok(false, "缺角色模型 %s（运行 blender -b --factory-startup -P tools/make_characters.py）" % path)
			continue
		var n: Node = load(path).instantiate()
		var ap: AnimationPlayer = n.find_child("AnimationPlayer", true, false)
		_ok(ap != null, "%s 没有动画" % id)
		if ap:
			for a in ["idle", "walk", "run", "talk", "sit"]:
				_ok(ap.has_animation(a), "%s 缺动画 %s" % [id, a])
		var face := false
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			for i in mi.mesh.get_surface_count():
				var mat: Material = mi.mesh.surface_get_material(i)
				if mat and mat.resource_name.ends_with("_face"):
					face = true
		_ok(face, "%s 没有脸的材质" % id)
		n.free()
