"""Ludo: Heist -- Battle Royale: stylised 2.5D asset pipeline (Blender 4.2+ / 5.x).

Builds every 3D prop from code, exports .glb files for Godot, and renders the
transparent PNG UI icons (crew avatars, coin, loot, gadgets) used by the HUD.

The board itself is generated from board.json, so the 3D tiles always match the
rules graph (tile objects are named Tile_<id>, bases Base_<seat>, etc.).

Run (from repo root):
  "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" -b --factory-startup \
      --python tools/blender/generate_heist_assets.py -- [--models] [--icons]
With no flags both models and icons are produced.

Axis note: Blender is Z-up; glTF export converts to Godot Y-up as
  Godot (x, y, z) = Blender (x, z, -y).  Board json pos [x, z] -> Blender (x, -z).
"""
import bpy
import bmesh
import json
import math
import os
import sys

import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MODEL_DIR = os.path.join(ROOT, "client", "assets", "models")
ICON_DIR = os.path.join(ROOT, "client", "assets", "ui", "icons")
BOARD_JSON = os.path.join(ROOT, "client", "data", "board.json")
FONT = os.path.join(ROOT, "client", "assets", "fonts", "LilitaOne-Regular.ttf")
os.makedirs(MODEL_DIR, exist_ok=True)
os.makedirs(ICON_DIR, exist_ok=True)

CREWS = {
    "blue": (0.13, 0.50, 0.96),
    "green": (0.13, 0.74, 0.34),
    "yellow": (1.00, 0.77, 0.08),
    "red": (0.93, 0.22, 0.20),
}

TILE_TOP = 0.22       # Godot Board3DBuilder.TILE_TOP_Y
BASE_TOP = 0.28
CENTER_TOP = 0.40


# ----------------------------------------------------------------------------
# Generic helpers
# ----------------------------------------------------------------------------

def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def srgb_to_linear(rgb):
    """Colours in this script are written as sRGB (what you see); shader inputs are linear.

    Skipping this conversion is what made every exported model look washed out."""
    return tuple(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb)


def make_mat(name, color, roughness=0.6, metallic=0.0, emission=None, strength=0.0, alpha=1.0):
    mat = bpy.data.materials.get(name)
    if mat is not None:
        return mat
    color = srgb_to_linear(color)
    if emission is not None:
        emission = srgb_to_linear(emission)
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if emission is not None and strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = strength
    if alpha < 1.0:
        bsdf.inputs["Alpha"].default_value = alpha
        try:
            mat.surface_render_method = 'BLENDED'
        except AttributeError:
            mat.blend_method = 'BLEND'
    return mat


def finish(obj, mat=None, smooth=True, sharp_angle=None):
    if mat is not None:
        obj.data.materials.clear()
        obj.data.materials.append(mat)
    if smooth:
        for p in obj.data.polygons:
            p.use_smooth = True
        if sharp_angle is not None and hasattr(obj.data, "set_sharp_from_angle"):
            obj.data.set_sharp_from_angle(angle=sharp_angle)
    return obj


def apply_bevel(obj, width, segments=3, angle=math.radians(40)):
    mod = obj.modifiers.new(name="Bevel", type='BEVEL')
    mod.width = width
    mod.segments = segments
    mod.limit_method = 'ANGLE'
    mod.angle_limit = angle
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=mod.name)


def add_sphere(name, radius, loc, scale=(1, 1, 1), mat=None, segs=24, rings=14):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segs, ring_count=rings, radius=radius, location=loc)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = scale
    return finish(obj, mat)


def add_cyl(name, radius, depth, loc, rot=(0, 0, 0), scale=(1, 1, 1), mat=None, verts=24, bevel=0.0):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth, location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = scale
    if bevel > 0:
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        apply_bevel(obj, bevel, 2)
    return finish(obj, mat, sharp_angle=math.radians(50))


def add_cone(name, r1, r2, depth, loc, rot=(0, 0, 0), mat=None, verts=24):
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r1, radius2=r2, depth=depth, location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    return finish(obj, mat, sharp_angle=math.radians(50))


def add_box(name, size, loc, rot=(0, 0, 0), mat=None, bevel=0.03, segments=3):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel > 0.0:
        apply_bevel(obj, bevel, segments)
    return finish(obj, mat, sharp_angle=math.radians(35))


def add_torus(name, major_r, minor_r, loc, rot=(0, 0, 0), scale=(1, 1, 1), mat=None, major_seg=32, minor_seg=12):
    bpy.ops.mesh.primitive_torus_add(major_segments=major_seg, minor_segments=minor_seg,
                                     major_radius=major_r, minor_radius=minor_r, location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = scale
    return finish(obj, mat)


def poly_prism(name, pts, z0, z1, mat=None, bevel=0.0, segments=3, origin=(0.0, 0.0)):
    """Extrude a closed 2D polygon (Blender XY, relative to origin) between z0..z1."""
    area = 0.0
    for i in range(len(pts)):
        x0, y0 = pts[i]
        x1, y1 = pts[(i + 1) % len(pts)]
        area += x0 * y1 - x1 * y0
    if area < 0:
        pts = list(reversed(pts))
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bot = [bm.verts.new((x, y, z0)) for x, y in pts]
    top = [bm.verts.new((x, y, z1)) for x, y in pts]
    bm.faces.new(top)
    bm.faces.new(list(reversed(bot)))
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((bot[i], bot[j], top[j], top[i]))
    bm.normal_update()
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(obj)
    obj.location = (origin[0], origin[1], 0.0)
    for o in bpy.context.selected_objects:
        o.select_set(False)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    if bevel > 0.0:
        apply_bevel(obj, bevel, segments)
    return finish(obj, mat, sharp_angle=math.radians(35))


def rounded_rect(hx, hy, r, seg=8):
    r = min(r, hx, hy)
    pts = []
    corners = [(hx - r, hy - r, 0.0), (-hx + r, hy - r, 90.0), (-hx + r, -hy + r, 180.0), (hx - r, -hy + r, 270.0)]
    for cx, cy, a0 in corners:
        for i in range(seg + 1):
            a = math.radians(a0 + 90.0 * i / seg)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def join(objs, name):
    for o in bpy.context.selected_objects:
        o.select_set(False)
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    obj = bpy.context.active_object
    obj.name = name
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    return obj


def export_glb(filename):
    for o in bpy.context.scene.objects:
        o.select_set(o.type == 'MESH' or o.type == 'EMPTY')
    path = os.path.join(MODEL_DIR, filename)
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True,
                              export_apply=True, export_yup=True, export_materials='EXPORT')
    print(f"[EXPORTED] {path}")


def bxy(p):
    """Board json [x, z] (Godot) -> Blender XY."""
    return (float(p[0]), -float(p[1]))


# ----------------------------------------------------------------------------
# Icon rendering (EEVEE, transparent background)
# ----------------------------------------------------------------------------

def setup_render(size=256):
    sc = bpy.context.scene
    sc.render.engine = 'BLENDER_EEVEE'
    sc.render.resolution_x = size
    sc.render.resolution_y = size
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = 'PNG'
    sc.render.image_settings.color_mode = 'RGBA'
    sc.view_settings.view_transform = 'Standard'
    sc.view_settings.look = 'None'
    try:
        sc.eevee.taa_render_samples = 24
    except AttributeError:
        pass
    world = bpy.data.worlds.new("IconWorld")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.6, 0.72, 1.0)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.32
    sc.world = world


def add_icon_lights():
    key = bpy.data.lights.new("Key", 'SUN')
    key.energy = 2.6
    ko = bpy.data.objects.new("Key", key)
    ko.rotation_euler = (math.radians(50), math.radians(10), math.radians(-35))
    bpy.context.collection.objects.link(ko)
    rim = bpy.data.lights.new("Rim", 'SUN')
    rim.energy = 1.1
    rim.color = (0.75, 0.85, 1.0)
    ro = bpy.data.objects.new("Rim", rim)
    ro.rotation_euler = (math.radians(-60), math.radians(0), math.radians(160))
    bpy.context.collection.objects.link(ro)


def mesh_bbox():
    mn = [1e9] * 3
    mx = [-1e9] * 3
    for o in bpy.context.scene.objects:
        if o.type != 'MESH' or o.hide_render:
            continue
        for c in o.bound_box:
            w = o.matrix_world @ __import__("mathutils").Vector(c)
            for i in range(3):
                mn[i] = min(mn[i], w[i])
                mx[i] = max(mx[i], w[i])
    return mn, mx


def render_icon(filename, elev=22.0, azim=-30.0, pad=1.18, target=None, ortho=None, size=256, circle_mask=False):
    from mathutils import Vector
    setup_render(size)
    add_icon_lights()
    mn, mx = mesh_bbox()
    c = Vector(target) if target else Vector(((mn[0] + mx[0]) / 2, (mn[1] + mx[1]) / 2, (mn[2] + mx[2]) / 2))
    ext = max(mx[0] - mn[0], mx[1] - mn[1], mx[2] - mn[2])
    cam_data = bpy.data.cameras.new("IconCam")
    cam_data.type = 'ORTHO'
    cam_data.ortho_scale = ortho if ortho else ext * pad
    cam = bpy.data.objects.new("IconCam", cam_data)
    bpy.context.collection.objects.link(cam)
    e = math.radians(elev)
    a = math.radians(azim)
    d = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
    turn = (-d).to_track_quat('-Z', 'Y')
    if ortho is None:
        bpy.context.view_layer.update()
        right, up = turn @ Vector((1, 0, 0)), turn @ Vector((0, 1, 0))
        pts = [o.matrix_world @ v.co for o in bpy.context.scene.objects if o.type == 'MESH' for v in o.data.vertices]
        us, vs = [p.dot(right) for p in pts], [p.dot(up) for p in pts]
        c = right * (min(us) + max(us)) / 2 + up * (min(vs) + max(vs)) / 2 + d * c.dot(d)
        cam_data.ortho_scale = max(max(us) - min(us), max(vs) - min(vs)) * 1.05
    cam.location = c + d * 10.0
    cam.rotation_euler = turn.to_euler()
    bpy.context.scene.camera = cam
    path = os.path.join(ICON_DIR, filename)
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    if circle_mask:
        img = bpy.data.images.load(path)
        w, h = img.size
        px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
        yy, xx = np.mgrid[0:h, 0:w]
        r = np.hypot(xx - (w - 1) / 2.0, yy - (h - 1) / 2.0)
        edge = np.clip((w * 0.5 - 1.0 - r), 0.0, 1.0)
        px[..., 3] *= edge
        img.pixels[:] = px.ravel()
        img.filepath_raw = path
        img.file_format = 'PNG'
        img.save()
    print(f"[ICON] {path}")


# ----------------------------------------------------------------------------
# Shape helpers for characters and props
# ----------------------------------------------------------------------------

