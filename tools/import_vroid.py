# 把 VRoid Studio 捏的角色（.vrm）变成游戏用的模型，导出到 game/assets/characters/<id>.glb。
#
# 用法（在项目根目录）：
#   1. VRoid Studio 里导出 VRM，存成 tools/vroid/<id>.vrm（id 见 make_characters.py 的 CAST，如 xiaoman）
#   2. blender -b --factory-startup -P tools/import_vroid.py -- xiaoman zhouye
#   便服：VRoid 里换好衣服另存成 tools/vroid/<id>_casual.vrm，再 -- xiaoman_casual
#
# 做的事：按设定的身高缩放；骨头改成游戏里的名字；手臂放成 A 字、手指自然弯曲；
# 头发减面；贴图缩小并合并；表情并成十几个（见 EXPR）；动画直接用 make_characters.py 里的。
import bpy
import bmesh
import json
import math
import os
import shutil
import struct
import sys
import tempfile
from mathutils import Matrix, Quaternion, Vector
import numpy as np

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_characters as mc

SRC = os.path.join(mc.ROOT, "tools", "vroid")

# 每个角色的调整。hair：头发染成这个颜色（不写 = 保留原色）；tint：某个材质（名字里含这几个字）染色；
# vest：「制服背心」那几款上衣，只染背心，白衬衫不动；skirt：裙子拉长到几倍（穿裤子的不写）；idle：站姿（不写 = 用 CAST 里的）；
# skin：肤色乘上这个颜色；build：壮几倍；props：头上的小东西和颜色；hair_tris：头发最多几个面
LOOK = {
    "xiaoman": dict(hair="#6a4a3c", eye="#8a5434", vest="#34374f", skirt=1.3),
    "zhouye": dict(hair="#4a372b", eye="#6b4a30", vest="#34374f", tint={"Accessory": "#4f9a5b", "Bottoms": "#2c3044"}, idle="relaxed"),
    "me": dict(hair="#23202b", hair_tris=14000, eye="#3c4a78", vest="#34374f", tint={"Accessory": "#4d7cc1", "Bottoms": "#2c3044"}),
    "tingyu": dict(hair="#1b1d28", eye="#4a4468", vest="#34374f", skirt=1.3, tint={"Accessory_Tie": "#9a8cc9"}),
    "suwan": dict(hair="#7a3c2c", eye="#2f7a74", vest="#34374f", skirt=1.3, tint={"Accessory_Tie": "#4cb5b0"},
                  props={"beret": "#3f8f8b", "pencil": "#e8b23c"}),
    "dazhuang": dict(hair="#1d1b1d", eye="#4a3226", vest="#34374f", skin="#f3d9c4", build=1.12,
                     tint={"Accessory": "#e0883a", "Bottoms": "#2c3044"}),
    "student_f": dict(hair="#3a2c26", eye="#6b4f3a", vest="#34374f", skirt=1.3, tint={"Accessory_Tie": "#9a4456"}),
    "student_m": dict(hair="#2c2622", eye="#54402f", vest="#34374f", tint={"Accessory": "#9a4456", "Bottoms": "#2c3044"}),
    # 大壮的奶奶（tools/vroid/grandma.vroid）：白色短发、脸上画了皱纹、盘扣外套、灰裤子。
    # 外套原来是红的，和大壮的红 T 恤挨着坐分不清，染成酱紫（CLOTH_01 是外套，CLOTH_02 是黑袖口，不染）
    "grandma": dict(hair="#dcd8d0", eye="#4a3a2c", skin="#f2dccb", tint={"Tops_01_CLOTH_01": "#6a4664"}),
}
HAIR_TRIS = 8000
SKIRT = "_skirt"    # 临时的顶点组，记住哪些点是裙子
SHORTS_UV = (.004, .996)   # 皮肤贴图左上角，merge_materials 会把那里涂成深色

# VRoid 的骨头 → 游戏里的骨头。没列出来的（手指、头发、裙子的小骨头）权重并到最近的上级
BONE_MAP = {"J_Bip_C_Hips": "hips", "J_Bip_C_Spine": "spine", "J_Bip_C_UpperChest": "chest",
            "J_Bip_C_Neck": "neck", "J_Bip_C_Head": "head"}
