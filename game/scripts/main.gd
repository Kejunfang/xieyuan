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
const Fireworks := preload("res://scripts/fireworks.gd")
const UI := preload("res://scripts/ui.gd")
const Music := preload("res://scripts/music.gd")
const CameraRig := preload("res://scripts/camera_rig.gd")
const Settings := preload("res://scripts/settings.gd")

const RUN_SPEED := 4.0
const WALK_SPEED := 2.1
const SEA_DAYS := [28, 12]       # 倒数第几天天台上看得见海（周野说一年只有十几天；第 12 天是晚会夜里放烟花）
const SCHOOL := ["classroom", "corridor", "cafeteria", "library", "playground", "rooftop", "hall", "stairwell"]
const TALK_DIST := 1.9
const LOOK_DIST := 1.1
const CAM_KEY_SPEED := 2.2      # J/L 左右转镜头（弧度/秒）
const CAM_KEY_PITCH := 60.0     # I/K 上下抬镜头（度/秒）
const CAM_DRAG := 0.006         # 拖动转镜头的灵敏度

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
var sky_mat: ShaderMaterial
var env: Environment
var lamps: Array[Node] = []
var pointer: Label3D
var target = null
var busy := true
var last_line := ["", ""]
# 重新载入场景以后做什么：空 = 标题，否则是要读的存档文件。暂停菜单里读档、回到标题都重新载入场景，正在播的剧情跟着一起停掉
static var boot := ""


# 游戏原来叫《毕业前三十天》，电脑版的存档放在按名字起的文件夹里。改名以后第一次打开，把旧存档和设置搬过来
func _move_old_saves() -> void:
	var old := OS.get_data_dir().path_join("Godot/app_userdata/毕业前三十天")
	var now := OS.get_user_data_dir()
	var mark := now.path_join("moved_old_saves")   # 只搬一次：不然玩家删掉的存档下次打开又被搬回来
	if not OS.has_feature("pc") or old == now or not DirAccess.dir_exists_absolute(old) or FileAccess.file_exists(mark):
		return
	for f in DirAccess.get_files_at(old):
		if (f.ends_with(".json") or f.ends_with(".png") or f == "settings.cfg") and not FileAccess.file_exists(now.path_join(f)):
			DirAccess.copy_absolute(old.path_join(f), now.path_join(f))
	FileAccess.open(mark, FileAccess.WRITE)


func _ready() -> void:
	_move_old_saves()
	Settings.load_cfg()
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
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://assets/shaders/sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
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
	player.collision_mask = 1 | 2 | 4 | 32   # 32：楼梯井边上看不见的围栏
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
	music.once_done.connect(_on_music_once_done)
	add_child(music)
	for k in Settings.v:
		_apply_setting(k)

	var shots := ""
	var event := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.substr(8)
		elif a.begins_with("--event="):
			event = a.substr(8)
	autoplay = "--autoplay" in OS.get_cmdline_user_args()
	if autoplay:
		Engine.time_scale = 6.0
		GameState.save_path = "user://autoplay_save.json"
		GameState.erase_saved()
	if event != "":
		_screenshot_event(event, shots)
	elif shots != "" and "--menus" in OS.get_cmdline_user_args():
		_screenshot_menus(shots)
	elif shots != "":
		_screenshot_tour(shots)
	elif boot != "":
		var path := boot
		boot = ""
		var old = GameState.load_saved(path)
		if old:
			_resume(old)
		else:
			title()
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
	# 标题后面是还没来人的教室
	player.visible = false
	for who in people:
		people[who].body.visible = false
	for e in extras:
		e.visible = false
	_wide_shot()
	music.play("title")
	while true:
		var old = GameState.load_saved()
		var can_go_on: bool = old != null and old.day < World.PLAYABLE_DAYS and not old.has_flag("结局")
		var any := range(GameState.SLOTS + 1).any(func(i): return not GameState.peek(GameState.slot_path(i)).is_empty())
		var buttons := []
		if can_go_on:
			buttons.append(["继续游戏", "go_on"])
		buttons.append(["新的开始", "new"])
		buttons.append(["读取存档", "load", any])
		buttons.append(["设置", "settings"])
		if OS.has_feature("pc"):
			buttons.append(["退出", "quit"])
		# 网页版存在浏览器里：无痕模式之类存不住的时候说一声，免得关掉页面才发现进度没了
		var lines := [] if OS.is_userfs_persistent() else ["这个浏览器存不了档（可能开着无痕模式），关掉页面进度就没了。"]
		match await ui.card("斜缘", lines, buttons):
			"go_on":
				await _resume(old)
				return
			"new":
				if can_go_on and not await ui.card("新的开始？", ["自动存档会被换成新的，手动存的档不受影响。"], [["开始", true], ["算了", false]], false):
					continue
				if not story.intro.is_empty() and not autoplay:   # 自动试玩点不了字卡
					await ui.intro_cards(story.intro)   # 开场字卡（story/开场.txt）
				player.visible = true
				ui.set_hud(true)
				await start_slot()
				return
			"load":
				var path := await _pick_load()
				if path != "":
					await _resume(GameState.load_saved(path))
					return
			"settings":
				await _open_settings()
			"quit":
				get_tree().quit()
				return


# 接着存档往下玩（继续游戏、读档）
func _resume(old) -> void:
	busy = true
	player.visible = true
	ui.set_hud(true)
	_new_game(old)
	enter(state.loc)
	# 上次关掉时这个时段的短信可能还没存下来
	await _receive_messages()
	if state.pending != "" and story.by_id.has(state.pending):
		await run_event(story.by_id[state.pending], false)
	# 上次在固定剧情播到一半时关掉的，从头再播
	if await _run_autos() < 0:
		return
	if await _keep_date():
		return
	_start_guide()
	busy = false


# ---------- 暂停菜单、存档、读档、设置 ----------
var _menu_open := false


# Esc 或右上角"菜单"。剧情里也能打开（读档、设置、回到标题），只有自由走动时能存档
func pause_menu() -> void:
	if _menu_open or ui.overlay_open() or ui.transition_playing() or place == null or autoplay or _shots_mode:
		return
	_menu_open = true
	var shot := get_viewport().get_texture().get_image()   # 存档的小截图：菜单打开前的画面
	while true:
		var where := "%s %s · %s · %s" % [Cast.date_text(state.left()), Cast.WEEK[state.weekday()], Cast.SLOT_NAMES[state.slot], Cast.PLACES[state.loc]]
		var buttons := [["继续", "back"], ["存档", "save", not busy], ["读取存档", "load"], ["设置", "settings"], ["回到标题", "title"]]
		var lines := [where] if not busy else [where, "剧情里不能存档，自由走动时再存。"]
		match await ui.card("暂停", lines, buttons, "back"):
			"back":
				break
			"save":
				if await _pick_save(shot):
					break
			"load":
				var path := await _pick_load()
				if path != "":
					boot = path
					get_tree().reload_current_scene()
					return
			"settings":
				await _open_settings()
			"title":
				boot = ""
				get_tree().reload_current_scene()
				return
	_menu_open = false


func _slot_entries(first: int) -> Array:
	var out := []
	for n in range(first, GameState.SLOTS + 1):
		var d := GameState.peek(GameState.slot_path(n))
		var e := {"name": "自动存档" if n == 0 else "存档 %d" % n, "empty": d.is_empty()}
		if not d.is_empty():
			var day := int(d.day)
			e.date = "%s %s · %s" % [Cast.date_text(30 - day), Cast.WEEK[day % 7], Cast.SLOT_NAMES[int(d.slot)]]
			e.place = Cast.PLACES.get(d.loc, "")
			e.at = d.get("at", "")
			var thumb := GameState.thumb_path(n)
			if n > 0 and FileAccess.file_exists(thumb):
				var img := Image.load_from_file(thumb)
				if img:
					e.thumb = ImageTexture.create_from_image(img)
		out.append(e)
	return out