def mesh_from(name, verts, faces, mats, face_mats=None, sharp=None):
    """Mesh from raw data with outward normals; `face_mats` gives a material index per face."""
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    for m in (mats if isinstance(mats, (list, tuple)) else [mats]):
        me.materials.append(m)
    if face_mats:
        for p, mi in zip(me.polygons, face_mats):
            p.material_index = mi
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(obj)
    return finish(obj, None, sharp_angle=sharp)


def lathe(name, profile, mats, verts=28, loc=(0, 0, 0), bands=None, ribs=0.0, sharp=None, sy=1.0):
    """Spins a list of (radius, z) around Z. `bands` picks a material per profile step;
    `ribs` pushes every other column in and out, like knitted wool."""
    vs, fs, fm = [], [], []
    for r, z in profile:
        for i in range(verts):
            a = math.tau * i / verts
            rr = max(r, 1e-4) * (1.0 + (ribs if i % 2 else -ribs))
            vs.append((loc[0] + math.cos(a) * rr, loc[1] + math.sin(a) * rr * sy, loc[2] + z))
    for k in range(len(profile) - 1):
        for i in range(verts):
            j = (i + 1) % verts
            fs.append((k * verts + i, k * verts + j, (k + 1) * verts + j, (k + 1) * verts + i))
            fm.append(bands[k] if bands else 0)
    fs.append(tuple(range(verts)))
    fm.append(bands[0] if bands else 0)
    fs.append(tuple((len(profile) - 1) * verts + i for i in range(verts)))
    fm.append(bands[-1] if bands else 0)
    return mesh_from(name, vs, fs, mats, fm, sharp)


