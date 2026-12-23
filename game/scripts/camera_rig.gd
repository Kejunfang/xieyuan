# 第三人称镜头：在人身后、比肩膀高一点，弹簧臂碰到墙会自动拉近，不穿墙。
# focus：镜头跟着谁。转折点之前永远是玩家角色（剧本里 > 镜头 某人 才会换）。
# 说话时切成"从玩家角色肩后看向对方"的过肩镜头，玩家角色一直在画面里。
extends Node3D

const HEIGHT := 1.42
const LENGTH := 3.3
const PITCH_MIN := -50.0
const PITCH_MAX := 10.0
const SIGHT := 1 | 2 | 4 | 8 | 16   # 挡脸的东西：墙、人、家具、玩家角色、讲台上的电脑这种（place_builder.gd 的 LAYER_SIGHT）
const FIT := deg_to_rad(58.0)   # 两个人都要在画面里：从镜头看过去，两人之间最多隔这么多度（手机横屏还有余）

var focus: Node3D
var yaw := 0.0          # 0：镜头在人的南边（+Z）往北看
var pitch := -12.0      # 负数：镜头在上面往下看
var cam: Camera3D
var last_manual := -10.0   # 上次手动转镜头的时间（秒），自动跟随会让着手动

var _pivot: Node3D
var _arm: SpringArm3D
var _anchor: Node3D
var _talk := false
var _talk_xf := Transform3D()
# 剧本里指定的镜头（特写、双人、全景）：直接切过去，再慢慢往前推
var _shot := false
var _shot_a := Transform3D()
var _shot_b := Transform3D()
var _shot_fov := 45.0
var _shot_t := 0.0
var _glide := 0.0   # 指定镜头刚结束：慢一点滑回平常的镜头（还剩几秒）

const PUSH_SECS := 7.0


func _ready() -> void:
	_pivot = Node3D.new()
	add_child(_pivot)
	_arm = SpringArm3D.new()
	_arm.spring_length = LENGTH
	_arm.collision_mask = 1
	_arm.margin = 0.12
	var sph := SphereShape3D.new()
	sph.radius = 0.18
	_arm.shape = sph
	_pivot.add_child(_arm)
	_anchor = Node3D.new()
	_arm.add_child(_anchor)
	cam = Camera3D.new()
	cam.fov = 60
	cam.near = 0.05
	cam.far = 600
	cam.top_level = true
	add_child(cam)
	cam.current = true


func now() -> float:
	return Time.get_ticks_msec() / 1000.0


# 手动转：dx 左右（弧度），dy 上下（度）
func turn(dx: float, dy: float) -> void:
	yaw -= dx
	pitch = clampf(pitch - dy, PITCH_MIN, PITCH_MAX)
	last_manual = now()


# 慢慢转到某人的身后
func follow_behind(facing_yaw: float, rate: float) -> void:
	yaw = lerp_angle(yaw, facing_yaw + PI, clampf(rate, 0, 1))


func set_behind(facing_yaw: float) -> void:
	yaw = facing_yaw + PI
	pitch = -12.0


# 镜头在人的哪个方向 → 往哪走是"前"
func forward() -> Vector3:
	return Vector3(-sin(yaw), 0, -cos(yaw))


func right() -> Vector3:
	return Vector3(cos(yaw), 0, -sin(yaw))


func talk_shot(me: Node3D, other: Node3D, other_top: float, my_top: float, cut := false) -> void:
	var a := me.global_position
	var b := other.global_position
	var d := a - b
	d.y = 0
	if d.length() < 0.1:
		d = Vector3(0, 0, 1)
	d = d.normalized()
	var side := d.cross(Vector3.UP).normalized()
	var look := b + Vector3.UP * (other_top - 0.32)
	var head := a + Vector3.UP * (my_top - 0.15)
	# 先试右肩、再试左肩；被墙挡住就往回收，镜头不能跑到墙外面。
	# 对方的脸被讲台、电脑、别人挡住的话，换高一点从头顶看过去，再不行从侧面拍
	var tries := []
	for sd: float in [1.0, -1.0]:
		tries.append(a + d * 1.05 + side * 0.9 * sd + Vector3.UP * (my_top - 0.15))
	for sd: float in [1.0, -1.0]:
		tries.append(a + d * 1.15 + side * 0.7 * sd + Vector3.UP * (my_top + 0.45))
	for sd: float in [1.0, -1.0]:
		tries.append(a + d * 0.2 + side * 1.7 * sd + Vector3.UP * (my_top - 0.1))
	# 离得越远越好（被墙挡得少），但高一点的、侧面的只在肩后两个都看不到脸、或者被墙挤得太近时才用
	var cost: Array[float] = [0.0, 0.05, 0.5, 0.55, 0.8, 0.85]
	var skip := _rids([me, other])
	var best := Vector3.ZERO
	var best_score := -INF
	for i in tries.size():
		var got := _clip(head, tries[i])
		var score := head.distance_to(got) - cost[i] - (3.0 if not _seen(got, look, skip) else 0.0)
		if score > best_score + 0.15:
			best = got
			best_score = score
	_talk_xf = Transform3D(Basis.looking_at(look - best, Vector3.UP), best)
	_talk = true
	if cut:   # 直接切过去，不滑（滑的话会穿过人的头）
		cam.global_transform = _talk_xf
		cam.fov = 42.0
		_glide = 0.0