# 选一个格子存进去。返回 true 表示存了
func _pick_save(shot: Image) -> bool:
	var i: int = await ui.slots("存档", _slot_entries(1), true)
	if i < 0:
		return false
	var n := i + 1
	state.save(GameState.slot_path(n))
	shot.resize(256, 144, Image.INTERPOLATE_BILINEAR)
	shot.save_png(GameState.thumb_path(n))
	ui.toast("存好了：存档 %d" % n if OS.is_userfs_persistent() else "这个浏览器存不了档，关掉页面就没了")
	return true


# 选一个存档读。返回存档文件，没选返回 ""
func _pick_load() -> String:
	var i: int = await ui.slots("读取存档", _slot_entries(0), false)
	return GameState.slot_path(i) if i >= 0 else ""


func _open_settings() -> void:
	await ui.settings(_apply_setting, OS.has_feature("pc"))
	Settings.save_cfg()


func _apply_setting(k: String) -> void:
	match k:
		"volume":
			AudioServer.set_bus_volume_db(0, linear_to_db(maxf(Settings.v.volume, 0.0001)))
		"fullscreen":
			if OS.has_feature("pc") and not _shots_mode:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if Settings.v.fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
		"shadows":
			sun.shadow_enabled = Settings.v.shadows
		"scale":
			get_viewport().scaling_3d_scale = Settings.v.scale


# 转镜头：拖动和 J/L/I/K 都走这里（设置里的灵敏度、上下反转）
func _cam_turn(dx: float, dy: float) -> void:
	rig.turn(dx * Settings.v.cam, dy * Settings.v.cam * (-1.0 if Settings.v.invert else 1.0))


func finish() -> void:
	busy = true
	await _play_epilogues()
	GameState.erase_saved()
	var met := []
	for who in Cast.PEOPLE:
		if state.rel[who] > 0:
			met.append(Cast.PEOPLE[who].full)
	var lines := [
		"谢谢你玩到这里。",
		"这三十天，你陪过的人：" + ("、".join(met) if met else "谁也没有"),
	]
	lines.append_array(state.card)   # 剧本 [卡片 …]：真结局最后那一行
	if debug:
		lines.append("（调试：小满对你 %d，小满对周野 %d）" % [state.love.me, state.love.zhou])
	ui.set_hud(false)
	ui.fade(false)
	if autoplay or _shots_mode:
		print("自动试玩结束：", lines, " 事件 ", state.done.size(), " 个")
		get_tree().quit()
		return
	await ui.card("斜缘", lines, [["回到标题", 1]])
	title()


# 结局播完以后的尾声（剧本 类型：尾声）：满足条件的按文件顺序一段段播，每段前先是一张日期卡
func _play_epilogues() -> void:
	_after_school = true   # 尾声都在毕业以后：谁都不穿校服了
	for ev in world.epilogues():
		await ui.fade(true, 0.4)
		await ui.date_card(ev.date)
		if ev.slots.size() == 1:   # 写了 时段：就照那个时候的天色
			state.slot = ev.slots[0]
		ui.cinema(true)
		enter(ev.map if ev.map != "" else state.loc)
		_stage(ev)
		_staged = not ev.body.is_empty() and ev.body[0].k == "cmd"
		if _staged:
			for who in people:
				people[who].body.visible = who in ev.cast
		else:
			_frame_event(ev)
			_wide_shot()
		ui.fade(false, 0.6)
		await world.run(ev, self)
		_finish_walks()
		_set_rain(false)
		ui.hide_dialog()
		_end_talk()
		ui.cinema(false)
	_after_school = false


# ---------- 时段 ----------
func start_slot() -> void:
	busy = true
	player.visible = true   # 转折点那一段会把"我"藏起来
	ui.set_controls_visible(false)
	enter(_slot_place())
	state.save()
	ui.fade(false, 0.3)
	ui.set_hud(false)
	await ui.banner("距离毕业 %d 天" % state.left(), "%s %s · %s" % [Cast.date_text(state.left()), Cast.WEEK[state.weekday()], Cast.SLOT_NAMES[state.slot]])
	ui.set_hud(true)
	await _receive_messages()
	var played := await _run_autos()
	if played < 0:
		return
	if await _keep_date():
		return
	if played == 0:
		await roll_random()
	_start_guide()
	busy = false


# 时段一开始在哪：有固定剧情就直接在那儿开始，不先在自己房间露一下脸、再跳到学校去（生日那晚、晚会那晚）。
# 约好的事不算：要先在平常的地方"想起来"（旁白提醒），再过去
func _slot_place() -> String:
	var first: Array = world.autos()
	if not first.is_empty() and first[0].map != "":
		return first[0].map
	return world.default_place()


# 固定剧情一个接一个播（前一个播完，后一个的"之后"才满足，所以每次重新找）。
# 返回播了几个；剧本把时段结束了、或者播完了结局，返回 -1
func _run_autos() -> int:
	var here := [state.day, state.slot]
	var n := 0
	while true:
		var next: Array = world.autos()
		if next.is_empty():
			return n
		await run_event(next[0], false)
		n += 1
		if [state.day, state.slot] != here or world.is_last_day_over():
			return -1
	return n


func _receive_messages() -> void:
	for ev in world.messages_due():
		ui.toast("手机震了一下：%s 发来消息" % UI.chat_name(World.chat_of(ev)))
		if World.is_invite(ev):
			await _invite(ev)
		else:
			world.receive_messages(ev, self)
		state.save()
	_update_hud()


# 有人约你：手机自己打开，当场回复去不去。
# 约的就是现在 → 接着直接进事件；约的是明天 → 记在 state.dates 里，到时候 _keep_date 会提醒
func _invite(ev: Dictionary) -> void:
	await get_tree().create_timer(0.9).timeout
	ui.live_chat(state, World.chat_of(ev))
	await world.run(ev, ChatPresenter.new(self, World.chat_of(ev)))
	if world.date_due():
		await get_tree().create_timer(0.8).timeout
		ui.close_phone()
	else:
		await ui.live_end()


# 把 world.run 播的东西显示成聊天气泡。选了哪个选项，就等于把那句话发出去
class ChatPresenter:
	var main
	var chat: String

	func _init(main_, chat_: String) -> void:
		main = main_
		chat = chat_

	func show_line(who: String, _mood: String, text: String) -> void:
		main.world.add_message(chat, who, text)
		await main.ui.live_bubble(main.state.messages.back())

	func show_choices(texts: Array) -> int:
		var i: int = await main.ui.live_replies(texts)
		await show_line("me", "", texts[i])
		return i

	func toast(text: String) -> void:
		main.ui.toast(text)


# 到了约好的时段：主角想起来，然后直接过去。返回 true 表示这个时段已经用掉了
func _keep_date() -> bool:
	var ev = world.date_due()
	if ev == null:
		return false
	if ev.remind != "":   # 当天约的不用提醒
		await ui.say("", ev.remind)
		ui.hide_dialog()
	await run_event(ev, true)
	return true


