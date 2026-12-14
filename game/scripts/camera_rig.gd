# 第三人称镜头：在人身后、比肩膀高一点，弹簧臂碰到墙会自动拉近，不穿墙。
# focus：镜头跟着谁。转折点之前永远是玩家角色（剧本里 > 镜头 某人 才会换）。
# 说话时切成"从玩家角色肩后看向对方"的过肩镜头，玩家角色一直在画面里。
extends Node3D

const HEIGHT := 1.42
const LENGTH := 3.3
const PITCH_MIN := -50.0
const PITCH_MAX := 10.0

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


func talk_shot(me: Node3D, other: Node3D, other_height := 1.6) -> void:
	var a := me.global_position
	var b := other.global_position
	var d := a - b
	d.y = 0
	if d.length() < 0.1:
		d = Vector3(0, 0, 1)
	d = d.normalized()
	var side := d.cross(Vector3.UP).normalized()
	var look := b + Vector3.UP * (other_height - 0.32)
	var head := a + Vector3.UP * 1.55
	# 先试右肩、再试左肩；被墙挡住就往回收，镜头不能跑到墙外面
	var best := Vector3.ZERO
	var best_len := -1.0
	for sd: float in [1.0, -1.0]:
		var want: Vector3 = a + d * 1.05 + side * 0.9 * sd + Vector3.UP * 1.55
		var got := _clip(head, want)
		var l := head.distance_to(got)
		if l > best_len + 0.15:
			best = got
			best_len = l
	_talk_xf = Transform3D(Basis.looking_at(look - best, Vector3.UP), best)
	_talk = true


func _clip(from: Vector3, to: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return to
	return from + (hit.position - from) * 0.85


func end_talk() -> void:
	_talk = false


func is_talking() -> bool:
	return _talk


func snap() -> void:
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
	var want := _talk_xf if _talk else _anchor.global_transform
	cam.global_transform = cam.global_transform.interpolate_with(want, 1 - exp(-(5.0 if _talk else 14.0) * delta))
	# 说话时镜头拉近一点（视角变窄），脸看得清
	cam.fov = lerpf(cam.fov, 42.0 if _talk else 60.0, 1 - exp(-5 * delta))
