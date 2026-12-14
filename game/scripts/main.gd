# 游戏流程：标题、时段、走动、找人聊天、一起度过、地图、手机。
# 规则在 world.gd，台词在 story/，地图布局在 places.gd。
extends Node3D

const Parser := preload("res://scripts/story_parser.gd")
const GameState := preload("res://scripts/game_state.gd")
const World := preload("res://scripts/world.gd")
const Cast := preload("res://scripts/cast.gd")
const Places := preload("res://scripts/places.gd")
const PlaceBuilder := preload("res://scripts/place_builder.gd")
const Person := preload("res://scripts/person.gd")
const UI := preload("res://scripts/ui.gd")
const Music := preload("res://scripts/music.gd")
const CameraRig := preload("res://scripts/camera_rig.gd")

const RUN_SPEED := 4.0
const WALK_SPEED := 1.6
const TALK_DIST := 1.9
const LOOK_DIST := 1.1
const CAM_KEY_SPEED := 2.2      # Q/E 转镜头（弧度/秒）
const CAM_DRAG := 0.006         # 拖动转镜头的灵敏度

# 手机日历上标出来的日子（倒数第几天）
const CALENDAR := [
	{"left": 30, "text": "黑板开始倒计时"},
	{"left": 20, "text": "运动会"},
	{"left": 12, "text": "文化祭"},
	{"left": 8, "text": "志愿填报截止"},
	{"left": 1, "text": "毕业典礼"},
]

var story
var state
var world
var ui
var music
var font: Font
var debug := false
var autoplay := false    # 开发用：自动随机玩一遍，检查流程有没有报错

var place: Node3D
var player: CharacterBody3D
var me: Node3D           # 玩家角色的模型
var people := {}         # who -> {body, look, ev}
var extras: Array[Node3D] = []   # 背景里的路人同学
var placed := {}
var rig                  # 第三人称镜头（camera_rig.gd）。rig.focus：镜头跟着谁，转折点之前永远是玩家角色
var sun: DirectionalLight3D
var sky_mat: ProceduralSkyMaterial
var env: Environment
var lamps: Array[Node] = []
var pointer: Label3D
var target = null
var busy := true
var last_line := ["", ""]


func _ready() -> void:
	font = load("res://assets/fonts/NotoSansSC-Game.otf")
	story = Parser.new()
	story.load_dir("res://story")
	for e in story.errors:
		push_error("剧本：" + e)
	debug = "--debug" in OS.get_cmdline_user_args()
	if OS.has_feature("web"):
		debug = str(JavaScriptBridge.eval("location.search")).contains("debug")

	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sky_mat = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 30
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	add_child(sun)

	player = CharacterBody3D.new()
	player.collision_layer = 8
	player.collision_mask = 1 | 2 | 4
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 1.7
	shape.shape = cap
	shape.position.y = 0.86
	player.add_child(shape)
	me = Person.new()
	me.setup("me", font)
	player.add_child(me)
	add_child(player)
	rig = CameraRig.new()
	add_child(rig)
	rig.focus = player

	pointer = Label3D.new()
	pointer.text = "▼"
	pointer.font = font
	pointer.font_size = 40
	pointer.pixel_size = 0.004
	pointer.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	pointer.no_depth_test = true
	pointer.outline_size = 8
	pointer.outline_modulate = Color(0, 0, 0, 0.6)
	pointer.render_priority = 10
	pointer.visible = false
	add_child(pointer)

	ui = UI.new()
	add_child(ui)
	ui.button.connect(_on_button)
	music = Music.new()
	add_child(music)

	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.substr(8)
	autoplay = "--autoplay" in OS.get_cmdline_user_args()
	if autoplay:
		Engine.time_scale = 6.0
		GameState.save_path = "user://autoplay_save.json"
		GameState.erase_saved()
	if shots != "":
		_screenshot_tour(shots)
	else:
		title()


# ---------- 标题和结尾 ----------
func _new_game(s) -> void:
	state = s
	world = World.new(story, state)