func end_slot() -> void:
	busy = true
	ui.set_controls_visible(false)
	_pause_guide()
	state.slot += 1
	var next_day: bool = state.slot > 2
	if next_day:
		state.slot = 0
		state.day += 1
		world.drop_missed_dates()
	if world.is_last_day_over():
		await finish()
		return
	state.save()
	if next_day and not autoplay:   # 过夜：撕掉一页日历
		await ui.new_day(state.left() + 1, state.left())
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
# caption：要换地方时，转场上写的那行字（一起度过时"放学后，你和小满一起去了操场。"）
func run_event(ev: Dictionary, spends: bool, caption := "") -> void:
	busy = true
	_event = ev
	_gaze.clear()
	ui.set_controls_visible(false)
	ui.cinema(true)
	if ev.map != "" and ev.map != state.loc:
		await ui.wipe(func(): enter(ev.map), caption)
	_stage(ev)
	for who in people:
		people[who].look.show_mark(false)
	# 剧本一开头就是指令：走位和镜头全由剧本安排。没有的话用通用的开场：先看全景，再推到人
	_staged = not ev.body.is_empty() and ev.body[0].k == "cmd"
	if _staged:
		for who in people:   # 剧本里没有的人先藏起来，免得站在背景里
			people[who].body.visible = who in ev.cast
	else:
		_frame_event(ev)
		_wide_shot()
		await _pause(1.8)
		rig.end_shot()
	await world.run(ev, self)
	_finish_walks()
	_set_rain(false)
	ui.hide_dialog()
	state.pending = ""
	if state.has_flag("结局"):
		await ui.fade(true, 1.2)
		_end_talk()
		ui.cinema(false)
		await finish()
		return
	if state.has_flag("结束时段"):   # 剧本写了 [标记 结束时段]：这个时段到此为止
		state.flags.erase("结束时段")
		spends = true
	if state.has_flag("到晚上"):   # [标记 到晚上]：在外面待了一整天（骑车去海边），下午也跟着过去
		state.flags.erase("到晚上")
		state.slot = maxi(state.slot, 1)
		spends = true
	state.save()
	if spends:
		await ui.fade(true, 0.4)
		_end_talk()
		ui.cinema(false)
		await end_slot()
		return
	if _staged:
		# 人要回到平时站的地方，用转场盖住
		await ui.wipe(_reset_stage)
	else:
		_end_talk()
		refresh()
		if _sky >= 0:
			_apply_time()
	ui.cinema(false)
	busy = false
	_music_back = true


func _reset_stage() -> void:
	_end_talk()
	player.visible = true
	refresh()
	if _sky >= 0:
		_apply_time()
	# 过场里坐在椅子上的话，起来以后不能卡在桌椅里
	var at := Vector3(player.position.x, 0, player.position.z)
	for dist in [0.0, 0.8, 1.2]:
		var p = _free_spot(at, [PI / 2, -PI / 2, 0.0, PI], dist, player)
		if p != null:
			player.position = p
			break
	rig.set_behind(me.rotation.y)
	rig.snap()


# 等几秒，点一下可以跳过
func _pause(secs: float) -> void:
	var until := Time.get_ticks_msec() + int(secs * 1000 / Engine.time_scale)
	await ui.skippable_wait(func(): return Time.get_ticks_msec() >= until)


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


const TALK_SHOT_MAX := 4.0   # 离得比这远就拍近景，不用过肩镜头
var _talk_with := ""
var _staged := false         # 正在播走位和镜头都由剧本安排的事件
var _music_back := false     # 事件放过自己的曲子：回到自由走动时换回这个地方的音乐
var _fixed_shot := false     # 剧本指定了镜头：换人说话时镜头和朝向都不自动动，直到 > 过肩
var _gaze := {}   # 每个人最后一次 > 看 的地方（背影仰拍对着高处用），事件开头清空
var _framed: Array = []       # 特写、双人镜头对着谁（全景是 ["全景"]，谁都不算）。镜头外看得见的人一开口，就切到对着 TA 的过肩镜头


func _face_each_other(who: String) -> void:
	var entry: Dictionary = people[who]
	_turn_to(entry.look, player.global_position)
	_turn_to(me, entry.body.global_position)
	_talk_with = who
	if player.position.distance_to(entry.body.position) > TALK_SHOT_MAX:
		rig.close_shot(entry.body, entry.look.top(), entry.look.facing())   # 隔得远，过肩只能看到一个小人
		return
	rig.end_shot()
	rig.talk_shot(player, entry.body, entry.look.top(), me.top(), _staged)


# 站着的人转过身去；坐着、靠着、写字的人只转头
func _turn_to(look: Node3D, at: Vector3) -> void:
	if look.can_turn():
		look.head_toward(null)
		look.face(at)
	else:
		look.head_toward(at)


func _end_talk() -> void:
	rig.end_shot()
	rig.end_talk()
	_fixed_shot = false
	_staged = false
	me.pose = ""
	me.head_toward(null)
	_talk_with = ""
	_fireworks("停")
	me.clear_mood()
	me.take("")
	me.talking = false
	for who in people:
		people[who].look.talking = false
		people[who].look.clear_mood()
		people[who].look.take("")
		people[who].look.head_toward(null)


# ---------- 地点 ----------
func enter(map: String, from := "") -> void:
	if place:
		place.queue_free()
		remove_child(place)
	place = PlaceBuilder.build(map, font, state.left(), state.slot)
	add_child(place)
	if place.has_meta("sea"):
		place.get_meta("sea").visible = state.left() in SEA_DAYS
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
	_dress_me()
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
	look.setup(who, font, _outfit(who))
	body.add_child(look)
	place.add_child(body)
	body.position = Vector3(at.x, 0, at.y)
	# 平时面朝房间中间，不要背对着人
	var data: Dictionary = Places.PLACES[state.loc]
	var c: Vector2 = data.size / 2 - at
	look.rotation.y = atan2(c.x, c.y) + randf_range(-0.6, 0.6)
	if who in data.get("seated", []):   # 坐在自己的座位上（只用在课桌椅这种一个朝向的座位：刚搭好地图，物理还查不到东西，长凳的两个朝向分不出来）
		look.sitting = true
		var yaw = PlaceBuilder.seat_yaw(place, body.position, look.rotation.y)
		if yaw != null:
			look.rotation.y = yaw
	var mark := Cast.PEOPLE.has(who) and _has_story(who, ev)   # 有模型的配角（奶奶）只在剧情里出现，没有自己的剧情
	look.show_mark(mark)
	people[who] = {"body": body, "look": look, "ev": ev, "mark": mark}


# 在学校穿校服；上学日白天在外面也还没换下来；周末、放学回家以后穿便服（<id>_casual.glb）
var _after_school := false   # 播尾声的时候（毕业以后）
func _outfit(id: String) -> String:
	if id.begins_with("extra:"):
		return Cast.MODELED[id.substr(6)]   # 有模型的配角只有一套衣服
	if _after_school:
		return id + "_casual"
	var uniform: bool = state.loc in SCHOOL or (state.weekday() < 5 and state.slot < 2)
	return id if uniform else id + "_casual"


# 换了时段或地点，玩家角色也要换衣服
func _dress_me() -> void:
	_set_me_model("me", _outfit("me"))


func _set_me_model(id: String, model: String) -> void:
	if me.model == model:
		return
	var old := me
	me = Person.new()
	me.setup(id, font, model)
	me.rotation.y = old.rotation.y
	player.remove_child(old)
	old.queue_free()
	player.add_child(me)


# 这个人头顶要不要闪"!"：有 TA 自己的新剧情，或者可以叫上另一个人一起（三人行）
func _has_story(who: String, ev) -> bool:
	return ev != null or world.hangout_options(who, state.loc, ev).group != null


# 背景里的路人：上学日白天在学校，周末下午在商场。不能说话，只是让地方不那么空。
var _extras_key := ""


func _spawn_extras(data: Dictionary) -> void:
	var key := "%s:%d:%d" % [state.loc, state.day, state.slot]
	if key == _extras_key and extras.all(func(n): return is_instance_valid(n)):
		return   # 同一个地方同一个时段，路人不用重来
	_extras_key = key
	var list: Array = data.get("staff", []).duplicate()   # 店员一直在
	if state.weekday() < 5 and state.slot < 2:
		list += data.get("extras", [])
	elif state.weekday() >= 5 and state.slot == 1:
		list += data.get("weekend_extras", [])
	_set_extras(list)


# 换一批路人（旧的删掉）
func _set_extras(list: Array) -> void:
	for n in extras:
		if is_instance_valid(n):
			n.queue_free()
	extras.clear()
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
		look.setup("", font, e.m + "_casual" if e.get("casual", false) else _outfit(e.m))
		look.sitting = e.get("sit", false)
		body.add_child(look)
		place.add_child(body)
		body.position = Vector3(e.x, e.get("y", 0.0), e.z)   # y：站在台上的（合唱）
		look.rotation.y = deg_to_rad(e.get("r", 0.0))
		extras.append(body)


func _update_hud() -> void:
	ui.update_hud(state.weekday(), state.slot, Cast.PLACES[state.loc], state.left(), state.unread_total())


