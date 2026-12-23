# 旧的角色模型（脚本生成），现在只有骨骼动作还在用：tools/import_vroid.py 从这里拿身高（CAST）和动作（pose_frame）。
#
# 直接运行会用旧模型盖掉 game/assets/characters/ 里 VRoid 做的角色，所以要写上 --old-models 才会真的生成：
#   blender -b --factory-startup -P tools/make_characters.py -- --old-models me xiaoman
#
# 风格：参考女神异闻录系列的做法（接近正常的身材比例、明暗两色的卡通渲染、成束的头发、
# 细描边），但长相、发型、校服都是自己设计的。所有尺寸单位是米，Blender 里 Z 朝上，角色面朝 -Y。
import bpy
import bmesh
import math
import os
import sys
import random
from mathutils import Vector, Matrix, Quaternion
from mathutils.bvhtree import BVHTree
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "game", "assets", "characters")


def hexc(s):
    s = s.lstrip("#")
    return tuple(int(s[i:i + 2], 16) / 255 for i in (0, 2, 4))


# ---------------------------------------------------------------- 角色设定
NAVY = "#232a45"       # 校服外套：深藏青
SHIRT = "#f2f1ee"
GREY = "#5b5d6b"       # 男生长裤
SKIRT = "#3d4566"      # 女生百褶裙：藏青灰格的底色
LOAFER = "#4a2f24"
SOCK = "#1e2133"

CAST = {
    # sex 男 m / 女 f；h 身高；build 体格；idle 站姿
    "me": dict(sex="m", h=1.74, build=1.0, hair="neat", hair_c="#1d1a24", eye="#3c4a78", accent="#4d7cc1",
               outfit="blazer", idle="relaxed", skin="#f6d8c4"),
    "xiaoman": dict(sex="f", h=1.61, build=1.0, hair="ponytail", hair_c="#5a3324", eye="#7a4a2e", accent="#f2849e",
                    outfit="blazer", idle="front", skin="#f8dccb"),
    "zhouye": dict(sex="m", h=1.78, build=0.97, hair="messy", hair_c="#2a2118", eye="#4a3a2a", accent="#67b26f",
                   outfit="blazer_open", idle="pockets", skin="#f1cfb6"),
    "tingyu": dict(sex="f", h=1.64, build=0.95, hair="long", hair_c="#14161f", eye="#3a3550", accent="#9a8cc9",
                   outfit="blazer", idle="front", glasses=True, skin="#f9e2d4"),
    "dazhuang": dict(sex="m", h=1.85, build=1.22, hair="buzz", hair_c="#121212", eye="#3a2a20", accent="#e0883a",
                     outfit="shirt", idle="relaxed", bandage=True, skin="#e8bf9c"),
    "suwan": dict(sex="f", h=1.57, build=0.95, hair="bob", hair_c="#6e3326", eye="#2f5f5c", accent="#4cb5b0",
                  outfit="cardigan", idle="behind", beret=True, skin="#f8dccb"),
    # 路人同学（教室、走廊、食堂里的背景人物）
    "student_m": dict(sex="m", h=1.72, build=1.02, hair="short", hair_c="#231f1c", eye="#3a3028", accent="#7a3040",
                      outfit="blazer", idle="relaxed", skin="#f1d2bd"),
    "student_f": dict(sex="f", h=1.60, build=1.0, hair="shoulder", hair_c="#2c211c", eye="#4a3a2c", accent="#7a3040",
                      outfit="blazer", idle="front", skin="#f6dccb"),
    # 有模型的配角（剧本 人物：奶奶）。模型只在 import_vroid.py 里做，不用这里的旧脚本模型
    "grandma": dict(sex="f", h=1.52, build=1.0, hair="shoulder", hair_c="#dcd8d0", eye="#4a3a2c", accent="#8a6f7c",
                    outfit="cardigan", idle="front", skin="#f2dccb"),
}

# 表情图集：4 列 × 3 行。顺序和 game/scripts/person.gd 里的 FACES 一致。
FACES = ["normal", "blink", "smile", "surprised", "doubt", "nervous", "silent", "angry", "shy", "sigh", "bright", "talk"]
ATLAS_COLS, ATLAS_ROWS = 4, 3
CELL_W, CELL_H = 320, 384
FACE_W, FACE_H = 0.22, 0.264   # 一格贴图对应脸上多大（米）


# ---------------------------------------------------------------- 骨架（关节位置）
def skeleton(spec):
    """返回 {名字: (位置, 半径)}。以男生 1.74 m / 女生 1.61 m 为模板，再按身高缩放。"""
    f = spec["sex"] == "f"
    base_h = 1.61 if f else 1.74
    k = spec["h"] / base_h
    b = spec["build"]
    if f:
        J = {
            "pelvis": ((0, 0.01, 0.86), 0.135), "waist": ((0, 0.0, 0.98), 0.105), "chest": ((0, -0.005, 1.11), 0.125),
            "upchest": ((0, 0.005, 1.22), 0.13), "neck0": ((0, 0.012, 1.315), 0.045), "neck1": ((0, 0.016, 1.395), 0.04),
            "hip": ((0.085, 0, 0.815), 0.08), "thigh": ((0.088, -0.002, 0.64), 0.066), "knee": ((0.088, 0.0, 0.45), 0.046),
            "calf": ((0.088, 0.008, 0.30), 0.05), "ankle": ((0.09, 0.012, 0.075), 0.031),
            "ball": ((0.093, -0.07, 0.036), 0.038), "toe": ((0.095, -0.12, 0.032), 0.031),
            "shoulder": ((0.15, 0.012, 1.285), 0.05),
            "elbow": ((0.15 + 0.26 * 0.6428, 0.012, 1.285 - 0.26 * 0.766), 0.034),
            "wrist": ((0.15 + 0.49 * 0.6428, 0.0, 1.285 - 0.49 * 0.766), 0.024),
            "palm": ((0.15 + 0.545 * 0.6428, -0.004, 1.285 - 0.545 * 0.766), 0.036),
            "tip": ((0.15 + 0.63 * 0.6428, -0.008, 1.285 - 0.63 * 0.766), 0.028),
            "thumb": ((0.15 + 0.53 * 0.6428 - 0.012, -0.03, 1.285 - 0.53 * 0.766 - 0.01), 0.013),
            "head": ((0, 0.005, 1.505), 0.0),
        }
        head = (0.098, 0.108, 0.115)   # 头的半宽、半深、半高
    else:
        J = {
            "pelvis": ((0, 0.01, 0.93), 0.135), "waist": ((0, 0.0, 1.05), 0.122), "chest": ((0, -0.005, 1.20), 0.148),
            "upchest": ((0, 0.005, 1.32), 0.155), "neck0": ((0, 0.012, 1.425), 0.052), "neck1": ((0, 0.016, 1.51), 0.048),
            "hip": ((0.092, 0, 0.88), 0.085), "thigh": ((0.095, -0.002, 0.69), 0.07), "knee": ((0.096, 0.0, 0.485), 0.051),
            "calf": ((0.097, 0.008, 0.32), 0.054), "ankle": ((0.1, 0.012, 0.08), 0.035),
            "ball": ((0.103, -0.075, 0.04), 0.043), "toe": ((0.105, -0.135, 0.035), 0.035),
            "shoulder": ((0.178, 0.012, 1.385), 0.058),
            "elbow": ((0.178 + 0.29 * 0.6428, 0.012, 1.385 - 0.29 * 0.766), 0.04),
            "wrist": ((0.178 + 0.54 * 0.6428, 0.0, 1.385 - 0.54 * 0.766), 0.028),
            "palm": ((0.178 + 0.605 * 0.6428, -0.004, 1.385 - 0.605 * 0.766), 0.041),
            "tip": ((0.178 + 0.70 * 0.6428, -0.008, 1.385 - 0.70 * 0.766), 0.032),
            "thumb": ((0.178 + 0.59 * 0.6428 - 0.014, -0.035, 1.385 - 0.59 * 0.766 - 0.012), 0.015),
            "head": ((0, 0.005, 1.62), 0.0),
        }
        head = (0.104, 0.114, 0.122)
    out = {}
    for name, (p, r) in J.items():
        x, y, z = p
        rr = r * b if name not in ("head", "neck0", "neck1") else r * (1 + (b - 1) * 0.5)
        # 体格只往宽里长：x 方向按 build 放大
        out[name] = (Vector((x * (1 + (b - 1) * 0.6), y, z)) * k, rr * k)
    out["_head_axes"] = Vector(head) * (k * (1 + (b - 1) * 0.15))
    out["_k"] = k
    return out


SIDE_NODES = ["hip", "thigh", "knee", "calf", "ankle", "ball", "toe", "shoulder", "elbow", "wrist", "palm", "tip", "thumb"]


def node_pos(S, name, side=1):
    p = S[name][0].copy()
    if name in SIDE_NODES:
        p.x *= side
    return p


# 身体链：(从, 到, 归属)
CHAINS = [
    ("pelvis", "waist", "torso"), ("waist", "chest", "torso"), ("chest", "upchest", "torso"),
    ("upchest", "neck0", "torso"), ("neck0", "neck1", "neck"),
    ("pelvis", "hip", "pelvis"), ("hip", "thigh", "leg"), ("thigh", "knee", "leg"), ("knee", "calf", "leg"),
    ("calf", "ankle", "leg"), ("ankle", "ball", "foot"), ("ball", "toe", "foot"),
    ("upchest", "shoulder", "shoulder"), ("shoulder", "elbow", "arm"), ("elbow", "wrist", "arm"),
    ("wrist", "palm", "hand"), ("palm", "tip", "hand"), ("palm", "thumb", "hand"),
]


def segments(S):
    """所有骨架段（带左右），用于判断网格上每个点属于哪一段。"""
    segs = []
    for a, b, kind in CHAINS:
        sides = [1, -1] if (a in SIDE_NODES or b in SIDE_NODES) else [0]
        for s in sides:
            pa = node_pos(S, a, s or 1)
            pb = node_pos(S, b, s or 1)
            segs.append(dict(a=a, b=b, kind=kind, side=s, pa=pa, pb=pb))
    return segs


def nearest_seg(segs, p):
    best, bt, bd = None, 0, 1e9
    for s in segs:
        ab = s["pb"] - s["pa"]
        t = max(0.0, min(1.0, (p - s["pa"]).dot(ab) / max(ab.length_squared, 1e-9)))
        d = (s["pa"] + ab * t - p).length
        if d < bd:
            best, bt, bd = s, t, d
    return best, bt


# ---------------------------------------------------------------- 小工具
def new_obj(name, bm):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def mat(name, color, spec):
    """每个角色一套材质，名字带角色 id，Godot 里按前缀认。"""
    full = name
    m = bpy.data.materials.get(full)
    if m is None:
        m = bpy.data.materials.new(full)
        m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    c = hexc(color) if isinstance(color, str) else color
    # 十六进制颜色是 sRGB，材质里要线性值
    lin = tuple(((x + 0.055) / 1.055) ** 2.4 if x > 0.04045 else x / 12.92 for x in c)
    bsdf.inputs["Base Color"].default_value = (*lin, 1)
    bsdf.inputs["Roughness"].default_value = 0.8
    return m


def ensure_mat(ob, m):
    for i, s in enumerate(ob.data.materials):
        if s == m:
            return i
    ob.data.materials.append(m)
    return len(ob.data.materials) - 1


def smooth(ob):
    for p in ob.data.polygons:
        p.use_smooth = True


def evaluated_copy(ob):
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
    ob.modifiers.clear()
    old = ob.data
    ob.data = me
    bpy.data.meshes.remove(old)