func title() -> void:
	busy = true
	_new_game(GameState.new())
	enter("classroom")
	ui.set_hud(false)
	music.play("title")
	var old = GameState.load_saved()
	var buttons := [["开始游戏", false]]
	if old and old.day < World.PLAYABLE_DAYS:
		buttons.push_front(["继续上次", true])
	var resume = await ui.card("毕业前三十天", ["（暂定名）"], buttons)
	ui.set_hud(true)
	if not resume:
		await start_slot()
		return
	_new_game(old)
	enter(state.loc)
	# 上次关掉时这个时段的短信可能还没存下来
	_receive_messages()
	if state.pending != "" and story.by_id.has(state.pending):
		await run_event(story.by_id[state.pending], false)
	# 上次在固定剧情播到一半时关掉的，从头再播
	for ev in world.autos():
		await run_event(ev, false)
	busy = false


func finish() -> void:
	busy = true
	GameState.erase_saved()
	var met := []
	for who in Cast.PEOPLE:
		if state.rel[who] > 0:
			met.append(Cast.PEOPLE[who].full)
	var lines := [
		"剩下的 %d 天，还在写。" % (30 - World.PLAYABLE_DAYS),
		"这一周，你陪过的人：" + ("、".join(met) if met else "谁也没有"),
	]
	if debug:
		lines.append("（调试：小满对你 %d，小满对周野 %d）" % [state.love.me, state.love.zhou])
	ui.set_hud(false)
	if autoplay:
		print("自动试玩结束：", lines, " 事件 ", state.done.size(), " 个")
		get_tree().quit()
		return
	await ui.card("第一周结束", lines, [["回到标题", 1]])
	title()


# ---------- 时段 ----------
func start_slot() -> void:
	busy = true
	ui.set_controls_visible(false)
	enter(world.default_place())
	state.save()
	ui.set_hud(false)
	await ui.banner("距离毕业 %d 天" % state.left(), "%s · %s" % [Cast.WEEK[state.weekday()], Cast.SLOT_NAMES[state.slot]])
	ui.set_hud(true)
	if state.left() == 30 and state.slot == 0:
		# 第一次：告诉玩家怎么走、怎么转镜头
		if DisplayServer.is_touchscreen_available():
			ui.toast("左边摇杆走路（推到底是跑），拖动屏幕右边转镜头", 6.0)
		else:
			ui.toast("WASD 走路（按住 Shift 慢走），鼠标拖动或 Q/E 转镜头，空格说话", 6.0)
	_receive_messages()
	var autos: Array = world.autos()
	for ev in autos:
		await run_event(ev, false)
	if autos.is_empty():
		await roll_random()
	busy = false


func _receive_messages() -> void:
	var due: Array = world.messages_due()
	for ev in due:
		if world.receive_messages(ev, self) > 0:
			ui.toast("手机震了一下：%s 发来消息" % Cast.short_name(ev.cast[0]))
	if not due.is_empty():
		state.save()
	_update_hud()


func end_slot() -> void:
	busy = true
	ui.set_controls_visible(false)
	state.slot += 1
	if state.slot > 2:
		state.slot = 0
		state.day += 1
	if world.is_last_day_over():
		await finish()
		return
	state.save()
	await start_slot()


# 时段开始时按概率撞上一个偶发事件：玩家角色被带到事件发生的地方，播完留在原地，这个时段还能继续。
func roll_random() -> void:
	if state.left() == 30:
		return
	var pool: Array = world.randoms()
	if pool.is_empty() or world.rng.randf() >= World.RANDOM_CHANCE:
		return
	var ev: Dictionary = pool[world.rng.randi_range(0, pool.size() - 1)]
	state.pending = ev.id
	state.save()
	await run_event(ev, false)


# spends：播完这个时段就过去了
func run_event(ev: Dictionary, spends: bool) -> void:
	busy = true
	ui.set_controls_visible(false)
	if ev.map != "" and ev.map != state.loc:
		await ui.wipe(func(): enter(ev.map))
	_stage(ev)
	_frame_event(ev)
	await world.run(ev, self)
	ui.hide_dialog()
	_end_talk()
	state.pending = ""
	state.save()
	if spends:
		await end_slot()
	else:
		refresh()
		busy = false