for _s in "LR":
    BONE_MAP.update({"J_Bip_%s_%s" % (_s, a): "%s_%s" % (b, _s) for a, b in (
        ("Shoulder", "shoulder"), ("UpperArm", "upper_arm"), ("LowerArm", "forearm"), ("Hand", "hand"),
        ("UpperLeg", "thigh"), ("LowerLeg", "shin"), ("Foot", "foot"), ("ToeBase", "toe"))})

# 表情怎么用 VRoid 自带的表情拼（BRW 眉 / EYE 眼 / MTH 嘴）。眨眼和说话会叠在别的表情上面（person.gd）
EXPR = {
    "blink": {"EYE_Close": 1},
    "smile": {"BRW_Fun": .6, "EYE_Fun": .75, "MTH_Fun": .75},
    "surprised": {"BRW_Surprised": .8, "EYE_Surprised": .7, "MTH_O": .35},
    "doubt": {"BRW_Angry": .25, "BRW_Sorrow": .25, "EYE_Angry": .15, "MTH_Down": .4},
    "nervous": {"BRW_Sorrow": .9, "EYE_Sorrow": .4, "MTH_I": .25},
    "silent": {"BRW_Sorrow": .45, "EYE_Close": .3, "MTH_Down": .25},
    "angry": {"BRW_Angry": .8, "EYE_Angry": .7, "MTH_Angry": .55},
    "shy": {"BRW_Sorrow": .7, "EYE_Close": .3, "MTH_Up": .6},
    "sigh": {"BRW_Sorrow": .6, "EYE_Close": .55, "MTH_U": .2},
    "bright": {"BRW_Joy": .6, "EYE_Surprised": .25, "MTH_Joy": .65},
    "soft": {"BRW_Fun": .3, "EYE_Fun": .35, "MTH_Up": .8},
    "sad": {"BRW_Sorrow": .8, "EYE_Sorrow": .5, "EYE_Close": .12, "MTH_Down": .4},
    "firm": {"BRW_Angry": .3, "EYE_Angry": .2, "MTH_Neutral": .5},
    "talk": {"MTH_A": .45},
}
# 材质名里的字 → 归到哪一类。画的先后：嘴、眼白、虹膜、高光、睫毛、眼线、眉毛
EYE_ORDER = ["FaceMouth", "EyeWhite", "EyeIris", "EyeHighlight", "FaceEyeline", "FaceEyelash", "FaceBrow"]


def kind_of(name):
    if "EyeExtra" in name:
        return None   # 特效眼睛（爱心眼之类），不用
    if any(k in name for k in EYE_ORDER):
        return "eyes"
    if "_Face_" in name:
        return "face"
    if "Body" in name:
        return "skin"
    if "HAIR" in name.upper():
        return "hair"
    return "cloth"


def base_image(m):
    """材质的底色贴图"""
    bsdf = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    todo = [bsdf.inputs["Base Color"]] if bsdf else []
    if bsdf is None:   # 不受光的材质
        todo = [i for n in m.node_tree.nodes if n.type in ("EMISSION", "MIX_SHADER") for i in n.inputs]
    seen = set()
    while todo:
        for link in todo.pop(0).links:
            n = link.from_node
            if n.type == "TEX_IMAGE":
                return n.image
            if n not in seen:
                seen.add(n)
                todo.extend(n.inputs)
    return None


def pixels(img, w, h):
    c = img.copy()
    c.scale(w, h)
    a = np.empty(w * h * 4, dtype=np.float32)
    c.pixels.foreach_get(a)
    bpy.data.images.remove(c)
    return a.reshape(h, w, 4)


def recolor(a, color, gain=1.0):
    """按明暗重新上色：保留画好的发丝、褶皱，只换颜色"""
    lum = a[..., :3] @ np.array([.3, .59, .11], dtype=np.float32)
    mask = a[..., 3] > .5
    ref = np.percentile(lum[mask], 70) if mask.any() else 1.0
    k = np.clip(lum / max(ref, .02), 0, 1.7)[..., None]
    c = np.array(mc.hexc(color), dtype=np.float32) * gain
    a[..., :3] = np.clip(np.where(k <= 1, c * (.35 + .65 * k), c + (1 - c) * (k - 1) * .45), 0, 1)
    return a