def loft(bm, path, widths, thick, normals=None, sides=6, close_tip=True, uv_v=True):
    """沿一条折线扫出一根渐细的扁管（头发束、带子都用它）。返回新建的面。
    path: [Vector]；widths: 每个点的半宽；thick: 厚度与宽度之比；normals: 每个点"贴着头皮"的朝外方向"""
    rings = []
    n = len(path)
    for i, p in enumerate(path):
        t = (path[min(i + 1, n - 1)] - path[max(i - 1, 0)]).normalized()
        out = normals[i] if normals else Vector((0, 0, 1))
        bvec = t.cross(out)
        if bvec.length < 1e-5:
            bvec = t.orthogonal()
        bvec.normalize()
        nvec = bvec.cross(t).normalized()
        w = widths[i]
        ring = []
        if w <= 1e-5 and close_tip:
            ring = [bm.verts.new(p)]
        else:
            for j in range(sides):
                a = 2 * math.pi * j / sides
                ring.append(bm.verts.new(p + bvec * math.cos(a) * w + nvec * math.sin(a) * w * thick))
        rings.append(ring)
    faces = []
    for i in range(n - 1):
        r0, r1 = rings[i], rings[i + 1]
        for j in range(sides):
            j2 = (j + 1) % sides
            if len(r1) == 1:
                f = bm.faces.new((r0[j], r1[0], r0[j2]))
            elif len(r0) == 1:
                f = bm.faces.new((r0[0], r1[j], r1[j2]))
            else:
                f = bm.faces.new((r0[j], r1[j], r1[j2], r0[j2]))
            faces.append(f)
    if len(rings[0]) > 1:
        faces.append(bm.faces.new(rings[0]))
    if len(rings[-1]) > 1:
        faces.append(bm.faces.new(list(reversed(rings[-1]))))
    return faces


# ---------------------------------------------------------------- 身体
def build_body(cid, spec, S, mats):
    bm = bmesh.new()
    idx = {}

    def add(name, side):
        key = (name, side)
        if key not in idx:
            idx[key] = bm.verts.new(node_pos(S, name, side or 1))
        return idx[key]

    for a, b, kind in CHAINS:
        sides = [1, -1] if (a in SIDE_NODES or b in SIDE_NODES) else [0]
        for s in sides:
            va = add(a, s if a in SIDE_NODES else 0)
            vb = add(b, s if b in SIDE_NODES else 0)
            bm.edges.new((va, vb))
    ob = new_obj(cid + "_body", bm)
    me = ob.data
    skin = ob.modifiers.new("skin", "SKIN")
    skin.use_smooth_shade = True
    skin.branch_smoothing = 0.6
    order = list(idx.keys())
    for i, (name, side) in enumerate(order):
        r = S[name][1]
        me.skin_vertices[0].data[i].radius = (r, r)
        if name == "pelvis":
            me.skin_vertices[0].data[i].use_root = True
    sub = ob.modifiers.new("sub", "SUBSURF")
    sub.levels = 2
    sub.render_levels = 2
    evaluated_copy(ob)

    # 塑形：躯干压扁、胸、臀、手掌、脚底
    f = spec["sex"] == "f"
    k = S["_k"]
    segs = segments(S)
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    for v in bm.verts:
        p = v.co
        seg, t = nearest_seg(segs, p)
        kind = seg["kind"]
        if kind in ("torso", "pelvis") or (kind == "shoulder" and t < 0.5):
            depth = 0.70 if f else 0.66
            p.y = p.y * depth + 0.004
            if f:
                # 胸
                cz = S["chest"][0].z + 0.01 * k
                d = math.exp(-((abs(p.x) - 0.055 * k) ** 2) / (0.045 * k) ** 2 - ((p.z - cz) ** 2) / (0.05 * k) ** 2)
                if p.y < 0:
                    p.y -= 0.028 * k * d
                # 腰收细
                wz = S["waist"][0].z
                p.x *= 1 - 0.1 * math.exp(-((p.z - wz) ** 2) / (0.06 * k) ** 2)
            else:
                cz = S["chest"][0].z + 0.03 * k
                d = math.exp(-((abs(p.x) - 0.07 * k) ** 2) / (0.06 * k) ** 2 - ((p.z - cz) ** 2) / (0.05 * k) ** 2)
                if p.y < 0:
                    p.y -= 0.01 * k * d
            # 臀
            hz = S["pelvis"][0].z - 0.03 * k
            d = math.exp(-((abs(p.x) - 0.06 * k) ** 2) / (0.06 * k) ** 2 - ((p.z - hz) ** 2) / (0.06 * k) ** 2)
            if p.y > 0:
                p.y += (0.02 if f else 0.012) * k * d
        elif kind == "hand":
            # 手掌压扁：沿着"手臂方向 × 前后方向"压
            sd = 1 if p.x > 0 else -1
            axis = (node_pos(S, "tip", sd) - node_pos(S, "wrist", sd)).normalized()
            n = axis.cross(Vector((0, 1, 0))).normalized()
            c = seg["pa"] + (seg["pb"] - seg["pa"]) * t
            off = p - c
            along_n = off.dot(n)
            p -= n * along_n * 0.55
            # 手背略宽
            side_v = axis.cross(n).normalized()
            p += side_v * off.dot(side_v) * 0.15
        elif kind == "leg" and not f:
            # 裤腿直一点：小腿那段不收太细
            c = seg["pa"] + (seg["pb"] - seg["pa"]) * t
            off = Vector((p.x - c.x, p.y - c.y, 0))
            rmin = 0.056 * k * spec["build"]
            if p.z > S["ankle"][0].z + 0.03 * k and 0 < off.length < rmin:
                off2 = off.normalized() * rmin
                p.x, p.y = c.x + off2.x, c.y + off2.y
        elif kind == "foot":
            p.z = max(p.z, 0.0)
        # 脖子做成直的圆柱，不要往下鼓成一个球（领子会盖住和肩膀的接缝）
        n0 = S["neck0"][0]
        nr = S["neck0"][1]
        if p.z > n0.z - 0.01 * k:
            off = Vector((p.x, p.y - n0.y, 0))
            if 0 < off.length < 0.11 * k and off.length > nr:
                t2 = min(1.0, (p.z - (n0.z - 0.01 * k)) / (0.03 * k))
                r2 = off.length + (nr - off.length) * t2
                off = off.normalized() * r2
                p.x, p.y = off.x, off.y + n0.y
            if p.z < 0.012:
                p.z = 0.0
            p.x = seg["pa"].x + (p.x - seg["pa"].x) * 1.05
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(ob.data)
    bm.free()

    # 材质分区：按离哪段骨架最近、在这段的什么位置
    outfit = spec["outfit"]
    for p in ob.data.polygons:
        c = p.center
        seg, t = nearest_seg(segs, c)
        kind = seg["kind"]
        z = c.z
        m = "shirt"
        n0 = S["neck0"][0]
        near_neck = math.hypot(c.x, c.y - n0.y) < S["neck0"][1] * 1.2
        if kind == "neck" or (z > n0.z + 0.006 * k and near_neck):
            m = "skin"
        elif kind == "torso" and seg["b"] == "neck0" and t > 0.55:
            m = "skin"
        elif kind == "hand" or (kind == "arm" and seg["b"] == "wrist" and t > 0.93):
            m = "skin"
        elif kind == "foot" or z < S["ankle"][0].z + 0.02 * k:
            m = "shoes"
        elif kind in ("leg", "pelvis") or (kind == "torso" and z < S["waist"][0].z - 0.02 * k):
            if f:
                if kind in ("leg",) and z < S["knee"][0].z - 0.035 * k:
                    m = "socks"
                elif kind in ("leg",) and z < S["hip"][0].z - 0.1 * k:
                    m = "skin"
                else:
                    m = "skirt"
            else:
                m = "trousers"
        elif kind == "arm" and outfit == "shirt" and seg["b"] == "wrist" and t > 0.25:
            m = "skin"   # 袖子挽到手肘
        p.material_index = ensure_mat(ob, mats[m])
    smooth(ob)
    return ob


def body_front_y(bvh, x, z):
    hit = bvh.ray_cast(Vector((x, -1.0, z)), Vector((0, 1, 0)))
    return hit[0].y if hit[0] is not None else -0.1


def body_surface(bvh, origin, direction):
    hit = bvh.ray_cast(origin, direction)
    return hit[0]


# ---------------------------------------------------------------- 衣服
def _geom(faces):
    vs = {v for f in faces for v in f.verts}
    es = {e for f in faces for e in f.edges}
    return list(vs) + list(es) + list(faces)


def build_jacket(cid, spec, S, body, mats, bvh):
    """外套/开衫：从身体上复制躯干和手臂的面，往外推一点，切出领口、前襟、袖口和下摆。"""
    outfit = spec["outfit"]
    if outfit == "shirt":
        return None
    f = spec["sex"] == "f"
    k = S["_k"]
    segs = segments(S)
    bm = bmesh.new()
    bm.from_mesh(body.data)
    neck_z = S["neck0"][0].z - (0.005 if f else 0.0) * k
    hem_z = (S["pelvis"][0].z - 0.0 * k) if not f else (S["waist"][0].z - 0.075 * k)
    if outfit == "cardigan":
        hem_z = S["pelvis"][0].z - 0.04 * k
    dead = []
    for face in bm.faces:
        c = face.calc_center_median()
        seg, t = nearest_seg(segs, c)
        keep = seg["kind"] in ("torso", "shoulder", "arm") or (seg["kind"] == "hand" and t < 0.12)
        if seg["kind"] == "pelvis" and c.z > hem_z - 0.04:
            keep = True
        if c.z < hem_z - 0.05 * k and seg["kind"] not in ("arm",):
            keep = False
        if seg["kind"] == "neck" or (c.z > neck_z - 0.004 * k and abs(c.x) < S["neck0"][1] * 1.55):
            keep = False
        if not keep:
            dead.append(face)
    bmesh.ops.delete(bm, geom=dead, context="FACES")
    # 往外推
    bm.normal_update()
    for v in bm.verts:
        seg, t = nearest_seg(segs, v.co)
        off = 0.016 if seg["kind"] in ("torso", "pelvis", "shoulder") else 0.011
        if outfit == "cardigan":
            off *= 0.8
        v.co += v.normal * off * k
    # 袖口：沿前臂方向切
    for side in (1, -1):
        pa = node_pos(S, "elbow", side)
        pb = node_pos(S, "wrist", side)
        axis = (pb - pa).normalized()
        cut = pb + axis * (0.025 if outfit == "cardigan" else -0.004) * k
        fs = [fc for fc in bm.faces if fc.calc_center_median().x * side > S["shoulder"][0].x * 1.1]
        bmesh.ops.bisect_plane(bm, geom=_geom(fs), plane_co=cut, plane_no=axis, clear_outer=True)
    # 下摆：只切躯干那一圈（手臂不动）
    fs = [fc for fc in bm.faces if abs(fc.calc_center_median().x) < S["shoulder"][0].x * 1.05]
    bmesh.ops.bisect_plane(bm, geom=_geom(fs), plane_co=Vector((0, 0, hem_z)), plane_no=Vector((0, 0, -1)), clear_outer=True)
    # 前襟：V 领开到扣子，扣子下面再分开
    btn_z = (S["waist"][0].z + 0.02 * k) if not f else (S["waist"][0].z + 0.035 * k)
    v_w = (0.075 if not f else 0.06) * k
    if outfit == "blazer_open":
        btn_z = hem_z - 0.01
        v_w = 0.07 * k
    if outfit == "cardigan":
        btn_z = S["chest"][0].z - 0.03 * k
        v_w = 0.07 * k
    gap = 0.004 * k if outfit != "blazer_open" else 0.03 * k
    top_k = (v_w - gap) / max(neck_z - btn_z, 0.01)
    low_k = 0.35 if outfit == "blazer" else 0.08

    def opening_x(z):
        if z >= btn_z:
            return gap + (z - btn_z) * top_k
        return gap + (btn_z - z) * low_k

    # 先在几条斜线处切开，再删掉开口里的面，边缘就是直的
    for zz0, zz1 in ((btn_z, neck_z), (hem_z, btn_z)):
        for side in (1, -1):
            p0 = Vector((side * opening_x(zz0), 0, zz0))
            p1 = Vector((side * opening_x(zz1), 0, zz1))
            d = (p1 - p0).normalized()
            no = d.cross(Vector((0, 1, 0))).normalized()
            fs = [fc for fc in bm.faces if fc.calc_center_median().y < 0 and abs(fc.calc_center_median().x) < 0.15 * k]
            bmesh.ops.bisect_plane(bm, geom=_geom(fs), plane_co=p0, plane_no=no, clear_outer=False, clear_inner=False)
    dead = []
    for face in bm.faces:
        c = face.calc_center_median()
        if c.y < -0.02 * k and abs(c.x) < opening_x(c.z) - 0.0005 and c.z < neck_z + 0.01:
            dead.append(face)
    bmesh.ops.delete(bm, geom=dead, context="FACES")
    # 下摆：把最下面一圈边往下、往外拉出一截
    if outfit in ("blazer", "blazer_open"):
        bottom = [e for e in bm.edges if e.is_boundary and all(abs(v.co.z - hem_z) < 0.004 for v in e.verts)]
        flare_len = (0.11 if not f else 0.07) * k
        for step in range(2):
            res = bmesh.ops.extrude_edge_only(bm, edges=bottom)
            newv = [g for g in res["geom"] if isinstance(g, bmesh.types.BMVert)]
            for v in newv:
                hor = Vector((v.co.x, v.co.y * 1.3, 0))
                if hor.length > 1e-5:
                    hor.normalize()
                v.co += hor * 0.012 * k + Vector((0, 0, -flare_len / 2))
                if v.co.y < -0.03 * k:
                    v.co.x += math.copysign(0.012 * k * (step + 1), v.co.x)   # 下摆前面再分开一点
            bottom = [g for g in res["geom"] if isinstance(g, bmesh.types.BMEdge)
                      and all(v in newv for v in g.verts)]
    # 垫肩：肩膀顶上方一点
    sh = S["shoulder"][0]
    for v in bm.verts:
        if v.co.z > sh.z - 0.05 * k and abs(v.co.x) > 0.06 * k:
            v.co.z += 0.01 * k * math.exp(-((abs(v.co.x) - sh.x * 0.85) / (0.06 * k)) ** 2)
    if outfit in ("blazer", "blazer_open"):
        off = (0.016 + 0.004) * k
        # 翻领：沿着 V 领两边各一片
        zs = [btn_z + (neck_z - 0.004 * k - btn_z) * i / 10 for i in range(11)]
        for side in (1, -1):
            inner, outer = [], []
            for i, z in enumerate(zs):
                t = i / 10
                w = 0.048 * k * min(1.0, t * 1.6) * (0.62 if t > 0.82 else 1.0)
                if outfit == "blazer_open":
                    w = 0.04 * k * (0.62 if t > 0.82 else 1.0)
                x0 = opening_x(z)
                y0 = body_front_y(bvh, side * x0, z) - off
                y1 = body_front_y(bvh, side * (x0 + w), z) - off
                inner.append(bm.verts.new((side * x0, y0, z)))
                outer.append(bm.verts.new((side * (x0 + max(w, 0.002 * k)), y1, z)))
            for i in range(10):
                quad = (inner[i], outer[i], outer[i + 1], inner[i + 1])
                bm.faces.new(quad if side > 0 else tuple(reversed(quad)))
        # 后领：一圈立着的布，往外翻一点
        n0 = S["neck0"][0]
        r = S["neck0"][1] + 0.028 * k
        lo, hi = [], []
        g = 0.75
        for j2 in range(19):
            a = g + (2 * math.pi - 2 * g) * j2 / 18
            ca, sa = math.sin(a), -math.cos(a)
            lo.append(bm.verts.new((ca * r * 1.15, sa * r * 1.05 + n0.y, neck_z - 0.035 * k)))
            hi.append(bm.verts.new((ca * (r * 1.12 + 0.01 * k), sa * (r + 0.01 * k) + n0.y, neck_z + 0.022 * k)))
        for j2 in range(18):
            bm.faces.new((lo[j2], lo[j2 + 1], hi[j2 + 1], hi[j2]))
    ob = new_obj(cid + "_jacket", bm)
    color = "cardigan" if outfit == "cardigan" else "blazer"
    for p in ob.data.polygons:
        p.material_index = ensure_mat(ob, mats[color])
    smooth(ob)
    return ob, btn_z, neck_z, hem_z, opening_x