func map_info(map: String) -> Dictionary:
	var info := {"map": map, "people": [], "left": state.left()}
	var data: Dictionary = Places.PLACES[map]
	var list: Array = placed.get(map, [])
	for i in list.size():
		var spot: Vector2 = data.get("spots", {}).get(list[i].who, Vector2(data.size.x / 2 + (i - 1) * 1.6, data.size.y / 2 - 0.5))
		info.people.append({"who": list[i].who, "pos": spot, "mark": _has_story(list[i].who, list[i].ev)})
	if map == state.loc:
		info.people = []
		for who in people:
			if not Cast.PEOPLE.has(who):
				continue   # 有模型的配角（奶奶）不画在小地图上
			var b: Node3D = people[who].body
			info.people.append({"who": who, "pos": Vector2(b.position.x, b.position.z), "mark": people[who].mark})
		info.player = Vector2(player.position.x, player.position.z)
		info.facing = me.rotation.y
		info.cam = rig.yaw
	return info


# 早上明亮，下午偏暖，晚上暗下来、灯亮起来
var _sky := -1   # 剧本 > 天色 临时换过的光（0 白天 1 傍晚 2 晚上）；事件播完换回这个时段的


func _apply_time(slot := -1) -> void:
	_sky = slot
	if slot < 0:
		slot = state.slot
	var data: Dictionary = Places.PLACES[state.loc]
	var outdoor: bool = data.get("outdoor", false)
	# 网页用的渲染方式里，太阳光是按屏幕亮度直接叠上去的，所以亮度数字要很小，大了肤色会发黄发绿
	# 太阳颜色、太阳亮度、环境光颜色、环境光亮度、天顶色、地平线色、人物柔光
	var pal: Array = [
		[Color("#fff0d8"), 0.11 if outdoor else 0.3, Color("#e6ebf6"), 0.66 if outdoor else 0.56, Color("#4f9fe6"), Color("#cfe8f8"), Color("#84827e")],
		[Color("#ffd9a6"), 0.1 if outdoor else 0.28, Color("#f3dcd8") if outdoor else Color("#f2e4d4"), 0.62 if outdoor else 0.56, Color("#6f8fd0"), Color("#ffcf9e"), Color("#8a7666")],
		[Color("#9fb2f0"), 0.03, Color("#a9b2e0"), 0.5, Color("#141d45"), Color("#4a5490"), Color("#50587c")],
	][slot]
	sun.light_color = pal[0]
	sun.light_energy = pal[1]
	sun.rotation_degrees = [Vector3(-55, -35, 0), Vector3(-24, -70, 0), Vector3(-60, 30, 0)][slot]
	env.ambient_light_color = pal[2]
	env.ambient_light_energy = pal[3]
	sky_mat.set_shader_parameter("top", pal[4])
	sky_mat.set_shader_parameter("horizon", pal[5])
	sky_mat.set_shader_parameter("night", 1.0 if slot == 2 else 0.0)
	sky_mat.set_shader_parameter("skyline", 0.0 if data.has("ground_y") or data.has("ocean") else 1.0)
	if place.has_meta("ocean"):
		place.get_meta("ocean").set_shader_parameter("night", 1.0 if slot == 2 else 0.0)
	PlaceBuilder.panes.set_shader_parameter("sky", pal[5])
	PlaceBuilder.panes.set_shader_parameter("night", 1.0 if slot == 2 else 0.0)
	PlaceBuilder.glass.set_shader_parameter("albedo", pal[5])
	PlaceBuilder.glass.set_shader_parameter("sky_top", pal[4])
	PlaceBuilder.glass.set_shader_parameter("night", 1.0 if slot == 2 else 0.0)
	RenderingServer.global_shader_parameter_set("city_night", 1.0 if slot == 2 else 0.0)
	if outdoor:
		env.background_mode = Environment.BG_SKY
		env.fog_enabled = true
		env.fog_light_color = pal[5]
		env.fog_density = 0.007
		env.fog_sky_affect = 0.0
	else:
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color("#14121c")
		env.fog_enabled = false
		# 室内的光主要靠窗外漫进来，太阳只从窗洞里照进几块
		env.ambient_light_energy = [1.08, 0.95, 0.85][slot]
	if slot == 2 and not outdoor:
		# 晚上在室内：开着灯，只暖一点点。人和墙用的是同一份环境光，太黄了皮肤会发橙
		env.ambient_light_color = Color("#f3e9de")
		pal[6] = Color("#7c766f")
	# 室外太阳直接晒到，柔光只留一点点，不然皮肤会过曝
	var key: Color = pal[6].srgb_to_linear() * (0.15 if outdoor and slot < 2 else 1.0)
	RenderingServer.global_shader_parameter_set("key_light", Vector3(key.r, key.g, key.b))
	for l in lamps:
		l.queue_free()
	lamps.clear()
	if slot == 2:
		for pos in place.get_meta("lamps").slice(0, 4):
			var o := OmniLight3D.new()
			o.light_color = Color("#ffe6c8")
			o.light_energy = 0.45 if outdoor else 0.35
			o.omni_range = 8.0
			o.position = pos
			place.add_child(o)
			lamps.append(o)
	_place_rain()   # 换了地方、换了天色，雨照样下（没在下雨就把窗上的雨丝擦掉）


# 转折那首只放一遍的曲子放完了：在自由走动就换回这里的音乐，还在剧情里就接一首安静的。
# 片尾曲放完就安静下来（谢幕卡片上不再接别的）
func _on_music_once_done(track: String) -> void:
	if track == "ending":
		return
	if busy:
		music.play("quiet")
		_music_back = true
	else:
		_play_music()


func _play_music() -> void:
	if state.loc == "mall":
		music.play("mall")
	elif state.slot == 2:
		music.play("night")
	elif state.loc == "bedroom" and state.weekday() >= 5:
		music.play("room")    # 周末一个人在家
	elif state.slot == 1:
		music.play("dusk")
	elif state.left() <= 11:
		music.play("after")   # 晚会以后的早上：还是一样的日子，少了点什么
	else:
		music.play("day")


# ---------- 镜头和走动 ----------
func _process(delta: float) -> void:
	if place == null:
		return
	if autoplay:
		_autoplay_step()
	# 一个接一个的固定剧情之间不会空出一帧，所以这里只在真正回到自由走动时才换
	if _music_back and not busy:
		_music_back = false
		_play_music()
	if (not busy or _piloting) and not ui.overlay_open():
		var turn := 0.0
		var tilt := 0.0
		if Input.is_physical_key_pressed(KEY_J):
			turn -= 1
		if Input.is_physical_key_pressed(KEY_L):
			turn += 1
		if Input.is_physical_key_pressed(KEY_I):
			tilt -= 1
		if Input.is_physical_key_pressed(KEY_K):
			tilt += 1
		if turn != 0 or tilt != 0:
			_cam_turn(turn * CAM_KEY_SPEED * delta, tilt * CAM_KEY_PITCH * delta)
	_update_guide()
	ui.mini_info = map_info(state.loc)
	_update_target()


func _physics_process(delta: float) -> void:
	if (busy and not _piloting) or ui.overlay_open():
		player.velocity = Vector3.ZERO
		if not _walks.has("me"):   # 过场里正在走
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
	var speed := WALK_SPEED
	if keys != Vector2.ZERO:
		dir = keys.normalized()
		if Input.is_physical_key_pressed(KEY_SHIFT):
			speed = RUN_SPEED
	else:
		# 摇杆推一半是走，推到底是跑
		var m := dir.length()
		if m < 0.15:
			dir = Vector2.ZERO
		else:
			if m >= 0.75:
				speed = RUN_SPEED
			dir = dir.normalized()
	var move: Vector3 = rig.right() * dir.x + rig.forward() * -dir.y
	player.velocity = move * speed
	player.move_and_slide()
	player.position.y = 0
	me.velocity_hint = player.velocity
	if not _piloting:
		_guide_moved(player.velocity.length() * delta, speed == RUN_SPEED)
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
	ui.set_controls_visible((not busy or _piloting) and not ui.overlay_open())
	if target != null:
		ui.set_action(target.label, target.name)