def dye_vest(a, color):
    """背心画在贴图下面 63%，比衬衫蓝得多：按饱和度挑出来染"""
    top, low = a[..., :3].max(-1), a[..., :3].min(-1)
    m = np.clip(((top - low) / np.maximum(top, .01) - .12) / .04, 0, 1)
    m[int(a.shape[0] * .635):] = 0
    b = a.copy()
    lum = b[..., :3].mean(-1)
    ref = np.median(lum[m > .9])
    b[..., :3] = np.clip((lum / ref) ** 2.5 * .5, 0, 1)[..., None]   # 浅色布料的褶皱很淡，染深以后要加重才看得见
    b = recolor(b, color)
    a[..., :3] += (b[..., :3] - a[..., :3]) * m[..., None]
    return a


def save_image(name, a, alpha, tmp):
    h, w = a.shape[:2]
    if not alpha:
        a = a.copy()
        a[..., 3] = 1
    img = bpy.data.images.new(name, w, h, alpha=True)
    img.pixels.foreach_set(a.astype(np.float32).ravel())
    img.filepath_raw = os.path.join(tmp, name + ".png")
    img.file_format = "PNG"
    img.save()
    return img


def widen(body, rig, k):
    """壮一圈：躯干和四肢离骨头的距离放大 k 倍。手、脚、脖子、头不动"""
    part = {"hips": 1, "spine": 1, "chest": .8}
    part.update({"%s_%s" % (b, s): 1 for b in ("upper_arm", "forearm", "thigh", "shin") for s in "LR"})
    axes = {n: (rig.data.bones[n].head_local.copy(), (rig.data.bones[n].tail_local - rig.data.bones[n].head_local).normalized()) for n in part}
    names = {g.index: g.name for g in body.vertex_groups}
    for v in body.data.vertices:
        move = Vector()
        for g in v.groups:
            n = names[g.group]
            if n in part:
                o, d = axes[n]
                r = v.co - o
                move += (r - d * r.dot(d)) * g.weight * part[n] * (k - 1)
        v.co += move


def add_head_props(cid, props, rig, hair):
    """头上的小东西：贝雷帽、插在头发里的铅笔。位置按头发的大小算"""
    top = max(v.co.z for v in hair.data.vertices)
    crown = [v.co for v in hair.data.vertices if v.co.z > top - .09]
    half = max(abs(c.x) for c in crown)
    cy = (max(c.y for c in crown) + min(c.y for c in crown)) / 2
    bm = bmesh.new()
    mats = []
    for name, color in props.items():
        if name == "beret":
            mats.append(mc.mat(cid + "_accent2", color, {}))
            tilt = Matrix.Rotation(math.radians(14), 3, "Y") @ Matrix.Rotation(math.radians(-6), 3, "X")
            at = Vector((half * .12, cy + .008, top - .034))
            new = bmesh.ops.create_uvsphere(bm, u_segments=28, v_segments=12, radius=1)["verts"]
            for v in new:
                z = v.co.z * (.05 if v.co.z > 0 else .03)
                v.co = tilt @ Vector((v.co.x * half * 1.08, v.co.y * half * 1.08, z)) + at
            stalk = bmesh.ops.create_cone(bm, cap_ends=True, segments=8, radius1=.004, radius2=.003, depth=.018)["verts"]
            for v in stalk:
                v.co = tilt @ (v.co + Vector((0, 0, .056))) + at
            new += stalk
        else:
            mats.append(mc.mat(cid + "_button", color, {}))
            new = bmesh.ops.create_cone(bm, cap_ends=True, segments=6, radius1=.0042, radius2=.0042, depth=.15)["verts"]
            tip = bmesh.ops.create_cone(bm, cap_ends=True, segments=6, radius1=.0042, radius2=.0006, depth=.014)["verts"]
            for v in tip:
                v.co.z += .082
            new += tip
            side = max(abs(v.co.x) for v in hair.data.vertices if abs(v.co.z - (top - .1)) < .01)
            turn = Vector((0, 0, 1)).rotation_difference(Vector((.12, -.8, -.42)).normalized())
            for v in new:
                v.co = turn @ v.co + Vector((side * .97, cy - .01, top - .1))
        for f in {f for v in new for f in v.link_faces}:
            f.material_index = len(mats) - 1
            f.smooth = name == "beret"
    me = bpy.data.meshes.new(cid + "_props")
    bm.to_mesh(me)
    bm.free()
    for m in mats:
        me.materials.append(m)
    me.uv_layers.new(name=hair.data.uv_layers.active.name)
    ob = bpy.data.objects.new(cid + "_props", me)
    bpy.context.collection.objects.link(ob)
    ob.vertex_groups.new(name="head").add(range(len(me.vertices)), 1, "REPLACE")
    return ob


