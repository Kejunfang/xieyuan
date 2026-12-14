# 开发用：把所有角色摆成一排截图看效果。
#   godot --path game --always-on-top -s res://tests/view_models.gd -- --out=目录
extends SceneTree

const Person := preload("res://scripts/person.gd")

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
	env.ambient_light_color = Color("#c8c4dc")
	env.ambient_light_energy = 0.6
	var we := WorldEnvironment.new()
	we.environment = env
	stage.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -35, 0)
	sun.light_energy = 0.7
	sun.shadow_enabled = true
	stage.add_child(sun)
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
	for i in ids.size():
		if not ResourceLoader.exists("res://assets/characters/%s.glb" % ids[i]):
			continue
		var p := Person.new()
		p.setup(ids[i] if not ids[i].begins_with("student") else "", font, ids[i])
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