def build_skirt(cid, spec, S, mats):
    k = S["_k"]
    top = S["waist"][0].z + 0.005 * k
    bot = S["hip"][0].z - 0.2 * k
    seg = 64
    pleats = 18
    bm = bmesh.new()
    rings = []
    nring = 6
    for i in range(nring):
        t = i / (nring - 1)
        z = top + (bot - top) * t
        rx = (0.118 + 0.12 * t ** 0.8) * k * S["pelvis"][1] / (0.135 * k)
        ry = (0.088 + 0.09 * t ** 0.8) * k
        ring = []
        for j in range(seg):
            a = 2 * math.pi * j / seg
            pl = 1 + 0.06 * t * abs(((j * pleats * 2 / seg) % 2) - 1)   # 褶
            ring.append(bm.verts.new((math.sin(a) * rx * pl, -math.cos(a) * ry * pl + 0.01 * k, z)))
        rings.append(ring)
    for i in range(nring - 1):
        for j in range(seg):
            j2 = (j + 1) % seg
            bm.faces.new((rings[i][j], rings[i + 1][j], rings[i + 1][j2], rings[i][j2]))
    ob = new_obj(cid + "_skirt", bm)
    for p in ob.data.polygons:
        p.material_index = ensure_mat(ob, mats["skirt"])
    smooth(ob)
    return ob


def build_collar_tie(cid, spec, S, mats, bvh, jacket_info):
    """衬衫领子 + 领带（男）/ 领结（女）+ 扣子。材质序号：0 衬衫 1 领带 2 扣子"""
    k = S["_k"]
    f = spec["sex"] == "f"
    bm = bmesh.new()
    n0 = S["neck0"][0]
    nr = S["neck0"][1]

    def tag(faces, mi):
        for fc in faces:
            fc.material_index = mi

    def blob(center, size, segs=(8, 5)):
        r = bmesh.ops.create_uvsphere(bm, u_segments=segs[0], v_segments=segs[1], radius=1.0)
        for v in r["verts"]:
            v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2])) + center
        return list({fc for v in r["verts"] for fc in v.link_faces})

    # 领子：一圈立着的带子，前面开口（a=0 是正前方）
    seg = 20
    zc = n0.z + 0.004 * k
    h = 0.03 * k
    r = nr + 0.012 * k
    gap = 0.38
    lo, hi = [], []

    def surf(a, z):
        """从外面往脖子中心打一条线，量出这个角度上身体表面离中心多远"""
        d = Vector((math.sin(a), -math.cos(a), 0))
        o = Vector((0, n0.y, z))
        hit = bvh.ray_cast(o + d * 0.4, -d)
        return (hit[0] - o).length if hit[0] is not None else r

    for j in range(seg + 1):
        a = gap + (2 * math.pi - 2 * gap) * j / seg
        r_lo = surf(a, zc - h * 0.3) + 0.006 * k
        r_hi = surf(a, zc + h * 0.7) + 0.005 * k
        lo.append(bm.verts.new((math.sin(a) * r_lo, -math.cos(a) * r_lo + n0.y, zc - h * 0.3)))
        hi.append(bm.verts.new((math.sin(a) * r_hi, -math.cos(a) * r_hi + n0.y, zc + h * 0.7)))
    for j in range(seg):
        bm.faces.new((lo[j], hi[j], hi[j + 1], lo[j + 1]))
    # 领尖：从开口两边翻下来
    for side in (1, -1):
        a = gap if side > 0 else -gap
        rr = surf(a, zc) + 0.006 * k
        x, y = math.sin(a) * rr, -math.cos(a) * rr + n0.y
        fy = body_front_y(bvh, side * 0.04 * k, zc - 0.05 * k) - 0.004 * k
        p0 = bm.verts.new((x, y - 0.002, zc + h * 0.6))
        p1 = bm.verts.new((side * 0.06 * k, y + 0.012 * k, zc + h * 0.1))
        p2 = bm.verts.new((side * 0.04 * k, fy, zc - 0.058 * k))
        p3 = bm.verts.new((side * 0.007 * k, y - 0.004, zc - 0.014 * k))
        bm.faces.new((p0, p1, p2, p3))
    if f:
        # 领结：两片三角 + 中间结 + 两条短尾
        cz = zc - 0.02 * k
        fy = body_front_y(bvh, 0, cz) - 0.014 * k
        c = bm.verts.new((0, fy - 0.004, cz))
        for side in (1, -1):
            a1 = bm.verts.new((side * 0.046 * k, fy + 0.003, cz + 0.022 * k))
            b1 = bm.verts.new((side * 0.05 * k, fy + 0.003, cz - 0.02 * k))
            tag([bm.faces.new((c, a1, b1))], 1)
            tz = cz - 0.06 * k
            t1 = bm.verts.new((side * 0.004 * k, fy, cz - 0.004))
            t2 = bm.verts.new((side * 0.024 * k, body_front_y(bvh, side * 0.024 * k, tz) - 0.007 * k, tz))
            t3 = bm.verts.new((side * 0.01 * k, body_front_y(bvh, side * 0.01 * k, tz + 0.004 * k) - 0.007 * k, tz + 0.006 * k))
            tag([bm.faces.new((t1, t2, t3))], 1)
        tag(blob(Vector((0, fy - 0.004, cz)), (0.012 * k, 0.008 * k, 0.012 * k)), 1)
    else:
        # 领带：从领口沿着胸口往下；松垮的人领带歪一点、低一点
        loose = spec["outfit"] in ("blazer_open", "shirt")
        top_z = zc - (0.012 if not loose else 0.04) * k
        bot_z = S["waist"][0].z - 0.01 * k
        n = 8
        left, right = [], []
        for i in range(n + 1):
            t = i / n
            z = top_z + (bot_z - top_z) * t
            w = (0.013 + 0.011 * t) * k
            x0 = (0.012 * k if loose else 0) * (1 - t)
            y = body_front_y(bvh, x0, z) - 0.006 * k
            left.append(bm.verts.new((x0 - w, y, z)))
            right.append(bm.verts.new((x0 + w, y, z)))
        for i in range(n):
            tag([bm.faces.new((left[i], left[i + 1], right[i + 1], right[i]))], 1)
        tipz = bot_z - 0.03 * k
        tip = bm.verts.new((0, body_front_y(bvh, 0, tipz) - 0.006 * k, tipz))
        tag([bm.faces.new((left[-1], tip, right[-1]))], 1)
        kx = 0.012 * k if loose else 0
        tag(blob(Vector((kx, body_front_y(bvh, kx, top_z) - 0.01 * k, top_z + 0.006 * k)), (0.015 * k, 0.009 * k, 0.014 * k)), 1)
    if jacket_info and spec["outfit"] == "blazer":
        _, btn_z, neck_z, hem_z, opening_x = jacket_info
        for dz in ((0.0, -0.075) if not f else (0.0,)):
            z = btn_z + dz * k
            x = opening_x(z) + 0.02 * k
            y = body_front_y(bvh, x, z) - 0.021 * k
            tag(blob(Vector((x, y, z)), (0.008 * k, 0.004 * k, 0.008 * k)), 2)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    ob = new_obj(cid + "_collar", bm)
    ob.data.materials.append(mats["shirt"])
    ob.data.materials.append(mats["accent"])
    ob.data.materials.append(mats["button"])
    smooth(ob)
    return ob


# ---------------------------------------------------------------- 头和脸
def head_shape(S, spec):
    ax, ay, az = S["_head_axes"]
    c = S["head"][0]
    return c, ax, ay, az


