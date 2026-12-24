# 一个角色：载入 tools/make_characters.py 生成的模型（assets/characters/<id>.glb），套卡通材质，
# 管动画（待机/走/跑/说话/坐）、表情（眨眼、说话时嘴动、剧本里的 [笑] 等）、头顶的名字和"!"。
extends Node3D

const Cast := preload("res://scripts/cast.gd")
const Toon := preload("res://scripts/toon.gd")
const Items := preload("res://scripts/items.gd")
const HeadTurn := preload("res://scripts/head_turn.gd")

# 剧本里的表情 → 模型里的变形（tools/import_vroid.py 的 EXPR）
const MOOD_FACE := {"笑": "smile", "惊": "surprised", "疑": "doubt", "汗": "nervous", "沉默": "silent",
	"怒": "angry", "羞": "shy", "叹": "sigh", "亮": "bright", "微笑": "soft", "低落": "sad", "认真": "firm"}
# 每种表情眨眼时眼皮还要往下走多少（已经半闭着的就少一点，不然会闭过头）、说话时嘴还要张多大
const BLINK_ROOM := {"smile": 0.75, "silent": 0.7, "shy": 0.7, "sigh": 0.45, "surprised": 1.0, "angry": 0.75, "sad": 0.75, "soft": 0.85}
const TALK_ROOM := {"smile": 0.5, "bright": 0.35, "surprised": 0.5, "angry": 0.6}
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
var _morph: MeshInstance3D          # 脸：表情是上面的变形
var _skirt: MeshInstance3D          # 穿裙子的人：坐下时裙子要换个形状
var _expr := "normal"
var _expr_time := 0.0
var _item: Node3D                  # 手里拿的东西（items.gd）
var _item_name := ""
var _item_low := 0.0               # 手里那样东西最低的地方在原点下面多少
var _skel: Skeleton3D
var _head: SkeletonModifier3D      # 转头（head_turn.gd）
var _blink := 2.5
var _blinking := 0.0
var _mouth := 0.0
var _cur := ""
var _name_label: Label3D
var _mark: Label3D
var _turn: Tween
var _turn_goal := 0.0
var _font: Font
var model := ""   # 载入的是哪个模型（xiaoman / xiaoman_casual ...）


# id：角色（me/xiaoman/...），路人用 "" 加 model_id；model_id 也用来换便服（xiaoman_casual）
func setup(id: String, font: Font, model_id := "") -> void:
	who = id
	_font = font
	model = model_id if model_id != "" else id
	var scene: PackedScene = load("res://assets/characters/%s.glb" % model)
	_model = scene.instantiate()
	add_child(_model)
	Toon.apply_character(_model)
	for n in _model.find_children("*", "MeshInstance3D", true, false):
		# 引擎按站着时的位置判断在不在画面里，坐下以后镜头一近，脸就整个不画了。放宽一米
		n.extra_cull_margin = 1.0
		if n.mesh and n.find_blend_shape_by_name("sit") >= 0:
			_skirt = n
		elif n.mesh and n.mesh.get_blend_shape_count() > 0:
			_morph = n
	_anim = _model.find_child("AnimationPlayer", true, false)
	_skel = _model.find_children("*", "Skeleton3D", true, false)[0]
	_head = HeadTurn.new()
	_skel.add_child(_head)
	_head.setup(_skel, self)
	# 手里的东西等骨架全算完（转头也拧过了）再放，才跟得上手
	_skel.skeleton_updated.connect(func(): if _item and is_inside_tree(): _place_item())   # 不在场景树里时算不了世界坐标
	for n in ["idle", "walk", "run", "talk", "sit_desk", "sit_back", "sit_hold", "hold"] + POSES.values():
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


# 剧本里的 [笑] [惊] ……：换表情。保持到这个人说下一句话；
# 笑、惊这种强烈的，说完几秒就慢慢收回去，不然别人说话时脸一直僵着
func mood(key: String) -> void:
	_expr = MOOD_FACE.get(key, "normal")
	_expr_time = INF if key in ["微笑", "低落", "认真", "沉默"] else 6.0


func clear_mood() -> void:
	_expr = "normal"


