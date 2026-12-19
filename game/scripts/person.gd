# 一个角色：载入 tools/make_characters.py 生成的模型（assets/characters/<id>.glb），套卡通材质，
# 管动画（待机/走/跑/说话/坐）、表情（眨眼、说话时嘴动、剧本里的 [笑] 等）、头顶的名字和"!"。
extends Node3D

const Cast := preload("res://scripts/cast.gd")
const Toon := preload("res://scripts/toon.gd")

# 表情图集里的顺序（和 make_characters.py 的 FACES 一致），4 列 × 3 行
const FACES := ["normal", "blink", "smile", "surprised", "doubt", "nervous", "silent", "angry", "shy", "sigh", "bright", "talk"]
const MOOD_FACE := {"笑": "smile", "惊": "surprised", "疑": "doubt", "汗": "nervous", "沉默": "silent",
	"怒": "angry", "羞": "shy", "叹": "sigh", "亮": "bright"}
# 剧本里 > 动作 某人 xxx 能用的动作 → 模型里的动画名
const POSES := {"坐": "sit", "递": "give", "招手": "wave", "靠": "lean", "写": "write", "低头": "down"}
# 动画本身的移动速度（米/秒），让脚步和实际移动对上
const WALK_SPEED := 1.45
const RUN_SPEED := 3.7

var who := ""
var velocity_hint := Vector3.ZERO   # 外面每帧告诉它在往哪走
var talking := false                # 正在说话：嘴动、手比划
var sitting := false
var pose := ""                      # 过场里摆的动作（动画名），空 = 没有
var height := 1.7
var turn_speed := 12.0

var _model: Node3D
var _anim: AnimationPlayer
var _face_mat: ShaderMaterial
var _expr := "normal"
var _expr_time := 0.0
var _blink := 2.5
var _blinking := 0.0
var _mouth := 0.0
var _cur := ""
var _name_label: Label3D
var _mark: Label3D
var _bubble: Label3D
var _bubble_time := 0.0
var _turn: Tween
var _turn_goal := 0.0
var _font: Font


# id：角色（me/xiaoman/...），路人用 "" 加 model
func setup(id: String, font: Font, model := "") -> void:
	who = id
	_font = font
	var scene: PackedScene = load("res://assets/characters/%s.glb" % (model if model != "" else id))
	_model = scene.instantiate()
	add_child(_model)
	_face_mat = Toon.apply_character(_model)
	_anim = _model.find_child("AnimationPlayer", true, false)
	for n in ["idle", "walk", "run", "talk"] + POSES.values():
		if _anim and _anim.has_animation(n):
			_anim.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	height = _top_of(_model)
	_play("idle", 0.0)
	if _anim:
		_anim.seek(randf() * 2.0, true)   # 大家不要同步呼吸

	var label := Cast.short_name(id) if id != "" and id != "me" else ""
	_name_label = _label(label, height + 0.2, 34, Color.WHITE)
	_name_label.visible = false
	_mark = _label("!", height + 0.42, 72, Color("#ffd166"))
	_mark.visible = false
	_bubble = _label("", height + 0.2, 48, Color("#2a2238"))
	_bubble.outline_modulate = Color.WHITE
	_bubble.outline_size = 18
	_bubble.visible = false


static func _top_of(root: Node) -> float:
	var top := 1.6
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n
		top = maxf(top, mi.get_aabb().end.y)
	return top


func _label(text: String, y: float, size: int, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = _font
	l.font_size = size
	l.pixel_size = 0.004
	l.position.y = y
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.modulate = color
	l.outline_size = 10
	l.outline_modulate = Color(0, 0, 0, 0.7)
	l.render_priority = 10
	l.outline_render_priority = 9
	l.fixed_size = false
	add_child(l)
	return l


func show_mark(on: bool) -> void:
	_mark.visible = on


func show_name(on: bool) -> void:
	_name_label.visible = on and _name_label.text != ""


# 剧本里的 [笑] [惊] ……：换表情，头顶冒一个小符号
func mood(key: String) -> void:
	if MOOD_FACE.has(key):
		_expr = MOOD_FACE[key]
		_expr_time = 5.0
	bubble(Cast.MOODS.get(key, ""))


func clear_mood() -> void:
	_expr = "normal"
	_expr_time = 0.0


func bubble(text: String) -> void:
	_bubble.text = text
	_bubble.visible = text != ""
	_bubble_time = 2.4


# 头顶现在离地多高：坐下来会矮一截
func top() -> float:
	return height - (height * 0.53 - 0.55) if sitting or pose == "sit" else height


# 朝哪个方向。正在转身的话，算转完以后的方向（镜头要按转完的来摆）
func facing() -> float:
	return _turn_goal if _turn and _turn.is_running() else rotation.y


func face(target: Vector3) -> void:
	if _turn:
		_turn.kill()
	var d := target - global_position
	d.y = 0
	if d.length() > 0.05:
		rotation.y = atan2(d.x, d.z)


# 慢慢转过去（过场用）
func turn_to(target: Vector3) -> void:
	var d := target - global_position
	d.y = 0
	if d.length() < 0.05:
		return
	if _turn:
		_turn.kill()
	_turn_goal = rotation.y + angle_difference(rotation.y, atan2(d.x, d.z))
	_turn = create_tween()
	_turn.tween_property(self, "rotation:y", _turn_goal, 0.35).set_trans(Tween.TRANS_SINE)


func _play(name: String, blend := 0.2) -> void:
	if _anim and _cur != name and _anim.has_animation(name):
		_anim.play(name, blend)
		_cur = name


func _set_face(name: String) -> void:
	if _face_mat:
		var i := FACES.find(name)
		_face_mat.set_shader_parameter("atlas_cell", Vector2(i % 4, i / 4))


func _process(delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	if _mark.visible:
		_mark.modulate.a = 0.45 + 0.55 * (sin(t * 5.5) + 1) / 2
		_mark.position.y = height + 0.42 + sin(t * 3) * 0.04
	if _bubble.visible:
		_bubble.position.y = top() + 0.2
		_bubble_time -= delta
		if _bubble_time <= 0:
			_bubble.visible = false

	# 动作
	var v := velocity_hint
	v.y = 0
	var sp := v.length()
	var speed_scale := 1.0
	if sitting:
		_play("sit")
	elif sp > 2.4:
		_play("run", 0.15)
		speed_scale = sp / RUN_SPEED
	elif sp > 0.15:
		_play("walk", 0.2)
		speed_scale = sp / WALK_SPEED
	elif pose != "":
		_play(pose, 0.35)
	elif talking:
		_play("talk", 0.3)
	else:
		_play("idle", 0.3)
	if _anim:
		_anim.speed_scale = clampf(speed_scale, 0.6, 1.5)
	if sp > 0.15:
		rotation.y = lerp_angle(rotation.y, atan2(v.x, v.z), minf(1, delta * turn_speed))

	# 表情：有剧本表情就用它；没有就平常脸，说话时嘴一张一合，隔几秒眨一次眼
	if _expr_time > 0:
		_expr_time -= delta
		if _expr_time <= 0:
			_expr = "normal"
	_blink -= delta
	if _blink <= 0:
		_blinking = 0.12
		_blink = randf_range(2.0, 5.0)
	var f := _expr
	if f == "normal":
		if talking:
			_mouth += delta
			if fmod(_mouth, 0.24) < 0.12:
				f = "talk"
		if _blinking > 0:
			f = "blink"
	_blinking -= delta
	_set_face(f)