def tube(name, path, radii, mats, verts=12, bands=None, cap=3):
    """A rounded tube through `path`. Used for arms, mouths, fuses and curls."""
    from mathutils import Vector
    pts = [Vector(p) for p in path]
    rad = list(radii) if isinstance(radii, (list, tuple)) else [radii] * len(pts)
    if bands is None and len(pts) > 3:          # round off the corners of short paths
        fine, fine_r = [], []
        for i in range(len(pts) - 1):
            p0, p1, p2, p3 = pts[max(i - 1, 0)], pts[i], pts[i + 1], pts[min(i + 2, len(pts) - 1)]
            for k in range(3):
                t = k / 3.0
                fine.append(0.5 * (2 * p1 + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (3 * p1 - p0 - 3 * p2 + p3) * t ** 3))
                fine_r.append(rad[i] + (rad[i + 1] - rad[i]) * t)
        pts, rad = fine + [pts[-1]], fine_r + [rad[-1]]
    tang = [(pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized() for i in range(len(pts))]
    rings = []
    for c in range(cap, 0, -1):
        a = math.pi / 2 * c / cap
        rings.append((pts[0] - tang[0] * math.sin(a) * rad[0], max(math.cos(a), 0.02) * rad[0], tang[0], 0))
    for i, p in enumerate(pts):
        rings.append((p, rad[i], tang[i], min(i, len(pts) - 2)))
    for c in range(1, cap + 1):
        a = math.pi / 2 * c / cap
        rings.append((pts[-1] + tang[-1] * math.sin(a) * rad[-1], max(math.cos(a), 0.02) * rad[-1], tang[-1], len(pts) - 2))
    up = Vector((0, 0, 1)) if abs(tang[0].z) < 0.9 else Vector((0, 1, 0))
    u = tang[0].cross(up).normalized()
    vs, fs, fm = [], [], []
    for p, r, t, _seg in rings:
        u = (u - t * u.dot(t)).normalized()
        w = t.cross(u)
        vs += [tuple(p + (u * math.cos(math.tau * i / verts) + w * math.sin(math.tau * i / verts)) * r) for i in range(verts)]
    for k in range(len(rings) - 1):
        for i in range(verts):
            j = (i + 1) % verts
            fs.append((k * verts + i, k * verts + j, (k + 1) * verts + j, (k + 1) * verts + i))
            fm.append(bands[rings[k][3]] if bands else 0)
    fs += [tuple(range(verts)), tuple((len(rings) - 1) * verts + i for i in range(verts))]
    fm += [bands[0] if bands else 0, bands[-1] if bands else 0]
    return mesh_from(name, vs, fs, mats, fm)


def upright(obj):
    """Turns a prism drawn flat (x, y) so it stands facing the player (x, z)."""
    from mathutils import Matrix
    obj.data.transform(Matrix.Rotation(math.pi / 2, 4, 'X'))
    return obj


def half_barrel(name, half_depth, height, length, mat, loc, rot=(0, 0, 0), bevel=0.015, hinge=False):
    """A treasure-chest lid: flat below, round above, running along X. With `hinge` the origin
    is the back edge, so `rot` swings it open."""
    from mathutils import Matrix
    off = -half_depth if hinge else 0.0
    pts = [(math.cos(math.pi * i / 14) * half_depth + off, math.sin(math.pi * i / 14) * height) for i in range(15)]
    o = poly_prism(name, pts, -length / 2, length / 2, None, bevel=bevel, segments=2)
    # (x, y, z) -> (z, x, y): the drawing plane becomes YZ.
    o.data.transform(Matrix(((0, 0, 1, 0), (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 0, 1))))
    o.location = loc
    o.rotation_euler = rot
    return finish(o, mat, sharp_angle=math.radians(35))


def cut_gem(name, r, loc, tint, rot=(0, 0, 0), sides=8):
    """A cut diamond. Each facet gets one of three shades, so it sparkles even without reflections."""
    from mathutils import Euler, Vector
    base = {"cyan": (0.16, 0.74, 1.0), "pink": (1.0, 0.30, 0.74), "green": (0.16, 0.86, 0.45), "red": (0.95, 0.14, 0.24)}[tint]
    mats = []
    for shade, (mul, add) in {"Deep": (0.72, 0.0), "Mid": (1.0, 0.0), "Light": (0.55, 0.45)}.items():
        c = tuple(min(1.0, v * mul + add) for v in base)
        mats.append(make_mat(f"Gem_{tint}_{shade}", c, roughness=0.15, emission=c, strength=0.22))
    e = Euler(rot)
    ring = lambda rad, z, turn: [Vector((math.cos(math.tau * (i + turn) / sides) * rad, math.sin(math.tau * (i + turn) / sides) * rad, z)) for i in range(sides)]
    vs = ring(r * 0.58, r * 0.42, 0.5) + ring(r, r * 0.08, 0.0) + [Vector((0, 0, -r * 0.85))]
    fs, fm = [tuple(range(sides))], [2]
    for i in range(sides):
        j = (i + 1) % sides
        fs.append((i, sides + i, sides + j))
        fm.append(1)
        fs.append((i, sides + j, j))
        fm.append(2 if i % 2 else 0)
        fs.append((sides + i, 2 * sides, sides + j))
        fm.append((0, 1, 2)[i % 3])
    o = mesh_from(name, [tuple(e.to_matrix() @ v + Vector(loc)) for v in vs], fs, mats, fm)
    for p in o.data.polygons:
        p.use_smooth = False
    return o


def add_symbol(name, text, size, loc, rot, mat, depth=0.012):
    """Raised lettering in the game's own display font."""
    bpy.ops.object.text_add(location=loc, rotation=rot)
    o = bpy.context.active_object
    o.name = name
    o.data.body = text
    o.data.font = bpy.data.fonts.load(FONT, check_existing=True)
    o.data.size = size
    o.data.extrude = depth
    o.data.resolution_u = 3
    o.data.align_x = 'CENTER'
    o.data.align_y = 'CENTER'
    bpy.ops.object.convert(target='MESH')
    return finish(bpy.context.active_object, mat, sharp_angle=math.radians(35))


def gold_mat():
    # Phones get no reflections, and fully metallic gold without reflections turns brown.
    return make_mat("Gold", (1.0, 0.82, 0.24), roughness=0.25, metallic=0.28, emission=(1.0, 0.70, 0.14), strength=0.26)


def gold_deep():
    return make_mat("GoldDeep", (0.90, 0.54, 0.08), roughness=0.42, metallic=0.2)


def crown(loc, r, h, points=5, velvet=None, prefix="Crown"):
    """A real crown: one curved wall rising to points, jewels on the band, velvet inside."""
    m_gold = gold_mat()
    n = points * 8
    rows = []
    for i in range(n):
        a = math.tau * i / n
        wave = abs(((i / 8.0) % 1.0) * 2.0 - 1.0)          # 1 at a point, 0 in a valley
        top = h * (0.42 + 0.58 * wave ** 1.15)
        column = []
        for rad, z in [(r, 0.0), (r * 1.03, h * 0.14), (r * 1.0, h * 0.3), (r * (1.0 + 0.16 * top / h), top),
                       (r * (1.0 + 0.16 * top / h) - r * 0.1, top), (r * 0.9, 0.0)]:
            column.append((loc[0] + math.cos(a) * rad, loc[1] + math.sin(a) * rad, loc[2] + z))
        rows.append(column)
    vs = [v for c in rows for v in c]
    k = len(rows[0])
    fs = [(i * k + s, ((i + 1) % n) * k + s, ((i + 1) % n) * k + (s + 1) % k, i * k + (s + 1) % k) for i in range(n) for s in range(k)]
    mesh_from(f"{prefix}Wall", vs, fs, m_gold, sharp=math.radians(40))
    for i in range(points):
        a = math.tau * i / points
        add_sphere(f"{prefix}Ball{i}", r * 0.15, (loc[0] + math.cos(a) * r * 1.12, loc[1] + math.sin(a) * r * 1.12, loc[2] + h * 1.06), mat=m_gold, segs=10, rings=7)
        b = a + math.pi / points
        for ang, tint in ((a, "red"), (b, "cyan")):
            m = make_mat("Jewel_" + tint, (0.95, 0.12, 0.22) if tint == "red" else (0.15, 0.62, 1.0), roughness=0.15)
            add_sphere(f"{prefix}Jewel{tint}{i}", r * 0.12, (loc[0] + math.cos(ang) * r * 1.0, loc[1] + math.sin(ang) * r * 1.0, loc[2] + h * 0.2), mat=m, segs=10, rings=7)
    if velvet is not None:
        lathe(f"{prefix}Velvet", [(r * 0.9, h * 0.1), (r * 0.9, h * 0.32), (r * 0.72, h * 0.52), (r * 0.4, h * 0.64), (0.0, h * 0.68)], velvet, verts=20, loc=loc)


# ----------------------------------------------------------------------------
# Characters
# ----------------------------------------------------------------------------

HEAD_Z = 0.72
HEAD_R = 0.27
HAT_TILT = math.radians(-9)      # hats lean back so the face stays visible

# What makes each crew a person and not only a colour.
LOOKS = {
    "blue": {"skin": (0.97, 0.73, 0.57), "hair": (0.33, 0.19, 0.10), "style": "fringe"},
    "green": {"skin": (0.58, 0.37, 0.24), "hair": (0.10, 0.07, 0.06), "style": "moustache"},
    "yellow": {"skin": (0.98, 0.80, 0.66), "hair": (0.80, 0.36, 0.12), "style": "pigtails"},
    "red": {"skin": (0.88, 0.60, 0.43), "hair": (0.30, 0.15, 0.08), "style": "beard"},
}


def head_y(x, z, grow=1.0):
    """Y of the front of the face at (x, z), so features sit on the skin instead of floating."""
    k = 1.0 - (x / (HEAD_R * grow)) ** 2 - ((z - HEAD_Z) / (HEAD_R * grow)) ** 2
    return -HEAD_R * 0.95 * grow * math.sqrt(max(k, 0.0))


def tilt_hat(objs):
    """Leans hat parts back around the middle of the head."""
    from mathutils import Matrix, Vector
    c = Vector((0, 0, HEAD_Z + 0.08))
    m = Matrix.Translation(c) @ Matrix.Rotation(HAT_TILT, 4, 'X') @ Matrix.Translation(-c)
    bpy.context.view_layer.update()
    for o in objs:
        o.matrix_world = m @ o.matrix_world


def build_thief(crew_key, crew_rgb):
    clear_scene()
    look = LOOKS[crew_key]
    m_crew = make_mat("CrewColor", crew_rgb, roughness=0.62)
    m_crew_dark = make_mat("CrewDark", tuple(c * 0.70 for c in crew_rgb), roughness=0.7)
    m_skin = make_mat("Skin", look["skin"], roughness=0.55)
    m_nose = make_mat("SkinWarm", tuple(v * k for v, k in zip(look["skin"], (0.98, 0.86, 0.82))), roughness=0.55)
    m_dark = make_mat("DarkCloth", (0.10, 0.11, 0.17), roughness=0.7)
    m_pants = make_mat("Pants", (0.18, 0.21, 0.33), roughness=0.75)
    m_white = make_mat("EyeWhite", (1.0, 1.0, 1.0), roughness=0.3)
    m_stripe = make_mat("ShirtWhite", (0.97, 0.95, 0.90), roughness=0.7)
    m_hair = make_mat("Hair", look["hair"], roughness=0.85)
    m_mouth = make_mat("Mouth", (0.30, 0.06, 0.08), roughness=0.6)
    m_buckle = make_mat("Buckle", (1.0, 0.77, 0.16), roughness=0.4)

    # Crew-coloured stand disc keeps tokens readable from the high camera
    lathe("Stand", [(0.30, 0.0), (0.315, 0.015), (0.315, 0.05), (0.295, 0.072), (0.262, 0.072), (0.255, 0.064)],
          [m_crew_dark, m_crew], verts=32, bands=[0, 0, 0, 0, 1], sharp=math.radians(40))

    for sx in (-0.09, 0.09):
        add_sphere(f"Boot{sx}", 0.078, (sx, -0.035, 0.115), scale=(1.0, 1.4, 0.72), mat=m_dark, segs=16, rings=10)
        add_cyl(f"Leg{sx}", 0.066, 0.14, (sx, 0.0, 0.2), mat=m_pants, verts=14)
    # Striped burglar jumper -> sleek heist hoodie + utility belt pouches
    body = [(0.12, 0.20), (0.172, 0.235), (0.188, 0.27), (0.198, 0.315), (0.200, 0.36), (0.194, 0.40), (0.184, 0.44), (0.168, 0.48), (0.142, 0.52), (0.105, 0.56)]
    lathe("Torso", body, [m_crew, m_stripe, m_pants], verts=28, bands=[2, 2, 0, 0, 1, 0, 0, 0, 0], sy=0.88)
    lathe("Belt", [(0.190, 0.242), (0.202, 0.250), (0.205, 0.288), (0.194, 0.298)], m_dark, verts=28, sy=0.9)
    add_box("Buckle", (0.082, 0.034, 0.060), (0, -0.186, 0.27), mat=m_buckle, bevel=0.012, segments=2)
    for sx in (-1, 1):
        add_box(f"Pouch{sx}", (0.055, 0.055, 0.065), (sx * 0.155, -0.095, 0.268), mat=m_crew_dark, bevel=0.014, segments=2)
    add_box("Backpack", (0.24, 0.12, 0.22), (0, 0.19, 0.40), mat=m_pants, bevel=0.045)
    add_torus("Scarf", 0.122, 0.046, (0, -0.005, 0.520), scale=(1.0, 0.96, 0.88), mat=m_crew_dark, major_seg=24, minor_seg=10)
    for sx in (-1, 1):
        # Sleeve starts inside the shoulder and ends inside the glove, so nothing gapes when it swings
        path = [(sx * x, y, z) for x, y, z in [(0.135, 0.0, 0.47), (0.172, -0.004, 0.43), (0.200, -0.012, 0.385), (0.222, -0.022, 0.34), (0.236, -0.032, 0.30)]]
        tube(f"Arm{sx}", path, [0.062, 0.062, 0.058, 0.054, 0.052], [m_crew, m_stripe], bands=[0, 1, 0, 1], verts=14)
        add_sphere(f"Glove{sx}", 0.070, (sx * 0.247, -0.040, 0.262), scale=(0.95, 1.05, 1.0), mat=m_dark, segs=16, rings=10)

    # Big chibi head
    add_sphere("Head", HEAD_R, (0, 0, HEAD_Z), scale=(1.0, 0.95, 1.0), mat=m_skin, segs=28, rings=18)
    for sx in (-1, 1):
        add_sphere(f"Ear{sx}", 0.056, (sx * 0.262, 0.015, 0.70), scale=(0.6, 1, 1.05), mat=m_skin, segs=12, rings=8)
    add_sphere("Nose", 0.044, (0, head_y(0, 0.665) - 0.012, 0.668), scale=(1.15, 0.9, 0.95), mat=m_nose, segs=14, rings=10)

    # Bandit mask: hugs the face, wider around the eyes, narrow over the nose, knotted behind
    cols, rows = 56, [(-1.0, 0.985), (-0.86, 1.03), (0.0, 1.035), (0.86, 1.03), (1.0, 0.985)]
    vs, fs = [], []
    for i in range(cols):
        a = math.tau * i / cols                              # 0 = front
        side = min(abs(a), abs(math.tau - a))
        half = 0.042 + 0.034 * math.exp(-((side - 0.36) / 0.30) ** 2)
        for t, grow in rows:
            z = 0.738 + half * t
            rad = HEAD_R * grow * math.sqrt(max(1.0 - ((z - HEAD_Z) / (HEAD_R * 1.03)) ** 2, 0.0))
            vs.append((math.sin(a) * rad, -math.cos(a) * rad * 0.95, z))
    for i in range(cols):
        for k in range(len(rows) - 1):
            j = (i + 1) % cols
            fs.append((i * 5 + k, j * 5 + k, j * 5 + k + 1, i * 5 + k + 1))
    mesh_from("Mask", vs, fs, m_dark)
    for sx in (-1, 1):
        tube(f"MaskTail{sx}", [(sx * 0.01, 0.265, 0.735), (sx * 0.05, 0.31, 0.70), (sx * 0.075, 0.32, 0.63)], [0.026, 0.03, 0.02], m_dark, verts=8, cap=2)

    # Both eyes look the same way: a touch inwards and up, towards the player
    for sx in (-1, 1):
        ex, ez = sx * 0.094, 0.740
        ey = head_y(ex, ez, 1.035)
        add_sphere(f"EyeW{sx}", 0.060, (ex, ey + 0.004, ez), scale=(1.0, 0.45, 1.06), mat=m_white, segs=18, rings=12)
        add_sphere(f"Pupil{sx}", 0.036, (ex - sx * 0.010, ey - 0.017, ez + 0.002), scale=(0.95, 0.4, 1.1), mat=m_dark, segs=14, rings=10)
        add_sphere(f"Glint{sx}", 0.012, (ex - sx * 0.010 + 0.013, ey - 0.032, ez + 0.018), scale=(1, 0.5, 1), mat=m_white, segs=8, rings=6)
        tube(f"Brow{sx}", [(sx * 0.045, head_y(0.045, 0.822, 1.04), 0.812), (sx * 0.10, head_y(0.10, 0.834, 1.04), 0.834), (sx * 0.145, head_y(0.145, 0.828, 1.04), 0.828)],
             [0.013, 0.016, 0.010], m_hair, verts=8, cap=2)

    # Grin
    out = 1.14 if look["style"] == "beard" else 1.01
    grin = [(x, head_y(x, 0.598 + 4.2 * x * x, out), 0.598 + 4.2 * x * x) for x in (-0.078, -0.058, -0.03, 0.0, 0.03, 0.058, 0.078)]
    tube("Smile", grin, [0.009, 0.012, 0.014, 0.015, 0.014, 0.012, 0.009], m_mouth, verts=8, cap=2)

    style = look["style"]
    if style == "beard":
        add_sphere("Beard", 0.2, (0, -0.072, 0.585), scale=(1.17, 0.98, 0.72), mat=m_hair, segs=20, rings=12)
    if style in ("beard", "moustache"):
        lift = 0.0 if style == "beard" else 0.002
        for sx in (-1, 1):
            tube(f"Tache{sx}", [(sx * 0.008, -0.285, 0.640 + lift), (sx * 0.052, -0.280, 0.634 + lift), (sx * 0.096, -0.252, 0.640 + lift), (sx * 0.122, -0.232, 0.664 + lift)],
                 [0.020, 0.024, 0.017, 0.008], m_hair, verts=10, cap=2)
    elif style == "pigtails":
        for sx in (-1, 1):
            add_sphere(f"HairTie{sx}", 0.034, (sx * 0.272, 0.05, 0.635), mat=m_crew_dark, segs=10, rings=7)
            tube(f"Pigtail{sx}", [(sx * 0.285, 0.05, 0.615), (sx * 0.325, 0.045, 0.565), (sx * 0.318, 0.035, 0.495), (sx * 0.300, 0.03, 0.455)],
                 [0.036, 0.062, 0.050, 0.016], m_hair, verts=12)
    elif style == "fringe":
        for sx in (-1, 1):
            tube(f"Sideburn{sx}", [(sx * 0.248, -0.075, 0.80), (sx * 0.256, -0.075, 0.70), (sx * 0.244, -0.088, 0.655)], [0.030, 0.026, 0.010], m_hair, verts=8, cap=2)

    # Knitted beanie (crew colour reads from above). Named so the game can take it off for other hats.
    start = set(bpy.context.scene.objects)
    lathe("Beanie", [(0.277, 0.865), (0.283, 0.90), (0.274, 0.955), (0.246, 1.015), (0.200, 1.064), (0.140, 1.098), (0.075, 1.116), (0.0, 1.122)], m_crew, verts=44, ribs=0.008)
    lathe("BeanieCuff", [(0.268, 0.822), (0.293, 0.830), (0.302, 0.850), (0.302, 0.893), (0.293, 0.912), (0.270, 0.918)], m_crew_dark, verts=52, ribs=0.012)
    add_sphere("Pom", 0.062, (0, 0, 1.145), mat=m_stripe, segs=14, rings=10)
    tilt_hat(set(bpy.context.scene.objects) - start)

    export_glb(f"thief_{crew_key}.glb")
    return m_crew


def render_thief_avatar(crew_key, crew_rgb):
    # Portrait disc behind the head, then crop to a circle
    m_bg = make_mat("AvatarBG", tuple(min(1.0, c * 0.62 + 0.34) for c in crew_rgb), roughness=0.9)
    disc = add_cyl("AvatarDisc", 1.2, 0.02, (0, 2.2, 0.66), rot=(math.pi / 2, 0, 0), mat=m_bg, verts=48)
    disc.visible_shadow = False
    render_icon(f"avatar_{crew_key}.png", elev=4.0, azim=-12.0, target=(0, 0, 0.765), ortho=0.94, circle_mask=True)


# ----------------------------------------------------------------------------
# Hats. Modelled in place on the thief's head; parts named Crew* take the crew colour.
# ----------------------------------------------------------------------------

def build_hats():
    for name, fn in {"party": hat_party, "top_hat": hat_top, "horns": hat_horns, "propeller": hat_propeller,
                     "halo": hat_halo, "antenna": hat_antenna, "king": hat_king, "chef": hat_chef, "wizard": hat_wizard,
                     "viking": hat_viking, "fedora": hat_fedora, "gold_fedora": hat_gold_fedora}.items():
        clear_scene()
        fn()
        tilt_hat(list(bpy.context.scene.objects))
        export_glb(f"hat_{name}.glb")


def hat_party():
    stripes = [make_mat("PartyPink", (1.0, 0.36, 0.64)), make_mat("PartyYellow", (1.0, 0.88, 0.30))]
    profile = [(0.185 * (1 - i / 8.0) + 0.004, 1.045 + i * 0.048) for i in range(9)]
    lathe("Cone", profile, stripes, verts=24, bands=[i % 2 for i in range(8)])
    for i in range(10):
        a = math.tau * i / 10
        add_sphere(f"Tuft{i}", 0.038, (math.cos(a) * 0.185, math.sin(a) * 0.185, 1.05), mat=make_mat("PartyWhite", (1, 1, 1)), segs=8, rings=6)
    add_sphere("Pom", 0.055, (0, 0, 1.44), mat=make_mat("PartyCyan", (0.30, 0.88, 1.0)), segs=12, rings=8)


def hat_top():
    m_hat = make_mat("CrewDeep", (0.2, 0.2, 0.3), roughness=0.5)
    m_band = make_mat("CrewTrue", (0.9, 0.2, 0.2), roughness=0.6)
    lathe("Brim", [(0.27, 0.865), (0.375, 0.872), (0.395, 0.888), (0.375, 0.904), (0.27, 0.91)], m_hat, verts=36)
    lathe("Crown", [(0.268, 0.88), (0.262, 1.0), (0.262, 1.12), (0.288, 1.25), (0.280, 1.275), (0.22, 1.28)], m_hat, verts=32, sharp=math.radians(50))
    lathe("Band", [(0.266, 0.905), (0.276, 0.912), (0.273, 0.985), (0.262, 0.992)], m_band, verts=32)


def hat_horns():
    m_horn = make_mat("HornBone", (0.98, 0.90, 0.76), roughness=0.5)
    m_tip = make_mat("HornRed", (0.86, 0.14, 0.18), roughness=0.5)
    for sx in (-1, 1):
        tube(f"Horn{sx}", [(sx * 0.17, -0.06, 1.02), (sx * 0.25, -0.07, 1.10), (sx * 0.295, -0.08, 1.19), (sx * 0.285, -0.09, 1.28), (sx * 0.235, -0.10, 1.345)],
             [0.072, 0.066, 0.052, 0.034, 0.010], [m_horn, m_tip], bands=[1, 1, 0, 0], verts=12)


def hat_propeller():
    m_red = make_mat("PropRed", (0.95, 0.24, 0.24))
    m_yel = make_mat("PropYellow", (1.0, 0.85, 0.24))
    m_blue = make_mat("PropBlue", (0.22, 0.56, 1.0))
    add_cyl("Post", 0.022, 0.16, (0, 0, 1.17), mat=m_yel, verts=10)
    add_sphere("Button", 0.05, (0, 0, 1.115), scale=(1, 1, 0.6), mat=m_yel, segs=12, rings=8)
    blades = [add_sphere("Hub", 0.042, (0, 0, 1.262), mat=m_yel, segs=12, rings=8)]
    for sx, m in ((-1, m_red), (1, m_blue)):
        b = add_sphere(f"Blade{sx}", 0.12, (sx * 0.15, 0, 1.262), scale=(1.25, 0.52, 0.16), mat=m, segs=16, rings=8)
        b.rotation_euler = (sx * 0.35, 0, 0)
        blades.append(b)
    join(blades, "Spin")
    bpy.context.scene.cursor.location = (0, 0, 1.262)
    bpy.ops.object.origin_set(type='ORIGIN_CURSOR')


def hat_halo():
    m = make_mat("HaloGlow", (1.0, 0.90, 0.45), roughness=0.3, emission=(1.0, 0.80, 0.22), strength=0.9)
    add_torus("Ring", 0.20, 0.034, (0, 0.0, 1.33), mat=m, major_seg=32, minor_seg=10)


def hat_antenna():
    m_rod = make_mat("AntennaRod", (0.76, 0.80, 0.88))
    m_ball = make_mat("AntennaBall", (0.36, 1.0, 0.48), roughness=0.3, emission=(0.2, 0.9, 0.35), strength=0.5)
    for sx in (-1, 1):
        tube(f"Rod{sx}", [(sx * 0.10, 0, 1.07), (sx * 0.14, -0.01, 1.18), (sx * 0.21, -0.03, 1.27)], 0.017, m_rod, verts=8, cap=1)
        add_sphere(f"Ball{sx}", 0.065, (sx * 0.23, -0.035, 1.30), mat=m_ball, segs=14, rings=10)


def hat_king():
    # The beanie stays on under it and shows through as crew-coloured velvet
    crown((0, 0, 0.905), 0.292, 0.27, points=6)


def hat_chef():
    m = make_mat("ChefWhite", (0.97, 0.97, 0.95), roughness=0.8)
    lathe("ChefBand", [(0.272, 0.84), (0.292, 0.85), (0.292, 1.02), (0.276, 1.03)], m, verts=40)
    add_sphere("Puff", 0.25, (0, 0, 1.16), scale=(1, 1, 0.72), mat=m, segs=24, rings=14)
    for i in range(7):
        a = math.tau * i / 7
        add_sphere(f"Puff{i}", 0.135, (math.cos(a) * 0.215, math.sin(a) * 0.215, 1.14), mat=m, segs=14, rings=10)


def hat_wizard():
    m_hat = make_mat("WizardBlue", (0.20, 0.17, 0.55), roughness=0.6)
    lathe("WizBrim", [(0.27, 0.862), (0.40, 0.858), (0.425, 0.872), (0.40, 0.888), (0.27, 0.905)], m_hat, verts=36)
    tube("WizCone", [(0, 0, 0.88), (0, 0, 1.02), (0.0, 0.01, 1.18), (0.02, 0.03, 1.32), (0.07, 0.06, 1.43), (0.14, 0.07, 1.48)],
         [0.278, 0.236, 0.170, 0.108, 0.058, 0.018], m_hat, verts=24, cap=2)
    lathe("WizBand", [(0.270, 0.905), (0.282, 0.912), (0.262, 0.965), (0.25, 0.97)], gold_mat(), verts=32)
    for x, y, z in [(-0.10, -0.205, 1.06), (0.09, -0.165, 1.16), (-0.02, -0.135, 1.26), (0.19, -0.11, 1.04)]:
        add_sphere(f"WizStar{z}", 0.026, (x, y, z), mat=gold_mat(), segs=10, rings=8)


def hat_viking():
    m_iron = make_mat("VikingIron", (0.60, 0.65, 0.74), roughness=0.45)
    m_horn = make_mat("HornBone", (0.98, 0.90, 0.76), roughness=0.5)
    lathe("Helmet", [(0.288, 0.85), (0.296, 0.92), (0.280, 1.00), (0.238, 1.08), (0.165, 1.14), (0.08, 1.17), (0.0, 1.178)], m_iron, verts=40)
    lathe("Rim", [(0.288, 0.842), (0.312, 0.85), (0.312, 0.905), (0.294, 0.912)], gold_mat(), verts=40)
    add_box("Ridge", (0.055, 0.56, 0.05), (0, 0, 1.085), mat=gold_mat(), bevel=0.015)
    for sx in (-1, 1):
        tube(f"VHorn{sx}", [(sx * 0.25, 0, 0.97), (sx * 0.37, -0.01, 1.00), (sx * 0.45, -0.02, 1.10), (sx * 0.455, -0.03, 1.22), (sx * 0.42, -0.04, 1.31)],
             [0.082, 0.074, 0.058, 0.036, 0.010], m_horn, verts=14)
        add_sphere(f"VBoss{sx}", 0.094, (sx * 0.262, 0, 0.97), scale=(0.5, 1, 1), mat=gold_mat(), segs=16, rings=10)


def fedora(m_felt, m_band):
    lathe("FBrim", [(0.27, 0.868), (0.36, 0.852), (0.405, 0.868), (0.408, 0.884), (0.36, 0.882), (0.27, 0.905)], m_felt, verts=44)
    lathe("FCrown", [(0.276, 0.885), (0.268, 0.98), (0.250, 1.08), (0.222, 1.145), (0.175, 1.165), (0.10, 1.135), (0.0, 1.115)], m_felt, verts=36)
    lathe("FBand", [(0.270, 0.900), (0.284, 0.906), (0.277, 0.975), (0.264, 0.980)], m_band, verts=36)


def hat_fedora():
    fedora(make_mat("FeltBrown", (0.52, 0.33, 0.18), roughness=0.8), make_mat("FeltBand", (0.16, 0.10, 0.07), roughness=0.6))
    m_red = make_mat("Feather", (0.90, 0.22, 0.20), roughness=0.6)
    tube("Feather", [(0.25, -0.09, 0.94), (0.275, -0.05, 1.06), (0.285, 0.02, 1.18), (0.27, 0.09, 1.28)], [0.014, 0.034, 0.030, 0.006], m_red, verts=10, cap=2)


def hat_gold_fedora():
    fedora(gold_mat(), make_mat("RoyalBand", (0.12, 0.08, 0.16), roughness=0.5))
    m_gem = make_mat("HatDiamond", (0.55, 0.95, 1.0), roughness=0.1, emission=(0.35, 0.85, 1.0), strength=0.45)
    add_sphere("Gem", 0.050, (0, -0.285, 0.945), scale=(1, 0.6, 1), mat=m_gem, segs=8, rings=4)
    for sx in (-1, 1):
        add_sphere(f"GemS{sx}", 0.028, (sx * 0.085, -0.270, 0.942), scale=(1, 0.6, 1), mat=m_gem, segs=8, rings=4)


# ----------------------------------------------------------------------------
# Treasure, gadgets and pickups
# ----------------------------------------------------------------------------

def small_coin(name, loc, rot=(0, 0, 0), r=0.075):
    add_cyl(name, r, r * 0.38, loc, rot=rot, mat=gold_mat(), verts=18, bevel=r * 0.08)


def big_coin(r, loc=(0, 0, 0), rot=(0, 0, 0)):
    """Raised rim, sunken face, raised dollar sign, the same on both sides."""
    t = r * 0.30
    parts = [lathe("Coin", [(r * 0.74, -t * 0.30), (r * 0.78, -t * 0.5), (r * 0.95, -t * 0.5), (r, -t * 0.36), (r, t * 0.36), (r * 0.95, t * 0.5), (r * 0.78, t * 0.5), (r * 0.74, t * 0.30)],
                   [gold_mat(), gold_deep()], verts=36, sharp=math.radians(40))]
    parts.append(add_cyl("CoinFace", r * 0.755, t * 0.62, (0, 0, 0), mat=gold_deep(), verts=36))
    parts.append(add_symbol("CoinSign", "$", r * 1.25, (0, 0, 0), (0, 0, 0), gold_mat(), depth=t * 0.46))
    o = join(parts, "Coin")
    o.location = loc
    o.rotation_euler = rot
    return o


def build_coin():
    clear_scene()
    big_coin(0.16, (0, 0, 0.03))
    export_glb("coin.glb")


def build_gold_bag():
    clear_scene()
    m_bag = make_mat("Burlap", (0.87, 0.62, 0.33), roughness=0.85)
    m_fold = make_mat("BurlapDark", (0.66, 0.43, 0.20), roughness=0.9)
    m_rope = make_mat("Rope", (0.86, 0.22, 0.20), roughness=0.7)
    m_sign = make_mat("BagSign", (0.34, 0.19, 0.07), roughness=0.8)
    # Heavy at the bottom, pinched at the neck
    lathe("Sack", [(0.15, 0.0), (0.225, 0.018), (0.262, 0.07), (0.268, 0.14), (0.250, 0.21), (0.212, 0.28), (0.160, 0.335), (0.108, 0.375), (0.088, 0.405)], m_bag, verts=28)
    # Gathered mouth: a wavy collar of cloth
    vs, fs = [], []
    n = 32
    for r, z in [(0.082, 0.40), (0.115, 0.445), (0.165, 0.50), (0.150, 0.505), (0.085, 0.45)]:
        for i in range(n):
            a = math.tau * i / n
            wave = math.sin(a * 8) * (z - 0.40) * 0.22
            vs.append((math.cos(a) * (r + wave), math.sin(a) * (r + wave), z + wave * 0.5))
    for k in range(4):
        for i in range(n):
            j = (i + 1) % n
            fs.append((k * n + i, k * n + j, (k + 1) * n + j, (k + 1) * n + i))
    fs.append(tuple(4 * n + i for i in range(n)))
    mesh_from("Ruffle", vs, fs, [m_bag, m_fold], [0] * (3 * n) + [1] * (n + 1))
    add_torus("Rope", 0.094, 0.027, (0, 0, 0.405), mat=m_rope, major_seg=24, minor_seg=10)
    for sx in (-1, 1):
        tube(f"RopeEnd{sx}", [(sx * 0.02, -0.11, 0.405), (sx * 0.06, -0.165, 0.375), (sx * 0.075, -0.20, 0.32)], [0.018, 0.018, 0.022], m_rope, verts=8, cap=2)
    add_symbol("Sign", "$", 0.27, (0, -0.246, 0.165), (math.radians(78), 0, 0), m_sign, depth=0.022)
    # Coins touch the sack and the floor
    for i in range(3):
        small_coin(f"Pile{i}", (0.245 + 0.008 * (i % 2), -0.15, 0.015 + i * 0.029), r=0.078)
    small_coin("Lean", (-0.232, -0.165, 0.062), rot=(math.radians(62), 0, math.radians(-52)), r=0.078)
    small_coin("Flat", (-0.13, -0.285, 0.015), r=0.078)
    export_glb("gold_bag.glb")


def chest_body(w, d, h, m_wood, m_plank):
    """Box with a darker plank line, gold corners and foot trim."""
    m_gold = gold_mat()
    add_box("Body", (w, d, h), (0, 0, h / 2), mat=m_wood, bevel=0.02, segments=2)
    add_box("PlankLine", (w + 0.006, d + 0.006, 0.016), (0, 0, h * 0.52), mat=m_plank, bevel=0.0)
    for sx in (-1, 1):
        for sy in (-1, 1):
            add_box(f"Corner{sx}{sy}", (0.075, 0.075, h + 0.012), (sx * (w / 2 - 0.028), sy * (d / 2 - 0.028), h / 2), mat=m_gold, bevel=0.014, segments=2)
    add_box("Foot", (w + 0.03, d + 0.03, 0.05), (0, 0, 0.025), mat=m_gold, bevel=0.014, segments=2)


def build_diamond_chest():
    clear_scene()
    m_wood = make_mat("ChestWood", (0.58, 0.32, 0.16), roughness=0.52)
    m_plank = make_mat("ChestWoodDark", (0.34, 0.17, 0.08), roughness=0.62)
    m_in = make_mat("ChestInside", (0.24, 0.11, 0.42), roughness=0.8)
    m_gold = gold_mat()
    w, d, h = 0.56, 0.40, 0.24
    chest_body(w, d, h, m_wood, m_plank)
    add_box("Rim", (w + 0.036, d + 0.036, 0.050), (0, 0, h), mat=m_gold, bevel=0.015, segments=2)
    add_box("Inside", (w - 0.05, d - 0.05, 0.03), (0, 0, h + 0.012), mat=m_in, bevel=0.0)
    # Lid thrown open: round side back, lined side to the player
    swing = (math.radians(-104), 0, 0)
    hinge = (0, d / 2 - 0.005, h + 0.02)
    half_barrel("Lid", d / 2, 0.16, w, m_wood, hinge, swing, hinge=True)
    for sx in (-1, 1):
        half_barrel(f"LidEdge{sx}", d / 2 + 0.016, 0.176, 0.078, m_gold, (sx * (w / 2 - 0.02), hinge[1] + 0.004, hinge[2] - 0.012), swing, hinge=True)
    from mathutils import Matrix, Vector
    turn = Matrix.Rotation(swing[0], 3, 'X')
    for name, size, off, mat in [("LidRim", (w, d - 0.01, 0.024), -0.004, m_gold), ("LidLining", (w - 0.12, d - 0.09, 0.02), -0.012, m_in)]:
        p = turn @ Vector((0, -d / 2, off)) + Vector(hinge)
        add_box(name, size, tuple(p), rot=swing, mat=mat, bevel=0.006, segments=1)
    add_box("Lock", (0.11, 0.034, 0.125), (0, -d / 2 - 0.016, h - 0.032), mat=m_gold, bevel=0.015, segments=2)
    add_cyl("Keyhole", 0.018, 0.014, (0, -d / 2 - 0.034, h - 0.028), rot=(math.pi / 2, 0, 0), mat=m_in, verts=12)
    # Heaped over the rim: from the high camera the stones are what people see
    for i, (x, y, z, r, tint, rx, ry) in enumerate([
            (0.005, -0.075, 0.390, 0.162, "cyan", 0.75, 0.05), (-0.175, -0.060, 0.325, 0.122, "pink", 0.70, -0.40),
            (0.178, -0.055, 0.325, 0.122, "green", 0.65, 0.45), (-0.098, 0.075, 0.405, 0.120, "cyan", 0.45, -0.30),
            (0.108, 0.080, 0.410, 0.124, "pink", 0.50, 0.30)]):
        cut_gem(f"Gem{i}", r, (x, y, z), tint, (rx, ry, 0.3 * i))
    for i, (x, y, z, rx, ry) in enumerate([(-0.085, -0.155, 0.300, 0.7, -0.3), (0.095, -0.155, 0.298, 0.6, 0.4), (-0.210, 0.045, 0.300, 0.2, -0.5),
                                           (0.215, 0.050, 0.300, 0.3, 0.5), (0.0, 0.10, 0.325, 0.5, 0.0)]):
        small_coin(f"Coin{i}", (x, y, z), rot=(rx, ry, 0), r=0.070)
    export_glb("diamond_chest.glb")


def build_royal_treasure_chest():
    """The prize of the match. The crown is the hero, the chest is its stand."""
    clear_scene()
    m_wood = make_mat("RoyalWood", (0.68, 0.30, 0.12), roughness=0.46)
    m_plank = make_mat("RoyalWoodDark", (0.40, 0.15, 0.06), roughness=0.58)
    m_velvet = make_mat("RoyalVelvet", (0.62, 0.12, 0.26), roughness=0.82)
    m_dark = make_mat("Keyhole", (0.14, 0.05, 0.05), roughness=0.5)
    m_gold = gold_mat()
    w, d, h = 0.76, 0.52, 0.29
    chest_body(w, d, h, m_wood, m_plank)
    half_barrel("Lid", d / 2, 0.185, w, m_wood, (0, 0, h + 0.01))
    add_box("LidSeam", (w + 0.028, d + 0.028, 0.052), (0, 0, h + 0.006), mat=m_gold, bevel=0.014, segments=2)
    for sx in (-1, 0, 1):
        bw = 0.092 if sx != 0 else 0.062
        half_barrel(f"LidEdge{sx}", d / 2 + 0.018, 0.204, bw, m_gold, (sx * (w / 2 - 0.032), 0, h + 0.01))
    add_box("LockPlate", (0.19, 0.055, 0.19), (0, -d / 2 - 0.012, h + 0.0), mat=m_gold, bevel=0.022, segments=2)
    add_cyl("Keyhole", 0.026, 0.022, (0, -d / 2 - 0.038, h + 0.018), rot=(math.pi / 2, 0, 0), mat=m_dark, verts=14)
    add_box("KeySlot", (0.020, 0.022, 0.054), (0, -d / 2 - 0.038, h - 0.016), mat=m_dark, bevel=0.0)
    # Cushion and crown
    lathe("Cushion", [(0.21, 0.445), (0.260, 0.468), (0.272, 0.500), (0.258, 0.530), (0.20, 0.545)], m_velvet, verts=28)
    crown((0, 0, 0.530), 0.220, 0.365, points=5, velvet=m_velvet)
    export_glb("royal_treasure_chest.glb")


def build_gadget_crate():
    """Supply crate: light planks in a dark steel frame, glowing lock."""
    clear_scene()
    m_gap = make_mat("CrateGap", (0.30, 0.17, 0.08), roughness=0.9)
    planks = [make_mat("CratePlankA", (0.82, 0.55, 0.28), roughness=0.8), make_mat("CratePlankB", (0.74, 0.47, 0.22), roughness=0.8)]
    m_steel = make_mat("CrateSteel", (0.26, 0.32, 0.46), roughness=0.5)
    m_rivet = make_mat("CrateRivet", (0.66, 0.72, 0.84), roughness=0.4)
    m_glow = make_mat("CrateGlow", (0.25, 0.92, 1.0), roughness=0.2, emission=(0.15, 0.85, 1.0), strength=0.9)
    s, h = 0.44, 0.38
    add_box("Core", (s - 0.03, s - 0.03, h - 0.02), (0, 0, h / 2), mat=m_gap, bevel=0.0)
    for i in range(3):
        z = 0.085 + i * 0.105
        add_box(f"PlankX{i}", (s, s - 0.05, 0.092), (0, 0, z), mat=planks[i % 2], bevel=0.01, segments=1)
        add_box(f"PlankY{i}", (s - 0.05, s, 0.092), (0, 0, z), mat=planks[(i + 1) % 2], bevel=0.01, segments=1)
        add_box(f"PlankTop{i}", (0.125, s - 0.03, 0.05), ((i - 1) * 0.135, 0, h - 0.005), mat=planks[i % 2], bevel=0.01, segments=1)
    for sx in (-1, 1):
        for sy in (-1, 1):
            add_box(f"Post{sx}{sy}", (0.08, 0.08, h + 0.03), (sx * 0.205, sy * 0.205, h / 2 + 0.005), mat=m_steel, bevel=0.014, segments=2)
            add_sphere(f"Rivet{sx}{sy}", 0.018, (sx * 0.205, sy * 0.205, h + 0.018), scale=(1, 1, 0.6), mat=m_rivet, segs=8, rings=6)
        for z in (0.03, h - 0.005):
            add_box(f"RailX{sx}{z}", (0.06, 0.40, 0.055), (sx * 0.212, 0, z), mat=m_steel, bevel=0.01, segments=1)
            add_box(f"RailY{sx}{z}", (0.40, 0.06, 0.055), (0, sx * 0.212, z), mat=m_steel, bevel=0.01, segments=1)
    add_box("Plate", (0.15, 0.04, 0.16), (0, -0.228, 0.20), mat=m_steel, bevel=0.016, segments=2)
    add_box("Latch", (0.085, 0.03, 0.095), (0, -0.245, 0.20), mat=m_glow, bevel=0.012, segments=2)
    export_glb("gadget_crate.glb")


def build_dynamite_bundle():
    """Three sticks strapped to an alarm clock, with a lit fuse."""
    clear_scene()
    m_red = make_mat("DynRed", (0.94, 0.17, 0.15), roughness=0.5)
    m_end = make_mat("DynEnd", (1.0, 0.82, 0.62), roughness=0.8)
    m_tape = make_mat("DynTape", (0.15, 0.17, 0.26), roughness=0.6)
    m_dial = make_mat("DynDial", (1.0, 0.98, 0.92), roughness=0.5)
    m_fuse = make_mat("Fuse", (0.88, 0.80, 0.62), roughness=0.8)
    m_spark = make_mat("Spark", (1.0, 0.80, 0.22), roughness=0.3, emission=(1.0, 0.55, 0.08), strength=1.1)
    sticks = [(-0.092, 0.09), (0.092, 0.09), (0.0, 0.245)]
    for i, (y, z) in enumerate(sticks):
        add_cyl(f"Stick{i}", 0.09, 0.56, (0, y, z), rot=(0, math.pi / 2, 0), mat=m_red, verts=20, bevel=0.016)
        for sx in (-1, 1):
            add_cyl(f"End{i}{sx}", 0.06, 0.012, (sx * 0.281, y, z), rot=(0, math.pi / 2, 0), mat=m_end, verts=16)
    # Straps follow the outline of the bundle
    from mathutils import Matrix
    hull = []
    for (y, z), a0 in (((0.092, 0.09), -90), ((0.0, 0.245), 30), ((-0.092, 0.09), 150)):
        hull += [(y + 0.1 * math.cos(math.radians(a0 + 120 * k / 7)), z + 0.1 * math.sin(math.radians(a0 + 120 * k / 7))) for k in range(8)]
    for sx in (-1, 1):
        o = poly_prism(f"Strap{sx}", hull, sx * 0.185 - 0.028, sx * 0.185 + 0.028, None)
        o.data.transform(Matrix(((0, 0, 1, 0), (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 0, 1))))
        finish(o, m_tape, sharp_angle=math.radians(35))
    # Clock, tipped up towards the camera
    from mathutils import Euler, Vector
    rot = Euler((math.radians(62), 0, 0))
    c = Vector((0, -0.135, 0.20))
    at = lambda x, y, z: tuple(c + rot.to_matrix() @ Vector((x, y, z)))
    add_cyl("Clock", 0.125, 0.075, at(0, 0, 0), rot=rot, mat=gold_mat(), verts=28, bevel=0.016)
    add_cyl("Dial", 0.098, 0.012, at(0, 0, 0.038), rot=rot, mat=m_dial, verts=28)
    for i, (ang, ln, wd) in enumerate([(0.0, 0.072, 0.018), (-1.05, 0.056, 0.02)]):
        off = Vector((-math.sin(ang), math.cos(ang), 0)) * ln * 0.45
        e = (rot.to_matrix() @ Matrix.Rotation(ang, 3, 'Z')).to_euler()
        add_box(f"Hand{i}", (wd, ln, 0.008), at(off.x, off.y, 0.048), rot=e, mat=m_tape if i else m_red, bevel=0.0)
    add_cyl("Pin", 0.014, 0.012, at(0, 0, 0.05), rot=rot, mat=m_tape, verts=10)
    tube("Fuse", [(0.27, 0.0, 0.245), (0.33, 0.0, 0.27), (0.355, 0.01, 0.33), (0.325, 0.02, 0.385), (0.345, 0.02, 0.44)], 0.015, m_fuse, verts=8, cap=1)
    vs, fs = [(0.345, 0.02, 0.47 + s * 0.028) for s in (-1, 1)], []
    for i in range(12):
        a = math.tau * i / 12
        r = 0.075 if i % 2 == 0 else 0.034
        vs.append((0.345 + math.cos(a) * r, 0.02 + math.sin(a) * r * 0.5, 0.47 + math.sin(a) * r))
    for i in range(12):
        fs += [(0, 2 + i, 2 + (i + 1) % 12), (1, 2 + (i + 1) % 12, 2 + i)]
    mesh_from("Spark", vs, fs, m_spark)
    export_glb("dynamite_bundle.glb")


def build_blaster():
    """Toy ray gun: fat body, ringed barrel, glowing muzzle."""
    clear_scene()
    from mathutils import Matrix
    m_red = make_mat("BlasterRed", (0.94, 0.22, 0.28), roughness=0.45)
    m_dark = make_mat("BlasterDark", (0.17, 0.20, 0.32), roughness=0.5)
    m_light = make_mat("BlasterLight", (0.90, 0.93, 1.0), roughness=0.4)
    m_glow = make_mat("BlasterGlow", (0.30, 0.92, 1.0), roughness=0.2, emission=(0.15, 0.80, 1.0), strength=0.9)
    m_gold = gold_mat()

    def along_x(o, x, z):
        o.data.transform(Matrix.Translation((x, 0, z)) @ Matrix.Rotation(math.pi / 2, 4, 'Y'))
        return o

    z = 0.34
    along_x(lathe("Body", [(0.0, -0.17), (0.07, -0.16), (0.112, -0.115), (0.128, -0.04), (0.124, 0.04), (0.104, 0.11), (0.07, 0.15)], m_red, verts=24), -0.06, z)
    along_x(lathe("Tail", [(0.0, -0.045), (0.035, -0.035), (0.046, 0.0), (0.04, 0.04)], m_gold, verts=16), -0.25, z)
    along_x(lathe("Barrel", [(0.052, 0.0), (0.052, 0.20)], m_light, verts=18), 0.08, z)
    for i, r in enumerate((0.098, 0.084, 0.070)):
        along_x(lathe(f"Ring{i}", [(r * 0.5, -0.014), (r, -0.012), (r, 0.012), (r * 0.5, 0.014)], m_gold, verts=22, sharp=math.radians(50)), 0.115 + i * 0.052, z)
    along_x(lathe("Muzzle", [(0.05, 0.0), (0.088, 0.03), (0.096, 0.06), (0.086, 0.075), (0.06, 0.07)], m_dark, verts=22), 0.25, z)
    add_sphere("Tip", 0.062, (0.325, 0, z), mat=m_glow, segs=16, rings=10)
    # Window on both sides, fin on top
    for sy in (-1, 1):
        add_cyl(f"WindowRim{sy}", 0.066, 0.03, (-0.06, sy * 0.115, z + 0.005), rot=(math.pi / 2, 0, 0), mat=m_gold, verts=22, bevel=0.008)
        add_cyl(f"Window{sy}", 0.045, 0.036, (-0.06, sy * 0.117, z + 0.005), rot=(math.pi / 2, 0, 0), mat=m_glow, verts=18)
    fin = upright(poly_prism("Fin", [(-0.19, 0.0), (0.02, 0.0), (-0.07, 0.055), (-0.205, 0.10)], -0.02, 0.02, None, bevel=0.01, segments=2))
    fin.location = (0.0, 0.0, z + 0.09)
    finish(fin, m_gold, sharp_angle=math.radians(35))
    # Grip and trigger
    grip = upright(poly_prism("Grip", [(-0.145, 0.0), (-0.03, 0.0), (-0.075, -0.215), (-0.185, -0.215)], -0.042, 0.042, None, bevel=0.02, segments=2))
    grip.location = (0.0, 0.0, z - 0.085)
    finish(grip, m_dark, sharp_angle=math.radians(35))
    tube("Guard", [(-0.045, 0, 0.215), (0.0, 0, 0.165), (0.05, 0, 0.175), (0.065, 0, 0.245)], 0.013, m_gold, verts=8, cap=1)
    tube("Trigger", [(0.0, 0, 0.245), (-0.008, 0, 0.215), (0.006, 0, 0.195)], 0.012, m_light, verts=8, cap=1)
    export_glb("blaster.glb")


def build_smoke_bomb():
    """Round ninja bomb sitting in its own cloud."""
    clear_scene()
    m_ball = make_mat("SmokePurple", (0.42, 0.22, 0.76), roughness=0.4)
    m_band = make_mat("SmokeBand", (0.98, 0.80, 0.24), roughness=0.5)
    m_cap = make_mat("SmokeCap", (0.17, 0.19, 0.30), roughness=0.5)
    m_puffs = [make_mat("SmokePuff", (0.93, 0.91, 1.0), roughness=0.95), make_mat("SmokePuffDark", (0.76, 0.72, 0.92), roughness=0.95)]
    m_spark = make_mat("Spark", (1.0, 0.80, 0.22), roughness=0.3, emission=(1.0, 0.55, 0.08), strength=1.1)
    add_sphere("Ball", 0.20, (0, 0, 0.30), mat=m_ball, segs=28, rings=18)
    lathe("Band", [(0.196, -0.032), (0.2055, -0.028), (0.2055, 0.028), (0.196, 0.032)], m_band, verts=32, loc=(0, 0, 0.30))
    add_sphere("Shine", 0.035, (-0.078, -0.135, 0.42), scale=(1.2, 0.5, 0.8), mat=m_puffs[0], segs=10, rings=8)
    add_cyl("Cap", 0.07, 0.07, (0, 0, 0.505), mat=m_cap, verts=20, bevel=0.014)
    tube("Fuse", [(0, 0, 0.53), (0.01, 0, 0.58), (0.05, 0, 0.615), (0.09, 0, 0.61)], 0.014, make_mat("Fuse", (0.88, 0.80, 0.62), roughness=0.8), verts=8, cap=1)
    add_sphere("Ember", 0.032, (0.105, 0, 0.605), mat=m_spark, segs=10, rings=8)
    for i, (x, y, z, r) in enumerate([(-0.23, -0.02, 0.12, 0.125), (0.24, 0.0, 0.11, 0.115), (-0.10, -0.17, 0.09, 0.105), (0.09, -0.18, 0.10, 0.115),
                                      (0.0, 0.16, 0.12, 0.14), (-0.30, 0.02, 0.27, 0.075), (0.29, 0.03, 0.25, 0.085), (0.22, -0.13, 0.06, 0.07)]):
        add_sphere(f"Puff{i}", r, (x, y, z), mat=m_puffs[i % 2], segs=14, rings=10)
    export_glb("smoke_bomb.glb")


def build_shield_emitter():
    """A knight's shield: the shape everybody reads as 'protected'."""
    clear_scene()
    m_rim = make_mat("ShieldRim", (0.92, 0.95, 1.0), roughness=0.4)
    m_a = make_mat("ShieldA", (0.12, 0.62, 1.0), roughness=0.4, emission=(0.05, 0.45, 1.0), strength=0.25)
    m_b = make_mat("ShieldB", (0.34, 0.85, 1.0), roughness=0.4, emission=(0.1, 0.65, 1.0), strength=0.3)

    def outline(k, half=0):
        pts = [(0.0, 0.31), (0.11, 0.285), (0.20, 0.25), (0.265, 0.245), (0.272, 0.10), (0.262, -0.02), (0.222, -0.14), (0.145, -0.25), (0.06, -0.325), (0.0, -0.36)]
        if half:
            return [(half * x * k, y * k) for x, y in pts]
        return [(x * k, y * k) for x, y in pts] + [(-x * k, y * k) for x, y in reversed(pts[1:-1])]

    parts = [upright(poly_prism("Rim", outline(1.0), -0.045, 0.045, None, bevel=0.018, segments=3))]
    finish(parts[0], m_rim, sharp_angle=math.radians(35))
    for side, mat in ((-1, m_b), (1, m_a)):
        parts.append(finish(upright(poly_prism(f"Face{side}", outline(0.84, side), -0.06, 0.06, None, bevel=0.006, segments=1)), mat, sharp_angle=math.radians(35)))
    star = []
    for i in range(10):
        a = math.pi / 2 + i * math.pi / 5
        r = 0.135 if i % 2 == 0 else 0.062
        star.append((math.cos(a) * r, math.sin(a) * r))
    parts.append(finish(upright(poly_prism("Star", star, -0.082, 0.082, None, bevel=0.01, segments=2)), gold_mat(), sharp_angle=math.radians(35)))
    for o in parts:
        o.location.z += 0.37
    export_glb("shield_emitter.glb")


def build_gem_icon():
    clear_scene()
    cut_gem("Gem", 0.24, (0, 0, 0), "cyan", (0.0, 0.0, 0.2))


# ----------------------------------------------------------------------------
# Board (generated from board.json)
# ----------------------------------------------------------------------------

def load_board():
    with open(BOARD_JSON, "r", encoding="utf-8") as f:
        return json.load(f)


def build_board():
    """Full-screen heist board: navy vault slab with gold trim, the track, four crew homes
    filling the quadrants, and the Royal Vault dais. All sizes come from board.json."""
    clear_scene()
    board = load_board()
    lay = board["layout"]
    hx, hz = (float(v) for v in lay["slab_half"])
    sr = float(lay["slab_corner_radius"])
    tx, tz = (float(v) for v in lay["track_half"])
    tw = float(lay["track_width"]) * 0.5
    cr = float(lay["corner_radius"])

    m_gold = make_mat("SlabGold", (1.0, 0.78, 0.24), roughness=0.28, metallic=0.32, emission=(1.0, 0.65, 0.12), strength=0.16)
    m_slab = make_mat("SlabNavy", (0.14, 0.19, 0.36), roughness=0.72)
    m_side = make_mat("SlabSide", (0.07, 0.10, 0.22), roughness=0.80)
    m_bed = make_mat("TrackBed", (0.06, 0.08, 0.18), roughness=0.88)
    m_tile = make_mat("Tile", (0.98, 0.94, 0.84), roughness=0.56)
    m_base = make_mat("BasePlate", (0.8, 0.8, 0.8), roughness=0.52)
    m_trim = make_mat("BaseTrim", (0.6, 0.6, 0.6), roughness=0.48)
    m_pad = make_mat("BasePad", (0.5, 0.5, 0.5), roughness=0.68)
    m_stone = make_mat("DaisStone", (0.20, 0.16, 0.36), roughness=0.55)
    m_velvet = make_mat("DaisVelvet", (0.36, 0.15, 0.58), roughness=0.65)

    # ---- Slab: dark base, gleaming gold trim, navy deck ----
    poly_prism("SlabSide", rounded_rect(hx + 0.12, hz + 0.12, sr + 0.12, 12), -1.15, -0.14, m_side, bevel=0.11)
    poly_prism("SlabTrim", rounded_rect(hx + 0.20, hz + 0.20, sr + 0.20, 12), -0.22, 0.04, m_gold, bevel=0.08)
    poly_prism("SlabDeck", rounded_rect(hx - 0.04, hz - 0.04, sr - 0.04, 12), -0.1, 0.04, m_slab, bevel=0.04)

    # ---- Dark bed under track and lanes, so tiles read as a crisp path ----
    bed = tw + 0.09
    ring = poly_prism("TrackBedOuter", rounded_rect(tx + bed, tz + bed, cr + bed, 14), 0.0, 0.05, m_bed)
    hole = poly_prism("TrackBedInner", rounded_rect(tx - bed, tz - bed, cr - bed, 14), -0.1, 0.2, m_bed)
    mod = ring.modifiers.new("Hole", 'BOOLEAN')
    mod.operation = 'DIFFERENCE'
    mod.object = hole
    bpy.context.view_layer.objects.active = ring
    bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.data.objects.remove(hole, do_unlink=True)
    finish(ring, m_bed, sharp_angle=math.radians(35))
    poly_prism("LaneBedX", rounded_rect(tx - tw, bed, 0.02, 1), 0.0, 0.045, m_bed)
    poly_prism("LaneBedZ", rounded_rect(bed, tz - tw, 0.02, 1), 0.0, 0.04, m_bed)

    # ---- Tiles ----
    for sid, nd in board["nodes"].items():
        shape = nd["shape"]
        if shape["kind"] == "poly":
            pts = [bxy(p) for p in shape["outline"]]
            poly_prism(f"Tile_{sid}", pts, 0.0, TILE_TOP, m_tile, bevel=0.055, origin=bxy(nd["pos"]))
        else:
            dx, dz = (float(v) - 0.05 for v in shape["half"])
            poly_prism("Center_48", rounded_rect(dx, dz, 0.42, 8), 0.0, 0.28, m_stone, bevel=0.06)
            poly_prism("CenterTrim", rounded_rect(dx - 0.09, dz - 0.09, 0.36, 8), 0.20, 0.37, m_gold, bevel=0.045)
            poly_prism("CenterTop_48", rounded_rect(dx - 0.23, dz - 0.23, 0.28, 8), 0.30, CENTER_TOP, m_velvet, bevel=0.04)
            for sx in (-1, 1):
                for sy in (-1, 1):
                    add_sphere(f"DaisStud{sx}{sy}", 0.09, (sx * (dx - 0.20), sy * (dz - 0.20), 0.375), scale=(1, 1, 0.55), mat=m_gold, segs=12, rings=8)

    # ---- Crew homes: trim + plate + 4 sculpted sockets; Godot tints them per crew ----
    for key, pd in board["players"].items():
        o = bxy(pd["base_center"])
        bw, bh = (float(v) for v in pd["base_half"])
        poly_prism(f"BaseTrim_{key}", rounded_rect(bw, bh, 0.44, 8), 0.0, 0.21, m_trim, bevel=0.055, origin=o)
        poly_prism(f"Base_{key}", rounded_rect(bw - 0.11, bh - 0.11, 0.35, 8), 0.10, BASE_TOP, m_base, bevel=0.055, origin=o)
        pads = []
        for i, sl in enumerate(pd["base_slots"]):
            px, py = bxy(sl)
            pads.append(add_cyl(f"Pad{i}", 0.49, 0.032, (px, py, BASE_TOP + 0.004), mat=m_pad, verts=36, bevel=0.012))
            pads.append(add_torus(f"PadRim{i}", 0.48, 0.032, (px, py, BASE_TOP + 0.016), mat=m_pad, major_seg=32, minor_seg=8))
        join(pads, f"BasePads_{key}")
    export_glb("board_heist.glb")


def build_vault_hatch():
    """Vault Gate marker: a glowing team-coloured vault portal ring over a round steel bank hatch."""
    clear_scene()
    m_steel = make_mat("HatchSteel", (0.68, 0.74, 0.84), roughness=0.28, metallic=0.45)
    m_dark = make_mat("HatchDark", (0.18, 0.22, 0.34), roughness=0.45, metallic=0.35)
    m_frame = make_mat("CrewFrame", (0.94, 0.96, 1.0), roughness=0.32)
    m_glow = make_mat("CrewGlow", (1.0, 1.0, 1.0), roughness=0.15, emission=(1.0, 1.0, 1.0), strength=2.2)
    add_cyl("Frame", 0.49, 0.075, (0, 0, 0.038), mat=m_frame, verts=40, bevel=0.024)
    add_cyl("Door", 0.39, 0.055, (0, 0, 0.060), mat=m_steel, verts=40, bevel=0.016)
    add_torus("GlowRim", 0.425, 0.044, (0, 0, 0.085), mat=m_glow, major_seg=44, minor_seg=10)
    for i in range(8):
        a = i * math.tau / 8
        add_cyl(f"Bolt{i}", 0.034, 0.036, (math.cos(a) * 0.315, math.sin(a) * 0.315, 0.090), mat=m_dark, verts=10)
    add_torus("Wheel", 0.175, 0.030, (0, 0, 0.106), mat=m_dark, major_seg=28, minor_seg=8)
    for i in range(3):
        add_box(f"Spoke{i}", (0.40, 0.042, 0.032), (0, 0, 0.106), rot=(0, 0, i * math.pi / 3), mat=m_dark, bevel=0.008)
    export_glb("vault_hatch.glb")


def build_safe_star():
    """Deploy Tile marker: the star Ludo players already read as 'safe here'."""
    clear_scene()
    m_star = make_mat("SafeStar", (1.0, 0.98, 0.92), roughness=0.5)
    pts = []
    for i in range(10):
        a = math.pi / 2 + i * math.pi / 5
        r = 0.36 if i % 2 == 0 else 0.165
        pts.append((math.cos(a) * r, math.sin(a) * r))
    poly_prism("Star", pts, 0.0, 0.05, m_star, bevel=0.015, segments=2)
    export_glb("safe_star.glb")


def build_gold_stack():
    """Set dressing for the vault floor around the board."""
    clear_scene()
    m_gold = gold_mat()
    m_dark = make_mat("BarPallet", (0.36, 0.24, 0.15), roughness=0.8)
    add_box("Pallet", (1.7, 1.2, 0.12), (0, 0, 0.06), mat=m_dark, bevel=0.03)
    for layer, (nx, ny) in enumerate([(3, 3), (3, 2), (2, 2), (1, 1)]):
        for i in range(nx):
            for j in range(ny):
                bar = add_box(f"Bar{layer}{i}{j}", (0.49, 0.33, 0.18),
                              ((i - (nx - 1) / 2) * 0.52, (j - (ny - 1) / 2) * 0.36, 0.21 + layer * 0.19), mat=m_gold, bevel=0.03, segments=2)
                for v in bar.data.vertices:          # ingots narrow towards the top
                    if v.co.z > 0:
                        v.co.x *= 0.86
                        v.co.y *= 0.78
    export_glb("gold_stack.glb")


def build_jail_grate():
    """Steel bars over a sealed crew home (1v1)."""
    clear_scene()
    board = load_board()
    bw, bh = (float(v) for v in next(iter(board["players"].values()))["base_half"])
    m_steel = make_mat("GrateSteel", (0.46, 0.52, 0.64), roughness=0.4, metallic=0.4)
    m_dark = make_mat("GrateDark", (0.10, 0.12, 0.2), roughness=0.7)
    add_box("Floor", (bw * 2 - 0.2, bh * 2 - 0.2, 0.05), (0, 0, 0.3), mat=m_dark, bevel=0.0)
    for s in (-1, 1):
        add_box(f"FrameX{s}", (0.18, bh * 2, 0.22), (s * (bw - 0.09), 0, 0.38), mat=m_steel, bevel=0.04)
        add_box(f"FrameY{s}", (bw * 2, 0.18, 0.22), (0, s * (bh - 0.09), 0.38), mat=m_steel, bevel=0.04)
    n = 8
    for i in range(n):
        y = -bh + (i + 1) * (2 * bh / (n + 1))
        add_cyl(f"Bar{i}", 0.075, bw * 2 - 0.2, (0, y, 0.42), rot=(0, math.pi / 2, 0), mat=m_steel, verts=12)
    add_box("LockPlate", (0.8, 0.8, 0.16), (0, 0, 0.5), mat=m_steel, bevel=0.06)
    add_cyl("LockHole", 0.13, 0.04, (0, 0.08, 0.59), mat=m_dark, verts=20)
    add_box("LockSlot", (0.1, 0.26, 0.04), (0, -0.1, 0.59), mat=m_dark, bevel=0.0)
    export_glb("jail_grate.glb")


def build_dice_bevelled():
    clear_scene()
    from mathutils import Vector
    m_ivory = make_mat("DiceIvory", (0.98, 0.96, 0.92), roughness=0.3)
    m_pip = make_mat("DicePip", (0.10, 0.12, 0.18), roughness=0.35)
    m_red = make_mat("DiceRedPip", (0.9, 0.15, 0.18), roughness=0.35)
    add_box("DieBody", (1.0, 1.0, 1.0), (0, 0, 0), mat=m_ivory, bevel=0.17, segments=4)

    def add_pips(normal, u, v, coords, mat):
        for cx, cy in coords:
            pos = normal * 0.49 + u * cx + v * cy
            add_sphere("Pip", 0.085, pos, scale=(1, 1, 1), mat=mat, segs=14, rings=8)

    # Blender +Z -> Godot +Y (face 1), -Z -> Godot -Y (face 6)
    add_pips(Vector((0, 0, 1)), Vector((1, 0, 0)), Vector((0, 1, 0)), [(0, 0)], m_red)
    add_pips(Vector((0, 0, -1)), Vector((1, 0, 0)), Vector((0, 1, 0)), [(-0.24, -0.24), (0.24, -0.24), (-0.24, 0), (0.24, 0), (-0.24, 0.24), (0.24, 0.24)], m_pip)
    add_pips(Vector((0, -1, 0)), Vector((1, 0, 0)), Vector((0, 0, 1)), [(-0.22, -0.22), (0.22, 0.22)], m_pip)
    add_pips(Vector((0, 1, 0)), Vector((1, 0, 0)), Vector((0, 0, 1)), [(-0.22, -0.22), (0.22, -0.22), (0, 0), (-0.22, 0.22), (0.22, 0.22)], m_pip)
    add_pips(Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1)), [(-0.22, -0.22), (0, 0), (0.22, 0.22)], m_pip)
    add_pips(Vector((-1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1)), [(-0.22, -0.22), (0.22, -0.22), (-0.22, 0.22), (0.22, 0.22)], m_pip)
    export_glb("dice_bevelled.glb")