# 事件里的人如果不在这张图上，就把他们请过来：站到正在说话的人旁边（没人在场就站到玩家角色面前），不和别人挤在一起
func _stage(ev: Dictionary) -> void:
	var spots: Dictionary = Places.PLACES[state.loc].get("spots", {})
	var center: Node3D = player
	for who in ev.cast:
		if people.has(who):
			center = people[who].body
			break
	var angles: Array
	if center == player:
		var f := me.rotation.y
		angles = [f - 0.35, f + 0.35, f - 0.9, f + 0.9]
	else:
		var to_me := atan2(player.position.x - center.position.x, player.position.z - center.position.z)
		angles = [to_me + 1.2, to_me - 1.2, to_me + 2.0, to_me - 2.0, to_me + PI]
	for who in ev.cast:
		if people.has(who):
			continue
		var p = _free_spot(center.position, angles, 1.3)
		if p == null:
			p = center.position + Vector3(sin(angles[0]), 0, cos(angles[0])) * 1.3
		_spawn(who, spots.get(who, Vector2(p.x, p.z)), null)


# 有人的事件：玩家角色走到第一个人跟前，面对面，镜头切到过肩
func _frame_event(ev: Dictionary) -> void:
	for who in ev.cast:
		if people.has(who):
			_place_near(people[who].body)
			_face_each_other(who)
			return


# 离得太远就把玩家角色挪到这个人面前（找一个不在桌子、墙里的位置）
func _place_near(body: Node3D) -> void:
	if player.position.distance_to(body.position) < 2.2:
		return
	var data: Dictionary = Places.PLACES[state.loc]
	var c := Vector3(data.size.x / 2, 0, data.size.y / 2) - body.position
	var base := atan2(c.x, c.z)
	var p = _free_spot(body.position, [base, base + 0.8, base - 0.8, base + 1.6, base - 1.6, base + PI], 1.3, player)
	if p != null:
		player.position = p
		rig.snap()


# 在 center 周围 dist 米、按 angles 的顺序找一个空位：不在墙里、家具里，也不和人（玩家角色、在场的人、路人）挤在一起。
# ignore：要被挪过去的那个人自己。都不行返回 null。
func _free_spot(center: Vector3, angles: Array, dist: float, ignore: Node3D = null):
	var shape := CapsuleShape3D.new()
	shape.radius = 0.3
	shape.height = 1.5
	var space := get_world_3d().direct_space_state
	var bodies: Array = [player] + extras
	for w in people:
		bodies.append(people[w].body)
	for a in angles:
		var p: Vector3 = center + Vector3(sin(a), 0, cos(a)) * dist
		var crowded := bodies.any(func(n): return n != ignore and is_instance_valid(n) \
				and Vector2(n.position.x - p.x, n.position.z - p.z).length() < 0.65)
		if crowded:
			continue
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = shape
		q.transform = Transform3D(Basis(), p + Vector3(0, 0.85, 0))
		q.collision_mask = 1 | 4
		if space.intersect_shape(q, 1).is_empty():
			return p
	return null


var _talk_with := ""


func _face_each_other(who: String) -> void:
	var entry: Dictionary = people[who]
	entry.look.face(player.global_position)
	me.face(entry.body.global_position)
	rig.talk_shot(player, entry.body, entry.look.height)
	_talk_with = who


func _end_talk() -> void:
	rig.end_talk()
	_talk_with = ""
	me.clear_mood()
	me.talking = false
	for who in people:
		people[who].look.talking = false


# ---------- 地点 ----------
func enter(map: String, from := "") -> void:
	if place:
		place.queue_free()
		remove_child(place)
	place = PlaceBuilder.build(map, font)
	add_child(place)
	_extras_key = ""   # 旧地图连同上面的路人一起删了，要重新摆
	state.loc = map
	var data: Dictionary = Places.PLACES[map]
	var p: Vector2 = data.get("from", {}).get(from, data.spawn)
	player.position = Vector3(p.x, 0, p.y)
	player.velocity = Vector3.ZERO
	# 一进门面朝房间中间（地图可以指定 face：度数，0 朝南、90 朝东）
	var c: Vector2 = data.size / 2 - p
	if data.has("face"):
		me.rotation.y = deg_to_rad(data.face)
	else:
		me.rotation.y = atan2(c.x, c.y) if c.length() > 1.0 else PI / 2
	rig.focus = player
	rig.set_behind(me.rotation.y)
	_apply_time()
	refresh()
	rig.snap()
	_play_music()