def make_mat(name, img, alpha=False):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = .8
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = img
    nt.links.new(t.outputs["Color"], bsdf.inputs["Base Color"])
    if alpha:
        nt.links.new(t.outputs["Alpha"], bsdf.inputs["Alpha"])
    return m


def select(*obs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in obs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]


def repose(rig, meshes):
    """T 字 → A 字（和 make_characters.py 的绑定姿势一样），手指自然弯一点，然后当成新的静止姿势"""
    select(rig)
    bpy.ops.object.mode_set(mode="POSE")
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"

    def turn(name, axis, deg):
        pb = rig.pose.bones.get(name)
        if pb:
            m = pb.bone.matrix_local.to_3x3()
            pb.rotation_quaternion = Quaternion((m.inverted() @ Vector(axis)).normalized(), math.radians(deg))
    for s, g in (("L", 1), ("R", -1)):
        x = rig.data.bones["J_Bip_%s_UpperArm" % s].head_local.x
        g = 1 if x > 0 else -1
        turn("J_Bip_%s_UpperArm" % s, (0, 1, 0), 50 * g)
        for i, f in enumerate(("Index", "Middle", "Ring", "Little")):
            for j, d in ((1, 14 + 5 * i), (2, 22 + 3 * i), (3, 14)):
                turn("J_Bip_%s_%s%d" % (s, f, j), (0, 1, 0), d * g)
        turn("J_Bip_%s_Thumb1" % s, (0, 0, 1), 24 * g)
    bpy.ops.object.mode_set(mode="OBJECT")
    for ob in meshes:
        if ob.data.shape_keys:
            continue   # 脸只跟着头，头没动
        select(ob)
        for md in list(ob.modifiers):
            if md.type == "ARMATURE":
                bpy.ops.object.modifier_apply(modifier=md.name)
    select(rig)
    bpy.ops.object.mode_set(mode="POSE")
    bpy.ops.pose.armature_apply(selected=False)
    bpy.ops.object.mode_set(mode="OBJECT")


def merge_weights(rig, meshes):
    """只留 BONE_MAP 里的骨头，其余的权重并到上级；骨头的尾巴重新接好（动画靠它判断方向）"""
    target = {}
    for b in rig.data.bones:
        p = b
        while p and p.name not in BONE_MAP:
            p = p.parent
        target[b.name] = BONE_MAP[p.name] if p else "hips"
    target["J_Bip_C_Chest"] = "spine"
    for ob in meshes:
        names = {g.index: target.get(g.name) for g in ob.vertex_groups}
        acc = []
        for v in ob.data.vertices:
            d = {}
            for g in v.groups:
                n = names[g.group]
                if n and g.weight > 0:
                    d[n] = d.get(n, 0) + g.weight
            acc.append(d)
        ob.vertex_groups.clear()
        gs = {}
        for i, d in enumerate(acc):
            t = sum(d.values()) or 1
            for n, w in d.items():
                if n not in gs:
                    gs[n] = ob.vertex_groups.new(name=n)
                gs[n].add([i], w / t, "REPLACE")
    select(rig)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = rig.data.edit_bones
    tops = max((b.tail.z for b in eb if "Head" in b.name or "Hair" in b.name), default=0)
    tips = {s: eb["J_Bip_%s_Middle3" % s].head.copy() for s in "LR"}
    eb["J_Bip_C_UpperChest"].parent = eb["J_Bip_C_Spine"]
    for b in list(eb):
        if b.name not in BONE_MAP:
            eb.remove(b)
    for a, b in BONE_MAP.items():
        eb[a].name = b
    for b in eb:
        b.use_connect = False
    chain = {"hips": "spine", "spine": "chest", "chest": "neck", "neck": "head"}
    for s in "LR":
        chain.update({"shoulder_" + s: "upper_arm_" + s, "upper_arm_" + s: "forearm_" + s, "forearm_" + s: "hand_" + s,
                      "thigh_" + s: "shin_" + s, "shin_" + s: "foot_" + s, "foot_" + s: "toe_" + s})
        eb["hand_" + s].tail = tips[s]
        eb["toe_" + s].tail = eb["toe_" + s].head + Vector((0, -.06, 0))
    for a, b in chain.items():
        eb[a].tail = eb[b].head
    eb["head"].tail = eb["head"].head + Vector((0, 0, .2))
    for b in eb:
        b.roll = 0
    bpy.ops.object.mode_set(mode="OBJECT")


