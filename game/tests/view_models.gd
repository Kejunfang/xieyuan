# 开发用：把所有角色摆成一排截图看效果。
#   godot --path game --always-on-top -s res://tests/view_models.gd -- --out=目录
# 加上 --casual：看便服。加上 --avatars：只重新生成手机里用的头像 assets/avatars/*.png（改了角色长相以后跑一次，再打开一次编辑器导入）。
# 加上 --items：手里拿的每样东西拍一张（站着、坐着、侧面），看有没有穿过手。
extends SceneTree

const Person := preload("res://scripts/person.gd")
const Items := preload("res://scripts/items.gd")

var out := "/tmp/models"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out)
	call_deferred("_run")


func _shot(name: String) -> void:
	await create_timer(0.4).timeout
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out.path_join(name + ".png"))


func _run() -> void:
	var font: Font = load("res://assets/fonts/NotoSansSC-Game.otf")
	var stage := Node3D.new()
	root.add_child(stage)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#bcd2e8")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#e6ebf6")
	env.ambient_light_energy = 0.66
	var we := WorldEnvironment.new()
	we.environment = env
	stage.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -35, 0)
	sun.light_energy = 0.11   # 和游戏里早上的室外一样；再大脸就白了
	sun.shadow_enabled = true
	stage.add_child(sun)
	RenderingServer.global_shader_parameter_set("key_light", Vector3(0.035, 0.034, 0.032))   # 人物柔光，同样照早上的室外
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(20, 20)
	floor.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color("#9c9284")
	floor.material_override = fm
	stage.add_child(floor)
	var cam := Camera3D.new()
	cam.fov = 30
	stage.add_child(cam)

	var ids := ["me", "xiaoman", "zhouye", "tingyu", "dazhuang", "suwan", "student_m", "student_f"]
	var people := []
	var suffix := "_casual" if "--casual" in OS.get_cmdline_user_args() else ""   # 加 --casual：看便服
	for i in ids.size():
		if not ResourceLoader.exists("res://assets/characters/%s.glb" % (ids[i] + suffix)):
			continue
		var p := Person.new()
		p.setup(ids[i] if not ids[i].begins_with("student") else "", font, ids[i] + suffix)
		stage.add_child(p)
		p.position = Vector3((i - (ids.size() - 1) / 2.0) * 0.85, 0, 0)
		people.append(p)

	cam.position = Vector3(0, 1.0, 12.5)
	cam.look_at(Vector3(0, 0.9, 0))
	await _shot("lineup_front")
	for p in people:
		p.rotation.y = PI
	await _shot("lineup_back")
	for p in people:
		p.rotation.y = PI / 2
	await _shot("lineup_side")
	for p in people:
		p.rotation.y = 0
	if "--avatars" in OS.get_cmdline_user_args():
		await _avatars(people, ids, cam)
		quit()
		return
	if "--items" in OS.get_cmdline_user_args():
		await _items(people, cam)
		quit()
		return
	# 脸部特写
	for i in people.size():
		var p: Node3D = people[i]
		cam.fov = 20
		cam.position = p.position + Vector3(0.0, p.height - 0.12, 1.25)
		cam.look_at(p.position + Vector3(0, p.height - 0.14, 0))
		await _shot("face_%d" % i)
	# 表情
	var p0: Node3D = people[1] if people.size() > 1 else people[0]
	cam.position = p0.position + Vector3(0.0, p0.height - 0.12, 1.25)
	cam.look_at(p0.position + Vector3(0, p0.height - 0.14, 0))
	for m in ["笑", "惊", "羞", "怒"]:
		p0.mood(m)
		await _shot("mood_" + m)
	# 过场动作
	cam.fov = 30
	cam.position = Vector3(6, 1.4, 11)
	cam.look_at(Vector3(0, 0.9, 0))
	for k in Person.POSES:
		for p in people:
			p.pose = Person.POSES[k]
		await _shot("pose_" + k)
	for p in people:
		p.pose = ""
	# 走、跑
	cam.fov = 30
	cam.position = Vector3(0, 1.0, 12.5)
	cam.look_at(Vector3(0, 0.9, 0))
	for p in people:
		p.velocity_hint = Vector3(1.45, 0, 0)
	await _shot("walk")
	for p in people:
		p.velocity_hint = Vector3(3.7, 0, 0)
	await _shot("run")
	# 游戏里的第三人称视角大概这样
	for p in people:
		p.velocity_hint = Vector3.ZERO
		p.rotation.y = 0
	cam.fov = 60
	cam.position = Vector3(people[0].position.x + 0.4, 1.75, 3.2)
	cam.look_at(Vector3(people[0].position.x + 0.4, 1.2, 0))
	await _shot("game_view")
	quit()


# 拿东西：小满站着、周野坐着、苏晚站着从侧面看、听雨靠着、大壮说着话，五个人拿同一样东西
func _items(people: Array, cam: Camera3D) -> void:
	var cast := [people[1], people[2], people[5], people[3], people[4]]
	for q in people:
		q.visible = q in cast
	for i in cast.size():
		cast[i].position = Vector3((i - 2) * 0.75, 0, 0)
	cast[1].pose = "sit"
	cast[2].rotation.y = PI / 2
	cast[3].pose = "lean"
	cast[3].rotation.y = 0.5
	cast[4].talking = true
	cast[4].rotation.y = -0.4
	cam.fov = 34
	cam.position = Vector3(0, 1.15, 3.0)
	cam.look_at(Vector3(0, 0.95, 0))
	for id in Items.ITEMS:
		for q in cast:
			q.take(id)
		await _shot("item_" + id)


# 手机里的头像：每个人拍一张脸，裁成方形
func _avatars(people: Array, ids: Array, cam: Camera3D) -> void:
	DirAccess.make_dir_recursive_absolute("res://assets/avatars")
	cam.fov = 15
	for i in people.size():
		if ids[i].begins_with("student"):
			continue
		var p: Node3D = people[i]
		for q in people:
			q.visible = q == p
		cam.position = p.position + Vector3(0.25, p.height - 0.1, 1.45)
		cam.look_at(p.position + Vector3(0, p.height - 0.15, 0))
		await create_timer(0.4).timeout
		await RenderingServer.frame_post_draw
		var img: Image = root.get_viewport().get_texture().get_image()
		var h := img.get_height()
		img = img.get_region(Rect2i((img.get_width() - h) / 2, 0, h, h))
		img.resize(128, 128, Image.INTERPOLATE_LANCZOS)
		img.save_png("res://assets/avatars/%s.png" % ids[i])