def build_head(cid, spec, S, mats):
    c, ax, ay, az = head_shape(S, spec)
    k = S["_k"]
    f = spec["sex"] == "f"
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=32, v_segments=20, radius=1.0)
    for v in bm.verts:
        x, y, z = v.co
        # 下半张脸收窄成尖一点的下巴
        if z < 0:
            # 下颌：先缓缓收，过了一半再收成下巴
            lz = -z
            narrow = 1 - 0.07 * lz - (0.6 if f else 0.5) * max(0.0, lz - 0.5) ** 1.3
            x *= narrow
            if y < 0:
                y *= 1 - 0.1 * lz ** 2
            else:
                y *= 1 - 0.5 * lz ** 1.3
            z = -lz * (0.93 if not f else 0.9)
            if y > 0:
                # 后脑勺下面收上去、收窄，接到脖子上；不然从前面看下巴底下会多出一个球
                z *= 1 - 0.5 * min(1.0, y * 1.6)
                x *= 1 - 0.35 * y * lz
        else:
            x *= 1.02
        # 脸前面平一点，后脑勺圆一点
        if y < 0:
            y *= 0.9
        else:
            y *= 1.05
        X, Y, Z = x * ax, y * ay, z * az
        # 鼻子：前面中间一个小凸起
        nz = -0.042 * k
        d = math.exp(-(X / (0.009 * k)) ** 2 - ((Z - nz) / (0.016 * k)) ** 2)
        if Y < 0:
            Y -= 0.007 * k * d
        # 脖子接口
        v.co = Vector((X, Y, Z)) + c
    # 耳朵
    for side in (1, -1):
        r = bmesh.ops.create_uvsphere(bm, u_segments=10, v_segments=6, radius=1.0)
        for v in r["verts"]:
            v.co = Vector((v.co.x * 0.011, v.co.y * 0.02, v.co.z * 0.03)) * k + c + Vector((side * ax * 0.93, 0.012 * k, -0.01 * k))
    ob = new_obj(cid + "_head", bm)
    ob.data.materials.append(mats["skin"])
    ob.data.materials.append(mats["face"])
    uv = ob.data.uv_layers.new(name="UVMap")
    for p in ob.data.polygons:
        n = p.normal
        cc = p.center - c
        front = n.y < -0.2 and cc.y < 0 and abs(cc.x) < ax * 0.98 and cc.z > -az * 1.2
        p.material_index = 1 if front else 0
        for li in p.loop_indices:
            vco = ob.data.vertices[ob.data.loops[li].vertex_index].co - c
            if front:
                u = 0.5 + vco.x / FACE_W
                vv = (vco.z + FACE_H * 0.5 + 0.0 * k) / FACE_H
                uv.data[li].uv = (u, vv)
            else:
                uv.data[li].uv = (0.0, 0.0)
    smooth(ob)
    return ob


# ---------------------------------------------------------------- 脸部表情贴图（numpy 画）
def draw_faces(cid, spec, k):
    W, H = CELL_W * ATLAS_COLS, CELL_H * ATLAS_ROWS
    img = np.zeros((H, W, 4), dtype=np.float32)
    skin = np.array(hexc(spec["skin"]))
    eye_c = np.array(hexc(spec["eye"]))
    hair_c = np.array(hexc(spec["hair_c"]))
    f = spec["sex"] == "f"
    for i, face in enumerate(FACES):
        col, row = i % ATLAS_COLS, i // ATLAS_COLS
        cell = draw_cell(face, skin, eye_c, hair_c, f, k)
        # Blender 图片的第 0 行在下面
        y0 = (ATLAS_ROWS - 1 - row) * CELL_H
        img[y0:y0 + CELL_H, col * CELL_W:(col + 1) * CELL_W] = cell
    return img


def _ss(d, aa):
    """有符号距离 → 覆盖率（抗锯齿）"""
    return np.clip(0.5 - d / aa, 0, 1)


def draw_cell(face, skin, eye_c, hair_c, female, k):
    h, w = CELL_H, CELL_W
    # 像素中心 → 脸上的坐标（米），x 向右（角色的左边是 +x），z 向上；行 0 在下
    xs = (np.arange(w) + 0.5) / w * FACE_W - FACE_W / 2
    zs = (np.arange(h) + 0.5) / h * FACE_H - FACE_H / 2
    X, Z = np.meshgrid(xs, zs)
    aa = FACE_W / w * 1.2
    out = np.zeros((h, w, 4), dtype=np.float32)
    out[..., :3] = skin
    out[..., 3] = 1

    def paint(cov, color, alpha=1.0):
        a = (cov * alpha)[..., None]
        out[..., :3] = out[..., :3] * (1 - a) + np.array(color)[None, None, :3] * a

    line = np.array((0.16, 0.10, 0.10))
    dark_line = line
    kk = k
    eye_z = -0.01 * kk
    eye_x = 0.037 * kk
    ew = (0.032 if female else 0.031) * kk     # 眼睛宽
    eh = (0.024 if female else 0.019) * kk     # 眼睛高
    brow_dz = 0.024 * kk
    mouth_z = -0.073 * kk

    # 腮红（一直有一点点）
    for s in (1, -1):
        d = np.sqrt(((X - s * 0.045 * kk) / 0.02) ** 2 + ((Z + 0.03 * kk) / 0.01) ** 2)
        paint(np.clip(1 - d, 0, 1) ** 2, (0.95, 0.55, 0.55), 0.18 if female else 0.08)

    # 各表情的参数
    P = dict(open=1.0, look=(0.0, 0.0), brow_tilt=0.0, brow_up=0.0, mouth="line", mouth_w=0.012, closed=None,
             iris=1.0, sparkle=False, blush=False, sweat=False, lid=0.0)
    if face == "blink":
        P.update(closed="flat")
    elif face == "smile":
        P.update(closed="happy", mouth="smile", mouth_w=0.016, brow_up=0.002)
    elif face == "surprised":
        P.update(open=1.15, iris=0.8, brow_up=0.007, mouth="o")
    elif face == "doubt":
        P.update(brow_tilt=0.5, mouth="side", look=(0.004, 0))
    elif face == "nervous":
        P.update(brow_tilt=-0.9, mouth="wave", sweat=True, look=(-0.003, -0.001))
    elif face == "silent":
        P.update(lid=0.45, mouth="flat", look=(0.002, -0.002))
    elif face == "angry":
        P.update(brow_tilt=1.0, brow_up=-0.003, lid=0.2, mouth="frown")
    elif face == "shy":
        P.update(blush=True, look=(0.006, -0.003), lid=0.2, brow_tilt=-0.5, mouth="small")
    elif face == "sigh":
        P.update(closed="sad", brow_tilt=-0.6, mouth="small_open")
    elif face == "bright":
        P.update(sparkle=True, open=1.08, brow_up=0.004, mouth="open_smile", mouth_w=0.017)
    elif face == "talk":
        P.update(mouth="talk")

    for s in (1, -1):    # s=1：画面右边（角色左眼）
        cx = s * eye_x
        cz = eye_z
        dx = X - cx
        # 外眼角在外侧：u ∈ [-1,1]，+1 是外眼角
        u = dx / (ew / 2) * s
        eh_o = eh * P["open"]
        if P["closed"] is None:
            # 上眼睑：外眼角略低，内眼角略低，中间偏外最高
            top = cz + eh_o * 0.5 * np.clip(1 - (u - 0.12) ** 2 / 1.25, 0, 1) ** 0.55 - eh_o * 0.08 * np.clip(u, 0, 1)
            top = top - eh_o * P["lid"] * 0.55
            bot = cz - eh_o * 0.5 * np.clip(1 - u ** 2, 0, 1) ** 0.8
            inside_x = np.clip(1 - np.abs(u), 0, 1)
            d_eye = np.maximum.reduce([Z - top, bot - Z, (np.abs(u) - 1) * ew / 2])
            eye_cov = _ss(d_eye, aa)
            paint(eye_cov, (0.99, 0.98, 0.97))
            # 眼白上缘的阴影
            paint(eye_cov * _ss(-(Z - (top - eh_o * 0.22)), aa * 4) * 0.0 + eye_cov * np.clip((Z - (top - eh_o * 0.3)) / (eh_o * 0.3), 0, 1), (0.78, 0.76, 0.85), 0.5)
            # 虹膜
            ix = cx + P["look"][0] * kk
            iz = cz - eh_o * 0.04 + P["look"][1] * kk
            irx = ew * 0.30 * P["iris"]
            irz = eh * 0.52 * P["iris"] * (1.0 if female else 0.95)
            di = np.sqrt(((X - ix) / irx) ** 2 + ((Z - iz) / irz) ** 2)
            iris_cov = _ss((di - 1) * irx, aa) * eye_cov
            grad = np.clip((Z - (iz - irz)) / (2 * irz), 0, 1)[..., None]
            iris_col = eye_c[None, None, :] * (1.15 - 0.75 * grad) + 0.0
            a = iris_cov[..., None]
            out[..., :3] = out[..., :3] * (1 - a) + np.clip(iris_col, 0, 1) * a
            # 虹膜外圈深色
            ring = _ss((np.abs(di - 0.93) - 0.07) * irx, aa) * eye_cov
            paint(ring, eye_c * 0.35)
            # 瞳孔
            dp = np.sqrt(((X - ix) / (irx * 0.42)) ** 2 + ((Z - iz - irz * 0.05) / (irz * 0.48)) ** 2)
            paint(_ss((dp - 1) * irx * 0.42, aa) * eye_cov, eye_c * 0.22)
            # 高光
            for hx, hz, hr in ((-0.32, 0.38, 0.30), (0.35, -0.45, 0.13)):
                dh = np.sqrt((X - (ix + hx * irx)) ** 2 + (Z - (iz + hz * irz)) ** 2)
                paint(_ss(dh - hr * irx, aa) * eye_cov, (1, 1, 1))
            if P["sparkle"]:
                for hx, hz, hr in ((0.25, 0.1, 0.16),):
                    sx = X - (ix + hx * irx)
                    sz = Z - (iz + hz * irz)
                    star = np.minimum(np.abs(sx) * 3 + np.abs(sz), np.abs(sx) + np.abs(sz) * 3)
                    paint(_ss(star - hr * irx * 1.6, aa) * eye_cov, (1, 1, 1))
            # 上睫毛线：粗，外眼角加一撇
            thick = (0.0019 + 0.0021 * np.clip(u, 0, 1)) * kk * (1.15 if female else 1.0)
            lash = _ss(np.maximum.reduce([top - Z - thick * 0.15, Z - top - thick, (np.abs(u) - 1.06) * ew / 2]), aa)
            paint(lash, dark_line)
            if female:
                # 外眼角的小睫毛
                fl = _ss(np.maximum.reduce([np.abs(Z - (top + thick * 0.6 + (u - 1.0) * eh * 0.4)) - thick * 0.45,
                                            (u - 1.25) * ew / 2, (1.0 - u) * ew / 2]), aa)
                paint(fl, dark_line)
            # 双眼皮线
            crease = _ss(np.maximum.reduce([np.abs(Z - (top + eh * 0.32 + 0.0006)) - 0.00045 * kk, (np.abs(u - 0.15) - 0.75) * ew / 2]), aa)
            paint(crease, line, 0.55)
            # 下睫毛：外侧一小段
            low = _ss(np.maximum.reduce([np.abs(Z - bot) - 0.0006 * kk, (0.25 - u) * ew / 2, (u - 0.95) * ew / 2]), aa)
            paint(low, line, 0.8)
        else:
            # 闭眼：一条弧线
            if P["closed"] == "happy":
                curve = cz - eh * 0.05 + eh * 0.42 * (1 - u ** 2)
            elif P["closed"] == "sad":
                curve = cz - eh * 0.2 - eh * 0.25 * (1 - u ** 2) + eh * 0.15 * u
            else:
                curve = cz - eh * 0.25 - eh * 0.12 * (1 - u ** 2) + eh * 0.05 * u
            thick = 0.0016 * kk
            cl = _ss(np.maximum(np.abs(Z - curve) - thick, (np.abs(u) - 1.02) * ew / 2), aa)
            paint(cl, dark_line)
            if female:
                fl = _ss(np.maximum.reduce([np.abs(Z - (curve + (u - 0.9) * eh * 0.3)) - thick * 0.7, (u - 1.2) * ew / 2, (0.9 - u) * ew / 2]), aa)
                paint(fl, dark_line)
        # 眉毛：细长，tilt>0 内低（生气），<0 内高（担心）
        bz = cz + eh * 0.5 + brow_dz * 0.55 + P["brow_up"] * kk
        bu = u
        bcurve = bz + 0.0035 * kk * (1 - (bu - 0.1) ** 2) - P["brow_tilt"] * 0.004 * kk * (0.6 - bu) * (1 if True else 0)
        bthick = (0.0012 + 0.0008 * np.clip(1 - (bu + 0.6) ** 2, 0, 1)) * kk * (1.3 if not female else 1.0)
        brow = _ss(np.maximum.reduce([np.abs(Z - bcurve) - bthick, (np.abs(bu - 0.05) - 1.05) * ew / 2]), aa)
        paint(brow, hair_c * 0.8 + 0.05)

    # 鼻子：侧面一点阴影
    dn = np.sqrt(((X - 0.004 * kk) / 0.0025) ** 2 + ((Z + 0.044 * kk) / 0.004) ** 2)
    paint(np.clip(1 - dn, 0, 1), skin * 0.78, 0.8)
    # 嘴
    mz = mouth_z
    mw = P["mouth_w"] * kk
    t = X / mw
    lip = (0.75, 0.38, 0.38)
    mth = 0.0011 * kk
    m = P["mouth"]
    if m in ("line", "flat", "side", "small"):
        width = {"line": 1.0, "flat": 0.9, "side": 0.7, "small": 0.55}[m]
        shift = 0.004 * kk if m == "side" else 0.0
        tt = (X - shift) / (mw * width)
        curve = mz + (0.0012 * kk * (tt ** 2 - 0.4) if m == "line" else 0) + (0.002 * kk * tt if m == "side" else 0)
        paint(_ss(np.maximum(np.abs(Z - curve) - mth, (np.abs(tt) - 1) * mw * width), aa), lip if m != "flat" else (0.55, 0.3, 0.3))
    elif m == "smile":
        curve = mz + 0.004 * kk * (t ** 2) - 0.0015 * kk
        paint(_ss(np.maximum(np.abs(Z - curve) - mth * 1.1, (np.abs(t) - 1) * mw), aa), lip)
    elif m == "frown":
        curve = mz - 0.003 * kk * (t ** 2) + 0.001 * kk
        paint(_ss(np.maximum(np.abs(Z - curve) - mth, (np.abs(t) - 0.8) * mw), aa), lip)
    elif m == "wave":
        curve = mz + 0.0012 * kk * np.sin(t * 6)
        paint(_ss(np.maximum(np.abs(Z - curve) - mth, (np.abs(t) - 0.85) * mw), aa), lip)
    elif m in ("o", "small_open", "talk", "open_smile"):
        if m == "o":
            rx, rz, oz = 0.006, 0.0075, 0.0
        elif m == "small_open":
            rx, rz, oz = 0.0055, 0.003, 0.0
        elif m == "talk":
            rx, rz, oz = 0.0085, 0.0045, -0.0005
        else:
            rx, rz, oz = 0.012, 0.007, -0.002
        rx, rz = rx * kk, rz * kk
        cz2 = mz + oz * kk
        if m == "open_smile":
            # 上边平、下边圆
            inside = np.maximum((Z - cz2) - 0.0005 * kk, np.sqrt((X / rx) ** 2 + ((Z - cz2) / rz) ** 2) - 1)
            d = inside * rz
        else:
            d = (np.sqrt((X / rx) ** 2 + ((Z - cz2) / rz) ** 2) - 1) * min(rx, rz)
        paint(_ss(d, aa), (0.42, 0.13, 0.15))
        tongue = np.sqrt((X / (rx * 0.6)) ** 2 + ((Z - (cz2 - rz * 0.55)) / (rz * 0.45)) ** 2) - 1
        paint(_ss(tongue * rz * 0.45, aa) * _ss(d, aa), (0.85, 0.45, 0.45))
        if m == "open_smile":
            teeth = _ss(np.maximum(np.abs(Z - (cz2 - 0.0012 * kk)) - 0.0012 * kk, (np.abs(X) - rx * 0.8)), aa) * _ss(d, aa)
            paint(teeth, (1, 1, 1))
        paint(_ss(np.abs(d) - mth * 0.6, aa) * _ss(-(Z - cz2 - rz * 0.1), aa * 3), lip, 0.8)
    if P["blush"]:
        for s in (1, -1):
            d = np.sqrt(((X - s * 0.046 * kk) / 0.022) ** 2 + ((Z + 0.028 * kk) / 0.011) ** 2)
            paint(np.clip(1 - d, 0, 1) ** 1.5, (0.98, 0.5, 0.52), 0.55)
            for j in range(3):
                lx = s * 0.046 * kk + (j - 1) * 0.0065 * kk
                d2 = np.abs((X - lx) * 0.8 + (Z + 0.028 * kk) * 0.6 * -s) - 0.0005 * kk
                inside = np.maximum(d2, np.abs(Z + 0.028 * kk) - 0.004 * kk)
                paint(_ss(inside, aa), (0.85, 0.32, 0.36), 0.8)
    if P["sweat"]:
        sx, sz = -0.07 * kk, 0.03 * kk
        d = np.sqrt(((X - sx) / 0.006) ** 2 + ((Z - sz) / 0.008) ** 2) - 1
        d = np.where(Z > sz, np.maximum(np.abs(X - sx) - (sz + 0.014 * kk - Z) * 0.45, Z - sz - 0.014 * kk), d * 0.006)
        paint(_ss(d, aa), (0.55, 0.78, 0.98))
        paint(_ss(np.abs(d) - 0.0004, aa) * _ss(d - 0.0006, aa), (0.25, 0.45, 0.75), 0.8)
    return out


