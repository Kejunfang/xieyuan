# 转头：坐着、写字、靠着的时候跟人说话，只转头（带一点上身），身子不动。
# 挂在角色的骨架下面，每帧动画放完以后，把胸、脖子、头绕竖直方向拧过去一点。
extends SkeletonModifier3D

const LIMIT := deg_to_rad(95.0)   # 最多拧多少（胸 + 脖子 + 头加起来）
const SHARE := [["chest", 0.2], ["neck", 0.3], ["head", 0.5]]

var body: Node3D           # 角色（person.gd）：按它的朝向算要拧多少
var target = null          # 看哪里（世界坐标 Vector3），null = 看正前方
var _yaw := 0.0
var _bones := []           # [[骨头编号, 占几成, 骨头名]]


func setup(skel: Skeleton3D, owner_body: Node3D) -> void:
	body = owner_body
	for pair in SHARE:
		var i := skel.find_bone(pair[0])
		if i >= 0:
			_bones.append([i, pair[1], pair[0]])


func _process_modification_with_delta(delta: float) -> void:
	var skel := get_skeleton()
	if skel == null or _bones.is_empty():
		return
	var goal := 0.0
	if target != null:
		var d: Vector3 = target - body.global_position
		if Vector2(d.x, d.z).length() > 0.05:
			goal = clampf(angle_difference(body.global_rotation.y, atan2(d.x, d.z)), -LIMIT, LIMIT)
	_yaw = lerpf(_yaw, goal, 1.0 - exp(-delta * 7.0))
	if absf(_yaw) < 0.001:
		return
	# 骨架自己可能转过、缩放过：把世界的"竖直向上"换算到骨架里
	var up := (skel.global_basis.inverse() * Vector3.UP).normalized()
	for b in _bones:
		if b[2] == "chest" and body.pose == "write":
			continue   # 手按在黑板上写字：胸口一拧，手就离开黑板（或者插进去），只转脖子和头
		var pose := skel.get_bone_global_pose(b[0])
		pose.basis = Basis(up, _yaw * b[1]) * pose.basis
		skel.set_bone_global_pose(b[0], pose)