func _set_shot(pos: Vector3, look: Vector3, push: float, fov: float) -> void:
	_shot_a = Transform3D(Basis.looking_at(look - pos, Vector3.UP), pos)
	_shot_b = Transform3D(_shot_a.basis, pos + (look - pos).normalized() * push)
	_shot_fov = fov
	_shot_t = 0.0
	_shot = true


# 一个人的脸。facing：TA 朝哪（弧度）
func close_shot(who: Node3D, top: float, facing: float) -> void:
	var head := who.global_position + Vector3.UP * (top - 0.2)
	var f := Vector3(sin(facing), 0, cos(facing))
	var side := f.cross(Vector3.UP)
	var best := head
	var best_len := -INF
	var skip := _rids([who])
	for sd: float in [1.0, -1.0]:
		var got := _clip(head, head + f * 1.5 + side * 0.55 * sd + Vector3.UP * 0.05)
		# 这一侧有家具挡着（会钻进柜子里）就尽量换另一侧；两侧都有（天台栏杆）就照常拍
		var l := head.distance_to(got) - (1.0 if _clip(head, got, 4) != got else 0.0) - (2.0 if not _seen(got, head, skip) else 0.0)
		if l > best_len + 0.1:
			best = got
			best_len = l
	_set_shot(best, head - Vector3.UP * 0.16, 0.15, 40.0)


# 从一个人背后看向 TA 看的地方。up：镜头放低，往上看天
# aim：高处的一个点（楼上的窗）：从肩膀后面低低地往上对着它，人在画面下边
func back_shot(who: Node3D, top: float, facing: float, up := false, aim = null) -> void:
	var head := who.global_position + Vector3.UP * (top - 0.5 if up else top + 0.1)
	var f := Vector3(sin(facing), 0, cos(facing))
	var side := f.cross(Vector3.UP)
	var at: Vector3 = head + f * 8.0 + Vector3.UP * (1.1 if up else -0.5)
	if aim != null:
		at = aim
		head.y = who.global_position.y + top - 1.0
	_set_shot(_clip(head, head - f * 1.6 + side * 0.7), at, 0.4, 50.0)


# 两个人都在画面里，从侧面看。front：两人一起朝着的方向（并排坐着时从正面拍）；面对面就是零。
# 先试正侧面；地方窄（走廊）退不到那么远、或者有人挡着，就斜一点，从其中一个人身后斜着拍
# top_a、top_b：两个人头顶离地多高（一个坐着、一个站着时差半米多，要分开算，不然站着的人头会出画）
func two_shot(a: Node3D, b: Node3D, top_a: float, top_b: float, front := Vector3.ZERO) -> void:
	var mid := (a.global_position + b.global_position) / 2 + Vector3.UP * ((top_a + top_b) / 2 - 0.4)
	var d := b.global_position - a.global_position
	d.y = 0
	var dist := clampf(d.length() * 1.25, 2.2, 7.0)
	var side := d.normalized().cross(Vector3.UP) if d.length() > 0.1 else Vector3(0, 0, 1)
	if side.dot(front) < -0.5:
		side = -side
	var heads: Array[Vector3] = [a.global_position + Vector3.UP * (top_a - 0.25), b.global_position + Vector3.UP * (top_b - 0.25)]
	var skip := _rids([a, b])
	var best := mid
	var best_score := -INF
	var i := 0
	for turn: float in [0.0, 0.5, -0.5, 0.9, -0.9]:
		for dir: Vector3 in [side, -side]:
			var want := mid + dir.rotated(Vector3.UP, turn) * dist + Vector3.UP * 0.25
			var got := _clip(mid, want)
			# 中间隔着栏杆之类的东西（只挡人、不挡镜头的那层）：抬高一点，从上面看过去
			if _clip(mid + Vector3.DOWN * 0.1, got, 4, 0.0) != got:
				got += Vector3.UP * 0.6
			var score := mid.distance_to(got) / dist - i * 0.04
			if front.length() > 1.0 and dir.dot(front) > 0.3:
				score += 0.8   # 并排坐着：从正面拍
			if (heads[0] - got).angle_to(heads[1] - got) > FIT:
				score -= 2.0   # 两个人装不进一个画面
			for h in heads:
				if not _seen(got, h, skip):
					score -= 1.5
			if _in_someone(got, skip):
				score -= 3.0   # 镜头钻进了旁边别人的身体里
			if score > best_score + 0.05:
				best = got
				best_score = score
			i += 1
	_set_shot(best, (heads[0] + heads[1]) / 2 + Vector3.DOWN * 0.15, 0.25, 48.0)