def build_vault_door():
    """Menu hero backdrop: a giant round bank-vault door swung open in its frame."""
    clear_scene()
    m_steel = make_mat("VaultSteel", (0.55, 0.6, 0.68), roughness=0.35, metallic=0.75)
    m_steel_dark = make_mat("VaultSteelDark", (0.3, 0.34, 0.42), roughness=0.4, metallic=0.7)
    m_wall = make_mat("VaultWall", (0.2, 0.24, 0.34), roughness=0.85)
    m_bolt = make_mat("VaultBolt", (0.75, 0.78, 0.82), roughness=0.25, metallic=0.85)
    # Frame (stands in XZ plane, facing -Y)
    add_torus("VaultFrame", 2.1, 0.32, (0, 0, 2.3), rot=(math.pi / 2, 0, 0), mat=m_steel_dark, major_seg=64, minor_seg=16)
    add_torus("VaultFrameInner", 1.82, 0.1, (0, -0.15, 2.3), rot=(math.pi / 2, 0, 0), mat=m_steel, major_seg=64, minor_seg=10)
    # Door, hinged at +X edge of frame and swung open
    door_parts = []
    door_parts.append(add_cyl("DoorDisc", 1.78, 0.5, (0, 0, 0), rot=(math.pi / 2, 0, 0), mat=m_steel, verts=64, bevel=0.06))
    door_parts.append(add_torus("DoorRing", 1.35, 0.08, (0, -0.27, 0), rot=(math.pi / 2, 0, 0), mat=m_steel_dark, major_seg=64, minor_seg=10))
    for i in range(12):
        a = i * math.tau / 12
        door_parts.append(add_cyl(f"Bolt{i}", 0.1, 0.12, (math.cos(a) * 1.58, -0.27, math.sin(a) * 1.58), rot=(math.pi / 2, 0, 0), mat=m_bolt, verts=16))
    door_parts.append(add_torus("Wheel", 0.62, 0.07, (0, -0.42, 0), rot=(math.pi / 2, 0, 0), mat=m_bolt, major_seg=40, minor_seg=10))
    for i in range(3):
        a = i * math.pi / 3
        door_parts.append(add_box(f"Spoke{i}", (1.3, 0.06, 0.08), (0, -0.42, 0), rot=(0, a, 0), mat=m_bolt, bevel=0.02))
    door_parts.append(add_cyl("Hub", 0.18, 0.2, (0, -0.45, 0), rot=(math.pi / 2, 0, 0), mat=m_steel_dark, verts=24))
    door = join(door_parts, "VaultDoor")
    door.location = (2.0, -0.2, 2.3)
    door.rotation_euler = (0, 0, math.radians(-62))
    export_glb("vault_door.glb")