# ---------- 输入 ----------
func _unhandled_input(event: InputEvent) -> void:
	# 转镜头：手机上右边拖动，电脑上按住鼠标拖动
	if (not busy or _piloting) and not ui.overlay_open():
		if event is InputEventScreenDrag and event.index != ui.stick_touch() \
				and event.position.x > get_viewport().get_visible_rect().size.x / 2:
			_cam_turn(event.relative.x * CAM_DRAG, event.relative.y * CAM_DRAG * 50)
			return
		if event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION \
				and event.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT):
			_cam_turn(event.relative.x * CAM_DRAG, event.relative.y * CAM_DRAG * 50)
			return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.ctrl_pressed or event.meta_pressed or event.alt_pressed:
		return
	var key: Key = event.keycode
	if key == KEY_ESCAPE and not ui.overlay_open():
		pause_menu()
		get_viewport().set_input_as_handled()
		return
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
	if name == "menu":   # 对话里也能打开
		pause_menu()
		return
	if busy or ui.overlay_open():
		return
	match name:
		"skip_guide":
			_end_guide()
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
	# 有新剧情的（头顶闪"!"）和平常的相处，选项上写清楚
	if solo:
		choices.append("一起度过（新剧情）" if opts.story else "一起度过（日常）")
		evs.append(solo)
	if opts.group:
		var others: Array = opts.group.cast.filter(func(w): return w != who).map(func(w): return Cast.short_name(w))
		choices.append("叫上" + "、".join(others) + "一起（新剧情）")
		evs.append(opts.group)
	if not choices.is_empty():
		choices.append("下次吧")
		var when: String = ["这个课间", "这个下午", "这个晚上"][state.slot]
		if state.weekday() >= 5:
			when = ["这个上午", "这个下午", "这个晚上"][state.slot]
		# 剧本写了 邀请：就由 TA 开口约你（接着刚才闲聊的话），没写才用通用的问法
		var invite: String = ""
		for e in evs:
			if e.invite != "":
				invite = e.invite
				break
		var i: int
		if invite != "":
			i = await ui.choose(invite, choices, Cast.display_name(who))
		else:
			i = await ui.choose("要和%s一起度过%s吗？" % [Cast.short_name(who), when], choices)
		if i < evs.size():
			ui.hide_dialog()
			_guide_mark("talk")
			await run_event(evs[i], true, _going_caption(evs[i]))
			return
		var decline = world.pick_decline(who, state.loc)
		if decline:
			await world.run(decline, self)
	ui.hide_dialog()
	_end_talk()
	refresh()
	_guide_mark("talk")
	busy = false


# 一起度过的事件在别的地方：转场上写"放学后，你和小满一起去了操场。"
func _going_caption(ev: Dictionary) -> String:
	if ev.map == "" or ev.map == state.loc or ev.cast.is_empty():
		return ""
	var when: String = (["课间", "放学后", "晚上"] if state.weekday() < 5 else ["上午", "下午", "晚上"])[state.slot]
	return "%s，你和%s一起去了%s。" % [when, "、".join(ev.cast.map(func(w): return Cast.short_name(w))), Cast.PLACES[ev.map]]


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
			"marks": placed.get(m, []).filter(func(e): return _has_story(e.who, e.ev)).map(func(e): return e.who),
		})
	var picked: String = await ui.atlas(entries, map_info, "%s · %s" % [Cast.WEEK[state.weekday()], Cast.SLOT_NAMES[state.slot]])
	if picked != "" and picked != state.loc:
		await ui.wipe(func(): enter(picked))
		state.save()
	_guide_mark("map")
	busy = false


func open_phone() -> void:
	busy = true
	ui.set_controls_visible(false)
	await ui.phone(state)
	_guide_mark("phone")
	state.save()
	_update_hud()
	busy = false


func menu_time() -> void:
	busy = true
	_guide_mark("time")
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
	if look:
		look.mood(mood)   # 没写表情就回到平常脸
	# 特写、双人镜头外的人说话：玩家看不到是谁在说，所以换成过肩镜头对着 TA。
	# 全景只用来交代场面，人一开口也切过去（远远的一群人里看不出是谁在说）
	if look and who != "me" and _fixed_shot and not _framed.is_empty() and who not in _framed and look.is_visible_in_tree() and rig.focus == player:
		_fixed_shot = false
		_framed = []
		_talk_with = ""
	# > 藏 起来的人说话是画外音（比如隔着门听见的）：镜头不去对着看不见的人
	if look and who != "me" and not _fixed_shot and look.is_visible_in_tree():
		_turn_to(look, player.global_position)   # 坐着、靠着、写字的时候只转头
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
			await _pause(float(args[0]) if args else 1.0)
		"黑屏":
			ui.hide_dialog()
			await ui.fade(true)
			_talk_with = ""   # 换了一幕，人都挪了：下一个说话的人重新取景，哪怕上一幕最后也是 TA 在说
			me.clear_mood()
			for w in people:
				people[w].look.clear_mood()
		"亮屏":
			await ui.fade(false)
		"音乐":
			music.play(args[0] if args else "")
		"地点":   # 一个事件中途换地方（前面先 > 黑屏）：搭好新地图，事件里的人跟过去，音乐不换
			var track: String = music.current
			enter(Cast.place_id(args[0]))
			music.play(track)
			_stage(_event)
			for who in people:
				people[who].body.visible = who in _event.cast
		"操控":
			await _pilot(Cast.person_id(args[0]), _where(args[1]))
		"镜头":
			var who := Cast.person_id(args[0]) if args else "me"
			rig.end_shot()
			rig.end_talk()
			_fixed_shot = false
			_talk_with = ""   # 下一句台词重新切过肩镜头
			rig.focus = people[who].body if people.has(who) else player
		"站":
			var who := Cast.person_id(args[0])
			_walks.erase(who)
			_body(who).position = _where(args[1])
			_body(who).visible = true
			_look(who).pose = ""   # 换了地方就重新站好，要坐下再写 > 动作
			_look(who).sitting = false
			_look(who).head_toward(null)
			_look(who).velocity_hint = Vector3.ZERO
			if args.size() > 2:
				_look(who).face(_where(args[2]))
			if who == "me":
				rig.set_behind(me.rotation.y)
		"走", "跑":
			ui.hide_dialog()
			var who := Cast.person_id(args[0])
			var wait: bool = args.back() != "不等"
			var stops := args.slice(1) if wait else args.slice(1, -1)
			_walk(who, stops.map(_where), RUN_SPEED if name == "跑" else WALK_SPEED * 0.8)
			if wait and await ui.skippable_wait(func(): return not _walks.has(who)):
				_finish_walks()
		"看":   # 站着的人转身；坐着、靠着、写字的人转头
			var look := _look(Cast.person_id(args[0]))
			_gaze[Cast.person_id(args[0])] = _where(args[1])
			if look.can_turn():
				look.head_toward(null)
				look.turn_to(_where(args[1]))
			else:
				look.head_toward(_where(args[1]))
		"藏":   # 这一幕里先不出现（再写 > 站 就回来了）
			_body(Cast.person_id(args[0])).visible = false
		"动作":
			var who := Cast.person_id(args[0])
			_look(who).pose = Person.POSES.get(args[1], "")   # "停"：恢复平常站姿
			if args[1] == "坐":
				_sit_down(who)
		"路人":
			# > 路人 来 晚会：换成地图 crowds 里写好的那一群人（人多的大场面）。
			# 平时这个时段没有路人（晚上、周末）的，剧本叫了也照平时的样子请过来
			var data: Dictionary = Places.PLACES[state.loc]
			var staff: Array = data.get("staff", [])   # 店员排在最前面，不跟着路人来去
			if args.size() > 1:
				_set_extras(staff + data.crowds[args[1]])
			elif args[0] == "来" and extras.size() <= staff.size():
				_set_extras(staff + data.get("extras", []))
			for n in extras.slice(staff.size()):
				n.visible = args[0] == "来"
			_extras_key = ""   # 事件播完 refresh 时，路人换回平时这个时段的那一批（不管剧本开头是不是指令）
		"拿":
			_look(Cast.person_id(args[0])).take("" if args[1] == "空" else args[1])
		"表情":
			_look(Cast.person_id(args[0])).mood(args[1])
		"烟花":
			_fireworks(args[0])
		"下雨":   # 来 / 停
			_set_rain(args[0] == "来")
		"罚球":   # 小游戏：投 N 个，进了六成以上记 shotGood，剧本用 ? 有 shotGood 接着说
			ui.hide_dialog()
			var shots := int(args[0]) if args else 10
			var made: int = await ui.free_throw(shots, _throw_ball)
			if made * 10 >= shots * 6:
				state.add_flag("shotGood")
			else:
				state.flags.erase("shotGood")
		"天色":   # 剧情里天黑下来（等了很久）：白天 / 傍晚 / 晚上，播完换回这个时段本来的光
			_apply_time(["白天", "傍晚", "晚上"].find(args[0]))
		"灯":   # 地图上能开关的那盏灯（纸板灯塔的塔顶、听雨家的窗）：亮 / 灭
			var lamp: Dictionary = place.get_meta("switch", {})
			if not lamp.is_empty():
				lamp.mesh.material_override = lamp.on if args[0] == "亮" else lamp.off
				lamp.light.visible = args[0] == "亮"
		"特写":
			var who := Cast.person_id(args[0])
			_fixed_shot = true
			_framed = [who]
			rig.close_shot(_body(who), _look(who).top(), _look(who).facing())
		"背影":   # 从背后看一个人（多半是看着 TA 走远、看着 TA 投篮）：别人说话也不切
			var who := Cast.person_id(args[0])
			_fixed_shot = true
			_framed = []
			var up: bool = args.size() > 1 and args[1] == "仰拍"
			# 仰拍：刚 > 看 过的那个地方比 TA 高（楼上的窗、楼梯上面的平台），就直接对着那儿一个人胸口的高度（位置记的是脚站的地方）
			var aim = _gaze[who] + Vector3.UP * 1.3 if up and _gaze.has(who) and _gaze[who].y > _body(who).global_position.y + 1.0 else null
			rig.back_shot(_body(who), _look(who).top(), _look(who).facing(), up, aim)
		"双人":
			_fixed_shot = true
			var a := Cast.person_id(args[0])
			var b := Cast.person_id(args[1])
			_framed = [a, b]
			rig.two_shot(_body(a), _body(b), _look(a).top(), _look(b).top(),
				Vector3(sin(_look(a).facing()) + sin(_look(b).facing()), 0, cos(_look(a).facing()) + cos(_look(b).facing())))
		"全景":
			_fixed_shot = true
			_framed = ["全景"]
			_wide_shot()
		"过肩":
			_fixed_shot = false
			_talk_with = ""
			_face_each_other(Cast.person_id(args[0]))