func refresh() -> void:
	rig.focus = player   # 下面要删掉重建所有人，镜头不能还对着他们
	placed = world.placement()
	for who in people:
		people[who].body.queue_free()
	people.clear()
	var here: Array = placed.get(state.loc, [])
	var data: Dictionary = Places.PLACES[state.loc]
	for i in here.size():
		var e: Dictionary = here[i]
		var spot: Vector2 = data.get("spots", {}).get(e.who, Vector2(data.size.x / 2 + (i - 1) * 1.6, data.size.y / 2 - 0.5))
		_spawn(e.who, spot, e.ev)
	_spawn_extras(data)
	_update_hud()


func _spawn(who: String, at: Vector2, ev) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.3
	cyl.height = 1.7
	cs.shape = cyl
	cs.position.y = 0.85
	body.add_child(cs)
	var look := Person.new()
	look.setup(who, font)
	body.add_child(look)
	place.add_child(body)
	body.position = Vector3(at.x, 0, at.y)
	# 平时面朝房间中间，不要背对着人
	var data: Dictionary = Places.PLACES[state.loc]
	var c: Vector2 = data.size / 2 - at
	look.rotation.y = atan2(c.x, c.y) + randf_range(-0.6, 0.6)
	var has_group: bool = world.hangout_options(who, state.loc, ev).group != null
	look.show_mark(ev != null or has_group)
	people[who] = {"body": body, "look": look, "ev": ev}


# 背景里的路人：上学日白天在学校，周末下午在商场。不能说话，只是让地方不那么空。
var _extras_key := ""


func _spawn_extras(data: Dictionary) -> void:
	var key := "%s:%d:%d" % [state.loc, state.day, state.slot]
	if key == _extras_key and extras.all(func(n): return is_instance_valid(n)):
		return   # 同一个地方同一个时段，路人不用重来
	_extras_key = key
	for n in extras:
		if is_instance_valid(n):
			n.queue_free()
	extras.clear()
	var list: Array = []
	if state.weekday() < 5 and state.slot < 2:
		list = data.get("extras", [])
	elif state.weekday() >= 5 and state.slot == 1:
		list = data.get("weekend_extras", [])
	for e in list:
		var body := StaticBody3D.new()
		body.collision_layer = 2
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.28
		cyl.height = 1.6
		cs.shape = cyl
		cs.position.y = 0.8
		body.add_child(cs)
		var look := Person.new()
		look.setup("", font, e.m)
		look.sitting = e.get("sit", false)
		body.add_child(look)
		place.add_child(body)
		body.position = Vector3(e.x, 0, e.z)
		look.rotation.y = deg_to_rad(e.get("r", 0.0))
		extras.append(body)


func _update_hud() -> void:
	ui.update_hud(state.weekday(), state.slot, Cast.PLACES[state.loc], state.left(), state.unread)


func map_info(map: String) -> Dictionary:
	var info := {"map": map, "people": []}
	var data: Dictionary = Places.PLACES[map]
	var list: Array = placed.get(map, [])
	for i in list.size():
		var spot: Vector2 = data.get("spots", {}).get(list[i].who, Vector2(data.size.x / 2 + (i - 1) * 1.6, data.size.y / 2 - 0.5))
		info.people.append({"who": list[i].who, "pos": spot})
	if map == state.loc:
		info.people = []
		for who in people:
			var b: Node3D = people[who].body
			info.people.append({"who": who, "pos": Vector2(b.position.x, b.position.z)})
		info.player = Vector2(player.position.x, player.position.z)
		info.facing = me.rotation.y
		info.cam = rig.yaw
	return info