def soften_skirt(body, rig, longer):
    """裙子跟着两条腿走：越往下越跟腿，中间平滑过渡，走路和坐下时不穿模"""
    hip = rig.data.bones["thigh_L"].head_local.z
    knee = rig.data.bones["shin_L"].head_local.z
    half = abs(rig.data.bones["thigh_L"].head_local.x)
    idx = {i for i, s in enumerate(body.material_slots) if s.material and "Bottoms" in s.material.name}
    vs = {v for p in body.data.polygons if p.material_index in idx for v in p.vertices}
    body.vertex_groups.new(name=SKIRT)
    for vi in vs:
        co = body.data.vertices[vi].co
        if co.z < hip:
            co.z = hip - (hip - co.z) * longer
        down = max(0.0, min(1.0, (hip + .03 - co.z) / (hip - knee) * 1.9))
        side = max(0.0, min(1.0, .5 + co.x / (half * 3.2)))
        for g in body.vertex_groups:
            if g.name != SKIRT:
                g.remove([vi])
        body.vertex_groups[SKIRT].add([vi], 1, "REPLACE")
        for n, w in (("hips", 1 - down), ("thigh_L", down * side), ("thigh_R", down * (1 - side))):
            if w > 0:
                body.vertex_groups[n].add([vi], w, "REPLACE")


def seated_skirt(body, rig):
    """坐下时裙子的样子：沿着大腿往前铺，上面盖住两条腿，下面压在椅面上。做成一个叫 sit 的变形，坐下时由 person.gd 打开。
    要的是"骨头转完以后"的位置，所以每个点都按它的权重反推回站着时的位置"""
    B = rig.data.bones
    q = {}
    loc = mc.sit_pose(rig, "sit", q, 0, 0)
    skin = {}
    for n in ("hips", "thigh_L", "thigh_R"):
        at, D = mc.turned(rig, q, loc, n)
        m = B[n].matrix_local.to_quaternion()
        D = D @ m @ q.get(n, Quaternion()) @ m.inverted()
        skin[n] = Matrix.Translation(at) @ D.to_matrix().to_4x4() @ Matrix.Translation(-B[n].head_local)
    names = {g.index: g.name for g in body.vertex_groups}
    gi = body.vertex_groups[SKIRT].index
    vs = [v for v in body.data.vertices if any(g.group == gi for g in v.groups)]
    joint = B["thigh_L"].head_local.z
    R = .07                        # 从腰往下，拐到大腿方向的弯有多大
    start = joint + R
    cy = sum(v.co.y for v in vs) / len(vs)
    hem = start - min(v.co.z for v in vs)
    # 每一圈多宽多厚
    wide, deep = [.01] * 13, [.01] * 13
    for v in vs:
        i = min(12, max(0, int((start - v.co.z) / hem * 12)))
        wide[i], deep[i] = max(wide[i], abs(v.co.x)), max(deep[i], abs(v.co.y - cy))
    reach = B["thigh_L"].length * .9     # 铺到快到膝盖
    body.shape_key_add(name="Basis")
    key = body.shape_key_add(name="sit", from_mix=False)
    for v in vs:
        t = (start - v.co.z) / hem
        if t <= 0:
            continue
        i = min(12, int(t * 12))
        c, s = v.co.x / wide[i], -(v.co.y - cy) / deep[i]       # s > 0 是前面，坐下后在上面
        r = min(1, math.hypot(c, s))
        n = max(1e-4, (abs(c) ** 4 + abs(s) ** 4) ** .25)
        half = .172 - .022 * t
        x = c / n * r * half
        h = s / n * r * (.074 if s > 0 else .058)
        d = t * (reach + R * .57)                             # 沿着弯走了多远
        turn = min(1, d / (R * math.pi / 2))
        a = turn * math.pi / 2
        # 弯的中心在前上方；过了弯就笔直往前
        y0 = v.co.y * (1 - turn) + turn * (cy - R + R * math.cos(a)) - h * math.cos(a) * turn
        z0 = start - R * math.sin(a) + h * math.sin(a)
        y0 -= max(0, d - R * math.pi / 2)
        goal = Vector((x * turn + v.co.x * (1 - turn), y0, z0)) + loc
        m = Matrix.Diagonal((0, 0, 0, 0))
        for g in v.groups:
            if names[g.group] in skin:
                m = m + skin[names[g.group]] * g.weight
        key.data[v.index].co = m.inverted() @ goal
    body.vertex_groups.remove(body.vertex_groups[SKIRT])