# ----------------------------------------------------------------------------
# Icons
# ----------------------------------------------------------------------------

def render_all_icons():
    for key, rgb in CREWS.items():
        build_thief(key, rgb)
        render_thief_avatar(key, rgb)

    clear_scene()
    big_coin(0.3, rot=(math.pi / 2, 0, 0))
    render_icon("icon_coin.png", elev=4, azim=-14)

    build_gem_icon()
    render_icon("icon_gem.png", elev=24, azim=-20)

    build_gold_bag()
    render_icon("icon_gold_bag.png")
    build_diamond_chest()
    render_icon("icon_diamond_chest.png")
    build_royal_treasure_chest()
    render_icon("icon_royal_treasure.png")
    build_blaster()
    render_icon("icon_blaster.png", elev=18, azim=-10)
    build_dynamite_bundle()
    render_icon("icon_dynamite.png", elev=26, azim=-18)
    build_smoke_bomb()
    render_icon("icon_smoke_bomb.png", elev=14, azim=-20)
    build_shield_emitter()
    render_icon("icon_shield.png", elev=10, azim=-12)
    build_gadget_crate()
    render_icon("icon_gadget_crate.png")


def build_all_models():
    for key, rgb in CREWS.items():
        build_thief(key, rgb)
    build_hats()
    build_coin()
    build_gold_bag()
    build_diamond_chest()
    build_royal_treasure_chest()
    build_gadget_crate()
    build_dynamite_bundle()
    build_blaster()
    build_smoke_bomb()
    build_shield_emitter()
    build_vault_hatch()
    build_safe_star()
    build_gold_stack()
    build_jail_grate()
    build_dice_bevelled()
    build_vault_door()
    build_board()


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    do_models = "--models" in argv or not argv
    do_icons = "--icons" in argv or not argv
    only = [a.split("=", 1)[1] for a in argv if a.startswith("--only=")]
    if only:
        for fn in only[0].split(","):
            globals()[fn]()
        return
    if do_models:
        build_all_models()
        print("=== MODELS DONE ===")
    if do_icons:
        render_all_icons()
        print("=== ICONS DONE ===")


if __name__ == "__main__":
    main()