# 早上明亮，下午偏暖，晚上暗下来、灯亮起来
func _apply_time() -> void:
	var data: Dictionary = Places.PLACES[state.loc]
	var outdoor: bool = data.get("outdoor", false)
	# 太阳颜色、太阳亮度、环境光颜色、环境光亮度、天顶色、地平线色、窗户颜色
	var pal: Array = [
		[Color("#fff6e6"), 0.72, Color("#c4cce4"), 0.56, Color("#6fa6dc"), Color("#cfe2f2"), Color("#d8ecff")],
		[Color("#ffc58a"), 0.7, Color("#d8b4a8"), 0.5, Color("#7f8fc8"), Color("#f6b483"), Color("#ffd6a0")],
		[Color("#8fa0e0"), 0.32, Color("#5a6496"), 0.5, Color("#141a3a"), Color("#3a3f70"), Color("#2a3460")],
	][state.slot]
	sun.light_color = pal[0]
	sun.light_energy = pal[1]
	sun.rotation_degrees = [Vector3(-55, -35, 0), Vector3(-24, -70, 0), Vector3(-60, 30, 0)][state.slot]
	env.ambient_light_color = pal[2]
	env.ambient_light_energy = pal[3]
	sky_mat.sky_top_color = pal[4]
	sky_mat.sky_horizon_color = pal[5]
	sky_mat.ground_horizon_color = pal[5]
	sky_mat.ground_bottom_color = pal[5].darkened(0.4)
	sky_mat.sun_angle_max = 0.0
	PlaceBuilder.glass.set_shader_parameter("albedo", pal[6])
	if outdoor:
		env.background_mode = Environment.BG_SKY
		env.fog_enabled = true
		env.fog_light_color = pal[5]
		env.fog_density = 0.004
		env.fog_sky_affect = 0.0
	else:
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color("#14121c")
		env.fog_enabled = false
	if state.slot == 2 and not outdoor:
		# 晚上在室内：开着灯，暖色
		sun.light_color = Color("#ffe6c4")
		sun.light_energy = 0.45
		env.ambient_light_color = Color("#d8c0a0")
		env.ambient_light_energy = 0.5
	for l in lamps:
		l.queue_free()
	lamps.clear()
	if state.slot == 2:
		for pos in place.get_meta("lamps").slice(0, 4):
			var o := OmniLight3D.new()
			o.light_color = Color("#ffd49a")
			o.light_energy = 1.0 if outdoor else 0.8
			o.omni_range = 8.0
			o.position = pos
			place.add_child(o)
			lamps.append(o)


func _play_music() -> void:
	if state.loc == "mall":
		music.play("mall")
	elif state.slot == 2:
		music.play("night")
	elif state.slot == 1:
		music.play("dusk")
	else:
		music.play("day")


# ---------- 镜头和走动 ----------
func _process(delta: float) -> void:
	if place == null:
		return
	if autoplay:
		_autoplay_step()
	if not busy and not ui.overlay_open():
		var turn := 0.0
		if Input.is_physical_key_pressed(KEY_Q):
			turn -= 1
		if Input.is_physical_key_pressed(KEY_E):
			turn += 1
		if turn != 0:
			rig.turn(turn * CAM_KEY_SPEED * delta, 0)
	ui.mini_info = map_info(state.loc)
	_update_target()


func _physics_process(delta: float) -> void:
	if busy or ui.overlay_open():
		player.velocity = Vector3.ZERO
		me.velocity_hint = Vector3.ZERO
		return
	var dir: Vector2 = ui.stick
	var keys := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_A):
		keys.x -= 1
	if Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_D):
		keys.x += 1
	if Input.is_physical_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_W):
		keys.y -= 1
	if Input.is_physical_key_pressed(KEY_DOWN) or Input.is_physical_key_pressed(KEY_S):
		keys.y += 1
	var speed := RUN_SPEED
	if keys != Vector2.ZERO:
		dir = keys.normalized()
		if Input.is_physical_key_pressed(KEY_SHIFT):
			speed = WALK_SPEED
	else:
		# 摇杆推一半是走，推到底是跑
		var m := dir.length()
		if m < 0.15:
			dir = Vector2.ZERO
		else:
			if m < 0.75:
				speed = WALK_SPEED
			dir = dir.normalized()
	var move: Vector3 = rig.right() * dir.x + rig.forward() * -dir.y
	player.velocity = move * speed
	player.move_and_slide()
	player.position.y = 0
	me.velocity_hint = player.velocity
	# 往旁边走的时候，镜头慢慢绕到身后（刚手动转过镜头就先不动）
	if move.length() > 0.1 and rig.now() - rig.last_manual > 1.5:
		rig.follow_behind(atan2(move.x, move.z), delta * 1.2 * absf(dir.x))