def shape_names(path):
    """表情的名字写在 primitive 的 extras 里，Blender 不会读，自己从文件里拿"""
    with open(path, "rb") as f:
        d = f.read()
    j = json.loads(d[20:20 + struct.unpack("<I", d[12:16])[0]])
    for me in j["meshes"]:
        for p in me["primitives"]:
            names = p.get("extras", {}).get("targetNames") or me.get("extras", {}).get("targetNames")
            if names:
                return names
    return []


def add_shorts(body, rig):
    """VRoid 的身体贴图上画着内衣。腰胯到大腿根这一圈改成深色安全裤：UV 全指到贴图里涂黑的地方"""
    hip = rig.data.bones["thigh_L"].head_local.z
    knee = rig.data.bones["shin_L"].head_local.z
    slot = next(i for i, s in enumerate(body.material_slots) if kind_of(s.material.name) == "skin")
    verts = body.data.vertices
    uv = body.data.uv_layers.active.data
    n = 0
    for p in body.data.polygons:
        z = sum(verts[v].co.z for v in p.vertices) / len(p.vertices)
        x = sum(abs(verts[v].co.x) for v in p.vertices) / len(p.vertices)
        if p.material_index == slot and hip - (hip - knee) * .28 < z < hip + .2 and x < .2:
            for i in p.loop_indices:
                uv[i].uv = SHORTS_UV
            n += 1
    print("  安全裤：%d 个面" % n)


def bake_expressions(face, names):
    """把几十个 VRoid 表情拼成 EXPR 里的这些"""
    kb = face.data.shape_keys.key_blocks
    for k, nm in zip(kb[1:], names):
        k.name = nm
    n = len(face.data.vertices)
    base = np.empty(n * 3, dtype=np.float32)
    kb[0].data.foreach_get("co", base)

    def delta(suffix):
        k = next((k for k in kb if k.name.lower().endswith("fcl_" + suffix.lower())), None)
        if k is None:
            print("  没有表情", suffix)
            return 0
        a = np.empty(n * 3, dtype=np.float32)
        k.data.foreach_get("co", a)
        return a - base
    out = {e: base + sum(delta(s) * w for s, w in mix.items()) for e, mix in EXPR.items()}
    face.shape_key_clear()
    face.shape_key_add(name="Basis")
    for e, co in out.items():
        k = face.shape_key_add(name=e, from_mix=False)
        k.data.foreach_set("co", co)