def face_material(cid, spec, k):
    m = bpy.data.materials.new(cid + "_face")
    m.use_nodes = True
    pix = draw_faces(cid, spec, k)
    img = bpy.data.images.new(cid + "_face", width=pix.shape[1], height=pix.shape[0], alpha=False)
    img.pixels.foreach_set(pix.ravel())
    path = os.path.join(ROOT, "build", "faces", cid + ".png")   # 只是给人看的，游戏用 glb 里内嵌的那张
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    nt = m.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    # 只是让 Blender 里预览时显示第一格；游戏里由着色器选格子
    uvn = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (1 / ATLAS_COLS, 1 / ATLAS_ROWS, 1)
    mp.inputs["Location"].default_value = (0, (ATLAS_ROWS - 1) / ATLAS_ROWS, 0)
    nt.links.new(uvn.outputs["UV"], mp.inputs["Vector"])
    nt.links.new(mp.outputs["Vector"], tex.inputs["Vector"])
    return m


# ---------------------------------------------------------------- 头发
def head_radius(S, d):
    """从头中心沿方向 d 到头皮的距离（椭球近似）"""
    c, ax, ay, az = head_shape(S, None)
    x, y, z = d.x / ax, d.y / ay, d.z / az
    return 1.0 / math.sqrt(x * x + y * y + z * z)


def sph(az_deg, el_deg):
    """方位角：0 正前方（-Y），90 角色左边（+X），180 后面；仰角：0 水平，90 头顶"""
    a, e = math.radians(az_deg), math.radians(el_deg)
    return Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))


def keep_out(S, p, margin):
    c, ax, ay, az = head_shape(S, None)
    d = p - c
    if d.length < 1e-6:
        return p
    r = head_radius(S, d.normalized()) * (1 + margin)
    if d.length < r:
        p = c + d.normalized() * r
    # 肩膀和后背：头发不要插进身体里
    k = S["_k"]
    sh = S["shoulder"][0]
    top = S["neck0"][0].z + 0.01 * k
    if p.z < top:
        rx = sh.x + 0.05 * k
        ry = 0.13 * k
        q = Vector((p.x / rx, (p.y - 0.01 * k) / ry, 0))
        if q.length < 1 and abs(p.x) > S["neck0"][1] * 1.6 or (q.length < 1 and p.y > 0.03 * k):
            q2 = q.normalized() * 1.0
            p = Vector((q2.x * rx, q2.y * ry + 0.01 * k, p.z))
    return p


def strand(S, az, el, length, flow, width, gravity=0.5, curl=0.0, n=8, keep=0.08, thick=0.4,
           end_dir=None, face_guard=True, root_in=0.05):
    """一束头发。flow：想往哪个方向梳（世界坐标），会先投影到头皮的切面上，所以发束贴着头长。"""
    c, ax, ay, az_ = head_shape(S, None)
    k = S["_k"]
    d = sph(az, el)
    rr = head_radius(S, d)
    root = c + d * rr * (1 - root_in)
    nrm0 = Vector((d.x / ax ** 2, d.y / ay ** 2, d.z / az_ ** 2)).normalized()
    flow = Vector(flow).normalized()
    t0 = flow - nrm0 * flow.dot(nrm0)
    if t0.length < 1e-4:
        t0 = Vector((0, 0, -1)) - nrm0 * (-nrm0.z)
    dirv = t0.normalized()
    step = length * k / n
    p = root.copy()
    pts = [root]
    nrm = [nrm0]
    brow = c.z + 0.016 * k
    for i in range(1, n + 1):
        t = i / n
        target = Vector((0, 0, -1)) if end_dir is None else Vector(end_dir).normalized()
        g = gravity * (0.15 + 0.5 * t)
        dirv = (dirv * (1 - g) + target * g).normalized()
        if curl:
            dirv = (Matrix.Rotation(curl * 0.22, 3, Vector((0, 0, 1))) @ dirv).normalized()
        p = p + dirv * step
        p = keep_out(S, p, keep * (0.4 + 0.6 * min(1.0, t * 3)))
        if face_guard:
            rel = p - c
            if rel.y < -ay * 0.45 and abs(rel.x) < ax * 0.75 and p.z < brow:
                # 刘海到眉毛就停：在这里收尖，不要遮住眼睛
                pts.append(p.copy() + Vector((0, 0, brow - p.z)))
                nrm.append((p - c).normalized())
                break
        pts.append(p.copy())
        rel = p - c
        nrm.append(rel.normalized() if rel.length > 1e-5 else d)
    m = len(pts) - 1
    widths = [width * k * (1 - (i / m)) ** 0.7 * (0.85 + 0.15 * math.sin(math.pi * min(1, i / m * 2))) for i in range(m + 1)]
    widths[-1] = 0
    return pts, widths, nrm, thick