func _update_target() -> void:
	target = null
	if not busy and not ui.overlay_open():
		var pp := Vector2(player.position.x, player.position.z)
		var f := Vector2(sin(me.rotation.y), cos(me.rotation.y))
		var best := 99.0
		# 在前方的更优先：背后的东西要靠得很近才算
		var score := func(d: float, to: Vector2) -> float:
			var v := to - pp
			var facing := f.dot(v.normalized()) if v.length() > 0.01 else 1.0
			return d + (0.0 if facing > 0.3 else 0.8)
		for who in people:
			var b: Node3D = people[who].body
			var bp := Vector2(b.position.x, b.position.z)
			var d := pp.distance_to(bp)
			var sc: float = score.call(d, bp)
			if d < TALK_DIST and sc < TALK_DIST and sc < best:
				best = sc
				target = {"kind": "person", "who": who, "label": "说话", "name": Cast.short_name(who),
					"pos": b.position + Vector3(0, people[who].look.height + 0.25, 0)}
		for it in place.get_meta("interactables"):
			var r: Rect2 = it.rect
			var near := Vector2(clampf(pp.x, r.position.x, r.end.x), clampf(pp.y, r.position.y, r.end.y))
			var d := pp.distance_to(near)
			var sc: float = score.call(d, near) + 0.2
			if d < LOOK_DIST and sc < LOOK_DIST + 0.2 and sc < best:
				best = sc
				target = {"kind": "prop", "id": it.id, "to": it.to, "label": "进入" if it.to != "" else "查看", "name": it.label,
					"pos": Vector3(r.get_center().x, minf(it.top, 2.6) + 0.35, r.get_center().y)}
	for who in people:
		people[who].look.show_name(target != null and target.kind == "person" and target.who == who)
	pointer.visible = target != null and target.kind == "prop"
	if target != null:
		pointer.position = target.pos
	ui.set_action(target.label if target else "", target.name if target else "")
	ui.set_controls_visible(not busy and not ui.overlay_open())
	if target != null:
		ui.set_action(target.label, target.name)


# ---------- 输入 ----------
func _unhandled_input(event: InputEvent) -> void:
	# 转镜头：手机上右边拖动，电脑上按住鼠标拖动
	if not busy and not ui.overlay_open():
		if event is InputEventScreenDrag and event.index != ui.stick_touch() \
				and event.position.x > get_viewport().get_visible_rect().size.x / 2:
			rig.turn(event.relative.x * CAM_DRAG, event.relative.y * CAM_DRAG * 50)
			return
		if event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION \
				and event.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT):
			rig.turn(event.relative.x * CAM_DRAG, event.relative.y * CAM_DRAG * 50)
			return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.ctrl_pressed or event.meta_pressed or event.alt_pressed:
		return
	var key: Key = event.keycode
	if ui.handle_key(key):
		get_viewport().set_input_as_handled()
		return
	if busy:
		return
	match key:
		KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_F:
			interact()
		KEY_M:
			open_atlas()
		KEY_T:
			menu_time()
		KEY_P:
			open_phone()
		_:
			return
	get_viewport().set_input_as_handled()


func _on_button(name: String) -> void:
	if busy or ui.overlay_open():
		return
	match name:
		"map":
			open_atlas()
		"phone":
			open_phone()
		"time":
			menu_time()
		"act":
			interact()


func interact() -> void:
	if busy or target == null:
		return
	if target.kind == "person":
		await talk(target.who)
		return
	var id: String = target.id
	if target.to != "":
		await go(target.to)
		return
	var ev = world.object_event(id, state.loc)
	if ev:
		await run_event(ev, true)
		return
	match id:
		"bed":
			await _bed()
			return
		"study":
			await _study()
			return
	var chat = world.pick_object_chat(id, state.loc)
	if chat:
		busy = true
		await world.run(chat, self)
		ui.hide_dialog()
		_end_talk()
		refresh()
		busy = false