# 手里拿一样东西。空字符串 = 放下
func take(item: String) -> void:
	if _item:
		_item.queue_free()
		_item = null
	if item == "":
		return
	_item = Items.build(item)
	_item_name = item
	_item_low = Items.low(_item)
	_item.top_level = true
	add_child(_item)


# 头顶现在离地多高：坐下来会矮一截
func top() -> float:
	return height - (height * 0.53 - 0.5) if sitting or pose == "sit" else height


# 坐着、写字、靠着的时候不转身，只转头
func can_turn() -> bool:
	return pose == "" and not sitting


# 转头看某处（世界坐标）；null = 看回正前方
func head_toward(target) -> void:
	_head.target = target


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


# 直接转到某个朝向（坐下时对正座位）
func set_yaw(yaw: float) -> void:
	if _turn:
		_turn.kill()
	rotation.y = yaw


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


# 坐着时手放哪：紧挨着桌子就放桌上，不然放腿上。
# （以前桌子隔着一截会反着跨坐在椅子上，玩家觉得怪，去掉了：坐下时 main.gd 会让人对正座位）
func _seat() -> String:
	var q := PhysicsPointQueryParameters3D.new()
	q.collision_mask = 4
	q.position = global_position + global_basis.z * 0.45 + Vector3.UP * 0.65
	return "sit_desk" if get_world_3d().direct_space_state.intersect_point(q, 1) else "sit"


# 表情慢慢过渡过去，眨眼和说话要快；两样叠在表情上面，笑着也能说话、眨眼
func _blend_face(delta: float, shut: float, mouth: float) -> void:
	for i in _morph.mesh.get_blend_shape_count():
		var n := String(_morph.mesh.get_blend_shape_name(i))
		var goal := 1.0 if n == _expr else 0.0
		var rate := 12.0
		if n == "blink":
			goal = shut * BLINK_ROOM.get(_expr, 1.0)
			rate = 40.0
		elif n == "talk":
			goal = mouth * TALK_ROOM.get(_expr, 1.0)
			rate = 28.0
		_morph.set_blend_shape_value(i, lerpf(_morph.get_blend_shape_value(i), goal, 1.0 - exp(-delta * rate)))


func _palm(side: String) -> Vector3:
	var b := _skel.find_bone("hand_" + side)
	var t := _skel.global_transform * _skel.get_bone_global_pose(b)
	# 手心在手腕往指尖 7 厘米、再往手心那面 3 厘米的地方
	return t.origin + t.basis.y.normalized() * 0.07 + _palm_normal(side) * 0.03


# 手心朝哪（世界方向）。绑定姿势里手心朝下偏里
func _palm_normal(side: String) -> Vector3:
	var b := _skel.find_bone("hand_" + side)
	var t := _skel.global_transform * _skel.get_bone_global_pose(b)
	var rest := (_skel.global_transform * _skel.get_bone_global_rest(b)).basis
	var inner := global_basis * Vector3(-0.766 if side == "L" else 0.766, -0.643, 0)
	return (t.basis * (rest.inverse() * inner)).normalized()