def hair_strands(S, style, rnd):
    """各发型的一组发束。方位角 0 是正前方，正数往角色的左边（+X），180 是后面。"""
    out = []

    def add(*a, **kw):
        out.append(strand(S, *a, **kw))

    def j(x):
        return x + rnd.uniform(-1, 1)

    FWD = Vector((0, -1, 0))
    DN = Vector((0, 0, -1))
    BACK = Vector((0, 1, 0))
    if style in ("neat", "short"):
        sweep = -0.12 if style == "neat" else 0.0   # 刘海往角色右边扫
        for a in range(-64, 68, 8):
            add(j(a), 72 + rnd.uniform(-3, 3), 0.165 + rnd.uniform(-0.015, 0.02), FWD + Vector((sweep, 0, -0.25)), 0.05,
                gravity=0.35, n=8, keep=0.1)
        for a in range(-50, 54, 12):
            add(j(a), 60, 0.1, FWD + Vector((sweep, 0, -0.4)), 0.045, gravity=0.4, n=6, keep=0.07)
        for a in range(-180, 180, 24):   # 头顶往后
            if -70 < a < 70:
                continue
            add(j(a), 84, 0.13, BACK + DN * 0.3, 0.05, gravity=0.3, face_guard=False)
        for side in (1, -1):
            for a in range(62, 128, 12):
                add(side * j(a), 52, 0.12, DN + BACK * 0.2, 0.045, gravity=0.7, face_guard=False,
                    end_dir=Vector((side * 0.15, 0.1, -1)))
        for a in range(128, 236, 12):
            add(j(a), 55, 0.17, DN + BACK * 0.2, 0.05, gravity=0.75, face_guard=False)
            add(j(a + 6), 28, 0.09, DN, 0.045, gravity=0.8, face_guard=False)
    elif style == "messy":
        for a in range(-60, 64, 9):
            add(j(a), 68 + rnd.uniform(-4, 4), 0.17 + rnd.uniform(-0.02, 0.03),
                FWD + Vector((rnd.uniform(-0.5, 0.5), 0, -0.2)), 0.04, gravity=0.35, curl=rnd.uniform(-0.5, 0.5))
        for a in range(-180, 180, 20):
            if -70 < a < 70:
                continue
            add(j(a), 82, 0.15, BACK + Vector((rnd.uniform(-0.5, 0.5), 0, 0.3)), 0.05, gravity=0.25,
                curl=rnd.uniform(-0.8, 0.8), keep=0.1, face_guard=False)
        for side in (1, -1):
            for a in range(60, 130, 10):
                add(side * j(a), 50, 0.14, DN + BACK * 0.3, 0.045, gravity=0.45, curl=side * rnd.uniform(0.2, 0.8),
                    end_dir=Vector((side * 0.35, 0.35, -0.85)), keep=0.1, face_guard=False)
        for a in range(128, 236, 10):
            add(j(a), 55, 0.18, DN + BACK * 0.4, 0.05, gravity=0.5, curl=rnd.uniform(-0.6, 0.6),
                end_dir=Vector((rnd.uniform(-0.5, 0.5), 0.8, -0.6)), keep=0.1, face_guard=False)
        for i in range(10):   # 头顶翘起来的几撮
            a = rnd.uniform(-180, 180)
            add(a, rnd.uniform(70, 86), 0.1, sph(a, 0) + Vector((0, 0, 0.6)), 0.04, gravity=0.1,
                curl=rnd.uniform(-1, 1), keep=0.16, face_guard=False, end_dir=sph(a + 30, 30))
    elif style == "ponytail":
        tie = sph(182, 40)
        c, ax, ay, az_ = head_shape(S, None)
        for a in range(-50, 54, 11):     # 中分刘海
            sd = -1 if a < 0 else 1
            add(j(a), 70, 0.15, FWD + Vector((sd * 0.45, 0, -0.3)), 0.036, gravity=0.35)
        for a in (-8, 8):
            add(a, 76, 0.15, FWD + Vector((a * 0.03, 0, -0.3)), 0.04, gravity=0.35)
        for side in (1, -1):              # 两边垂到下巴的鬓发
            add(side * 52, 42, 0.2, DN + FWD * 0.15, 0.026, gravity=0.85, keep=0.1, face_guard=False)
            add(side * 64, 44, 0.15, DN, 0.032, gravity=0.85, keep=0.09, face_guard=False)
        for a in range(-180, 180, 13):    # 其余往后梳到发圈
            for el in (36, 62, 82):
                if -64 < a < 64 and el < 80:
                    continue
                d = sph(a, el)
                to_tie = tie - d
                if to_tie.length < 0.3:
                    continue
                add(j(a), el, to_tie.length * ax * 0.95, to_tie, 0.05, gravity=0.0, n=6, end_dir=to_tie, keep=0.06,
                    face_guard=False)
    elif style == "long":
        for a in range(-54, 58, 9):      # 齐刘海
            add(j(a), 72, 0.16, FWD + DN * 0.4, 0.036, gravity=0.45)
        for a in range(-180, 180, 22):
            if -70 < a < 70:
                continue
            add(j(a), 84, 0.13, BACK + DN * 0.3, 0.05, gravity=0.3, face_guard=False)
        for side in (1, -1):
            for a in (66, 80, 94, 108):
                add(side * a, 48, 0.34 if a > 70 else 0.24, DN + BACK * 0.15, 0.045, gravity=0.9, keep=0.1,
                    face_guard=False)
        for a in range(118, 246, 10):
            add(j(a), 50, 0.44, DN + BACK * 0.2, 0.055, gravity=0.85, keep=0.1, face_guard=False)
    elif style in ("bob", "shoulder"):
        ln = 0.18 if style == "bob" else 0.27
        for a in range(-54, 58, 10):
            add(j(a), 71, 0.155, FWD + DN * 0.4 + Vector((0.15, 0, 0)), 0.038, gravity=0.45)
        for a in range(-180, 180, 22):
            if -70 < a < 70:
                continue
            add(j(a), 84, 0.13, BACK + DN * 0.3, 0.05, gravity=0.3, face_guard=False)
        for side in (1, -1):
            for a in (62, 76, 90, 104, 118):
                end = Vector((-side * 0.4, 0.1, -1)) if style == "bob" else DN
                add(side * a, 46, ln, DN + BACK * 0.1, 0.05, gravity=0.85, keep=0.12, end_dir=end, face_guard=False)
        for a in range(128, 236, 11):
            end = Vector((0, -0.5, -1)) if style == "bob" else DN
            add(j(a), 50, ln + 0.02, DN + BACK * 0.2, 0.055, gravity=0.85, keep=0.12, end_dir=end, face_guard=False)
    elif style == "buzz":
        for i in range(30):
            a = rnd.uniform(-180, 180)
            el = rnd.uniform(25, 86)
            if -70 < a < 70 and el < 60:
                continue
            add(a, el, 0.03, sph(a + 90, 0), 0.03, gravity=0.0, n=3, keep=0.03, face_guard=False)
    return out