def merge_materials(cid, obs, look, tmp):
    """十几个材质合成五个：脸、皮肤、头发、衣服、眼睛眉毛嘴"""
    mats = []
    for ob in obs:
        for s in ob.material_slots:
            if s.material and s.material not in mats:
                mats.append(s.material)
    groups = {}
    for m in mats:
        k = kind_of(m.name)
        if k:
            groups.setdefault(k, []).append(m)
    groups["eyes"].sort(key=lambda m: next(i for i, k in enumerate(EYE_ORDER) if k in m.name))
    place = {}   # 材质 → (类别, 先后, 左下角 u, v, 宽, 高)
    new = {}
    for k, ms in groups.items():
        grid = 1 if len(ms) == 1 else (2 if len(ms) <= 4 else 3)
        cell = {"face": 512, "skin": 512, "hair": 512, "cloth": 1024 if grid == 1 else 512, "eyes": 256}[k]
        sheet = np.zeros((cell * grid, cell * grid, 4), dtype=np.float32)
        for i, m in enumerate(ms):
            img = base_image(m)
            a = pixels(img, cell, cell) if img else np.ones((cell, cell, 4), dtype=np.float32)
            if k == "hair" and look.get("hair"):
                a = recolor(a, look["hair"])
            if "EyeIris" in m.name and look.get("eye"):
                a = recolor(a, look["eye"], 1.25)
            if "FaceBrow" in m.name and look.get("hair"):
                a[..., :3] = np.array(mc.hexc(look["hair"])) * .6
            for key, c in look.get("tint", {}).items():
                if key in m.name:
                    a = recolor(a, c)
            if "Tops" in m.name and look.get("vest"):
                a = dye_vest(a, look["vest"])
            if k in ("skin", "face") and look.get("skin"):
                a[..., :3] *= np.array(mc.hexc(look["skin"]), dtype=np.float32)
            if k == "skin":
                a[-12:, :12] = (*mc.hexc("#23283a"), 1)
            gx, gy = i % grid, i // grid
            sheet[gy * cell:(gy + 1) * cell, gx * cell:(gx + 1) * cell] = a
            place[m.name] = (k, i, gx / grid, gy / grid, 1 / grid)
        img = save_image("%s_%s" % (cid, k), sheet, k in ("eyes", "hair", "cloth"), tmp)
        new[k] = make_mat("%s_%s" % (cid, k), img, k in ("eyes", "hair", "cloth"))
    for ob in obs:
        me = ob.data
        uv = me.uv_layers.active.data
        old = [s.material.name if s.material else "" for s in ob.material_slots]
        bad = 0
        info = []
        for p in me.polygons:
            pl = place.get(old[p.material_index])
            info.append(pl)
            if pl is None:
                continue
            us = [uv[i].uv.copy() for i in p.loop_indices]
            # 平铺出去的 UV 挪回 0～1
            ox, oy = math.floor(min(u.x for u in us) + 1e-4), math.floor(min(u.y for u in us) + 1e-4)
            for i, u in zip(p.loop_indices, us):
                x, y = u.x - ox, u.y - oy
                bad += x > 1.01 or y > 1.01
                e = .002
                uv[i].uv = (pl[2] + min(max(x, e), 1 - e) * pl[4], pl[3] + min(max(y, e), 1 - e) * pl[4])
        if bad:
            print("  %s 有 %d 个 UV 跨出贴图" % (ob.name, bad))
        kinds = list(new)
        me.materials.clear()
        for k in kinds:
            me.materials.append(new[k])
        for p, pl in zip(me.polygons, info):
            p.material_index = kinds.index(pl[0]) if pl else 0
        bm = bmesh.new()
        bm.from_mesh(me)
        bm.faces.ensure_lookup_table()
        tag = bm.faces.layers.int.new("order")
        for f in bm.faces:
            f[tag] = info[f.index][1] if info[f.index] else -1
        # 先删再排序：排完序以后，之前拿到的面就对不上号了
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f[tag] < 0], context="FACES")
        bm.faces.sort(key=lambda f: f[tag])
        bm.faces.layers.int.remove(tag)
        bm.to_mesh(me)
        bm.free()


def decimate(ob, limit):
    tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
    if tris <= limit:
        return
    select(ob)
    md = ob.modifiers.new("dec", "DECIMATE")
    md.ratio = limit / tris
    bpy.ops.object.modifier_move_to_index(modifier=md.name, index=0)
    bpy.ops.object.modifier_apply(modifier=md.name)