# 整个地方：从离人最远的角落，高一点往下看
func wide_shot(center: Vector3, size: Vector2, wall_h: float, south := false) -> void:
	var look := center + Vector3.UP * 1.0
	var best := look
	for c: Vector2 in [Vector2(0.4, 0.4), Vector2(size.x - 0.4, 0.4), Vector2(0.4, size.y - 0.4), Vector2(size.x - 0.4, size.y - 0.4)]:
		if south and c.y < size.y / 2:
			continue
		var v := Vector3(c.x, 0, c.y) - Vector3(look.x, 0, look.z)
		v = v.limit_length(9.0)
		var got := _clip(look, Vector3(look.x + v.x, minf(wall_h - 0.4, 3.0), look.z + v.z), 1 | 4 | 16)   # 16：篮板、树冠这些（place_builder.gd 的 LAYER_SIGHT），镜头也不能钻进去
		if look.distance_to(got) > look.distance_to(best) + 0.1:
			best = got
	_set_shot(best, look, 0.8, 55.0)


func end_shot() -> void:
	if _shot:
		_shot = false
		_glide = 1.5


# margin：镜头后面也要留出这么多空，不然会贴进柜子、墙的表面里
func _clip(from: Vector3, to: Vector3, mask := 1, margin := 0.25) -> Vector3:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to + from.direction_to(to) * margin, mask)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return to
	return from + (hit.position - from).limit_length(from.distance_to(to)) * 0.85


# 从 from 看 to，中间有没有东西挡着。skip：不算的身体（被拍的人自己）
# 这个位置是不是在别人身上（射线从身体里面打出去碰不到这个身体，_seen 查不出来）
func _in_someone(at: Vector3, skip: Array) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var ball := SphereShape3D.new()
	ball.radius = 0.35
	q.shape = ball
	q.transform = Transform3D(Basis(), at)
	q.collision_mask = 2 | 8
	q.exclude = skip
	return not get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


func _seen(from: Vector3, to: Vector3, skip: Array) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to, SIGHT)
	q.exclude = skip
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


static func _rids(bodies: Array) -> Array[RID]:
	var out: Array[RID] = []
	for n in bodies:
		if n is CollisionObject3D:
			out.append(n.get_rid())
	return out


func end_talk() -> void:
	_talk = false


func is_talking() -> bool:
	return _talk


func snap() -> void:
	_shot = false
	_glide = 0.0
	if focus:
		global_position = focus.global_position + Vector3(0, HEIGHT, 0)
	_pivot.rotation = Vector3(deg_to_rad(pitch), yaw, 0)
	_arm.force_update_transform()
	cam.global_transform = _anchor.global_transform
	_talk = false


func _process(delta: float) -> void:
	if focus and is_instance_valid(focus):
		global_position = global_position.lerp(focus.global_position + Vector3(0, HEIGHT, 0), 1 - exp(-12 * delta))
	_pivot.rotation = Vector3(deg_to_rad(pitch), yaw, 0)
	if _shot:
		_shot_t = minf(_shot_t + delta / PUSH_SECS, 1.0)
		cam.global_transform = _shot_a.interpolate_with(_shot_b, smoothstep(0.0, 1.0, _shot_t))
		cam.fov = _shot_fov
		return
	_glide -= delta
	var want := _talk_xf if _talk else _anchor.global_transform
	var rate := 3.0 if _glide > 0 else (5.0 if _talk else 14.0)
	cam.global_transform = cam.global_transform.interpolate_with(want, 1 - exp(-rate * delta))
	# 说话时镜头拉近一点（视角变窄），脸看得清
	cam.fov = lerpf(cam.fov, 42.0 if _talk else 60.0, 1 - exp(-5 * delta))