def build_hair(cid, spec, S, mats, head_ob):
    rnd = random.Random(hash(cid) & 0xffff)
    k = S["_k"]
    c, ax, ay, az = head_shape(S, spec)
    style = spec["hair"]
    bm = bmesh.new()
    # 头皮壳：头的上半部分外扩一点，盖住发束根部的缝
    hb = bmesh.new()
    hb.from_mesh(head_ob.data)
    hairline = {"buzz": 0.045, "neat": 0.035, "short": 0.035}.get(style, 0.03)
    dead = []
    for f in hb.faces:
        cc = f.calc_center_median() - c
        if abs(cc.x) > ax * 1.05:   # 耳朵
            dead.append(f)
            continue
        front = cc.y < -ay * 0.35
        z_lim = (hairline + 0.012) * k if front else (-0.07 * k if cc.y > ay * 0.2 else -0.015 * k)
        if style in ("long", "bob", "shoulder", "ponytail") and not front:
            z_lim = -0.06 * k
        if cc.z < z_lim:
            dead.append(f)
    bmesh.ops.delete(hb, geom=dead, context="FACES")
    hb.normal_update()
    for v in hb.verts:
        v.co += (v.co - c).normalized() * (0.006 if style != "buzz" else 0.004) * k
    tmp = bpy.data.meshes.new("tmp")
    hb.to_mesh(tmp)
    hb.free()
    bm.from_mesh(tmp)
    bpy.data.meshes.remove(tmp)
    if style != "buzz" or True:
        for pts, widths, nrm, thick in hair_strands(S, style, rnd):
            loft(bm, pts, widths, thick, nrm, sides=6)
    # 马尾
    extra_faces = []
    if style == "ponytail":
        tie_c = c + sph(182, 38) * head_radius(S, sph(182, 38)) * 1.02
        for i in range(9):
            a = i / 9 * 2 * math.pi
            off = Vector((math.cos(a) * 0.014, math.sin(a) * 0.01, 0)) * k
            pts = []
            p = tie_c + off
            dirv = Vector((rnd.uniform(-0.15, 0.15), 1.0, 0.25)).normalized()
            n = 9
            for j in range(n + 1):
                pts.append(p.copy())
                dirv = (dirv * 0.72 + Vector((0, 0.05, -1)) * 0.28).normalized()
                p = p + dirv * (0.3 * k / n)
            widths = [(0.03 + 0.012 * math.sin(math.pi * j / n * 0.8)) * k * (1 - j / n) ** 0.6 for j in range(n + 1)]
            widths[-1] = 0
            nrm = [Vector((math.cos(a), 0, math.sin(a)))] * (n + 1)
            loft(bm, pts, widths, 0.55, nrm, sides=6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    ob = new_obj(cid + "_hair", bm)
    ob.data.materials.append(mats["hair"])
    smooth(ob)
    # 发束的 UV：用高度当 v，给 Godot 里的高光带用
    uv = ob.data.uv_layers.new(name="UVMap")
    for p in ob.data.polygons:
        for li in p.loop_indices:
            co = ob.data.vertices[ob.data.loops[li].vertex_index].co - c
            uv.data[li].uv = (0.5 + math.atan2(co.x, -co.y) / (2 * math.pi), (co.z / az) * 0.5 + 0.5)
    return ob


def build_accessories(cid, spec, S, mats):
    """眼镜、发带、贝雷帽、发圈、绷带"""
    k = S["_k"]
    c, ax, ay, az = head_shape(S, spec)
    bm = bmesh.new()
    acc_faces, dark_faces, white_faces = [], [], []
    if spec.get("glasses"):
        ez = c.z - 0.004 * k
        fy = c.y - ay * 0.93 - 0.006 * k
        for s in (1, -1):
            cx = s * 0.038 * k
            path = []
            for j in range(17):
                a = 2 * math.pi * j / 16
                x = math.cos(a)
                z = math.sin(a)
                # 圆角矩形
                x = math.copysign(abs(x) ** 0.6, x) * 0.022 * k
                z = math.copysign(abs(z) ** 0.6, z) * 0.014 * k
                path.append(Vector((cx + x, fy - 0.004 * k * (1 - abs(x) / (0.022 * k)), ez + z)))
            dark_faces += loft(bm, path, [0.0013 * k] * len(path), 1.0, None, sides=4, close_tip=False)
            # 镜腿
            arm = [Vector((s * 0.06 * k, fy + 0.004, ez + 0.006 * k)), Vector((s * ax * 1.02, c.y, ez + 0.008 * k)),
                   Vector((s * ax * 0.98, c.y + ay * 0.6, ez - 0.012 * k))]
            dark_faces += loft(bm, arm, [0.0012 * k] * 3, 1.0, None, sides=4, close_tip=False)
        bridge = [Vector((-0.016 * k, fy - 0.003, ez + 0.006 * k)), Vector((0, fy - 0.004, ez + 0.008 * k)), Vector((0.016 * k, fy - 0.003, ez + 0.006 * k))]
        dark_faces += loft(bm, bridge, [0.0012 * k] * 3, 1.0, None, sides=4, close_tip=False)
    if spec["hair"] == "buzz":
        # 红色发带
        path = []
        for j in range(33):
            a = 2 * math.pi * j / 32
            d = Vector((math.sin(a), -math.cos(a), 0))
            zz = 0.072 * k - 0.016 * k * math.cos(a)
            dd = Vector((d.x, d.y, zz / az)).normalized()
            r = head_radius(S, dd)
            p = c + dd * r * 1.06
            path.append(p)
        acc_faces += loft(bm, path, [0.009 * k] * len(path), 0.3, [(p - c).normalized() for p in path], sides=6, close_tip=False)
    if spec.get("beret"):
        r = bmesh.ops.create_uvsphere(bm, u_segments=20, v_segments=8, radius=1.0)
        rot = Matrix.Rotation(math.radians(-18), 3, "Y") @ Matrix.Rotation(math.radians(-8), 3, "X")
        top = c + Vector((-0.01 * k, 0.01 * k, az * 0.92))
        for v in r["verts"]:
            v.co = rot @ Vector((v.co.x * 0.125 * k, v.co.y * 0.125 * k, v.co.z * 0.035 * k)) + top
        acc_faces += list({f for v in r["verts"] for f in v.link_faces})
    if spec["hair"] == "ponytail":
        tie_c = c + sph(182, 38) * head_radius(S, sph(182, 38)) * 1.03
        r = bmesh.ops.create_uvsphere(bm, u_segments=12, v_segments=6, radius=1.0)
        for v in r["verts"]:
            v.co = Vector((v.co.x * 0.02, v.co.y * 0.012, v.co.z * 0.02)) * k + tie_c
        acc_faces += list({f for v in r["verts"] for f in v.link_faces})
    if spec.get("bandage"):
        # 右手腕缠着运动绷带（带伤打最后一个赛季）
        a = node_pos(S, "wrist", -1)
        b = node_pos(S, "elbow", -1)
        axis = (a - b).normalized()
        r = bmesh.ops.create_cone(bm, cap_ends=False, segments=12, radius1=S["wrist"][1] * 1.35, radius2=S["wrist"][1] * 1.5, depth=0.07 * k)
        rot = Vector((0, 0, 1)).rotation_difference(axis)
        for v in r["verts"]:
            v.co = rot @ v.co + a - axis * 0.03 * k
        white_faces += list({f for v in r["verts"] for f in v.link_faces})
    if not bm.faces:
        bm.free()
        return None
    for fc in dark_faces:
        fc.material_index = 1
    for fc in white_faces:
        fc.material_index = 2
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    ob = new_obj(cid + "_acc", bm)
    ob.data.materials.append(mats["accent2"])
    ob.data.materials.append(mats["glasses"])
    ob.data.materials.append(mats["bandage"])
    smooth(ob)
    return ob


# ---------------------------------------------------------------- 骨骼
BONES = [
    # 名字, 从, 到, 父
    ("hips", "pelvis", "waist", None),
    ("spine", "waist", "chest", "hips"),
    ("chest", "chest", "neck0", "spine"),
    ("neck", "neck0", "neck1", "chest"),
    ("head", "neck1", "_top", "neck"),
    ("shoulder_{s}", "upchest", "shoulder", "chest"),
    ("upper_arm_{s}", "shoulder", "elbow", "shoulder_{s}"),
    ("forearm_{s}", "elbow", "wrist", "upper_arm_{s}"),
    ("hand_{s}", "wrist", "tip", "forearm_{s}"),
    ("thigh_{s}", "hip", "knee", "hips"),
    ("shin_{s}", "knee", "ankle", "thigh_{s}"),
    ("foot_{s}", "ankle", "ball", "shin_{s}"),
    ("toe_{s}", "ball", "toe", "foot_{s}"),
]


def build_armature(cid, S):
    arm = bpy.data.armatures.new(cid + "_rig")
    ob = bpy.data.objects.new(cid, arm)
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.mode_set(mode="EDIT")
    c, ax, ay, az = head_shape(S, None)
    made = {}
    for name, a, b, parent in BONES:
        sides = [("L", 1), ("R", -1)] if "{s}" in name else [("", 0)]
        for sl, s in sides:
            n = name.format(s=sl)
            eb = arm.edit_bones.new(n)
            eb.head = node_pos(S, a, s or 1)
            if a == "upchest":
                eb.head = node_pos(S, "upchest") + Vector((s * 0.03 * S["_k"], 0, 0.02 * S["_k"]))
            eb.tail = (c + Vector((0, 0, az))) if b == "_top" else node_pos(S, b, s or 1)
            eb.roll = 0
            if parent:
                eb.parent = made[parent.format(s=sl)]
                eb.use_connect = False
            made[n] = eb
    bpy.ops.object.mode_set(mode="OBJECT")
    return ob


def bind(rig, parts, body, rigid_head):
    """身体用自动权重；衣服从身体上抄最近点的权重；头、头发、配饰全绑在头骨上。"""
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    # 身体的最近点查找
    from mathutils.kdtree import KDTree
    kd = KDTree(len(body.data.vertices))
    for v in body.data.vertices:
        kd.insert(v.co, v.index)
    kd.balance()
    gnames = {g.index: g.name for g in body.vertex_groups}
    for ob in parts:
        if ob is None:
            continue
        for g in body.vertex_groups:
            if ob.vertex_groups.get(g.name) is None:
                ob.vertex_groups.new(name=g.name)
        for v in ob.data.vertices:
            hits = kd.find_n(v.co, 4)
            acc = {}
            tot = 0
            for co, idx, d in hits:
                wgt = 1 / (d + 0.004)
                tot += wgt
                for ge in body.data.vertices[idx].groups:
                    acc[gnames[ge.group]] = acc.get(gnames[ge.group], 0) + ge.weight * wgt
            for gname, w in acc.items():
                if w / tot > 0.01:
                    ob.vertex_groups[gname].add([v.index], w / tot, "REPLACE")
    for ob in rigid_head:
        if ob is None:
            continue
        g = ob.vertex_groups.get("head") or ob.vertex_groups.new(name="head")
        g.add([v.index for v in ob.data.vertices], 1.0, "REPLACE")
    # 合成一个网格
    bpy.ops.object.select_all(action="DESELECT")
    allp = [body] + [p for p in parts + rigid_head if p is not None]
    for p in allp:
        p.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()
    body.name = rig.name + "_mesh"
    body.parent = rig
    mod = body.modifiers.get("Armature") or body.modifiers.new("Armature", "ARMATURE")
    mod.object = rig
    return body


# ---------------------------------------------------------------- 动画
FPS = 30


def bone_axis_rot(rig, bone, axis_world, angle_deg):
    """绕"骨架静止时的世界方向"转一个角度，换算成这根骨头自己坐标系里的四元数"""
    b = rig.data.bones[bone]
    m = b.matrix_local.to_3x3()
    local = m.inverted() @ Vector(axis_world)
    if local.length < 1e-6:
        return Quaternion()
    return Quaternion(local.normalized(), math.radians(angle_deg))


def toward(rig, bone, direction, angle_deg):
    """把骨头往某个方向摆"""
    b = rig.data.bones[bone]
    d = (b.tail_local - b.head_local).normalized()
    axis = d.cross(Vector(direction))
    if axis.length < 1e-6:
        return Quaternion()
    return bone_axis_rot(rig, bone, axis.normalized(), angle_deg)


FWD = (0, -1, 0)
DOWN = (0, 0, -1)
UP = (0, 0, 1)
X = (1, 0, 0)
Z = (0, 0, 1)
Y = (0, 1, 0)


def arm_base(rig, s, pose, t):
    """不同站姿下手臂的基础角度。s = "L"/"R"，sgn 是这一侧在 X 上的正负"""
    sgn = 1 if s == "L" else -1
    q = {}
    # 绑定姿势是 A 字（手臂离身体 40°），先放下来贴近身体
    down = 31
    q["upper_arm_" + s] = toward(rig, "upper_arm_" + s, DOWN, down)
    q["forearm_" + s] = toward(rig, "forearm_" + s, FWD, 10)
    q["hand_" + s] = Quaternion()
    if pose == "pockets":
        q["upper_arm_" + s] = toward(rig, "upper_arm_" + s, DOWN, 27) @ Quaternion()
        q["upper_arm_" + s] = bone_axis_rot(rig, "upper_arm_" + s, X, 8) @ q["upper_arm_" + s]
        q["forearm_" + s] = toward(rig, "forearm_" + s, FWD, 38) @ toward(rig, "forearm_" + s, (-sgn, 0, 0), 25)
    elif pose == "front":    # 双手轻轻叠在身前，右手在外
        out = 7 if s == "R" else 0
        q["upper_arm_" + s] = bone_axis_rot(rig, "upper_arm_" + s, X, -14 - out * .5) @ toward(rig, "upper_arm_" + s, DOWN, 33)
        q["forearm_" + s] = toward(rig, "forearm_" + s, (-sgn * 0.8, -0.5, 0), 44 + out * .5)
        q["hand_" + s] = toward(rig, "hand_" + s, DOWN, 8)
    elif pose == "behind":
        q["upper_arm_" + s] = bone_axis_rot(rig, "upper_arm_" + s, X, 16) @ toward(rig, "upper_arm_" + s, DOWN, 33)
        q["forearm_" + s] = toward(rig, "forearm_" + s, (-sgn * 0.8, 0.6, 0), 55)
    return q


def turned(rig, q, loc, bone):
    """按已经摆好的上级骨头，算这根骨头的根部现在在哪、上级一共转了多少（都用世界方向）"""
    chain = []
    b = rig.data.bones[bone]
    while b:
        chain.append(b)
        b = b.parent
    chain.reverse()
    D, pos, prev = Quaternion(), None, None
    for b in chain:
        pos = b.head_local + loc if prev is None else pos + D @ (b.head_local - prev.head_local)
        if b.name == bone:
            break
        m = b.matrix_local.to_quaternion()
        D = D @ (m @ q.get(b.name, Quaternion()) @ m.inverted())
        prev = b
    return pos, D


def aim(rig, q, bone, D, want):
    """让 bone 转到 want（世界方向的总旋转），D 是它上级的总旋转"""
    m = rig.data.bones[bone].matrix_local.to_quaternion()
    q[bone] = m.inverted() @ (D.inverted() @ want) @ m


def two_bones(a, b, root, goal, pole):
    """两段骨头长 a、b，从 root 伸到 goal，中间的关节往 pole 那边弯。返回两段各自的方向"""
    d = goal - root
    n = min(d.length, (a + b) * .995)
    d.normalize()
    side = Vector(pole) - d * Vector(pole).dot(d)
    side.normalize()
    k = (a * a + n * n - b * b) / (2 * a * n)
    mid = d * (a * k) + side * (a * math.sqrt(max(0, 1 - k * k)))
    return mid.normalized(), (d * n - mid).normalized()


def arm_to(rig, q, loc, s, wrist, pole, point, palm):
    """手腕放到 wrist，手肘往 pole 弯，手指朝 point，手心朝 palm"""
    B = rig.data.bones
    ua, fa, ha = B["upper_arm_" + s], B["forearm_" + s], B["hand_" + s]
    q["shoulder_" + s] = Quaternion()
    root, D = turned(rig, q, loc, "upper_arm_" + s)
    d1, d2 = two_bones(ua.length, fa.length, root, Vector(wrist), pole)
    r1, r2 = (ua.tail_local - ua.head_local).normalized(), (fa.tail_local - fa.head_local).normalized()
    w1 = (D @ r1).rotation_difference(d1) @ D
    w2 = (w1 @ r2).rotation_difference(d2) @ w1
    # 手：静止时手指朝 r3，手心朝 p3（绑定姿势是 A 字，手心朝下偏里）
    sgn = 1 if s == "L" else -1
    r3 = (ha.tail_local - ha.head_local).normalized()

    def frame(d, n):
        d = Vector(d).normalized()
        n = Vector(n)
        n = (n - d * n.dot(d)).normalized()
        return Matrix((d, n, d.cross(n))).transposed()
    w3 = (frame(point, palm) @ frame(r3, (-sgn * .766, 0, -.643)).inverted()).to_quaternion()
    # 手腕拧的一半分给前臂，不然手腕会拧成麻花
    rel = w3 @ w2.inverted()
    twist = 2 * math.atan2(Vector((rel.x, rel.y, rel.z)).dot(d2), rel.w)
    twist = (twist + math.pi) % (2 * math.pi) - math.pi
    w2 = Quaternion(d2, twist * .6) @ w2
    aim(rig, q, "upper_arm_" + s, D, w1)
    aim(rig, q, "forearm_" + s, w1, w2)
    aim(rig, q, "hand_" + s, w2, w3)


def hold_arms(rig, q, loc):
    """两只手在肚子前面捧着一样东西（杯子、本子）"""
    c, D = turned(rig, q, loc, "chest")
    for s, sgn in (("L", 1), ("R", -1)):
        at = c + D @ Vector((sgn * .062, -.235, -.035))
        arm_to(rig, q, loc, s, at, (sgn * .75, .35, -.8), (-sgn * .42, -.75, .3), (-sgn, .1, .12))


SITS = ("sit", "sit_desk", "sit_back", "sit_hold")
SEAT = 0.455     # 椅面离地多高：课椅、长凳、沙发、看台都差不多


def sit_pose(rig, name, q, br, nod):
    """坐着的各种姿势。大腿贴着椅面，脚底踩在地上：按每个人的腿长算。返回 hips 的位移
    sit：手放腿上；sit_desk：手放桌上；sit_back：反着坐，胳膊叠在椅背上；sit_hold：捧着东西"""
    B = rig.data.bones
    girl = B["thigh_L"].head_local.x < 0.08    # 女生的胯窄一点
    joint = SEAT + (0.06 if girl else 0.085)     # 髋关节离地 = 椅面 + 大腿下半边的厚度
    loc = Vector((0, 0.02, joint - B["thigh_L"].head_local.z))
    lean = {"sit_back": 9, "sit_desk": 6}.get(name, 3)
    q["spine"] = bone_axis_rot(rig, "spine", X, lean * .5)
    q["chest"] = bone_axis_rot(rig, "chest", X, lean * .5 - 1.0 * br)
    q["head"] = bone_axis_rot(rig, "head", X, {"sit_back": -4, "sit_desk": 4}.get(name, 3) + 1.2 * nod)
    for s, sgn in (("L", 1), ("R", -1)):
        # 膝盖往外开多少度：女生并拢，反着坐要跨过椅背
        out = math.radians(50 if name == "sit_back" else (-5 if girl else 9))
        root, D = turned(rig, q, loc, "thigh_" + s)
        th = Vector((sgn * math.sin(out), -math.cos(out), 0))
        ankle = B["foot_" + s].head_local.z
        c = min(1, (joint - ankle) / B["shin_" + s].length)
        # 桌子底下脚往回收，别踢到横杆；别的时候往前伸一点
        back = 1 if name in ("sit_desk", "sit_back") else -1
        sh = Vector((0, back * math.sqrt(1 - c * c), -c))
        w = D
        for b, d in (("thigh_" + s, th), ("shin_" + s, sh)):
            r = (B[b].tail_local - B[b].head_local).normalized()
            # 先绕 X 轴往前抬，再绕竖轴往外开：膝盖骨朝上，不会歪
            yaw = Quaternion(Z, math.atan2(th.x, -th.y)) if b.startswith("thigh") else Quaternion(Z, math.atan2(th.x, -th.y) * (.5 if name == "sit_back" else 0))
            flat = yaw.inverted() @ d
            new = yaw @ Quaternion(X, math.atan2(flat.y, -flat.z) - math.atan2(r.y, -r.z))
            aim(rig, q, b, w, new)
            w = new
        aim(rig, q, "foot_" + s, w, Quaternion(Z, sgn * math.radians(25 if name == "sit_back" else (0 if girl else 6))))
        top = joint + (0.062 if girl else 0.082)     # 大腿上面
        if name == "sit":
            arm_to(rig, q, loc, s, (sgn * (.06 if girl else .115), -.2, top + .035), (sgn, .5, -.3), (-sgn * (.5 if girl else .15), -1, -.12), (0, -.1, -1))
        elif name == "sit_desk":
            arm_to(rig, q, loc, s, (sgn * .13, -.33 - .02 * sgn, .79), (sgn, .25, -.5), (-sgn * .75, -.6, -.06), (0, 0, -1))
        elif name == "sit_back":
            arm_to(rig, q, loc, s, (-sgn * .07, -.2 - .02 * sgn, .885 + .012 * sgn), (sgn, -.1, -.1), (-sgn, -.1, -.1), (0, 0, -1))
    if name == "sit_hold":
        hold_arms(rig, q, loc)
    return loc


def pose_frame(rig, name, p, idle):
    """p ∈ [0,1)：这个动作的第几分之几。返回 {骨头: 四元数} 和 hips 的位移"""
    q = {}
    loc = Vector((0, 0, 0))
    two = 2 * math.pi * p
    s, c = math.sin(two), math.cos(two)
    for side in ("L", "R"):
        q.update(arm_base(rig, side, idle if name in ("idle", "talk") else "relaxed", p))
    if name in ("idle", "talk"):
        br = math.sin(two)
        q["chest"] = bone_axis_rot(rig, "chest", X, -1.2 * br)
        q["spine"] = bone_axis_rot(rig, "spine", Y, 1.0 * math.sin(two))
        q["hips"] = bone_axis_rot(rig, "hips", Y, -1.5)
        q["head"] = bone_axis_rot(rig, "head", X, 1.5 * math.sin(two + 1)) @ bone_axis_rot(rig, "head", Y, 1.2)
        q["thigh_L"] = bone_axis_rot(rig, "thigh_L", Y, -2.0)
        q["thigh_R"] = bone_axis_rot(rig, "thigh_R", Y, -1.0) @ toward(rig, "thigh_R", FWD, 4)
        q["shin_R"] = toward(rig, "shin_R", (0, 1, 0), 7)
        q["foot_R"] = toward(rig, "foot_R", DOWN, 3)
        loc = Vector((0.004 * math.sin(two), 0, -0.004 - 0.002 * br))
        if name == "talk":
            # 右手抬起来比划，头点一点
            g = math.sin(two * 2)
            q["upper_arm_R"] = bone_axis_rot(rig, "upper_arm_R", X, -22 - 4 * g) @ toward(rig, "upper_arm_R", DOWN, 30)
            q["forearm_R"] = toward(rig, "forearm_R", (0.3, -1, 0.6), 75 + 8 * g)
            q["hand_R"] = toward(rig, "hand_R", (0, 0, 1), 20 * g)
            q["head"] = bone_axis_rot(rig, "head", X, 3 * math.sin(two * 3)) @ bone_axis_rot(rig, "head", Z, 3 * math.sin(two))
    elif name in ("walk", "run"):
        run = name == "run"
        A = 40 if run else 24
        q["thigh_L"] = toward(rig, "thigh_L", FWD, A * s - (8 if run else 0))
        q["thigh_R"] = toward(rig, "thigh_R", FWD, -A * s - (8 if run else 0))
        kneeL = (14 + 72 * max(0, c) ** 1.2) if run else (5 + 42 * max(0, c) ** 1.3)
        kneeR = (14 + 72 * max(0, -c) ** 1.2) if run else (5 + 42 * max(0, -c) ** 1.3)
        q["shin_L"] = toward(rig, "shin_L", (0, 1, 0), kneeL)
        q["shin_R"] = toward(rig, "shin_R", (0, 1, 0), kneeR)
        q["foot_L"] = toward(rig, "foot_L", UP, -10 * s + (5 if run else 0))
        q["foot_R"] = toward(rig, "foot_R", UP, 10 * s + (5 if run else 0))
        arm_a = 38 if run else 16
        elbow = 85 if run else 18
        for side, sg in (("L", -1), ("R", 1)):
            base = toward(rig, "upper_arm_" + side, DOWN, 31 if not run else 26)
            q["upper_arm_" + side] = toward(rig, "upper_arm_" + side, FWD, sg * arm_a * s) @ base
            q["forearm_" + side] = toward(rig, "forearm_" + side, FWD, elbow + (10 * sg * s if run else 6 * sg * s))
        lean = 13 if run else 3
        q["spine"] = bone_axis_rot(rig, "spine", X, lean * 0.6) @ bone_axis_rot(rig, "spine", Z, -6 * s if run else -3 * s)
        q["chest"] = bone_axis_rot(rig, "chest", X, lean * 0.4) @ bone_axis_rot(rig, "chest", Z, -8 * s if run else -5 * s)
        q["hips"] = bone_axis_rot(rig, "hips", Z, (9 if run else 6) * s) @ bone_axis_rot(rig, "hips", Y, 2 * c)
        q["head"] = bone_axis_rot(rig, "head", X, -lean * 0.6) @ bone_axis_rot(rig, "head", Z, 4 * s)
        bob = 0.045 if run else 0.018
        loc = Vector((0, 0, bob * (math.cos(2 * two) * 0.5 + 0.5) - bob * 0.9))
    elif name in SITS:
        loc = sit_pose(rig, name, q, math.sin(two), math.sin(two + 1))
    elif name in ("give", "wave", "lean", "write", "down", "hold"):
        # 过场用的姿势：身体轻轻呼吸，手臂摆在固定位置
        br = math.sin(two)
        q["chest"] = bone_axis_rot(rig, "chest", X, -1.2 * br)
        loc = Vector((0, 0, -0.004 - 0.002 * br))
        if name == "give":      # 右手往前递东西
            q["upper_arm_R"] = toward(rig, "upper_arm_R", FWD, 48 + 2 * br) @ toward(rig, "upper_arm_R", DOWN, 31)
            q["forearm_R"] = toward(rig, "forearm_R", FWD, 32)
            q["hand_R"] = toward(rig, "hand_R", UP, 15)
            q["spine"] = bone_axis_rot(rig, "spine", X, 4)
        elif name == "wave":    # 右手举起来左右挥
            q["upper_arm_R"] = toward(rig, "upper_arm_R", UP, 62)
            q["forearm_R"] = toward(rig, "forearm_R", UP, 100 + 16 * math.sin(two * 3))
            q["head"] = bone_axis_rot(rig, "head", Y, 4)
        elif name == "lean":    # 面朝栏杆，两只手搭在上面
            for side in ("L", "R"):
                q["upper_arm_" + side] = toward(rig, "upper_arm_" + side, FWD, 46) @ toward(rig, "upper_arm_" + side, DOWN, 31)
                q["forearm_" + side] = toward(rig, "forearm_" + side, FWD, 62)
            q["spine"] = bone_axis_rot(rig, "spine", X, 5)
            q["chest"] = bone_axis_rot(rig, "chest", X, 4 - 1.2 * br)
            q["head"] = bone_axis_rot(rig, "head", X, -5 + 1.5 * math.sin(two + 1))
        elif name == "write":   # 在黑板上写字
            q["upper_arm_R"] = toward(rig, "upper_arm_R", FWD, 88 + 4 * math.sin(two)) @ toward(rig, "upper_arm_R", DOWN, 31)
            q["forearm_R"] = toward(rig, "forearm_R", UP, 38 + 7 * math.sin(two * 3))
            q["head"] = bone_axis_rot(rig, "head", X, -8)
        else:                   # hold：两只手捧着东西；down：捧着，低头看
            down = name == "down"
            q["chest"] = bone_axis_rot(rig, "chest", X, (5 if down else 2) - 1.2 * br)
            q["head"] = bone_axis_rot(rig, "head", X, (22 if down else 2) + 1.0 * br)
            hold_arms(rig, q, loc)
    return q, loc


ACTIONS = {"idle": 3.0, "walk": 1.0, "run": 0.62, "talk": 2.4, "sit": 3.0, "sit_desk": 3.0, "sit_back": 3.0, "sit_hold": 3.0,
    "hold": 3.0, "give": 2.4, "wave": 1.6, "lean": 3.0, "write": 2.0, "down": 3.0}


def make_actions(rig, idle_pose):
    rig.animation_data_create()
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="POSE")
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
    for name, period in ACTIONS.items():
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
        rig.animation_data.action = act
        frames = max(2, round(period * FPS))
        for fr in range(frames + 1):
            p = (fr % frames) / frames
            q, loc = pose_frame(rig, name, p, idle_pose)
            for pb in rig.pose.bones:
                pb.rotation_quaternion = q.get(pb.name, Quaternion())
                pb.location = (0, 0, 0)
                pb.keyframe_insert("rotation_quaternion", frame=fr)
            hips = rig.pose.bones["hips"]
            # hips 的位移要换到骨头自己的坐标系
            m = rig.data.bones["hips"].matrix_local.to_3x3()
            hips.location = m.inverted() @ loc
            hips.keyframe_insert("location", frame=fr)
    rig.animation_data.action = None
    for pb in rig.pose.bones:
        pb.rotation_quaternion = Quaternion()
        pb.location = (0, 0, 0)
    bpy.ops.object.mode_set(mode="OBJECT")