# 坐下：对正座位。长凳、沙发、课桌椅都只能朝一定的方向坐，不会横着、反着坐。
# 同一条长凳上已经坐了人的，挨着 TA 朝同一边坐
func _sit_down(who: String) -> void:
	var look := _look(who)
	var at := _body(who).global_position
	var seat = PlaceBuilder.seat_at(place, at)
	if seat == null:
		return
	var yaw = PlaceBuilder.seat_yaw(place, at, look.facing())
	for w in people.keys() + ["me"]:
		var other := _look(w)
		if w == who or not (other.pose == "sit" or other.sitting) or not _body(w).visible:
			continue
		if PlaceBuilder.seat_at(place, _body(w).global_position) == seat \
				and seat.yaws.any(func(y): return absf(angle_difference(y, other.rotation.y)) < 0.1):
			yaw = other.rotation.y
	look.set_yaw(yaw)


# 转折点那一分钟：玩家操控别人（周野）走到某个位置。
# 做法是把"我"的身体借给他：换成他的模型、放到他站的地方，他本人先藏起来；走到了再换回来。
# "我"之后就不在这张地图上了（这一段本来就没有"我"）。
var _piloting := false
var _shots_mode := false   # 截图模式：不等人操作

func _pilot(who: String, to: Vector3) -> void:
	var npc: Dictionary = people[who]
	ui.hide_dialog()
	_finish_walks()
	# "我"还在画面里的话，留一个站在原地（越走越远，变成画面边上的一个小人）
	if player.visible:
		var stay := Person.new()
		stay.setup("me", font, _outfit("me"))
		place.add_child(stay)
		stay.position = player.position   # 站在楼梯上的话，留在楼梯上
		stay.rotation.y = me.rotation.y
		stay.take(me._item_name)
	_set_me_model(who, _outfit(who))
	player.position = npc.body.position
	me.rotation.y = atan2(to.x - player.position.x, to.z - player.position.z)   # 面朝要去的地方，回头才看得见留在原地的人
	npc.body.visible = false
	# 看不见的人（被借了身体的他、这一幕藏起来的人、走开了的路人）只是没画出来，身体还在原地，不能挡路
	var ghosts: Array = extras.filter(func(n): return not n.visible)
	for w in people:
		if not people[w].body.visible:
			ghosts.append(people[w].body)
	for b in ghosts:
		b.collision_layer = 0
	player.visible = true
	rig.end_shot()
	rig.end_talk()
	_fixed_shot = false
	_talk_with = ""
	rig.focus = player
	rig.set_behind(me.rotation.y)
	rig.snap()
	_piloting = true
	ui.pilot_controls(true)
	var flat := func(): return Vector2(player.position.x - to.x, player.position.z - to.z).length()
	if autoplay or _shots_mode:
		player.position = to
	while flat.call() > 0.9:
		await get_tree().process_frame
	_piloting = false
	ui.pilot_controls(false)
	for b in ghosts:
		b.collision_layer = 2
	player.velocity = Vector3.ZERO
	npc.body.position = player.position   # 走到楼梯上、平台上的，留在那个高度
	npc.look.rotation.y = me.rotation.y
	npc.look.velocity_hint = Vector3.ZERO
	npc.body.visible = true
	player.visible = false
	_set_me_model("me", _outfit("me"))


# 窗外的烟花：来、最后（一朵大的）、停
func _fireworks(what: String) -> void:
	if what == "停":
		if is_instance_valid(_sparks):
			_sparks.queue_free()
		return
	if not is_instance_valid(_sparks):
		_sparks = Fireworks.new()
		var marks: Dictionary = Places.PLACES[state.loc].get("marks", {})
		var outdoor: bool = Places.PLACES[state.loc].get("outdoor", false)
		# 室内画在窗玻璃上，往窗外的方向放；室外画在天上，往"海"（天台上是江对岸）的方向放
		_sparks.glass = sky_mat if outdoor else PlaceBuilder.glass
		_sparks.env = env
		var d := Vector3(0, 0, -1)
		if marks.has("窗") and marks.has("窗前"):
			d = marks["窗"] - marks["窗前"]
		elif marks.has("海"):
			d = marks["海"] - player.position
		_sparks.toward = atan2(d.x, d.z)
		place.add_child(_sparks)
	if what == "最后":
		_sparks.last()


# 下雨：室外整张地图都下；室内的窗玻璃上画雨丝（窗外是画上去的景，粒子透不过去），太阳也照不进来了
var _rain: CPUParticles3D
var _raining := false


func _set_rain(on: bool) -> void:
	if on or _raining:
		_raining = on
		_apply_time(_sky)   # 光和雨都由它摆