# 找人说话：先闲聊（不耗时间），再问要不要一起度过这个时段
func talk(who: String) -> void:
	busy = true
	ui.set_controls_visible(false)
	var entry: Dictionary = people[who]
	_face_each_other(who)
	var chat = world.pick_chat(who, state.loc)
	if chat:
		await world.run(chat, self)
	else:
		await show_line(who, "", "嗯？")
	var opts: Dictionary = world.hangout_options(who, state.loc, entry.ev)
	var choices := []
	var evs := []
	var solo = opts.story if opts.story else opts.daily
	if solo:
		choices.append("一起度过")
		evs.append(solo)
	if opts.group:
		var others: Array = opts.group.cast.filter(func(w): return w != who).map(func(w): return Cast.short_name(w))
		choices.append("叫上" + "、".join(others) + "一起")
		evs.append(opts.group)
	if not choices.is_empty():
		choices.append("下次吧")
		var when: String = ["这个课间", "这个下午", "这个晚上"][state.slot]
		if state.weekday() >= 5:
			when = ["这个上午", "这个下午", "这个晚上"][state.slot]
		var i: int = await ui.choose("要和%s一起度过%s吗？" % [Cast.short_name(who), when], choices)
		if i < evs.size():
			ui.hide_dialog()
			await run_event(evs[i], true)
			return
	ui.hide_dialog()
	_end_talk()
	refresh()
	busy = false


func go(to: String) -> void:
	if not world.place_open(to):
		busy = true
		await ui.say("", world.closed_reason(to))
		ui.hide_dialog()
		busy = false
		return
	busy = true
	var from: String = state.loc
	await ui.wipe(func(): enter(to, from))
	state.save()
	busy = false


func _bed() -> void:
	busy = true
	if state.slot != 2:
		await ui.say("", "还不到睡觉的时候。")
		ui.hide_dialog()
		busy = false
		return
	var i: int = await ui.choose("要睡了吗？", ["睡觉（结束这一天）", "再待一会儿"])
	ui.hide_dialog()
	if i == 0:
		await end_slot()
	else:
		busy = false


func _study() -> void:
	busy = true
	var i: int = await ui.choose("书桌上摊着卷子。", ["复习一会儿（这个时段就过去了）", "算了"])
	if i == 0:
		await ui.say("", "你坐下来做了一阵子题。窗外的天色一点点变了。")
		ui.hide_dialog()
		await end_slot()
	else:
		ui.hide_dialog()
		busy = false


func open_atlas() -> void:
	busy = true
	ui.set_controls_visible(false)
	var entries := []
	for m in world.open_places():
		entries.append({
			"map": m, "label": Cast.PLACES[m], "here": m == state.loc,
			"people": placed.get(m, []).map(func(e): return e.who),
		})
	var picked: String = await ui.atlas(entries, map_info, "%s · %s" % [Cast.WEEK[state.weekday()], Cast.SLOT_NAMES[state.slot]])
	if picked != "" and picked != state.loc:
		await ui.wipe(func(): enter(picked))
		state.save()
	busy = false


func open_phone() -> void:
	busy = true
	ui.set_controls_visible(false)
	await ui.phone(state, CALENDAR)
	state.save()
	_update_hud()
	busy = false


func menu_time() -> void:
	busy = true
	ui.set_controls_visible(false)
	var label: String = ["结束早上", "结束下午", "睡觉（结束这一天）"][state.slot]
	var i: int = await ui.choose("要结束这个时段吗？", [label, "继续逛逛"])
	ui.hide_dialog()
	if i == 0:
		await end_slot()
	else:
		busy = false


# ---------- 给 world.run 用的显示接口 ----------
func show_line(who: String, mood: String, text: String) -> void:
	var look: Node3D = me if who == "me" else (people[who].look if people.has(who) else null)
	if look and mood != "":
		look.mood(mood)
	if look and who != "me":
		look.face(player.global_position)
		# 换了一个人说话：镜头转过去对着他（还是从玩家角色肩后）
		if who != _talk_with and rig.focus == player:
			_face_each_other(who)
	for w in people:
		people[w].look.talking = false
	me.talking = false
	if look:
		look.talking = true
	last_line = [Cast.display_name(who), text]
	await ui.say(last_line[0], text)
	if look:
		look.talking = false


func show_choices(texts: Array) -> int:
	return await ui.choose(last_line[1], texts, last_line[0])