def look_for(cid):
    """返回 (CAST 里的角色名, 调整)。便服 xiaoman_casual 沿用 xiaoman 的发色、眼睛，校服才有的（背心、裙子、领带颜色）不用"""
    if cid.endswith("_casual"):
        base = cid[:-len("_casual")]
        return base, {k: v for k, v in LOOK.get(base, {}).items() if k not in ("vest", "skirt", "tint")}
    return cid, LOOK.get(cid, {})


def convert(cid):
    base, look = look_for(cid)
    spec = mc.CAST[base]
    tmp = tempfile.mkdtemp()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    glb = os.path.join(tmp, cid + ".glb")
    shutil.copy(os.path.join(SRC, cid + ".vrm"), glb)
    bpy.ops.import_scene.gltf(filepath=glb)
    rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    meshes = [o for o in bpy.data.objects if o.type == "MESH" and any(m.type == "ARMATURE" for m in o.modifiers)]
    for o in list(bpy.data.objects):
        if o is not rig and o not in meshes:
            bpy.data.objects.remove(o)
    for o in meshes:
        mw = o.matrix_world.copy()
        o.parent = None
        o.matrix_world = mw
    top = max((o.matrix_world @ v.co).z for o in meshes for v in o.data.vertices)
    # 脚尖朝哪边，就是脸朝哪边。游戏里要朝 -Y
    b = rig.data.bones["J_Bip_L_ToeBase"].head_local - rig.data.bones["J_Bip_L_Foot"].head_local
    flip = (rig.matrix_world.to_3x3() @ b).y > 0
    k = spec["h"] / top
    M = Matrix.Scale(k, 4) @ Matrix.Rotation(math.pi if flip else 0, 4, "Z")
    for o in [rig] + meshes:
        o.matrix_world = M @ o.matrix_world
    select(*([rig] + meshes))
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    repose(rig, meshes)
    merge_weights(rig, meshes)
    face = next(o for o in meshes if o.data.shape_keys)
    body = next(o for o in meshes if "Body" in o.name)
    if "skirt" in look:
        soften_skirt(body, rig, look["skirt"])
    add_shorts(body, rig)
    if "build" in look:
        widen(body, rig, look["build"])
    props = []
    for o in meshes:
        if o not in (face, body):
            if "props" in look:
                props.append(add_head_props(cid, look["props"], rig, o))
            decimate(o, look.get("hair_tris", HAIR_TRIS))
    bake_expressions(face, shape_names(glb))
    merge_materials(cid, meshes, look, tmp)
    # 身体和头发合成一个网格；脸带表情，单独一个
    rest = [body] + [o for o in meshes if o not in (face, body)] + props
    select(*rest)
    bpy.ops.object.join()
    for o in (body, face):
        for md in list(o.modifiers):
            o.modifiers.remove(md)
        o.parent = rig
        o.modifiers.new("Armature", "ARMATURE").object = rig
        o.data.materials.update()
        select(o)
        bpy.ops.object.material_slot_remove_unused()
    if "skirt" in look:
        seated_skirt(body, rig)
    body.name, face.name = cid + "_mesh", cid + "_head"
    rig.name = cid
    rig.animation_data_clear()
    for a in list(bpy.data.actions):
        bpy.data.actions.remove(a)
    mc.make_actions(rig, look.get("idle", spec["idle"]))
    path = os.path.join(mc.OUT, cid + ".glb")
    select(rig, body, face)
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", use_selection=True, export_animations=True,
        export_animation_mode="ACTIONS", export_apply=False, export_yup=True, export_skins=True,
        export_force_sampling=True, export_image_format="WEBP", export_image_quality=88,
        export_morph=True, export_morph_normal=False, export_morph_animation=False,
    )
    shutil.rmtree(tmp)
    tris = sum(len(p.vertices) - 2 for o in (body, face) for p in o.data.polygons)
    print("角色 %s：%d 三角面，%.1f MB → %s" % (cid, tris, os.path.getsize(path) / 1e6, path))


if __name__ == "__main__":
    for c in sys.argv[sys.argv.index("--") + 1:]:
        convert(c)