func _place_rain() -> void:
	if is_instance_valid(_rain):
		_rain.queue_free()
	_rain = null
	PlaceBuilder.glass.set_shader_parameter("rain", 1.0 if _raining else 0.0)
	if not _raining:
		return
	var data: Dictionary = Places.PLACES[state.loc]
	if not data.get("outdoor", false):
		sun.light_energy = 0.0
		return
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.82, 0.87, 0.95, 0.4)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	mat.billboard_keep_scale = true
	var drop := QuadMesh.new()
	drop.size = Vector2(0.015, 0.4)
	drop.material = mat
	var size: Vector2 = data.size
	var r := CPUParticles3D.new()
	r.mesh = drop
	r.lifetime = 0.75
	r.preprocess = 1.0
	r.local_coords = false
	r.direction = Vector3(0.04, -1, 0)
	r.spread = 2.0
	r.initial_velocity_min = 9.0
	r.initial_velocity_max = 11.0
	r.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	r.emission_box_extents = Vector3(size.x / 2 + 3.0, 0.5, size.y / 2 + 3.0)
	r.amount = mini(int(r.emission_box_extents.x * r.emission_box_extents.z * 14.0), 6000)   # 一平方米三四滴
	r.position = Vector3(size.x / 2, 7.5, size.y / 2)
	place.add_child(r)
	_rain = r


# ---------- 过场走位 ----------
var _sparks: Node
var _event: Dictionary   # 正在播的事件（> 地点 换了地方以后，把事件里的人请过去）
var _walks := {}   # 正在走的人 -> 终点


func _body(who: String) -> Node3D:
	return player if who == "me" else people[who].body


func _look(who: String) -> Node3D:
	return me if who == "me" else people[who].look


# 罚球小游戏每投一个：手里的球飞向篮筐。good 进了；long 用力大了（不进的时候往篮板上砸，不然落在筐前面）
func _throw_ball(good: bool, long: bool) -> void:
	var hoop: Dictionary = {}
	for p in Places.PLACES[state.loc].props:
		if p.get("k", "") == "hoop" and p.get("id", "") == "hoop":
			hoop = p
	if hoop.is_empty():
		return
	var rim := Vector3(hoop.x, 0, hoop.z) + Basis(Vector3.UP, deg_to_rad(hoop.r)) * Vector3(0, 3.05, 1.18)
	var from := player.position + Vector3(0, 1.9, 0) + (rim - player.position).normalized() * Vector3(0.3, 0, 0.3)
	var away := (rim - from) * Vector3(1, 0, 1)
	away = away.normalized()
	var to := rim + Vector3(0, 0.12, 0)
	if not good:
		to += away * (0.3 if long else -0.3) + Vector3(0, 0.05, 0)
	var ball := Person.Items.build("篮球")
	place.add_child(ball)
	me.take("")
	var arc := func(a: Vector3, b: Vector3, h: float, t: float): ball.position = a.lerp(b, t) + Vector3(0, 4.0 * h * t * (1.0 - t), 0)
	var tw := create_tween()
	tw.tween_method(func(t: float): arc.call(from, to, 1.1, t), 0.0, 1.0, 0.75)
	if good:   # 穿过网掉下来
		tw.tween_method(func(t: float): arc.call(to, Vector3(to.x, 0.12, to.z) - away * 0.2, 0.0, t), 0.0, 1.0, 0.35)
	else:   # 弹出去
		var out := to - away * (1.6 if long else 0.9) + Vector3(randf_range(-0.6, 0.6), 0, 0)
		tw.tween_method(func(t: float): arc.call(to, Vector3(out.x, 0.12, out.z), 0.5, t), 0.0, 1.0, 0.5)
	await tw.finished
	await get_tree().create_timer(0.25).timeout
	ball.queue_free()
	me.take("篮球")


# 剧本里的位置：地图的 marks，或者某个人
func _where(name: String) -> Vector3:
	var marks: Dictionary = Places.PLACES[state.loc].get("marks", {})
	return marks[name] if marks.has(name) else _body(Cast.person_id(name)).position


func _walk(who: String, stops: Array, speed: float) -> void:
	var body := _body(who)
	var look := _look(who)
	look.pose = ""
	look.sitting = false
	_walks[who] = stops.back()
	for to: Vector3 in stops:
		while _walks.has(who) and is_instance_valid(body) and body.position.distance_to(to) > 0.01:
			var before := body.position
			body.position = before.move_toward(to, speed * get_process_delta_time())
			look.velocity_hint = (to - before).normalized() * speed
			await get_tree().process_frame
	if is_instance_valid(look):
		look.velocity_hint = Vector3.ZERO
	_walks.erase(who)


func _finish_walks() -> void:
	for who in _walks:
		_body(who).position = _walks[who]
		_look(who).velocity_hint = Vector3.ZERO
	_walks.clear()


func _wide_shot() -> void:
	var sum := player.position
	for who in people:
		if people[who].body.position.distance_to(player.position) < 8:
			sum = (sum + people[who].body.position) / 2
	var data: Dictionary = Places.PLACES[state.loc]
	rig.wide_shot(sum, data.size, data.get("wall_h", 4.0), data.get("wide_south", false))


# ---------- 新手引导：从第一天早上开始，一步一步，真的做到了才进下一步 ----------
# 做到哪一步存在存档里（state.guide）：中途选了"一起度过"、时段过去了，下个时段接着教
# [做到了什么, 电脑上的说明, 触屏上的说明]
const GUIDE := [
	["move", "按 W A S D 或方向键走动。", "推左边的摇杆走动。"],
	["turn", "按住鼠标拖动，或者用 J / L 左右转、I / K 上下看，转动镜头看看四周。", "拖动屏幕右半边，转动镜头看看四周。"],
	["run", "按住 Shift 再走，就是跑。", "摇杆推到底，就是跑。"],
	["talk", "走到小满或周野身边，按空格和 TA 说话。闲聊不花时间；聊完会问要不要「一起度过」，选了，这个时段就过去了。", "走到小满或周野身边，点右下角的「说话」和 TA 说话。闲聊不花时间；聊完会问要不要「一起度过」，选了，这个时段就过去了。"],
	["map", "按 M 打开地图，看看大家都在哪。选一个地方可以直接过去，再按 M 关掉。", "点右上角的「地图」，看看大家都在哪。点一个地方可以直接过去。"],
	["phone", "按 P 拿出手机。按 1 2 切换短信、日历，W / S 上下翻，再按 P 收起。", "点右上角的「手机」，看看短信和日历。"],
	["time", "每天有早上、下午、晚上三个时段。头顶闪「!」的人有新的剧情；没有「!」，一起度过就是平常的相处。也可以按 T 直接结束时段。", "每天有早上、下午、晚上三个时段。头顶闪「!」的人有新的剧情；没有「!」，一起度过就是平常的相处。也可以点「时间」直接结束时段。"],
]
var _guide_at := -1      # 正在显示第几步，-1 = 没在显示
var _guide_did := {}     # 已经做过的事
var _guide_walked := 0.0
var _guide_ran := 0.0
var _guide_since := 0.0


func _start_guide() -> void:
	if state.guide >= GUIDE.size() or state.has_flag("guide_done"):
		return
	_guide_did = {}
	_guide_walked = 0.0
	_guide_ran = 0.0
	_guide_since = rig.now()
	_guide_at = state.guide
	_show_guide()


# 做了某件事。正好是现在这一步的话马上记进存档：时段接着就要结束（一起度过、结束时段），来不及等 _update_guide
func _guide_mark(key: String) -> void:
	if key == "talk" and _guide_at >= 0 and GUIDE[_guide_at][0] == "time":
		key = "time"   # 最后一步讲时段：找人聊过天（一起度过也算）就算学会了，不一定要按 T
	_guide_did[key] = true
	if _guide_at >= 0 and GUIDE[_guide_at][0] == key:
		state.guide = _guide_at + 1
		if state.guide == GUIDE.size():
			state.add_flag("guide_done")


# 时段结束：先收起来，下个时段从存档里记的那一步接着教
func _pause_guide() -> void:
	if _guide_at >= 0:
		_guide_at = -1
		ui.guide(0, 0, "")


func _show_guide() -> void:
	var touch := DisplayServer.is_touchscreen_available()
	ui.guide(_guide_at + 1, GUIDE.size(), GUIDE[_guide_at][2 if touch else 1])


func _guide_moved(dist: float, running: bool) -> void:
	_guide_walked += dist
	if running:
		_guide_ran += dist