func run_command(name: String, args: Array) -> void:
	match name:
		"等待":
			await get_tree().create_timer(float(args[0]) if args else 1.0).timeout
		"黑屏":
			ui.hide_dialog()
			await ui.fade(true)
		"亮屏":
			await ui.fade(false)
		"音乐":
			music.play(args[0] if args else "")
		"镜头":
			var who := Cast.person_id(args[0]) if args else "me"
			rig.end_talk()
			_talk_with = ""   # 下一句台词重新切过肩镜头
			rig.focus = people[who].body if people.has(who) else player


func toast(text: String) -> void:
	ui.toast(text)


# ---------- 自动试玩（开发用）：godot --headless --path game -- --autoplay ----------
var _auto_cool := 0.0


func _autoplay_step() -> void:
	_auto_cool -= get_process_delta_time()
	if _auto_cool > 0:
		return
	_auto_cool = 0.05
	if ui.overlay_open():
		ui.handle_key(KEY_ENTER)
		return
	if ui.is_waiting():
		if ui._choice_buttons.size() > 0:
			ui._pick(randi() % ui._choice_buttons.size())
		else:
			ui.advance()
			ui.advance()
		return
	if busy:
		return
	var r := randf()
	if r < 0.65 and not people.is_empty():
		var who: String = people.keys()[randi() % people.size()]
		var b: Node3D = people[who].body
		player.position = b.position + Vector3(0, 0, 0.9)
		talk(who)
	elif r < 0.8:
		var places: Array = world.open_places()
		var m: String = places[randi() % places.size()]
		if m != state.loc:
			busy = true
			await ui.wipe(func(): enter(m))
			busy = false
	elif r < 0.85:
		var its: Array = place.get_meta("interactables").filter(func(i): return i.to == "")
		if not its.is_empty():
			var it: Dictionary = its[randi() % its.size()]
			target = {"kind": "prop", "id": it.id, "to": "", "label": "查看", "name": it.label, "pos": Vector3.ZERO}
			interact()
	else:
		menu_time()


# ---------- 截图（开发用）：godot --path game -- --shots=目录 ----------
func _screenshot_tour(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	_new_game(GameState.new())
	busy = true
	var shot := func(name: String):
		await get_tree().create_timer(0.35).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join(name + ".png"))
	for slot in [0, 1, 2]:
		state.slot = slot
		for m in Cast.PLACE_ORDER:
			enter(m)
			for who in people:
				people[who].look.show_mark(true)
			await shot.call("%d_%s" % [slot, m])
	# 走一走：摇杆往前推 1 秒，应该沿着镜头方向跑出去，镜头跟上
	state.slot = 0
	enter("corridor")
	var start := player.position
	busy = false
	ui.stick = Vector2(0, -1)
	await get_tree().create_timer(0.9).timeout
	await shot.call("walk_run")
	ui.stick = Vector2(0.5, 0)
	await get_tree().create_timer(0.8).timeout
	ui.stick = Vector2.ZERO
	busy = true
	print("走动测试：从 %s 到 %s" % [start, player.position])
	enter("classroom")
	if people.has("xiaoman"):
		player.position = people.xiaoman.body.position + Vector3(0.6, 0, 1.3)
		_face_each_other("xiaoman")
		people.xiaoman.look.talking = true
		people.xiaoman.look.mood("笑")
	await get_tree().create_timer(0.8).timeout
	ui.say("林小满", "早呀。数学卷子别忘了交。黑板上的字，我一会儿还要重写一遍。")
	await shot.call("ui_dialog")
	ui.advance()
	ui.advance()
	ui.choose("要和小满一起度过这个下午吗？", ["一起度过", "叫上周野一起", "下次吧"])
	await shot.call("ui_choose")
	ui._pick(2)
	ui.hide_dialog()
	state.add_note("xiaoman", "嗓子不好，别请冰的")
	state.rel.xiaoman = 1
	state.messages.append({"who": "zhouye", "text": "明天放学，天台。带耳朵就行。", "day": 29})
	ui.phone(state, CALENDAR)
	await shot.call("ui_phone")
	ui._phone_done.emit()
	await get_tree().process_frame
	ui.atlas([{"map": "classroom", "label": "教室", "here": true, "people": ["xiaoman", "zhouye"]}, {"map": "library", "label": "图书馆", "here": false, "people": ["tingyu"]}], map_info, "周一 · 早上")
	await shot.call("ui_atlas")
	ui._atlas_done.emit("")
	get_tree().quit()