# 手里的东西跟着手走。两只手捧着：托在手上（底下贴着手指，不穿过手）；本子、清单这种扁的斜着拿，下沿搭在手上。
# 杯子、瓶子单手握着，杯身贴着手心；坐着、前面没桌子就两只手捧着。坐在桌子前就放桌上（扁的压在手底下，别的放在右手外边，不压着手）。
# 杯子什么时候都是正着的
func _place_item() -> void:
	var held := _cur in ["hold", "sit_hold", "down"]
	var book := Items.BOOKS.has(_item_name)
	var flat := book or _item_name in ["手机", "信", "清单", "卷子"]
	var at := _palm("R")
	var tilt := 0.0
	var both: bool = Items.ITEMS[_item_name] == "both"
	if _item_name == "拐杖" and _cur.begins_with("sit"):
		# 坐下了拐杖不能还挂在手上（会戳进地里）：立在右腿边，上头往身上靠一点
		tilt = -0.12
		at = global_position + global_basis * Vector3(-0.3, 0.86, 0.38)
	elif _item_name.ends_with("伞开"):
		# 撑着的伞往右后方歪一点（靠着肩膀）：伞杆不穿过脸，伞面也不挡脸
		_item.global_transform = Transform3D(global_basis.orthonormalized() * Basis(Vector3.BACK, 0.22) * Basis(Vector3.RIGHT, -0.12), at)
		return
	elif held or (both and _cur != "sit_desk"):
		# 两只手捧着就托在两手中间；靠着、走路这些别的姿势，就托在右手上
		var base := (at + _palm("L")) / 2 if held else at
		tilt = 0.9 if flat else 0.0
		var up := (global_basis.orthonormalized() * Basis(Vector3.RIGHT, tilt)).y
		at = base if _item_name == "篮球" else base + up * (0.012 - _item_low)
		if flat:
			at += global_basis.z * 0.012   # 手指在下沿后面托着
	elif Items.CUPS.has(_item_name) and _cur != "sit_desk":
		at = _palm("R") + _palm_normal("R") * (Items.CUPS[_item_name] - 0.03)
	elif _cur == "sit_desk":
		var tall := 0.0
		var half := 0.0
		for m in _item.find_children("*", "MeshInstance3D", true, false):
			var box: AABB = _item.global_transform.affine_inverse() * m.global_transform * m.get_aabb()
			tall = maxf(tall, -box.position.y)
			half = maxf(half, maxf(-box.position.x, box.end.x))
		# 手搭在桌上身前 0.4 米、左右各 0.07 米（手宽到 0.12）；杯子、饭盒放在右手外边
		at = global_position + global_basis * Vector3(0.0 if flat else -(0.13 + half), 0, 0.42) + Vector3.UP * (0.765 + (0.0 if flat else tall))
		tilt = PI / 2 if flat else 0.0
	if book:
		_item.get_node("open").visible = held or _cur == "sit_desk"
		_item.get_node("shut").visible = not _item.get_node("open").visible
	_item.global_transform = Transform3D(global_basis.orthonormalized() * Basis(Vector3.RIGHT, tilt), at)


func _process(delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	if _mark.visible:
		_mark.modulate.a = 0.45 + 0.55 * (sin(t * 5.5) + 1) / 2
		_mark.position.y = height + 0.42 + sin(t * 3) * 0.04

	# 动作
	var v := velocity_hint
	v.y = 0
	var sp := v.length()
	var speed_scale := 1.0
	var both: bool = _item != null and Items.ITEMS[_item_name] == "both"
	if sitting or (pose == "sit" and sp <= 0.15):
		var seat := _seat()
		var cup := _item != null and Items.CUPS.has(_item_name)   # 坐着拿杯子：手放腿上会穿过杯子，改成两只手捧着
		_play("sit_hold" if (both or cup) and seat == "sit" else seat)
	elif sp > 2.4:
		_play("run", 0.15)
		speed_scale = sp / RUN_SPEED
	elif sp > 0.15:
		_play("walk", 0.2)
		speed_scale = sp / WALK_SPEED
	elif pose != "":
		_play(pose, 0.35)
	elif both:
		_play("hold", 0.35)
	elif talking:
		_play("talk", 0.3)
	else:
		_play("idle", 0.3)
	if _skirt:
		var i := _skirt.find_blend_shape_by_name("sit")
		_skirt.set_blend_shape_value(i, move_toward(_skirt.get_blend_shape_value(i), 1.0 if _cur.begins_with("sit") else 0.0, delta * 5))
	if _anim:
		_anim.speed_scale = clampf(speed_scale, 0.6, 1.5)
	if sp > 0.15:
		rotation.y = lerp_angle(rotation.y, atan2(v.x, v.z), minf(1, delta * turn_speed))
		_head.target = null   # 走起来就看路

	# 说话时嘴一张一合，隔几秒眨一次眼
	_blink -= delta
	if _blink <= 0:
		_blinking = 0.12
		_blink = randf_range(2.0, 5.0)
	_blinking -= delta
	_mouth += delta
	if not talking and _expr != "normal":
		_expr_time -= delta
		if _expr_time <= 0:
			_expr = "normal"
	if _morph:
		_blend_face(delta, 1.0 if _blinking > 0 else 0.0, 1.0 if talking and fmod(_mouth, 0.24) < 0.12 else 0.0)