func _update_guide() -> void:
	if _guide_at < 0 or busy:
		return
	if _guide_walked > 2.0:
		_guide_did.move = true
	if _guide_ran > 3.0:
		_guide_did.run = true
	if rig.last_manual > _guide_since:
		_guide_did.turn = true
	if _guide_did.has(GUIDE[_guide_at][0]):
		_guide_at += 1
		state.guide = maxi(state.guide, _guide_at)
		if _guide_at == GUIDE.size():
			_end_guide()
		else:
			_show_guide()


# 做完了，或者点了"跳过"
func _end_guide() -> void:
	state.guide = GUIDE.size()
	state.add_flag("guide_done")
	if _guide_at >= 0:
		_guide_at = -1
		ui.guide(0, 0, "")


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
		ui.auto_press()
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
	state.rel.xiaoman = 1
	state.day = 3
	for m in [["高三（2）班", "xiaoman", "志愿意向表周一前交给我哦～还没填的同学抓紧！"], ["高三（2）班", "", "林小满 撤回了一条消息"],
			["zhouye", "zhouye", "明天放学，天台。"], ["zhouye", "me", "好，明天见。"], ["zhouye", "zhouye", "带耳朵就行。不用带耳机，也不用带作业，更不用带那张苦瓜脸。"]]:
		world.add_message(m[0], m[1], m[2])
	state.unread = {"高三（2）班": 2}
	ui.phone(state)
	await shot.call("ui_phone_list")
	ui._phone_open_chat("高三（2）班")
	await shot.call("ui_phone_group")
	ui._phone_open_chat("zhouye")
	await shot.call("ui_phone_chat")
	ui._phone_show(1)
	await shot.call("ui_phone_calendar5")
	ui._ph_month = 6
	ui._phone_show(1)
	await shot.call("ui_phone_calendar6")
	ui._phone_done.emit()
	await get_tree().process_frame
	ui.live_chat(state, "zhouye")
	ui.live_replies(["好，明天见。", "明天不行，抱歉。"])
	await shot.call("ui_phone_invite")
	ui._replied.emit(0)
	ui.close_phone()
	_guide_at = 5
	_show_guide()
	await shot.call("ui_guide")
	ui.guide(0, 0, "")
	# 斑马线：远近几个角度
	state.slot = 1
	enter("road")
	for i in 4:
		player.position = Vector3(22 - i * 5.0, 0, 2.6 + i)
		rig.set_behind(atan2(22.0 - player.position.x, 6.2 - player.position.z))
		rig.snap()
		await shot.call("crosswalk_%d" % i)
	ui.atlas([{"map": "classroom", "label": "教室", "here": true, "people": ["xiaoman", "zhouye"], "marks": ["xiaoman"]}, {"map": "library", "label": "图书馆", "here": false, "people": ["tingyu"]}], map_info, "周一 · 早上")
	await shot.call("ui_atlas")
	ui._atlas_done.emit("")
	get_tree().quit()


# 菜单、存档、设置、自动播放、转场字幕、过夜挨个截图：godot --path game -- --shots=目录 --menus
# 用的是假数据，不读写真的存档和设置
func _screenshot_menus(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	_new_game(GameState.new())
	_shots_mode = true
	busy = true
	var snap := func(name: String):
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join(name + ".png"))
	var wait := func(secs: float): await get_tree().create_timer(secs).timeout
	enter("classroom")
	_wide_shot()
	await wait.call(0.6)
	ui.card("斜缘", [], [["继续游戏", 0], ["新的开始", 1], ["读取存档", 2], ["设置", 3], ["退出", 4]])
	await wait.call(0.12)
	await snap.call("title_enter")
	await wait.call(0.6)
	await snap.call("title")
	ui.handle_key(KEY_DOWN)
	ui.handle_key(KEY_DOWN)
	await snap.call("title_down2")
	ui._card_done.emit(0)
	await wait.call(0.3)
	rig.end_shot()
	ui.card("暂停", ["5月4日 周一 · 早上 · 教室", "剧情里不能存档，自由走动时再存。"], [["继续", 0], ["存档", 1, false], ["读取存档", 2], ["设置", 3], ["回到标题", 4]], 0)
	await wait.call(0.6)
	await snap.call("pause")
	ui.handle_key(KEY_DOWN)
	await snap.call("pause_skip_disabled")
	ui.handle_key(KEY_ESCAPE)
	await wait.call(0.3)
	var img := get_viewport().get_texture().get_image()
	img.resize(256, 144, Image.INTERPOLATE_BILINEAR)
	var tex := ImageTexture.create_from_image(img)
	var entries := [{"name": "自动存档", "empty": false, "date": "5月6日 周三 · 下午", "place": "天台", "at": "2026-12-24 15:02"},
		{"name": "存档 1", "empty": false, "date": "5月4日 周一 · 早上", "place": "教室", "at": "2026-12-24 14:40", "thumb": tex}]
	for n in range(2, 7):
		entries.append({"name": "存档 %d" % n, "empty": true})
	ui.slots("读取存档", entries, false)
	await wait.call(0.5)
	await snap.call("load")
	ui._slots_done.emit(-1)
	await wait.call(0.3)
	ui.slots("存档", entries.slice(1), true)
	await wait.call(0.4)
	ui.handle_key(KEY_ENTER)   # 第一格有内容：要再点一下才覆盖
	await snap.call("save_armed")
	ui._slots_done.emit(-1)
	await wait.call(0.3)
	var keep := Settings.v.duplicate()
	ui.settings(func(_k): pass, true)
	await wait.call(0.4)
	ui.handle_key(KEY_DOWN)
	ui.handle_key(KEY_RIGHT)
	await snap.call("settings")
	ui._settings_done.emit()
	Settings.v = keep
	await wait.call(0.3)
	ui.set_auto(true)
	ui.say("林小满", "早呀。数学卷子别忘了交。")
	await wait.call(0.8)
	await snap.call("auto_on")
	await wait.call(2.0)
	await snap.call("auto_next")   # 停够了自动翻到下一句（对话框收起来了）
	ui.set_auto(false)
	ui.hide_dialog()
	ui.wipe(func(): enter("playground"), "放学后，你和小满一起去了操场。")
	await wait.call(0.7)
	await snap.call("caption")
	await wait.call(1.4)
	ui.new_day(29, 28)
	await wait.call(0.5)
	await snap.call("night_1")
	await wait.call(0.55)
	await snap.call("night_2")
	await wait.call(0.6)
	await snap.call("night_3")
	await wait.call(1.2)
	ui.date_card("七月 · 高考后")
	await wait.call(1.2)
	await snap.call("date_card")
	await wait.call(1.6)
	print("菜单截图：好了")
	get_tree().quit()


# 播一个事件，每句台词、每次换镜头都截一张：godot --path game -- --event=d30 --shots=目录 [--choice=1] [--flags=routeHelp]
func _screenshot_event(id: String, dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	_new_game(GameState.new())
	_shots_mode = true
	var choice := 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--choice="):
			choice = int(a.substr(9))
		elif a.begins_with("--flags="):   # 比如 --flags=routeHelp,pageAsk
			for f in a.substr(8).split(","):
				state.add_flag(f)
	var ev: Dictionary = story.by_id[id]
	state.day = 30 - ev.from
	state.slot = ev.slots[0]
	_after_school = ev.type == "尾声"
	GameState.save_path = "user://shots_save.json"
	enter(world.default_place())
	var over := [false]
	var play := func():
		await run_event(ev, false)
		over[0] = true
	play.call()
	var n := 0
	while not over[0]:
		await get_tree().create_timer(0.5).timeout
		if over[0]:
			break
		if ui._dialog.visible:
			if ui._typing:
				ui.advance()   # 先把字打完
			await get_tree().process_frame
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(dir.path_join("%s_%03d.png" % [id, n]))
			n += 1
			if ui._choice_buttons.size() > 0:
				ui._pick(mini(choice, ui._choice_buttons.size() - 1))
			else:
				ui.advance()
		elif ui.overlay_open():   # 小游戏：截一张，按一下
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(dir.path_join("%s_%03d.png" % [id, n]))
			n += 1
			ui.auto_press()
	print("%s：%d 张" % [id, n])
	get_tree().quit()