# ---------------------------------------------------------------- 组装
def make(cid):
    spec = CAST[cid]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    S = skeleton(spec)
    k = S["_k"]
    accent = spec["accent"]
    pre = cid + "_"
    mats = {
        "skin": mat(pre + "skin", spec["skin"], spec),
        "shirt": mat(pre + "shirt", SHIRT, spec),
        "blazer": mat(pre + "blazer", NAVY, spec),
        "cardigan": mat(pre + "cardigan", "#cfc3a6", spec),
        "trousers": mat(pre + "trousers", GREY, spec),
        "skirt": mat(pre + "skirt", SKIRT, spec),
        "socks": mat(pre + "socks", SOCK, spec),
        "shoes": mat(pre + "shoes", LOAFER if cid != "dazhuang" else "#e9e6e0", spec),
        "accent": mat(pre + "accent", accent, spec),
        "accent2": mat(pre + "accent2", {"dazhuang": "#d8423a", "suwan": "#7a2e3a"}.get(cid, accent), spec),
        "hair": mat(pre + "hair", spec["hair_c"], spec),
        "glasses": mat(pre + "glasses", "#2a2630", spec),
        "bandage": mat(pre + "bandage", "#f4f1ea", spec),
        "button": mat(pre + "button", "#c9a65a", spec),
    }
    mats["face"] = face_material(cid, spec, k)
    body = build_body(cid, spec, S, mats)
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    jacket = build_jacket(cid, spec, S, body, mats, bvh)
    jacket_ob = jacket[0] if jacket else None
    skirt = build_skirt(cid, spec, S, mats) if spec["sex"] == "f" else None
    collar = build_collar_tie(cid, spec, S, mats, bvh, jacket)
    head = build_head(cid, spec, S, mats)
    hair = build_hair(cid, spec, S, mats, head)
    acc = build_accessories(cid, spec, S, mats)
    rig = build_armature(cid, S)
    # 配饰里的绷带在脚上，单独绑
    head_parts = [head, hair]
    body_parts = [jacket_ob, skirt, collar]
    if acc is not None:
        if spec.get("bandage"):
            body_parts.append(acc)
        else:
            head_parts.append(acc)
    mesh = bind(rig, body_parts, body, head_parts)
    make_actions(rig, spec["idle"])
    tris = sum(len(p.vertices) - 2 for p in mesh.data.polygons)
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, cid + ".glb")
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    mesh.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", use_selection=True, export_animations=True,
        export_animation_mode="ACTIONS", export_apply=False, export_yup=True, export_skins=True,
        export_force_sampling=True, export_image_format="AUTO",
    )
    print("角色 %s：%d 三角面 → %s" % (cid, tris, path))
    if "--blend" in sys.argv:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "..", "..", "..", "build", cid + ".blend"))


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--old-models" not in argv:
        sys.exit("这会用旧模型盖掉现在的角色。改长相请用 tools/import_vroid.py；真的要旧模型就加上 --old-models")
    names = [a for a in argv if not a.startswith("--")] or list(CAST.keys())
    for n in names:
        make(n)


if __name__ == "__main__":
    main()
